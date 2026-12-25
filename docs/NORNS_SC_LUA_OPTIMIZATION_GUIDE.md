# Guía de límites y optimización SC + Lua para norns y norns-skuld

> Documento de proyecto, reusable para **cualquier script y engine** de norns / norns-skuld.
> Complementa a [`NORNS_DEVELOPMENT_GUIDE.md`](./NORNS_DEVELOPMENT_GUIDE.md) (reglas de plataforma)
> y [`NCOCO_ANATOMY.md`](./NCOCO_ANATOMY.md) (arquitectura de ncoco).
>
> Verificado contra: **sclang 3.13.0 / scsynth** del build de norns-skuld
> (`build/sc-sclang/Install/SuperCollider/SuperCollider.app/Contents/MacOS/sclang`),
> `SkuldEngine.cpp` (límites del motor), `Server.sc` / `SynthDef.sc` de SC 3.13,
> **ncoco v3.10** (`fix/stability-and-storage`), **twins** (`synthi/twins` main `6c46114`, v0.93)
> y **grains** (`synthi/grains` main `8c62256`, v0.55).
>
> Fecha de verificación: 2026-12-25.

---

## 0. Cómo usar esta guía

Tres usos:

1. **Antes de escribir un `SynthDef`**: §1 (límites) + §2 (catálogo SC).
2. **Antes de tocar `redraw()`, la rejilla o un secuenciador**: §3 (catálogo Lua).
3. **En una auditoría**: §3.11 (checklist anti‑tirón) y §4 (propuesta aplicada a ncoco).

Cada afirmación lleva `archivo:línea`. Los números absolutos medidos van en §1.1 y §2.11.

---

## 1. Límites duros y reales de `sclang` / `scsynth`

### 1.1 Tabla resumen

| Límite | Valor | Definido en | Cómo se mide | Notas |
|---|---|---|---|---|
| Slots locales (`arg + var`) | **256**, fallo a **257** | bytecode: índice de variable en 1 byte, `PyrParseNode.cpp:207`; cuenta en `PyrParseNode.cpp:1216` y `:3789` (`numSlots = numArgs + funcVarArgs + numVars`) | contador de `arg`/`var` del bloque `SynthDef` (`tools/verify_p29_petals.lua:115` en ncoco) | **medido: 256 → OK, 257 → falla** (§1.2) |
| Argumentos (`arg`) | **255** | `PyrParseNode.cpp:3777-3784` (`error("Too many arguments in function definition (> 255)")`) | contar `arg` del `SynthDef` | error explícito y ruidoso (mejor que el de slots) |
| `wireBufs` | **64** | `SC_WorldOptions.h:43` (`mMaxWireBufs = 64`), `Server.sc:76` (`numWireBufs: 64`) | `scsynth -w N` (falla con `exceeded number of interconnect buffers`, `SC_GraphDef.cpp:905-906`) o parser del `.scsyndef` + réplica de `DoBufferColoring` (`SC_GraphDef.cpp:757-924`) | norns-skuld **no** lo sobreescribe: `SkuldEngine.cpp:700-743` |
| Ancho inline de `SynthDef` (`/d_recv`) | **16 383 B** = `65535 div: 4` | `SynthDef.sc:594` | `synthDef.asBytes.size` | por encima: `writeDefFile` + `/d_load` si `server.isLocal` (`SynthDef.sc:597-609`) |
| `numUGens` / `numConstants` / `numControls` | **sin tope fijo** | contadores `int32` de `SC_GraphDef` (`SC_GraphDef.h:47`, `SC_GraphDef.cpp:378/385/886`) | `synthDef.children.size`, `.constants.size`, `.controls.size` | lo que limita es `wireBufs`, slots y bytes |
| Buses audio / control | norns-skuld: **64 / 4096**; SC por defecto: 1024 / 16384 | `SkuldEngine.cpp:706-707`; `SC_WorldOptions.h:44-47` | `/status` o `Server.sc` | norns hardware usa lo que se pase a `scsynth` |
| Buffers | norns-skuld: **256**; SC: 1024 | `SkuldEngine.cpp:710`; `SC_WorldOptions.h:39` | contador de `s.buffers` | |
| Nodos / graph defs | norns-skuld: **1024 / 256** | `SkuldEngine.cpp:708-709` | — | |
| Logins | norns-skuld: **1** (`maxLogins > 32` rompe `/notify` de sclang) | `SkuldEngine.cpp:711-726` | — | norns hardware lanza `scsynth -l 1` |
| Memoria RT del servidor | **8192 KB**, configurable con `SKULD_POOL_RT_KB` | `SkuldEngine.cpp:727-738`; `SC_WorldOptions.h:49` | `DelayN_Ctor: alloc failed` al agotarse | los `Delay*.ar` internos consumen de aquí |

### 1.2 Slots locales: 256 exactos (medido)

Prueba reproducible: `SynthDef` con `arg in = 440.0`, `var base = SinOsc.ar(in);` y `N` variables
`v0..vN-1` asignadas a `base`, todas usadas en la suma de salida. Resultado (sclang 3.13.0):

| `arg` | `var` | **slots** | resultado |
|---|---|---|---|
| 1 | 251 | **252** | OK |
| 1 | 255 | **256** | **OK** |
| 1 | 256 | **257** | **FALLA** |

El fallo **no** es un error de "demasiadas variables": al pasarse, sclang deja de registrar el bloque
`var` y emite cientos de `ERROR: Variable 'vNNN' not defined.` sobre el cuerpo. Un `SynthDef`
demasiado grande se rompe de forma **silenciosa y confusa** (el error real aparece cientos de líneas
después). Por eso conviene llevar contador en los tests (`numSlots`), no confiar en `sclang`.

El tope es el mismo en norns hardware y en norns-skuld (mismo `sclang` 3.13): si un engine compila en

