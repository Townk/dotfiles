#!/usr/bin/env zsh
# mux/rex.zsh — the Rex backend of the mux::* shim.
#
# Off-PATH internal library, SOURCED by mux-bootstrap.zsh beside mux/tmux.zsh.
# Like it this only ever shells out — here to the `rex`
# CLI — so it stays cheap enough to load from a shell startup path.
#
# Rex is a terminal AND a multiplexer, so the vocabulary shifts: a tmux
# WINDOW (our "tab") is a Rex window, a tmux PANE is a Rex BLOCK, and a tmux
# popup is a floating LAYER. Every pane Rex starts carries $REX_SESSION and
# $REX_BLOCK, which is how these functions know where "here" is; $REX_SERVER
# (also set in every pane) is read by the CLI itself.
#
# One `_mux_rx_*` per `_mux_tx_*`, in the same order as mux/tmux.zsh, so a
# diff of the two files shows what Rex does not answer yet. A verb Rex cannot
# answer returns 1 rather than guessing — the callers that can degrade test
# mux::available and take their own inline path.
#
# NOT here on purpose: the mode stack (Rex modes nest natively), and the
# autostart exec verbs — nothing launches INTO Rex from a shell.
#
# Lessons that cost a spike (docs/mux-parity.md has the full table):
#   * a unix socket path is capped near 104 bytes — a scratch server's socket
#     cannot live in a deep temp directory;
#   * `rex wait` on a block that closed before the wait attached returns 1,
#     so nothing here infers a command's status from it;
#   * a Lua `rex.session.*` call is scoped to the session the script is
#     attached to — hence the explicit `-s` on every call below;
#   * panes inherit the SERVER's birth environment, not the client's.

# _mux_rx_bin — absolute path to rex, or non-zero. $MUX_REX_BIN is the test
# seam (mirrors $MUX_TMUX_BIN); $REX_BIN_DIR is exported by Rex into every
# pane and is the one location guaranteed to match the running server.
_mux_rx_bin() {
  if [[ -n "${MUX_REX_BIN:-}" ]]; then
    print -r -- "$MUX_REX_BIN"
    return 0
  fi
  local c
  c="$(command -v rex 2>/dev/null)" && [[ -n "$c" ]] && { print -r -- "$c"; return 0; }
  # The Mac app ships the CLI inside its server bundle and only puts it on
  # PATH in the panes it starts — a script run by `rex.exec`, a launchd job
  # or a chezmoi hook finds it at this path or not at all. The path is
  # `rexAppCli` in .chezmoidata/mux.yaml for the files that are templates;
  # this one is not, and tests/mux_rex_helpers_spec.sh pins the two together.
  local app="$HOME/Library/Application Support/com.superlogical.rex/RexServer/Versions/Current/Rex Server.app/Contents/MacOS/rex"
  for c in "${REX_BIN_DIR:+$REX_BIN_DIR/rex}" "$app" /opt/homebrew/bin/rex \
           /usr/local/bin/rex "$HOME/.local/bin/rex"; do
    [[ -n "$c" && -x "$c" ]] && { print -r -- "$c"; return 0; }
  done
  return 1
}

