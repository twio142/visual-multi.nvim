# vim-visual-multi v2.0 implementation plan

How to build what [SPEC.md](SPEC.md) describes, in batches. Each batch ends with a gate: the tests that must pass, plus a short manual check in your own Neovim. A batch is done only when its gate and every earlier gate pass.

## Rules for every batch

- Work on branch `worktree-lua-native`. One commit per batch unless a batch is split on request.
- `nvim -l tests/run.lua --batch N` must report 0 failed. It runs the gates of batches 0 to N (see batch 0).
- `VM_BACKEND=v1 nvim -l tests/run.lua` must still report 0 failed. If a batch changes a test, the change must hold on v1 or the test must be `it_v2`.
- The Vimscript files are not edited or deleted. The Lua code never calls them.
- No `:echo`, no `input()`. Messages go through `vim.notify`, prompts through `vim.ui.input`, key reads through `getcharstr()` (SPEC: Messages and prompts).
- Whole-buffer work done from a Lua callback starts with `if vim.v.cascading then return end` (`v:cascading` is a boolean in Lua), so it runs once at the primary and is not replayed at every cursor.

## How to try v2 in your own Neovim

v1 and v2 live in the same repository. `plugin/visual-multi.vim` (v1) loads unless `g:loaded_visual_multi` is set first, and v2 has no `plugin/` file: it does nothing until `setup()` is called.

The worktree sits inside lazy.nvim's install folder (`~/.local/share/nvim/lazy`). lazy.nvim treats any `dir` inside that folder as a plugin it installs itself, so it deletes the worktree and tries to clone it again. Link the worktree from somewhere outside that folder first:

```sh
ln -s ~/.local/share/nvim/lazy/vim-visual-multi/.claude/worktrees/lua-native ~/.local/share/nvim/vm-lua-native
```

Then, in your lazy.nvim spec for this plugin, while testing:

```lua
{
  dir = '~/.local/share/nvim/vm-lua-native', -- the link, never the worktree path
  init = function() vim.g.loaded_visual_multi = 1 end, -- keep v1 from loading
  config = function() require('visual-multi').setup({ debug = true --[[, your options ]] }) end,
}
```

`debug = true` logs what the plugin does to `visual-multi.log` in `stdpath('log')` (`:VMLog` opens it). Every Neovim adds to the same file and marks its lines with its process id; the file starts over once it passes 5 MB. When something goes wrong, say what you did and Claude reads the log.

Turn off your v1 spec while testing (`enabled = false`), or at least remove its `keys`: lazy.nvim's lazy-load stubs on keys such as `<C-n>` and `<C-Down>` replace v2's mappings, and when one fires, lazy.nvim loads v1 (which does nothing, since `g:loaded_visual_multi` is set) and deletes the stubs, leaving those keys unmapped.

Your `g:VM_*` settings are ignored by v2. Translate the ones you use into the `setup()` table (SPEC: Configuration); unknown keys produce a warning, so typos show up. Point your lualine component at `require('visual-multi').status()` instead of `vim.b.VM_Selection`.

## Batch 0: scaffolding

Tasks:

- `tests/run.lua`:
    - Accept several filters; a test runs if any filter matches. Filters become plain substrings (`find(f, 1, true)`), so names like `status()` need no escaping.
    - Add `--batch N`: read `tests/batches.lua` and use the filters of batches 0 to N.
- `tests/batches.lua`: a list, per batch, of `"<file> <describe>"` prefixes, copied from the gates in this plan.
- `lua/visual-multi/init.lua`: `setup()`, `is_active()`, `status()` (inactive shape only), `actions`.
- `lua/visual-multi/config.lua`: defaults exactly as in SPEC, deep merge, validation. Unknown option keys and unknown `maps` names warn once per `setup()` call. `leader` string becomes `{ default, visual, buffer }`.
- `lua/visual-multi/keymaps.lua`, data only for now: one table describing every action, the single source for keymaps and `actions`:

    ```lua
    { name = 'align_char', key = '<leader><', modes = { 'n' }, scope = 'session', only = 'cursor', desc = 'Align by character' }
    ```

    `scope` is `permanent`, `session` or `insert`; `only` is `nil`, `'cursor'` or `'extend'`. `<leader>` is replaced with the matching VM leader. Case conversions are eleven entries.
- `actions` is filled from that table with a stub per name (does nothing yet). Batches replace stubs with real code.
- `setup()` called twice replaces configuration and keymaps without duplicates (keep the installed maps in a list and delete them first).

Gate (tests):

- `harness_spec.lua`
- `config_spec.lua setup()`, `config_spec.lua verbose_commands`
- `actions_spec.lua actions > exist for every keymap`

Manual check: none (nothing is visible yet). Optionally `:lua require('visual-multi').setup({ bogus = 1 })` shows one warning.

