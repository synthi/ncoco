-- verify_fix_ncoco.lua -- ejecuta ncoco.lua real en el banco headless:
--   2. /buffer_info actualiza solo tape_len_L o tape_len_R segun args[1],
--      validando que la duracion sea numerica y > 0.
--   3. snap_capture/snap_apply guardan y restauran base_speed de cada COCO.
--   4. on_grid_key se recoloca al reasignar g en recover_grid/grid.add y
--      grid.remove limpia el handler; estado inicial sin grid = no adjunto.

package.path = './?.lua;' .. package.path
local H = dofile('tools/harness.lua')

_G._path = { audio = '/tmp/ncoco_fix_ncoco/audio/', data = '/tmp/ncoco_fix_ncoco/data/' }

local params = _G.params
function params:add_separator() end
function params:add_binary() end
function params:add_trigger() end
function params:hide() end
function params:show() end
function params:default() end

_G.controlspec = { new = function(minval, maxval, warp, step, default, units)
  return { minval = minval, maxval = maxval, default = (default ~= nil and default or minval) }
end }
_G._menu = { rebuild_params = function() end }

-- grid falso con 4 vports reales (tablas persistentes, como en norns)
local vports = {}
for i = 1, 4 do vports[i] = { device = nil } end
_G.grid = {
  connect = function(n) return vports[n or 1] end,
  add = nil,
  remove = nil,
}

-- clock.run: captura SOLO la primera corrutina de init() para ejecutarla
-- despues a mano; el resto devuelve ids sin arrancar nada.
local init_coro, clock_calls = nil, 0
local run_after_capture = false
_G.clock.run = function(f)
  clock_calls = clock_calls + 1
  if not run_after_capture and init_coro == nil then
    init_coro = f
    return 1
  end
  return clock_calls
end
_G.clock.cancel = function() end
_G.clock.sleep = function() end

local orig_include = _G.include
local cap_G, cap_GridNav = nil, nil
_G.include = function(path)
  local mod = orig_include(path)
  if path:find('globals') then cap_G = mod end
  if path:find('grid_nav') then cap_GridNav = mod end
  return mod
end

local ok_load, err_load = pcall(dofile, 'ncoco.lua')
print("== 0. carga de ncoco.lua ==")
print(ok_load and "  ok   ncoco.lua carga" or ("FALLA ncoco.lua: " .. tostring(err_load)))
local G = cap_G
local init_ok, init_err = true, nil
if ok_load then init_ok, init_err = pcall(init) end
print(init_ok and "  ok   init() ejecuta" or ("FALLA init(): " .. tostring(init_err)))
if ok_load and init_ok and init_coro then
  -- ejecutar el cuerpo de init para que se definan grid.add/grid.remove,
  -- osc.event ya esta definido, y G.loaded quede true.
  run_after_capture = true
  local ok_body, err_body = pcall(init_coro)
  print(ok_body and "  ok   cuerpo diferido de init() ejecuta" or ("FALLA init body: " .. tostring(err_body)))
end
_G.include = orig_include

if not (ok_load and init_ok and G and cap_GridNav) then
  print("RESULTADO: no se pudo cargar ncoco.lua")
  os.exit(1)
end
check('ncoco.lua carga', ok_load)
check('init() ejecuta', init_ok)

