# Tests for claude-bg-session (home/dot_local/libexec/
# executable_claude-bg-session): start or resume a Claude Code session in the
# background, attach to it, and end it when the attach returns.
#
# claude, rex and ps are fakes behind the script's seams (CLAUDE_BIN,
# REX_BIN, CBS_PS). claude and rex write to ONE ordered log, because what is
# pinned is the order: start, attach, stop, close. The virtual clock carries
# the watcher's naps; nothing here waits on the real one.

CBS="$SHELLSPEC_PROJECT_ROOT/home/dot_local/libexec/executable_claude-bg-session"

Describe 'claude-bg-session'
  setup() {
    spec_sandbox
    S=$SANDBOX
    export S LOG="$SANDBOX/calls.log" CBS
    : >"$LOG"
    # claude: --bg prints what 2.1.332 prints. attach can send its parent a
    # SIGHUP, as a closed tab does, or (STUB_ATTACH=agents) sit in the agent
    # view until the watcher's Esc arrives through $S/esc.fifo, as /exit does.
    {
      printf '%s\n' '#!/bin/sh' 'printf "claude %s\n" "$*" >>"$LOG"' 'case "$1" in'
      printf '%s\n' '  --bg) [ "${STUB_BG_RC:-0}" = 0 ] || exit "$STUB_BG_RC"'
      printf '%s\n' '        printf "Starting background service…\nbackgrounded · 6ae11e7b (idle — send a prompt to start)\n"; exit 0 ;;'
      printf '%s\n' '  attach) [ "${STUB_ATTACH:-}" != hup ] || kill -HUP "$PPID"'
      printf '%s\n' '          [ "${STUB_ATTACH:-}" != agents ] || read -r _ <"$S/esc.fifo"; exit "${STUB_ATTACH_RC:-0}" ;;'
      printf '%s\n' 'esac' 'exit "${STUB_FG_RC:-0}"'
    } >"$S/claude"
    # rex: logs every call; serves $S/view.json to `api call … session.view`.
    # The first Esc closes the agent view: it marks esc.done and lets a
    # STUB_ATTACH=agents attach return.
    {
      printf '%s\n' '#!/bin/sh' 'printf "rex %s\n" "$*" >>"$LOG"'
      printf '%s\n' 'case "$*" in *session.view*) [ ! -f "$S/view.json" ] || cat "$S/view.json" ;; esac'
      printf '%s\n' 'case "$*" in "send-key "*escape) [ -e "$S/esc.done" ] || { : >"$S/esc.done"; [ ! -p "$S/esc.fifo" ] || echo esc >"$S/esc.fifo"; } ;; esac'
    } >"$S/rex"
    # ps: no processes, unless STUB_AGENTS=1: then the real table plus an agent
    # view under the caller (so under the script) until the first Esc.
    {
      printf '%s\n' '#!/bin/sh' '[ "${STUB_AGENTS:-}" = 1 ] || exit 0'
      printf '%s\n' '/bin/ps -A -o pid=,ppid=,args=' '[ -e "$S/esc.done" ] || echo "99999 $PPID /x/claude agents"'
    } >"$S/ps"
    chmod +x "$S/claude" "$S/rex" "$S/ps"
    export CLAUDE_BIN="$S/claude" REX_BIN="$S/rex" CBS_PS="$S/ps"
    export MUX_LIB="$SHELLSPEC_PROJECT_ROOT/home/dot_local/lib" REX_BLOCK=blk-1
    unset REX_SESSION TMUX MUX_BACKEND MUX_REX_BIN STUB_BG_RC STUB_ATTACH STUB_ATTACH_RC STUB_FG_RC STUB_AGENTS
    # The script's "agent view seen" marker lands here; examples check it goes.
    mkdir -p "$S/tmp"
    export TMPDIR="$S/tmp"
    spec_clock_set 1000
  }
  BeforeEach setup

  # The log without the shim's own calls (they all carry --autostart=false).
  calls() { command grep -v -e '--autostart=false' "$LOG"; }

  Describe 'cbs::parse_id'
    It 'reads the id after "backgrounded · "'
      When run command zsh -f -c 'source "$CBS"; cbs::parse_id "$1"' _ "Starting background service…
