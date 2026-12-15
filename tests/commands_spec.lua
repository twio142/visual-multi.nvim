local H = require('helpers')
local L = H.L

--- Session with a one-word selection on each line, starting at column 0.
local function words(lines)
  local c = H.child()
  c:buf(lines, { 1, 0 })
  c:type(('<C-Down>'):rep(#lines - 1) .. 'viw')
  return c
end

describe('Align', function()
  it('\\\\a aligns cursors to the rightmost column', function()
    local c = H.child()
    c:buf({ 'a = 1', 'bbb = 2' }, { 1, 2 })
    c:place({ { 2, 4 }, { 1, 2 } })
    c:type(L .. 'a')
    c:expect_lines({ 'a   = 1', 'bbb = 2' })
  end)

  -- Align is cursor-mode only in v2 (v1 also ran it from extend mode, with odd results).
  it_v2('is not mapped in extend mode', function()
    local c = H.child()
    c:buf({ 'a = 1', 'bbb = 2' }, { 1, 0 })
    c:type('<C-Down>v')
    c:expect_mode('v')
    H.eq(c:bufmap('x', L .. 'a'), nil)
    H.eq(c:bufmap('x', L .. '<lt>'), nil)
    H.eq(c:bufmap('x', L .. '>'), nil)
  end)

  it('\\\\< aligns by character', function()
    local c = H.child()
    c:buf({ 'a = 1', 'bbb = 2' }, { 1, 0 })
    c:type('<C-Down>' .. L .. '<lt>=')
    c:expect_lines({ 'a   = 1', 'bbb = 2' })
  end)

  it_v2('\\\\< reads its character silently', function()
    local c = H.child()
    c:buf({ 'a = 1', 'bbb = 2' }, { 1, 0 })
    c:type('<C-Down>')
    local before = c:lua('return vim.fn.execute("messages")')
    c:type(L .. '<lt>=')
    c:expect_lines({ 'a   = 1', 'bbb = 2' })
    H.eq(c:notes(), {})
    H.eq(c:lua('return vim.fn.execute("messages")'), before)
  end)

  it('[count]\\\\< reads count chars and aligns on each in turn', function()
    local c = H.child()
    c:buf({ 'a = 1, b', 'bbb = 22, c' }, { 1, 0 })
    c:type('<C-Down>2' .. L .. '<lt>=,')
    c:expect_lines({ 'a   = 1 , b', 'bbb = 22, c' })
  end)

  it('\\\\< removes cursors whose line has no match', function()
    local c = H.child()
    c:buf({ 'a = 1', 'bbb 2', 'cc = 3' }, { 1, 0 })
    c:type('2<C-Down>' .. L .. '<lt>=')
    c:expect_lines({ 'a  = 1', 'bbb 2', 'cc = 3' })
    H.eq(c:status().count, 2)
  end)

  it('\\\\> aligns by regex', function()
    local c = H.child()
    c:buf({ 'a := 1', 'bbb := 2' }, { 1, 0 })
    c:type('<C-Down>' .. L .. '>:=<CR>')
    c:expect_lines({ 'a   := 1', 'bbb := 2' })
  end)
end)

describe('Transpose and Rotate', function()
  it('swaps two selections on different lines', function()
    local c = words({ 'foo x', 'bar x' })
    c:type(L .. 't')
    c:expect_lines({ 'bar x', 'foo x' })
  end)

  it('swaps within each line when lines have the same number of selections', function()
    local c = H.child()
    c:buf({ 'a b', 'c d' }, { 1, 0 })
    c:type(L .. '/\\w<CR>nnn')
    H.eq(c:status().count, 4)
    c:type(L .. 't')
    c:expect_lines({ 'b a', 'd c' })
  end)

  it('cycles more than two selections', function()
    local c = words({ 'a', 'b', 'c' })
    c:type(L .. 't')
    c:expect_lines({ 'b', 'c', 'a' })
  end)

  it('Rotate (unbound by default) cycles selections', function()
    local c = H.child({ maps = { rotate = '<F5>' } })
    c:buf({ 'a', 'b', 'c' }, { 1, 0 })
    c:type('2<C-Down>v<F5>')
    c:expect_lines({ 'b', 'c', 'a' })
  end)
end)

describe('Duplicate', function()
  it('duplicates every selection in place and keeps the originals selected', function()
    local c = words({ 'foo', 'bar' })
    c:type(L .. 'd')
    c:expect_lines({ 'foofoo', 'barbar' })
    c:expect_texts({ 'foo', 'bar' })
  end)
end)

describe('Split Regions', function()
  it('subtracts a pattern from every selection', function()
    local c = H.child()
    c:buf({ 'a,b,c' }, { 1, 0 })
    c:type('v4l' .. L .. 'a' .. L .. 's,<CR>')
    c:expect_regions({ { 1, 0, 'a' }, { 1, 2, 'b' }, { 1, 4, 'c' } })
  end)
end)

describe('Visual Add', function()
  it('starts a session with the Visual selection as a region', function()
    local c = H.child()
    c:buf({ 'foo bar' }, { 1, 0 })
    c:type('vll' .. L .. 'a')
    c:expect_active(true)
    c:expect_mode('v')
    c:expect_regions({ { 1, 0, 'foo' } })
  end)
end)

describe('Numbers', function()
  local function three()
    local c = H.child()
    c:buf({ 'a', 'b', 'c' }, { 1, 0 })
    c:type('2<C-Down>')
    return c
  end

  it('\\\\N prepends numbers using start/step/separator', function()
    local c = three()
    c:type(L .. 'N<C-u>1/1/. <CR>')
    c:expect_lines({ '1. a', '2. b', '3. c' })
  end)

  it('\\\\n appends numbers', function()
    local c = three()
    c:type(L .. 'n<C-u>2/2/ <CR>')
    c:expect_lines({ 'a 2', 'b 4', 'c 6' })
  end)

  it('[count] sets the start', function()
    local c = three()
    c:type('5' .. L .. 'N<CR>')
    c:expect_lines({ '5a', '6b', '7c' })
  end)

  it('Zero Numbers start at 0', function()
    local c = three()
    c:type(L .. '0N<CR>')
    c:expect_lines({ '0a', '1b', '2c' })
    local d = three()
    d:type(L .. '0n<CR>')
    d:expect_lines({ 'a0', 'b1', 'c2' })
  end)
end)

describe('Transform Regions', function()
  it('%n evaluates the text as a number', function()
    local c = words({ '1 x', '2 x' })
    c:type(L .. 'e%n * 10<CR>')
    c:expect_lines({ '10 x', '20 x' })
  end)

  it('%t is the text, %i the 0-based index, %N the count', function()
    local c = words({ 'a', 'b', 'c' })
    c:type(L .. 'e%t . %i . %N<CR>')
    c:expect_lines({ 'a03', 'b13', 'c23' })
  end)
end)

describe('Shrink and Enlarge', function()
  it('\\\\- shrinks every selection from both sides', function()
    local c = H.child()
    c:buf({ 'foobar' }, { 1, 1 })
    c:type('vll' .. L .. 'a')
    c:expect_texts({ 'oob' })
    c:type(L .. '-')
    c:expect_texts({ 'o' })
  end)

  it('\\\\+ enlarges every selection on both sides', function()
    local c = H.child()
    c:buf({ 'foobar' }, { 1, 1 })
    c:type('vll' .. L .. 'a' .. L .. '+')
    c:expect_regions({ { 1, 0, 'fooba' } })
  end)
end)

describe('Move Left/Right', function()
  it('<M-S-Right> moves every selection right, keeping its text', function()
    local c = H.child()
    c:buf({ 'a foo b' }, { 1, 2 })
    c:type('<C-n><M-S-Right>')
    c:expect_lines({ 'a  foob' })
    c:expect_regions({ { 1, 3, 'foo' } })
  end)

  it('<M-S-Left> moves every selection left', function()
    local c = H.child()
    c:buf({ 'a foo b' }, { 1, 2 })
    c:type('<C-n><M-S-Left>')
    c:expect_lines({ 'afoo  b' })
    c:expect_regions({ { 1, 1, 'foo' } })
  end)
end)

describe('Case Conversion Menu', function()
  local cases = {
    { 'u', 'foobar x' },
    { 'U', 'FOOBAR x' },
    { 'C', 'Foobar x' },
    { 't', 'Foo Bar x' },
    { 'c', 'fooBar x' },
    { 'P', 'FooBar x' },
    { 's', 'foo_bar x' },
    { 'S', 'FOO_BAR x' },
    { '-', 'foo-bar x' },
    { '.', 'foo.bar x' },
    { '<Space>', 'foo bar x' },
  }
  for _, case in ipairs(cases) do
    it(('%s converts the selection'):format(case[1]), function()
      local c = H.child()
      c:buf({ 'fooBar x' }, { 1, 0 })
      c:type('<C-n>' .. L .. 'C' .. case[1])
      c:expect_lines({ case[2] })
    end)
  end

  it_v2('each conversion is its own keymap with a description, and no menu is shown', function()
    local c = H.child()
    c:buf({ 'fooBar x' }, { 1, 0 })
    c:type('<C-n>')
    for _, case in ipairs(cases) do
      local m = c:bufmap('x', L .. 'C' .. case[1])
      H.truthy(m and m.desc and m.desc ~= '', 'mapped with a desc: ' .. case[1])
    end
    local before = c:lua('return vim.fn.execute("messages")')
    c:type(L .. 'CU')
    c:expect_lines({ 'FOOBAR x' })
    H.eq(c:notes(), {})
    H.eq(c:lua('return vim.fn.execute("messages")'), before)
  end)

  it('works on inner words in cursor mode', function()
    local c = H.child()
    c:buf({ 'fooBar', 'fooBar' }, { 1, 2 })
    c:type('<C-Down>' .. L .. 'CU')
    c:expect_lines({ 'FOOBAR', 'FOOBAR' })
  end)
end)

describe('Run at cursors', function()
  it('\\\\z runs a normal command at every cursor', function()
    local c = H.child()
    c:buf({ 'a b c', 'a b c' }, { 1, 0 })
    c:type('<C-Down>' .. L .. 'zdw<CR>')
    c:expect_lines({ 'b c', 'b c' })
  end)

  it('\\\\z runs a Visual command on every selection in extend mode', function()
    local c = H.child()
    c:buf({ 'foo foo' }, { 1, 0 })
    c:type('<C-n>n' .. L .. 'zU<CR>')
    c:expect_lines({ 'FOO FOO' })
  end)

  -- which-key puts buffer-local triggers on prefixes such as g; they must not swallow the
  -- command at any region.
  it_v2('\\\\z runs gU at every selection despite a which-key trigger on g', function()
    local c = H.child()
    c:buf({ 'foo', 'foo', 'foo' }, { 1, 0 })
    c:lua([[
      _G.wk_hits = 0
      for _, m in ipairs({ 'n', 'x' }) do
        vim.keymap.set(m, 'g', function() _G.wk_hits = _G.wk_hits + 1 end, { buffer = true, nowait = true, desc = 'which-key-trigger' })
      end
    ]])
    c:type('<C-n>nn' .. L .. 'zgU<CR>')
    c:expect_lines({ 'FOO', 'FOO', 'FOO' })
    H.eq(c:lua('return _G.wk_hits'), 0)
    H.truthy(c:bufmap('x', 'g'), 'trigger put back')
  end)

  it('\\\\Z repeats the last run command', function()
    local c = H.child()
    c:buf({ 'a b c', 'a b c' }, { 1, 0 })
    c:type('<C-Down>' .. L .. 'zdw<CR>' .. L .. 'Z')
    c:expect_lines({ 'c', 'c' })
  end)

  it('\\\\x runs an Ex command at every cursor line', function()
    local c = H.child()
    c:buf({ 'a', 'x', 'a' }, { 1, 0 })
    c:place({ { 3, 0 }, { 1, 0 } })
    c:type(L .. 'xs/a/b/<CR>')
    c:expect_lines({ 'b', 'x', 'b' })
  end)

  it('\\\\X repeats the last Ex command', function()
    local c = H.child()
    c:buf({ 'a a', 'a a' }, { 1, 0 })
    c:type('<C-Down>' .. L .. 'xs/a/b/<CR>' .. L .. 'X')
    c:expect_lines({ 'b b', 'b b' })
  end)

  it('\\\\@ runs a macro at every cursor', function()
    local c = H.child()
    c:buf({ 'abc', 'abc' }, { 1, 0 })
    c:lua('vim.fn.setreg("q", "xx")')
    c:type('<C-Down>' .. L .. '@q')
    c:expect_lines({ 'c', 'c' })
  end)

  it('\\\\. repeats the last change made before the session', function()
    local c = H.child()
    c:buf({ 'abc', 'abc', 'abc' }, { 1, 0 })
    c:type('x')
    c:place({ { 2, 0 }, { 3, 0 } })
    c:type(L .. '.')
    c:expect_lines({ 'bc', 'bc', 'bc' })
  end)
end)

-- Prompt UIs like snacks.input ask in a floating window and answer later, after Visual mode
-- was left. Commands must still apply to the regions they were started on.
describe('prompt in a window of its own', function()
  local function window_input(c, answers)
    c:lua([[
      local answers = ...
      vim.ui.input = function(opts, on_confirm)
        local buf = vim.api.nvim_create_buf(false, true)
        local win = vim.api.nvim_open_win(buf, true, { relative = 'editor', row = 1, col = 1, width = 20, height = 1 })
        vim.schedule(function()
          vim.api.nvim_win_close(win, true)
          on_confirm(table.remove(answers, 1))
        end)
      end
    ]], answers)
  end

  it_v2('\\\\e transforms every selection', function()
    local c = words({ '1 x', '2 x' })
    window_input(c, { '%n * 10' })
    c:type(L .. 'e')
    c:expect_lines({ '10 x', '20 x' })
    c:expect_mode('v')
    c:expect_texts({ '10', '20' })
  end)

  it_v2('R replaces a pattern inside every selection', function()
    local c = H.child()
    c:buf({ 'foo-bar x foo-bar' }, { 1, 0 })
    c:type(L .. '/foo-bar<CR>n')
    window_input(c, { '-', '_' })
    c:type('R')
    c:expect_lines({ 'foo_bar x foo_bar' })
  end)

  it_v2('\\\\z runs a Visual command on every selection', function()
    local c = H.child()
    c:buf({ 'foo foo' }, { 1, 0 })
    c:type('<C-n>n')
    window_input(c, { '~' })
    c:type(L .. 'z')
    c:expect_lines({ 'FOO FOO' })
  end)

  it_v2('cancelling keeps the selections', function()
    local c = words({ 'foo', 'bar' })
    window_input(c, {})
    c:type(L .. 'e')
    c:expect_lines({ 'foo', 'bar' })
    c:expect_mode('v')
    c:expect_texts({ 'foo', 'bar' })
  end)
end)

describe('Run Ex', function()
  it_v2('\\\\x goes on past lines where the command fails', function()
    local c = H.child()
    c:buf({ 'a', 'x', 'a' }, { 1, 0 })
    c:type('2<C-Down>' .. L .. 'xs/a/b/<CR>')
    c:expect_lines({ 'b', 'x', 'b' })
  end)
end)

-- The Tools Menu is dropped: its items are separate commands, and region info is status().regions.
describe('Tools Menu', function()
  it_v2('is not a session keymap', function()
    local c = H.child()
    c:buf({ 'foo' }, { 1, 0 })
    c:type('<C-n>')
    H.eq(c:bufmap('n', L .. '`'), nil)
  end)
end)
