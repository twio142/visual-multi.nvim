-- Per-buffer session lifecycle: start, end, follow mode, buffer keymaps, native detection.

local api = vim.api
local util = require('visual-multi.util')
local ns = util.ns
local log = require('visual-multi.log')

local M = {}

--- [buf] = session state
M.sessions = {}

--- Buffer mappings covered by session keymaps at the last session start: { 'mode lhs', what }.
M.covered = {}

local busy = {} -- [buf] = true while VM itself changes cursors

local function cfg()
  return require('visual-multi.config').options
end

function M.get(buf)
  return M.sessions[buf or api.nvim_get_current_buf()]
end

local function extra_count(buf)
  return #api.nvim_buf_get_extmarks(buf, ns.cursors, 0, -1, { limit = 1 })
end

--- Runs fn while change detection is off for buf.
function M.busy(buf, fn)
  busy[buf] = true
  local ok, err = pcall(fn)
  busy[buf] = nil
  if not ok then
    error(err, 0)
  end
end

local function default_case()
  local c = cfg().case_setting
  if c ~= '' then
    return c
  end
  if not vim.o.ignorecase then
    return 'sensitive'
  end
  return vim.o.smartcase and 'smart' or 'ignore'
end

local function too_large(buf)
  local limit = cfg().filesize_limit
  if limit <= 0 then
    return false
  end
  local size = api.nvim_buf_get_offset(buf, api.nvim_buf_line_count(buf))
  return size > limit
end

--- Starts a session in buf unless one exists. Returns it, or nil when not allowed.
--- @param opts? { no_maps?: boolean }
function M.start(buf, opts)
  buf = buf or api.nvim_get_current_buf()
  local s = M.sessions[buf]
  if s then
    return s
  end
  if too_large(buf) then
    log.log('session', 'not started in b%d: larger than filesize_limit', buf)
    return nil
  end
  opts = opts or {}
  s = {
    buf = buf,
    patterns = {},
    case = default_case(),
    single = false,
    mappings = true,
    dir = 1,
    maps = {},
    no_maps = opts.no_maps or false,
    follow = vim.bo[buf].follow,
    had_cursors = false,
  }
  M.sessions[buf] = s
  log.trace('session', ('START b%d case=%s no_maps=%s'):format(buf, s.case, tostring(s.no_maps)))
  require('visual-multi.highlight').mark_primary()
  if not s.no_maps then
    vim.bo[buf].follow = true
    require('visual-multi.keymaps').install_session(s)
  end
  return s
end

--- [buf] = { extend, primary } of the regions saved in visual-multi.last.
M.last = {}

--- Remembers the regions of s as they are now (s.remembered), so they can be saved
--- when the session ends even if the cursors are already gone by then.
function M.remember(s)
  local regions = require('visual-multi.regions')
  local ok, list, index = pcall(regions.read)
  if ok and #list > 0 then
    s.remembered = { ranges = regions.ranges(list), primary = index, extend = util.visual_mode() ~= nil }
  end
end

--- Saves the regions to the visual-multi.last namespace: the current ones, or the
--- remembered ones when the cursors disappeared before the session ended.
local function save_last(buf, s)
  local regions = require('visual-multi.regions')
  local ok, list, index = pcall(regions.read)
  if not ok then
    return
  end
  local info = { extend = util.visual_mode() ~= nil, primary = index }
  local r = s.remembered
  if r and #list <= 1 and #r.ranges > 1 then
    list, info = r.ranges, { extend = r.extend, primary = r.primary }
  end
  M.last[buf] = info
  api.nvim_buf_clear_namespace(buf, ns.last, 0, -1)
  for _, r in ipairs(list) do
    pcall(api.nvim_buf_set_extmark, buf, ns.last, r.srow - 1, r.scol, {
      end_row = r.erow - 1,
      end_col = r.ecol,
      strict = false,
    })
  end
end

--- Ends the session in buf: clears cursors, restores follow mode and keymaps.
function M.stop(buf)
  buf = buf or api.nvim_get_current_buf()
  local s = M.sessions[buf]
  if not s then
    return
  end
  log.trace('session', ('STOP b%d  %s'):format(buf, log.state()))
  if buf == api.nvim_get_current_buf() then
    save_last(buf, s)
    util.exit_visual()
  end
  M.sessions[buf] = nil
  require('visual-multi.highlight').mark_primary()
  require('visual-multi.keymaps').uninstall_session(s)
  M.busy(buf, function()
    api.nvim_buf_clear_namespace(buf, ns.cursors, 0, -1)
    api.nvim_buf_clear_namespace(buf, ns.parked, 0, -1)
    api.nvim_buf_clear_namespace(buf, ns.parked_sel, 0, -1)
    api.nvim_buf_clear_namespace(buf, ns.order, 0, -1)
  end)
  api.nvim_buf_clear_namespace(buf, ns.matches, 0, -1)
  if api.nvim_buf_is_valid(buf) then
    vim.bo[buf].follow = s.follow
  end
  if not cfg().silent_exit then
    vim.notify('Exited Visual-Multi.', vim.log.levels.INFO)
  end
