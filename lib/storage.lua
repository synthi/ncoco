-- lib/storage.lua v3.10
-- v3.10: bump de version de la rama fix/stability-and-storage (ver CHANGELOG v3.10 en ncoco.lua).
-- v3.07: SOLO la etiqueta de version. El codigo de este archivo NO se toco.
-- v3.01 (continúa la FASE 4): BUG DEL SECUENCIADOR.
-- Storage.load hacia `G.sequencers = data.sequencers`, pero run_sequencer()
-- capturo `local s = G.sequencers[id]` al arrancar y guarda esa referencia.
-- Tras cargar un PSET, la corrutina leia la tabla VIEJA mientras GridNav.key
-- grababa en la NUEVA: grabar funcionaba y la reproduccion leia datos rancios.
-- Ahora se muta campo a campo y toda referencia viva sigue siendo valida.
-- CHANGELOG v2.01:
-- 1. META: Version bump to 2.01 (project-wide alignment).
-- CHANGELOG v9007:
-- 1. FIX: Added explicit save/load for individual tape lengths (L/R) to prevent default reset.
-- CHANGELOG v4000:
-- 1. TOTAL RECALL: Added snapshot data & state persistence.
-- 2. CASCADE LOAD: Implemented staggered loading (Clock Run) to avoid CPU spikes.

local Storage = {}

-- [v3.10 OPT] Hook opcional que Storage.load dispara TRAS reescribir G.patch.
-- ncoco lo engancha a GridNav.invalidate_patch_cache para que la cache de
-- columnas activas del grid (GridNav.patch_cols) no quede con la pertenencia
-- vieja tras cargar un PSET. Sigue siendo nil en los tests y en cualquier
-- llamada sin grid: ahi simplemente no se llama nada.
Storage.on_patch_change = nil

function Storage.get_filename(pset_number)
  local name = string.format("%02d", pset_number)
  return _path.data .. "ncoco/" .. name .. "_data.lua"
end

-- [fix] Escritura atomica de _data.lua: se escribe primero a .tmp y solo si
-- tab.save termina sin error se renombra sobre el archivo final. Un corte de
-- luz o cerrar la app a mitad del guardado deja el _data.lua anterior intacto
-- (nunca un archivo truncado a medias).
local function write_atomic(data, path)
  local tmp = path .. ".tmp"
  local ok, err = pcall(tab.save, data, tmp)
  if not ok then
    print("Storage.save: error escribiendo " .. tmp .. ": " .. tostring(err))
    os.remove(tmp)
    return false
  end
  if err then
    print("Storage.save: error escribiendo " .. tmp .. ": " .. tostring(err))
    os.remove(tmp)
    return false
  end
  local renamed, rerr = os.rename(tmp, path)
  if not renamed then
    print("Storage.save: error renombrando " .. tmp .. " -> " .. path .. ": " .. tostring(rerr))
    os.remove(tmp)
    return false
  end
  return true
end

function Storage.save(G, pset_number)
  if not pset_number then return end
  
  if not util.file_exists(_path.data .. "ncoco") then
    util.make_dir(_path.data .. "ncoco")
  end
  
  local t = os.date("%y%m%d_%H%M%S")
  local path1 = _path.audio .. "ncoco/pset_" .. pset_number .. "_L_" .. t .. ".wav"
  local path2 = _path.audio .. "ncoco/pset_" .. pset_number .. "_R_" .. t .. ".wav"
  
  -- [MOD] Get individual lengths instead of just the legacy macro
  local len = params:get("tape_len")
  local len_l = params:get("tape_len_L")
  local len_r = params:get("tape_len_R")
  
  -- Write tape using the specific length for safety, though engine handles max buffer
  engine.write_tape(1, path1, len_l)
  engine.write_tape(2, path2, len_r)
  
  -- Gather Sequencer Active States
  local seq_states = {}
  for i=1, 4 do
     if G.sequencers[i].state == 2 then seq_states[i] = true else seq_states[i] = false end
  end

  -- [fix] No serializar estado de runtime: press_time (sello del gesto de
  -- borrado) y double_click_timer (corrutina/ID de clock) no sobreviven a la
  -- carga y no deben ir al _data.lua. Se guarda una copia limpia por sequencer.
  local seq_save = {}
  for i=1, 4 do
     local s = G.sequencers[i]
     if s then
        local copy = {}
        for k, v in pairs(s) do
           if k ~= "press_time" and k ~= "double_click_timer" then
              copy[k] = v
           end
        end
        seq_save[i] = copy
     end
  end

  -- [fix] base_speed (referencia de la que cuelga speed_offset) y velocidad
  -- actual por COCO: al cargar un PSET/snapshot, params:read dispara la accion
  -- de speed_offset con el base_speed viejo; con estos datos se restaura el
  -- base y se reaplica la velocidad exacta guardada.
  local base_speeds = {
     (G.coco[1] and G.coco[1].base_speed) or 1.0,
     (G.coco[2] and G.coco[2].base_speed) or 1.0
  }
  local speeds = { params:get("speedL"), params:get("speedR") }
  
  local data = {
    patch = G.patch,
    dest_gains = G.dest_gains,
    tape_path_l = path1,
    tape_path_r = path2,
    
    -- [MOD] Save specific lengths
    tape_len = len, -- Keep legacy for backward compatibility
    tape_len_l = len_l,
    tape_len_r = len_r,
    
    sequencers = seq_save,
    base_speeds = base_speeds,
    speeds = speeds,
    
    -- v4000 Additions
    snapshots = G.snapshots,
    active_snapshot = G.active_snapshot,
    seq_active_states = seq_states
  }
  
  write_atomic(data, Storage.get_filename(pset_number))