### 1.3 `wireBufs`: qué consume y qué no

- `wireBufs` cuenta **buffers de interconexión** (cables entre UGens), no UGens.
- Un UGen **audio-rate** (`.ar`) con salida consume al menos un wirebuf; los **control-rate** (`.kr`) y
  los escalares suelen compartir/evitar wirebuf.
- Los **generadores** (`SinOsc`, `Phasor`, `Impulse`, `SoundIn`…) abren cable; los **consumidores**
  (`Out`, `BufWr`, `SendReply`) lo cierran y liberan (coloración en `SC_GraphDef.cpp:757-924`).
- **Añadir `Sanitize.ar` justo antes de `BufWr.ar` cuesta 0 wireBufs** si sustituye el cable que iba al
  `BufWr` (medido en ncoco: `44 → 44` con +2 `Sanitize.ar` y +2 `BufSampleRate.kr`).
- Un `.ar` nuevo cuyo resultado no encaje en un hueco libre puede costar 1.

Medir sin oído ni hardware:
1. `sclang` con la SCClassLibrary de norns-skuld → `sd = SynthDef(\Nombre, {...})` → `sd.asBytes.size`.
2. Volcar `sd.asBytes` a `.scsyndef`, contar `wireBufs` con un parser binario, o lanzar
   `scsynth -w N` con ese `.scsyndef` y bajar `N` hasta que falle.

### 1.4 Ancho de `SynthDef`: 16 383 B y `isLocal`

`SynthDef:doSend` (`SynthDef.sc:589-614`):

```supercollider
if (bytes.size < (65535 div: 4)) {                    // 16383
    server.sendMsg("/d_recv", bytes, completionMsg)   // inline
} {
    if (server.isLocal) {
        this.writeDefFile(synthDefDir);
        server.sendBundle(nil, ["/d_load", path, completionMsg]);   // :609
    }
}
```

En norns y en norns-skuld `server.isLocal` es `true`, así que el camino `> 16 383 B` funciona siempre y
es el que usa ncoco desde antes (`NcocoCore` pesa ~36 KB). Lo que **no** hay que asumir es que un
`SynthDef` grande va inline: con `isLocal` falso no sonaría. Un engine < 16 KiB arranca antes y depende
de menos piezas; por encima, verificar que el `synthDefDir` es escribible en hardware antes de fiarse.

### 1.5 Sintaxis obligatoria: `var` al principio de cada bloque/closure

`sclang` compila métodos y bloques con `var` **antes** de la primera sentencia ejecutable
(`PyrParseNode.cpp:1150-1240`). Un `var` en medio rompe la compilación. Aplica a:
- cuerpo de `SynthDef(\x, { arg ...; var ...; ... })`,
- cada handler de `addCommand("x", "if", { arg msg; var ...; ... })`,
- cada closure interna (`{ |...| var ...; ... }`) y cada bloque de `if/do/collect`.

Regla de estilo que evita sustos: **todas las `var` del handler en una sola línea al inicio**; en el
`SynthDef`, `arg` → `var` → primera asignación, sin excepciones.

### 1.6 `sampleRate`: nunca un literal

`48000` hardcodeado funciona en un norns a 48 kHz y **falla en silencio** en norns-skuld (el grafo corre
a la tasa del host, `SkuldEngine.cpp:702`). Patrón correcto:

- **`alloc`**: `var sr = context.server.sampleRate;` → `Buffer.alloc(context.server, (sr * 60).asInteger, 2)`.
- **`SynthDef`**: `BufSampleRate.kr(buf)` para el buffer de cinta (`SampleRate.ir` si no hay re-muestreo).
- **Closures de comando** (`write_tape`, `read_tape`, `/buffer_info`): `context.server.sampleRate`.
- **Un solo `BufSampleRate.kr`** compartido entre canales cuando L y R duran lo mismo
  (ncoco: −1 UGen, −2 K2A, −40 B).

### 1.7 Buses y buffers: reglas de vida

- **Un `Bus.control` grande con offsets** en vez de decenas de buses: ncoco 5, twins 2
  (`vbus` = `vk.size*2`, `gbus` = `gk.size+32`, `engine_twins.sc:132-133`), grains **1**
  (`nv*vk.size + nv*nl*2 + gk.size + nv`, `engine_grains.sc:215-219`). Menos objetos, menos `/c_set`
  y un solo `/c_fill` de inicialización (`engine_grains.sc:222`, `engine_twins.sc:136`).
- **`/c_setn` para rachas**: `s.sendMsg("/c_setn", idx, n, *vals)` sustituye N mensajes
  (`engine_grains.sc:247-249`, `engine_twins.sc:158-159`).
- **Buffers**: liberar el viejo **después** del `s.sync` del nuevo (`engine_twins.sc:84-85`); liberar
  temporales (`x = Buffer.alloc(s, 32)` → `x.free`, `engine_twins.sc:69-75`); liberar con gracia
  (grains: `drop`, 2.5 s, `engine_grains.sc:37`) para no liberar mientras un `BufRd` está en vuelo.
- **`free` siempre con `notNil`**: `[a, b, c].do({ |x| if(x.notNil, { x.free }) })`
  (`engine_grains.sc:271`, `engine_twins.sc:188`).

### 1.8 Mitos que conviene enterrar

- **"Hay un tope de UGens"**: no. `NcocoCore` tiene 815 UGens y compila. Lo que limita es `wireBufs`
  (64) y los slots (256).
- **"Inlinear variables ahorra `wireBufs` o bytes"**: no. ncoco pasó de 231 a 188 slots con
  `wireBufs` 44 → 44; los −880 B vinieron de los −25 UGens (K2A redundantes, `SendReply`, `linexp`
  duplicados), no de las −43 vars.
