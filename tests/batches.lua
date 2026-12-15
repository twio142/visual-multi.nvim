-- Gate filters per batch of specs/v2.0/PLAN.md. Entry 1 is batch 0.
-- Each filter is a plain substring of "<file> <describe> > <it>".
return {
  -- Batch 0: scaffolding
  {
    'harness_spec.lua ',
    'config_spec.lua setup() > ',
    'config_spec.lua verbose_commands > ',
    'actions_spec.lua actions > exist for every keymap',
  },
  -- Batch 1: sessions, cursors and searching
  {
    'session_spec.lua session lifecycle > ',
    'session_spec.lua Toggle Mappings > ',
    'session_spec.lua filesize_limit > ',
    'session_spec.lua quit_after_leaving_insert_mode > ',
    'session_spec.lua add_cursor_at_pos_no_mappings > ',
    'session_spec.lua status() > ',
    "session_spec.lua messages > \\\\l is not a session keymap",
    'session_spec.lua messages > session commands show no hints',
    'modes_spec.lua Switch Mode > ',
    'modes_spec.lua Motions > ',
    'modes_spec.lua crossing lines > ',
    'cursors_spec.lua Add Cursor Down/Up > ',
    'cursors_spec.lua Add Cursor At Pos > ',
    'cursors_spec.lua mouse > ',
    'find_spec.lua Find Under (<C-n>) > ',
    'find_spec.lua Skip, remove, goto > ',
    'find_spec.lua Select All > ',
    'find_spec.lua Search options > ',
    'highlight_spec.lua highlights > defines no VM highlight groups',
    'highlight_spec.lua highlights > never changes MCursor or MCursorVisual',
    'highlight_spec.lua highlights > highlights unselected pattern matches with Search',
    'edit_spec.lua cursor mode edits > ',
    'edit_spec.lua Insert mode > ',
    'edit_spec.lua registers > ',
    'config_spec.lua leader > ',
    'config_spec.lua maps > ',
    'config_spec.lua show_warnings > ',
    'config_spec.lua buffer mappings > ',
    'config_spec.lua statusline > ',
    'config_spec.lua debug > ',
    'ex_spec.lua :VMClear > ',
    'ex_spec.lua :VMDebug > ',
    'ex_spec.lua dropped commands > ',
    'actions_spec.lua actions > ',
  },
  -- Batch 2: more ways to make and shape regions
  {
    'find_spec.lua Regex search > ',
    'find_spec.lua Region filters > ',
    'find_spec.lua Goto Regex > ',
    'find_spec.lua Operators > ',
    'cursors_spec.lua Add Cursor By Motion > ',
    'cursors_spec.lua Visual Cursors > ',
    'cursors_spec.lua Select Cursor Down/Up (session keymaps) > ',
    'cursors_spec.lua Shift select > ',
    'commands_spec.lua Visual Add > ',
    'session_spec.lua Reselect Last > ',
    'modes_spec.lua Single Region mode > ',
    'config_spec.lua reselect_first > ',
    'ex_spec.lua :VMSearch > ',
    'highlight_spec.lua highlights > draws parked cursors in Single Region mode with MCursor',
  },
  -- Batch 3: commands
  {
    'commands_spec.lua ',
    'edit_spec.lua extend mode edits > ',
    'actions_spec.lua actions called from Lua > ',
    'session_spec.lua messages > prompts use vim.ui.input',
  },
  -- Batch 4: Ex commands (with this, the whole suite)
  {
    'ex_spec.lua ',
  },
  -- Batch 5: docs only
  {},
}
