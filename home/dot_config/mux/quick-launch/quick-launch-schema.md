# Quick-Launch Targets Schema

Targets live in a directory (`~/.config/mux/quick-launch` by default,
override via `$QUICK_LAUNCH_DIR`): the chezmoi-managed `default.yaml` plus any
host-local fragments under `launch.d/`. Each file has three top-level lists plus
an optional `tools` table. YAML is the default; `.json` and `.toml` files are
also accepted (parsed via `yq`). A single file can be forced with
`$QUICK_LAUNCH_TARGETS`, which bypasses directory discovery (used by tests and
by the picker's pre-merged cache).

## Top Level

| key          | type  | description                                |
| ------------ | ----- | ------------------------------------------ |
| `tools`      | table | Absolute paths to binaries (see below)     |
| `workspaces` | list  | Session-level targets                      |
| `tabs`       | list  | Tab-level targets                          |
| `panes`      | list  | Pane-level targets (split the current tab) |

### `tools`

| key      | type   | fallback                         |
| -------- | ------ | -------------------------------- |
| `editor` | string | `$EDITOR`, then `nvim`           |
| `mise`   | string | `mise` on `PATH` (else disabled) |

## Common Element Fields

Every workspace / tab / pane shares:

| key    | type   | description                                                 |
| ------ | ------ | ----------------------------------------------------------- |
| `id`   | string | Stable key; `quick-launch open <kind> <id>` and dedup       |
| `name` | string | Display label + the mux's tab/session name (default: `id`)  |
| `icon` | string | Menu glyph; falls back to the action-type icon when omitted |

## `action`

Panes always have an `action`; tabs/workspaces may have one (used when they have
no child panes).

| key                         | type            | description                                           |
| --------------------------- | --------------- | ----------------------------------------------------- |
| `type`                      | enum            | `Shell` \| `Edit` \| `Run` \| `Remote`                |
| `cwd`                       | string          | Working directory (`~` expanded)                      |
| `args`                      | list of strings | Meaning depends on `type` (see below)                 |
| `label`                     | string          | Overrides `name` in the fuzzy menu                    |
| `set_environment_variables` | map             | Reserved (not yet applied)                            |
| `python_venv`               | `auto` \| path  | Activate a `venv` before the command                  |
| `mise_env`                  | `auto` \| path  | `eval "$(mise env [--config <path>])"` before command |

### `type` Semantics

- `Shell` — interactive shell in `cwd`. `args` ignored. `cwd`/`venv`/`mise` apply
  via the pane's working directory only.
- `Edit` — `<editor> <args...>`, with relative `args` resolved against `cwd`.
- `Run` — `args` joined with `&&`.
- `Remote` — `ssh <args...>` (note: no `cd`/`venv`/`mise` prefix, matching the
  original plugin).

The command prefix is assembled as
`cd <cwd>; <python_venv>; <mise_env>; <command>`.

When opened as a **tab**, the target inherits the session's chrome. A command
target (`Edit`/`Run`/`Remote`) runs as the tab's initial command and the tab
closes when that command exits; a `Shell` tab is a plain interactive shell.

To run a target that hosts its **own** multiplexer (e.g. a remote machine over
SSH), make it a `workspace` with `nested_mux: true` and a `Run`/`Remote` action
— the bar-less, key-passthrough session avoids a doubled status bar and lets
the remote's keybinds work, while staying a real, swappable session. Open it in
a separate OS window with the picker's Alt+Enter.

## Pane-Only Fields

| key         | type                          | description                                                                                                                                         |
| ----------- | ----------------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------- |
| `direction` | `down`\|`up`\|`left`\|`right`\|`floating` | Split direction off the previous pane. `floating`/`float` opens a centered floating pane.                                                           |
| `size`      | string (e.g. `30%`, `80% x 60%`, `100x30`, `100 x 30`) | Tiled split size in layouts, or floating pane dimensions. A single percent applies to both width and height; `WIDTH x HEIGHT` supports percent or terminal-cell dimensions. |
| `moveFocus` | bool                          | Reserved (not yet applied)                                                                                                                          |
| `optional`  | bool                          | When true, not auto-opened with its tab/workspace; stays launchable from the pane menu, offered there only while its parent workspace/tab is active |

## Workspace-Only Fields

| key             | type | description                                                                                                                                                                                                                                                                                                                                                                                                                                                       |
| --------------- | ---- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `nested_mux` | bool | When true, the session is built for hosting another full multiplexer (e.g. a remote over SSH). The workspace's `Run`/`Remote` action runs directly as the sole pane's command (no login-shell tab, so no MOTD flash) and every key is forwarded verbatim to the inner mux. **tmux** (D14): `prefix None`, `status off` and the `nested` key table. Either way the local bindings are `Ctrl+Alt+Space` and — on tmux — the MEH-s spellings themselves, so `Cmd+Shift+S` summons the LOCAL workspace picker from both terminals rather than passing through to the remote's. (WezTerm reaches the same bind by substituting `Ctrl+Alt+Space` when `nested-session-check` says the pane is nested; Ghostty cannot branch, which is why the split lives in the key table.) `Cmd+Shift+Alt+S` reaches the REMOTE's picker instead, by forwarding the leader chord — MEH-s cannot serve there, since the nested table now eats those bytes. The old key `nested_zellij` is still read as an alias, so existing definitions keep working. |
| `color` | string | Optional named tint from `~/.config/wezterm/tint-palette.toml` for a nested workspace opened in a separate Ghostty window. Use this when a wrapper hides the SSH destination from automatic command classification — the classification itself still reads the workspace's own command, not the `tmux attach` the window runs. |
| `rex_ssh_host` | string | **Rex only** (tmux ignores it and runs the action as usual). An ssh host whose own Rex server holds the workspace: opening it switches Rex for Mac to that server's own session (named by `rex_session`), created if missing, instead of building a local session — `name`, `action`, `tabs` and `panes` are not used. The Mac app must already be connected to that host; with no app, or several, connected there, it fails rather than guess. While it connects (~12s), a Hammerspoon status capsule says so; it clears once the app has switched, or turns into the error, which stays until clicked. In a new window (`Cmd+Shift+Alt+S`) the window opens once the host is ready, the remote session replaces its fresh local session, which is then closed. |
| `rex_session` | string | **Rex only**, with `rex_ssh_host`: the name of the workspace's session on that host, shown in the app's window titles. Defaults to `Main (<rex_ssh_host>)`, e.g. `Main (lab-box)`; set it only to name the session otherwise. A host's session from before these names, called `Main`, is renamed to it on the next open, so its shells carry on. |

## Nesting

- A `tab` may contain `panes` (a split chain).
- A `workspace` may contain `tabs` (each becomes a session tab) and/or `panes`
  (appended to the first tab).

## Sources & Merge

The loader reads `default.yaml` first, then every `launch.d/*.{yaml,yml,json,toml}`
fragment in C-collation (filename) order, and merges them:

- `tools` — shallow-merged, last file wins per key.
- `workspaces` / `tabs` / `panes` — concatenated then deduped by `id`. A later
  file's entry **overrides** an earlier one with the same `id` in place (so a
  `launch.d` fragment can shadow or customize a managed default). Entries
  without an `id` are always kept.

