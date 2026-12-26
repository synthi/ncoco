-- verify_fix_params.lua -- params:bang() reejecuta TODAS las acciones.
-- Las macros global_vol, tape_len (legacy) y speed_offset no deben pisar
-- valores individualizados (vol_l/vol_r, tape_len_L/R, speedL/R) cuando se
-- reaplican con el MISMO valor que ya tenian.

local fails = 0
local function check(name, cond, detail)
  if cond then print("  ok   " .. name)
  else print("FALLA " .. name .. (detail and ("  -- " .. detail) or "")); fails = fails + 1 end
end

-- controlspec minimo
_G.controlspec = { new = function(minval, maxval, warp, step, default, units)
  return { minval = minval, maxval = maxval, warp = warp, step = step,
           default = (default ~= nil and default or minval), units = units }
end }

-- paramset falso con la misma semantica que usa ncoco
local P = { list = {}, by_id = {} }
local function reg(p) P.by_id[p.id] = p; P.list[#P.list + 1] = p; return p end
function P:add_control(id, name, spec)
  reg({ id = id, name = name, kind = "control",
        value = (spec and spec.default) or 0, action = function() end })
end
function P:add_option(id, name, options, default)
  reg({ id = id, name = name, kind = "option", options = options,
        value = default or 1, action = function() end })
end
function P:add_binary(id, name, behavior, default)
  reg({ id = id, name = name, kind = "binary", value = default or 0,
        action = function() end })
end
function P:add_trigger(id, name)
  reg({ id = id, name = name, kind = "trigger", value = 0, action = function() end })
end
function P:add(tbl)
  if type(tbl) == "table" and tbl.id then
    reg({ id = tbl.id, name = tbl.name or tbl.id, kind = "file", value = 0,
          action = function() end })
  end
end
function P:add_group() end
function P:add_separator() end
function P:set_action(id, fn)
  local p = self.by_id[id]
  if p then p.action = fn end
end
function P:hide() end
function P:show() end
function P:lookup_param(id) return self.by_id[id] end
function P:get(id)
  local p = self.by_id[id]
  return p and p.value or nil
end
function P:set(id, v, silent)
  local p = self.by_id[id]
  assert(p, "param desconocido: " .. tostring(id))
  if p.value == v then return end
  p.value = v
  if not silent then p.action(v) end
end
function P:delta(id, d) self:set(id, (self:get(id) or 0) + d) end
function P:bang()
  -- norns: reejecuta la accion de cada param con su valor actual
  for _, p in ipairs(self.list) do
    if p.kind ~= "trigger" and p.kind ~= "file" then p.action(p.value) end
  end
end
_G.params = P

_G.engine = setmetatable({}, { __index = function() return function() end end })
_G.util = {
  linlin = function(x, a, b, c, d) return c + (x - a) * (d - c) / (b - a) end,
  clamp = function(x, a, b) return math.max(a, math.min(b, x)) end,
}
_G._path = { audio = "/tmp/", data = "/tmp/" }
_G._menu = { rebuild_params = function() end }
local SC = setmetatable({}, { __index = function() return function() end end })
local _16n = { set_inverted = function() end }
local G = { coco = { { base_speed = 1.0 }, { base_speed = 2.0 } } }

local Params = dofile('lib/param_set.lua')
Params.init(SC, G, _16n)

print("== 1. global_vol no pisa vol_l/vol_r individuales al hacer bang ==")
check("defaults 1.0", P:get("global_vol") == 1.0 and P:get("vol_l") == 1.0 and P:get("vol_r") == 1.0)
P:set("global_vol", 0.8)
check("cambiar global_vol SI propaga", P:get("vol_l") == 0.8 and P:get("vol_r") == 0.8)
P:set("vol_l", 0.4); P:set("vol_r", 0.9)
P:bang()
check("bang conserva vol_l=0.4 (PSET/16n)", P:get("vol_l") == 0.4, tostring(P:get("vol_l")))
check("bang conserva vol_r=0.9", P:get("vol_r") == 0.9, tostring(P:get("vol_r")))
P:set("global_vol", 0.7)
check("volver a cambiar global_vol propaga", P:get("vol_l") == 0.7 and P:get("vol_r") == 0.7)

print("== 2. tape_len legacy no pisa tape_len_L/R al hacer bang ==")
check("defaults 8.0", P:get("tape_len") == 8.0 and P:get("tape_len_L") == 8.0 and P:get("tape_len_R") == 8.0)
P:set("tape_len_L", 4.0); P:set("tape_len_R", 12.0)
P:bang()
check("bang conserva tape_len_L=4", P:get("tape_len_L") == 4.0, tostring(P:get("tape_len_L")))
check("bang conserva tape_len_R=12", P:get("tape_len_R") == 12.0, tostring(P:get("tape_len_R")))
P:set("tape_len", 6.0)
check("cambiar tape_len SI propaga a ambos", P:get("tape_len_L") == 6.0 and P:get("tape_len_R") == 6.0)
P:set("tape_len_L", 3.0); P:set("tape_len_R", 11.0)
P:bang()
check("un segundo bang no resetea a 6", P:get("tape_len_L") == 3.0 and P:get("tape_len_R") == 11.0)

print("== 3. speed_offset no destruye speedL/R al hacer bang ==")
P:set("speed_offsetL", 0.1)
check("offset L se aplica con base_speed=1.0 -> 1.1", P:get("speedL") == 1.1, tostring(P:get("speedL")))
P:set("speed_offsetR", -0.2)
check("offset R se aplica con base_speed=2.0 -> 1.8", P:get("speedR") == 1.8, tostring(P:get("speedR")))
P:set("speedL", 1.75)   -- valor exacto de un PSET / ajuste manual
G.coco[1].base_speed = 1.5  -- base restaurado por Storage.load
P:set("speedR", 0.95)
G.coco[2].base_speed = 0.9
P:bang()
check("bang no reaplica speed_offsetL (speedL sigue 1.75)", P:get("speedL") == 1.75, tostring(P:get("speedL")))
check("bang no reaplica speed_offsetR (speedR sigue 0.95)", P:get("speedR") == 0.95, tostring(P:get("speedR")))
P:set("speed_offsetL", 0.2)
check("mover el offset usa el base_speed restaurado (1.5+0.2)", math.abs(P:get("speedL") - 1.7) < 1e-9,
      tostring(P:get("speedL")))

print("")
if fails > 0 then
  print("RESULTADO: " .. fails .. " fallos")
  os.exit(1)
end
print("RESULTADO: guardas de params verificadas")