backgrounded · 6ae11e7b (idle — send a prompt to start)
…"
      The output should equal "6ae11e7b"
    End

    It 'takes the copy when --resume found the session already running'
      When run command zsh -f -c 'source "$CBS"; cbs::parse_id "$1"' _ "note: session 778961d4 is already running in the background, so this started a copy as 9a1a9c2c. \`claude attach 778961d4\` opens the original."
      The output should equal "9a1a9c2c"
    End

    It 'fails when there is no id'
      When run command zsh -f -c 'source "$CBS"; cbs::parse_id error'
      The status should equal 1
      The output should equal ""
    End
  End

  Describe 'main'
    It 'starts in the background, attaches, then stops the session and closes the pane'
      mkfifo "$S/esc.fifo"
      export STUB_ATTACH=agents STUB_AGENTS=1
      run_main() { zsh -f "$CBS" -n foo; calls; command ls -A "$S/tmp"; }
      When call run_main
      The output should equal "claude --bg -n foo
claude attach 6ae11e7b
rex send-key -b blk-1 escape
claude stop 6ae11e7b
rex block close blk-1"
    End

    It 'leaves the session running when the attach ends without the agent view (Ctrl+Z)'
      run_main() { zsh -f "$CBS" -n foo; calls; command ls -A "$S/tmp"; }
      When call run_main
      The output should equal "claude --bg -n foo
claude attach 6ae11e7b"
    End

    It 'names the tab after -n through the mux shim'
      printf '%s\n' '{"windows":[{"window_id":"w1","layers":[{"blocks":[{"block_id":"blk-1"}]}]}]}' >"$S/view.json"
      run_main() { zsh -f "$CBS" -n foo; command grep -e 'window rename' "$LOG"; }
      When call run_main
      The output should equal "rex --autostart=false --timeout 3s window rename -s blk-1 w1 foo"
    End

    It 'runs the same arguments in the foreground when the background start fails'
      export STUB_BG_RC=1
      run_main() { zsh -f "$CBS" -n foo; calls; }
      When call run_main
      The output should equal "claude --bg -n foo
claude -n foo"
      The error should include "background start failed"
      The lines of error should equal 1
    End

    It 'leaves the session running when the tab goes away (SIGHUP)'
      export STUB_ATTACH=hup
      run_main() { zsh -f "$CBS" -n foo; calls; }
      When call run_main
      The output should equal "claude --bg -n foo
claude attach 6ae11e7b"
    End
  End

  Describe 'cbs::agent_view_pids'
    It 'finds the agent view among the descendants of the root, and only there'
      printf '%s\n' '#!/bin/sh' 'printf "%s\n" "100 1 zsh" "200 100 /x/claude attach ab" "300 200 /x/claude agents" "400 1 /x/claude agents"' >"$S/ps"
      When run command zsh -f -c 'source "$CBS"; cbs::agent_view_pids 100'
      The output should equal "300"
    End
  End

  Describe 'cbs::esc_watcher'
    # The root is a reader blocked on a FIFO that the fake ps kills on its 5th
    # call; its parent zsh reaps it, so the watcher sees it gone. It holds none
    # of shellspec's descriptors open: a straggler would stall the run. The
    # agent view is there for ps's first two calls only.
    It 'presses Esc while the agent view is up, and stops once it is gone'
      mkfifo "$S/hold"
      {
        printf '%s\n' '#!/bin/sh' 'n=$(cat "$S/ps.count" 2>/dev/null || echo 0); n=$((n + 1)); echo "$n" >"$S/ps.count"'
        printf '%s\n' 'ROOT=$(cat "$S/root")' 'echo "$ROOT 1 cat"'
        printf '%s\n' '[ "$n" -gt 2 ] || echo "999 $ROOT /x/claude agents"'
        printf '%s\n' '[ "$n" -lt 5 ] || kill "$ROOT" 2>/dev/null'
        printf '%s\n' 'exit 0'
      } >"$S/ps"
      watch() {
        zsh -f -c 'cat "$S/hold" >/dev/null 2>&1 </dev/null 3>&- 4>&- 5>&- 6>&- 7>&- 8>&- 9>&- &
          print -r -- $! >"$S/root"
          source "$CBS" && cbs::esc_watcher $!
          kill $! 2>/dev/null; :' 3>&- 4>&- 5>&- 6>&- 7>&- 8>&- 9>&-
        command grep -c -e 'send-key -b blk-1 escape' "$LOG"
      }
      When call watch
      The output should equal "2"
    End
  End
End
