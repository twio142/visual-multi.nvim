-- \\z, \\Z, \\x, \\X, \\@, \\. : run a command at every region, and the extend-mode
-- commands that hand over to a native command (gc, I, A).

local api = vim.api
local util = require('visual-multi.util')
local session = require('visual-multi.session')
local regions = require('visual-multi.regions')

local M = {}

local tmp = api.nvim_create_namespace('visual-multi.run')

local last = { keys = nil, ex = nil }

local function skip()
  return util.cascading() or not session.get()
end

local function line(row)
  return api.nvim_buf_get_lines(0, row - 1, row, false)[1] or ''
end

--- Runs fn(region) at every region, last to first, with VM's session maps off, then rebuilds
--- the regions where they moved to. In extend mode each selection is active when fn runs.
--- With `once_per_line`, runs once per line, at the first region of the line.
--- `state` ({ list, index, extend }, from util.input) replaces reading the regions.
local function at_each(fn, once_per_line, state)
  local s = session.get()
  if not s then
    return
  end
  local buf = api.nvim_get_current_buf()
  local list, index, extend
  if state then
    list, index, extend = state.list, state.index, state.extend
  else
    list, index = regions.read()
    extend = util.visual_mode() ~= nil
  end
  util.exit_visual()
  local marks = {}
  for i, r in ipairs(list) do
    local erow, ecol = r.erow, math.min(r.ecol, #line(r.erow))
    marks[i] = {
      api.nvim_buf_set_extmark(buf, tmp, r.srow - 1, r.scol, { right_gravity = false }),
      api.nvim_buf_set_extmark(buf, tmp, erow - 1, ecol, {}),
    }
  end
  local maps = s.mappings
  if maps then
    require('visual-multi.keymaps').uninstall_session(s, {})
  end
  -- which-key's buffer-local prefix triggers (on g, z, ...) would swallow the first command
  -- run through :normal (e.g. gU), so they are taken out while the command runs.
  local triggers = {}
  for _, mode in ipairs({ 'n', 'x', 'o' }) do
    for _, m in ipairs(api.nvim_buf_get_keymap(buf, mode)) do
      if m.desc and m.desc:find('which-key-trigger', 1, true) then
        triggers[#triggers + 1] = vim.fn.maparg(m.lhs, mode, false, true)
        pcall(vim.keymap.del, mode, m.lhs, { buffer = buf })
      end
    end
  end
  local seen = {}
  -- An error at one region (e.g. :s finding nothing on its line) does not stop the others;
  -- it is shown only when every region failed.
  local errors, runs = {}, 0
  pcall(session.busy, buf, function()
    for i = #list, 1, -1 do
      local p = api.nvim_buf_get_extmark_by_id(buf, tmp, marks[i][1], {})
      if not (once_per_line and seen[list[i].srow]) then
        runs = runs + 1
        api.nvim_win_set_cursor(0, { p[1] + 1, p[2] })
        if extend then
          local e = api.nvim_buf_get_extmark_by_id(buf, tmp, marks[i][2], {})
          vim.cmd('normal! v')
          api.nvim_win_set_cursor(0, { e[1] + 1, regions.last_char(e[1] + 1, math.max(e[2], p[2] + 1)) })
        end
        local ok, err = pcall(fn, list[i])
        if not ok then
          errors[#errors + 1] = err
        end
        util.exit_visual()
      end
      if once_per_line then
        seen[list[i].srow] = true
      end
    end
  end)
  local ok, err = #errors == 0 or #errors < runs, errors[1]
  for _, t in ipairs(triggers) do
    if vim.tbl_isempty(vim.fn.maparg(t.lhs, t.mode, false, true)) then
      pcall(vim.fn.mapset, t)
    end
  end
  if maps then
    require('visual-multi.keymaps').install_session(s, {})
  end
  local ranges = {}
  for i = 1, #list do
    local a = api.nvim_buf_get_extmark_by_id(buf, tmp, marks[i][1], {})
    local b = api.nvim_buf_get_extmark_by_id(buf, tmp, marks[i][2], {})
    ranges[i] = { srow = a[1] + 1, scol = a[2], erow = b[1] + 1, ecol = b[2] }
  end
  api.nvim_buf_clear_namespace(buf, tmp, 0, -1)
  -- Regions that collapsed onto one another become one.
  local out, primary, seen_pos = {}, 1, {}
  for i, r in ipairs(ranges) do
    local k = util.key({ r.srow, r.scol })
    if not seen_pos[k] then
      seen_pos[k] = #out + 1
      out[#out + 1] = r
    end
    if i == index then
      primary = seen_pos[k]
    end
  end
  if extend then
    regions.select(out, primary)
  else
    regions.set_cursors(vim.tbl_map(function(r) return { r.srow, r.scol } end, out), primary)
  end
  if not ok then
    util.error(tostring(err))
  end
end

local function run_keys(keys, state)
  last.keys = keys
  at_each(function()
    vim.cmd('normal ' .. vim.keycode(keys))
  end, false, state)
  return true
end

--- \\z: a Normal command at every cursor, or a Visual command on every selection.
function M.run(opts)
  if skip() then
    return
  end
  if opts and opts.keys then
    return run_keys(opts.keys)
  end
  local prompt = util.visual_mode() and 'Visual command: ' or 'Normal command: '
  util.input({ prompt = prompt }, function(keys, state)
    if keys and keys ~= '' then
      return run_keys(keys, state)
    end
  end)
end

--- \\Z
function M.run_last()
  if skip() or not last.keys then
    return
  end
  run_keys(last.keys)
end

local function run_command(cmd, state)
  last.ex = cmd
  at_each(function()
    vim.cmd(cmd)
  end, true, state)
  return true
end

--- \\x: an Ex command at the line of every region (once per line).
function M.run_ex(opts)
  if skip() then
    return
  end
  if opts and opts.command then
    return run_command(opts.command)
  end
  util.input({ prompt = 'Ex command: ', completion = 'command' }, function(cmd, state)
    if cmd and cmd ~= '' then
      return run_command(cmd, state)
    end
  end)
end

--- \\X
function M.run_last_ex()
  if skip() or not last.ex then
    return
  end
  run_command(last.ex)
end

--- \\@: reads a register (opts.register) and runs it as a macro at every region.
function M.run_macro(opts)
  if skip() then
    return
  end
  local reg = opts and opts.register
  if not reg then
    reg = vim.fn.getcharstr()
    if reg == '\27' then
      return
    end
  end
  at_each(function()
    vim.cmd('normal! @' .. reg)
  end)
end

--- \\.: repeats the last change at every region.
function M.run_dot()
  if skip() then
    return
  end
  at_each(function()
    vim.cmd('normal! .')
  end)
end

--- I / A (extend mode): one cursor per region line, then native I / A at every cursor.
function M.insert_line(key)
  if skip() or not util.visual_mode() then
    return
  end
  local list, index = regions.read()
  local cursors, primary, seen = {}, 1, {}
  for i, r in ipairs(list) do
    if not seen[r.srow] then
      seen[r.srow] = #cursors + 1
      cursors[#cursors + 1] = { r.srow, r.scol }
    end
    if i == index then
      primary = seen[r.srow]
    end
  end
  regions.set_cursors(cursors, primary)
  util.feed(key)
end

--- After a smart-case change: gives the text typed at each region the case of the text it
--- replaced. `list` are the regions before the change (single-line only).
local function fix_case(buf, list, cases)
  local typed = vim.fn.getreg('.')
  if typed == '' or typed:find('\n') then
    return
  end
  -- Where each typed text starts now: earlier regions on the same line changed its column.
  local starts, shift, row = {}, 0, nil
  for i, r in ipairs(list) do
    if r.srow ~= row then
      row, shift = r.srow, 0
    end
    starts[i] = { r.srow, r.scol + shift }
    shift = shift + #typed - (r.ecol - r.scol)
  end
  session.busy(buf, function()
    for i = #list, 1, -1 do
      local c = cases[i]
      local srow, scol = starts[i][1], starts[i][2]
      local l = api.nvim_buf_get_lines(buf, srow - 1, srow, false)[1] or ''
      if c and l:sub(scol + 1, scol + #typed) == typed then
        local new = c == 'upper' and vim.fn.toupper(typed)
          or vim.fn.toupper(vim.fn.strcharpart(typed, 0, 1)) .. vim.fn.strcharpart(typed, 1)
        api.nvim_buf_set_text(buf, srow - 1, scol, srow - 1, scol + #typed, { new })
      end
    end
  end)
end

--- gc (extend mode): native c at every selection; afterwards the text typed at each region
--- gets the case of the text it replaced (UPPER, Capitalized or as typed).
--- The keymap is an expression mapping returning 'c', so native multicursor replays the
--- whole change at every selection.
function M.smart_case_change(opts)
  local expr = opts and opts.expr
  if util.cascading() then
    return expr and 'c' or nil
  end
  if not session.get() or not util.visual_mode() then
    return expr and '' or nil
  end
  local buf = api.nvim_get_current_buf()
  local list = regions.read()
  local cases, multiline = {}, false
  for i, r in ipairs(list) do
    local t = r.text
    multiline = multiline or r.erow ~= r.srow
    if t:upper() == t and t:lower() ~= t then
      cases[i] = 'upper'
    elseif vim.fn.strcharpart(t, 0, 1):match('%u') then
      cases[i] = 'capital'
    end
  end
  if not multiline then
    local group = api.nvim_create_augroup('visual-multi.smart_case', { clear = true })
    local entered = false
    api.nvim_create_autocmd('InsertEnter', {
      group = group,
      buffer = buf,
      once = true,
      callback = function()
        entered = true
      end,
    })
    -- The atom ends after Insert mode, once the typed text was replayed at every cursor.
    api.nvim_create_autocmd('CmdAtom', {
      group = group,
      callback = function()
        if not entered or api.nvim_get_mode().mode:sub(1, 1) == 'i' then
          return
        end
        api.nvim_del_augroup_by_id(group)
        fix_case(buf, list, cases)
      end,
    })
  end
  if expr then
    return 'c'
  end
  util.feed('c')
end

return M
