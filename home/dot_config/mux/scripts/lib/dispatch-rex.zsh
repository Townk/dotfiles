#!/usr/bin/env zsh
# dispatch-rex.zsh — the quick-launch Rex backend: the twin of
# dispatch-tmux.zsh, same shape and the same function order, so the two files
# diff cleanly.
#
# Sourced by quick-launch after dispatch.zsh. Needs command.zsh, which brings
# in mux-bootstrap.zsh and with it the `_mux_rx_*` helpers this file is built
# on (the rex CLI wrapper that never autostarts a server, and the floating
# layer builder with its cell→fraction geometry).
#
# How Rex differs from the tmux twin:
#
#   * Identity is a LABEL. A workspace is a Rex session labelled with the
#     workspace's name, a tab is a window labelled with the tab's name, a pane
#     is a block labelled with the pane's name. Rex has no per-pane user option
#     to stamp an id into (tmux: @ql_id), and a label has the advantage of
#     being what the user sees in the pane header.
#   * Nothing here can move the CLIENT. Focusing a block or a window is a
#     session-level change the app follows, but bringing the app to another
#     session is a client action (`session.select`), and this script runs
#     from `rex.exec`, which has no client. So opening a workspace PRINTS
#     `@select:<session-id>` on stdout and the Lua action that called us
#     queues the switch.
#   * The same goes for TABS, which was not obvious: `rex window new` and
#     `rex window focus` make a window the session's active one on the
#     server, and the app's tab selection does not follow (found in the
#     first live session — a new tab opened behind the one in view). So tab
#     and pane opens print `@select:<session-id> <window-id>` as well.
#   * And for the focused PANE. A split made with --focus moves the focus on
#     the server, yet the app stayed on the pane it was in (second finding
#     of that session; the palette closing puts the app's focus back where
#     it was). There is no client action that focuses a block by id, only
#     by direction — so an interactive pane open splits WITHOUT taking
#     focus and prints `@focus:<direction>`: the new pane is, by
#     construction, the neighbour in that direction of the pane the app is
#     still on, and the Lua action queues `pane.focus` that way.
#   * That trick only reaches a NEW TILED pane. A floating pane, and a pane
#     that is already open, have no direction to name. What does work
#     (third finding, measured with a key sent to the app's focused pane):
#     the app DOES follow a server-side focus change — just not one made
#     while the palette is closing. So with $QL_DEFER_FOCUS set (the Lua
#     action sets it) these two cases take no focus now and print
#     `@focus-block:<block-id>`; the action starts a detached
#     `quick-launch focus-later`, which focuses the block a moment after
#     the palette is gone. Without the variable — `quick-launch open` typed
#     in a shell, no palette — they focus at once.
#   * A command runs through an INTERACTIVE shell (`--interactive`). Rex
#     otherwise gives a command the login environment only, and a tmux pane
#     has always had everything ~/.zshrc exports — EDITOR, the fzf and theme
#     variables, the mise session. Targets were written against that.
#   * There is no nested_mux and no tint here: Rex is the terminal, so a
#     `Remote` workspace is simply a session whose pane runs ssh, and its
#     keys are not in competition with ours. (The tint is rex-pane-tint's.)
#   * A workspace in a separate APP window (ql_rx_open_workspace_window) is
#     the one path that moves the client itself, through `rex -C <client>
#     do`: it runs detached, after the palette is gone, with $REX_CLIENT.
#
# $REX_SESSION / $REX_BLOCK say where "here" is. The Lua action passes the
# FOCUSED session and block in those two variables — the server's own
# environment, which is what `rex.exec` would otherwise hand down, knows
# nothing about focus.

# ql_rx_session_id <label> — the id of the session with that exact label,
# empty when there is none.
ql_rx_session_id() {
  _mux_rx_session_id "$1"
}

# ql_rx_block_by_label <session> <label> — first block of that label in the
# session (tmux twin: ql_tx_pane_by_id, session-wide for the same reason — a
# session-scoped target's pane counts as open wherever it sits).
ql_rx_block_by_label() {
  _mux_rx_run block ls -s "$1" --json 2>/dev/null |
    jq -r --arg l "$2" '[.blocks[]? | select(.label == $l) | .block_id] | first // empty'
}

# ql_rx_first_block <json> — the first block id in a creation result. `rex
# new`, `rex window new` and `rex run` each nest it differently.
ql_rx_first_block() {
  jq -r '[.. | .block_id? // empty, (.block_ids? // [])[]] | first // empty' <<<"$1"
}