## Batch 1: sessions, cursors and searching

This is the core: almost every test uses `<C-n>` or `<C-Down>`, so both arrive together.

Tasks:

- `cursors.lua`, wrapper over native cursors:
    - List, add, remove and clear extmarks in `nvim.multicursor`; the primary is the real cursor.
    - Positions are kept sorted; index of the primary among them gives `status().index`.
- `regions.lua`, reading:
    - Cursor mode: primary plus extmark positions.
    - Extend mode: the primary's Visual area plus `nvim.multicursor.visual` ranges (exclusive end, one range per line for blockwise, grouped per cursor). Match ranges to cursors by sorting both. Direction from `nvim.multicursor.cursor`.
- `regions.lua`, creating selections at every cursor:
    - Search matches: place cursors at match starts, set `@/`, feed `gn` with the `t` flag (RESEARCH: Visual mode).
    - Arbitrary ranges: a temporary Lua mapping that is replayed at each cursor, looks up that cursor's target by position and feeds `v{n}l` with `nx`. Build this as one helper used by every later command that reshapes selections.
- `session.lua`:
    - Per-buffer state table keyed by buffer number: patterns, case, whole word, single region flag, saved `'follow'`, installed maps, covered buffer maps.
    - Start: when a VM action makes the first extra cursor, or when a `CmdAtom` or `ModeChanged` autocmd finds cursors in a buffer without a session. Skip if `filesize_limit` is exceeded.
    - On start: save and set `'follow'`; install session keymaps (skip and record keys that already have a buffer-local map, warn unless `show_warnings = false`).
    - End: `<Esc>` in cursor or extend mode; no cursors left after a `CmdAtom` or `ModeChanged` (covers `CTRL-L`, cleared namespace, `:e!`); leaving Insert mode with `quit_after_leaving_insert_mode`.
    - On end: restore `'follow'` and keymaps, save regions to `visual-multi.last`, clear `visual-multi.matches`, notify unless `silent_exit`.
    - Buffer switches do not end a session.
- `keymaps.lua`, installing: every map has a `callback` that looks up `actions[name]` at call time and a `desc`. Honour `default_mappings`, `mouse_mappings`, `maps`, `custom_remaps`, `custom_noremaps`, `custom_motions`. `toggle_mappings` removes all session maps except `<Esc>` and itself.
- `status.lua`: full `status()` (SPEC: Public Lua API), including `regions` and `total` (use `searchcount()` over the joined patterns with the case flag).
- `search.lua`: patterns (newest first), case setting (session only, never `'ignorecase'`), whole word, `\<word\>` vs literal from Visual mode, pattern from text on first `n` in extend mode.
- `highlight.lua`: unselected matches in `visual-multi.matches` with `Search`, refreshed after each `CmdAtom` and on `CursorMoved`, only in the visible lines.
- `ex.lua`: `:VMClear`, `:VMDebug`.
- Actions implemented: `exit`, `switch_mode`, `toggle_mappings`, `add_cursor_down`, `add_cursor_up`, `add_cursor_at_pos`, `find_under`, `find_subword_under`, `find_next`, `find_prev`, `goto_next`, `goto_prev`, `skip_region`, `remove_region`, `select_all`, `visual_all`, `case_setting`, `toggle_whole_word`, `mouse_word`, `mouse_column`. Also, because batch 1 tests use them: `start_regex_search`, `visual_add` (outside a session only), `toggle_single_region` (flag, follow mode and Insert maps; parking is batch 2), `g_increase`, `g_decrease`, `alpha_increase`, `alpha_decrease`, `insert_paste`.

Gate (tests):

- `session_spec.lua` everything except `Reselect Last` and `messages > prompts use vim.ui.input` (it needs Numbers: batch 3)
- `modes_spec.lua Switch Mode`, `Motions`, `crossing lines`
- `cursors_spec.lua Add Cursor Down/Up`, `Add Cursor At Pos`, `mouse`
- `find_spec.lua Find Under`, `Skip, remove, goto`, `Select All`, `Search options`
- `highlight_spec.lua` except `draws parked cursors in Single Region mode` (batch 2)
- `edit_spec.lua cursor mode edits`, `Insert mode`, `registers`
- `config_spec.lua leader`, `maps`, `show_warnings`, `statusline`
- `ex_spec.lua :VMClear`, `:VMDebug`, `dropped commands`
- `actions_spec.lua actions` (every keymap calls its action; stubs are fine for actions from later batches)

Manual check:

