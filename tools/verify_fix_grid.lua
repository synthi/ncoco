-- verify_fix_grid.lua -- fixes de lib/grid_nav.lua:
--   6a. El brillo de petalos/coco_out se acota a 0..15 antes de g:led.
--   6b. El release de un secuenciador sin press previo no revienta
--       (util.time() - nil) y el gesto de mantener >1s sigue borrando igual.

package.path = './?.lua;' .. package.path
local H = dofile('tools/harness.lua')

local nav = dofile('lib/grid_nav.lua')

local function build_G()
  local G = {
    grid_map = {}, sources_val = {}, focus = {}, patch = {}, sequencers = {},
    coco = {
      { gate_rec = 0, gate_flip = 0, gate_skip = 0, real_speed = 1.0 },
      { gate_rec = 0, gate_flip = 0, gate_skip = 0, real_speed = 1.0 },
    },
    snapshots = {}, active_snapshot = 0,
    SPEED_TABLE = { 0.002, 0.25, 0.5, 1.0, 1.5, 2.0, 3.0 },
  }
  for s = 1, 12 do
    G.patch[s] = {}
    for d = 1, 24 do G.patch[s][d] = 0 end
    G.sources_val[s] = 0
  end
  nav.init_map(G)
  return G
end

print("== 6a. clamp del brillo antes de g:led ==")
do
  local G = build_G()
  -- fuera de rango: 2.0 -> linlin(0,1,6,15,2) = 24; -1.5 -> 20 (con abs)
  G.sources_val[1] = 2.0
  G.sources_val[2] = -1.5
  local leds = {}
  local g = {
    led = function(_, x, y, b) leds[#leds + 1] = { x = x, y = y, b = b } end,
    refresh = function() end,
  }
  nav.redraw(G, g)
  local by_pos = {}
  local max_b = -1
  for _, l in ipairs(leds) do
    by_pos[l.x .. "," .. l.y] = l.b
    if l.b > max_b then max_b = l.b end
  end
  check("se pintan los 128 LEDs", #leds == 128, "#=" .. #leds)
  check("petal 1 (7,1) saturado? queda en 15, no en 24", by_pos["7,1"] == 15, tostring(by_pos["7,1"]))
  check("petal 2 (10,1) con -1.5 queda en 15, no en 20", by_pos["10,1"] == 15, tostring(by_pos["10,1"]))
  check("ningun LED supera 15", max_b <= 15, "max=" .. tostring(max_b))
end

print("== 6b. release de secuenciador sin press y gesto >1s ==")
do
  local G = build_G()
  local s = { data = { { x = 1, y = 2, z = 1, dt = 0.2 } },
              state = 2, playhead = 0, start_time = 0, duration = 1.0, step = 1 }
  G.sequencers[1] = s

  H.fake_time = 100.0
  local ok = pcall(nav.key, G, nil, 13, 1, 0, false)
  check("release sin press no lanza error", ok)
  check("no cambia el estado ni borra datos", s.state == 2 and #s.data == 1)

  -- gesto intencional: mantener >1s y soltar => borra
  s.state = 0; s.data = {}; s.press_time = nil; s.double_click_timer = nil
  H.fake_time = 200.0
  nav.key(G, nil, 13, 1, 1, false)
  check("press en vacio arranca grabacion", s.state == 1)
  H.fake_time = 201.5
  nav.key(G, nil, 13, 1, 0, false)
  check("mantener >1s y soltar SIGUE borrando (gesto intacto)",
        s.state == 0 and #s.data == 0)

  -- mantener <1s no borra
  H.fake_time = 300.0
  nav.key(G, nil, 13, 1, 1, false)
  H.fake_time = 300.3
  nav.key(G, nil, 13, 1, 0, false)
  check("soltar antes de 1s no borra", s.state == 1, "state=" .. tostring(s.state))
end

print("")
H.done()
