# claude — inside Rex, a plain interactive start runs as a background session.
#
# `claude-bg-session` (libexec) starts the session with `claude --bg`, attaches
# this terminal and handles the ending, so the session outlives its tab and the
# agents panel can list it. This function only decides whether a start is plain
# enough to route; everything else goes to the real `claude` untouched.
#
# Routed only when ALL hold: $REX_BLOCK is set, stdin and stdout are ttys,
# $CLAUDECODE and $CLAUDE_FOREGROUND are unset, and every argument is on the
# allow-list: -n/--name V, --model V, --effort V, --permission-mode V,
# --agent V, --add-dir V (also the --flag=V forms), the two
# --*dangerously-skip-permissions flags, -r/--resume ID (id required), and at
# most one positional prompt that does not start with `-` and is not a
# subcommand name.
#
# Seams: CLAUDE_BG_SESSION (default ~/.local/libexec/claude-bg-session),
# CLAUDE_BG_TTY (1/0 replaces the tty test).

# claude_bg::eligible ARGS… — rc 0 when this start should be routed.
claude_bg::eligible() {
  [[ -n ${REX_BLOCK:-} && -z ${CLAUDECODE:-} && -z ${CLAUDE_FOREGROUND:-} ]] || return 1
  if [[ -n ${CLAUDE_BG_TTY:-} ]]; then
    [[ $CLAUDE_BG_TTY == 1 ]] || return 1
  else
    [[ -t 0 && -t 1 ]] || return 1
  fi

  local -a subcommands=(agents attach auth auto-mode doctor gateway import install
    logs mcp plugin plugins purge respawn rm setup-token stop kill ultrareview
    update upgrade)
  local positionals=0
  while (( $# )); do
    case $1 in
      -n|--name|--model|--effort|--permission-mode|--agent|--add-dir|-r|--resume)
        # The value is required and must not look like another flag.
        (( $# >= 2 )) && [[ -n $2 && $2 != -* ]] || return 1
        shift 2 ;;
      --name=?*|--model=?*|--effort=?*|--permission-mode=?*|--agent=?*|--add-dir=?*)
        shift ;;
      --dangerously-skip-permissions|--allow-dangerously-skip-permissions)
        shift ;;
      -*) return 1 ;;
      *)
        (( ${subcommands[(Ie)$1]} )) && return 1
        (( ++positionals > 1 )) && return 1
        shift ;;
    esac
  done
  return 0
}

claude() {
  if claude_bg::eligible "$@"; then
    "${CLAUDE_BG_SESSION:-$HOME/.local/libexec/claude-bg-session}" "$@"
  else
    command claude "$@"
  fi
}

# claude_bg::restore_once — a precmd hook that runs at the first prompt and
# removes itself. A Rex server restart brings each pane back with the same block
# id but a fresh shell (Rex does not replay the command), so the Claude session
# a pane showed is gone from it. claude-bg-session leaves a record per pane
# while it attaches and keeps it when the pane is killed; when this pane has
# one, `claude-bg-session --restore` attaches the session again, or resumes it.
# Costs one file test per new Rex shell. Seam: CBS_RESTORE_DIR (the record dir;
# keep the default in step with claude-bg-session's cbs::restore_dir).
claude_bg::restore_once() {
  precmd_functions=(${precmd_functions:#claude_bg::restore_once})
  [[ -n ${REX_BLOCK:-} && -z ${TMUX:-} && -z ${CLAUDECODE:-} ]] || return 0
  if [[ -n ${CLAUDE_BG_TTY:-} ]]; then
    [[ $CLAUDE_BG_TTY == 1 ]] || return 0
  else
    [[ -t 0 && -t 1 ]] || return 0
  fi
  local dir=${CBS_RESTORE_DIR:-${XDG_STATE_HOME:-$HOME/.local/state}/claude-rex-restore}
  [[ -f $dir/${REX_BLOCK//[^A-Za-z0-9._-]/_} ]] || return 0
  "${CLAUDE_BG_SESSION:-$HOME/.local/libexec/claude-bg-session}" --restore
  return 0
}
if [[ -o interactive && -n ${REX_BLOCK:-} ]]; then
  typeset -ga precmd_functions
  precmd_functions+=(claude_bg::restore_once)
fi

# `claude` was a plain command before; keep its completion if one is loaded.
if (( $+functions[_claude] || $+_comps[claude] )) && (( $+functions[compdef] )); then
  compdef _claude claude
fi
