-- verify_fix_storage.lua -- fixes de storage:
--   1. Storage.load rellena la matriz 12x24 completa y manda 24 update_matrix
--      (una por destino), limpiando modulaciones del PSET anterior.
--   3. Storage guarda/restaura base_speed y speed por COCO, y las longitudes
--      L/R independientes (el legacy tape_len solo se usa en datos antiguos).
--   6. _data.lua se escribe de forma atomica (.tmp + os.rename) y no serializa
--      press_time ni double_click_timer; tab.load va protegido con pcall.

local fails = 0
local function check(name, cond, detail)
  if cond then print("  ok   " .. name)
  else print("FALLA " .. name .. (detail and ("  -- " .. detail) or "")); fails = fails + 1 end
end

local ROOT = "/tmp/ncoco_fix_storage_test"
os.execute("rm -rf '" .. ROOT .. "' && mkdir -p '" .. ROOT .. "/data/ncoco' '" .. ROOT .. "/audio/ncoco'")
_G._path = { data = ROOT .. "/data/", audio = ROOT .. "/audio/" }

_G.util = {
  time = function() return 100.0 end,
  clamp = function(x, a, b) return math.max(a, math.min(b, x)) end,
  linlin = function(x, a, b, c, d) return c + (x - a) * (d - c) / (b - a) end,
  file_exists = function() return true end,
  make_dir = function(p) os.execute("mkdir -p '" .. p .. "'") end,
}