print("== 2. /buffer_info actualiza solo el canal indicado ==")
do
  H.set_param('tape_len', 8.0)
  H.set_param('tape_len_L', 8.0)
  H.set_param('tape_len_R', 8.0)
  osc.event('/buffer_info', { 1, 3.5 }, '')
  check('canal 1 -> tape_len_L = 3.5', H.params:get('tape_len_L') == 3.5, tostring(H.params:get('tape_len_L')))
  check('canal 1 NO toca tape_len_R', H.params:get('tape_len_R') == 8.0, tostring(H.params:get('tape_len_R')))
  check('canal 1 NO toca el legacy tape_len', H.params:get('tape_len') == 8.0, tostring(H.params:get('tape_len')))

  osc.event('/buffer_info', { 2, 5.25 }, '')
  check('canal 2 -> tape_len_R = 5.25', H.params:get('tape_len_R') == 5.25)
  check('canal 2 NO toca tape_len_L', H.params:get('tape_len_L') == 3.5)

  osc.event('/buffer_info', { 1, 0 }, '')
  osc.event('/buffer_info', { 1, -3 }, '')
  osc.event('/buffer_info', { 1, 'nan' }, '')
  osc.event('/buffer_info', { 1, nil }, '')
  check('duracion 0/negativa/no numerica se ignora', H.params:get('tape_len_L') == 3.5)

  osc.event('/buffer_info', { 3, 4.0 }, '')
  check('canal invalido se ignora', H.params:get('tape_len_L') == 3.5 and H.params:get('tape_len_R') == 5.25)

  osc.event('/buffer_info', { 1, 999 }, '')
  check('duracion se acota a 60s', H.params:get('tape_len_L') == 60.0, tostring(H.params:get('tape_len_L')))
  osc.event('/buffer_info', { 1, 0.001 }, '')
  check('duracion se acota a 0.1s', H.params:get('tape_len_L') == 0.1, tostring(H.params:get('tape_len_L')))
end

print("== 3. snapshots guardan/restauran base_speed por COCO ==")
do
  G.coco[1].base_speed = 1.5
  G.coco[2].base_speed = 0.75
  H.set_param('speedL', 1.7)
  H.set_param('speedR', 0.8)
  local snap = G.snap_capture()
  check('snap_capture guarda base_speed L', snap.transport.base_speedL == 1.5)
  check('snap_capture guarda base_speed R', snap.transport.base_speedR == 0.75)

  G.coco[1].base_speed = 1.0
  G.coco[2].base_speed = 1.0
  G.snap_apply(snap)
  check('snap_apply restaura base_speed L', G.coco[1].base_speed == 1.5)
  check('snap_apply restaura base_speed R', G.coco[2].base_speed == 0.75)
  check('snap_apply aplica speedL', H.params:get('speedL') == 1.7)
  check('snap_apply aplica speedR', H.params:get('speedR') == 0.8)
end

print("== 4. teclas del grid tras reconexion y grid.remove ==")
do
  local key_calls = {}
  cap_GridNav.key = function(G_, g_, x, y, z)
    key_calls[#key_calls + 1] = { G = G_, g = g_, x = x, y = y, z = z }
  end
  G.loaded = true

  check('el vport inicial tiene handler de teclas', type(vports[1].key) == 'function')

  -- reconexion: el dispositivo aparece en el vport 3
  H.fake_time = 100.0
  vports[3].device = { port = 3, name = 'grid' }
  pcall(_G.recover_grid, 'test')
  check('recover_grid coloca .key en la vport nueva', type(vports[3].key) == 'function')
  if type(vports[3].key) == 'function' then vports[3].key(4, 5, 1) end
  check('la tecla de la vport nueva llega a GridNav.key', #key_calls == 1,
        '#calls=' .. #key_calls)
  if #key_calls >= 1 then
    local c = key_calls[1]
    check('usa la g reenganchada (vport 3)', c.g == vports[3])
    check('pasa x,y,z correctos', c.x == 4 and c.y == 5 and c.z == 1)
  end

  check('grid.add y grid.remove existen', type(_G.grid.add) == 'function' and type(_G.grid.remove) == 'function')

  -- grid.remove limpia el handler de su vport
  _G.grid.remove({ port = 3 })
  check('grid.remove limpia .key de su vport', vports[3].key == nil)

  -- grid.add engancha el handler en la vport del dispositivo
  vports[4].device = { port = 4, name = 'grid' }
  _G.grid.add({ port = 4 })
  check('grid.add coloca .key en la vport nueva', type(vports[4].key) == 'function')
  vports[4].key(1, 2, 0)
  check('la tecla tras grid.add llega a GridNav.key', #key_calls == 2, '#calls=' .. #key_calls)
  if #key_calls >= 2 then
    local c = key_calls[2]
    check('grid.add usa la vport 4', c.g == vports[4])
  end

  -- estado inicial sin grid: nunca hubo dispositivo => no adjunto
  local src = io.open('ncoco.lua'):read('*a')
  check('grid_was_attached se inicializa segun los vports reales',
        src:match('local grid_was_attached = %(GridNav%.find_device_port%(%) ~= nil%)') ~= nil)
end

H.done()

