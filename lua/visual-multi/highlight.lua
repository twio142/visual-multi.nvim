-- The VM highlight groups, and the highlights of pattern matches that are not selected.
--
-- Native multicursor draws the extra cursors with MCursor (priority 4097) and the extra
-- selections with MCursorVisual (4096). VM never changes those groups: it draws its own
-- groups on top, with ephemeral extmarks of a decoration provider at higher priorities.
-- The primary, which native does not draw, gets an extmark of its own in cursor and extend
-- mode. Neovim draws Visual over the highlight of every extmark, so the primary's selection
-- is drawn with VMExtend by mapping Visual to it in the window's 'winhighlight', and in
-- extend mode the primary's cell is overlay virtual text (drawn over Visual) that repeats
-- the character under it.

local api = vim.api
local util = require('visual-multi.util')

local M = {}

--- The VM groups and what they link to by default (as in v1).
M.groups = {
  VMMono = 'IncSearch', -- the primary in cursor mode; parked cursors in Single Region mode
  VMExtend = 'PmenuSel', -- the extra selections in extend mode; parked selections
  VMCursor = 'PmenuMatchSel', -- the moving ends of the extra selections
  VMInsert = 'TabLine', -- the extra cursors in Insert mode
}

local draw_ns = api.nvim_create_namespace('visual-multi.regions')
local primary_ns = api.nvim_create_namespace('visual-multi.primary')

local SELECTION, CURSOR = 4097, 4098 -- over native's 4096 and 4097

--- Defines the VM groups, unless the colorscheme or the user did.
function M.define()
  for group, link in pairs(M.groups) do
    api.nvim_set_hl(0, group, { link = link, default = true })
  end
end

local function is_visual(mode)
  local c = mode:sub(1, 1)
  return c == 'v' or c == 'V' or c == '\22' or c == 's' or c == 'S' or c == '\19'
end

local function is_insert(mode)
  local c = mode:sub(1, 1)
  return c == 'i' or c == 'R'
end

--- Highlights the character at (row, col), 0-based, or the cell past the end of the line.
local function cell(buf, ns, row, col, group, ephemeral)
  local line = api.nvim_buf_get_lines(buf, row, row + 1, false)[1]
  if not line then
    return
  end
  local opts = { ephemeral = ephemeral or nil, priority = CURSOR }
  if col >= #line then
    opts.virt_text, opts.virt_text_pos = { { ' ', group } }, 'overlay'
  else
    opts.end_col, opts.hl_group = col + 1 + vim.str_utf_end(line, col + 1), group
  end
  api.nvim_buf_set_extmark(buf, ns, row, col, opts)
end

api.nvim_set_decoration_provider(draw_ns, {
  on_win = function(_, _, buf, top, bot)
    if not require('visual-multi.session').sessions[buf] then
      return false
    end
    local mode = api.nvim_get_mode().mode
    if is_insert(mode) then
      for _, m in ipairs(api.nvim_buf_get_extmarks(buf, util.ns.cursors, { top, 0 }, { bot + 1, 0 }, {})) do
        cell(buf, draw_ns, m[2], m[3], 'VMInsert', true)
      end
    elseif is_visual(mode) then
      local marks = api.nvim_buf_get_extmarks(buf, util.ns.visual, { top, 0 }, { bot + 1, 0 }, { details = true, overlap = true })
      for _, m in ipairs(marks) do
        local d = m[4]
        api.nvim_buf_set_extmark(buf, draw_ns, m[2], m[3], {
          ephemeral = true,
          end_row = d.end_row,
          end_col = d.end_col,
          hl_eol = d.hl_eol,
          hl_group = 'VMExtend',
          priority = SELECTION,
          strict = false,
        })
      end
      for _, m in ipairs(api.nvim_buf_get_extmarks(buf, util.ns.heads, { top, 0 }, { bot + 1, 0 }, {})) do
        cell(buf, draw_ns, m[2], m[3], 'VMCursor', true)
      end
    end
    return false
  end,
})

local primary_buf -- the buffer with the primary's mark

--- The character at (row, col), 0-based, drawn over Visual with group: overlay text that
--- repeats it (a Tab as the spaces it takes up), or a space past the end of the line.
local function overlay(buf, ns, row, col, group)
  local line = api.nvim_buf_get_lines(buf, row, row + 1, false)[1]
  if not line then
    return
  end
  local text = ' '
  if col < #line then
    text = line:sub(col + 1, col + 1 + vim.str_utf_end(line, col + 1))
    if text == '\t' then
      local span = vim.fn.virtcol({ row + 1, col + 1 }, true)
      text = (' '):rep(span[2] - span[1] + 1)
    end
  end
  api.nvim_buf_set_extmark(buf, ns, row, col, {
    virt_text = { { text, group } },
    virt_text_pos = 'overlay',
    hl_mode = 'combine',
    priority = CURSOR,
  })
end

local VISUAL = 'Visual:VMExtend'
local winhl = {} -- [win] = { old = 'winhighlight' before VM changed it, set = what VM set }