# ql_rx_show <session> <window> — tell the caller which window the app
# should be looking at. See the header: only a client action can move it.
ql_rx_show() {
  [[ -n "${1:-}" && -n "${2:-}" ]] && print -r -- "@select:$1 $2"
  return 0
}

# ql_rx_window_of <session> <block> — the window a block sits in.
ql_rx_window_of() {
  _mux_rx_window_of "$2" "$1"
}

# ql_rx_argv <cmd> — sets `reply` to the argv that runs a quick-launch
# command line, or to nothing for an interactive shell. The line is a shell
# string (ql_action_command joins with `&&`, prefixes `cd …;`), so it needs a
# shell; Rex already runs a block's command inside the login environment.
# `--interactive` rides in front of the `--`: it is a flag of the rex
# command the argv is appended to, and it only means something with a
# command (a bare shell block is interactive already).
#
# `--keep-open`: the pane stays when its command exits, so the
# rex-window-close watcher can decide what goes — the pane alone (what
# used to happen), or, when it was its session's last and other app
# windows are open, the window and the session (a Remote workspace's ssh,
# ended with Ctrl+D). Decided after the fact because Rex runs the command
# as the block's direct child: nothing of ours is left to run after it,
# and a wrapper shell around it (tried) would hide it from Rex — the tab's
# name and the ssh tint follow the foreground program.
ql_rx_argv() {
  reply=()
  [[ -n "${1:-}" ]] && reply=(--keep-open --interactive -- "${SHELL:-/bin/zsh}" -c "$1")
  return 0
}

# ql_rx_float_size <size> — "<w> <h>" from the pane's `size` field: `80%`,
# `80% x 60%`, `100x30`. One value applies to both axes. Percentages keep
# their `%`; bare numbers are cells — exactly what _mux_rx_layer accepts.
ql_rx_float_size() {
  local size w h
  size="$(ql_trim "${1:-80%}")"
  if [[ "$size" =~ ^(.+)[[:space:]]*[xX][[:space:]]*(.+)$ ]]; then
    w="$(ql_trim "${match[1]}")"
    h="$(ql_trim "${match[2]}")"
  else
    w="$size" h="$size"
  fi
  [[ "$w" == <-> || "$w" == <->% ]] || w=80%
  [[ "$h" == <-> || "$h" == <->% ]] || h=80%
  print -r -- "$w $h"
}