# _mux_rx_run [--timeout D] <args...> — THE way zsh code calls rex. Two
# things hold for every call made through it:
#   * it can never START a server (--autostart=false). A query from a shell
#     with a stale $REX_SERVER must fail, not quietly spawn a second, empty
#     server and answer for that one.
#   * it waits at most D (`3s`, rex's own --timeout) when the caller says
#     so. A call made where nobody can press Ctrl+C — a key binding, a hook,
#     gpg-agent, a polling loop — names one; an interactive verb may not.
# The timeout is spelled FIRST so it is this function's, not an argument of
# the rex subcommand.
_mux_rx_run() {
  local bin
  local -a pre=(--autostart=false)
  if [[ "${1:-}" == --timeout ]] && (( $# >= 2 )); then
    pre+=(--timeout "$2")
    shift 2
  fi
  bin="$(_mux_rx_bin)" || return 1
  "$bin" "${pre[@]}" "$@"
}

_mux_rx_available() {
  [[ -n "${REX_SESSION:-}" || "${MUX_BACKEND:-}" == rex ]] || return 1
  _mux_rx_bin >/dev/null 2>&1
}

# _mux_rx_session — the session these verbs act on: ours. Fails outside a
# Rex pane, where there is no "current" session to mean.
_mux_rx_session() {
  [[ -n "${REX_SESSION:-}" ]] || return 1
  print -r -- "$REX_SESSION"
}

# _mux_rx_view [--timeout D] [session] — the session's full layout as JSON
# (windows → layers → blocks). The one read every tab/pane question below is
# answered from, so each verb costs exactly one round trip.
_mux_rx_view() {
  local -a t=()
  if [[ "${1:-}" == --timeout ]] && (( $# >= 2 )); then
    t=(--timeout "$2")
    shift 2
  fi
  local s="${1:-}"
  [[ -n "$s" ]] || s="$(_mux_rx_session)" || return 1
  _mux_rx_run "${t[@]}" api call -s "$s" session.view 2>/dev/null
}

# --- readers of the view ----------------------------------------------------
# The questions scripts ask of `session.view`, named once. Each takes the
# session last (default: ours) and, after it, optionally the view JSON itself
# — for a caller that already holds it, or that fetched it under its own
# timeout (`… "$s" "$(_mux_rx_view --timeout 3s "$s")"`). A view that was
# passed is used even when it is empty: a failed fetch is not asked again.

# _mux_rx_view_jq <filter> <value> [session [view-json]] — run <filter> over
# the view with $v bound to <value>.
_mux_rx_view_jq() {
  local filter="$1" v="$2"
  shift 2
  if (( $# >= 2 )); then print -r -- "$2"; else _mux_rx_view "${1:-}"; fi |
    jq -r --arg v "$v" "$filter" 2>/dev/null
}

# _mux_rx_window_by_label <label> [session [view]] — the id of every window
# with that label, in tab order. The caller takes the first or all of them.
_mux_rx_window_by_label() {
  _mux_rx_view_jq '.windows[]? | select(.label == $v) | .window_id' "$@"
}

# _mux_rx_window_of <block> [session [view]] — the id of the window a block
# sits in, in whatever layer.
_mux_rx_window_of() {
  _mux_rx_view_jq '
    [.windows[]? | select([.layers[]?.blocks[]?.block_id] | index($v)) | .window_id] | first // empty' "$@"
}

# _mux_rx_float_of <block> [session [view]] — the floating layer holding the
# block, as "<layer id> <x> <y> <w> <h>" (bounds are fractions of the
# window). Nothing for a tiled block: that is also the test for "is this
# block a float".
_mux_rx_float_of() {
  _mux_rx_view_jq '
    .windows[]?.layers[]? | select(.kind != "tiled") | select([.blocks[]?.block_id] | index($v))
    | "\(.layer_id) \(.bounds[0]) \(.bounds[1]) \(.bounds[2]) \(.bounds[3])"' "$@"
}

# _mux_rx_floats_by_label <label> [session [view]] — the id of every block of
# that label sitting in a floating layer.
_mux_rx_floats_by_label() {
  _mux_rx_view_jq '
    .windows[]?.layers[]? | select(.kind != "tiled") | .blocks[]?
    | select(.label == $v) | .block_id' "$@"
}

# _mux_rx_focused_block [session [view]] — the focused block of the session's
# ACTIVE window: what tmux means by "the active pane of the active window".
_mux_rx_focused_block() {
  _mux_rx_view_jq '
    .active_window_id as $a | .windows[]? | select(.window_id == $a) | .focused_block_id // empty' "" "$@"
}

# _mux_rx_session_id <label> — the id of the session with that exact label,
# empty when there is none. From `ls`, not the view: a view needs a session.
_mux_rx_session_id() {
  _mux_rx_run ls --json 2>/dev/null |
    jq -r --arg l "$1" '[.sessions[]? | select(.label == $l) | .session_id] | first // empty'
}

# _mux_rx_app_clients [--local] [--session SID] [--label] — the Rex APPS the
# server is talking to right now, one "<client id> <session id>" per line
# (with --label, then the app's own label: its machine's name, which a
# reconnect keeps while the client id changes). Only a
# CONNECTED app counts: the CLI's own short-lived connections are clients
# too, and an app that lost its connection stays listed for a while. The
# session is the one asked for (apps not showing it are left out), otherwise
# the first one the app shows — `rex do` needs a session to act in — and an
# app showing none is left out. --local keeps the apps on this machine's
# socket: an iPad on the tailnet has its own screen and its own settings.
# Carries a timeout and needs no $REX_SESSION, so it also serves a caller
# with no pane of its own (the bridge daemon).
_mux_rx_app_clients() {
  local here=false sid="" lab=false
  while (($#)); do
    case "$1" in
      --local) here=true; shift ;;
      --session) sid="${2-}"; (( $# >= 2 )) && shift 2 || shift ;;
      --label) lab=true; shift ;;
      *) shift ;;
    esac
  done
  _mux_rx_run --timeout 3s client ls --json 2>/dev/null |
    jq -r --arg s "$sid" --argjson here "$here" --argjson lab "$lab" '
      (.clients? // .)[]?
      | select(.info.kind? == "app" and .connection_state? == "connected")
      | select(($here | not) or .principal.transport? == "unix")
      | (.session_ids // []) as $ids
      | (if $lab then " \(.info.label // "")" else "" end) as $l
      | if $s != "" then select($ids | index($s)) | "\(.client_id) \($s)\($l)"
        else select(($ids | length) > 0) | "\(.client_id) \($ids[0])\($l)" end' 2>/dev/null
}

# _mux_rx_block_call <block> <method> — a terminal block method (process,
# size) as JSON.
_mux_rx_block_call() {
  local s
  s="$(_mux_rx_session)" || return 1
  _mux_rx_run block call -s "$s" -b "$1" "$2" 2>/dev/null
}

# --- session / screen -------------------------------------------------------

# With no pid: the LABEL of the session we are in (labels are what the user
# sees and what every other session verb takes). With a client pid: the Rex
# app is one process attached to many sessions, so "the session of pid N" has
# no single answer — non-zero, and the caller keeps its own fallback.
_mux_rx_resolve_session() {
  [[ -z "${1:-}" ]] || return 1
  local s
  s="$(_mux_rx_session)" || return 1
  _mux_rx_run ls --json 2>/dev/null |
    jq -r --arg s "$s" '.sessions[]? | select(.session_id == $s) | .label // empty'
}

_mux_rx_list_sessions() {
  _mux_rx_run ls --json 2>/dev/null | jq -r '.sessions[]? | .label // empty'
}

_mux_rx_kill_session() {
  _mux_rx_run kill "$1" >/dev/null 2>&1
}

# _mux_rx_rename_session <new> [target] — target defaults to OUR session, by
# id, so a label that happens to match another session cannot redirect it.
_mux_rx_rename_session() {
  local new_name="$1" target="${2:-}"
  [[ -n "$target" ]] || target="$(_mux_rx_session)" || return 1
  _mux_rx_run session rename "$target" "$new_name" >/dev/null 2>&1
}

# _mux_rx_attached_sessions [--flat] — the labels of the sessions some Rex APP
# currently shows, one per line. Only a CONNECTED app counts: the CLI's own
# short-lived connections are clients too, and an app that lost its
# connection stays listed for a while. Both calls carry a timeout and neither
# needs $REX_SESSION, because this also runs under gpg-agent (mux/pinentry.zsh).
# Not built on _mux_rx_app_clients: that names ONE session per app, and this
# wants every session of every app.
# --flat is for a caller that puts the label in a `|`-separated line: `|`, tab
# and newline become spaces.
_mux_rx_attached_sessions() {
  local flat=false sessions clients
  [[ "${1:-}" == --flat ]] && flat=true
  sessions="$(_mux_rx_run --timeout 3s ls --json 2>/dev/null)" || return 1
  clients="$(_mux_rx_run --timeout 3s client ls --json 2>/dev/null)" || return 1
  jq -rn --argjson s "$sessions" --argjson c "$clients" --argjson flat "$flat" '
    [ ($c.clients // $c)[]?
      | select(.info.kind? == "app" and .connection_state? == "connected")
      | .session_ids[]? ] as $ids
    | $s.sessions[]? | select(.session_id as $i | $ids | index($i))
    | if $flat then (.label // "" | gsub("[|\\t\\n]"; " ")) else (.label // empty) end' 2>/dev/null
}

# The WezTerm-pane ↔ session join has no meaning here: Rex is its own
# terminal, so there is no outer pane to map. Empty and successful, which is
# what the join's callers already treat as "nothing to map".
_mux_rx_client_sessions() { return 0; }

# _mux_rx_dump_screen <full> — `rex capture` always returns screen PLUS
# scrollback, so the viewport default is cut from its tail using the block's
# own row count.
_mux_rx_dump_screen() {
  local s rows
  s="$(_mux_rx_session)" || return 1
  [[ -n "${REX_BLOCK:-}" ]] || return 1
  if [[ "${1:-0}" == 1 ]]; then
    _mux_rx_run capture -s "$s" -b "$REX_BLOCK" 2>/dev/null
    return
  fi
  rows="$(_mux_rx_block_call "$REX_BLOCK" size | jq -r '.rows // empty' 2>/dev/null)"
  [[ "$rows" == <-> ]] || rows=0
  if (( rows > 0 )); then
    _mux_rx_run capture -s "$s" -b "$REX_BLOCK" 2>/dev/null | tail -n "$rows"
  else
    _mux_rx_run capture -s "$s" -b "$REX_BLOCK" 2>/dev/null
  fi
}

# --- panes / tabs / info ----------------------------------------------------

# _mux_rx_split <dir> <size> <name> <close> <cwd> -- <cmd...>
# Prints the new block id. --size is honoured only as a PERCENTAGE (`30%`):
# Rex splits by ratio: a size is honoured as a percentage (the NEW pane's
# share) and a cell count is dropped rather than guessed — it has no ratio
# without knowing the anchor's size. A caller that knows it converts.
# <close> is accepted and ignored, as on tmux: a block closes with its command.
_mux_rx_split() {
  local dir="$1" size="$2" name="$3" close="$4" cwd="$5"
  shift 5
  [[ "${1-}" == "--" ]] && shift

  local s
  s="$(_mux_rx_session)" || return 1
  local -a flags=(-s "$s")
  [[ -n "${REX_BLOCK:-}" ]] && flags+=(-b "$REX_BLOCK")
  case "$dir" in
    left)  flags+=(--split=left) ;;
    down)  flags+=(--split=below) ;;
    up)    flags+=(--split=above) ;;
    *)     flags+=(--split=right) ;;
  esac
  [[ "$size" == <->% ]] && flags+=(--ratio "${size%\%}")
  [[ -n "$cwd" ]] && flags+=(-c "$cwd")
  [[ -n "$name" ]] && flags+=(--label "$name")

  local out
  if (($#)); then
    out="$(_mux_rx_run run "${flags[@]}" --json -- "$@" 2>/dev/null)" || return 1
  else
    out="$(_mux_rx_run split "${flags[@]}" --json 2>/dev/null)" || return 1
  fi
  print -r -- "$out" | jq -r '[.. | .block_id? // empty, (.block_ids? // [])[]] | first // empty'
}

# _mux_rx_window_cells [view-json] — "<cols> <rows>" of the session's ACTIVE
# window, which is where a layer opens. Rex reports cells per block and
# layout as fractions of the window, so the window is a tiled pane's cells
# divided by its share. Used to turn the shim's cell-based popup/float
# geometry into the fractions Rex wants.
#
# The pane measured is ours when it is tiled in the active window, otherwise
# any tiled pane there: a caller in a background tab may never have been laid
# out (it still reports the 80x24 it was born with), and a float's rect is a
# share of its own layer. Our own pane, wherever it is, is the last resort.
_mux_rx_window_cells() {
  [[ -n "${REX_BLOCK:-}" ]] || return 1
  local view="${1:-}" ref rect size
  [[ -n "$view" ]] || view="$(_mux_rx_view)" || return 1
  ref="$(print -r -- "$view" | jq -r --arg b "$REX_BLOCK" '
    def panes: [.. | objects | select(.block_id? and (.rect? | type) == "array")];
    .active_window_id as $aw
    | ([.windows[]? | select(.window_id == $aw) | .layers[]? | select(.kind == "tiled")] | panes) as $active
    | ([$active[] | select(.block_id == $b)] | first)
      // ($active | first)
      // ([panes[] | select(.block_id == $b)] | first)
    | if . then "\(.block_id) \(.rect[2]) \(.rect[3])" else empty end' 2>/dev/null)"
  [[ -n "$ref" ]] || return 1
  rect="${ref#* }"
  size="$(_mux_rx_block_call "${ref%% *}" size | jq -r '"\(.columns) \(.rows)"' 2>/dev/null)"
  [[ -n "$rect" && -n "$size" ]] || return 1
  local -a r=(${=rect}) z=(${=size})
  [[ "${z[1]}" == <-> && "${z[2]}" == <-> ]] || return 1
  awk -v c="${z[1]}" -v l="${z[2]}" -v w="${r[1]}" -v h="${r[2]}" 'BEGIN {
    if (w <= 0 || h <= 0) exit 1
    printf "%d %d\n", int(c / w + 0.5), int(l / h + 0.5)
  }'
}

# _mux_rx_fraction <size> <window-cells> — one popup dimension as a fraction
# of the window: `80%` → 0.8, a bare cell count → cells/window. Clamped to
# (0, 1]: a layer must fit inside its window or Rex refuses it.
_mux_rx_fraction() {
  local v="$1" total="${2:-0}"
  awk -v v="${v%\%}" -v pct="$([[ "$v" == *% ]] && print 1 || print 0)" -v t="$total" 'BEGIN {
    if (v !~ /^[0-9]+$/) { print "0.8"; exit }
    f = pct ? v / 100 : (t > 0 ? v / t : 0.8)
    if (f > 1) f = 1
    if (f <= 0) f = 0.8
    printf "%.4f\n", f
  }'
}

# --- layer geometry model -----------------------------------------------------
# A layer's size is a fraction of its window, and Rex reports no pixels. But
# the smallest height that holds N rows is linear in N — N rows of r each,
# plus c for the inset Rex frames a layer's grid with — and the same goes for
# columns. rex-modal's searches find those smallest sizes; each one found is
# recorded here as a point, per window size (its cells, "<cols>x<rows>") and
# axis ("r" rows / "c" columns). Two points of different N give r and c, and
# from then on any size in that window is computed in one step: a layer opens
# at its final size and a re-fit lands exactly, with no search — which, Rex
# animating every resize, showed as the layer "dancing" before it drew.
# File: $XDG_CACHE_HOME/mux/rex-geom, lines "<window> <axis> <n> <fraction>".

# _mux_rx_geom_file — where the points live ($MUX_REX_GEOM_FILE: tests).
_mux_rx_geom_file() { print -r -- "${MUX_REX_GEOM_FILE:-${XDG_CACHE_HOME:-$HOME/.cache}/mux/rex-geom}"; }

# _mux_rx_geom_key [view] — the window's size in cells, "<cols>x<rows>".
_mux_rx_geom_key() {
  local cells
  cells="$(_mux_rx_window_cells "${1:-}" 2>/dev/null)" || return 1
  [[ "$cells" == <->" "<-> ]] || return 1
  print -r -- "${cells%% *}x${cells##* }"
}

# _mux_rx_geom_add <window> <axis> <n> <fraction> — record that <fraction>
# is the smallest size holding <n> cells on <axis> (replacing an older point
# for the same n; at most 6 per window and axis are kept).
_mux_rx_geom_add() {
  [[ -n "$1" && "$2" == [rc] && "$3" == <-> && "$4" == <->.<-> ]] || return 1
  local f="$(_mux_rx_geom_file)"
  mkdir -p "${f:h}" 2>/dev/null
  [[ -e "$f" ]] || : >"$f" 2>/dev/null || return 1
  awk -v k="$1" -v a="$2" -v n="$3" -v v="$4" '
    !($1 == k && $2 == a && $3 == n) { line[++m] = $0; if ($1 == k && $2 == a) mine[m] = 1 }
    END {
      kept = 0
      for (i = m; i >= 1; i--) if (mine[i] && ++kept > 5) drop[i] = 1
      for (i = 1; i <= m; i++) if (!drop[i]) print line[i]
      printf "%s %s %d %.5f\n", k, a, n, v
    }' "$f" 2>/dev/null >"$f.$$" && mv -f "$f.$$" "$f" 2>/dev/null
}

# _mux_rx_geom_size <window> <axis> <n> [extra] — the fraction that holds <n>
# cells plus <extra> of a cell (default 0.06: just past the edge of the
# n-th, so a rounding error cannot lose it; a dialog's bottom band adds 0.5
# more). Fails without two points of different n for that window and axis.
# The two furthest apart give r and c: the widest spread, the least error.
_mux_rx_geom_size() {
  [[ -n "$1" && "$2" == [rc] && "$3" == <-> ]] || return 1
  awk -v k="$1" -v a="$2" -v n="$3" -v x="${4:-0.06}" '
    $1 == k && $2 == a { if (!seen || $3 < lo) { lo = $3; flo = $4 } if (!seen || $3 > hi) { hi = $3; fhi = $4 } seen = 1 }
    END {
      if (!seen || hi == lo) exit 1
      r = (fhi - flo) / (hi - lo); c = flo - lo * r
      v = n * r + c + x * r
      if (r <= 0 || v <= 0 || v > 1) exit 1
      printf "%.5f\n", v
    }' "$(_mux_rx_geom_file)" 2>/dev/null
}

# _mux_rx_layer <w> <h> <title> <cwd> <session> -- <cmd...> — a centered
# floating layer running <cmd> (or a shell). Prints the new block id.
# $_MUX_RX_LAYER_BAND (a fraction of a row) is added under the last row
# when the height comes from the geometry model (rex-modal's snap_band).
# $_MUX_RX_LAYER_INTERACTIVE=1 runs <cmd> through an INTERACTIVE shell (the
# block option behind `rex run --interactive`), for a caller whose command
# expects what ~/.zshrc sets up. $_MUX_RX_LAYER_FOCUS=0 creates the layer
# without giving it focus (default: focused), for a caller that moves the
# focus itself.
_mux_rx_layer() {
  local w="$1" h="$2" title="$3" cwd="$4" session="$5"
  shift 5
  [[ "${1-}" == "--" ]] && shift

  [[ -n "$session" ]] || session="$(_mux_rx_session)" || return 1
  local cells="" cw=0 ch=0
  if [[ "$w" != *% || "$h" != *% ]]; then
    cells="$(_mux_rx_window_cells 2>/dev/null)" && { cw="${cells%% *}"; ch="${cells##* }"; }
  fi
  local fw fh gk=""
  # A size in cells is computed from the window's geometry model when it
  # has one (exact, see above), else estimated from its cells.
  [[ -n "$cells" ]] && gk="${cw}x${ch}"
  [[ "$w" == <-> && -n "$gk" ]] && fw="$(_mux_rx_geom_size "$gk" c "$w")"
  [[ "$h" == <-> && -n "$gk" ]] && fh="$(_mux_rx_geom_size "$gk" r "$h" $(( 0.06 + ${_MUX_RX_LAYER_BAND:-0} )))"
  [[ -n "$fw" ]] || fw="$(_mux_rx_fraction "$w" "$cw")"
  [[ -n "$fh" ]] || fh="$(_mux_rx_fraction "$h" "$ch")"

  local req
  req="$(jq -cn --arg fw "$fw" --arg fh "$fh" --arg title "$title" --arg cwd "$cwd" \
    --arg inter "${_MUX_RX_LAYER_INTERACTIVE:-0}" --arg focus "${_MUX_RX_LAYER_FOCUS:-1}" \
    '$ARGS.positional as $cmd
     | ($fw | tonumber) as $w | ($fh | tonumber) as $h
     | { bounds: [((1 - $w) / 2), ((1 - $h) / 2), $w, $h],
         focus: ($focus != "0"),
         layout: { block: (
           { flavor: "com.superlogical.terminal.shell",
             options: ( {}
               + (if ($cmd | length) > 0 then { command: $cmd } else {} end)
               + (if ($cmd | length) > 0 and $inter == "1" then { interactive: true } else {} end)
               + (if $cwd != "" then { cwd: $cwd } else {} end) ) }
           + (if $title != "" then { label: $title } else {} end) ) } }' \
    --args -- "$@")" || return 1
  print -r -- "$req" | _mux_rx_run api call -s "$session" session.new_layer - 2>/dev/null |
    jq -r '.block_ids[0] // empty'
}

# _mux_rx_popup <w> <h> <title> <cwd> <session> -- <cmd...>
# Fire-and-forget, as on tmux (whose popup is launched with `run-shell -b`):
# the caller does not get the command's status. Callers that need one carry
# it through a file themselves — `rex wait` cannot be trusted for it.
_mux_rx_popup() {
  _mux_rx_layer "$@" >/dev/null
}

# --- widget floats ----------------------------------------------------------
# The Rex twins of _mux_tx_pick_float / _mux_tx_float (same argv, same
# contract): the widget runs in a floating layer whose command is rex-modal,
# and the answer comes back through a capture FIFO.
#
# What differs from tmux is how a float ENDS without answering. A tmux popup
# is a process this shell waits on. A Rex layer is a real pane created by an
# API call that returns at once, and it can be closed by hand — its command is
# then killed before it ever opens the FIFO, and a bare `cat "$fifo"` would
# block forever. So the reader runs in the background, and this shell keeps a
# write end of the FIFO that it lets go of once the layer's block is gone:
# the reader then ends by itself, with the answer or with nothing.

# _mux_rx_modal_layer [--cwd DIR] [--env NAME=VALUE]… <w> <h> <title> --
#   <rex-modal args and target…> — THE way a layer running rex-modal is
# opened (the floats below, mux-modal, rex-picker): over OUR block, in OUR
# directory (a layer's command otherwise starts in the server's, and a
# picker's preview of a relative path misses). Prints the layer's block id;
# empty on failure.
#   --cwd DIR   another directory, for a caller whose own is not the pane's
#               (a key action runs from the server's). Empty: the server's.
#   --env N=V   a variable for the target; repeatable.
# $MUX_REX_MODAL replaces rex-modal's path (tests).
_mux_rx_modal_path() {
  print -r -- "${MUX_REX_MODAL:-$HOME/.config/mux/scripts/rex-modal}"
}

_mux_rx_modal_layer() {
  local cwd="$PWD"
  local -a vars=()
  while (($#)); do
    case "$1" in
      --cwd) cwd="${2-}"; shift 2 ;;
      --env) vars+=("${2-}"); shift 2 ;;
      *) break ;;
    esac
  done
  local w="$1" h="$2" title="$3"
  shift 3
  [[ "${1-}" == "--" ]] && shift
  local modal="$(_mux_rx_modal_path)"
  # A height in cells is a promise to the target: it drew, or will draw, for
  # exactly that many rows. rex-modal makes the layer keep it (a fraction of
  # the window can land a row either side).
  [[ "$h" == <-> ]] && vars=("MUX_REX_MODAL_ROWS=$h" "${vars[@]}")
  # No COLORTERM here: the server gives a layer's command truecolor itself
  # (pinned in tests/mux_rex_spec.sh), so `env` is only for the variables
  # above, and absent without any.
  local -a pre=()
  (( ${#vars} )) && pre=(env "${vars[@]}")
  _mux_rx_layer "$w" "$h" "$title" "$cwd" "" -- \
    "${pre[@]}" "$modal" --origin "${REX_BLOCK:-}" "$@"
}

# _mux_rx_close_block <block> — close a layer we opened; quiet either way.
_mux_rx_close_block() {
  [[ -n "${1:-}" ]] || return 0
  _mux_rx_run --timeout 3s block close -s "$1" "$1" >/dev/null 2>&1
  return 0
}

# The floats below share one way of being interrupted. An INT/TERM handler
# cannot return from the function it interrupts, so it only closes the layer
# (and notes that it ran, for a signal that lands before the layer exists);
# the wait then sees the layer gone and the function leaves by its usual
# path, temp files removed, with 130. Without it the float outlived its
# caller, and answering that orphan found nobody listening.

# A HANGUP (the pane that asked for the float was closed) takes the same
# path, so the float and the temps go too — and then the shell dies of the
# hangup after all (_mux_rx_rehup), as it would have with no float open:
# nothing after the float may run in a shell whose terminal is gone.

# _mux_rx_rehup — after the cleanup: die of the hangup that was caught.
# READS the caller's: hupped. A no-op when there was none.
_mux_rx_rehup() {
  (( ${hupped:-0} )) || return 0
  zmodload zsh/system 2>/dev/null
  trap - HUP
  # sysparams[pid], not $$: inside `$(…)` this is a subshell, and $$ names
  # its parent.
  kill -HUP "${sysparams[pid]:-$$}"
}

# _mux_rx_block_gone <block> — ONE probe, three answers:
#   0  gone: `block inspect` exits 3 for a block the server no longer knows,
#      and 4 when no server is running, which takes every block with it;
#   1  alive: the server answered for it;
#   2  unknown: any other failure (a timeout, a hiccup) is not proof.
# What "unknown" means is the caller's to decide — and they decide
# differently, which is why this returns it instead of rounding it.
_mux_rx_block_gone() {
  local rc=0
  _mux_rx_run --timeout 3s block inspect -s "$1" "$1" >/dev/null 2>&1 || rc=$?
  case "$rc" in
    3 | 4) return 0 ;;
    0) return 1 ;;
    *) return 2 ;;
  esac
}

# _mux_rx_wait_block_gone <block> [misses] [pid] — poll (every 0.2 s) until
# the block is gone. The wait is BOUNDED whatever the server says: a run of
# <misses> "unknown" answers in a row (default $_MUX_RX_AWAIT_MISSES, else 25
# polls, about 5 s) ends it too, as gone. An "alive" answer resets the count:
# a float that is simply taking its time is never abandoned.
# With <pid>, the wait is only worth it while that process lives: returns 1
# as soon as it has exited, 0 otherwise.
_mux_rx_wait_block_gone() {
  local block="$1" limit="${2:-${_MUX_RX_AWAIT_MISSES:-25}}" pid="${3:-}"
  local -i misses=0 rc
  while [[ -z "$pid" ]] || kill -0 "$pid" 2>/dev/null; do
    rc=0
    _mux_rx_block_gone "$block" || rc=$?
    case "$rc" in
      0) return 0 ;;
      1) misses=0 ;;
      *) (( misses += 1 )) ;;
    esac
    (( misses >= limit )) && return 0
    sleep 0.2
  done
  return 1
}

# _mux_rx_await_modal <layer block> <reader pid> — wait until the layer is
# gone (_mux_rx_wait_block_gone, bounded by $_MUX_RX_AWAIT_MISSES), then let
# the reader finish and join it.
#
# The caller holds a write end of the capture FIFO ($capture_wfd, from
# _mux_rx_capture_open), so the reader cannot see end of file before this
# releases it. That is what makes the end deterministic: with the layer gone
# nobody new will write, so releasing our end gives the reader its end of file
# after whatever the modal wrote - all of it, even when the last bytes arrive
# after the layer is seen gone - or at once when it wrote nothing. No grace
# period and no kill: the reader always ends by itself. (It used to be given
# 0.3 s after the layer went and then killed, which could cut an answer short
# on a slow machine and left a blocked reader to be killed otherwise.)
# READS and clears the caller's: capture_wfd.
_mux_rx_await_modal() {
  local reader="$2"
  _mux_rx_wait_block_gone "$1" "${_MUX_RX_AWAIT_MISSES:-25}" "$reader" || :
  _mux_rx_capture_release
  # A trapped signal interrupts `wait` with the reader still alive; the trap
  # has closed the layer, so the end of file is on its way: wait again.
  while kill -0 "$reader" 2>/dev/null; do
    wait "$reader" 2>/dev/null
  done
  return 0
}

# --- capturing a float's answer ---------------------------------------------
# The scaffold both floats below stand on. They run inside `$(…)`, where an
# EXIT trap fires too late, so every return path removes the temps itself —
# through one of the two helpers that end a capture. zsh scopes dynamically:
# the helpers read and set variables their CALLER declared `local`, named on
# each. The caller keeps `setopt localoptions localtraps` and the INT/TERM
# trap (a trap set in a helper would end with the helper), and sets both
# BEFORE opening the capture, so no signal can leave a reader behind.

# _mux_rx_capture_open <prefix> — the FIFO the modal answers on, the file the
# answer lands in, and the background reader between them: the reader exists
# before any writer can. Temps are named <prefix>-fifo.* / <prefix>-out.*.
# We keep an end of the FIFO open ourselves (read-write, so the open cannot
# block), until _mux_rx_await_modal or _mux_rx_capture_abort releases it:
# the reader's own open returns at once, and its end of file is ours to give.
# The reader must not inherit that end, or it would wait on itself.
# SETS the caller's: fifo, out, reader_pid, capture_wfd. Non-zero, nothing
# left behind, when either temp cannot be made.
_mux_rx_capture_open() {
  fifo=$(mktemp -u "${TMPDIR:-/tmp}/$1-fifo.XXXXXX")
  mkfifo -m 600 "$fifo" 2>/dev/null || return 1
  out=$(mktemp "${TMPDIR:-/tmp}/$1-out.XXXXXX") || { rm -f -- "$fifo"; return 1; }
  exec {capture_wfd}<>"$fifo" || { rm -f -- "$fifo" "$out"; return 1; }
  # The reader is BORN with its end open: we open it here (it cannot block,
  # ours is open) and hand it over. Were the reader to open the FIFO itself,
  # a capture ended at once (no layer could be made) could let go of our end
  # before the reader had got to its open, which would then wait for a writer
  # that never comes, and the join in _mux_rx_capture_abort with it.
  local capture_rfd
  exec {capture_rfd}<"$fifo" || { exec {capture_wfd}>&-; capture_wfd=""; rm -f -- "$fifo" "$out"; return 1; }
  cat <&$capture_rfd >"$out" 2>/dev/null {capture_wfd}>&- &
  reader_pid=$!
  exec {capture_rfd}<&-
}

# _mux_rx_capture_release — close our end of the capture FIFO, once.
# READS and clears the caller's: capture_wfd.
_mux_rx_capture_release() {
  [[ -n "${capture_wfd:-}" ]] || return 0
  exec {capture_wfd}>&-
  capture_wfd=""
}

# _mux_rx_capture_abort — end a capture no layer was opened for: no writer
# will ever come, so give the reader its end of file, join it and remove the
# temps.
# READS the caller's: fifo, out, reader_pid, capture_wfd.
_mux_rx_capture_abort() {
  _mux_rx_capture_release
  wait "$reader_pid" 2>/dev/null
  rm -f -- "$fifo" "$out"
}

# _mux_rx_capture_finish <layer block> — wait for the answer, read it and
# remove the temps. Returns 130 when there is none: cancelled, closed by
# hand, or the caller was interrupted (the layer is closed here for a signal
# that landed before it existed).
# READS the caller's: fifo, out, reader_pid, capture_wfd, interrupted.
# SETS: result.
# No local here may be called `block` or `interrupted`: the caller's trap can
# fire while this runs, and must find the caller's.
_mux_rx_capture_finish() {
  (( interrupted )) && _mux_rx_close_block "$1"
  result=""
  _mux_rx_await_modal "$1" "$reader_pid"
  result=$(cat "$out")
  rm -f -- "$fifo" "$out"
  [[ -n "$result" ]] || return 130
}

# _mux_rx_pick_float <pane_w> <pane_h> <header> <pick::start args…>  (rows on stdin)
_mux_rx_pick_float() {
  local pane_w="$1" pane_h="$2" header="$3"
  shift 3
  local -a pick_args=("$@")
  local picklist="$HOME/.local/libexec/pick-list"

  local tmp
  tmp=$(mktemp "${TMPDIR:-/tmp}/rxpick.XXXXXX") || return 1
  setopt localoptions localtraps
  local block="" interrupted=0 hupped=0 fifo out reader_pid capture_wfd="" result rc=0
  trap 'interrupted=1; _mux_rx_close_block "$block"' INT TERM
  trap 'interrupted=1; hupped=1; _mux_rx_close_block "$block"' HUP
  _mux_rx_capture_open rxpick || { rm -f -- "$tmp"; return 1; }

  # Stage rows to a file: the layer's command cannot read our stdin pipe.
  cat >"$tmp"

  block="$(_mux_rx_modal_layer "$pane_w" "$pane_h" "$header" -- \
    --title "$header" --no-chrome --capture "$fifo" \
    -- "$picklist" "${pick_args[@]}" --no-border --height -1 --margin 0,0,0,0 --padding 0,2,0,2 -- "$tmp")"
  if [[ -z "$block" ]]; then
    # No layer: pick inline — the picker the caller asked for, without the
    # float — and return ITS status.
    _mux_rx_capture_abort
    (( interrupted )) && rc=130
    (( rc )) || pick::start "${pick_args[@]}" <"$tmp" || rc=$?
    rm -f -- "$tmp"
    _mux_rx_rehup
    return $rc
  fi

  _mux_rx_capture_finish "$block" || rc=$?
  rm -f -- "$tmp"
  _mux_rx_rehup
  (( rc )) && return $rc
  print -r -- "$result"
}

# _mux_rx_float --type T [--title TITLE] [--pane-width W] [--pane-height H] -- <widget args…>
# The layer IS the pane and draws no frame of its own around the widget, so —
# as with tmux's borderless popup — the measured height is used as it is.
# --borderless and --pane-x/-y are accepted and ignored: a layer is always
# centered over the window.
_mux_rx_float() {
  local type="line" title="" pane_w="" pane_h=""
  local -a wargs
  while (($#)); do
    case "$1" in
      --type)        type="${2:-line}"; shift 2 ;;
      --title)       title="${2-}"; shift 2 ;;
      --borderless)  shift 2 ;;
      --pane-width)  pane_w="${2-}"; shift 2 ;;
      --pane-height) pane_h="${2-}"; shift 2 ;;
      --pane-x | --pane-y) shift 2 ;;
      --) shift; wargs+=("$@"); break ;;
      *) shift ;;
    esac
  done

  local widget="$HOME/.local/libexec/input-widget"

  setopt localoptions localtraps
  local block="" interrupted=0 hupped=0 fifo out reader_pid capture_wfd="" result rc=0
  trap 'interrupted=1; _mux_rx_close_block "$block"' INT TERM
  trap 'interrupted=1; hupped=1; _mux_rx_close_block "$block"' HUP
  _mux_rx_capture_open rxinput || return 1

  # Same measured-height contract as the other floats (input-common's
  # --measure); fall back to the per-type defaults. INPUT_NO_FRAME: the
  # layer is the modal, so troupe draws no border of its own (and, with no
  # border to show half-drawn, redraws at once while the layer re-fits);
  # measured the same way the widget will run.
  local _measured_h=""
  if [[ -n "$pane_w" ]] && [[ "$pane_w" != *% ]]; then
    _measured_h="$(INPUT_NO_FRAME=1 input::"$type" --measure --width "$pane_w" "${wargs[@]}" </dev/null 2>/dev/null)"
  fi
  if [[ "$_measured_h" != <-> ]]; then
    if [[ -n "$pane_h" ]]; then
      _measured_h="$pane_h"
    else
      case "$type" in
        confirm) _measured_h=12 ;;
        line)    _measured_h=12 ;;
        text)    _measured_h=16 ;;
        choose)  _measured_h=14 ;;
        form)    _measured_h=18 ;;
        *)       _measured_h=14 ;;
      esac
    fi
  fi
  [[ -n "$pane_w" ]] || pane_w="60%"

  # --no-chrome, and no --title for the modal: the input widgets draw their
  # own title (and, with INPUT_NO_FRAME, no box). On tmux the modal's header scrolls out of a popup that
  # is exactly as tall as the widget; a layer is sized as a fraction of the
  # window and is rarely that exact, so the header would stay above the
  # widget's own. The title still labels the layer.
  local -a modal_args=(--no-chrome --capture "$fifo")

  # The widget's height can change while it is open (a form revealing a
  # field, a list filtering down): troupe runs $TROUPE_RESIZE_CMD with the
  # new full-frame height for %h, and rex-modal re-fits its layer to it. The
  # path is single-quoted for troupe's `sh -c`; %h stays literal for troupe.
  # Not for the pickers: fzf is not troupe, and is sized to the pane anyway.
  # Not on tmux either: resizing a popup there corrupted window geometry.
  local fit="${(qq)$(_mux_rx_modal_path)} --fit-rows %h"

  # MUX_REX_MODAL_BAND: half a row left under the hint — see rex-modal's
  # snap_band — so the gap below matches the blank row above the title.
  local band="${MUX_REX_DIALOG_BAND:-0.5}"
  # TROUPE_CANCEL_ON_BLUR: a caller that wants its dialog closed by a click
  # outside it (the agents panel) exports it; the layer's env starts clean.
  # TROUPE_BLUR_CMD: what the dialog runs the moment it loses focus (the
  # panel closes with it), passed on the same way. TROUPE_BLUR_CHECK: the
  # command that decides whether a blur cancels at all (the panel's "did the
  # focus leave the window?"), likewise.
  local -a blur_env=()
  [[ -n "${TROUPE_CANCEL_ON_BLUR:-}" ]] && blur_env=(--env TROUPE_CANCEL_ON_BLUR=1)
  [[ -n "${TROUPE_BLUR_CMD:-}" ]] && blur_env+=(--env "TROUPE_BLUR_CMD=$TROUPE_BLUR_CMD")
  [[ -n "${TROUPE_BLUR_CHECK:-}" ]] && blur_env+=(--env "TROUPE_BLUR_CHECK=$TROUPE_BLUR_CHECK")
  block="$(_MUX_RX_LAYER_BAND=$band _mux_rx_modal_layer --env "TROUPE_RESIZE_CMD=$fit" --env INPUT_NO_FRAME=1 \
    --env "MUX_REX_MODAL_BAND=$band" "${blur_env[@]}" "$pane_w" "$_measured_h" "$title" -- \
    "${modal_args[@]}" -- "$widget" --type "$type" -- "${wargs[@]}")"
  if [[ -z "$block" ]]; then
    # No layer: ask inline, as outside a multiplexer, and return ITS status.
    _mux_rx_capture_abort
    _mux_rx_rehup
    (( interrupted )) && return 130
    input::"$type" "${wargs[@]}"
    return
  fi

  _mux_rx_capture_finish "$block" || rc=$?
  _mux_rx_rehup
  (( rc )) && return $rc
  print -rn -- "$result"
}

