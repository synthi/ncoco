# ncoco
A cocoquantus inspired instrument for Norns + grid

**Versión: 3.10** — desde v3.01 todos los archivos comparten el mismo número de
versión. `NCOCO_VERSION` en `ncoco.lua` es la fuente autoritativa.

## Documentación

- `docs/NCOCO_ANATOMY.md` — anatomía del instrumento y deuda técnica conocida.
- `docs/NORNS_DEVELOPMENT_GUIDE.md` — trampas de norns/SC y cómo evitarlas.
- `docs/BIT_MODES_FINDINGS.md` — los 4 modos de cuantización, con su nivel de verificación.

## Tests

Se ejecutan con `lua` pelado, sin norns: cada uno monta su propio stub.

Van en `test/` **a propósito**: norns lista como scripts todo `.lua` que cuelga
de `dust/code/<carpeta>/`, y solo se salta las carpetas `lib`, `data`, `crow`,
`test` y `docs` (`lua/core/menu/select.lua` de monome/norns:
`grep -Ev "/(lib|data|crow|test|docs)/"`; el port de Skuld lo replica en
`core/menu/select.lua:73-74`). Con la carpeta llamada `tools` los 24 `verify_*`
y el `harness` salían en el SELECT del norns al instalar con `;install`
(`dust/code/ncoco/tools/verify_...`): parecían scripts y ensuciaban la lista.
En `test/` no aparecen y se siguen lanzando igual desde la raíz del repo:

```sh
# Documento / estructura
lua test/verify_v302_unified.lua     # versiones unificadas + cleanup() segura
lua test/verify_p30_groups.lua       # los 4 grupos declaran los params que tienen
lua test/verify_p22_grupo_coco.lua   # el grupo COCO declara 17 params
lua test/verify_p8_matrix.lua        # la matriz hace 288 llamadas OSC

# Grid y congelado
lua test/verify_p23_grid_freeze.lua  # detectores del congelado del grid
lua test/verify_p28_heartbeat.lua    # el latido diagnostica y ya no parpadea
lua test/verify_p26_snap_taps.lua    # toques seguidos no borran snapshots

# Controles
lua test/verify_p27_keys.lua         # K2/K3 por pantalla (rec COCO 1 / 2)
lua test/verify_p13_order.lua        # orden de los destinos
lua test/verify_p13_speed.lua        # rango de velocidad
lua test/verify_p29_petals.lua       # bipolar + T&H: defaults, presupuesto y dibujo

# Interfaz
lua test/verify_p14_inspector.lua    # dibujo del inspector de destinos
lua test/verify_p14_pixels.lua       # píxeles del inspector
lua test/verify_p12_textfit.lua      # nada se pisa en pantalla
lua test/verify_p12_umbral.lua       # dibujo de los umbrales
lua test/verify_p12_scope.lua        # dibujo del scope

# Secuenciadores
lua test/verify_p24_sequencer_load.lua # el load conserva referencias
```

`verify_p12_otros.lua` **no** se ejecuta suelto: necesita una referencia anterior
para comparar (`lua test/verify_p12_otros.lua --old <ruta>`). Es una limitación
del propio test, no un fallo del proyecto. 
