-- vm.actions: one Lua function per keymap (v2 only; v1 has <Plug> maps instead).

local H = require('helpers')
local L = H.L

-- Every default keymap: { mode, key, action }. Grouped by the state in which the map exists.
local PERMANENT = {
  { 'n', '<C-n>', 'find_under' },
  { 'x', '<C-n>', 'find_subword_under' },
  { 'n', L .. 'A', 'select_all' },
  { 'n', L .. '/', 'start_regex_search' },
  { 'n', L .. '\\', 'add_cursor_at_pos' },
  { 'n', '<C-Down>', 'add_cursor_down' },
  { 'n', '<C-Up>', 'add_cursor_up' },
  { 'n', L .. 'gS', 'reselect_last' },
  { 'x', L .. 'A', 'visual_all' },
  { 'x', L .. '/', 'visual_regex' },
  { 'x', L .. 'f', 'visual_find' },
  { 'x', L .. 'c', 'visual_cursors' },
  { 'x', L .. 'a', 'visual_add' },
}

local MOUSE = {
  { 'n', '<C-RightMouse>', 'mouse_word' },
  { 'n', '<M-C-RightMouse>', 'mouse_column' },
}

-- Session maps in cursor mode (Normal mode).
local CURSOR = {
  { 'n', '<Esc>', 'exit' },
  { 'n', 'v', 'switch_mode' },
  { 'n', L .. '<CR>', 'toggle_single_region' },
  { 'n', L .. '<Space>', 'toggle_mappings' },
  { 'n', 'n', 'find_next' },
  { 'n', 'N', 'find_prev' },
  { 'n', ']', 'goto_next' },
  { 'n', '[', 'goto_prev' },
  { 'n', 'q', 'skip_region' },
  { 'n', 'Q', 'remove_region' },
  { 'n', L .. 'q', 'remove_last_region' },
  { 'n', L .. 'R', 'remove_every_n_regions' },
  { 'n', 's', 'select_operator' },
  { 'n', 'm', 'find_operator' },
  { 'n', 'g/', 'slash_search' },
  { 'n', L .. 'g', 'goto_regex' },
  { 'n', L .. 'G', 'goto_regex_remove' },
  { 'n', L .. 'c', 'case_setting' },
  { 'n', L .. 'w', 'toggle_whole_word' },
  { 'n', L .. 'Cu', 'case_lower' },
  { 'n', L .. 'CU', 'case_upper' },
  { 'n', L .. 'CC', 'case_capitalize' },
  { 'n', L .. 'Ct', 'case_title' },
  { 'n', L .. 'Cc', 'case_camel' },
  { 'n', L .. 'CP', 'case_pascal' },
  { 'n', L .. 'Cs', 'case_snake' },
  { 'n', L .. 'CS', 'case_snake_upper' },
  { 'n', L .. 'C-', 'case_dash' },
  { 'n', L .. 'C.', 'case_dot' },
  { 'n', L .. 'C<Space>', 'case_space' },
  { 'n', L .. 'L', 'one_per_line' },
  { 'n', L .. 'f', 'filter_regions' },
  { 'n', L .. 'm', 'merge_regions' },
  { 'n', L .. 't', 'transpose' },
  { 'n', L .. 'a', 'align' },
  { 'n', L .. '<', 'align_char' },
  { 'n', L .. '>', 'align_regex' },
  { 'n', L .. 'N', 'numbers' },
  { 'n', L .. 'n', 'numbers_append' },
  { 'n', L .. '0N', 'zero_numbers' },
  { 'n', L .. '0n', 'zero_numbers_append' },
  { 'n', L .. '-', 'shrink' },
  { 'n', L .. '+', 'enlarge' },
  { 'n', 'g<C-a>', 'g_increase' },
  { 'n', 'g<C-x>', 'g_decrease' },
  { 'n', L .. '<C-a>', 'alpha_increase' },
  { 'n', L .. '<C-x>', 'alpha_decrease' },
  { 'n', L .. 'z', 'run' },
  { 'n', L .. 'Z', 'run_last' },
  { 'n', L .. 'x', 'run_ex' },
  { 'n', L .. 'X', 'run_last_ex' },
  { 'n', L .. '@', 'run_macro' },
  { 'n', L .. '.', 'run_dot' },
}