# _mux_rx_show_window <session> <window id> — make the app show that tab.
#
# A window made (or focused) on the server becomes the session's active
# window there, and the app goes on showing the tab it was on: measured on
# app 0.1.0-preview.37 for `window new`, `window focus` and `focus <block>`
# alike. Only a client action moves the app, so this runs the app's own
# `session.select` on it — on $REX_CLIENT when the caller knows which app
# asked, otherwise on every connected app that has the session open (tmux's
# rule: a new window shows on every client attached to the session). Best
# effort: an app that does not allow remote control stays where it is.
_mux_rx_show_window() {
  local session="$1" window="$2" sid clients c
  [[ -n "$window" ]] || return 1
  [[ -n "$session" ]] || session="$(_mux_rx_session)" || return 1
  sid="$(_mux_rx_view "$session" | jq -r '.session_id // empty' 2>/dev/null)"
  [[ -n "$sid" ]] || return 1
  if [[ -n "${REX_CLIENT:-}" ]]; then
    clients="$REX_CLIENT"
  else
    # Every connected app showing the session, remote ones too — NOT
    # --local: an iPad looking at this session should follow as well.
    clients="$(_mux_rx_app_clients --session "$sid")"
  fi
  [[ -n "$clients" ]] || return 1
  for c in ${(f)clients}; do
    _mux_rx_run --timeout 3s -C "${c%% *}" do -s "$sid" session.select \
      "session_id=$sid" "window_id=$window" >/dev/null 2>&1 || :
  done
  return 0
}

