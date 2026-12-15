-- Debug log: setup({ debug = true }) writes what the plugin does to stdpath('log')/visual-multi.log.
-- Each line: process id, time, ms since start, tag, [mode, '*' while cascading, buffer], message.

local api = vim.api

local M = {}

M.on = false
M.path = vim.fn.stdpath('log') .. '/visual-multi.log'

local fh
local t0 = vim.uv.hrtime()
local key_ns = api.nvim_create_namespace('visual-multi.debug')

local function inspect(v)
  if type(v) == 'string' then
    return v
  end
  return vim.inspect(v, { newline = ' ', indent = '' })
end

--- Writes one line. Extra arguments are formatted with string.format; tables are inspected.
function M.log(tag, msg, ...)
  if not M.on or not fh then
    return
  end
  if select('#', ...) > 0 then
    local args = { ... }
    for i = 1, select('#', ...) do
      local a = args[i]
      if type(a) ~= 'number' then
        args[i] = inspect(a)
      end
    end
    msg = msg:format(unpack(args, 1, select('#', ...)))
  end
  local casc = vim.v.cascading
  local line = ('%d %s %9.1f %-8s [%s%s b%d] %s\n'):format(
    vim.fn.getpid(),
    os.date('%H:%M:%S'),
    (vim.uv.hrtime() - t0) / 1e6,
    tag,
    api.nvim_get_mode().mode,
    (casc == true or casc == 1) and '*' or '',
    api.nvim_get_current_buf(),
    msg
  )
  fh:write(line)
  fh:flush()
end

--- One-line summary of the regions in the current buffer.
function M.state()
  if not M.on then
    return ''
  end
  local ok, list, index = pcall(require('visual-multi.regions').read)
  if not ok then
    return 'regions: read failed: ' .. tostring(list)
  end
  local parts = {}
  for i, r in ipairs(list) do
    if i > 12 then
      parts[#parts + 1] = ('... +%d'):format(#list - 12)
      break
    end
    local s = ('%d:%d'):format(r.srow, r.scol)
    if r.erow ~= r.srow or r.ecol ~= r.scol then
      s = s .. ('-%d:%d'):format(r.erow, r.ecol)
    end
    if r.backward then
      s = s .. '<'
    end
    if i == index then
      s = '*' .. s
    end
    parts[#parts + 1] = s
  end
  local session = require('visual-multi.session').get()
  local extra = ''
  if session then
    extra = (' case=%s single=%s maps=%s patterns=%s'):format(session.case, tostring(session.single), tostring(session.mappings), inspect(session.patterns))
  else
    extra = ' (no session)'
  end
  return ('%d region(s): %s%s'):format(#list, table.concat(parts, ' '), extra)
end

--- Turns logging on or off.
function M.enable(on)
  if on == M.on then
    return
  end
  M.on = on
  if not on then
    vim.on_key(nil, key_ns)
    if fh then
      fh:close()
      fh = nil
    end
    return
  end
  vim.fn.mkdir(vim.fn.fnamemodify(M.path, ':h'), 'p')
  -- Appends, so several Neovims can share the file; starts over once it is large.
  fh = io.open(M.path, vim.fn.getfsize(M.path) > 5e6 and 'w' or 'a')
  if not fh then
    M.on = false
    vim.notify('visual-multi: cannot write the debug log ' .. M.path, vim.log.levels.ERROR)
    return
  end
  local v = vim.version()
  M.log('start', 'debug log, nvim %s, file %s', tostring(v), M.path)
  vim.on_key(function(_, typed)
    if typed and typed ~= '' then
      local k = vim.fn.keytrans(typed)
      M.log('key', k)
      -- For keys VM maps (Ctrl keys, the leader), record which mapping Neovim has on them.
      if k:find('^<C%-') or k:find('^<Bslash>') then
        M.log('mapinfo', '%s', M.mapinfo(k))
      end
    end
  end, key_ns)
end

--- The mapping on key `k` in the current mode: buffer-local or global, its description,
--- and where it was set, plus how many VM buffer maps exist.
function M.mapinfo(k)
  local mode = api.nvim_get_mode().mode:sub(1, 1)
  mode = (mode == 'v' or mode == 'V' or mode == '\22') and 'x' or mode
  local m = vim.fn.maparg(k, mode, false, true)
  local vm_buf = 0
  for _, x in ipairs(api.nvim_buf_get_keymap(0, mode)) do
    if (x.desc or ''):find('^VM: ') then
      vm_buf = vm_buf + 1
    end
  end
  if vim.tbl_isempty(m) then
    return ('%s(%s): no mapping; VM buffer maps: %d'):format(k, mode, vm_buf)
  end
  local where = ''
  if m.sid and m.sid > 0 then
    local ok, info = pcall(vim.fn.getscriptinfo, { sid = m.sid })
    where = ok and info[1] and info[1].name or ('sid ' .. m.sid)
  end
  return ('%s(%s): %s map, desc=%s, rhs=%s, set in %s:%s; VM buffer maps: %d'):format(
    k, mode, m.buffer == 1 and 'buffer' or 'global', tostring(m.desc), tostring(m.rhs), where, tostring(m.lnum), vm_buf)
end

--- Logs `msg` with a short traceback (plugin frames only).
function M.trace(tag, msg)
  if not M.on then
    return
  end
  local frames = {}
  for l in debug.traceback('', 3):gmatch('[^\n]+') do
    local f = l:match('visual%-multi/([%w_/]+%.lua:%d+):')
    if f and not f:find('^actions%.lua') then
      frames[#frames + 1] = f
    end
  end
  M.log(tag, '%s  <- %s', msg, table.concat(frames, ' <- '))
end

return M
