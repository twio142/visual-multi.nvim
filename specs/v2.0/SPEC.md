# vim-visual-multi v2.0 specification

v2.0 is a rewrite of vim-visual-multi (VM) in Lua on top of Neovim 0.13's native multicursor. It keeps VM's features and keymap, and delegates everything native already does. Background and experiment data are in [RESEARCH.md](RESEARCH.md).

## Goals and non-goals

- Keep every VM feature, except those listed under [Dropped](#dropped), with VM's default keys (as changed by this fork: `v` switches mode, `i`/`a` are text objects in extend mode, `\\z` is mode-aware, leaving extend mode puts cursors at the selection head).
- Use native multicursor for cursor storage, replay, insert mode, registers, undo and display.
- Neovim 0.13+ only. No Vim support.
- Configuration through a Lua `setup()` table. `g:VM_*` variables are not read.
- The Vimscript implementation stays in the branch until v2.0 replaces it; the Lua code must not depend on it.

## Terms

- **Session**: the period during which a buffer has VM cursors. Per buffer.
- **Primary**: the real cursor. Always a region.
- **Region**: a cursor (cursor mode) or a selection (extend mode). The primary plus every extmark in `nvim.multicursor`.
- **Cursor mode**: Normal mode during a session, with `'follow'` on.
- **Extend mode**: Visual mode (`v`, `V` or `<C-v>`) during a session.
- **Pattern**: a search pattern added by `<C-n>`, `\\/`, etc. `n`/`N` search for all patterns.
- **Current region**: the region at the primary.

## Architecture

```
lua/visual-multi/
    init.lua         setup(), public API
    config.lua       defaults, merge, validation
    session.lua      per-buffer lifecycle, follow mode, buffer keymaps
    cursors.lua      wrapper over nvim.multicursor, parking namespace
    regions.lua      read regions in either mode, create selections
    search.lua       patterns, case setting, whole word, find/skip/remove
    keymaps.lua      permanent, buffer and insert keymaps
    highlight.lua    VM highlight groups, match highlights
    status.lua       status()
    commands/        align, transpose, numbers, case, filter, transform, run, ...
    ex.lua           :VM* user commands
```

Namespaces owned by v2.0:

| Namespace | Purpose |
|---|---|
| `visual-multi.parked` | Cursors hidden by Single Region mode while editing one cursor at a time |
| `visual-multi.last` | Regions of the last session, for Reselect Last |
| `visual-multi.matches` | Highlights of pattern matches that are not selected |
| `visual-multi.regions` | Decoration provider drawing the VM groups over native's cursors and selections |
| `visual-multi.primary` | The primary's cell in cursor mode |

## Session lifecycle

- A session starts when a VM command creates the first extra cursor or selection in a buffer.
- A session also starts when cursors appear natively (`Q`, `zq`, `<C-LeftMouse>`, `gQ`, the API). The plugin checks after every `CmdAtom`.
- No session starts in a buffer larger than `filesize_limit` bytes (when non-zero).
- On start: save `'follow'` and set it on; install buffer keymaps. `'statusline'` is never touched.
- Session keymaps always win. A buffer-local mapping already on a VM key (from a plugin, an ftplugin, which-key's prefix triggers) is saved when the session starts, covered while it runs, and restored when it ends (or when `\\<Space>` turns the VM maps off). `:VMDebug` lists what the last session covered.
- Prompts work with UIs that ask in a window of their own (snacks.input, dressing): a command applies to the regions and mode it started with, and cancelling leaves the regions as they were.
- With `add_cursor_at_pos_no_mappings`, a session started by Add Cursor At Pos installs no keymaps and leaves `'follow'` off, so the primary moves alone to place more cursors.
- A session ends on `<Esc>` in cursor or extend mode, or when the cursors disappear by other means (`CTRL-L`, deleting the namespace, `:e!`). After every `CmdAtom` and on `ModeChanged`, the plugin checks whether `nvim.multicursor` is empty; if so, it ends the session. With `quit_after_leaving_insert_mode`, leaving Insert mode also ends it.
- On end: restore `'follow'` and keymaps; save regions to `visual-multi.last`; clear `visual-multi.matches`; notify `Exited Visual-Multi.` at `INFO` unless `silent_exit`.
- Sessions are per buffer. Switching buffers does not end a session (v1 ended it; see [Changes from v1](#changes-from-v1)). Leaving the window or buffer in extend mode ends native Visual mode; coming back selects the same regions again, with the same primary. A session left in cursor mode comes back in cursor mode.

## Modes

- **Cursor mode to extend mode**: `v` (Switch Mode). Each cursor gets a one-character selection. Selection commands (`<C-n>`, Visual Add, ...) also enter extend mode.
- **Extend mode to cursor mode**: `v`. Each cursor lands at its selection head (the moving end).
- Motions in cursor mode move all cursors (follow mode). Motions in extend mode extend all selections (native).
- Add Cursor At Pos (`\\\`) frees the primary, as native `Q` does: it turns `'follow'` off, so the new cursor stays and the primary moves on alone to the next spot. `\\=` (`toggle_follow`, cursor mode) turns `'follow'` on again, or off, as native `q=` does. The choice holds when Single Region mode turns off; the session end restores the value from before the session.
- `o` in extend mode flips every selection (native).
- `i`/`a` text objects in extend mode reshape every selection (native).
- Motions move cursors and selections across lines freely in both modes (native). There is no multiline mode.

## Reading and creating regions

- Cursor mode: regions are the primary plus `nvim.multicursor` positions, sorted.
- Extend mode: regions are the primary's Visual area plus `nvim.multicursor.visual` ranges. Ranges are matched to cursors by sorting both by position. Blockwise ranges are grouped per cursor. The direction of each region comes from `nvim.multicursor.cursor`.
- Search-match selections are created by placing cursors at match starts, setting `@/`, and feeding `gn` with the `t` flag.
- Arbitrary selections (Visual Add, Split, Duplicate, Reselect Last, ...) are created by a per-cursor Lua mapping: it is re-run at each cursor, looks up that cursor's target range by position, and feeds `v{n}l` with the `nx` flags.
- Whole-buffer commands written in Lua return early when `v:cascading` is true.

## Patterns

- `<C-n>` in Normal mode adds `\<word\>`; from Visual mode it adds the literal selection (no word boundaries). `\\/` and `:VMSearch` add patterns. Patterns never change when selections are reshaped.
- `<C-n>` in cursor mode selects the word under every cursor and adds no pattern.
- Patterns are kept newest first (`status().patterns[1]` is the most recent).
- `n`/`N` go to the next/previous match after the primary, wrapping around the buffer. A match that is not a region yet is added; one that already is just becomes the primary, so once every match is selected `n`/`N` move between the regions.
- A region created without a pattern (Visual Add, Add Cursor, ...) gets one from its text the first time `n`/`N` is used in extend mode. No pattern is ever added in cursor mode.
- Pattern matches that are not selected are highlighted in `visual-multi.matches` with `Search`.
- A `\c` or `\C` in a pattern (`\\/`, `:VMSearch`) wins over the case setting, as in Vim's own search.
- The `case_setting` option applies `\C`/`\c` to every search without one of its own; `''` follows `'ignorecase'`/`'smartcase'`. It is read when a session starts (`status().case`); VM never changes `'ignorecase'` or `'smartcase'`.

## Keymaps

Leader `\\` (two backslashes) by default; `leader` may be a string or `{ default, visual, buffer }`.

### Permanent (always mapped)

The first column is both the name used in `maps` and the function in `actions` (see [Actions](#actions)).

| Action | Key | Mode |
|---|---|---|
| `find_under` | `<C-n>` | n |
| `find_subword_under` | `<C-n>` | x |
| `select_all` | `\\A` | n |
| `start_regex_search` | `\\/` | n |
| `add_cursor_at_pos` | `\\\` | n |
| `add_cursor_by_motion` | unbound | n |
| `add_cursor_down` / `add_cursor_up` | `<C-Down>` / `<C-Up>` | n |
| `reselect_last` | `\\gS` | n (outside a session: last session's regions; in a cursor-mode session: the regions before the last switch out of extend mode) |
| `visual_all` | `\\A` | x |
| `visual_regex` | `\\/` | x |
| `visual_find` | `\\f` | x |
| `visual_cursors` | `\\c` | x (linewise: at column 0; blockwise: at the block's left column) |
| `visual_add` | `\\a` | x |
| `mouse_word` | `<C-RightMouse>` | n |
| `mouse_column` | `<M-C-RightMouse>` | n |

`<C-LeftMouse>` (toggle a cursor) is native and not an action. `default_mappings = false` removes all of these except `<C-n>`. `mouse_word` and `mouse_column` need `mouse_mappings = true`.

Shared keys. Extend mode is Visual mode, so session commands are also mapped in Visual mode, where they shadow the permanent Visual commands on the same key (buffer-local maps win). The permanent command runs only outside a session, as in v1:

| Key | Outside a session (Visual mode) | In a session (both modes) |
|---|---|---|
| `\\f` | `visual_find` | `filter_regions` |
| `\\/` | `visual_regex` | `start_regex_search` |
| `\\A` | `visual_all` | `select_all` |

`\\c` (`visual_cursors`) has no session key on it; it does nothing during a session.

### Session (buffer-local, normal and extend mode unless noted)

| Action | Key | Notes |
|---|---|---|
| `exit` | `<Esc>` | Ends the session |
| `switch_mode` | `v` | |
| `toggle_single_region` | `\\<CR>` | |
| `toggle_follow` | `\\=` | Cursor mode; `'follow'` off/on, like native `q=` |
| `toggle_mappings` | `\\<Space>` | Removes all session keymaps except `<Esc>` and itself |
| `find_next` / `find_prev` | `n` / `N` | |
| `goto_next` / `goto_prev` | `]` / `[` | Primary moves to the next/previous region |
| `skip_region` | `q` | Remove current region, find next (or previous) |
| `remove_region` | `Q` | Remove current region, go to previous |
| `remove_last_region` | `\\q` | |
| `remove_every_n_regions` | `\\R` | `[count]`, default 2 |
| `select_operator` | `s` | `s{textobj}` reshapes every region |
| `find_operator` | `m` | `m{textobj}` selects every pattern match inside |
| `slash_search` | `/` | Prompts for a pattern (`/`); every cursor moves (every selection extends) to the next match on its own line. Regions on lines without one stay. Sets `@/` |
| `find_char` / `find_char_back` / `till_char` / `till_char_back` | `f` / `F` / `t` / `T` | Read a character; every cursor moves (every selection extends) to the `[count]`th match on its own line. Lines without one keep their region, also when the primary's line has none (native `f` would then move no cursor). Sets the last character search, so `;` and `,` repeat it natively |
| `goto_regex_remove` | `\\G` | Reads `[count]` chars; moves each region to the next match on its own line and removes the regions without one |
| `toggle_whole_word` | `\\w` | |
| `case_lower`, `case_upper`, `case_capitalize`, `case_title`, `case_camel`, `case_pascal`, `case_snake`, `case_snake_upper`, `case_dash`, `case_dot`, `case_space` | `\\Cu`, `\\CU`, `\\CC`, `\\Ct`, `\\Cc`, `\\CP`, `\\Cs`, `\\CS`, `\\C-`, `\\C.`, `\\C<Space>` | No menu is shown. Each conversion is its own buffer keymap with a `desc`, so which-key style plugins can list them |
| `one_per_line` | `\\L` | |
| `filter_regions` | `\\f` | |
| `merge_regions` | `\\m` | |
| `transpose` | `\\t` | |
| `rotate` | unbound | |
| `duplicate` | `\\d` | Extend mode |
| `align` / `align_char` / `align_regex` | `\\a` / `\\<` / `\\>` | Cursor mode only; not mapped in extend mode |
| `split_regions` | `\\s` | Extend mode |
| `transform_regions` | `\\e` | Extend mode |
| `numbers` / `numbers_append` | `\\N` / `\\n` | Prepend / append; prompt prefilled with `{count or 1}/1/`, syntax `start/step/separator` |
| `zero_numbers` / `zero_numbers_append` | `\\0N` / `\\0n` | Start at 0 |
| `shrink` / `enlarge` | `\\-` / `\\+` | |
| `move_left` / `move_right` | `<M-S-Left>` / `<M-S-Right>` | Extend mode |
| `replace_pattern` | `R` | Extend mode; cursor mode uses native Replace mode |
| `smart_case_change` | `gc` | Extend mode |
| `command_line` | `:` | Extend mode: the command line opens empty, without the `'<,'>` of Visual mode (as in v1) |
| `insert_line_start` / `insert_line_end` | `I` / `A` | Extend mode: like cursor mode, insert at the start/end of each region's line, once per line |
| `select_cursor_down` / `select_cursor_up` | `<M-C-Down>` / `<M-C-Up>` | Add a selection below/above the primary, same width; from cursor mode, cursors first become one-character selections (session only, not permanent) |
| `g_increase` / `g_decrease` | `g<C-a>` / `g<C-x>` | Progressive, like `v_g_CTRL-A` |
| `alpha_increase` / `alpha_decrease` | `\\<C-a>` / `\\<C-x>` | With `nrformats+=alpha` |
| `run` | `\\z` | Normal command, or Visual command in extend mode |
| `run_last` | `\\Z` | |
| `run_ex` / `run_last_ex` | `\\x` / `\\X` | Ex command at each region's line |
| `run_macro` | `\\@` | |
| `run_dot` | `\\.` | |

Everything else (`x X D Y J ~ & . <C-a> <C-x> a A i I o O c C d r R gu gU y p P <Del>`, all of Insert mode) is native.

### Insert mode

| Action | Key | Notes |
|---|---|---|
| `insert_next` / `insert_prev` | `<Tab>` / `<S-Tab>` | Single Region mode only: move to next/previous cursor |
| `insert_paste` | `<C-v>` | Paste the unnamed register at each cursor |

## Single Region mode

- `\\<CR>` toggles it. In cursor mode, motions move only the primary (follow mode off); commands still apply to every region.
- In extend mode, native multicursor replays Visual motions at every selection whatever `'follow'` is, so the other selections are set aside (drawn with `VM_Extend`) while the mode is on: motions and edits act on the current selection only, and `]`/`[` move to the next/previous selection. Turning the mode off, or switching to cursor mode, brings every selection back (as cursors in cursor mode).
- When you enter Insert mode (`i`, `a`, `I`, `A`), only the cursor you are on is edited. The other cursors stay where they are and stay visible. (Internally they are set aside in `visual-multi.parked` until Insert mode ends.)
- `<Tab>` leaves the current cursor, goes to the next one, and enters Insert mode there with the same key you used. `<S-Tab>` does the same for the previous cursor.
- When you leave Insert mode, all cursors are normal cursors again. With `single_mode_auto_reset`, Single Region mode also turns off if you used `<Tab>`.

## Ex commands

| Command | Behavior |
|---|---|
| `:VMClear` | Remove v2.0 highlights and namespaces in the buffer, end the session |
| `:[range]VMSearch[!] [pattern]` | Select matches of `pattern` (default `@/`) in range (default current line); `!` selects only the next match |
| `:VMSort [expr]` | Sort region contents; `expr` is evaluated and passed as `sort()`'s `{func}` (`:VMSort 'N'`) |
| `:VMQfix[!]` | Quickfix list of region lines; `!` uses positions and contents |
| `:VMFilterRegions[!] [pattern]` | Keep regions matching (`!`: not matching) |
| `:VMFilterLines` | Scratch buffer of lines with regions; writing it updates the original lines |
| `:VMRegionsToBuffer` | Scratch buffer of region contents; writing it updates the regions |
| `:VMMassTranspose` | With two patterns, swap all occurrences of each |
| `:VMDebug` | Show the buffer mappings the last session covered |
| `:VMLog` | Open the debug log (needs `debug = true`) |

In a session, `:` in extend mode opens an empty command line (`command_line`). When `:` comes from another mapping and inserts `'<,'>`, every command accepts and ignores it, except `:VMSearch`, where a range is meaningful only when typed explicitly. `:VMSearch` adds its pattern to the session patterns. `:VMLive`, `:VMRegisters` and `:VMTheme` are removed.

- Every command except `:VMSearch`, `:VMClear`, `:VMDebug` and `:VMLog` needs a session; outside one it warns and does nothing.
- Typed in extend mode, a command acts on the selections there were before `:`, and leaves the session in extend mode when it keeps one. Native multicursor replays an Ex command at every cursor, and each replay sees its cursor's selection in `'<` and `'>` (and its direction with `gv`), so the command collects them and acts once the replays are done. Keys already typed after the command (a mapping, a macro) run before it acts.
- `:VMSort`, `:VMMassTranspose` and `:VMRegionsToBuffer` need extend mode; `:VMRegionsToBuffer` also needs selections within one line.
- `:VMQfix`, `:VMFilterLines` and `:VMRegionsToBuffer` end the session (as in v1). The scratch buffers open below; `:w` writes back only when the number of lines is unchanged, then closes the scratch window. After `:VMRegionsToBuffer`, the new texts are selected again in a new session.
- `:VMFilterRegions` without a pattern asks for one.

## Configuration

```lua
require('visual-multi').setup({
  leader = [[\\]],                -- two backslashes; or { default = ..., visual = ..., buffer = ... }
  default_mappings = true,
  mouse_mappings = false,
  maps = {},                      -- { select_operator = 'gs' }; false or '' disables
  case_conversion_prefix = '<leader>C', -- prefix of every case_* conversion key; '' disables; maps wins
  custom_remaps = {},             -- { ['<C-p>'] = 'N' }: key -> VM key
  custom_noremaps = {},           -- { ['=='] = '==' }: key -> normal! keys at all cursors
  custom_motions = {},            -- { h = 'l', l = 'h' }
  case_setting = '',              -- '', 'smart', 'sensitive', 'ignore'
  silent_exit = false,
  quit_after_leaving_insert_mode = false,
  add_cursor_at_pos_no_mappings = false,
  show_warnings = true,
  skip_shorter_lines = true,
  skip_empty_lines = false,
  reselect_first = false,
  single_mode_maps = true,
  single_mode_auto_reset = true,
  filesize_limit = 0,
  debug = false,                  -- log to stdpath('log')/visual-multi.log; :VMLog opens it
})
```

With `debug = true`, the plugin appends to `stdpath('log') .. '/visual-multi.log'`, starting the file over once it passes 5 MB. Each line has the Neovim process id, the time, milliseconds since the log started, a tag, the mode, `*` while a command is being repeated at another cursor, and the buffer. It records typed keys, every action with the regions before and after it, session start and end, buffer keymaps installed or skipped, `CmdAtom` and mode changes while cursors exist, the selections made at each cursor, keys the plugin feeds, warnings, and errors with a traceback. `:VMLog` opens the log in a split.

`maps` keys are action names (snake_case, as in the keymap tables); v1's names such as `'Select Operator'` are not accepted. Unknown keys, and unknown action names in `maps` (including dropped commands and v1 names), produce a warning through `vim.notify` with level `WARN`. Calling `setup()` again replaces the configuration and keymaps without duplicating anything.

## Public Lua API

```lua
local vm = require('visual-multi')
vm.setup(opts)
vm.is_active(buf?)   --> boolean
vm.status(buf?)      --> { active, mode = 'cursor'|'extend'|'insert', count, index,
                     --    patterns = {string}, total, regions, single, mappings,
                     --    case = 'smart'|'sensitive'|'ignore' }
vm.actions.<name>(opts?)
```

`index` is 1-based. `total` is the number of matches of the session patterns in the buffer, with the session's case setting applied (0 when there are no patterns).

`regions` lists every cursor or selection in buffer order as `{ lnum, col, end_lnum, end_col, text }`: lines 1-based, columns 0-based bytes, end exclusive. In cursor mode the end equals the start and `text` is `''`. It replaces v1's Tools Menu "regions info".

### Actions

`vm.actions` has one function for every action in the keymap tables, under the same name. Every keymap that `setup()` installs has a Lua `callback` that looks up `vm.actions[name]` when it runs and calls it, so `default_mappings = false` plus `vim.keymap.set(mode, key, vm.actions.<name>)` reproduces any default.

- An action does exactly what its keymap does, in the current buffer, mode and session. Session-only actions do nothing outside a session; actions that start sessions (`find_under`, `add_cursor_down`, `visual_add`, ...) start one.
- `opts.count` replaces `v:count`; without it, the action reads `v:count` (so mapping it directly keeps counts working).
- An action that would prompt or read keys takes the answer as an option and then does not prompt:

| Action | Option |
|---|---|
| `start_regex_search`, `visual_regex`, `filter_regions`, `split_regions`, `align_regex`, `goto_regex_remove` | `pattern` |
| `filter_regions` | `type = 'match'\|'nomatch'\|'expr'` (default `'match'`) |
| `align_char` | `chars` (string, one character per alignment pass) |
| `transform_regions` | `expr` |
| `numbers`, `numbers_append`, `zero_numbers`, `zero_numbers_append` | `start`, `step`, `separator` |
| `select_operator`, `find_operator` | `textobj` (e.g. `'i('`) |
| `add_cursor_by_motion` | `motion` |
| `replace_pattern` | `pattern`, `replacement` |
| `run` | `keys` |
| `run_ex` | `command` |
| `run_macro` | `register` |

- Without these options, the action prompts (`vim.ui.input`) or reads keys exactly like its keymap.

## Messages and prompts

- v2.0 never uses `:echo`. Commands show no hints: no infoline, no "pattern updated", no case-setting message. Session state is read from `status()`.
- `vim.notify` is used only for warnings (`WARN`, unless `show_warnings = false`), errors (`ERROR`) and `Exited Visual-Multi.` (`INFO`, unless `silent_exit`).
- Every prompt (Numbers, Transform Regions, Split Regions, Filter Regions, Align Regex, Start Regex Search, Visual Regex, Replace Pattern, Run, Run Ex) uses `vim.ui.input`, so it appears wherever the user's UI shows inputs. A prefilled value is passed as `default`. Cancelling does nothing and shows no message.
- Commands that read keys instead of a line (`align_char` and `goto_regex_remove` read `[count]` characters; `select_operator`/`find_operator` read a text object; Run Macro reads a register) read them with `getcharstr()` like `f` does, and show nothing. v1 echoed a hint such as `Find regex [1 char] >`. `<Esc>` cancels silently.

## Highlights

v2.0 defines v1's groups with v1's default links (`default = true`, so a colorscheme or the user can set them; defined again on `ColorScheme`). The native groups alone are too faint.

| What | Group |
|---|---|
| The primary in cursor mode; parked cursors in Single Region mode | `VM_Mono` (links to `IncSearch`) |
| The extra selections in extend mode; parked selections in Single Region mode | `VM_Extend` (links to `PmenuSel`) |
| The moving ends of the extra selections | `VM_Cursor` (links to `Visual`) |
| The extra cursors in Insert mode | `VM_Insert` (links to `DiffChange`) |
| The extra cursors in cursor mode | native `MCursor` |
| The primary's selection | native `Visual` |
| Pattern matches that are not selected | `Search` |

- v2.0 never changes a native group, globally or per window.
- The VM groups are drawn over native's highlights by the decoration provider `visual-multi.regions`, with ephemeral extmarks: selections at priority 4097 (native's `MCursorVisual` is 4096), cursors at 4098 (native's `MCursor` is 4097). Highlights combine, so a VM group that sets only a background shows native's foreground.
- The primary's selection cannot be drawn over: Neovim draws `Visual` over every extmark.
- The primary in cursor mode has an extmark in `visual-multi.primary`, moved on `CursorMoved`/`TextChanged`: moving the cursor redraws no line, so a provider would leave it behind.
- A mode change redraws the session buffer, so the groups of the new mode show at once.

## Dropped

| Feature | Reason |
|---|---|
| VM registers, `:VMRegisters`, Show Registers `\\"`, `persistent_registers`, blockwise-register distribution | Decided: native per-cursor registers |
| Undo / Redo maps | Native undo is atomic and keeps cursors |
| Seek Down / Up (`<C-f>` / `<C-b>` in a session) | Decided: not needed; the keys keep their normal scrolling |
| Tools Menu `` \\` `` | Decided: every item has its own command (`\\f`, `:VMFilterLines`, `:VMRegionsToBuffer`, `:VMQfix`); regions info is `status().regions`; registers are dropped |
| `verbose_commands` | Decided: not needed |
| Multiline mode, Toggle Multiline `M`, `status().multiline` | Decided: motions cross lines as in native; v1 kept them on the line unless `M` was on |
| Surround `S` (and v1's `ys`/`ds`/`cs` handling at cursors) | Decided: the user's surround plugin replays natively at every cursor and selection (checked with nvim-surround); VM does not map `S` |
| Single Select h / l (`<M-Left>` / `<M-Right>`), Select l / h (`<S-Right>` / `<S-Left>`), Select j / k (`<S-Down>` / `<S-Up>` in a session), Select w, b, e, ge, E, BBW (unbound) | Decided: `v` plus the motion does the same now that motions cross lines |
| Show Infoline `\\l` and the automatic infoline | Decided: no hints; `status()` has the same information |
| Goto Regex `\\g` | Decided: `f`/`F`/`t`/`T` in a session do the same; `\\G` stays, since it also removes cursors without a match |
| Rewrite Last Search `\\r`, Search Menu `\\S` | Decided: not needed; to search for different text, restart with `<C-n>` |
| Visual Subtract `\\s`, Visual Reduce `\\r` (Visual mode in a session) | Decided: they need one plain Visual selection on top of the regions (v1: `V`/`<C-v>`/`gv` in a session); natively those keys cascade to every cursor |
| `set_statusline` option, VM's own statusline | Decided: v2.0 never touches `'statusline'`; statusline plugins read `status()` |
| Themes, `theme`, `:VMTheme`, `highlight_matches` | Decided: set the `VM_*` groups instead; unselected matches use `Search` |
| `live_editing`, `:VMLive` | Native insert mode is always live |
| `insert_special_keys` `c-a`/`c-e`, insert `<C-^>`, `<C-f>`, `<C-b>`, `<C-d>`, arrow and word-motion remaps | Workarounds for VM's insert emulation; native insert mode handles real keys |
| `user_operators`, `recursive_operations_at_cursors` | Native replays any operator, including plugin operators |
| `use_first_cursor_in_line` | The primary is always the active cursor |
| `disable_syntax_in_imode`, `reindent_filetypes`, `plugins_compatibilty` | Existed for VM's insert emulation |
| Vim 8 support | Native multicursor is Neovim-only |
| `<Plug>(VM-…)` mappings | Replaced by `vm.actions` |

## Changes from v1

Behaviour that intentionally differs from the Vimscript plugin. Each is covered by an `it_v2` test, skipped when the suite runs against v1.

| v1 | v2.0 |
|---|---|
| Cursors only come from VM commands | Native cursors (`Q`, `zq`, mouse, API) join a session |
| Session ends when leaving the buffer | Session survives buffer switches (native cursors are per buffer) |
| Cursor mode moves cursors itself | Native `'follow'` mode is on during a session, off in Single Region mode and after Add Cursor At Pos (like native `Q`) until `\\=` |
| Hints, infoline and messages via `:echo`; prompts via `input()` | No hints; only warnings, errors and the exit message, via `vim.notify`; prompts via `vim.ui.input` (see [Messages and prompts](#messages-and-prompts)) |
| Align also runs from extend mode | Align is cursor-mode only |
| Clearing via VM only | Native `CTRL-L` or clearing the namespace also ends the session |
| VM registers; unnamed register is blockwise after exit | Native per-cursor registers, joined linewise after exit |
| Insert `<C-w>` also deletes the space before the word | Native `<C-w>` |
| Themes; the extra cursors in cursor mode and the primary's selection use `VM_Mono`/`VM_Extend` | Set the `VM_*` groups yourself; the extra cursors in cursor mode are native `MCursor`, the primary's selection is `Visual` |
| Sets the statusline | Never touches `'statusline'` |
| `:VMLive`, `:VMRegisters`, `:VMTheme` | Removed |
| `g:VM_*` variables | `setup()` table; unknown keys warn |
| `g:VM_maps` names like `'Select Operator'`; `<Plug>` maps | snake_case action names in `maps`; `vm.actions` |
| Case Conversion Menu (`\\C` echoes a menu, then reads a key) | One keymap per conversion (`\\Cu`, `\\CU`, ...) with a `desc`, no menu |
| Case Setting (`\\c`) changes `'ignorecase'`/`'smartcase'` globally | Dropped: the `case_setting` option, or `\c`/`\C` in the pattern |
| Goto Regex and Align Char echo `Find regex [n chars] >` | They read keys silently |
| Slash Search is on `g/`; `/` in a session is the native search | Slash Search is on `/`; native `/` is not available during a session |
| A VM key with a buffer-local mapping already on it is not mapped (unless in `g:VM_force_maps`), with a warning | VM's key is active during the session; the buffer mapping is restored when it ends. `force_maps` is not needed |
| Run Ex (`\\x`) stops at the first line where the command fails (e.g. `:s` finding nothing) | It runs at every line; the error shows only when every line failed |

## Open questions

None.

## Testing

- Lua tests in `tests/`, run with `nvim -l tests/run.lua [filter]`.
- Each test starts a fresh `nvim --embed --headless -u NONE --noplugin` child with this repository on `'runtimepath'`, calls `setup()`, and drives it with `nvim_input`, so keys go through the same path as typing and `CmdAtom` and the cascade fire.
- State is read from the child: buffer lines, mode, primary, `nvim.multicursor` positions, `nvim.multicursor.visual` ranges with text, and `status()`.
- `VM_BACKEND=v1 nvim -l tests/run.lua` runs the same tests against the Vimscript plugin through an adapter in `tests/helpers.lua` (`setup()` options become `g:VM_*`; regions and `status()` are read from `b:VM_Selection`; v1's extend mode is reported as mode `v`). Every test that is not `it_v2` or pending must pass on v1: that is what makes the suite a description of VM's current behaviour.