# _mux_rx_label_arg <label> — the label as `rex window new` can take it. The
# label is positional there (no --label flag, and `--` already starts the
# command), so one that starts with a dash would be read as flags: `-logs` is
# `-l -o -g -s`. A leading space keeps it a label.
_mux_rx_label_arg() {
  if [[ "$1" == -* ]]; then print -r -- " $1"; else print -r -- "$1"; fi
}

# _mux_rx_new_tab <session> <name> <cwd> <reuse> -- <cmd...>
# The new tab is shown (_mux_rx_show_window), as tmux's new-window does.
# Non-zero when no tab could be opened; nothing on stdout.
# <reuse> says what a tab of that label, already open, means:
#   0      nothing — a second one is opened;
#   1      singleton: it is closed and re-created, the equivalent of tmux's
#          `respawn-window -k` (a stale `tm` tab is replaced, not stacked).
#          Rex has no respawn, so the window id changes; the label does not;
#   focus  it is focused and shown as it is (the first, in tab order), and
#          <cmd> does not run. Non-zero when it cannot be focused.
# $_MUX_RX_TAB_INTERACTIVE=1 runs <cmd> through an INTERACTIVE shell (`rex
# window new --interactive`), as _MUX_RX_LAYER_INTERACTIVE does for a layer.
_mux_rx_new_tab() {
  local session="$1" name="$2" cwd="$3" reuse="${4:-0}"
  shift 4
  [[ "${1-}" == "--" ]] && shift

  [[ -n "$session" ]] || session="$(_mux_rx_session)" || return 1
  if [[ "$reuse" == focus && -n "$name" ]]; then
    local win
    win="$(_mux_rx_window_by_label "$name" "$session" | head -n 1)"
    if [[ -n "$win" ]]; then
      _mux_rx_run window focus -s "$session" "$win" >/dev/null 2>&1 || return 1
      # And the app, which does not follow the server's active window.
      _mux_rx_show_window "$session" "$win" || :
      return 0
    fi
  fi
  if [[ "$reuse" == 1 && -n "$name" ]]; then
    local old
    for old in "${(@f)$(_mux_rx_window_by_label "$name" "$session")}"; do
      [[ -n "$old" ]] && _mux_rx_run window close -s "$session" "$old" >/dev/null 2>&1
    done
  fi

  local -a flags=(-s "$session" --json)
  [[ -n "$cwd" ]] && flags+=(-c "$cwd")
  (($# && ${_MUX_RX_TAB_INTERACTIVE:-0})) && flags+=(--interactive)
  local -a label=()
  [[ -n "$name" ]] && label=("$(_mux_rx_label_arg "$name")")
  local out
  if (($#)); then
    out="$(_mux_rx_run window new "${flags[@]}" "${label[@]}" -- "$@" 2>/dev/null)" || return 1
  else
    out="$(_mux_rx_run window new "${flags[@]}" "${label[@]}" 2>/dev/null)" || return 1
  fi
  _mux_rx_show_window "$session" "$(print -r -- "$out" | jq -r '.window_id // empty' 2>/dev/null)" || :
  return 0
}

# _mux_rx_send_text <text> [block] — literal text, no trailing newline.
_mux_rx_send_text() {
  local s b="${2:-${REX_BLOCK:-}}"
  s="$(_mux_rx_session)" || return 1
  [[ -n "$b" ]] || return 1
  _mux_rx_run send -s "$s" -b "$b" -- "$1" >/dev/null 2>&1
}

_mux_rx_send_key() {
  local key s
  case "$1" in
    up | down | left | right | enter) key="$1" ;;
    s-up) key=shift+up ;;
    s-down) key=shift+down ;;
    *) return 1 ;;
  esac
  s="$(_mux_rx_session)" || return 1
  [[ -n "${REX_BLOCK:-}" ]] || return 1
  _mux_rx_run send-key -s "$s" -b "$REX_BLOCK" "$key" >/dev/null 2>&1
}