end

--- Called after VM changed the regions: records state and refreshes highlights.
function M.after_change(buf)
  local s = M.sessions[buf]
  if not s then
    return
  end
  s.had_cursors = extra_count(buf) > 0
  if buf == api.nvim_get_current_buf() then
    M.snapshot(s)
    M.remember(s)
  end
  log.log('change', 'after_change had_cursors=%s  %s', tostring(s.had_cursors), log.state())
  require('visual-multi.highlight').refresh(buf)
end

--- Checks for sessions started or ended by native commands.
local function check(buf)
  if busy[buf] or not api.nvim_buf_is_valid(buf) then
    if busy[buf] then
      log.log('check', 'skipped: plugin busy')
    end
    return
  end
  local s = M.sessions[buf]
  local n = extra_count(buf)
  if not s then
    if n > 0 then
      log.log('check', 'native cursors found, starting a session')
      s = M.start(buf)
      if s then
        s.had_cursors = true
        require('visual-multi.highlight').refresh(buf)
      end
    end
    return
  end
  if n == 0 and s.had_cursors and not s.parked and not s.parked_sel then
    log.log('check', 'extra cursors gone, ending the session')
    M.stop(buf)
    return
  end
  s.had_cursors = n > 0
  require('visual-multi.highlight').refresh(buf)
end

-- Extend mode across leaving the window or buffer. Native Visual mode ends when the
-- window changes, so the selections are remembered (s.extend, taken after every command
-- in extend mode) and selected again when the buffer is entered again.

local function is_visual(m)
  local c = (m or ''):sub(1, 1)
  return c == 'v' or c == 'V' or c == '\22'
end

--- Remembers the current selections of s, when in extend mode.
function M.snapshot(s)
  if not util.visual_mode() then
    return
  end
  local ok, list, index = pcall(require('visual-multi.regions').read)
  if ok and #list > 0 then
    s.extend = { ranges = require('visual-multi.regions').ranges(list), primary = index }
  end
end
local snapshot = M.snapshot

local group = api.nvim_create_augroup('visual-multi', { clear = true })

