-- verify_fix_engine_static.lua -- verificacion estatica de lib/Engine_Ncoco.sc
-- (no hay sclang en este host). Comprueba:
--   1. Todas las `var`/`arg` van al PRINCIPIO de su bloque, antes de cualquier
--      sentencia ejecutable (regla estricta de sclang).
--   2. Parentesis/corchetes/llaves balanceados.
--   5. Sample rate real del servidor en Buffer.alloc/endL/endR/write_tape/read_tape,
--      Sanitize.ar antes de BufWr, un unico NetAddr en alloc y guardas notNil
--      en free.

local fails = 0
local function check(name, cond, detail)
  if cond then print("  ok   " .. name)
  else print("FALLA " .. name .. (detail and ("  -- " .. detail) or "")); fails = fails + 1 end
end
local function read(p) local f = assert(io.open(p, 'r')); local s = f:read('*a'); f:close(); return s end
local sc = read('lib/Engine_Ncoco.sc')

-- Quita comentarios // y /* */ y el contenido de cadenas (dejando lugar).
local function strip_sc(s)
  local out, i, n = {}, 1, #s
  while i <= n do
    local c = s:sub(i, i)
    local c2 = s:sub(i + 1, i + 1)
    if c == '/' and c2 == '/' then
      while i <= n and s:sub(i, i) ~= '\n' do i = i + 1 end
    elseif c == '/' and c2 == '*' then
      i = i + 2
      while i <= n and not (s:sub(i, i) == '*' and s:sub(i + 1, i + 1) == '/') do
        if s:sub(i, i) == '\n' then out[#out + 1] = '\n' end
        i = i + 1
      end
      i = i + 2
    elseif c == '"' or c == "'" then
      local q = c
      out[#out + 1] = ' '
      i = i + 1
      while i <= n do
        local d = s:sub(i, i)
        if d == '\\' then i = i + 2
        elseif d == q then i = i + 1; break
        else
          if d == '\n' then out[#out + 1] = '\n' end
          i = i + 1
        end
      end
    else
      out[#out + 1] = c
      i = i + 1
    end
  end
  return table.concat(out)
end
local code = strip_sc(sc)

print("== balanceo de parentesis/corchetes/llaves ==")
do
  local stack, bad = {}, nil
  local pairs_map = { [')'] = '(', [']'] = '[', ['}'] = '{' }
  for i = 1, #code do
    local c = code:sub(i, i)
    if c == '(' or c == '[' or c == '{' then
      stack[#stack + 1] = c
    elseif pairs_map[c] then
      if stack[#stack] ~= pairs_map[c] then bad = 'mismatch en byte ' .. i; break end
      stack[#stack] = nil
    end
  end
  if not bad and #stack > 0 then bad = 'quedan ' .. #stack .. ' abiertos' end
  check('delimitadores balanceados', bad == nil, tostring(bad))
end

print("== todas las var/arg al principio de su bloque ==")
do
  local violations = {}
  local blocks = { { buf = '', seen_exec = false, start_line = 1 } }
  local line, n, i = 1, #code, 1
  local function flush(block)
    local s = block.buf:match('^%s*(.-)%s*$')
    if s == '' then block.buf = ''; return end
    local is_decl = s:match('^var%s') or s:match('^arg%s') or s:match('^|')
    if is_decl then
      if block.seen_exec then
        violations[#violations + 1] = string.format('linea ~%d: "%s"', block.start_line, s:sub(1, 40))
      end
    else
      block.seen_exec = true
    end
    block.buf = ''
  end
  while i <= n do
    local c = code:sub(i, i)
    if c == '\n' then line = line + 1; blocks[#blocks].buf = blocks[#blocks].buf .. ' ' end
    if c == ';' then
      flush(blocks[#blocks])
    elseif c == '{' then
      blocks[#blocks + 1] = { buf = '', seen_exec = false, start_line = line }
    elseif c == '}' then
      flush(blocks[#blocks])
      if #blocks > 1 then
        blocks[#blocks] = nil
        blocks[#blocks].buf = blocks[#blocks].buf .. ' {} '
      end
    else
      local b = blocks[#blocks]
      if b.buf:match('^%s*$') and c:match('%S') then b.start_line = line end
      b.buf = b.buf .. c
    end
    i = i + 1
  end
  check('ninguna var/arg aparece despues de codigo ejecutable en su bloque',
        #violations == 0, table.concat(violations, ' | '))
end

print("== 5. sample rate real del servidor, Sanitize, NetAddr unico ==")
check('alloc obtiene sr = context.server.sampleRate',
      code:match('alloc%s*{%s*var sr;.-sr%s*=%s*context%.server%.sampleRate;') ~= nil)
check('Buffer.alloc usa (sr * 60).asInteger (x2)',
      select(2, code:gsub('Buffer%.alloc%(context%.server, %(sr %* 60%)%.asInteger, 1%)', '')) == 2)
check('no queda el literal en Buffer.alloc',
      code:match('Buffer%.alloc%(context%.server, 48000') == nil)
check('endL/endR usan el unico BufSampleRate.kr(bufL) compartido (bufSR)',
      code:match('bufSR = BufSampleRate%.kr%(bufL%);') ~= nil and
      code:match('endL = %(loopLenL%.lag%(0%.1%) %* bufSR%)') ~= nil and
      code:match('endR = %(loopLenR%.lag%(0%.1%) %* bufSR%)') ~= nil)
local n_bsr = select(2, code:gsub('BufSampleRate%.kr%(', ''))
check('un solo BufSampleRate.kr en todo el motor (compartido L/R)',
      n_bsr == 1, 'se esperaba 1, hay ' .. n_bsr)
check('write_tape usa context.server.sampleRate',
      code:match('var len_frames = %(msg%[3%] %* context%.server%.sampleRate%)%.asInteger;') ~= nil)
check('read_tape divide por context.server.sampleRate.asFloat',
      code:match('temp%.numFrames / context%.server%.sampleRate%.asFloat') ~= nil)
check('no quedan literales antiguos en endL/write_tape/read_tape',
      code:match('lag%(0%.1%) %* 48000') == nil and
      code:match('msg%[3%] %* 48000') == nil and
      code:match('temp%.numFrames / 48000%.0') == nil)
local i_sanit = code:find('Sanitize%.ar%(writeL%)')
local i_bufwr = code:find('BufWr%.ar%(writeL')
check('Sanitize.ar(writeL) existe', i_sanit ~= nil)
check('Sanitize.ar va ANTES de BufWr(writeL)', i_sanit and i_bufwr and i_sanit < i_bufwr,
      'sanit=' .. tostring(i_sanit) .. ' bufwr=' .. tostring(i_bufwr))
check('Sanitize.ar(writeR) existe', code:match('Sanitize%.ar%(writeR%)') ~= nil)
check('un solo NetAddr en todo el motor',
      select(2, code:gsub('NetAddr%(', '')) == 1)
check('el NetAddr es norns_addr = NetAddr("127.0.0.1", 10111) en alloc',
      sc:match('norns_addr = NetAddr%("127%.0%.0%.1", 10111%)') ~= nil)
check('osc_responder reutiliza norns_addr (sin NetAddr nuevo)',
      sc:match('OSCFunc%({ %|msg| norns_addr%.sendMsg%("/update", %*msg%.drop%(3%)%); }, ') ~= nil and
      sc:match('OSCFunc%({ %|msg| NetAddr') == nil)

print("== free con guardas notNil ==")
do
  local freeblk = code:match('free%s*{(.-)}%s*}%s*$') or code:match('free%s*{(.-)%s*}')
  local guarded = {}
  for name in freeblk:gmatch('if%(([%w_]+)%.notNil%)%s*{%s*([%w_]+)%.free%s*}') do
    guarded[name] = true
  end
  for _, v in ipairs({ 'osc_responder', 'synth_core', 'synth_out', 'bufL', 'bufR',
                       'b_tape', 'b_mon', 'b_mod_vol', 'b_mod_filt', 'b_bleed' }) do
    check(v .. ' se libera con guarda notNil', guarded[v] == true)
  end
  check('norns_addr se desconecta con guarda notNil',
        freeblk:match('if%(norns_addr%.notNil%)%s*{%s*norns_addr%.disconnect%s*}') ~= nil)
  check('ningun .free sin guarda en free',
        freeblk:gsub('if%([%w_]+%.notNil%)%s*{%s*[%w_]+%.free%s*}', ''):match('%.free') == nil)
end

print("")
if fails > 0 then
  print("RESULTADO: " .. fails .. " fallos")
  os.exit(1)
end
print("RESULTADO: Engine_Ncoco.sc verificado estaticamente")

