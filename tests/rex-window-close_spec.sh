# rex-window-close: a Rex window goes with its session when that session's
# last shell exits, but only when every check holds. rex and osascript are
# stubs: the real ones would act on the developer's live app.

Describe 'rex-window-close'
  setup() {
    WC_TMP=$(mktemp -d)
    export REX_WINDOW_CLOSE_POLL=0.01 REX_WINDOW_CLOSE_SETTLE=0
    export WC_LOG="$WC_TMP/log" WC_BLOCKS='block:me' WC_WINDOWS=2 WC_MAIN='zsh ~ - Proj'
    export WC_LAST_EXIT='{"exit_code":0}' REX_WINDOW_CLOSE_LOG="$WC_TMP/tell.log"
    mkdir -p "$WC_TMP/bin"
    cat >"$WC_TMP/bin/rex" <<'EOF'
#!/bin/sh
args="$*"
case "$args" in
  *"block ls"*)
    # Once the window is closed the pane is gone, as it is when the shell
    # finishes exiting.
    grep -q client.window.close "$WC_LOG" 2>/dev/null && WC_BLOCKS=''
    [ -e "$WC_LOG.gone" ] && WC_BLOCKS=''
    printf '{"blocks":['; sep=''
    for b in $WC_BLOCKS; do printf '%s{"block_id":"%s"}' "$sep" "$b"; sep=','; done
    printf ']}\n' ;;
  *"block call"*)
    printf '{"last_exit":%s}\n' "$WC_LAST_EXIT" ;;
  *"block close"*) printf '%s\n' "$args" >>"$WC_LOG" ;;
  *"window ls"*)
    printf '{"session_id":"session:proj","label":"%s","windows":[]}\n' "${WC_LABEL:-Proj}" ;;
  *"open --help"*)
    # An older rex answers with its general help.
    if [ -n "${WC_NO_OPEN:-}" ]; then printf 'Usage:\n  rex [command] [flags]\n'
    else printf 'Usage:\n  rex open URL|FILE... [flags]\n'; fi ;;
  *" open "*) printf '%s\n' "$args" >>"$WC_LOG" ;;
  *"client ls"*)
    if [ -n "${WC_CLIENTS:-}" ]; then printf '{"clients":[%s]}\n' "$WC_CLIENTS"
    else printf '{"clients":[{"client_id":"client:app","info":{"kind":"app","label":"MAC1"},"connection_state":"connected","principal":{"transport":"unix"},"session_ids":["session:proj"]}]}\n'; fi ;;
  *" ls --json"*)
    printf '{"sessions":[{"session_id":"session:proj","label":"Proj"}]}\n' ;;
  *" do "* | *" kill "*) printf '%s\n' "$args" >>"$WC_LOG" ;;
esac
EOF
    cat >"$WC_TMP/bin/osascript" <<'EOF'
#!/bin/sh
case "$*" in
  *"count windows"*) printf '%s\n' "$WC_WINDOWS" ;;
  *AXMain*) printf '%s\n' "$WC_MAIN" ;;