api.nvim_create_autocmd({ 'WinLeave', 'BufLeave' }, {
  group = group,
  callback = function()
    local s = M.sessions[api.nvim_get_current_buf()]
    if not s then
      return
    end
    if util.visual_mode() then
      snapshot(s)
      s.left_visual = s.extend
    end
    if s.left_visual then
      log.log('session', 'leaving in extend mode, %d selection(s) to restore', #s.left_visual.ranges)
      s.restore = s.left_visual
      s.left_visual = nil
    end
  end,
})

--- Skips the restore of the selections when coming back to buf: a command answered from a
--- prompt window rebuilds them itself. Called when the answer arrives (cancels a restore
--- already scheduled, and one still to come), and again with `done` once back in the window.
function M.cancel_restore(buf, done)
  local s = M.sessions[buf]
  if not s then
    return
  end
  s.restore_seq = (s.restore_seq or 0) + 1
  if done then
    s.skip_restore = nil
    s.restore = nil
  else
    s.skip_restore = true
  end
end

api.nvim_create_autocmd({ 'WinEnter', 'BufEnter' }, {
  group = group,
  callback = function()
    local buf = api.nvim_get_current_buf()
    local s = M.sessions[buf]
    if not (s and s.restore) then
      return
    end
    local r = s.restore
    s.restore = nil
    if s.skip_restore then
      return
    end
    s.restore_seq = (s.restore_seq or 0) + 1
    local seq = s.restore_seq
    vim.schedule(function()
      if M.sessions[buf] ~= s or s.restore_seq ~= seq or api.nvim_get_current_buf() ~= buf or util.visual_mode() then
        return
      end
      log.log('session', 'back in the buffer, restoring %d selection(s)', #r.ranges)
      require('visual-multi.regions').select(r.ranges, r.primary)
    end)
  end,
})

api.nvim_create_autocmd('CmdAtom', {
  group = group,
  callback = function(ev)
    local buf = api.nvim_get_current_buf()
    local s = M.sessions[buf]
    if log.on and (s or extra_count(buf) > 0) then
      local data = vim.deepcopy(ev.data or {})
      for k, v in pairs(data) do
        if type(v) == 'string' then
          data[k] = vim.fn.keytrans(v)
        end
      end
      log.log('CmdAtom', '%s  %s', data, log.state())
    end
    if s then
      -- A command ran in this buffer after Visual mode ended: it was not left by leaving the window.
      s.left_visual = nil
      snapshot(s)
      if s.unpark_pending and api.nvim_get_mode().mode:sub(1, 1) ~= 'i' then
        s.unpark_pending = nil
        log.log('single', 'Insert mode done, restoring parked cursors')
        require('visual-multi.modes').unpark_all(s)
      end
    end
    if s and s.quit_pending then
      log.log('session', 'quit_pending: ending after Insert mode')
      s.quit_pending = nil
      M.stop(buf)
      return
    end
    check(buf)
    s = M.sessions[buf]
    if s and not s.parked then
      M.remember(s)
    end
  end,
})

api.nvim_create_autocmd('ModeChanged', {
  group = group,
  callback = function(ev)
    local buf = api.nvim_get_current_buf()
    local s = M.sessions[buf]
    local from = vim.v.event.old_mode or ''
    local to = vim.v.event.new_mode or ''
    if log.on and (s or extra_count(buf) > 0) then
      log.log('mode', '%s -> %s', from, to)
    end
    require('visual-multi.highlight').mode_changed(buf)
    if s and is_visual(from) and (to == 'n' or to:sub(1, 1) == 'c') then
      s.left_visual = s.extend
    end
    -- Whether the command line was entered from extend mode: the :VM* commands then read
    -- each selection from the '< and '> marks at every cursor the command is replayed at.
    if s and to:sub(1, 1) == 'c' and from:sub(1, 1) ~= 'c' then
      s.ex_visual = is_visual(from)
    end
    -- Single Region mode, once the change has settled (see M.settle): with
    -- single_mode_reset_on_switch, switching between cursor and extend mode turns it off;
    -- otherwise entering extend mode parks the other selections.
    if s and s.single and not util.cascading() and not busy[buf] then
      s.switch_pending = true
      if not s.parked_sel and is_visual(to) then
        s.park_pending = true
      end
      vim.schedule(function()
        M.settle(buf, true)
      end)
    end
    -- Single Region mode: park the other cursors while in Insert mode.
    if s and to == 'i' then
      if s.jumping then
        s.jumping = nil
      elseif s.single and not s.parked then
        log.log('single', 'entering Insert mode with %s, parking the other cursors', s.insert_cmd or 'i')
        require('visual-multi.modes').park_all(s)
      end
    elseif s and from == 'i' and s.parked and not s.jumping then
      -- Restored on the next CmdAtom: the insert is replayed at every cursor that exists
      -- when its command ends, so the parked ones must come back only after that.
      s.unpark_pending = true
    end
    if s and from:sub(1, 1) == 'i' and cfg().quit_after_leaving_insert_mode then
      s.quit_pending = true
      return
    end
    check(buf)
  end,
})

--- After a mode change in Single Region mode: turns the mode off if the session switched
--- between cursor and extend mode (single_mode_reset_on_switch), else parks the other
--- selections if extend mode was entered. Run from a scheduled callback, which waits for the
--- cascade and for keys the action fed, and from the next key, since typeahead (fast typing,
--- a mapping) runs before scheduled callbacks. Actions pass through other modes on their way
--- (`n` leaves Visual mode to select again), so the mode is judged only once settled:
--- `settled` is false for a key the user did not type (a fed key may be mid-action).
function M.settle(buf, settled)
  local s = M.sessions[buf]
  if not s or util.cascading() then
    return
  end
  if settled and s.switch_pending then
    local mode = api.nvim_get_mode().mode
    local kind = mode == 'n' and 'cursor' or is_visual(mode) and 'extend' or nil
    -- Insert, Command-line and Operator-pending mode: judged when they end.
    if kind then
      s.switch_pending = nil
      if s.single and kind ~= s.single_kind and cfg().single_mode_reset_on_switch then
        log.log('single', 'switched to %s mode, turning Single Region mode off', kind)
        s.park_pending = nil
        require('visual-multi.modes').set_single(s, false)
      end
    end
  end
  if s.park_pending then
    s.park_pending = nil
    require('visual-multi.modes').park_selections()
  end
end

-- The command that enters Insert mode, so <Tab> in Single Region mode can repeat it.
local INSERT = { i = true, a = true, I = true, A = true }
vim.on_key(function(_, typed)
  M.settle(api.nvim_get_current_buf(), typed ~= nil and typed ~= '')
  if typed and INSERT[typed] and api.nvim_get_mode().mode == 'n' then
    local s = M.sessions[api.nvim_get_current_buf()]
    if s then
      s.insert_cmd = typed
    end
  end
end, api.nvim_create_namespace('visual-multi.insert-cmd'))

api.nvim_create_autocmd('BufWipeout', {
  group = group,
  callback = function(ev)
    M.sessions[ev.buf] = nil
  end,
})

-- The primary's mark follows the cursor, and is only in the current window.
api.nvim_create_autocmd({ 'CursorMoved', 'TextChanged', 'BufEnter', 'WinEnter' }, {
  group = group,
  callback = function()
    require('visual-multi.highlight').mark_primary()
  end,
})

-- Redraws held back during an action, and the primary's mark (an action can move the
-- cursor and bring it back to where it started, and then no CursorMoved fires).
api.nvim_create_autocmd('SafeState', {
  group = group,
  callback = function()
    require('visual-multi.highlight').safe_state()
  end,
})

api.nvim_create_autocmd('ColorScheme', {
  group = group,
  callback = function()
    require('visual-multi.highlight').define()
  end,
})

api.nvim_create_autocmd({ 'WinScrolled' }, {
  group = group,
  callback = function()
    local buf = api.nvim_get_current_buf()
    if M.sessions[buf] then
      require('visual-multi.highlight').refresh(buf)
    end
  end,
})

return M