# _mux_rx_window_of_block — "<1-based position>\t<label>" of the window our
# block lives in. NOT the session's active window: a script running in a
# background tab must name its own tab, as tmux's pane-relative `display -p`
# does.
_mux_rx_window_of_block() {
  [[ -n "${REX_BLOCK:-}" ]] || return 1
  _mux_rx_view | jq -r --arg b "$REX_BLOCK" '
    .windows // [] | to_entries[]
    | select([.value.layers[]?.blocks[]?.block_id] | index($b))
    | "\(.key + 1)\t\(.value.label // "")"' 2>/dev/null | head -n 1
}

_mux_rx_current_tab() {
  local row
  row="$(_mux_rx_window_of_block)" && [[ -n "$row" ]] || return 1
  print -r -- "${row%%$'\t'*}"
}

_mux_rx_current_tab_name() {
  local row
  row="$(_mux_rx_window_of_block)" && [[ -n "$row" ]] || return 1
  print -r -- "${row#*$'\t'}"
}

# _mux_rx_focus_tab <position> — 1-based, the number _mux_rx_current_tab
# prints.
_mux_rx_focus_tab() {
  local s
  s="$(_mux_rx_session)" || return 1
  _mux_rx_run window focus -s "$s" "$1" >/dev/null 2>&1 || return 1
  # And the app, which does not follow the server's active window.
  [[ "$1" == <-> ]] && _mux_rx_show_window "$s" "$(_mux_rx_view "$s" |
    jq -r --argjson n "$1" '.windows[$n - 1].window_id // empty' 2>/dev/null)"
  return 0
}