- **"`.kr` y `.ar` cuestan lo mismo"**: un `.ar` con salida abre wirebuf y cuesta tasa audio; lo que no
  dependa de señal audio va en `.kr`.


---

## 2. Catálogo práctico de optimización SC

### 2.1 Presupuesto de variables locales

Técnicas, de mayor a menor retorno y riesgo:

1. **Una variable por concepto, reutilizada entre secciones secuenciales**. Ej.: ncoco usa `bufSR`
   (un `BufSampleRate`), `slewX` (`linexp` compartido por `envSlew` de los dos canales) y reutiliza
   `p1..p6/c1..c6` (histórico v3.04, `ncoco.lua:54`).
2. **Inlining de temporales de un solo uso**: `raw_mod_flipL/R`, `freezePosL/R`, `muLawEncL/R`,
   `lower/upper/demand/autoTrig`… (ncoco: −43 vars, §2.11).
3. **Literales en vez de nombres para constantes**: van a `constants`, no gastan slot (ncoco: 61 → 63
   constants al añadir 2 UGens, 0 slots).
4. **Reutilizar la salida de un UGen en vez de recalcular**: `SendReply` reutiliza `yellowL/R` en
   lugar de repetir `ptr / endL.max(1)` (ncoco: −2 UGens).

Antipatrón: renombrar variables "por claridad" en caliente (sube slots sin ganar nada) o duplicar un
`Lag.kr`/`linexp` en dos ramas que comparten parámetro.

### 2.2 `wireBufs`

- Preferir `.kr` para moduladores lentos (`LFO`, `Lag`, `Line`, `BufSampleRate`).
- Evitar cadenas `.ar` paralelas idénticas (un cálculo + dos consumidores).
- Al insertar una etapa de seguridad (`Sanitize`, `LeakDC`, `Limiter`), colocarla **en línea** con la
  señal que ya iba al consumidor: no añade cable nuevo.
- Si dos ramas nunca coexisten (Dry / Wet), un `Select.ar` y compartir el resto.

### 2.3 Aritmética: recíprocos, `.squared`, constantes

- `x / c` con `c` constante o `.kr` → `x * c.reciprocal` (recíproco a `.kr`, multiplicación a audio).
  ncoco: `ptr * endL.max(1).reciprocal`, `256.log.reciprocal`, `255.reciprocal`.
- `.pow(2)` → `.squared` (1 UGen menos, más rápido en ARM).
- `decay ** 1.314` con exponente constante → una exponencial a `.kr` si la señal es lenta
  (grains `grainscity`, tras `2a66424`).
- Cadenas de ganancia con `MulAdd` (grains `grainscity`: `MulAdd(h.sum, -2/3, h)`).

### 2.4 CSE (subexpresiones comunes)

- Un `Lag.kr` por parámetro aunque se use en dos canales: guardar en var y reutilizar.
- `linexp`/`linlin` repetidos con los mismos argumentos: calcular una vez.
- `endL/endR` derivados de un único `BufSampleRate.kr(bufL)`.
- En `Select.ar`/`if` con ramas que comparten cálculo, sacarlo fuera.

### 2.5 Tasas `.kr` vs `.ar`, K2A/A2K

- `K2A.ar` sobre una señal que **ya** es `.ar` no hace nada: es un UGen regalado (ncoco quitó 8 en
  `gateSkip` y 6 en el `SendReply`).
- `A2K.kr` es necesario para mandar audio por OSC (`SendReply`), y se evita cuando el valor ya es `.kr`.
- Un `SendReply` a 30 Hz con 24 valores es barato; a 60 Hz duplica tráfico y trabajo en Lua: buscar la
  frecuencia mínima suficiente (§2.9).

### 2.6 Ramas inactivas

- `Select.ar(sel, [a, b])` **evalúa** las dos ramas: si una es cara (delay, FFT…), el coste está ahí
  aunque no suene. Con un conmutador lento es mejor **encender/apagar sinth enteros** (patrón de
  grains: `revRun` activa sólo la reverb elegida y apaga las demás, `engine_grains.sc` tras `2a66424`;
  `fxRun` con `tail` para rampas).
- `PauseSelf`/`gate` para nodos que se apagan solos (`twbounce`, `engine_twins.sc:149`).


### 2.7 Mover DSP pesado a un UGen C++ (patrón twins/grains, 2026-12)

Los commits grandes de optimización — twins `317daee` (2026-12-23) y grains `0166f0a` (2026-12-23) —
sustituyen decenas de `SynthDef` por un **plugin C++ compilado** (`.so` por arquitectura) y un
`SynthDef` de 2 UGens:

- twins: `SynthDef(\twvoice)` = `TwinVoice.ar(...)`, `SynthDef(\twfx)` = `TwinFx.ar(...)`
  (`engine_twins.sc:139-144`); el engine SC baja de 865 a **190 líneas**.
- grains: `SynthDef(\grainscore)` = `GrainsCore.ar(In.ar(inb), bus, mem)` + 2 salidas
  (`engine_grains.sc:227`), 273 líneas frente a 1360.
- Ventajas: `wireBufs`/`ugens`/bytes dejan de ser cuello; un nodo por concepto; parámetros por bus de
  control en vez de decenas de `set`.
- Coste: compilar y empaquetar por arquitectura (`lib/plugin/aarch64|armv7l|x86_64`) y comprobar en
  `alloc` que las clases existen:
  `if([\TwinVoice, \TwinFx].any({ |c| c.asClass.isNil })) { "...plugin classes missing...".error }`
  (`engine_twins.sc:129`; `engine_grains.sc:211`).
- **Cuándo merece la pena**: cuando el grafo es enorme (decenas de `SynthDef`) y la CPU del grid es el
  cuello real. Para ncoco (2 `SynthDef`, 815 UGens, `wireBufs` 44/64) **no** es necesario hoy.

