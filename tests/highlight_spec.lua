-- v2.0 draws regions with the VM groups (linked as in v1) on top of native's highlights,
-- and never changes the native groups.

local H = require('helpers')

local GROUPS = { VMMono = 'IncSearch', VMExtend = 'PmenuSel', VMCursor = 'PmenuMatchSel', VMInsert = 'TabLine' }
local COLORS = {
  VMMono = 0x111111,
  VMExtend = 0x222222,
  VMCursor = 0x333333,
  VMInsert = 0x444444,
  Visual = 0x555555,
  MCursor = 0x666666,
  MCursorVisual = 0x777777,
}

local function hl(c, name)
  return c:lua('return vim.api.nvim_get_hl(0, { name = ... })', name)
end

--- A child with a distinct background for each group.
local function colored()
  local c = H.child()
  c:lua([[
    vim.o.termguicolors = true
    for group, bg in pairs(...) do
      vim.api.nvim_set_hl(0, group, { bg = bg })
    end
  ]], COLORS)
  return c
end

--- The group whose background the cells at { row, col } (1-based) have, or 0 for none.
local function cells(c, positions)
  -- Without a UI the screen grid is brought up to date only after an inspection of it, so
  -- inspect once and read in the next request.
  c:lua('vim.api.nvim__inspect_cell(1, 0, 0)')
  local bgs = c:lua([[
    return vim.tbl_map(function(p)
      local cell = vim.api.nvim__inspect_cell(1, p[1] - 1, p[2] - 1)
      return cell[2] and cell[2].background or 0
    end, ...)
  ]], positions)
  return vim.tbl_map(function(bg)
    for group, color in pairs(COLORS) do
      if color == bg then
        return group
      end
    end
    return bg
  end, bgs)
end