-- Session maps in extend mode (Visual mode), including the extend-only ones.
local EXTEND = {
  { 'x', '<Esc>', 'exit' },
  { 'x', 'v', 'switch_mode' },
  { 'x', 'n', 'find_next' },
  { 'x', 'q', 'skip_region' },
  { 'x', L .. 'f', 'filter_regions' },
  { 'x', L .. 'c', 'case_setting' },
  { 'x', L .. '/', 'start_regex_search' },
  { 'x', L .. 'A', 'select_all' },
  { 'x', L .. 'd', 'duplicate' },
  { 'x', L .. 's', 'split_regions' },
  { 'x', L .. 'e', 'transform_regions' },
  { 'x', '<M-S-Left>', 'move_left' },
  { 'x', '<M-S-Right>', 'move_right' },
  { 'x', 'R', 'replace_pattern' },
  { 'x', 'gc', 'smart_case_change' },
  { 'x', 'I', 'insert_line_start' },
  { 'x', 'A', 'insert_line_end' },
  { 'x', '<M-C-Down>', 'select_cursor_down' },
  { 'x', '<M-C-Up>', 'select_cursor_up' },
}

local INSERT = {
  { 'i', '<Tab>', 'insert_next' },
  { 'i', '<S-Tab>', 'insert_prev' },
  { 'i', '<C-v>', 'insert_paste' },
}

-- Unbound by default; reachable through `maps` or vm.actions.
local UNBOUND = { 'add_cursor_by_motion', 'rotate' }