### 2.8 Comandos compactos y OSC SC → Lua

- **Un `addCommand` por parámetro generado en bucle**, no copiado:
  `vk.do({ |k, i| this.addCommand(k, "f", { |m| s.sendMsg("/c_set", gbus.index + i, m[1]) }) })`
  (`engine_twins.sc:157`; igual en `engine_grains.sc:245-246`).
- **Comando hacia el UGen** en vez de hacia el Synth: `/u_cmd` con el índice del UGen
  (`engine_grains.sc:33`: `cmd { |...a| s.sendMsg("/u_cmd", core.nodeID, ix, *a) }`; `ix` =
  `def.children.detectIndex(...)`, `engine_grains.sc:228`). Evita declarar decenas de args.
- **Agrupar varios `set` en un bundle**: twins pasó de 2–3 `Synth.set` a
  `context.server.sendBundle(nil, [15, node, \k, v], [15, node2, \k, v])` (commit `4e5baab`).
- **No repetir lo que no cambia**: `OSCFunc` que sólo reenvía si el valor cambió
  (`if(msg[3] != last, { last = msg[3]; nornsAddr.sendMsg(...) })`, commit `4e5baab`).
- **Contadores monótonos como disparadores**: `bump { |v, k| count[k][v] = count[k][v] + 1; ^count[k][v] }`
  (`engine_twins.sc:41`).
- **Tokens de generación** para descartar operaciones asíncronas obsoletas: `tok`, `liveGen`, `gen[v]`
  (`engine_grains.sc:55`, `:93-114`; `engine_twins.sc:52`, `:112`).

### 2.9 Frecuencia de reporte OSC: nodo `report_rate`

twins y grains declaran `\report_rate` en el bus global (`engine_twins.sc:7`, `engine_grains.sc:8`) y
**Lua lo baja cuando no hace falta**:

- twins: `want = up and 6 or on > 0 and 60 or 15` (menú abierto / algo cargado / nada cargado) →
  `engine.report_rate(want)` sólo si cambia (`twins.lua:105-106`).
- grains: `engine.report_rate(up and 2 or 30)` al abrir/cerrar menú (`grains.lua:131`).

En ncoco **no existe** ese comando: `/update` sale de
`SendReply.kr(Impulse.kr(30), '/update', [...])` fijo dentro del `SynthDef` (`lib/Engine_Ncoco.sc:563`).
Con el menú de norns abierto, Lua sigue recibiendo 30 mensajes/s de 24 argumentos y ejecutando el
handler (`ncoco.lua:591-609`). Convertir la frecuencia en parámetro de nodo (`Impulse.kr(rate)`) es la
mejora natural y ya tiene patrón en los dos proyectos.

### 2.10 Estabilidad de audio y ciclo de vida

- **`Sanitize.ar` antes de escribir a un buffer**: un `NaN`/`inf` contamina la cinta para siempre (se
  relee). ncoco lo insertó en ambas escrituras (`BufWr`): 0 wireBufs extra, +2 UGens.
- **Guards `notNil` en `free`** (§1.7) y liberar también los `OSCFunc` (`rx.free`,
  `engine_twins.sc:187`; `engine_grains.sc:271`).
- **Validar antes de calcular** en handlers OSC: `type`, rango y `> 0` (ncoco `/buffer_info`,
  `ncoco.lua:614-623`).
- **`Condition`/`Sync` con timeout** para `getn` asíncronos, y `try` en los `fork` de carga para no dejar
  `want` colgado (`engine_twins.sc:54`, `engine_grains.sc:65`).

### 2.11 Medición real: `NcocoCore` antes / después (v3.07 → v3.10)

| Métrica | Límite | Antes (`2adae33`) | Ahora (`99f6792`+) | Margen ahora |
|---|---|---|---|---|
| `arg` | 255 | 64 | 64 | 191 |
| `var` | — | 167 | **124** | — |
| **slots (`arg + var`)** | **256** | 231 | **188** | **68 (26,6 %)** |
| `numUGens` (`children.size`) | — | 840 | **815** | — |
| `numConstants` | — | 61 | 63 | — |
| `numControls` / nombres | — | 376 / 89 | 376 / 89 | — |
| `wireBufs` | 64 | 44 | **44** | **20 (31,25 %)** |
| `asBytes.size` | 16 383 (inline) | 36 858 B | **35 978 B** | ruta `writeDefFile` + `/d_load` |
| `NcocoOut` (`wireBufs`) | 64 | 8 | 8 | 56 |

`scsynth` real carga el `.scsyndef` de `NcocoCore` con `-w 44` y falla con `-w 43`: confirma el recuento.


---

## 3. Catálogo práctico de optimización Lua (norns: Lua 5.3, **sin** LuaJIT)

### 3.0 Marco: por qué importa

Sin JIT, cada asignación de tabla, cada concatenación `"p"..i.."chaos"` y cada closure creada dentro de
un bucle es **basura real** que el GC incremental recorre en medio de los frames. En un `redraw()` a
30 fps, un objeto por iteración de bucle no se nota en una métrica, pero sí como micro‑tirón cuando el GC
barre en mitad de un gesto. La regla es: **lo que se repite 30 veces por segundo debe asignar 0**.

### 3.1 Caché de parámetros y de objetos (`params:get` es caro)

En norns, `params:get(id)` hace búsqueda en el parámetro + `map_value` y puede disparar acciones; para
leer en bucle hay que cachear:

- **twins** (`lib/utils.lua:5-26`): `U.obj(id)` memoriza la ficha `params.params[i]` (evita
  `params.lookup`); `U.get(id)` compara el valor crudo (`o.raw or o.value or o.selected`) y **sólo** llama
  a `o:get()` (que aplica la curva) si el crudo cambió. `U.set` escribe por la ficha cacheada.