--- 'winhighlight' value v without VM's entry, and without any other Visual entry when
--- also_visual is set.
local function strip(v, also_visual)
  local out = {}
  for entry in vim.gsplit(v, ',', { plain = true, trimempty = true }) do
    if entry ~= VISUAL and not (also_visual and entry:find('^Visual:')) then
      out[#out + 1] = entry
    end
  end
  return table.concat(out, ',')
end

local function set_winhl(win, v)
  api.nvim_set_option_value('winhighlight', v, { win = win, scope = 'local' })
end

--- Draws Visual (the primary's selection) with VMExtend in the current window while its
--- buffer has a session, and gives every other window back its 'winhighlight'. When
--- something else changed the option meanwhile, only VM's entry is taken out.
local function swap_visual(on)
  local win = api.nvim_get_current_win()
  for w, saved in pairs(winhl) do
    if not (on and w == win) then
      winhl[w] = nil
      if api.nvim_win_is_valid(w) then
        local cur = vim.wo[w].winhighlight
        set_winhl(w, cur == saved.set and saved.old or strip(cur))
      end
    end
  end
  if on and not winhl[win] then
    local old = strip(vim.wo[win].winhighlight) -- a split copies VM's entry
    local rest = strip(old, true)
    local set = rest == '' and VISUAL or rest .. ',' .. VISUAL
    winhl[win] = { old = old, set = set }
    set_winhl(win, set)
  end
end

local last_mark -- what the primary's mark was drawn for
local held_lazyredraw -- the user's 'lazyredraw' while hold_redraw() holds it

--- Marks the primary in cursor and extend mode. An extmark that moves with the cursor, not
--- the provider: moving the cursor redraws no line, so the provider would leave it behind.
--- Also run on SafeState: an action can move the cursor and bring it back to where it
--- started (<C-n> on the last character of a word), and then no CursorMoved fires. Does
--- nothing when the buffer, position, mode, text and session are as when last drawn, or
--- while hold_redraw() holds drawing back: SafeState then marks it.
function M.mark_primary()
  if util.cascading() or held_lazyredraw ~= nil then
    return
  end
  local buf = api.nvim_get_current_buf()
  local session = require('visual-multi.session').sessions[buf]
  swap_visual(session ~= nil)
  local p = api.nvim_win_get_cursor(0)
  local mode = api.nvim_get_mode().mode
  local key = table.concat({ buf, p[1], p[2], mode, api.nvim_buf_get_changedtick(buf), tostring(session) }, ':')
  if key == last_mark then
    return
  end
  last_mark = key
  if primary_buf and api.nvim_buf_is_valid(primary_buf) then
    api.nvim_buf_clear_namespace(primary_buf, primary_ns, 0, -1)
  end
  primary_buf = nil
  if not session or is_insert(mode) then
    return
  end
  primary_buf = buf
  if is_visual(mode) then
    overlay(buf, primary_ns, p[1] - 1, p[2], 'VMMono')
  else
    cell(buf, primary_ns, p[1] - 1, p[2], 'VMMono', false)
  end
end

local redraw_due = {} -- [buf] = true: the mode changed since the buffer was last drawn

--- After the mode changed: the lines of the session buffer are drawn again (a mode change
--- alone redraws none of them), and the primary's mark updated, on the next SafeState.
--- Not at once: an action can pass through other modes on its way (`n` leaves Visual mode
--- and selects again at every cursor), and drawing then would flash the passing mode.
function M.mode_changed(buf)
  if util.cascading() then
    return
  end
  if require('visual-multi.session').sessions[buf] then
    redraw_due[buf] = true
  end
end

--- Holds back drawing until the next SafeState, for an action that passes through other
--- states before it ends (leaving Visual mode to select again at every cursor).
function M.hold_redraw()
  if held_lazyredraw == nil then
    held_lazyredraw = vim.o.lazyredraw
    vim.o.lazyredraw = true
  end
end

--- SafeState: nothing is pending and Nvim is about to draw and wait for a key.
function M.safe_state()
  if held_lazyredraw ~= nil then
    vim.o.lazyredraw = held_lazyredraw
    held_lazyredraw = nil
  end
  for buf in pairs(redraw_due) do
    redraw_due[buf] = nil
    if api.nvim_buf_is_valid(buf) and require('visual-multi.session').sessions[buf] then
      api.nvim__redraw({ buf = buf, valid = false })
    end
  end
  M.mark_primary()
end

--- Highlights pattern matches that are not selected, in the visible lines, with Search.
function M.refresh(buf)
  buf = buf or api.nvim_get_current_buf()
  if not api.nvim_buf_is_valid(buf) then
    return
  end
  api.nvim_buf_clear_namespace(buf, util.ns.matches, 0, -1)
  local s = require('visual-multi.session').get(buf)
  if not s or #s.patterns == 0 or buf ~= api.nvim_get_current_buf() then
    return
  end
  local first, last = vim.fn.line('w0'), vim.fn.line('w$')
  local selected = {}
  for _, r in ipairs(require('visual-multi.regions').read()) do
    selected[util.key({ r.srow, r.scol })] = true
  end
  for _, m in ipairs(require('visual-multi.search').matches(s, first, last)) do
    if not selected[util.key({ m.srow, m.scol })] then
      pcall(api.nvim_buf_set_extmark, buf, util.ns.matches, m.srow - 1, m.scol, {
        end_row = m.erow - 1,
        end_col = m.ecol,
        hl_group = 'Search',
        priority = 150,
      })
    end
  end
end

return M