--- Replaces every action with a spy, calls each map's callback, and returns the actions that ran.
local function called(c, list)
  return c:lua([[
    local actions = require('visual-multi').actions
    local calls = {}
    for name in pairs(actions) do
      actions[name] = function() calls[#calls + 1] = name end
    end
    local out = {}
    for _, m in ipairs(...) do
      local map = vim.fn.maparg(m[2], m[1], false, true)
      calls = {}
      if map.callback then map.callback() end
      out[#out + 1] = { m[1], m[2], calls[1] or vim.NIL }
    end
    return out
  ]], list)
end

local function expected(list)
  return vim.tbl_map(function(m) return { m[1], m[2], m[3] } end, list)
end

describe('actions', function()
  it_v2('exist for every keymap and unbound command', function()
    local c = H.child()
    local missing = c:lua([[
      local actions = require('visual-multi').actions
      local out = {}
      for _, name in ipairs(...) do
        if type(actions[name]) ~= 'function' then out[#out + 1] = name end
      end
      return out
    ]], vim.list_extend(vim.tbl_map(function(m) return m[3] end,
      vim.iter({ PERMANENT, MOUSE, CURSOR, EXTEND, INSERT }):flatten():totable()), vim.deepcopy(UNBOUND)))
    H.eq(missing, {})
  end)

  it_v2('permanent keymaps call their action', function()
    local c = H.child({ mouse_mappings = true })
    local all = vim.list_extend(vim.deepcopy(PERMANENT), MOUSE)
    H.eq(called(c, all), expected(all))
  end)

  it_v2('cursor-mode session keymaps call their action', function()
    local c = H.child()
    c:buf({ 'abc', 'abc' }, { 1, 0 })
    c:type('<C-Down>')
    H.eq(called(c, CURSOR), expected(CURSOR))
  end)

  it_v2('extend-mode session keymaps call their action', function()
    local c = H.child()
    c:buf({ 'foo foo' }, { 1, 0 })
    c:type('<C-n>n')
    H.eq(called(c, EXTEND), expected(EXTEND))
  end)

  it_v2('Insert-mode keymaps call their action', function()
    local c = H.child()
    c:buf({ 'abc', 'abc' }, { 1, 0 })
    c:type('<C-Down>' .. L .. '<CR>i')
    H.eq(called(c, INSERT), expected(INSERT))
  end)

  it_v2('remapped keys call the same action', function()
    local c = H.child({ maps = { rotate = '<F5>', select_operator = 'gs' } })
    c:buf({ 'abc', 'abc' }, { 1, 0 })
    c:type('<C-Down>')
    local list = { { 'n', '<F5>', 'rotate' }, { 'n', 'gs', 'select_operator' } }
    H.eq(called(c, list), expected(list))
  end)
end)

--- Calls vm.actions[name](opts) in the child.
local function act(c, name, opts)
  c:lua([[
    local name, opts = ...
    if opts == vim.NIL then opts = nil end
    require('visual-multi').actions[name](opts)
  ]], name, opts or vim.NIL)
  c:settle()
end

--- Makes any prompt fail the test.
local function no_prompts(c)
  c:lua([[
    vim.ui.input = function(opts) error('prompted: ' .. vim.inspect(opts)) end
    vim.fn.input = function() error('prompted with input()') end
    vim.fn.getchar = function() error('read a key with getchar()') end
  ]])
end

describe('actions called from Lua', function()
  it_v2('start a session like their keymap', function()
    local c = H.child()
    c:buf({ 'foo x foo' }, { 1, 0 })
    act(c, 'find_under')
    c:expect_mode('v')
    c:expect_regions({ { 1, 0, 'foo' } })
  end)

  it_v2('session-only actions do nothing outside a session', function()
    local c = H.child()
    c:buf({ 'a', 'b' }, { 1, 0 })
    act(c, 'numbers', { start = 1, step = 1, separator = ' ' })
    c:expect_lines({ 'a', 'b' })
    c:expect_active(false)
  end)

  it_v2('opts.count replaces v:count', function()
    local c = H.child()
    c:buf({ 'a', 'b', 'c' }, { 1, 0 })
    act(c, 'add_cursor_down', { count = 2 })
    H.eq(#c:cursors(), 3)
  end)

  it_v2('start_regex_search { pattern }', function()
    local c = H.child()
    c:buf({ 'a1 b22 c333' }, { 1, 0 })
    no_prompts(c)
    act(c, 'start_regex_search', { pattern = '\\d\\+' })
    c:expect_regions({ { 1, 1, '1' } })
  end)

  it_v2('visual_regex { pattern }', function()
    local c = H.child()
    c:buf({ 'a1 b22', 'c333' }, { 1, 0 })
    no_prompts(c)
    c:type('Vj')
    act(c, 'visual_regex', { pattern = '\\d\\+' })
    c:expect_regions({ { 1, 1, '1' }, { 1, 4, '22' }, { 2, 1, '333' } })
  end)

  it_v2('filter_regions { pattern, type }', function()
    local c = H.child()
    c:buf({ 'foo1 bar foo2' }, { 1, 0 })
    c:type(':%VMSearch \\w\\+<CR>')
    no_prompts(c)
    act(c, 'filter_regions', { pattern = 'foo' })
    c:expect_texts({ 'foo1', 'foo2' })
    local d = H.child()
    d:buf({ 'foo1 bar foo2' }, { 1, 0 })
    d:type(':%VMSearch \\w\\+<CR>')
    no_prompts(d)
    act(d, 'filter_regions', { pattern = 'foo', type = 'nomatch' })
    d:expect_texts({ 'bar' })
  end)

  it_v2('split_regions { pattern }', function()
    local c = H.child()
    c:buf({ 'a,b,c' }, { 1, 0 })
    c:type('v4l' .. L .. 'a')
    no_prompts(c)
    act(c, 'split_regions', { pattern = ',' })
    c:expect_regions({ { 1, 0, 'a' }, { 1, 2, 'b' }, { 1, 4, 'c' } })
  end)

  it_v2('align_char { chars } and align_regex { pattern }', function()
    local c = H.child()
    c:buf({ 'a = 1, b', 'bbb = 22, c' }, { 1, 0 })
    c:type('<C-Down>')
    no_prompts(c)
    act(c, 'align_char', { chars = '=,' })
    c:expect_lines({ 'a   = 1 , b', 'bbb = 22, c' })
    local d = H.child()
    d:buf({ 'a := 1', 'bbb := 2' }, { 1, 0 })
    d:type('<C-Down>')
    no_prompts(d)
    act(d, 'align_regex', { pattern = ':=' })
    d:expect_lines({ 'a   := 1', 'bbb := 2' })
  end)

  it_v2('goto_regex { pattern } and goto_regex_remove { pattern }', function()
    local c = H.child()
    c:buf({ 'a = 1', 'bb = 2', 'ccc 3' }, { 1, 0 })
    c:type('2<C-Down>')
    no_prompts(c)
    act(c, 'goto_regex', { pattern = '=' })
    c:expect_cursors({ { 1, 2 }, { 2, 3 }, { 3, 0 } })
    local d = H.child()
    d:buf({ 'a = 1', 'bb = 2', 'ccc 3' }, { 1, 0 })
    d:type('2<C-Down>')
    no_prompts(d)
    act(d, 'goto_regex_remove', { pattern = '=' })
    d:expect_cursors({ { 1, 2 }, { 2, 3 } })
  end)

  it_v2('transform_regions { expr }', function()
    local c = H.child()
    c:buf({ '1 x', '2 x' }, { 1, 0 })
    c:type('<C-Down>viw')
    no_prompts(c)
    act(c, 'transform_regions', { expr = '%n * 10' })
    c:expect_lines({ '10 x', '20 x' })
  end)

  it_v2('numbers and numbers_append { start, step, separator }', function()
    local c = H.child()
    c:buf({ 'a', 'b', 'c' }, { 1, 0 })
    c:type('2<C-Down>')
    no_prompts(c)
    act(c, 'numbers', { start = 1, step = 1, separator = '. ' })
    c:expect_lines({ '1. a', '2. b', '3. c' })
    local d = H.child()
    d:buf({ 'a', 'b', 'c' }, { 1, 0 })
    d:type('2<C-Down>')
    no_prompts(d)
    act(d, 'numbers_append', { start = 2, step = 2, separator = ' ' })
    d:expect_lines({ 'a 2', 'b 4', 'c 6' })
  end)

  it_v2('select_operator { textobj } and find_operator { textobj }', function()
    local c = H.child()
    c:buf({ '(foo bar) (foo baz)' }, { 1, 1 })
    c:type('<C-n>n')
    no_prompts(c)
    act(c, 'select_operator', { textobj = 'i(' })
    c:expect_texts({ 'foo bar', 'foo baz' })
    local d = H.child()
    d:buf({ 'foo x foo', '', 'foo' }, { 1, 0 })
    d:type('<C-n>')
    no_prompts(d)
    act(d, 'find_operator', { textobj = 'ip' })
    d:expect_regions({ { 1, 0, 'foo' }, { 1, 6, 'foo' } })
  end)

  it_v2('add_cursor_by_motion { motion }', function()
    local c = H.child()
    c:buf({ 'foo bar baz' }, { 1, 0 })
    no_prompts(c)
    act(c, 'add_cursor_by_motion', { motion = 'w' })
    c:expect_cursors({ { 1, 0 }, { 1, 4 } })
  end)

  it_v2('replace_pattern { pattern, replacement }', function()
    local c = H.child()
    c:buf({ 'foo-bar x foo-bar' }, { 1, 0 })
    c:type(L .. '/foo-bar<CR>n')
    no_prompts(c)
    act(c, 'replace_pattern', { pattern = '-', replacement = '_' })
    c:expect_lines({ 'foo_bar x foo_bar' })
  end)

  it_v2('run { keys }, run_ex { command }, run_macro { register }', function()
    local c = H.child()
    c:buf({ 'a b c', 'a b c' }, { 1, 0 })
    c:type('<C-Down>')
    no_prompts(c)
    act(c, 'run', { keys = 'dw' })
    c:expect_lines({ 'b c', 'b c' })
    act(c, 'run_ex', { command = 's/b/B/' })
    c:expect_lines({ 'B c', 'B c' })
    c:lua('vim.fn.setreg("q", "x")')
    act(c, 'run_macro', { register = 'q' })
    c:expect_lines({ ' c', ' c' })
  end)
end)