- **grains** (`lib/gridui.lua:100-102`): cachea la ficha del parámetro en un array (`FXP[c]`) y usa
  `p:get_raw()` para medidores que sólo necesitan el valor crudo.
- Regla: `params:get` en bucles → una vez por frame, o cache; `params:lookup_param` nunca dentro de un
  bucle.

### 3.2 Alias local de funciones de librería

En Lua 5.3 `math.floor` es una **hash lookup** en la tabla `math`; `local floor = math.floor` al
principio del módulo convierte cada llamada en un acceso a upvalue. twins lo hace en todos los módulos
(`lib/params.lua:1-3`, `lib/control.lua:3`, `lib/ui.lua:3`, `twins.lua:58`), grains también
(`lib/params.lua:5-6`, `lib/store.lua:4`, `lib/gridui.lua:3`).

### 3.3 IDs y strings: precomputar todo lo que se repite

- `"p"..i.."chaos"` dentro de un `for` a 30 fps crea 6 cadenas por frame y obliga al interner a
  recorrerlas. Alternativa: una tabla `IDS[i] = { chaos = "p3chaos", shape = "p3shape", ... }` construida
  en `init` (o `{"p"..i.."chaos", ...}` precomputado). En ncoco ese patrón está en `ncoco.lua:303-307`,
  `lib/quantussy.lua:62-68`, `lib/ui.lua:374-379`, `lib/grid_nav.lua:505-517`.
- **Cadenas formateadas cacheadas**: `string.format("%.1f", v)` en `redraw()` asigna por frame
  (`lib/ui.lua:220-223`). Cachear por valor (`if v ~= last then s = fmt(v) end`) reduce a 0 asignaciones
  cuando el valor no cambia, y suele ser el elemento más caro del frame.
- twins además transforma ids por patrón con memoización (`U.mirror`, `lib/utils.lua:70-75`).

### 3.4 Zero-allocation en `redraw()`: op-buffers planos y LUT

Patrón de twins (`lib/ui.lua:9-74`), perfectamente trasladable:

1. **Array plano con `stride`** en vez de arrays paralelos: `b[i+1], b[i+2], b[i+3], b[i+4]` = `x,y,w,h`
   con `n = i + 4` (`R`, `:23`; `Tx`, `:20` con `stride 5`). Un solo `table` por capa en vez de 10.
2. **Reutilizar los buffers**: `flush()` recorre el array y **pone los contadores a 0** (`:46-74`); no
   se crea ni un objeto por frame.
3. **Doble buffer por región**: cada región tiene `cur` y `old`; `close(r)` compara `cur` con `old` y
   **si es idéntico no redibuja** (`:28-44`), e intercambia referencias (`r.cur, r.old = b, a`).
4. **LUT precomputadas**: `ENV[1..5]`, `FADE`, `SPOT` son tablas de 256 valores calculadas en carga
   (`:99-113`); el frame sólo indexa, no llama a `sin`/`exp`/`cos`.
5. **Convención de `screen.xxx` en locales**: `local level, box, fill = screen.level, screen.rect, screen.fill`
   al entrar en `flush()` (`:47`) evita 10+ lookups por primitiva.

En ncoco, `UI.update_histories` es O(1) por construcción (`lib/ui.lua:96-108`), pero `Q.draw` define
`local function draw_shape(...)` **dentro** del bucle de 6 pétalos (`lib/quantussy.lua:94`): 6 closures
por frame, 180/s a 30 fps. Sacarla fuera del bucle (sólo usa argumentos y `screen`) no cambia un pixel.

### 3.5 Redraw condicional y parcial

- twins (`twins.lua:101-132`): `tick()` decide; `ui.draw()` tiene su propio `dirty` por región; `redraw()`
  sólo se llama en estados especiales (carga, instalador, presets).
- grains (`grains.lua:77-147`): `T.dirty` global + `T.dirty` por voz (`v.dirty`) y **redibujado parcial**:
  `View.draw(V, T.sel, T.blink, now, true)` sólo cuando una voz cambió (`:140-146`).
- grains escalona el trabajo caro: `if n % 2 == 0 then ...` (mitad de los frames) y `if n % 4 == 2 then
  Roll.step(now)` (`grains.lua:107-114`); `Voices.step(now, n % 4 == 0)`.
- `screen.update()` empuja el framebuffer completo: si nada cambió, no llamarlo es el mayor ahorro por
  frame.

### 3.6 Grid: delta + histéresis + presupuesto + round-robin

`grains/lib/gridui.lua:62-138` es el mejor patrón de los dos repos:

- **delta con histéresis**: `d = abs(led[j] - sent[j])`; sólo se manda `g:led` si `d >= HYST` (0.75) o
  `d >= BIG` (2) (`:127-130`);
- **presupuesto por frame**: `NBIG = 24`, `NSMALL = 16` (`:8`), de modo que un cambio masivo no satura
  el bus USB;
- **escaneo round-robin**: `scan` avanza y `p = (p + span) % N` (`:120-138`), reparte el refresco en
  varios frames;
- **cache de fichas de parámetro** (`FXP`) y `get_raw` (`:100-102`);
- **reset de sentinelas** al cambiar de tamaño: `sent[k] = -99` para forzar repintado completo
  (`:52-57`);
- `if not dirty then return end` antes de cualquier trabajo (`:118`).

ncoco (`lib/grid_nav.lua:433-558`) ya hace **delta** (`GridNav.cache[x][y] ~= b`, `:540`) y llama
`g:refresh()` siempre por seguridad (comentario `:545-554`). Lo que falta es **presupuesto/histéresis**
y sacar del bucle lo que no cambia por celda: `util.time()` se llama dentro de cada celda
(`:455`, `:467`, `:470`, `:511`), `params:get("rec"..side)` y `"flip"..side` concatenan cadenas por
frame (`:505`, `:517`), y las **24 celdas** `jack`/`p_jack` (18 + 6, mapa en `:86-107`) hacen un bucle de
12 fuentes cada una (`:492-497`): 288 iteraciones por frame a 15 fps (~4 300/s).


