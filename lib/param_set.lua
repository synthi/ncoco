-- lib/param_set.lua v3.10
-- v3.10: bump de version de la rama fix/stability-and-storage (ver CHANGELOG v3.10 en ncoco.lua).
-- v3.07: SE ELIMINA el parametro "Petal S&H/T&H" (decision del autor): la salida
--   retentiva de los petalos es siempre Track & Hold. GLOBALS baja de 9 a 8.
--   Los PSET existentes no se rompen: el parametro desaparece del menu y ya no
--   se consulta.
-- CHANGELOG v3.05 (GLOBALS declaraba 7 y contiene 9):
-- 1. FIX: los dos params estrenados en v3.04 ("Petal Polarity" y "Petal
--    S&H/T&H") quedaban FUERA del grupo GLOBALS y aparecian sueltos al final
--    del menu de norns. No habia ningun error: el param funciona igual, solo
--    salia en el sitio equivocado.
-- 2. CAUSA: el segundo argumento de params:add_group(nombre, N) es el NUMERO
--    de params que van dentro, NO un indice. Al anadir params hay que subirlo.
-- 3. TERCERA VEZ que pasa en este proyecto: v2.14 (16n_orient), v3.00
--    ("Volume 2" dentro de COCO) y ahora. Los dos primeros se parchearon a
--    mano; ahora hay un guard generico para los CUATRO grupos en
--    tools/verify_p30_groups.lua, que cuenta los params entre add_group.
-- 4. Sin efecto en presets: el conteo es solo presentacion del menu. Ningun
--    param cambia de id ni de indice, asi que los PSET siguen valiendo.
-- FIX v3.00:
-- 1. B7: the 4th Bits option "μ-law" -> "u-law". The norns builtin 6x13 font has
--    NO glyph for U+03BC (GREEK SMALL LETTER MU) — only ASCII 32..126. The
--    UTF-8 bytes (0xCE 0xBC) render as nothing, so the menu showed "-law".
--    The label is display-only: params store the option INDEX (1..4), never
--    the string, so renaming cannot invalidate existing presets.
-- CLEANUP v3.00 FASE 1:
-- 2. RENAME "u-law" -> "12bit" in the Bits menu: index 2 sent bitDepth 12,
--    which the engine quantized as plain 12-bit linear, not mu-law. No index
--    moved, so existing presets keep their meaning. mu-law returns in Fase 2.
-- CHANGELOG v2.20:
-- 1. REPLACE: "NICAM" -> "SBC" (Sub-Band Coding). Eliminado param nicam_bits (SBC es hardcoded 10+5).
-- CHANGELOG v2.14:
-- 1. FIX: GLOBALS group count 6->7 (16n_orient was falling outside).
-- CHANGELOG v2.08:
-- 1. NEW: "16n Orientation" param (Normal/Inverted) in GLOBALS.
-- 2. RENAME: "12bit" label changed to "μ-law" (SC interprets bitDepthL==12 as μ-law).

-- CHANGELOG v2.07:
-- 1. RENAME: "DFM1" label renamed to "Analog" in DJ Filter.
-- 2. TWEAK: Default gain 0.32 (was 0.15).
-- CHANGELOG v2.04:
-- 1. NEW: Added 'DJ Filter Type' option (Classic/DFM1) in GLOBALS.
-- CHANGELOG v2.01:
-- 1. META: Version bump to 2.01 (project-wide alignment).
-- CHANGELOG v9005:
-- 1. NEW: Added 'bleed_routing' (Pre/Post Filter) option.
-- fix load file message in sc
-- tweaked defaults

local Params = {}

function Params.init(SC, G, _16n)
  params:add_separator("Ncoco")
  
  -- [v3.07] 8, no 9. GLOBALS contiene: Master Vol, Monitor Level, Global Chaos,
  -- Tape Drift, Bleed Routing, DJ Filter Type, 16n Orientation y Petal Polarity.
  -- En v3.07 se elimino "Petal S&H/T&H", asi que el grupo baja de 9 a 8. Lo
  -- vigila tools/verify_p30_groups.lua: si anades un param aqui, sube el numero.
  params:add_group("GLOBALS", 8)
  -- [fix] global_vol es una macro que escribe vol_l/vol_r. params:bang()
  -- reejecuta TODAS las acciones; si se reaplica con el mismo valor despues
  -- de cargar un PSET pisaria unos vol_l/vol_r distintos. Solo propaga cuando
  -- el valor cambia de verdad.
  local last_global_vol = 1.0
  params:add_control("global_vol", "Master Vol", controlspec.new(0, 2, "lin", 0, 1))
  params:set_action("global_vol", function(x)
    if x == last_global_vol then return end
    last_global_vol = x
    params:set("vol_l", x); params:set("vol_r", x)
  end)
  
  params:add_control("monitor_vol", "Monitor Level", controlspec.new(0, 1.2, "lin", 0, 1.0))
  params:set_action("monitor_vol", function(x) SC.set_monitor_level(x) end)
  
  params:add_control("global_chaos", "Global Chaos", controlspec.new(0, 1, "lin", 0, 0.11))
  params:set_action("global_chaos", function(x) SC.set_global_chaos(x) end)
  
  params:add_control("tape_drift", "Tape Drift", controlspec.new(0, 1, "lin", 0.0001, 0.42))
  params:set_action("tape_drift", function(x) engine.driftAmt(x * 0.01) end)

  -- [NEW] Bleed Routing
  params:add_option("bleed_routing", "Bleed Routing", {"Pre-Filter", "Post-Filter"}, 1)
  params:set_action("bleed_routing", function(x) engine.bleedPost(x-1) end)

  -- [v2.07] DJ Filter Type: Classic (original LPF/HPF) or Analog
  params:add_option("dj_filter_type", "DJ Filter Type", {"Classic", "Analog"}, 1)
  params:set_action("dj_filter_type", function(x)
    engine.dj_filter_type(x-1)
    _menu.rebuild_params()
  end)

  -- 16n Fader Orientation (Normal/Inverted)
  params:add_option("16n_orient", "16n Orientation", {"Normal", "Inverted"}, 1)
  params:set_action("16n_orient", function(x) _16n.set_inverted(x == 2) end)

  -- [v3.04] Polaridad de los 6 petalos (global). Abs = comportamiento de v3.03
  -- (rampa rectificada). Bipolar = rampa con signo, el acoplamiento del anillo pasa
  -- a ser bidireccional y el "cero" es una envolvente 50/50 en vez de un pulso.
  params:add_option("petal_polarity", "Petal Polarity", {"Abs", "Bipolar"}, 1)
  params:set_action("petal_polarity", function(x) SC.set_petal_polarity(x-1) end)

  -- [v3.07] "Petal S&H/T&H" SE ELIMINA (decision del autor). El modo Sample &
  -- Hold desaparece y la salida retentiva de los 6 petalos es SIEMPRE Track &
  -- Hold: sigue la fuente durante la primera mitad del ciclo y mantiene el
  -- ultimo valor en la segunda (reloj 50/50 sobre la fase del propio petal).
  -- El motor ya no tiene p_gate, asi que no queda nada que conmutar desde aqui.

  params:add_group("TAPE OPS", 7)
  params:add_option("tape_target", "Target", {"Left", "Right", "Both"}, 3)
  
  params:add_control("tape_len_L", "Loop Length L", controlspec.new(0.01, 60, "exp", 0, 8.0, "s"))
  params:set_action("tape_len_L", function(x) engine.loopLenL(x) end)
  
  params:add_control("tape_len_R", "Loop Length R", controlspec.new(0.01, 60, "exp", 0, 8.0, "s"))
  params:set_action("tape_len_R", function(x) engine.loopLenR(x) end)
  
  -- [fix] tape_len es el control legacy (oculto). Su accion tampoco debe
  -- reaplicarse en params:bang() sobre unas tape_len_L/R distintas cargadas
  -- de un PSET: solo propaga al cambiar de valor. Su default es 8.0.
  local last_tape_len = 8.0
  params:add_control("tape_len", "Loop Length (Legacy)", controlspec.new(0.1, 60, "lin", 0.1, 8.0))
  params:set_action("tape_len", function(x) 
     if x == last_tape_len then return end
     last_tape_len = x
     params:set("tape_len_L", x)
     params:set("tape_len_R", x)
  end)
  params:hide("tape_len")
  
  params:add_trigger("save_tape", "Save New Tape")
  params:set_action("save_tape", function() if params.action_write then params.action_write() end end)
  
  params:add{type="file", id="load_tape", name="Load Tape", path=_path.audio, action=function(path) 
    -- [FIX] Security check: Ignore folders and non-audio files
    if path and path ~= "cancel" and path ~= "" and string.sub(path, -1) ~= "/" then
       -- Check extension
       if string.find(string.lower(path), "%.wav") or string.find(string.lower(path), "%.aif") then
           local t = params:get("tape_target")
           if t==1 or t==3 then engine.read_tape(1, path) end 
           if t==2 or t==3 then engine.read_tape(2, path) end 
       end
    end
  end}
  
  params:add_trigger("clear_tape", "Clear Tape")
  params:set_action("clear_tape", function() 
    local t = params:get("tape_target")
    if t==1 or t==3 then engine.clear_tape(0) end
    if t==2 or t==3 then engine.clear_tape(1) end
  end)

  -- 2. COCO CHANNEL STRIPS
  -- [fix] speed_offset es una macro sobre speedL/R. Igual que global_vol: en
  -- params:bang() no debe reaplicarse si el offset no ha cambiado, o pisaria
  -- la velocidad cargada de un PSET (o ajustada a mano). El base_speed se
  -- persiste/restaura en Storage y snapshots.
  local last_speed_offset = { L = 0.0, R = 0.0 }
  for i=1, 2 do
    local s = (i==1) and "L" or "R"
    local num = (i==1) and "1" or "2"
    
    -- 17 = numero REAL de params de abajo (ver tools/verify_p22_grupo_coco.lua).
    -- Con 18 sobraba un hueco: "Volume 2" caia dentro de COCO 1 y los params de
    -- COCO 2 se quedaban sueltos, sin carpeta.
    params:add_group("COCO "..num, 17) 
    
    params:add_control("vol_"..string.lower(s), "Volume "..num, controlspec.new(0, 2.0, "lin", 0, 1.0))
    params:set_action("vol_"..string.lower(s), function(x) SC.set_amp(i, x) end)

    params:add_control("preamp"..s, "Preamp "..num, controlspec.new(1.0, 20.0, "lin", 0, 1.0))
    params:set_action("preamp"..s, function(x) SC.set_preamp(i,x) end)
    params:add_control("envSlew"..s, "Env Slew "..num, controlspec.new(0.001, 1.0, "exp", 0, 0.05))
    params:set_action("envSlew"..s, function(x) SC.set_env_slew(i,x) end)
    
    params:add_control("speed"..s, "Speed "..num, controlspec.new(0.001, 3.0, "lin", 0, 1.0))
    params:set_action("speed"..s, function(x) SC.set_speed(i, x) end)
    
    params:add_control("speed_offset"..s, "Speed Offset "..num, controlspec.new(-0.5, 0.5, "lin", 0, 0.0))
    params:set_action("speed_offset"..s, function(offset) 
       if offset == last_speed_offset[s] then return end
       last_speed_offset[s] = offset
       local base = G.coco[i].base_speed or 1.0
       params:set("speed"..s, base + offset)
    end)
    
    params:add_control("fb"..s, "Feedback "..num, controlspec.new(0, 1.2, "lin", 0, 0.85))
    params:set_action("fb"..s, function(x) SC.set_feedback(i,x) end)
    
    params:add_control("filt"..s, "Filter "..num, controlspec.new(-1, 1, "lin", 0, 0))
    params:set_action("filt"..s, function(x) SC.set_filter(i,x) end)
    
     params:add_option("bits"..s, "Bits "..num, {"8bit", "12bit", "SBC", "u-law"}, 1)
    params:set_action("bits"..s, function(x) 
       SC.set_mode(i, x-1)  -- 1..4 -> mode 0..3 (0=8bit 1=12bit 2=SBC 3=mu-law)
    end)
    
    params:add_option("coco"..num.."_out_mode", "Out Mode "..num, {"Envelope", "Audio"}, 1)
    params:set_action("coco"..num.."_out_mode", function(x)
       SC.set_coco_out_mode(i, x-1) 
    end)
    
    params:add_control("coco"..num.."_slew", "Out Slew "..num, controlspec.new(0.001, 1.5, "exp", 0, 0.1))
    params:set_action("coco"..num.."_slew", function(x) SC.set_coco_slew(i, x) end)
    
    params:add_binary("rec"..s, "Rec "..num, "toggle", 0)
    params:set_action("rec"..s, function(x) SC.set_rec(i,x) end)
    params:add_binary("flip"..s, "Flip "..num, "toggle", 0)
    params:set_action("flip"..s, function(x) SC.set_flip(i, x) end)
    params:add_binary("skip"..s, "Skip "..num, "momentary", 0)
    params:set_action("skip"..s, function(x) SC.set_skip(i,x) end)
    
    -- params:add_option("skip_mode"..s, "Skip Mode "..num, {"Single Jump", "Auto Repeat"}, 1)
    local default_skip = (i == 1) and 2 or 1 
    
    params:add_option("skip_mode"..s, "Skip Mode "..num, {"Single Jump", "Auto Repeat"}, default_skip)
    params:set_action("skip_mode"..s, function(x) 
      if s=="L" then engine.skipModeL(x-1) else engine.skipModeR(x-1) end
      
      if x == 1 then
         params:hide("stutter_rate"..s)
         params:hide("stutter_chaos"..s)
      else
         params:show("stutter_rate"..s)
         params:show("stutter_chaos"..s)
      end
      _menu.rebuild_params()
    end)

    params:add_control("stutter_rate"..s, "Repeat Rate "..num, controlspec.new(0, 1, "lin", 0, 0.5))
    params:set_action("stutter_rate"..s, function(x)
       local val
       if x < 0.5 then
          val = util.linlin(0, 0.5, 0.001, 0.030, x)
       else
          val = util.linlin(0.5, 1.0, 0.030, 0.350, x)
       end
       if s=="L" then engine.stutterRateL(val) else engine.stutterRateR(val) end
    end)

    params:add_control("stutter_chaos"..s, "Repeat Chaos "..num, controlspec.new(0, 1, "lin", 0, 0, "%"))
    params:set_action("stutter_chaos"..s, function(x)
       if s=="L" then engine.stutterChaosL(x) else engine.stutterChaosR(x) end
    end)
    
    params:hide("stutter_rate"..s)
    params:hide("stutter_chaos"..s)
    
    params:add_control("pan"..((i==1) and "_l" or "_r"), "Pan "..num, controlspec.new(-1, 1, "lin", 0, (i==1) and -0.5 or 0.5))
    params:set_action("pan"..((i==1) and "_l" or "_r"), function(x) SC.set_pan(i,x) end)
  end
  
  -- 3. HEXAQUANTUS
  for i=1, 6 do
    params:add_group("PETAL "..i, 5)
    
    params:add_option("p"..i.."range", "Range", {"LFO", "Audio"}, 1)
    params:set_action("p"..i.."range", function(x)
       if x == 1 then
         params:show("p"..i.."f_lfo")
         params:hide("p"..i.."f_aud")
         SC.set_petal_freq(i, params:get("p"..i.."f_lfo"))
       else
         params:hide("p"..i.."f_lfo")
         params:show("p"..i.."f_aud")
         SC.set_petal_freq(i, params:get("p"..i.."f_aud"))
       end
       _menu.rebuild_params()
    end)

    params:add_control("p"..i.."f_lfo", "Freq (LFO)", controlspec.new(0.01, 20, "exp", 0, 1))
    params:set_action("p"..i.."f_lfo", function(x) 
      if params:get("p"..i.."range") == 1 then SC.set_petal_freq(i,x) end 
    end)
    
    params:add_control("p"..i.."f_aud", "Freq (Aud)", controlspec.new(20, 2000, "exp", 0, 111))
    params:set_action("p"..i.."f_aud", function(x) 
      if params:get("p"..i.."range") == 2 then SC.set_petal_freq(i,x) end 
    end)
    params:hide("p"..i.."f_aud") 

    params:add_control("p"..i.."chaos", "Chaos", controlspec.new(0, 1, "lin", 0, 0.11))
    params:set_action("p"..i.."chaos", function(x) SC.set_petal_chaos(i,x) end)
    
    params:add_option("p"..i.."shape", "Shape", {"Tri", "Castle"}, 1)
    params:set_action("p"..i.."shape", function(x) SC.set_petal_shape(i,x-1) end)
  end
end

return Params