# Session-wide, as on tmux (`list-panes -s`).
_mux_rx_pane_count() {
  local s
  s="$(_mux_rx_session)" || return 1
  _mux_rx_run block ls -s "$s" --json 2>/dev/null | jq -r '.blocks // [] | length'
}

# The FOREGROUND process's directory — Rex tracks it natively, so this is
# right even in a shell that never reported its cwd.
_mux_rx_pane_cwd() {
  [[ -n "${REX_BLOCK:-}" ]] || return 1
  _mux_rx_block_call "$REX_BLOCK" process | jq -r '.foreground.cwd // empty' 2>/dev/null
}

# "<cols> <rows>" of the window, the nearest thing to tmux's client size.
_mux_rx_terminal_size() {
  _mux_rx_window_cells
}

# _mux_rx_focused_command [pid] — the foreground command NAME of our block.
# A client pid cannot be answered, for the reason in _mux_rx_resolve_session.
_mux_rx_focused_command() {
  [[ -z "${1:-}" ]] || return 1
  [[ -n "${REX_BLOCK:-}" ]] || return 1
  _mux_rx_block_call "$REX_BLOCK" process | jq -r '.foreground.name // empty' 2>/dev/null
}

# Floating layers are core Rex, not a version-gated extra as on tmux.
_mux_rx_has_float_pane() { _mux_rx_available; }

# _mux_rx_float_pane <w> <h> -- <cmd...> — a persistent, centered floating
# block; prints its id. Same geometry rules as the popup.
_mux_rx_float_pane() {
  local w="$1" h="$2"
  shift 2
  [[ "${1-}" == "--" ]] && shift
  _mux_rx_layer "$w" "$h" "" "" "" -- "$@"
}
