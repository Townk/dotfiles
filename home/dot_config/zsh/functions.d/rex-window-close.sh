# rex-window-close.sh — a Rex window goes with its session when the shell
# that was its last pane exits (`exit`, Ctrl-D), instead of Rex showing
# another session in it. Only when the app has other windows; the checks
# and the reason live in ~/.config/mux/scripts/rex-window-close.
#
# Rex panes only, not a tmux inside one. Runs at shell exit, synchronously:
# the window has to close while the session still exists. Ctrl-C and Ctrl-\
# pressed meanwhile are ignored, so the helper (and the Mac it tells) is
# never cut short. Not Ctrl-Z: `trap '' TSTP` in a zshexit hook ends the
# function there, before the helper runs (measured).
[[ -o interactive ]] || return 0
[[ -n "${REX_SESSION:-}" && -n "${REX_BLOCK:-}" && -z "${TMUX:-}" ]] || return 0

_rex_window_close_on_exit() {
  setopt local_options local_traps
  local helper="${XDG_CONFIG_HOME:-$HOME/.config}/mux/scripts/rex-window-close"
  [[ -x "$helper" ]] || return 0
  trap '' INT QUIT
  "$helper" "$REX_SESSION" "$REX_BLOCK" 2>/dev/null
  return 0
}
autoload -Uz add-zsh-hook
add-zsh-hook zshexit _rex_window_close_on_exit
