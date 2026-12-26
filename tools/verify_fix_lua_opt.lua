-- v3.10 OPT: verificacion de las optimizaciones Lua de la rama
-- fix/stability-and-storage (puntos 1-6 de la auditoria de twins/grains).
--  1-2 quantussy: draw_shape fuera del bucle e ids de parametro precomputados
--  3-4 ui: cadenas cacheadas por valor y petal_polarity una vez por frame
--  5-6 grid_nav: reloj cacheado, claves rec/flip y cache de columnas activas
--  +   ncoco: screen_metro a 1/60 (grid_metro sigue en 1/15)
-- La identidad de pixeles se comprueba en verify_p12_otros / verify_p14_pixels.

local fails = 0
local function check(name, cond, detail)
  if cond then print("  ok   " .. name)
  else print("  FALLA " .. name .. (detail and ("  -- " .. detail) or "")); fails = fails + 1 end
end
local function read(p) local f = assert(io.open(p, 'r')); local s = f:read('*a'); f:close(); return s end
local function count(s, plain)
  local n, i = 0, 1
  while true do
    local a, b = s:find(plain, i, true)
    if not a then break end
    n = n + 1; i = b + 1
  end
  return n
end
local function slice(s, frommark, tomark)
  local a = s:find(frommark, 1, true); if not a then return '' end
  local b = s:find(tomark, a + 1, true) or (#s + 1)
  return s:sub(a, b - 1)
end
-- quita comentarios de linea (-- ...) para que los recuentos miren CODIGO
local function nocomment(s)
  local out = {}
  for line in (s .. '\n'):gmatch('([^\n]*)\n') do
    local cut = nil
    for i = 1, #line - 1 do
      if line:sub(i, i + 1) == '--' then cut = i; break end
    end
    out[#out + 1] = cut and line:sub(1, cut - 1) or line
  end
  return table.concat(out, '\n')
end

local qsrc   = read('lib/quantussy.lua')
local uisrc  = read('lib/ui.lua')
local navsrc = read('lib/grid_nav.lua')
local ncsrc  = read('ncoco.lua')
local stsrc  = read('lib/storage.lua')
local pssrc  = read('lib/param_set.lua')

print("1. quantussy: draw_shape fuera del bucle e ids precomputados")
local qdraw = slice(qsrc, 'function Q.draw(G)', '\nreturn Q')
check("draw_shape NO se define dentro de Q.draw", qdraw:find('function draw_shape', 1, true) == nil,
      "habria una closure nueva por petalo y por frame")
check("draw_shape es local de modulo con shape y chaos como args",
      qsrc:find('local function draw_shape(x, y, sz, angle, level, audio_mode, shape, chaos)', 1, true) ~= nil)
check("PETAL_PARAM_IDS se construye al cargar el modulo",
      qsrc:find('local PETAL_PARAM_IDS = {}', 1, true) ~= nil and
      qsrc:find('PETAL_PARAM_IDS[i] = {', 1, true) ~= nil)
check("Q.draw ya no concatena \"p\"..i..", qdraw:find('"p"..i', 1, true) == nil)
check("Q.draw indexa PETAL_PARAM_IDS[i]", qdraw:find('PETAL_PARAM_IDS[i]', 1, true) ~= nil)
check("las 2 llamadas a draw_shape pasan shape y chaos",
      count(qdraw, 'is_audio, shape, chaos') == 2)


print("2. ui: cadenas cacheadas y petal_polarity una vez por frame")
check("fmt_cached con tablas paralelas (sin tablas por entrada)",
      uisrc:find('local fmt_val, fmt_str = {}, {}', 1, true) ~= nil and
      uisrc:find('local function fmt_cached(', 1, true) ~= nil)
local main = slice(uisrc, 'function UI.draw_main(G)', 'function UI.draw_dest_inspector')
check("draw_main usa fmt_cached en las 3 lecturas (E1/E2/E3)",
      count(main, 'fmt_cached("e1_') == 1 and count(main, 'fmt_cached("e2_') == 1 and
      count(main, 'fmt_cached("e3_') == 1)
check("draw_main ya no llama string.format", main:find('string.format', 1, true) == nil,
      "quedaria una asignacion de string por frame")
check("petals_bipolar existe y lee petal_polarity",
      uisrc:find('local function petals_bipolar()', 1, true) ~= nil and
      uisrc:find('return (params:get("petal_polarity") or 1) == 2', 1, true) ~= nil)
local petal = slice(uisrc, 'function UI.draw_petal_inspector', 'function UI.draw_env_inspector')
check("draw_petal_inspector lee bipolar y lo pasa a draw_scope",
      petal:find('local bipolar = petals_bipolar()', 1, true) ~= nil and
      petal:find('UI.draw_scope(G,id,10,20,108,25,1,bipolar)', 1, true) ~= nil)
local patchm = slice(uisrc, 'function UI.draw_patch_menu', '\nreturn UI')
check("draw_patch_menu pasa bipolar explicito (solo id <= 6)",
      patchm:find('UI.draw_scope(G,src,30,48,68,10,math.abs(val),bipolar)', 1, true) ~= nil)
check("draw_scope CONSERVA el fallback con bipolar == nil",
      uisrc:find('if bipolar == nil then', 1, true) ~= nil and
      uisrc:find('(id <= 6) and ((params:get("petal_polarity") or 1) == 2)', 1, true) ~= nil)

print("3. grid_nav: reloj cacheado, claves rec/flip y cache de columnas")
local redraw = nocomment(slice(navsrc, 'function GridNav.redraw(G, g)', '\nreturn GridNav'))
check("redraw lee el reloj una vez (local now = util.time())",
      redraw:find('local now = util.time()', 1, true) ~= nil)
check("dentro de redraw quedan 2 lecturas de util.time() (now + last_redraw)",
      count(redraw, 'util.time()') == 2, "encontradas " .. count(redraw, 'util.time()'))
check("REC_KEYS / FLIP_KEYS precomputadas con los NOMBRES REALES",
      navsrc:find('local REC_KEYS  = { "recL",  "recR"  }', 1, true) ~= nil and
      navsrc:find('local FLIP_KEYS = { "flipL", "flipR" }', 1, true) ~= nil,
      "rec1/rec2 NO existen en norns: son recL/recR (param_set.lua:205)")
check("esos nombres son los que registra param_set.lua",
      pssrc:find('params:add_binary("rec"..s', 1, true) ~= nil and
      pssrc:find('local s = (i==1) and "L" or "R"', 1, true) ~= nil)
check("redraw usa REC_KEYS[id] / FLIP_KEYS[id] y no concatena",
      redraw:find('params:get(REC_KEYS[id])', 1, true) ~= nil and
      redraw:find('params:get(FLIP_KEYS[id])', 1, true) ~= nil and
      redraw:find('"rec"..side', 1, true) == nil and redraw:find('"flip"..side', 1, true) == nil)
check("redraw usa la cache de columnas activas",
      redraw:find('patch_cols_for(G, obj.id)', 1, true) ~= nil and
      navsrc:find('local function patch_cols_for(G, dst)', 1, true) ~= nil)
check("reset_cache invalida la cache (red de seguridad)",
      slice(navsrc, 'function GridNav.reset_cache()', '\n-- [v3.03]'):find('GridNav.patch_cols = {}', 1, true) ~= nil)
check("grid_nav invalida en sus escrituras de G.patch (>= 4)",
      count(navsrc, 'GridNav.invalidate_patch_cache()') >= 4,
      "encontradas " .. count(navsrc, 'GridNav.invalidate_patch_cache()'))
check("Storage.on_patch_change es opcional y se dispara tras cargar",
      stsrc:find('Storage.on_patch_change = nil', 1, true) ~= nil and
      stsrc:find('if Storage.on_patch_change then Storage.on_patch_change() end', 1, true) ~= nil)
check("ncoco lo engancha y lo llama en snap_apply",
      ncsrc:find('Storage.on_patch_change = GridNav.invalidate_patch_cache', 1, true) ~= nil and
      slice(ncsrc, 'function G.snap_apply', 'function G.snap_save'):find('GridNav.invalidate_patch_cache()', 1, true) ~= nil)

print("4. ncoco: pantalla a 60 fps, grid a 15 Hz")
check("screen_metro.time = 1/60", ncsrc:find('screen_metro.time = 1/60', 1, true) ~= nil)
check("grid_metro.time sigue en 1/15", ncsrc:find('grid_metro.time = 1/15', 1, true) ~= nil)
check("no queda ningun screen_metro a 1/30", ncsrc:find('screen_metro.time = 1/30', 1, true) == nil)


print("5. Cache de columnas activas: se usa y se invalida (EJECUTADO)")
-- Se ejecuta el grid_nav real con un G minimo y una rejilla falsa que apunta
-- los g:led. La cache guarda PERTENENCIA (src con entrada en G.patch[src][dst]);
-- los importes se leen siempre de G.patch.
local H = dofile('tools/harness.lua')
local saved_include = _G.include
_G.include = function() return {} end
local GridNav = assert(loadfile('lib/grid_nav.lua'))()

local G = { grid_map = {}, focus = {}, patch = {}, sources_val = {},
            SPEED_TABLE = {0.25, 0.5, 1.0, 2.0, 4.0, 8.0, 16.0},
            coco = { {real_speed=1.0, pos=0}, {real_speed=1.0, pos=0} },
            sequencers = {}, snapshots = {}, snap_timers = {} }
for s = 1, 12 do
  G.patch[s] = {}
  for d = 1, 24 do G.patch[s][d] = 0.0 end
  G.sources_val[s] = 0.2 * s
end
GridNav.init_map(G)
-- [GUARD] params ESTRICTO durante el redraw: solo acepta los ids que el grid
-- puede pedir de verdad. Un "rec1"/"rec2" hardcodeado revienta aqui igual que
-- revento en norns-skuld ("invalid paramset index: rec1" en matron.log).
local real_get = H.params.get
local ALLOWED = { recL = true, recR = true, flipL = true, flipR = true }
H.params.get = function(self, k)
  if not ALLOWED[k] then error("invalid paramset index: " .. tostring(k)) end
  return real_get(self, k)
end
-- led_at devuelve el brillo VIGENTE en (x,y) tras el redraw: si el LED no se
-- reenvia (cache de grid = sin cambio) devuelve el ultimo valor enviado.
local vigente = {}
local really = { led = function(_, x, y, b) vigente[x] = vigente[x] or {}; vigente[x][y] = b end,
                 refresh = function() end }
local function led_at(x, y)
  GridNav.redraw(G, really)
  return (vigente[x] or {})[y]
end
-- dst 7 (jack) esta en x=2,y=3 (ver init_map). sources_val[src] = 0.2*src.
G.patch[1][7] = 0.5
local b1 = led_at(2, 3)                       -- energy 0.1 -> floor(0.5)=0 -> b=1
check("jack dst=7 con 1 fuente a 0.5 -> brillo 1", b1 == 1, "obtenido " .. tostring(b1))
G.patch[1][7] = 1.0
local b2 = led_at(2, 3)                       -- energy 0.2 -> 1 -> b=2 (sin invalidar)
check("subir el importe se ve SIN invalidar (importes en vivo)", b2 == 2,
      "obtenido " .. tostring(b2))
G.patch[2][7] = 1.0                           -- fuente NUEVA con cache caliente
local b3 = led_at(2, 3)
check("fuente nueva no entra hasta invalidar (la cache se usa de verdad)",
      b3 == b2, "obtenido " .. tostring(b3))
GridNav.invalidate_patch_cache()
local b4 = led_at(2, 3)                       -- energy 0.2 + 0.4 = 0.6 -> 3 -> b=4
check("invalidate_patch_cache() la incorpora de inmediato", b4 == 4,
      "esperado 4, obtenido " .. tostring(b4))
G.patch[3][7] = 1.0
local b5 = led_at(2, 3)
check("sin invalidar sigue igual (b=4)", b5 == 4, "obtenido " .. tostring(b5))
GridNav.reset_cache()                         -- lo que hace redraw cada 75 frames
local b6 = led_at(2, 3)                       -- energy 0.6 + 0.6 = 1.2 -> 6 -> b=7 clip
check("reset_cache() invalida la cache (red de seguridad de ~5 s)", b6 == 7,
      "esperado 7, obtenido " .. tostring(b6))
_G.include = saved_include
H.params.get = real_get

print("6. Zero-alloc en regimen: Q.draw no asigna")
local noop = {}
for _, n in ipairs{ 'level','save','restore','translate','rotate','rect','pixel','fill',
                    'stroke','move','line','circle','text','text_center','text_right' } do
  noop[n] = function() end
end
_G.screen = noop
local Q = assert(loadfile('lib/quantussy.lua'))()
local G2 = { sources_val = {} }
for i = 1, 12 do G2.sources_val[i] = 0.1 * i end
for i = 1, 6 do
  H.set_param('p' .. i .. 'chaos', 0.3); H.set_param('p' .. i .. 'shape', 1)
  H.set_param('p' .. i .. 'range', 1);    H.set_param('p' .. i .. 'f_lfo', 100)
  H.set_param('p' .. i .. 'f_aud', 300)
end
H.semilla(7)
for f = 1, 20 do H.fake_time = 1 + f * 0.01; Q.draw(G2) end   -- calentar
collectgarbage('collect'); collectgarbage('stop')
local k0 = collectgarbage('count')
for f = 1, 200 do H.fake_time = 2 + f * 0.01; Q.draw(G2) end
local k1 = collectgarbage('count')
collectgarbage('restart')
local dq = k1 - k0
check("200 frames de Q.draw con GC parado: crecimiento < 4 KB", dq < 4,
      string.format("%.1f KB", dq))

if fails > 0 then
  print("RESULTADO: " .. fails .. " fallos")
  os.exit(1)
end
print("RESULTADO: optimizaciones Lua presentes, cache del grid correcta y ~0 alloc/frame")