describe('highlights', function()
  it_v2('defines the VM groups, linked as in v1', function()
    local c = H.child()
    for group, link in pairs(GROUPS) do
      H.eq(hl(c, group), { link = link, default = true }, group)
    end
  end)

  it_v2('keeps VM groups the user defined, and defines them again after :highlight clear', function()
    local c = H.child()
    c:lua('vim.api.nvim_set_hl(0, "VMMono", { bg = 0x123456 })')
    c:cmd('doautocmd ColorScheme')
    H.eq(hl(c, 'VMMono'), { bg = 0x123456 })
    c:cmd('highlight clear')
    c:cmd('doautocmd ColorScheme')
    H.eq(hl(c, 'VMMono'), { link = 'IncSearch', default = true })
  end)

  it_v2('never changes the native groups', function()
    local c = H.child()
    c:buf({ 'foo', 'foo' }, { 1, 0 })
    local names = { 'MCursor', 'MCursorVisual', 'Visual' }
    local before = vim.tbl_map(function(n) return hl(c, n) end, names)
    local function same(when)
      for i, n in ipairs(names) do
        H.eq(hl(c, n), before[i], n .. ' ' .. when)
      end
    end
    c:type('<C-Down>')
    same('in cursor mode')
    c:type('v')
    same('in extend mode')
    c:type('vi')
    same('in insert mode')
    c:type('<Esc><Esc>')
    same('after the session')
  end)

  it_v2('cursor mode: the primary is VMMono, the extra cursors native', function()
    local c = colored()
    c:buf({ 'foo bar', 'foo bar' }, { 1, 0 })
    c:type('<C-Down>')
    -- Line 2 has the primary.
    H.eq(cells(c, { { 1, 1 }, { 2, 1 }, { 2, 2 } }), { 'MCursor', 'VMMono', 0 })
    c:type('l')
    H.eq(cells(c, { { 1, 2 }, { 2, 1 }, { 2, 2 } }), { 'MCursor', 0, 'VMMono' })
  end)

  it_v2('extend mode: extra selections VMExtend, their moving ends VMCursor, the primary VMExtend with a VMMono cell', function()
    local c = colored()
    c:buf({ 'foo bar', 'foo bar' }, { 1, 0 })
    c:type('<C-Down>viw')
    H.eq(cells(c, { { 1, 1 }, { 1, 2 }, { 1, 3 }, { 2, 1 }, { 2, 2 }, { 2, 3 }, { 1, 5 } }), { 'VMExtend', 'VMExtend', 'VMCursor', 'VMExtend', 'VMExtend', 'VMMono', 0 })
    H.eq(c:lines(), { 'foo bar', 'foo bar' })
  end)

  it_v2('extend mode: the VMMono cell follows the primary, keeps its character and goes with the session', function()
    local c = colored()
    c:buf({ 'foo bar', 'foo bar' }, { 1, 0 })
    c:type('<C-Down>viwo')
    H.eq(cells(c, { { 2, 1 }, { 2, 3 } }), { 'VMMono', 'VMExtend' })
    H.eq(c:lua('return vim.fn.screenstring(2, 1)'), 'f')
    c:type('<Esc>')
    H.eq(cells(c, { { 2, 1 } }), { 0 })
  end)

  it_v2('extend mode: <C-n> on the last character of a word marks only that character', function()
    local c = colored()
    c:buf({ 'foo bar', 'x' }, { 1, 2 })
    c:type('<C-n>')
    H.eq(c:lua('return vim.api.nvim_win_get_cursor(0)'), { 1, 2 })
    H.eq(cells(c, { { 1, 1 }, { 1, 2 }, { 1, 3 } }), { 'VMExtend', 'VMExtend', 'VMMono' })
  end)

  it_v2('the primary selection is VMExtend through winhighlight, which comes back as it was', function()
    local c = colored()
    c:lua('vim.wo.winhighlight = "Normal:Pmenu,Visual:Search"')
    c:buf({ 'foo bar', 'foo bar' }, { 1, 0 })
    c:type('<C-Down>')
    H.eq(c:lua('return vim.wo.winhighlight'), 'Normal:Pmenu,Visual:VMExtend')
    c:type('<Esc>')
    c:expect_active(false)
    H.eq(c:lua('return vim.wo.winhighlight'), 'Normal:Pmenu,Visual:Search')
  end)

  it_v2('Visual is drawn with Visual again after the session', function()
    local c = colored()
    c:buf({ 'foo bar', 'foo bar' }, { 1, 0 })
    c:type('<C-n><Esc>')
    c:expect_active(false)
    c:type('viw')
    H.eq(cells(c, { { 1, 1 } }), { 'Visual' })
    H.eq(c:lua('return vim.wo.winhighlight'), '')
  end)

  it_v2('only the window with the session draws Visual with VMExtend', function()
    local c = colored()
    c:buf({ 'foo bar', 'foo bar' }, { 1, 0 })
    c:type('<C-Down>')
    c:cmd('split')
    c:cmd('enew')
    H.eq(c:lua('return vim.wo.winhighlight'), '', 'the split, on another buffer')
    c:cmd('wincmd w')
    H.eq(c:lua('return vim.wo.winhighlight'), 'Visual:VMExtend', 'the session window')
    c:type('<Esc>')
    H.eq(c:lua('return vim.tbl_map(function(w) return vim.wo[w].winhighlight end, vim.api.nvim_list_wins())'), { '', '' })
  end)

  it_v2('takes only its own entry out when winhighlight changed during the session', function()
    local c = colored()
    c:buf({ 'foo bar', 'foo bar' }, { 1, 0 })
    c:type('<C-Down>')
    c:lua('vim.wo.winhighlight = vim.wo.winhighlight .. ",Normal:Pmenu"')
    c:type('<Esc>')
    H.eq(c:lua('return vim.wo.winhighlight'), 'Normal:Pmenu')
  end)

  it_v2('extend mode: the VMMono cell covers a whole Tab', function()
    local c = colored()
    c:lua('vim.o.tabstop = 4')
    c:buf({ 'a\tb', 'a\tb' }, { 1, 1 })
    c:type('<C-Down>v')
    H.eq(cells(c, { { 2, 2 }, { 2, 4 }, { 2, 5 } }), { 'VMMono', 'VMMono', 0 })
  end)

  it_v2('n gives lazyredraw back as it was after selecting again', function()
    for _, lz in ipairs({ false, true }) do
      local c = H.child()
      c:lua('vim.o.lazyredraw = ...', lz)
      c:buf({ 'foo foo foo' }, { 1, 0 })
      c:type('<C-n>nn')
      c:expect_regions({ { 1, 0, 'foo' }, { 1, 4, 'foo' }, { 1, 8, 'foo' } })
      H.eq(c:lua('return vim.o.lazyredraw'), lz)
    end
  end)

  it_v2('cursor mode after extend mode: the primary is VMMono again', function()
    local c = colored()
    c:buf({ 'foo bar', 'foo bar' }, { 1, 0 })
    c:type('<C-Down>viwv')
    H.eq(cells(c, { { 2, 3 } }), { 'VMMono' })
  end)

  it_v2('Insert mode: the extra cursors are VMInsert, the primary is not drawn', function()
    local c = colored()
    c:buf({ 'foo', 'foo' }, { 1, 0 })
    c:type('<C-Down>a')
    H.eq(cells(c, { { 1, 2 }, { 2, 2 } }), { 'VMInsert', 0 })
  end)

  it_v2('draws a cursor past the end of the line', function()
    local c = colored()
    c:buf({ 'foo', 'foo' }, { 1, 0 })
    c:type('<C-Down>A')
    H.eq(cells(c, { { 1, 4 } }), { 'VMInsert' })
  end)

  it_v2('draws nothing after the session', function()
    local c = colored()
    c:buf({ 'foo', 'foo' }, { 1, 0 })
    c:type('<C-Down>')
    c:type('<Esc>')
    H.eq(cells(c, { { 1, 1 }, { 2, 1 } }), { 0, 0 })
  end)

  it_v2('highlights unselected pattern matches with Search', function()
    local c = H.child()
    c:buf({ 'foo foo foo' }, { 1, 0 })
    local function groups()
      return c:lua([[
        local ns = vim.api.nvim_create_namespace('visual-multi.matches')
        return vim.tbl_map(function(m) return m[4].hl_group end,
          vim.api.nvim_buf_get_extmarks(0, ns, 0, -1, { details = true }))
      ]])
    end
    c:type('<C-n>')
    H.eq(groups(), { 'Search', 'Search' })
    c:type('n')
    H.eq(groups(), { 'Search' })
  end)

  it_v2('draws parked cursors in Single Region mode with VMMono', function()
    local c = H.child()
    c:buf({ 'a', 'a' }, { 1, 0 })
    c:type('<C-Down>[' .. H.L .. '<CR>iX<Tab>')
    local groups = c:lua([[
      local ns = vim.api.nvim_create_namespace('visual-multi.parked')
      local out = {}
      for _, m in ipairs(vim.api.nvim_buf_get_extmarks(0, ns, 0, -1, { details = true })) do
        out[#out + 1] = m[4].hl_group
      end
      return out
    ]])
    H.eq(groups, { 'VMMono' })
  end)
end)
