-- Adding cursors: down/up, at position, mouse.

local api = vim.api
local util = require('visual-multi.util')
local session = require('visual-multi.session')
local ns = util.ns

local M = {}

local function cfg()
  return require('visual-multi.config').options
end

local function extmark_at(row, col)
  local found = api.nvim_buf_get_extmarks(0, ns.cursors, { row - 1, col }, { row - 1, col }, {})
  return found[1] and found[1][1] or nil
end

--- Column on line `lnum` for display column vcol (1-based), or nil when the line is skipped.
local function column_on(lnum, vcol)
  local line = api.nvim_buf_get_lines(0, lnum - 1, lnum, false)[1]
  if line == '' then
    if cfg().skip_empty_lines or (vcol > 1 and cfg().skip_shorter_lines) then
      return nil
    end
    return 0
  end
  if vim.fn.strdisplaywidth(line) < vcol and cfg().skip_shorter_lines then
    return nil
  end
  return math.max(vim.fn.virtcol2col(0, lnum, vcol) - 1, 0)
end

--- Adds a cursor at the primary and moves the primary to the next usable line in dir.
--- @return boolean moved
local function step(dir, vcol)
  local cur = api.nvim_win_get_cursor(0)
  local last = api.nvim_buf_line_count(0)
  local lnum = cur[1] + dir
  local col
  while lnum >= 1 and lnum <= last do
    col = column_on(lnum, vcol)
    if col then
      break
    end
    lnum = lnum + dir
  end
  if not col then
    return false
  end
  if not extmark_at(cur[1], cur[2]) then
    api.nvim_buf_set_extmark(0, ns.cursors, cur[1] - 1, cur[2], {})
  end
  local there = extmark_at(lnum, col)
  if there then
    api.nvim_buf_del_extmark(0, ns.cursors, there)
  end
  api.nvim_win_set_cursor(0, { lnum, col })
  vim.fn.winrestview({ curswant = vcol - 1 })
  return true
end

--- <C-Down> / <C-Up>
function M.add_cursor_vertical(dir, opts)
  if util.cascading() then
    return
  end
  local buf = api.nvim_get_current_buf()
  local s = session.start(buf)
  if not s then
    return
  end
  util.exit_visual()
  local vcol = vim.fn.winsaveview().curswant + 1
  if vcol > 1e6 then
    vcol = vim.fn.virtcol('.')
  end
  session.busy(buf, function()
    for _ = 1, util.count(opts) do
      if not step(dir, vcol) then
        break
      end
    end
  end)
  session.after_change(buf)
end

--- \\\ : toggles a cursor at the primary. Like native Q, it frees the primary ('follow'
--- off), so the cursor stays and the primary moves on alone; \\= ties it again. In Single
--- Region mode 'follow' is off already, and turning the mode off turns it back on.
function M.add_cursor_at_pos()
  if util.cascading() then
    return
  end
  local buf = api.nvim_get_current_buf()
  local cur = api.nvim_win_get_cursor(0)
  local s = session.get(buf)
  if not s then
    s = session.start(buf, { no_maps = cfg().add_cursor_at_pos_no_mappings })
    if not s then
      return
    end
  end
  local there = extmark_at(cur[1], cur[2])
  if there then
    session.busy(buf, function()
      api.nvim_buf_del_extmark(0, ns.cursors, there)
    end)
    if #api.nvim_buf_get_extmarks(0, ns.cursors, 0, -1, { limit = 1 }) == 0 then
      return session.stop(buf)
    end
  else
    session.busy(buf, function()
      api.nvim_buf_set_extmark(0, ns.cursors, cur[1] - 1, cur[2], {})
    end)
  end
  -- Single Region mode has 'follow' off already; freeing here would keep it off once the mode ends.
  if not s.single then
    require('visual-multi.modes').set_free(s, true)
  end
  session.after_change(buf)
end