- `<C-n>` on a word, `n` a few times, `q` to skip one, `Q` to remove one, `<Esc>`. The primary uses `VM_Mono`, the extra selections `VM_Extend`; other matches are highlighted with `Search`.
- `<C-Down>` three times, type `ciwfoo<Esc>`, then `u`: one undo restores all lines.
- `v` toggles between cursors and selections; motions move every cursor or extend every selection.
- Your lualine component shows mode and count from `status()`, and nothing is echoed in the command line during any of this.
- Native `Q` (add cursor) and `<C-LeftMouse>` start a session; `CTRL-L` ends it.
- Switch to another buffer and back: the session is still there.
- Open a file with an existing buffer-local map on `q` (or set one): a warning appears and `:VMDebug` lists it.

## Batch 2: more ways to make and shape regions

Tasks:

- Actions: `start_regex_search`, `visual_regex`, `visual_find`, `visual_add`, `visual_cursors` (linewise at column 0, blockwise at the left column), `add_cursor_by_motion`, `select_cursor_down`, `select_cursor_up`, `remove_last_region`, `remove_every_n_regions`, `one_per_line`, `merge_regions`, `goto_regex_remove` (only each cursor's line), `select_operator`, `find_operator`, `slash_search`, `reselect_last`, `toggle_single_region`, `insert_next`, `insert_prev`.
- Key reads (`goto_regex_remove`, the operators) use `getcharstr()` and show nothing; `<Esc>` cancels.
- `reselect_last`: outside a session restore `visual-multi.last`; in a cursor-mode session restore the regions saved at the last switch out of extend mode.
- `reselect_first` option.
- Single Region mode: follow off while on.
    - Entering Insert mode sets the other cursors aside in `visual-multi.parked` (drawn with `VM_Mono`), so typing edits only the current cursor.
    - `<Tab>`/`<S-Tab>` go to the next/previous cursor and enter Insert mode there with the key that was used (`i`, `a`, `I`, `A`).
    - Leaving Insert mode turns the parked cursors back into cursors. `single_mode_auto_reset` also turns the mode off if `<Tab>` was used.
- `:VMSearch` (range, `!`, `@/` default, adds its pattern).

Gate (tests): batch 1, plus:

- `find_spec.lua Regex search`, `Region filters`, `Goto Regex`, `Operators`
- `cursors_spec.lua Add Cursor By Motion`, `Visual Cursors`, `Select Cursor Down/Up`, `Shift select`
- `commands_spec.lua Visual Add`
- `session_spec.lua Reselect Last`
- `modes_spec.lua Single Region mode`
- `config_spec.lua reselect_first`
- `ex_spec.lua :VMSearch`
- `highlight_spec.lua draws parked cursors in Single Region mode`

Manual check:

- Select a few lines with `V`, `\\c`: one cursor per line at column 0. Same with `<C-v>`: cursors at the block's left column.
- `vjj\\/` then a regex: every match inside is selected. The prompt appears where your UI puts `vim.ui.input`.
- `\\G` then `=`: every cursor jumps to the next `=` on its own line, cursors on lines without one are removed; nothing is echoed while it waits for the key. (`\\g` is dropped: `f=` in a session does the same, also when the primary's line has no `=`.)
- `\\<CR>`, then `i`, type, `<Tab>`: only one cursor is edited at a time, the others stay visible, and leaving Insert mode turns Single Region mode off.
- End a session, then `\\gS`: the last regions come back.

## Batch 3: commands

Tasks:

- Actions: `align`, `align_char`, `align_regex` (cursor mode only), `transpose`, `rotate`, `duplicate`, `split_regions`, `numbers`, `numbers_append`, `zero_numbers`, `zero_numbers_append`, `transform_regions`, `shrink`, `enlarge`, `move_left`, `move_right`, the eleven `case_*` conversions, `run`, `run_last`, `run_ex`, `run_last_ex`, `run_macro`, `run_dot`, `g_increase`, `g_decrease`, `alpha_increase`, `alpha_decrease`, `replace_pattern`, `smart_case_change`, `insert_line_start`, `insert_line_end`, `insert_paste`, `filter_regions`.
- Every option from the SPEC's Actions table: with the option, no prompt; without it, `vim.ui.input` (prefilled where SPEC says so) or `getcharstr()`.
- Commands that compute across all regions (align, transpose, numbers, transform, case, duplicate, split) read every region once, compute in Lua, write with `nvim_buf_set_text` in one undo block, then rebuild selections with the batch 1 helper. Guard with `v:cascading`.
- `run` in extend mode runs a Visual command on every selection; `run_ex` runs at each region's line.

Gate (tests): batches 1 and 2, plus:

- `commands_spec.lua` (all)
- `edit_spec.lua extend mode edits`
- `actions_spec.lua actions called from Lua`
- `session_spec.lua messages > prompts use vim.ui.input`

Manual check:

- `<C-Down>` over a few `key = value` lines, `\\a`, then `\\<=`: the `=` line up. In extend mode `\\a` does nothing VM-related.
- `<C-n>` on a word, `\\Cs`, `\\CU`: case changes. Press `\\C` and wait: which-key (if installed) lists the eleven conversions with descriptions; no menu is echoed.
- `\\N` with the prefilled `1/1/`: numbers prepended. Cancel the prompt: nothing happens, no message.
- `\\z` then `dw` in cursor mode, and `\\z` then `U` in extend mode.
- In extend mode, `S(` with nvim-surround wraps every selection (VM does not map `S`).
- Every other key this batch adds, each once:
    - Cursor mode: `\\>` (prompt `=`), `[count]\\<` (reads count characters), `\\Z`, `\\x` (e.g. `s/a/b/`), `\\X`, `\\@q`, `\\.`.
    - Extend mode: `\\t`, `\\d`, `\\s` (prompt `,`), `\\e` (e.g. `%t . %i`), `\\n`, `\\0N`, `\\0n`, `\\-`, `\\+`, `<M-S-Left>`, `<M-S-Right>`, `R` (pattern, then replacement), `gc` over `foo Foo FOO`, `I`, `A`.
    - Both modes: the other nine `\\C` conversions (`\\Cu`, `\\CC`, `\\Ct`, `\\Cc`, `\\CP`, `\\CS`, `\\C-`, `\\C.`, `\\C<Space>`).
    - After moving the primary with `]`/`[`, `c` still changes every selection.

## Batch 4: Ex commands

Tasks:

- `:VMSort [expr]`, `:VMQfix[!]`, `:VMFilterRegions[!] [pattern]`, `:VMFilterLines`, `:VMRegionsToBuffer`, `:VMMassTranspose`.
- All accept and ignore the `'<,'>` range inserted by typing `:` in extend mode.
- `:VMFilterLines` and `:VMRegionsToBuffer` open a scratch buffer whose `BufWriteCmd` writes the edits back to the original buffer.

Gate (tests): batches 1 to 3, plus `ex_spec.lua` (all). This is the whole suite: `nvim -l tests/run.lua` must report 0 failed and 0 pending.

Manual check:

In a session, `:` in extend mode (key: `:`) opens an empty command line, as in v1.

1. `:VMSort`: on lines starting with different words (e.g. `pear`, `apple`, `fig`), add cursors down with `<C-Down>`, `viw`, then `:VMSort`: the words are sorted, still selected. With numbers (`10`, `9`, `100`), `:VMSort 'N'` sorts them by value.
2. `:VMMassTranspose`: on lines like `foo bar`, `:%VMSearch foo`, then `:%VMSearch bar`: every `foo` and `bar` is selected, all forward. Then `:VMMassTranspose`: every `foo` and `bar` swap. Backward selections (`o`) stay backward after `:VMSort`.
3. `:VMFilterRegions`: on a line like `foo1 bar foo2`, `:VMSearch \w\+` selects every word; `:VMFilterRegions foo`: only those containing `foo` stay. `:VMFilterRegions! foo` keeps the others. `:VMFilterRegions` alone asks for a pattern.
4. `:VMQfix`: the quickfix list has one entry per line with a region, and the session ends. `:VMQfix!` has one entry per region, with its column and text.
5. `:VMRegionsToBuffer`: select some words, run it: a scratch window below lists them. Edit them, `:w`: the words in the original buffer change, the scratch window closes, and the new words are selected. Deleting a line before `:w` refuses to write.
6. `:VMFilterLines`: with cursors or selections on some lines, run it: a scratch window lists those lines. Edit, `:w`: those lines change in the original buffer.
7. Outside a session, `:VMSort` warns and does nothing.

## Batch 5: finish

Tasks:

- Rewrite `doc/` help for v2: setup table, actions, keymap tables, dropped features, a migration section from `g:VM_*` and `g:VM_maps` names.
- README: Neovim 0.13+, the `setup()` example, how to keep v1.
- Full runs: `nvim -l tests/run.lua` and `VM_BACKEND=v1 nvim -l tests/run.lua`, both 0 failed.
- Not in this plan: deleting the Vimscript, and merging into `master`. Both are your call once v2 has been used for a while.

Manual check: a few days of normal use with v2 as your only multicursor plugin. Note anything that behaves differently from v1 and is not listed in SPEC's "Changes from v1"; each one is either a bug or a missing SPEC entry.

## Risks to check early

Each of these can change the design, so try them at the start of the batch that needs them, before writing the rest:

- Batch 1: the per-cursor "feed `v{n}l`" helper creates correct selections at many cursors, including multibyte text and cursors on the same line.
- Batch 1: detecting session start and end from `CmdAtom`/`ModeChanged` alone catches `Q`, mouse, `CTRL-L` and `:e!` without polling.
- Batch 2: parked cursors in Single Region mode survive edits made at the active cursor (extmarks in another namespace move with the text).
- Batch 3: a Lua callback that edits with `nvim_buf_set_text` while guarded by `v:cascading` runs exactly once and leaves every cursor in place.