Drop unmanaged, machine-specific targets into `launch.d/` — they are never
tracked by chezmoi and survive `chezmoi apply`.

### Apply-time gating (`default.yaml.tmpl`)

`default.yaml` is rendered from a chezmoi template. Machine-specific workspaces
are wrapped in `{{ if and (stat …) (stat …) }}` guards keyed on their project
directories, so an entry is **baked out** at `chezmoi apply` time on a machine
that lacks the project. Adding the project later requires re-running
`chezmoi apply` to surface the entry. Runtime presence is not re-checked.

## CLI

```
quick-launch menu   pane|tab|workspace        # fuzzy-pick, then open
quick-launch open   pane|tab|workspace ID     # open directly (focus-or-create)
quick-launch list  [pane|tab|workspace]       # list defined targets
quick-launch rows   pane|tab|workspace        # picker rows as TSV (Rex palette)
quick-launch pick   pane|tab|workspace ID     # open + record recency (Rex palette)
```

## On Rex

Rex is a backend like tmux; the targets above are unchanged. What
differs:

- The picker is Rex's native palette, fed by `quick-launch rows` (id, title,
  subtitle, icon, detail — tab-separated, in display order). The `icon` field
  of a target is not shown: the palette draws one of its own fixed icons,
  chosen from the action type.
- A workspace is a Rex session, a tab a window, a pane a block, each
  **labelled with the target's `name`**. That label is the identity
  focus-or-create looks up.
- `size` on a tiled pane is honoured as a percentage (`30%`); a cell count is
  ignored, because Rex splits by ratio. Floating sizes accept both.
- `nested_mux` and `color` are ignored.
- A workspace opens in a new app window on its own chord (`Cmd+Shift+Alt+S`,
  `quick-launch open-window`): one that is not open is built into the
  window's fresh session, and one that is open is shown there. When an app
  window already shows it (its title ends in ` - <name>` and its tabs are
  that local session's), that window is only brought to the front.
- A workspace with `rex_ssh_host` opens that host's own session
  (`rex_session`) in the app, in this window or a new one (see
  Workspace-Only Fields). When an app window already shows it, either chord
  only brings that window to the front — no ssh, no new window, no new
  session. "Already shows it" is read from the app's windows (via
  Hammerspoon): a title ending in ` - <rex_session>` whose tabs are not
  those of a local session of that name. The session is created only when
  the host has none of that name (nor a `Main` to rename), under a lock
  there.