--- \\c in Visual mode: a cursor on every selected line, at column 0 for a linewise
--- selection, otherwise at the left column of the selection.
function M.visual_cursors()
  -- A permanent Visual command: only outside a session, where no session key covers \\c.
  if util.cascading() or session.get() then
    return
  end
  local mode = util.visual_mode()
  if not mode then
    return
  end
  local v, c = vim.fn.getpos('v'), vim.fn.getpos('.')
  local first, last = math.min(v[2], c[2]), math.max(v[2], c[2])
  local vcol = mode == 'V' and 1 or math.min(vim.fn.virtcol({ v[2], v[3] }), vim.fn.virtcol({ c[2], c[3] }))
  util.exit_visual()
  local buf = api.nvim_get_current_buf()
  if not session.get(buf) and not session.start(buf) then
    return
  end
  local positions, primary = {}, 1
  for lnum = first, last do
    local col = column_on(lnum, vcol)
    if col then
      positions[#positions + 1] = { lnum, col }
      if lnum == c[2] then
        primary = #positions
      end
    end
  end
  if #positions == 0 then
    return session.stop(buf)
  end
  require('visual-multi.regions').set_cursors(positions, primary)
end

--- Add Cursor By Motion: a cursor here, and the primary moves by the typed motion.
function M.add_cursor_by_motion(opts)
  if util.cascading() then
    return
  end
  local motion = opts and opts.motion or require('visual-multi.regions').read_motion()
  if not motion then
    return
  end
  util.exit_visual()
  local buf = api.nvim_get_current_buf()
  local s = session.get(buf) or session.start(buf)
  if not s then
    return
  end
  local cur = api.nvim_win_get_cursor(0)
  session.busy(buf, function()
    if not extmark_at(cur[1], cur[2]) then
      api.nvim_buf_set_extmark(0, ns.cursors, cur[1] - 1, cur[2], {})
    end
    vim.cmd('normal! ' .. vim.keycode(motion))
    local now = api.nvim_win_get_cursor(0)
    local there = extmark_at(now[1], now[2])
    if there then
      api.nvim_buf_del_extmark(0, ns.cursors, there)
    end
  end)
  session.after_change(buf)
end

--- <M-C-Down> / <M-C-Up>: a new selection below/above the primary, of the same width,
--- in extend mode (cursors become one-character selections).
function M.select_cursor_vertical(dir, opts)
  if util.cascading() or not session.get() then
    return
  end
  local regions = require('visual-multi.regions')
  local list, index = regions.read()
  local ranges = regions.ranges(list)
  for _, r in ipairs(ranges) do
    if r.erow == r.srow and r.ecol <= r.scol then
      r.ecol = r.scol + regions.charlen(r.srow, r.scol)
    end
  end
  local primary = index
  for _ = 1, util.count(opts) do
    local p = ranges[primary]
    local lnum = p.srow + dir
    if lnum < 1 or lnum > api.nvim_buf_line_count(0) then
      break
    end
    local svcol = vim.fn.virtcol({ p.srow, p.scol + 1 })
    local evcol = vim.fn.virtcol({ p.erow, math.max(p.ecol, 1) })
    local scol = column_on(lnum, svcol)
    if not scol then
      break
    end
    local ecol = math.max(vim.fn.virtcol2col(0, lnum, evcol), scol + 1)
    local new = { srow = lnum, scol = scol, erow = lnum, ecol = ecol, backward = p.backward }
    ranges[#ranges + 1] = new
    table.sort(ranges, function(a, b) return util.before({ a.srow, a.scol }, { b.srow, b.scol }) end)
    for i, r in ipairs(ranges) do
      if r == new then
        primary = i
      end
    end
  end
  regions.select(ranges, primary)
end

--- Moves the primary to the mouse position. Returns false when the click is outside the window.
local function to_mouse()
  local m = vim.fn.getmousepos()
  if m.winid ~= api.nvim_get_current_win() or m.line == 0 then
    return nil
  end
  return m
end

--- <C-RightMouse>
function M.mouse_word()
  if util.cascading() then
    return
  end
  local m = to_mouse()
  if not m then
    return
  end
  util.exit_visual()
  api.nvim_win_set_cursor(0, { m.line, math.max(m.column - 1, 0) })
  require('visual-multi.search').find_under({ count = 1 })
end

--- <M-C-RightMouse>
function M.mouse_column()
  if util.cascading() then
    return
  end
  local m = to_mouse()
  if not m then
    return
  end
  local cur = api.nvim_win_get_cursor(0)
  local n = m.line - cur[1]
  if n == 0 then
    return
  end
  M.add_cursor_vertical(n > 0 and 1 or -1, { count = math.abs(n) })
end

return M