# ql_rx_open_pane <pane-json> [session] [anchor-block]
# With no session: FOCUS the pane if a block of its name is already open in
# our session, else split it off the focused block. With a session: always
# create (workspace/tab construction), splitting off <anchor-block>.
# Sets QL_RX_LAST_BLOCK to the block created, so a caller building a chain
# can split the next pane off this one.
ql_rx_open_pane() {
  local pane="$1" session="${2:-}" anchor="${3:-}"
  local name dir cwd cmd action building=1
  name="$(jq -r '.name // .id' <<<"$pane")"
  dir="$(jq -r '.direction // "down"' <<<"$pane" | tr '[:upper:]' '[:lower:]')"
  QL_RX_LAST_BLOCK=""

  if [[ -z "$session" ]]; then
    building=0
    session="${REX_SESSION:-}"
    [[ -n "$session" ]] || { echo "quick-launch: not in a Rex session" >&2; return 1; }
    anchor="${REX_BLOCK:-}"
    local existing
    existing="$(ql_rx_block_by_label "$session" "$name")"
    if [[ -n "$existing" ]]; then
      # The pane may live in another tab of this session.
      ql_rx_show "$session" "$(ql_rx_window_of "$session" "$existing")"
      if [[ -n "${QL_DEFER_FOCUS:-}" ]]; then
        print -r -- "@focus-block:$existing"
        return 0
      fi
      _mux_rx_run focus -s "$session" "$existing" >/dev/null 2>&1 && return 0
    fi
  fi

  action="$(jq -c '.action // {}' <<<"$pane")"
  cwd="$(jq -r '.action.cwd // empty' <<<"$pane")"
  [[ -n "$cwd" ]] && cwd="$(ql_expand_tilde "$cwd")"
  cmd="$(ql_action_command "$action")"
  # No cwd on an interactive open: inherit the focused pane's directory.
  # Session construction leaves it unset so the pane lands in the default.
  if [[ -z "$cwd" ]] && (( ! building )) && [[ -n "$anchor" ]]; then
    cwd="$(REX_SESSION="$session" REX_BLOCK="$anchor" _mux_rx_pane_cwd 2>/dev/null)" || cwd=""
  fi

  local -a reply
  ql_rx_argv "$cmd"

  if ql_is_floating_direction "$dir"; then
    local w h
    read -r w h < <(ql_rx_float_size "$(jq -r '.size // "80%"' <<<"$pane")")
    # _mux_rx_layer builds the block itself, so the interactive shell is
    # asked for by variable and the CLI flags are dropped from the argv. A
    # float is not kept open: it closes with its command, as it always did.
    local defer=0
    (( ! building )) && [[ -n "${QL_DEFER_FOCUS:-}" ]] && defer=1
    QL_RX_LAST_BLOCK="$(REX_SESSION="$session" REX_BLOCK="$anchor" _MUX_RX_LAYER_INTERACTIVE=1 \
      _MUX_RX_LAYER_FOCUS=$(( ! defer )) \
      _mux_rx_layer "$w" "$h" "$name" "$cwd" "$session" "${(@)${(@)reply:#--interactive}:#--keep-open}")"
    [[ -n "$QL_RX_LAST_BLOCK" ]] || return 1
    (( defer )) && print -r -- "@focus-block:$QL_RX_LAST_BLOCK"
    return 0
  fi

  local -a flags=(-s "$session" --label "$name" --json)
  [[ -n "$anchor" ]] && flags+=(-b "$anchor")
  local focus_dir=down
  case "$dir" in
    up) flags+=(--split=above); focus_dir=up ;;
    right) flags+=(--split=right); focus_dir=right ;;
    left) flags+=(--split=left); focus_dir=left ;;
    *) flags+=(--split=below) ;;
  esac
  # Opened on request: leave the focus where the app has it and let the
  # caller move it (see the header). While building, focus is irrelevant.
  (( building )) || flags+=(--focus=false)
  local size
  size="$(jq -r '.size // empty' <<<"$pane")"
  [[ "$size" == <->% ]] && flags+=(--ratio "${size%\%}")
  [[ -n "$cwd" ]] && flags+=(-c "$cwd")

  local out
  if ((${#reply})); then
    out="$(_mux_rx_run run "${flags[@]}" "${reply[@]}" 2>/dev/null)" || return 1
  else
    out="$(_mux_rx_run split "${flags[@]}" 2>/dev/null)" || return 1
  fi
  QL_RX_LAST_BLOCK="$(ql_rx_first_block "$out")"
  [[ -n "$QL_RX_LAST_BLOCK" ]] || return 1
  (( building )) || print -r -- "@focus:$focus_dir"
  return 0
}

# ql_rx_open_tab <tab-json> [session]
# With no session: focus the window of that label in our session, else build
# it there. With a session: always build (workspace construction).
ql_rx_open_tab() {
  local tab="$1" session="${2:-}" name
  name="$(jq -r '.name // .id' <<<"$tab")"

  if [[ -z "$session" ]]; then
    session="${REX_SESSION:-}"
    [[ -n "$session" ]] || { echo "quick-launch: not in a Rex session" >&2; return 1; }
    local existing
    existing="$(_mux_rx_window_by_label "$name" "$session" | head -n 1)"
    if [[ -n "$existing" ]]; then
      if _mux_rx_run window focus -s "$session" "$existing" >/dev/null 2>&1; then
        ql_rx_show "$session" "$existing"
        return 0
      fi
    fi
    local interactive=1
  fi

  # Same split as the tmux twin: tiled panes form the chain, floats are laid
  # over the finished tab, optional panes are never auto-opened.
  local panes tiled_panes floating_panes count float_count
  panes="$(jq -c '[ (.panes // [])[] | select(.optional != true) ]' <<<"$tab")"
  tiled_panes="$(jq -c '[ .[] | select((.direction // "" | ascii_downcase) as $d | ($d != "float" and $d != "floating")) ]' <<<"$panes")"
  floating_panes="$(jq -c '[ .[] | select((.direction // "" | ascii_downcase) as $d | ($d == "float" or $d == "floating")) ]' <<<"$panes")"
  count="$(jq 'length' <<<"$tiled_panes")"
  float_count="$(jq 'length' <<<"$floating_panes")"

  # The window's first block: tiled pane 0, or the tab's own action.
  local primary action cwd cmd
  if ((count > 0)); then
    primary="$(jq -c '.[0]' <<<"$tiled_panes")"
  else
    primary="$(jq -c '{action: (.action // {}), name: (.name // .id)}' <<<"$tab")"
  fi
  action="$(jq -c '.action // {}' <<<"$primary")"
  cwd="$(jq -r '.action.cwd // empty' <<<"$primary")"
  [[ -n "$cwd" ]] && cwd="$(ql_expand_tilde "$cwd")"
  cmd="$(ql_action_command "$action")"

  local -a reply flags=(-s "$session" --json)
  [[ -n "$cwd" ]] && flags+=(-c "$cwd")
  ql_rx_argv "$cmd"
  local out first
  out="$(_mux_rx_run window new "${flags[@]}" "$(_mux_rx_label_arg "$name")" "${reply[@]}" 2>/dev/null)" || {
    echo "quick-launch: failed to create tab '$name'" >&2
    return 1
  }
  first="$(ql_rx_first_block "$out")"
  [[ -n "$first" ]] || return 1
  local new_window
  new_window="$(jq -r '[.. | .window_id? // empty] | first // empty' <<<"$out")"
  # Label the first block as its pane, so a later pane-open focuses it
  # instead of opening a duplicate (tmux twin: the @ql_id stamp).
  if ((count > 0)); then
    _mux_rx_run block rename -s "$session" "$first" \
      "$(jq -r '.name // .id' <<<"$primary")" >/dev/null 2>&1 || true
  fi

  # The chain: each tiled pane splits off the one before it.
  local i p prev="$first"
  for ((i = 1; i < count; i++)); do
    p="$(jq -c ".[$i]" <<<"$tiled_panes")"
    ql_rx_open_pane "$p" "$session" "$prev" && prev="$QL_RX_LAST_BLOCK"
  done
  for ((i = 0; i < float_count; i++)); do
    p="$(jq -c ".[$i]" <<<"$floating_panes")"
    ql_rx_open_pane "$p" "$session" "$first" || true
  done
  # Opened on request (not as part of building a workspace): show it.
  (( ${interactive:-0} )) && ql_rx_show "$session" "$new_window"
  return 0
}

ql_rx_session_exists() {
  [[ -n "$(ql_rx_session_id "$1")" ]]
}

# ql_rx_workspace_build <ws-json> <session-id> <placeholder-window-id>
# Populate a freshly created session. Same queue rules as the tmux twin; the
# placeholder is the window Rex made with the session, closed once the real
# tabs exist (tmux: kill the base-index window).
ql_rx_workspace_build() {
  local ws="$1" sid="$2" placeholder="$3"
  local tabs ws_panes tcount
  tabs="$(jq -c '.tabs // []' <<<"$ws")"
  ws_panes="$(jq -c '[ (.panes // [])[] | select(.optional != true) ]' <<<"$ws")"
  tcount="$(jq 'length' <<<"$tabs")"

  local -a queue=()
  if ((tcount == 0)); then
    if [[ "$(jq 'length' <<<"$ws_panes")" -gt 0 ]]; then
      queue+=("$(jq -c --argjson p "$ws_panes" '{name: (.name // .id), panes: $p}' <<<"$ws")")
    elif [[ "$(jq -r 'has("action") and ((.action.type // "") != "")' <<<"$ws")" == true ]]; then
      queue+=("$(jq -c '{name: (.name // .id), action: .action}' <<<"$ws")")
    fi
  else
    local t tab
    for ((t = 0; t < tcount; t++)); do
      tab="$(jq -c ".[$t]" <<<"$tabs")"
      if ((t == 0)) && [[ "$(jq 'length' <<<"$ws_panes")" -gt 0 ]]; then
        tab="$(jq -c --argjson wsp "$ws_panes" '.panes = ((.panes // []) + $wsp)' <<<"$tab")"
      fi
      queue+=("$tab")
    done
  fi

  ((${#queue[@]})) || return 0
  local built=0
  for tab in "${queue[@]}"; do
    # NOT `((built++))`: its status is that of the OLD value, so the first
    # success returned 1 and quick-launch's `set -e` ended the script there —
    # session built, `@select:` never printed, the app never switched.
    ql_rx_open_tab "$tab" "$sid" && built=$((built + 1))
  done
  # Only drop the placeholder once something replaced it — closing a
  # session's last window would close the session.
  ((built)) && [[ -n "$placeholder" ]] &&
    _mux_rx_run window close -s "$sid" "$placeholder" >/dev/null 2>&1
  # Land on the first tab, not the last one built.
  ((built)) && _mux_rx_run window focus -s "$sid" 1 >/dev/null 2>&1
  return 0
}

# Exit status of a failure already on screen in the status capsule:
# init.lua's run_script must not post it again as a notification.
QL_RX_FAIL_SHOWN=10

# _ql_rx_hs <lua> — run <lua> in Hammerspoon and print its result; rc 65
# when it raised. Capped as notify() in common.zsh is: `hs` can block on its
# Mach-port lookup past its own -t. -q always (the hs.ipc mirror bug).
_ql_rx_hs() {
  local hs=/opt/homebrew/bin/hs
  [[ -x "$hs" ]] || hs="$(command -v hs)" || return 1
  timeout 5 "$hs" -q -t 4 -c "$1" </dev/null 2>/dev/null
}

# ql_rx_status <set|clear|fail> [text] — drive the Hammerspoon status capsule
# (hammerspoon/modules/osd/status.lua). rc is hs's, for a caller that must
# know whether a failure was shown; nobody else should wait on it or fail
# with it.
ql_rx_status() {
  local verb="$1" text="${2-}" arg=""
  if [[ -n "$text" ]]; then
    text="${text//\\/\\\\}"
    text="${text//\"/\\\"}"
    arg="\"${text//$'\n'/\\n}\""
  fi
  _ql_rx_hs "require(\"osd.status\").$verb($arg)" >/dev/null
}

# _ql_rx_app_windows — the Rex app's standard windows as JSON:
# [{id, title, tabs: [tab title, …]}]. Rex reports nothing about its app
# windows, so this is the accessibility tree, read by Hammerspoon. A window
# title is "<selected tab> - <session label>"; the tab strip is the group
# described "Tabs", at a depth that varies between windows (empty where
# there is none, e.g. vertical tabs).
_ql_rx_app_windows() {
  _ql_rx_hs '
    local function strip(e, depth)
      if e:attributeValue("AXDescription") == "Tabs" then return e end
      if depth == 0 then return nil end
      for _, c in ipairs(e:attributeValue("AXChildren") or {}) do
        local found = strip(c, depth - 1)
        if found then return found end
      end
    end
    local out = {}
    for _, app in ipairs(hs.application.applicationsForBundleID("com.superlogical.rex")) do
      for _, w in ipairs(app:allWindows()) do
        if w:isStandard() then
          local tabs = {}
          local g = strip(hs.axuielement.windowElement(w), 4)
          for _, b in ipairs(g and g:attributeValue("AXChildren") or {}) do
            if b:attributeValue("AXRole") == "AXRadioButton" then
              tabs[#tabs + 1] = b:attributeValue("AXDescription") or ""
            end
          end
          out[#out + 1] = { id = w:id(), title = w:title(), tabs = tabs }
        end
      end
    end
    return #out > 0 and hs.json.encode(out) or "[]"'
}

# _ql_rx_focus_app_window <id> — raise that app window, across Spaces.
_ql_rx_focus_app_window() {
  [[ "$(_ql_rx_hs "local w = hs.window.get($1) return tostring(w ~= nil and w:focus() ~= nil)")" == true ]]
}

# _ql_rx_remote_main_candidates <label> — the app windows whose title says
# they show a session labelled <label> that is NOT one of ours: one whose
# tab strip is not the window list of any local session of that label. The
# tabs of a local session are its window labels (a default "Window <id>"
# label shows as a generated title, so it matches anything). Windows whose
# tabs cannot be read are left out: no evidence either way.
_ql_rx_remote_main_candidates() {
  local label="$1" sid
  local -a locals=()
  for sid in $(_mux_rx_run --timeout 3s ls --json 2>/dev/null |
    jq -r --arg l "$label" '.sessions[]? | select(.label == $l) | .session_id'); do
    locals+=("$(_mux_rx_view --timeout 3s "$sid" | jq -c '[.windows[]?.label]' 2>/dev/null)")
  done
  _ql_rx_app_windows | jq -r --arg l "$label" --argjson locals "[${(j:,:)locals}]" '
    def same($tabs; $labels): ($tabs | length) == ($labels | length) and
      ([range($tabs | length)] | all(. as $i | $tabs[$i] == $labels[$i] or ($labels[$i] | test("^Window [0-9a-f]{8}$"))));
    .[] | select(.title | endswith(" - " + $l)) | select((.tabs | length) > 0)
    | select(. as $w | $locals | all(. as $s | same($w.tabs; $s) | not)) | .id' 2>/dev/null
}

# _ql_rx_remote_session <ssh-host> <ws-json> — the name of the workspace's
# session on that box: its `rex_session`, else "Main (<ssh-host>)". The name
# carries the host, so each box's session can be told apart by the window
# title alone.
_ql_rx_remote_session() {
  local s
  s="$(jq -r '.rex_session // empty' <<<"$2")"
  print -r -- "${s:-Main ($1)}"
}

# ql_rx_focus_remote_main <session> — when an app window already shows the
# remote session of that name (_ql_rx_remote_session), bring it to the front
# and succeed; otherwise fail, having done nothing. Local and fast — no ssh:
# the name is the box's own. Asked twice, a moment apart, so a tab title
# changing between the two reads of one pass cannot pass a local window off
# as remote.
ql_rx_focus_remote_main() {
  local name="$1" a b id
  a="$(_ql_rx_remote_main_candidates "$name")" && [[ -n "$a" ]] || return 1
  sleep 0.3
  b="$(_ql_rx_remote_main_candidates "$name")" || return 1
  for id in "${(@f)a}"; do
    (( ${${(@f)b}[(Ie)$id]} )) && { _ql_rx_focus_app_window "$id"; return; }
  done
  return 1
}

# ql_rx_open_remote_main <ssh-host> [prepare] — show that box's own session,
# the caller's `rsession` on the Rex server there (_ql_rx_remote_session),
# in the app's front window. The app takes
# `session.select` only from the server that holds the session (from ours it
# fails with SessionNotFoundOnServer), so the whole exchange runs on that box
# in ONE ssh — each connection costs ~11s through poppy, against run_script's
# 30s. No forwards: the app's own tunnel holds them, and a second bind would
# fail (or unlink its gpg socket). Those seconds show nothing in the app, so
# the status capsule says it is connecting, then clears or shows the error.
#
# The session is made only when the box has none of that name: under a
# lock, so two launches cannot both make one, and never when the listing
# itself failed. A box's `Main` from before sessions carried the host is
# renamed instead, so its shells carry on.
#
# With [prepare] (a function), the box resolves everything first, then waits:
# prepare runs once it is ready, and only then is the session selected — a
# round trip later, not ~12s later. prepare failing selects nothing.
#
# [prepare] is the new-window path: the box then marks the session as shown
# in a window of its own, which rex-window-close there closes when its last
# shell exits (it cannot see the app's windows). Showing it in the front
# window removes the mark: that window was the user's before.
ql_rx_open_remote_main() {
  local ssh_host="$1" prepare="${2-}" rc=0 host_label msg line="" prepared=1 pid
  local remote='
    rex=~/.local/bin/rex
    apps=$($rex client ls --json | jq -r ".clients[]? | select(.info.kind == \"app\" and .connection_state == \"connected\") | [.client_id, .info.label // \"\"] | join(\" \")")
    case $(printf "%s" "$apps" | grep -c .) in
      0) exit 3 ;;
      1) ;;
      *) exit 4 ;;
    esac
    exec 9>"${XDG_RUNTIME_DIR:-/tmp}/quick-launch-rex-main.lock"
    flock -w 20 9 || exit 6
    sessions=$($rex ls --json) || exit 5
    sid=$(printf "%s" "$sessions" | jq -er --arg l "$2" "[.sessions[]? | select(.label == \$l) | .session_id] | first // \"\"") || exit 5
    if [ -z "$sid" ]; then
      sid=$(printf "%s" "$sessions" | jq -er "[.sessions[]? | select(.label == \"Main\") | .session_id] | first // \"\"") || exit 5
      if [ -n "$sid" ]; then
        $rex session rename "$sid" "$2" >/dev/null || exit 5
      else
        sid=$($rex new "$2" --json | jq -r ".session_id // empty")
      fi
    fi
    [ -n "$sid" ] || exit 5
    exec 9>&-
    if [ "${1-}" = hold ]; then
      echo ready
      read -r go && [ "$go" = go ] || exit 7
    fi
    $rex -C "${apps%% *}" do session.select "session_id=$sid" >/dev/null || exit $?
    marks="${XDG_RUNTIME_DIR:-/tmp}/rex-window-close"
    if [ "${1-}" = hold ]; then
      mkdir -p "$marks" && printf "%s\n" "${apps#* }" >"$marks/$sid" || :
    else
      rm -f "$marks/$sid"
    fi
  '
  host_label="$(_mux_rx_run --timeout 3s hosts --json 2>/dev/null |
    jq -r --arg e "ssh://$ssh_host" '[.hosts[]?.host | select(.endpoints | index($e)) | .label] | first // empty')" || :
  ql_rx_status set "Connecting to ${host_label:-$ssh_host}…" || :
  if [[ -z "$prepare" ]]; then
    ssh -o ClearAllForwardings=yes -o BatchMode=yes "$ssh_host" "set -- show ${(qq)rsession}; $remote" >/dev/null </dev/null || rc=$?
  else
    coproc ssh -o ClearAllForwardings=yes -o BatchMode=yes "$ssh_host" "set -- hold ${(qq)rsession}; $remote"
    pid=$!
    read -r -t 40 -p line || :
    if [[ "$line" == ready ]]; then
      "$prepare" && prepared=0
      if ((prepared == 0)); then print -p go 2>/dev/null || :; else print -p stop 2>/dev/null || :; fi
    fi
    wait $pid || rc=$?
  fi
  if ((rc == 0)); then
    ql_rx_status clear || :
    return 0
  fi
  case $rc in
    3) msg="Rex for Mac is not connected to '$ssh_host' — connect to host '${host_label:-$ssh_host}' in Rex for Mac first" ;;
    4) msg="several Rex apps are connected to '$ssh_host'; not guessing which one to switch" ;;
    5) msg="could not find or create session '$rsession' on '$ssh_host'" ;;
    6) msg="another quick launch is still opening '$rsession' on '$ssh_host'" ;;
    7) msg="the new window was not ready, so '$rsession' on '$ssh_host' was not shown" ;;
    *) msg="opening '$rsession' on '$ssh_host' failed (exit $rc)" ;;
  esac
  echo "quick-launch: $msg" >&2
  ql_rx_status fail "$msg" && return $QL_RX_FAIL_SHOWN
  return 1
}