### 3.7 Clocks, metros y corrutinas

- **Un `metro` para la UI con contador de frames**, no un metro por cosa: twins `metro.init(tick, 1/60)`
  (`twins.lua:206`) y grains `metro.init(frame, 1/T.FPS)` (`grains.lua:219`).
- **Parar y limpiar el `event`**: twins encapsula `U.start/U.stop` con `pcall(m.stop, m)` y
  `m.event = nil` (`lib/utils.lua:50-57`) para que un metro muerto no se quede con la referencia viva.
- **`pairs` en tablas dispersas**, nunca `ipairs` (ncoco `ncoco.lua:921-927`; twins/grains usan tablas
  con huecos en `lfo`/`voices`).
- **`clock.run` bajo demanda**: crear una corrutina por pulsación es aceptable si es corta y se limpia
  (`grid_nav.lua:273-279` para snapshots; `:315-320` para doble clic), pero conviene no dejar ninguna sin
  referencia: en `cleanup()` se cancelan por id (`ncoco.lua:925-928`). Cuando la corrutina sólo duerme y
  hace una comprobación, un `metro` reutilizado evita crear el objeto.
- **`cleanup()` completa** (patrón twins `twins.lua:210-219`, grains `grains.lua:223-231`):
  `T.dead = true` (bloquea el frame), `timer:stop()`, `osc.event = nil`, `clock.tempo_change_handler = nil`,
  `clock.transport.* = nil`, `grid.cleanup`/`grid.remove`, `m:cleanup()` de los módulos, restaurar params
  y `store.settings()`. Un `osc.event` que sobrevive al script es la fuente clásica de "zombi" que sigue
  imprimiendo tras cambiar de script.

### 3.8 Secuenciadores: O(1) por tick

- No escanear toda la lista en cada tick. Mantener un **cursor** (índice del próximo evento según el
  playhead) y avanzar sólo los eventos con `dt < playhead`. Coste amortizado O(1) por evento disparado.
- No ordenar en caliente. `table.sort(s.data, function(a,b) ... end)` (`lib/grid_nav.lua:229`):
  (a) crea un closure por evento grabado, (b) es O(n log n) sobre hasta 10 000 eventos, (c) se ejecuta
  **en cada pulsación** mientras el secuenciador está grabando. Alternativas: insertar en posición
  ordenada (búsqueda binaria + `table.insert`), o marcar `dirty` y ordenar una vez al cerrar la
  grabación.
- `table.remove(t, 1)` en un historial es O(n): usar índice circular (`head = head % n + 1`), como hace
  ncoco en `G.trail_head`/`G.scope_head` (`lib/ui.lua:98-108`).

### 3.9 OSC Lua: umbrales de cambio y streams que no repintan

- **Redraw a 60 fps con presupuesto**: la pantalla OLED acepta 60 Hz en norns-skuld (y en hardware
  depende del bus SPI). Subir `screen_metro.time` de 1/30 a 1/60 solo es seguro cuando el frame es
  **zero-alloc** (índices precomputados, cadenas cacheadas, sin closures por celda); si no, duplicar la
  tasa duplica la basura del GC. El grid se queda en `1/15`: el bus USB de monome no da más.
- **Coalescer por umbral**: enviar sólo si el valor cambió lo suficiente:
  `if abs(g - sent[v]) > g * 1e-4 + 1e-7 then sent[v] = g engine.volume(v, g) end`
  (`twins.lua:93-98`), `if abs(pos*100 - pushed[v]) >= 0.34` (`twins.lua:155-157`).
- **No forzar redraw por streams de alta frecuencia**: grains marca `T.dirty` sólo si el path no es
  `/grains/state` ni `/grains/live` (`grains.lua:204`).
- **Bajar `report_rate`** cuando el menú está abierto o no hay audio (§2.9).
- **Truncado defensivo**: ncoco comprueba `#args < 24` y avisa (`ncoco.lua:593-595`), y usa `or 0` en
  todas las lecturas (`:596-607`).

### 3.10 Almacenamiento: atomicidad, formato, migración

- **Escritura atómica**: `.tmp` → `pcall(tab.save)` → `os.rename` → limpieza del `.tmp`
  (`lib/storage.lua:29-49`). Un corte a mitad nunca deja el `_data.lua` truncado.
- **Lectura protegida**: `pcall(tab.load)` y, si falla, no tocar estado (`lib/storage.lua:132-138`).
- **Serializador barato** (grains `lib/store.lua:37-59`): construir una tabla de trozos y hacer **un**
  `table.concat` + **un** `f:write`; números con `%.17g` (`:47`), cadenas con `%q` (`:49`), `NaN` → `0` e
  `inf` → `1e999` (`:47`). Evita cientos de `f:write` y la corrupción por `tostring` de no finitos.
- **Lectura en sandbox**: `pcall(loadfile(path, "t", {}))` (grains `lib/store.lua:61-64`) con entorno
  vacío: no ejecuta código arbitrario aunque el archivo esté editado a mano.
- **Migración / compatibilidad**: rellenar parámetros ausentes con `FILL` (`lib/store.lua:73-88`),
  renombrar campos viejos (`if t.rev_kind == nil and t.rev_type then t.rev_kind = KIND[t.rev_type] end`,
  `:134`), y **no** serializar estado de runtime (ncoco: excluye `press_time` y `double_click_timer`,
  `lib/storage.lua:80-92`).
- **Throttle de escritura**: escribir sólo si algo cambió (`if diff then write(PATH, t) end`,
  grains `lib/store.lua:122-130`).
