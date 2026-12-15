-- require('visual-multi').actions: one function per action in keymaps.lua.
-- Actions without an implementation yet are stubs that do nothing.

local A = {}

for name in pairs(require('visual-multi.keymaps').names()) do
  A[name] = function() end
end

-- Modules are loaded when an action first runs, so requiring the plugin stays cheap.
local function lazy(mod, fn, ...)
  local args = { ... }
  return function(opts)
    local m = require(mod)
    local call = vim.list_extend(vim.deepcopy(args), { opts })
    return m[fn](unpack(call, 1, #args + 1))
  end
end

local search, cursors, modes, inc = 'visual-multi.search', 'visual-multi.cursors', 'visual-multi.modes', 'visual-multi.commands.increment'

A.find_under = lazy(search, 'find_under')
A.find_subword_under = lazy(search, 'find_subword_under')
A.find_next = lazy(search, 'find', 1)
A.find_prev = lazy(search, 'find', -1)
A.goto_next = lazy(search, 'goto_region', 1)
A.goto_prev = lazy(search, 'goto_region', -1)
A.skip_region = lazy(search, 'skip_region')
A.remove_region = lazy(search, 'remove_region')
A.remove_last_region = lazy(search, 'remove_last_region')
A.select_all = lazy(search, 'select_all')
A.visual_all = lazy(search, 'visual_all')
A.start_regex_search = lazy(search, 'start_regex_search')
A.visual_add = lazy(search, 'visual_add')
A.case_setting = lazy(search, 'case_setting')
A.toggle_whole_word = lazy(search, 'toggle_whole_word')

A.add_cursor_down = lazy(cursors, 'add_cursor_vertical', 1)
A.add_cursor_up = lazy(cursors, 'add_cursor_vertical', -1)
A.add_cursor_at_pos = lazy(cursors, 'add_cursor_at_pos')
A.mouse_word = lazy(cursors, 'mouse_word')
A.mouse_column = lazy(cursors, 'mouse_column')

A.exit = lazy(modes, 'exit')
A.switch_mode = lazy(modes, 'switch_mode')
A.toggle_mappings = lazy(modes, 'toggle_mappings')
A.toggle_single_region = lazy(modes, 'toggle_single_region')
A.toggle_follow = lazy(modes, 'toggle_follow')
A.insert_paste = lazy(modes, 'insert_paste')
A.insert_next = lazy(modes, 'insert_jump', 1)
A.insert_prev = lazy(modes, 'insert_jump', -1)

local filters = 'visual-multi.filters'
A.visual_regex = lazy(filters, 'visual_regex')
A.visual_find = lazy(filters, 'visual_find')
A.slash_search = lazy(filters, 'slash_search')
A.goto_regex_remove = lazy(filters, 'goto_regex', true)
A.find_char = lazy(filters, 'find_char', 'f')
A.find_char_back = lazy(filters, 'find_char', 'F')
A.till_char = lazy(filters, 'find_char', 't')
A.till_char_back = lazy(filters, 'find_char', 'T')
A.filter_regions = lazy(filters, 'filter_regions')
A.one_per_line = lazy(filters, 'one_per_line')
A.remove_every_n_regions = lazy(filters, 'remove_every_n_regions')
A.merge_regions = lazy(filters, 'merge_regions')
A.select_operator = lazy(filters, 'select_operator')
A.find_operator = lazy(filters, 'find_operator')
A.reselect_last = lazy(filters, 'reselect_last')

A.visual_cursors = lazy(cursors, 'visual_cursors')
A.add_cursor_by_motion = lazy(cursors, 'add_cursor_by_motion')
A.select_cursor_down = lazy(cursors, 'select_cursor_vertical', 1)
A.select_cursor_up = lazy(cursors, 'select_cursor_vertical', -1)

local text, align, run = 'visual-multi.commands.text', 'visual-multi.commands.align', 'visual-multi.commands.run'
for _, kind in ipairs({ 'lower', 'upper', 'capitalize', 'title', 'camel', 'pascal', 'snake', 'snake_upper', 'dash', 'dot', 'space' }) do
  A['case_' .. kind] = lazy(text, 'case', kind)
end
A.transpose = lazy(text, 'transpose')
A.rotate = lazy(text, 'rotate')
A.duplicate = lazy(text, 'duplicate')
A.split_regions = lazy(text, 'split_regions')
A.numbers = lazy(text, 'numbers', false, false)
A.numbers_append = lazy(text, 'numbers', false, true)
A.zero_numbers = lazy(text, 'numbers', true, false)
A.zero_numbers_append = lazy(text, 'numbers', true, true)
A.transform_regions = lazy(text, 'transform_regions')
A.replace_pattern = lazy(text, 'replace_pattern')
A.shrink = lazy(text, 'resize', false)
A.enlarge = lazy(text, 'resize', true)
A.move_left = lazy(text, 'move', -1)
A.move_right = lazy(text, 'move', 1)
A.align = lazy(align, 'align')
A.align_char = lazy(align, 'align_char')
A.align_regex = lazy(align, 'align_regex')
A.run = lazy(run, 'run')
A.run_last = lazy(run, 'run_last')
A.run_ex = lazy(run, 'run_ex')
A.run_last_ex = lazy(run, 'run_last_ex')
A.run_macro = lazy(run, 'run_macro')
A.run_dot = lazy(run, 'run_dot')
A.insert_line_start = lazy(run, 'insert_line', 'I')
A.insert_line_end = lazy(run, 'insert_line', 'A')
A.smart_case_change = lazy(run, 'smart_case_change')
A.command_line = lazy('visual-multi.commands.tools', 'command_line')

A.g_increase = lazy(inc, 'g_increase')
A.g_decrease = lazy(inc, 'g_decrease')
A.alpha_increase = lazy(inc, 'alpha_increase')
A.alpha_decrease = lazy(inc, 'alpha_decrease')

-- With setup({ debug = true }), every action logs its call, the regions after it, and any error.
local log = require('visual-multi.log')
for name, fn in pairs(A) do
  A[name] = function(opts)
    if not log.on then
      return fn(opts)
    end
    log.log('action', '%s opts=%s count=%d  before: %s', name, opts or {}, vim.v.count, log.state())
    local res = { xpcall(fn, debug.traceback, opts) }
    if not res[1] then
      log.log('ERROR', '%s: %s', name, res[2])
      error(res[2], 0)
    end
    log.log('action', '%s done  after: %s', name, log.state())
    return unpack(res, 2, table.maxn(res))
  end
end

return A
