# rex-window-close: a Rex window goes with its session when that session's
# last shell exits, but only when every check holds. rex and osascript are
# stubs: the real ones would act on the developer's live app.

Describe 'rex-window-close'
  setup() {
    WC_TMP=$(mktemp -d)
    export REX_WINDOW_CLOSE_POLL=0.01 REX_WINDOW_CLOSE_SETTLE=0
    export WC_LOG="$WC_TMP/log" WC_BLOCKS='block:me' WC_WINDOWS=2 WC_MAIN='zsh ~ - Proj'
    export WC_LAST_EXIT='{"exit_code":0}'
    mkdir -p "$WC_TMP/bin"
    cat >"$WC_TMP/bin/rex" <<'EOF'
#!/bin/sh
args="$*"
case "$args" in
  *"block ls"*)
    # Once the window is closed the pane is gone, as it is when the shell
    # finishes exiting.
    grep -q client.window.close "$WC_LOG" 2>/dev/null && WC_BLOCKS=''
    printf '{"blocks":['; sep=''
    for b in $WC_BLOCKS; do printf '%s{"block_id":"%s"}' "$sep" "$b"; sep=','; done
    printf ']}\n' ;;
  *"block call"*)
    printf '{"last_exit":%s}\n' "$WC_LAST_EXIT" ;;
  *"block close"*) printf '%s\n' "$args" >>"$WC_LOG" ;;
  *"window ls"*)
    printf '{"session_id":"session:proj","label":"Proj","windows":[]}\n' ;;
  *"client ls"*)
    printf '{"clients":[{"client_id":"client:app","info":{"kind":"app","label":"MAC1"},"connection_state":"connected","principal":{"transport":"unix"},"session_ids":["session:proj"]}]}\n' ;;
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
  cleanup() { rm -rf "$WC_TMP"; unset REX_WINDOW_CLOSE_POLL REX_WINDOW_CLOSE_SETTLE WC_LAST_EXIT MUX_REX_BIN WC_LOG WC_BLOCKS WC_WINDOWS WC_MAIN; }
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

  # A remote host: no window to see, so Quick Launch's mark stands for the
  # window checks (osascript is made to fail every one of them here).
  It 'closes a marked session'\''s window when its app still shows it, and drops the mark'
    marked() {
      export XDG_RUNTIME_DIR="$WC_TMP/run" WC_WINDOWS=1 WC_MAIN=''
      mkdir -p "$XDG_RUNTIME_DIR/rex-window-close"
      echo MAC1 >"$XDG_RUNTIME_DIR/rex-window-close/session:proj"
      run_close
      [ -e "$XDG_RUNTIME_DIR/rex-window-close/session:proj" ] && echo mark-left || :
    }
    When call marked
    The output should include '-C client:app do client.window.close'
    The output should not include 'mark-left'
  End

  It 'leaves the window when the mark names another app'
    marked_other() {
      export XDG_RUNTIME_DIR="$WC_TMP/run"
      mkdir -p "$XDG_RUNTIME_DIR/rex-window-close"
      echo MAC2 >"$XDG_RUNTIME_DIR/rex-window-close/session:proj"
      run_close
    }
    When call marked_other
    The output should equal ''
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
