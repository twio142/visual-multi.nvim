-- v2.0 draws regions with the VM groups (linked as in v1) on top of native's highlights,
-- and never changes the native groups.

local H = require('helpers')

local GROUPS = { VM_Mono = 'IncSearch', VM_Extend = 'PmenuSel', VM_Cursor = 'Visual', VM_Insert = 'DiffChange' }
local COLORS = {
  VM_Mono = 0x111111,
  VM_Extend = 0x222222,
  VM_Cursor = 0x333333,
  VM_Insert = 0x444444,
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
    c:lua('vim.api.nvim_set_hl(0, "VM_Mono", { bg = 0x123456 })')
    c:cmd('doautocmd ColorScheme')
    H.eq(hl(c, 'VM_Mono'), { bg = 0x123456 })
    c:cmd('highlight clear')
    c:cmd('doautocmd ColorScheme')
    H.eq(hl(c, 'VM_Mono'), { link = 'IncSearch', default = true })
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
      H.eq(c:lua('return vim.api.nvim_get_hl_ns({ winid = 0 })'), -1, 'window namespace ' .. when)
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

  it_v2('cursor mode: the primary is VM_Mono, the extra cursors native', function()
    local c = colored()
    c:buf({ 'foo bar', 'foo bar' }, { 1, 0 })
    c:type('<C-Down>')
    -- Line 2 has the primary.
    H.eq(cells(c, { { 1, 1 }, { 2, 1 }, { 2, 2 } }), { 'MCursor', 'VM_Mono', 0 })
    c:type('l')
    H.eq(cells(c, { { 1, 2 }, { 2, 1 }, { 2, 2 } }), { 'MCursor', 0, 'VM_Mono' })
  end)

  it_v2('extend mode: extra selections VM_Extend, their moving ends VM_Cursor, the primary Visual', function()
    local c = colored()
    c:buf({ 'foo bar', 'foo bar' }, { 1, 0 })
    c:type('<C-Down>viw')
    H.eq(cells(c, { { 1, 1 }, { 1, 2 }, { 1, 3 }, { 2, 1 }, { 2, 2 }, { 1, 5 } }), { 'VM_Extend', 'VM_Extend', 'VM_Cursor', 'Visual', 'Visual', 0 })
  end)

  it_v2('Insert mode: the extra cursors are VM_Insert, the primary is not drawn', function()
    local c = colored()
    c:buf({ 'foo', 'foo' }, { 1, 0 })
    c:type('<C-Down>a')
    H.eq(cells(c, { { 1, 2 }, { 2, 2 } }), { 'VM_Insert', 0 })
  end)

  it_v2('draws a cursor past the end of the line', function()
    local c = colored()
    c:buf({ 'foo', 'foo' }, { 1, 0 })
    c:type('<C-Down>A')
    H.eq(cells(c, { { 1, 4 } }), { 'VM_Insert' })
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

  it_v2('draws parked cursors in Single Region mode with VM_Mono', function()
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
    H.eq(groups, { 'VM_Mono' })
  end)
end)