esac
EOF
    chmod +x "$WC_TMP/bin/rex" "$WC_TMP/bin/osascript"
    export MUX_REX_BIN="$WC_TMP/bin/rex"
    PATH="$WC_TMP/bin:$PATH"
  }
  cleanup() { rm -rf "$WC_TMP"; unset REX_WINDOW_CLOSE_LOG REX_WINDOW_CLOSE_POLL REX_WINDOW_CLOSE_SETTLE WC_LAST_EXIT MUX_REX_BIN WC_LOG WC_BLOCKS WC_WINDOWS WC_MAIN WC_CLIENTS REX_WINDOW_CLOSE_LABEL WC_LABEL WC_NO_OPEN; }
  BeforeEach 'setup'
  AfterEach 'cleanup'

  run_close() {
    MUX_LIB="$SHELLSPEC_PROJECT_ROOT/home/dot_local/lib" \
      zsh "$SHELLSPEC_PROJECT_ROOT/home/dot_config/mux/scripts/executable_rex-window-close" \
      block:me block:me
    cat "$WC_LOG" 2>/dev/null || :
  }

  It 'closes the main window when its session loses its last pane'
    When call run_close
    The output should include '-C client:app do client.window.close'
  End

  # Rex can keep the session alive and empty once its window has gone
  # first; the helper's background job removes it when the pane is gone.
  It 'then removes the session once its last pane has gone'
    reaped() {
      run_close >/dev/null
      i=0
      while [ $i -lt 200 ] && ! grep -q 'kill session:proj' "$WC_LOG" 2>/dev/null; do
        sleep 0.01; i=$((i + 1))
      done
      grep -o 'kill session:proj' "$WC_LOG"
    }
    When call reaped
    The output should equal 'kill session:proj'
  End

  It 'leaves the window when other panes remain'
    WC_BLOCKS='block:me block:other'
    When call run_close
    The output should equal ''
  End

  It 'leaves the only window of the app'
    WC_WINDOWS=1
    When call run_close
    The output should equal ''
  End

  It 'leaves the window when the main window shows another session'
    WC_MAIN='zsh ~ - Main'
    When call run_close
    The output should equal ''
  End

  # A session another Mac's Quick Launch opened here: its window is that
  # Mac's to close (hammerspoon rexwin). This box's own label is
  # REX_WINDOW_CLOSE_LABEL (the spec's seam for its ComputerName).
  mark() {
    export XDG_RUNTIME_DIR="$WC_TMP/run"
    mkdir -p "$XDG_RUNTIME_DIR/rex-window-close"
    echo "$1" >"$XDG_RUNTIME_DIR/rex-window-close/session:proj"
  }

  It 'leaves the window of a session another Mac marked, on a box with no windows'
    marked() { export WC_WINDOWS=0 WC_MAIN=''; mark MAC1; run_close; }
    When call marked
    The output should not include 'client.window.close'
  End

  # The box is a Mac too, whose own app shows the session in its main
  # window: still not this box's window to close.
  It 'leaves its own app'\''s window alone for a session another Mac marked'
    marked_here() { export REX_WINDOW_CLOSE_LABEL=BOX; mark MAC1; run_close; }
    When call marked_here
    The output should not include 'client.window.close'
  End

  # Rex can keep such a session alive and empty in the other Mac's window,
  # whose title then never names another session.
  It 'still ends a session another Mac marked once its last pane has gone'
    reaped_marked() {
      export REX_WINDOW_CLOSE_LABEL=BOX
      mark MAC1
      run_close >/dev/null
      : >"$WC_LOG.gone"
      i=0
      while [ $i -lt 200 ] && ! grep -q 'kill session:proj' "$WC_LOG" 2>/dev/null; do
        sleep 0.01; i=$((i + 1))
      done
      cat "$WC_LOG"
    }
    When call reaped_marked
    The output should include 'kill session:proj'
    The output should not include 'client.window.close'
  End

  # That Mac's Hammerspoon closes the window at once when told, through
  # the app that owns the pane.
  It 'tells the Mac that marked the session, by its label, as the shell exits'
    told() {
      export REX_WINDOW_CLOSE_LABEL=BOX WC_LABEL='Main (box)'
      mark MAC1
      run_close
    }
    When call told
    The output should include 'open hammerspoon://rexwin-close?session=Main%20%28box%29'
  End

  It 'logs each request it sends'
    logged() { export REX_WINDOW_CLOSE_LABEL=BOX WC_LABEL='Main (box)'; mark MAC1; run_close >/dev/null; cat "$REX_WINDOW_CLOSE_LOG"; }
    When call logged
    The output should match pattern '????-??-??T??:??:??Z open=yes rc=0 session=Main (box)'
  End

  It 'tells no Mac with a rex that has no open'
    untold() { export REX_WINDOW_CLOSE_LABEL=BOX WC_NO_OPEN=1; mark MAC1; run_close; }
    When call untold
    The output should not include 'open'
  End

  It 'logs a request it could not send'
    unsent() { export REX_WINDOW_CLOSE_LABEL=BOX WC_NO_OPEN=1; mark MAC1; run_close >/dev/null; cat "$REX_WINDOW_CLOSE_LOG"; }
    When call unsent
    The output should match pattern '*Z open=no rc=- session=Proj'
  End

  It 'tells no Mac while other panes remain'
    others() { export REX_WINDOW_CLOSE_LABEL=BOX WC_BLOCKS='block:me block:other'; mark MAC1; run_close; }
    When call others
    The output should equal ''
  End

  It 'tells no Mac about a window it closes itself'
    unlogged() { run_close; cat "$REX_WINDOW_CLOSE_LOG" 2>/dev/null || :; }
    When call unlogged
    The output should not include 'open'
  End

  It 'closes through the marked app when the mark is this machine'\''s own'
    marked_own() {
      export REX_WINDOW_CLOSE_LABEL=MAC1
      export WC_CLIENTS='{"client_id":"client:box","info":{"kind":"app","label":"MAC2"},"connection_state":"connected","principal":{"transport":"unix"},"session_ids":["session:proj"]},{"client_id":"client:app","info":{"kind":"app","label":"MAC1"},"connection_state":"connected","principal":{"transport":"unix"},"session_ids":["session:proj"]}'
      mark MAC1
      run_close
    }
    When call marked_own
    The output should include '-C client:app do client.window.close'
    The output should not include 'client:box'
  End

  # The zsh exit hook: Ctrl-C or Ctrl-\ pressed while it runs must not cut
  # the helper short, and the shell's own traps are back afterwards.
  It 'runs the helper with INT and QUIT ignored, then restores the traps'
    hook() {
      mkdir -p "$WC_TMP/cfg/mux/scripts"
      printf '#!/bin/sh\nperl -e '\''print "$SIG{INT} $SIG{QUIT}\\n"'\''\n' \
        >"$WC_TMP/cfg/mux/scripts/rex-window-close"
      chmod +x "$WC_TMP/cfg/mux/scripts/rex-window-close"
      XDG_CONFIG_HOME="$WC_TMP/cfg" REX_SESSION=block:me REX_BLOCK=block:me TMUX='' \
        zsh -f -i -c "source '$SHELLSPEC_PROJECT_ROOT/home/dot_config/zsh/functions.d/rex-window-close.sh'
          _rex_window_close_on_exit; print -r -- \"traps:\$(trap)\"" </dev/null 2>/dev/null
    }
    When call hook
    The line 1 should equal 'IGNORE IGNORE'
    The line 2 should equal 'traps:'
  End

  # The hook as a shell really exits: an interactive zsh on a pty, ended by
  # `exit` or by Ctrl-D (script(1) sends it once its input is spent).
  exit_shell() {
    mkdir -p "$WC_TMP/cfg/mux/scripts" "$WC_TMP/zdot"
    printf '#!/bin/sh\necho "called $*" >>"%s"\n' "$WC_LOG" >"$WC_TMP/cfg/mux/scripts/rex-window-close"
    chmod +x "$WC_TMP/cfg/mux/scripts/rex-window-close"
    echo "source '$SHELLSPEC_PROJECT_ROOT/home/dot_config/zsh/functions.d/rex-window-close.sh'" >"$WC_TMP/zdot/.zshrc"
    printf "$1" | ZDOTDIR="$WC_TMP/zdot" XDG_CONFIG_HOME="$WC_TMP/cfg" REX_SESSION=block:me REX_BLOCK=block:me TMUX='' \
      with_tty zsh -o no_global_rcs -i >/dev/null 2>&1
    cat "$WC_LOG"
  }

  It 'runs the helper when the shell ends with exit'
    When call exit_shell 'exit\n'
    The output should equal 'called block:me block:me'
  End

  It 'runs the helper when the shell ends with Ctrl-D'
    When call exit_shell ''
    The output should equal 'called block:me block:me'
  End

  # A Quick Launch command ending: its pane was kept open, and the watcher
  # hands it over with --after-exit.
  Describe '--after-exit'
    after_exit() {
      MUX_LIB="$SHELLSPEC_PROJECT_ROOT/home/dot_local/lib" \
        zsh "$SHELLSPEC_PROJECT_ROOT/home/dot_config/mux/scripts/executable_rex-window-close" \
        --after-exit session:proj block:me
      cat "$WC_LOG" 2>/dev/null || :
    }

    It 'closes the window and ends the session when the pane was its last'
      When call after_exit
      The line 1 should include '-C client:app do client.window.close'
      The line 2 should include 'kill session:proj'
    End

    It 'only ends a session another Mac marked, leaving its window to that Mac'
      marked_exit() { export REX_WINDOW_CLOSE_LABEL=BOX; mark MAC1; after_exit; }
      When call marked_exit
      The output should include 'kill session:proj'
      The output should not include 'client.window.close'
    End

    It 'ends the session, keeping the window, when it is the app'\''s only one'
      WC_WINDOWS=1
      When call after_exit
      The output should include 'kill session:proj'
      The output should not include 'client.window.close'
    End

    It 'closes just the pane when the session has others'
      WC_BLOCKS='block:me block:other'
      When call after_exit
      The output should include 'block close -s session:proj block:me'
      The output should not include 'kill'
    End

    It 'leaves a pane that was not kept open'
      WC_LAST_EXIT=null
      When call after_exit
      The output should equal ''
    End
  End
End