- **I/O fuera del bucle de audio**: los WAV los escribe SuperCollider (`write_tape`, `Buffer.write`),
  no Lua; y las cargas grandes se escalonan con `clock.run` (`lib/storage.lua:234`).

### 3.11 Checklist anti‑tirón (30 segundos por revisión)

1. ¿Hay `function`/closure dentro de un bucle que corre a 15–60 fps? → sacarla.
2. ¿Hay `"x"..i.."y"` dentro de un bucle por frame? → tabla de ids precomputada.
3. ¿Hay `string.format` por frame? → cachear por valor.
4. ¿`params:get` por celda/pétalo/voz? → una vez por frame o caché con valor crudo.
5. ¿`table.sort`/`table.remove(x,1)` en caliente? → inserción ordenada / índice circular.
6. ¿Se llama `screen.update()` aunque nada cambió? → dirty flag.
7. ¿La rejilla manda `g:led` sin presupuesto ni histéresis? → patrón grains (§3.6).
8. ¿`report_rate` fijo cuando el menú está abierto? → bajarlo (§2.9).
9. ¿`cleanup()` deja `osc.event`, `metro` o `clock` vivos? → patrón §3.7.
10. ¿El guardado de estado puede truncar el archivo? → `.tmp` + rename (§3.10).


---

## 4. Aplicación a ncoco (estado real)

**Aplicado en la rama `fix/stability-and-storage` (v3.10-OPT)**: puntos **1, 2, 3, 4, 5 y 6** de la
tabla de abajo, más el refresco de pantalla a **60 fps** (`screen_metro.time = 1/60`; `grid_metro` sigue
en `1/15`, que es el límite real del bus USB). **Descartados por decisión del autor** para no tocar
motor SC, temporización de secuencias ni formato de PSETs: **7** (secuenciador), **8** (`report_rate`),
**9** (dirty flag en `redraw`; se prefirió subir la tasa a 60 fps) y **10** (serializador propio de
storage).

Cómo se aplicaron 5 y 6 (por si hay que replicarlo en otro script):

- `local now = util.time()` una vez al principio de `GridNav.redraw`; las celdas comparan contra `now`.
- `REC_KEYS = {"rec1","rec2"}` / `FLIP_KEYS = {"flip1","flip2"}`: literales indexados por `obj.id`.
- **Cache de columnas activas**: `GridNav.patch_cols[dst]` guarda SOLO las fuentes con aporte no nulo
  en `G.patch[src][dst]`. Los importes se leen siempre de `G.patch`, así que subir/bajar un valor
  (0.5 ↔ 1.0) se ve al instante; solo un cambio **cero ↔ no cero** exige invalidar. Se invalida en
  todas las escrituras de `G.patch` (`grid_nav.lua`, `ncoco.lua` enc/key/snap_apply, `Storage.load`
  vía `Storage.on_patch_change`) y `reset_cache()` la rehace igualmente cada ~5 s como red de seguridad.
- Cubierto por `tools/verify_fix_lua_opt.lua` (estructura + comportamiento de la cache ejecutando el
  `grid_nav` real + 0 alloc en `Q.draw`), y la identidad de píxeles/LEDs por `verify_p12_otros`,
  `verify_p14_pixels` y una comparación directa viejo-vs-nuevo de `Q.draw` (1499 ops idénticas) y de
  `GridNav.redraw` (40 frames, 5 escenarios de foco, LEDs idénticos).

Estado de partida: `ncoco` v3.10, `fix/stability-and-storage`. Lo que **ya** tiene y no hay que repetir:
delta de LEDs con caché (`lib/grid_nav.lua:540`), historiales O(1) (`lib/ui.lua:96-108`), escritura
atómica y lectura con `pcall` (`lib/storage.lua:29-49`, `:132-138`), `Sanitize.ar` en las escrituras a
cinta, sample rate dinámico, `free` con guards, y el motor SC optimizado (`wireBufs` 44/64, 188 slots).

Candidatos, ordenados por relación ganancia/riesgo (impacto = cuánto se nota en directo; riesgo = cuánto
puede cambiar el comportamiento musical):

| # | Dónde | Qué | Impacto | Riesgo | Notas |
|---|---|---|---|---|---|
| 1 | `lib/quantussy.lua:52-94` | Sacar `draw_shape` fuera del bucle `for i=1,6` (hoy 1 closure por pétalo y frame = 180 closures/s a 30 fps) | Medio (GC) | **Muy bajo** | la función sólo usa sus argumentos y `screen` |
| 2 | `lib/quantussy.lua:62-68` | Precomputar ids por pétalo (`ids[i].chaos/shape/range/f_lfo/f_aud`) en vez de `"p"..i.."chaos"`; hoy 24 concatenaciones + 24 `params:get` por frame | Medio | Bajo | misma tabla que ya usa `ncoco.lua:303-307` |
| 3 | `lib/ui.lua:220-223` | Cachear los 3 `string.format` de `draw_main` por valor | Bajo‑Medio | Muy bajo | idem `draw_petal_inspector` (`:384-387`) |
| 4 | `lib/ui.lua:135` | `params:get("petal_polarity")` se consulta en cada `draw_scope`; leerlo una vez por frame y pasar el 8º argumento `bipolar` | Bajo | Muy bajo | `bipolar` ya es parámetro |
| 5 | `lib/grid_nav.lua:433-544` | Hoist de `local now = util.time()` (4 llamadas por celda: `:455`, `:467`, `:470`, `:511`), ids `"rec"..side`/`"flip"..side` precomputados (`:505`, `:517`) y presupuesto por frame tipo grains (§3.6) | Medio | Bajo | el delta ya existe |
| 6 | `lib/grid_nav.lua:491-499` | Energía de las 24 celdas jack/p_jack: 12 fuentes × 24 = 288 iteraciones/frame a 15 fps. Precomputar por destino la lista de fuentes activas (`patch_cols[dst]`), recalcularla sólo al cambiar `G.patch` | Medio | Bajo‑Medio | resultado debe ser idéntico |
| 7 | `ncoco.lua:475-481` + `lib/grid_nav.lua:229` | Secuenciador: `trigger_window` O(n) por tick (30 Hz) y `table.sort` con closure por evento grabado → cursor + inserción ordenada | Medio‑Alto con muchas notas | **Medio** (toca temporización) | validar con `verify_p24_sequencer_load.lua` + hardware; medir antes con <100 eventos |
| 8 | `ncoco.lua:591-609` + `Engine_Ncoco.sc:563` | `report_rate` configurable (§2.9): bajar `/update` a 2–6 Hz con el menú abierto (`Impulse.kr(rate)` desde bus) | **Alto** | Medio (motor nuevo) | re‑verificar límites SC; ajustar umbral de "OSC parado" (`G.last_osc_time`) |
| 9 | `ncoco.lua:897-916` | `redraw()` a 30 Hz sin dirty: `screen.clear()` + redibujo completo + `screen.update()` siempre → dirty por cambios reales | **Alto** (bus pantalla + CPU) | Bajo‑Medio | cubrir popups, flash de snapshots y heartbeat; patrón en `grains.lua:77-147` |
| 10 | `lib/storage.lua` | Ya atómico. Opcional: serializador propio (`table.concat` + `%.17g`) y `loadfile` sandbox | Bajo | Medio (formato) | sólo si `tab.save` da problemas |

