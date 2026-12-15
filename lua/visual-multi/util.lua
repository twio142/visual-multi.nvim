-- Small helpers shared by every module.

local M = {}

local api = vim.api

M.ns = {
  cursors = api.nvim_create_namespace('nvim.multicursor'),
  visual = api.nvim_create_namespace('nvim.multicursor.visual'),
  heads = api.nvim_create_namespace('nvim.multicursor.cursor'),
  parked = api.nvim_create_namespace('visual-multi.parked'),
  parked_sel = api.nvim_create_namespace('visual-multi.parked.visual'),
  last = api.nvim_create_namespace('visual-multi.last'),
  matches = api.nvim_create_namespace('visual-multi.matches'),
  order = api.nvim_create_namespace('visual-multi.order'),
}

--- True while an atom is being replayed at a non-primary cursor.
function M.cascading()
  local v = vim.v.cascading
  return v == true or v == 1
end

--- Feeds keys to be run right after the current command, before any pending typeahead.
--- @param keys string keys in <> notation
--- @param remap? boolean
function M.feed(keys, remap)
  require('visual-multi.log').trace('feed', ('%s (%s)'):format(keys, remap and 'remap' or 'noremap'))
  api.nvim_feedkeys(vim.keycode(keys), remap and 'mi' or 'ni', false)
end

--- 'v', 'V', CTRL-V, or nil when not in Visual mode.
function M.visual_mode()
  local m = api.nvim_get_mode().mode:sub(1, 1)
  if m == 'v' or m == 'V' or m == '\22' then
    return m
  end
end

--- Leaves Visual mode at the primary only (no cascade).
function M.exit_visual()
  if M.visual_mode() then
    require('visual-multi.log').trace('exit_vis', 'normal! <Esc> at the primary')
    vim.cmd('normal! \27')
  end
end

--- [count] of the action: opts.count, else v:count1.
function M.count(opts)
  if opts and opts.count then
    return opts.count
  end
  return vim.v.count1
end

--- Escapes text for use as a literal search pattern (magic).
function M.literal(text)
  return (vim.fn.escape(text, [[\/.*$^~[]]):gsub('\n', [[\n]]))
end

--- Compares positions { row, col }.
function M.before(a, b)
  return a[1] < b[1] or (a[1] == b[1] and a[2] < b[2])
end

function M.same(a, b)
  return a[1] == b[1] and a[2] == b[2]
end

function M.key(p)
  return p[1] .. ':' .. p[2]
end

--- vim.ui.input for commands. The regions and mode are read before asking and passed to
--- fn(answer, state) as state.list, state.index, state.extend: a UI that asks in a window of
--- its own (snacks, dressing, ...) answers later, after Visual mode was left. Then fn runs
--- back in the original window, and the session's own restore of the selections is skipped:
--- fn returns true when it rebuilt the regions; otherwise they are restored from state.
function M.input(opts, fn)
  local regions = require('visual-multi.regions')
  local session = require('visual-multi.session')
  local win, buf = api.nvim_get_current_win(), api.nvim_get_current_buf()
  local list, index = regions.read()
  local state = { list = list, index = index, extend = M.visual_mode() ~= nil, async = false }
  function state.restore()
    if state.async and session.get(buf) and #list > 0 then
      regions.apply(list, index, false, state.extend)
    end
  end
  local returned = false
  vim.ui.input(opts, function(answer)
    if not returned then
      return fn(answer, state)
    end
    session.cancel_restore(buf)
    vim.schedule(function()
      if not api.nvim_win_is_valid(win) or api.nvim_win_get_buf(win) ~= buf then
        return
      end
      api.nvim_set_current_win(win)
      session.cancel_restore(buf, true)
      state.async = true
      require('visual-multi.log').log('input', 'answer after the prompt window: %s', answer)
      if not fn(answer, state) then
        state.restore()
      end
    end)
  end)
  returned = true
end

function M.warn(msg)
  require('visual-multi.log').trace('warn', msg)
  if require('visual-multi.config').options.show_warnings then
    vim.notify('visual-multi: ' .. msg, vim.log.levels.WARN)
  end
end

function M.error(msg)
  require('visual-multi.log').trace('ERROR', msg)
  vim.notify('visual-multi: ' .. msg, vim.log.levels.ERROR)
end

return M
