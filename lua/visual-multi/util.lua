-- Small helpers shared by every module.

local M = {}

local api = vim.api

M.ns = {
  cursors = api.nvim_create_namespace('nvim.multicursor'),
  visual = api.nvim_create_namespace('nvim.multicursor.visual'),
  heads = api.nvim_create_namespace('nvim.multicursor.cursor'),
  parked = api.nvim_create_namespace('visual-multi.parked'),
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