local engine_calls = {}
_G.engine = setmetatable({}, { __index = function(_, k)
  return function(...) engine_calls[#engine_calls + 1] = { k, ... } end
end })

local pvals, psets = {}, {}
_G.params = {
  get = function(_, k) return pvals[k] end,
  set = function(_, k, v) pvals[k] = v; psets[#psets + 1] = { k, v } end,
}
local function reset_params(over)
  pvals = { tape_len = 8.0, tape_len_L = 8.0, tape_len_R = 8.0,
            speedL = 1.0, speedR = 1.0, speed_offsetL = 0.0, speed_offsetR = 0.0 }
  if over then for k, v in pairs(over) do pvals[k] = v end end
  psets = {}
end
local function param_was_set(k, v)
  for _, p in ipairs(psets) do
    if p[1] == k and (v == nil or p[2] == v) then return true end
  end
  return false
end

_G.clock = { run = function() return 1 end, sleep = function() end, cancel = function() end }

local fixtures = {}
local last_save_file, last_save_data, save_writes = nil, nil, 0
local save_mode, load_mode = "ok", "ok"
_G.tab = {
  save = function(tbl, filename)
    if save_mode == "throw" then error("boom") end
    if save_mode == "error" then return "disk full" end
    local f, err = io.open(filename, "wb")
    if not f then return err end
    save_writes = save_writes + 1
    f:write("return {marker=" .. save_writes .. "}\n")
    f:close()
    last_save_file, last_save_data = filename, tbl
    return nil
  end,
  load = function(file)
    if load_mode == "throw" then error("corrupt data") end
    if load_mode == "nilerr" then return nil, "cannot parse" end
    return fixtures[file]
  end,
}

local Storage = dofile('lib/storage.lua')

local function new_G()
  local G = { patch = {}, dest_gains = {}, sequencers = {}, snapshots = {}, active_snapshot = 0,
              coco = { { base_speed = 1.0 }, { base_speed = 1.0 } } }
  for s = 1, 12 do
    G.patch[s] = {}
    for d = 1, 24 do G.patch[s][d] = 0.5 end
  end
  for d = 1, 24 do G.dest_gains[d] = 1.0 end
  for i = 1, 4 do
    G.sequencers[i] = { data = {}, state = 0, playhead = 0, last_cpu_time = 0, start_time = 0, duration = 0 }
  end
  return G
end

local sc_updates, sc_filled_ok = {}, true
local SC = {
  update_matrix = function(dst, G)
    sc_updates[#sc_updates + 1] = dst
    if G.patch[12][24] ~= 0.0 then sc_filled_ok = false end
  end,
  update_dest_gains = function() end,
}
local F1 = Storage.get_filename(1)

print("== 1. Storage.load rellena la matriz completa y limpia SC ==")
do
  local G = new_G()
  sc_updates, sc_filled_ok = {}, true
  fixtures[F1] = { patch = { [1] = { [2] = 0.5 } } }
  Storage.load(G, SC, 1)
  check("update_matrix se llama una vez por destino (24)", #sc_updates == 24, "#=" .. #sc_updates)
  local seen, dup = {}, false
  for _, d in ipairs(sc_updates) do
    if seen[d] then dup = true end
    seen[d] = true
  end
  check("destinos 1..24 exactos y sin duplicados", not dup and #seen == 24)
  check("la matriz ya estaba llena en cada update_matrix", sc_filled_ok)
  check("valor presente conservado", G.patch[1][2] == 0.5)
  check("cero en el resto de la matriz (12x24)", (function()
    local n = 0
    for s = 1, 12 do for d = 1, 24 do
      if (s ~= 1 or d ~= 2) and G.patch[s][d] ~= 0.0 then n = n + 1 end
    end end
    return n == 0
  end)())
  check("se limpia una modulacion vieja (p.ej. 3->7)", G.patch[3][7] == 0.0)
end

print("== 3. base_speed/speed y longitudes independientes en Storage ==")
do
  local G = new_G()
  reset_params({ speed_offsetL = 0.1, speed_offsetR = 0.2 })
  fixtures[F1] = { base_speeds = { 1.5, 0.75 }, speeds = { 1.7, 0.8 } }
  Storage.load(G, SC, 1)
  check("base_speed L restaurado", G.coco[1].base_speed == 1.5)
  check("base_speed R restaurado", G.coco[2].base_speed == 0.75)
  check("speedL guardado reaplicado", pvals.speedL == 1.7)
  check("speedR guardado reaplicado", pvals.speedR == 0.8)

  local G2 = new_G()
  reset_params({ speed_offsetL = 0.1, speed_offsetR = 0.2 })
  fixtures[F1] = { base_speeds = { 1.5, 0.75 } }
  Storage.load(G2, SC, 1)
  check("fallback base+offset L", math.abs(pvals.speedL - 1.6) < 1e-9)
  check("fallback base+offset R", math.abs(pvals.speedR - 0.95) < 1e-9)

  local G3 = new_G()
  reset_params()
  fixtures[F1] = { tape_len_l = 4.0, tape_len_r = 12.0, tape_len = 6.0 }
  Storage.load(G3, SC, 1)
  check("tape_len_L restaurado", pvals.tape_len_L == 4.0)
  check("tape_len_R restaurado (distinto)", pvals.tape_len_R == 12.0)
  check("legacy tape_len NO se usa si hay L/R", not param_was_set("tape_len"))

  local G4 = new_G()
  reset_params()
  fixtures[F1] = { tape_len = 9.0 }
  Storage.load(G4, SC, 1)
  check("dato antiguo con solo tape_len se migra", param_was_set("tape_len", 9.0))
end

print("== 6. Storage.save atomico y sin campos de runtime ==")
do
  local G = new_G()
  reset_params({ speedL = 1.25, speedR = 0.9 })
  G.coco[1].base_speed = 1.5; G.coco[2].base_speed = 0.5
  G.sequencers[1].data = { { x = 1, y = 2, z = 1, dt = 0.1 } }
  G.sequencers[1].press_time = 123.456
  G.sequencers[1].double_click_timer = 789
  G.sequencers[1].state = 3; G.sequencers[1].duration = 2.5; G.sequencers[1].step = 4

  local final = Storage.get_filename(1)
  save_mode, last_save_file, last_save_data = "ok", nil, nil
  Storage.save(G, 1)

  check("tab.save recibe la ruta .tmp, no la final",
        last_save_file == final .. ".tmp", tostring(last_save_file))
  local f = io.open(final, "r")
  local content = f and f:read("*a")
  if f then f:close() end
  check("el archivo final existe tras el rename", content ~= nil and content:match("marker=") ~= nil)
  local tf = io.open(final .. ".tmp", "r")
  check("el .tmp ya no queda", tf == nil)
  if tf then tf:close() end

  local d = last_save_data
  check("press_time NO se serializa", d.sequencers[1].press_time == nil)
  check("double_click_timer NO se serializa", d.sequencers[1].double_click_timer == nil)
  check("datos reales del secuenciador se conservan",
        d.sequencers[1].data and #d.sequencers[1].data == 1 and d.sequencers[1].duration == 2.5)
  check("base_speeds guardados", d.base_speeds[1] == 1.5 and d.base_speeds[2] == 0.5)
  check("speeds guardados", d.speeds[1] == 1.25 and d.speeds[2] == 0.9)

  local before = content
  local ok1 = pcall(function() save_mode = "error"; Storage.save(G, 1) end)
  local f2 = io.open(final, "r"); local after1 = f2 and f2:read("*a"); if f2 then f2:close() end
  check("error de tab.save no lanza error", ok1)
  check("error de tab.save deja intacto el archivo final", after1 == before)

  local ok2 = pcall(function() save_mode = "throw"; Storage.save(G, 1) end)
  local f3 = io.open(final, "r"); local after2 = f3 and f3:read("*a"); if f3 then f3:close() end
  check("excepcion de tab.save la atrapa pcall", ok2)
  check("excepcion de tab.save deja intacto el archivo final", after2 == before)

  local G5 = new_G()
  fixtures[F1] = nil
  local ok3 = pcall(function()
    load_mode = "throw"
    Storage.load(G5, SC, 1)
  end)
  load_mode = "nilerr"
  local ok4 = pcall(function() Storage.load(G5, SC, 1) end)
  load_mode = "ok"
  check("tab.load con excepcion no revienta", ok3)
  check("tab.load que devuelve nil no revienta", ok4)
  check("G no se toca con archivo corrupto", G5.patch[1][1] == 0.5)
end

print("")
if fails > 0 then
  print("RESULTADO: " .. fails .. " fallos")
  os.exit(1)
end
print("RESULTADO: storage verificado")