end

function Storage.load(G, SC, pset_number)
  if not pset_number then return end
  local file = Storage.get_filename(pset_number)
  
  if util.file_exists(file) then
    local ok, data, lerr = pcall(tab.load, file)
    if not ok then
      print("Storage.load: error leyendo " .. file .. ": " .. tostring(data))
      data = nil
    elseif not data then
      print("Storage.load: no se pudo leer " .. file .. ": " .. tostring(lerr))
    end
    if data then
      -- 1. Restore Static Data (Instant)
      -- 12 = numero real de fuentes (globals.lua crea 12). Con 10 las salidas
      -- COCO (11, 12) se perdian al cargar: quedaban desconectadas.
      -- [fix] Rellenar la matriz ENTERA (0.0 en filas/columnas ausentes) y
      -- despues una sola llamada por destino, igual que G.snap_apply. Antes
      -- solo se llamaba a update_matrix para valores ~= 0: las modulaciones
      -- del PSET anterior quedaban activas en SuperCollider.
      if data.patch then
        for src=1, 12 do
          for dst=1, 24 do
            G.patch[src][dst] = (data.patch[src] and data.patch[src][dst]) or 0.0
          end
        end
        for dst=1, 24 do SC.update_matrix(dst, G) end
        if Storage.on_patch_change then Storage.on_patch_change() end
      end

      -- [fix] Restaurar base_speed y velocidad por COCO. params:read ya
      -- disparo speed_offset con el base_speed viejo, asi que se reaplica la
      -- velocidad guardada (o base + offset si el fichero es de una version
      -- sin speeds) para no destruir speedL/speedR.
      if data.base_speeds then
        for i=1, 2 do
          if data.base_speeds[i] then
            G.coco[i].base_speed = data.base_speeds[i]
          end
        end
      end
      if data.speeds then
        if data.speeds[1] then params:set("speedL", data.speeds[1]) end
        if data.speeds[2] then params:set("speedR", data.speeds[2]) end
      elseif data.base_speeds then
        local base_l = (G.coco[1] and G.coco[1].base_speed) or 1.0
        local base_r = (G.coco[2] and G.coco[2].base_speed) or 1.0
        params:set("speedL", base_l + (params:get("speed_offsetL") or 0))
        params:set("speedR", base_r + (params:get("speed_offsetR") or 0))
      end
      
      if data.dest_gains then 
         for i=1, 24 do G.dest_gains[i] = data.dest_gains[i] or 1.0 end
         SC.update_dest_gains(G) 
      end
      
      -- [fix] Longitudes L/R independientes. El legacy solo se usa cuando el
      -- fichero no trae longitudes especificas (datos de versiones antiguas):
      -- asi su accion no pisa una L y una R distintas cargadas del PSET.
      if data.tape_len_l or data.tape_len_r then
        if data.tape_len_l then params:set("tape_len_L", data.tape_len_l) end
        if data.tape_len_r then params:set("tape_len_R", data.tape_len_r) end
      elseif data.tape_len then
        params:set("tape_len", data.tape_len)
      end
      
      -- Load Snapshots to Memory
      if data.snapshots then G.snapshots = data.snapshots end
      G.active_snapshot = data.active_snapshot or 0
      
      -- Load Sequencer Data (But don't start yet)
      -- [v3.00] MUTAR EN SITIO, no reemplazar la tabla.
      -- run_sequencer() hizo `local s = G.sequencers[id]` al arrancar y guarda
      -- esa referencia para siempre. Si aqui se hacia `G.sequencers = data.sequencers`,
      -- la corrutina seguia leyendo la tabla VIEJA mientras GridNav.key grababa
      -- en la NUEVA: la grabacion funcionaba pero la reproduccion leia datos
      -- rancios -> "grabar y que suene vacio". Copiando campo a campo, toda
      -- referencia viva sigue apuntando a la misma tabla.
      if data.sequencers then
         for i=1,4 do
            local src = data.sequencers[i]
            local dst = G.sequencers[i]
            if src and dst then
               dst.data = src.data or {}
               dst.duration = src.duration or 0
               dst.step = src.step
               dst.playhead = 0
               dst.last_cpu_time = util.time()
               dst.start_time = util.time()
               dst.double_click_timer = nil
               dst.press_time = nil
               -- Solo poner estado 3 si hay datos grabados
               if dst.data and #dst.data > 0 then
                  dst.state = 3 -- Stopped (Ready)
               else
                  dst.state = 0 -- Empty
               end
            end
         end
      end
      
      -- Load Audio (Async in engine usually)
      if data.tape_path_l and util.file_exists(data.tape_path_l) then engine.read_tape(1, data.tape_path_l) end
      if data.tape_path_r and util.file_exists(data.tape_path_r) then engine.read_tape(2, data.tape_path_r) end
      
      -- 2. CASCADE LOADING (Total Recall)
      -- Recover state slowly to avoid CPU choke
      clock.run(function()
         clock.sleep(0.1)
         
         -- Apply Active Snapshot if exists
         if G.active_snapshot > 0 and G.snapshots[G.active_snapshot] then
            print("Total Recall: Restoring Snapshot " .. G.active_snapshot)
            G.snap_apply(G.snapshots[G.active_snapshot])
         end
         
         clock.sleep(0.1)
         
         -- Restart Sequencers
         if data.seq_active_states then
            for i=1, 4 do
               if data.seq_active_states[i] then
                  print("Total Recall: Starting Seq " .. i)
                  G.sequencers[i].state = 2
                  G.sequencers[i].start_time = util.time()
                  G.sequencers[i].step = 1
               end
            end
         end
      end)
      
    end
  end
end

return Storage