# ql_rx_open_workspace <ws-json> — switch to the session of that name, or
# create and populate it first. Prints the `@select:` directive either way.
# With `rex_ssh_host`, the workspace is that box's own session instead
# (_ql_rx_remote_session): the app window already showing it is brought
# forward, or it is shown in this one.
ql_rx_open_workspace() {
  local ws="$1" sname sid ssh_host rsession
  sname="$(jq -r '.name // .id' <<<"$ws")"
  ssh_host="$(jq -r '.rex_ssh_host // empty' <<<"$ws")"
  if [[ -n "$ssh_host" ]]; then
    rsession="$(_ql_rx_remote_session "$ssh_host" "$ws")"
    ql_rx_focus_remote_main "$rsession" && return 0
    ql_rx_open_remote_main "$ssh_host"
    return
  fi

  sid="$(ql_rx_session_id "$sname")"
  if [[ -n "$sid" ]]; then
    print -r -- "@select:$sid"
    return 0
  fi

  local out placeholder
  out="$(_mux_rx_run new "$sname" --json 2>/dev/null)" || {
    echo "quick-launch: failed to create session '$sname'" >&2
    return 1
  }
  sid="$(jq -r '.session_id // empty' <<<"$out")"
  placeholder="$(jq -r '.initial_windows[0].window_id // empty' <<<"$out")"
  [[ -n "$sid" ]] || return 1

  ql_rx_workspace_build "$ws" "$sid" "$placeholder"
  print -r -- "@select:$sid"
}