Prioridad recomendada en una sola pasada: **1 → 2 → 3 → 4 → 5 → 6 → 9 → 8 → 7 → 10**.
1–6 son refactor mecánico y verificable con `tools/verify_*.lua`; 7 y 8 exigen prueba en hardware antes
de tocar `main`. Riesgo global: **bajo** para 1–6 y 9; **medio** en 7 y 8.


---

## 5. Referencias rápidas

**SuperCollider / motor**
- Límites: `thirdparty/supercollider/include/server/SC_WorldOptions.h:39-49`;
  `thirdparty/supercollider/lang/LangSource/PyrParseNode.cpp:207`, `:1216`, `:3777-3784`, `:3789`;
  `NornsSkuld/resources/sc/SCClassLibrary/Common/Control/Server.sc:68-76`;
  `NornsSkuld/resources/sc/SCClassLibrary/Common/Audio/SynthDef.sc:589-614`;
  `thirdparty/supercollider/server/scsynth/SC_GraphDef.cpp:757-924`, `:905-906`.
- norns-skuld: `NornsSkuld/SkuldEngine.cpp:700-743` (buses/buffers/nodos/pool RT), `:702` (sample rate).
- ncoco: `lib/Engine_Ncoco.sc:161-168` (sr + buffers), `:428-429` (`BufSampleRate`), `:554-558`
  (`Sanitize`), `:563` (`SendReply` 30 Hz), `:672-796` (comandos), `:810-821` (`free`).

**twins** (`synthi/twins`, main `6c46114`)
- `lib/utils.lua:5-26` (caché `obj`/`get`), `:50-57` (`start`/`stop`), `:70-85` (mirror, watch);
  `lib/ui.lua:9-74` (op-buffers planos, doble buffer, flush), `:99-113` (LUT);
  `twins.lua:101-132` (tick/redraw), `:105-106` (`report_rate`), `:155-157` (umbral OSC),
  `:210-219` (`cleanup`);
  `lib/engine_twins.sc:37-41` (`vset`/`gset`/`bump`), `:69-75` (buffer temporal), `:129` (check plugin),
  `:139-154` (`SynthDef` + `Synth.tail`), `:156-159` (comandos en bucle y `/c_setn`), `:186-189` (`free`);
  commits `4e5baab` (sendBundle + dedupe OSC), `317daee` (plugin C++), `e9ab835` (peakBuf temporal).

**grains** (`synthi/grains`, main `8c62256`)
- `lib/gridui.lua:8` (histéresis/presupuesto), `:52-57` (reset sentinela), `:62-138` (redraw con
  round-robin), `:100-102` (caché `FXP` + `get_raw`);
  `grains.lua:77-147` (redraw parcial + trabajo escalonado), `:131` (`report_rate`), `:204` (dirty por
  path), `:223-231` (`cleanup`);
  `lib/store.lua:37-64` (serializador + `loadfile` sandbox), `:73-96` (`FILL`/migración), `:122-130`
  (escritura con diff), `:134` (migración de campo);
  `lib/engine_grains.sc:33` (`/u_cmd`), `:37` (`drop`), `:55-91` (tokens + carga), `:215-225` (bus único
  y `/c_fill`), `:227-228` (`GrainsCore` + `ix`), `:245-249` (comandos en bucle, `/c_setn`), `:270-271`
  (`free`); commits `2a66424` (`BufDelayC`/`BufDelayL` con buffers preasignados, `revRun` con una sola
  reverb activa, `grainscity`), `0166f0a` (plugin C++).

**ncoco** (`fix/stability-and-storage`, v3.10)
- `lib/grid_nav.lua:203-233` (debounce/registro), `:433-558` (redraw de rejilla);
  `ncoco.lua:297-330` (snapshots), `:470-504` (secuenciador), `:591-609` (handler OSC), `:818-820`
  (`screen_metro`), `:897-916` (`redraw`), `:918-929` (`cleanup`);
  `lib/quantussy.lua:52-94`; `lib/ui.lua:96-108`, `:135`, `:189-226`, `:373-391`;
  `lib/storage.lua:29-49`, `:80-92`, `:132-154`, `:234`.

---

*Fin de la guía.*

uno, compila en el otro; no hay deriva entre plataformas.
