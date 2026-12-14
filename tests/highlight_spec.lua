-- v2.0 uses native highlight groups only: MCursor, MCursorVisual, Search.

local H = require('helpers')

local function hl(c, name)
  return c:lua('return vim.api.nvim_get_hl(0, { name = ... })', name)
end

describe('highlights', function()
  it_v2('defines no VM highlight groups', function()
    local c = H.child()
    for _, name in ipairs({ 'VM_Mono', 'VM_Extend', 'VM_Cursor', 'VM_Insert' }) do
      H.eq(hl(c, name), vim.empty_dict(), name)
    end
  end)

  it_v2('never changes MCursor or MCursorVisual', function()
    local c = H.child()
    c:buf({ 'foo', 'foo' }, { 1, 0 })
    local cursor, visual = hl(c, 'MCursor'), hl(c, 'MCursorVisual')
    local function same(when)
      H.eq(hl(c, 'MCursor'), cursor, 'MCursor ' .. when)
      H.eq(hl(c, 'MCursorVisual'), visual, 'MCursorVisual ' .. when)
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

  it_v2('draws parked cursors in Single Region mode with MCursor', function()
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
    H.eq(groups, { 'MCursor' })
  end)
end)