# ql_rx_session_ids — every session id on the server, one per line.
ql_rx_session_ids() {
  _mux_rx_run --timeout 3s ls --json 2>/dev/null | jq -r '.sessions[]?.session_id // empty'
}

# _ql_rx_new_app_window — open a new app window in $client and set the
# caller's `fresh` to the session the app made for it.
_ql_rx_new_app_window() {
  local i
  local -a before now new
  before=("${(@f)$(ql_rx_session_ids)}")
  if ! _mux_rx_run --timeout 5s -C "$client" do client.window.new >/dev/null 2>&1; then
    echo "quick-launch: the Rex app refused a new window (is Remote Control on?)" >&2
    return 1
  fi
  # The session the new window made: the one id that was not there before.
  for i in {1..50}; do
    now=("${(@f)$(ql_rx_session_ids)}")
    new=("${(@)now:|before}")
    fresh="${new[1]-}"
    [[ -n "$fresh" ]] && return 0
    sleep 0.1
  done
  echo "quick-launch: the new Rex window did not report its session" >&2
  return 1
}

# _ql_rx_remote_window_prepare — ql_rx_open_remote_main's prepare for a new
# window: open it, then raise it again (best effort), in case another window
# took the front meanwhile. The caller's `origin` window is raised first: the
# app makes a new window's session on the host the front window shows, and
# during the connect that may have become a remote one. Sets the caller's
# `fresh`.
_ql_rx_remote_window_prepare() {
  local ids='local t = {}
    for _, a in ipairs(hs.application.applicationsForBundleID("com.superlogical.rex")) do
      for _, w in ipairs(a:allWindows()) do t[#t + 1] = w:id() end
    end
    return table.concat(t, "\n")'
  local id="" i
  local -a had now new
  had=("${(@f)$(_ql_rx_hs "$ids")}")
  [[ -n "$origin" ]] && _ql_rx_focus_app_window "$origin" || :
  _ql_rx_new_app_window || return
  for i in {1..30}; do
    now=("${(@f)$(_ql_rx_hs "$ids")}")
    new=("${(@)now:|had}")
    id="${new[1]-}"
    [[ -n "$id" ]] && break
    sleep 0.1
  done
  [[ -n "$id" ]] && _ql_rx_focus_app_window "$id" || :
}

# ql_rx_open_workspace_window <ws-json> — the workspace in a NEW app window
# of the client $REX_CLIENT (the app the picker ran in). Run detached by the
# ql_workspace_window action, after its palette has closed.
#
# `client.window.new` takes no session: the app makes a fresh session for
# the new window and shows it there. So a workspace that is not open yet is
# BUILT INTO that session (renamed after it, its first window the
# placeholder, as `rex new` would have made it). One that is open is
# selected in the new window instead, and the fresh session is closed: a
# window whose session is killed falls back to another, but this one
# already shows the workspace. Needs Remote Control on in the app, as every
# `rex -C … do` does.
#
# With `rex_ssh_host`, an app window already showing that box's session
# (_ql_rx_remote_session) is brought forward instead, and no window is
# opened. Otherwise it is selected into the new window from that box's
# server. Its
# `session.select` names no app window (its window_id is a tab of the
# session) and lands in the app's front window, so the window is opened only
# once the box is ready to select, and raised again just before it does.
ql_rx_open_workspace_window() {
  local ws="$1" client="${REX_CLIENT:-}" sname sid fresh="" placeholder ssh_host rsession
  if [[ -z "$client" ]]; then
    echo "quick-launch: no Rex app to open a window in (REX_CLIENT is unset)" >&2
    return 1
  fi
  sname="$(jq -r '.name // .id' <<<"$ws")"
  ssh_host="$(jq -r '.rex_ssh_host // empty' <<<"$ws")"

  if [[ -n "$ssh_host" ]]; then
    rsession="$(_ql_rx_remote_session "$ssh_host" "$ws")"
    ql_rx_focus_remote_main "$rsession" && return 0
    local origin
    origin="$(_ql_rx_hs 'local w = hs.window.focusedWindow() return w and w:id() or ""')" || origin=""
    # On failure a window that was opened keeps its fresh session: an
    # ordinary new window.
    ql_rx_open_remote_main "$ssh_host" _ql_rx_remote_window_prepare || return
    # Only while it is still the bare shell the window came with.
    [[ -n "$fresh" && "$(_mux_rx_view "$fresh" | jq '[.windows[]?.layers[]?.blocks[]?] | length' 2>/dev/null)" == 1 ]] &&
      _mux_rx_run --timeout 5s kill "$fresh" >/dev/null 2>&1
    return 0
  fi

  sid="$(ql_rx_session_id "$sname")"
  _ql_rx_new_app_window || return

  if [[ -n "$sid" ]]; then
    _mux_rx_run --timeout 5s -C "$client" do session.select "session_id=$sid" >/dev/null 2>&1 || {
      echo "quick-launch: could not show '$sname' in the new window" >&2
      return 1
    }
    _mux_rx_run --timeout 5s kill "$fresh" >/dev/null 2>&1
    return 0
  fi

  _mux_rx_run --timeout 5s session rename "$fresh" "$sname" >/dev/null 2>&1 || {
    echo "quick-launch: could not name the new window's session '$sname'" >&2
    return 1
  }
  placeholder="$(_mux_rx_view "$fresh" | jq -r '.windows[0].window_id // empty' 2>/dev/null)"
  ql_rx_workspace_build "$ws" "$fresh" "$placeholder"
  # The app does not follow the server's active tab: the window would stay
  # on the last tab built. Show the first one, as the build intends.
  local first
  first="$(_mux_rx_view "$fresh" | jq -r '.windows[0].window_id // empty' 2>/dev/null)"
  [[ -n "$first" ]] &&
    _mux_rx_run --timeout 5s -C "$client" do session.select "session_id=$fresh" "window_id=$first" >/dev/null 2>&1
  return 0
}

# ql_rx_focus_later <block> [seconds] — focus a block after a short wait.
# Run DETACHED by the Lua picker action: by the time it fires the palette has
# finished closing, and a focus change made then is one the app follows.
ql_rx_focus_later() {
  local block="$1" delay="${2:-0.3}"
  [[ -n "$block" && -n "${REX_SESSION:-}" ]] || return 1
  sleep "$delay"
  _mux_rx_run focus -s "$REX_SESSION" "$block" >/dev/null 2>&1
}

ql_rx_dispatch_el() {
  local kind="$1" el="$2"
  case "$kind" in
    pane) ql_rx_open_pane "$el" ;;
    tab) ql_rx_open_tab "$el" ;;
    workspace) ql_rx_open_workspace "$el" ;;
    *) return 2 ;;
  esac
}
