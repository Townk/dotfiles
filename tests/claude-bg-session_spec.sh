# Tests for claude-bg-session (home/dot_local/libexec/
# executable_claude-bg-session): start or resume a Claude Code session in the
# background, attach to it, and end it when the attach returns.
#
# claude, rex, pgrep and ps are fakes behind the script's seams (CLAUDE_BIN,
# REX_BIN, CBS_PGREP, CBS_PS). claude and rex write to ONE ordered log, because what is
# pinned is the order: start, attach, stop, close. The virtual clock carries
# the watcher's naps; nothing here waits on the real one.

CBS="$SHELLSPEC_PROJECT_ROOT/home/dot_local/libexec/executable_claude-bg-session"

Describe 'claude-bg-session'
  setup() {
    spec_sandbox
    S=$SANDBOX
    export S LOG="$SANDBOX/calls.log" CBS
    : >"$LOG"
    # claude: --bg prints what 2.1.332 prints (STUB_BG_OUT=noid: a line with
    # no id in it). attach records its parent (the script: the watcher's
    # root) and can send it a SIGHUP, as a closed tab does, or
    # (STUB_ATTACH=agents) sit in the agent view until the watcher's Esc
    # arrives through $S/esc.fifo, as /exit does.
    {
      printf '%s\n' '#!/bin/sh' 'printf "claude %s\n" "$*" >>"$LOG"' 'case "$1" in'
      printf '%s\n' '  --bg) [ "${STUB_BG_RC:-0}" = 0 ] || exit "$STUB_BG_RC"'
      printf '%s\n' '        [ "${STUB_BG_OUT:-}" != noid ] || { echo "something new happened"; exit 0; }'
      printf '%s\n' '        printf "Starting background service…\nbackgrounded · 6ae11e7b (idle — send a prompt to start)\n"; exit 0 ;;'
      printf '%s\n' '  agents) [ "${STUB_LIST_RC:-0}" = 0 ] || exit "$STUB_LIST_RC"; cat "$S/agents.json" 2>/dev/null || echo "[]"; exit 0 ;;'
      printf '%s\n' '  attach) cat "$CBS_RESTORE_DIR/blk-1" >"$S/marked" 2>/dev/null; echo "$PPID" >"$S/root.pid"; [ "${STUB_ATTACH:-}" != hup ] || kill -HUP "$PPID"'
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
    # pgrep -P / ps -p: no processes, unless STUB_AGENTS=1: then an agent
    # view (99999) is a child of the attach's parent, the script, until the
    # first Esc.
    {
      printf '%s\n' '#!/bin/sh' '[ "${STUB_AGENTS:-}" = 1 ] || exit 1' 'root=$(cat "$S/root.pid" 2>/dev/null)'
      printf '%s\n' '[ -n "$root" ] && [ ! -e "$S/esc.done" ] || exit 1'
      printf '%s\n' 'case ",$2," in *",$root,"*) echo 99999 ;; *) exit 1 ;; esac'
    } >"$S/pgrep"
    {
      printf '%s\n' '#!/bin/sh' '[ "${STUB_AGENTS:-}" = 1 ] || exit 1'
      printf '%s\n' 'case ",$4," in *,99999,*) echo "99999 /x/claude agents" ;; esac'
    } >"$S/ps"
    chmod +x "$S/claude" "$S/rex" "$S/pgrep" "$S/ps"
    export CLAUDE_BIN="$S/claude" REX_BIN="$S/rex" CBS_PGREP="$S/pgrep" CBS_PS="$S/ps"
    export MUX_LIB="$SHELLSPEC_PROJECT_ROOT/home/dot_local/lib" REX_BLOCK=blk-1
    unset REX_SESSION TMUX MUX_BACKEND MUX_REX_BIN STUB_BG_RC STUB_BG_OUT STUB_ATTACH STUB_ATTACH_RC STUB_FG_RC STUB_AGENTS STUB_LIST_RC
    # Restore records (one file per pane) and claude's jobs dir live here.
    export CBS_RESTORE_DIR="$S/restore" CLAUDE_CONFIG_DIR="$S/chome"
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
    STARTING='claude-bg-session: starting claude in the background…'
    DETACHED='claude-bg-session: detached; `claude attach 6ae11e7b` reopens it (or the agents panel)'

    It 'starts in the background, attaches, then stops the session and closes the pane'
      mkfifo "$S/esc.fifo"
      export STUB_ATTACH=agents STUB_AGENTS=1
      run_main() { zsh -f "$CBS" -n foo; echo "rc $?"; calls; command ls -A "$S/tmp"; }
      When call run_main
      The output should equal "rc 0
claude --bg -n foo
claude attach 6ae11e7b
rex send-key -b blk-1 escape
claude stop 6ae11e7b
rex block close blk-1"
      The error should equal "$STARTING"
    End

    It 'leaves the session running when the attach ends without the agent view (Ctrl+Z), and says how to reopen it'
      run_main() { zsh -f "$CBS" -n foo; echo "rc $?"; calls; command ls -A "$S/tmp"; }
      When call run_main
      The output should equal "rc 0
claude --bg -n foo
claude attach 6ae11e7b"
      The error should equal "$STARTING
$DETACHED"
    End

    It 'returns what the attach returned when it ended without the agent view, saying nothing of a detach'
      export STUB_ATTACH_RC=3
      run_main() { zsh -f "$CBS" -n foo; echo "rc $?"; calls; }
      When call run_main
      The output should equal "rc 3
claude --bg -n foo
claude attach 6ae11e7b"
      The error should equal "$STARTING"
    End

    It 'attaches a running session with --attach: no start, and stopped and closed after the agent view'
      mkfifo "$S/esc.fifo"
      export STUB_ATTACH=agents STUB_AGENTS=1
      run_main() { zsh -f "$CBS" --attach abc; echo "rc $?"; calls; command ls -A "$S/tmp"; }
      When call run_main
      The output should equal "rc 0
claude attach abc
rex send-key -b blk-1 escape
claude stop abc
rex block close blk-1"
    End

    It 'leaves a session it attached with --attach running when the agent view never came'
      run_main() { zsh -f "$CBS" --attach abc; echo "rc $?"; calls; command ls -A "$S/tmp"; }
      When call run_main
      The output should equal "rc 0
claude attach abc"
      The error should equal 'claude-bg-session: detached; `claude attach abc` reopens it (or the agents panel)'
    End

    It 'refuses --attach without an id'
      run_main() { zsh -f "$CBS" --attach; echo "rc $?"; calls || :; }
      When call run_main
      The output should equal "rc 2"
      The error should include "usage"
    End

    It 'does not run a second claude in the foreground when the background start named no id'
      export STUB_BG_OUT=noid
      run_main() { zsh -f "$CBS" -n foo; echo "rc $?"; calls; }
      When call run_main
      The output should equal "rc 1
claude --bg -n foo"
      The error should equal "$STARTING
something new happened
claude-bg-session: started in the background; find it with \`claude agents\`"
    End

    It 'names the tab after -n through the mux shim'
      printf '%s\n' '{"windows":[{"window_id":"w1","layers":[{"blocks":[{"block_id":"blk-1"}]}]}]}' >"$S/view.json"
      run_main() { zsh -f "$CBS" -n foo; command grep -e 'window rename' "$LOG"; }
      When call run_main
      The output should equal "rex --autostart=false --timeout 3s window rename -s blk-1 w1 foo"
      The error should equal "$STARTING
$DETACHED"
    End

    It 'runs the same arguments in the foreground when the background start fails'
      export STUB_BG_RC=1
      run_main() { zsh -f "$CBS" -n foo; calls; }
      When call run_main
      The output should equal "claude --bg -n foo
claude -n foo"
      The error should equal "$STARTING
claude-bg-session: background start failed; running claude in the foreground"
    End

    It 'leaves the session running when the tab goes away (SIGHUP)'
      export STUB_ATTACH=hup
      run_main() { zsh -f "$CBS" -n foo; calls; }
      When call run_main
      The output should equal "claude --bg -n foo
claude attach 6ae11e7b"
      The error should equal "$STARTING"
    End
  End

  # The restore record: which session this pane shows, kept only while the
  # attach runs, and left behind when the pane is killed (server stop), so the
  # restored pane's first prompt can bring the session back.
  Describe 'restore record'
    It 'records the session for the pane during the attach, and forgets it when the attach returns'
      run_main() { zsh -f "$CBS" -n foo 2>/dev/null; cat "$S/marked"; command ls -A "$S/restore"; }
      When call run_main
      The output should equal "6ae11e7b"
    End

    It 'keeps the record when the pane is killed (SIGHUP), as a server stop does'
      export STUB_ATTACH=hup
      run_main() { zsh -f "$CBS" -n foo 2>/dev/null; cat "$S/restore/blk-1"; }
      When call run_main
      The output should equal "6ae11e7b"
    End

    It 'forgets the record when the session is left from the terminal'
      mkfifo "$S/esc.fifo"
      export STUB_ATTACH=agents STUB_AGENTS=1
      run_main() { zsh -f "$CBS" --attach abcdef12; cat "$S/marked"; command ls -A "$S/restore"; }
      When call run_main
      The output should equal "abcdef12"
    End

    It 'records nothing outside Rex (inside tmux)'
      export TMUX=/tmp/x,1,0
      run_main() { zsh -f "$CBS" -n foo 2>/dev/null; command ls -A "$S/restore" 2>/dev/null; cat "$S/marked" 2>/dev/null; echo end; }
      When call run_main
      The output should equal "end"
    End

    It 'names the file after the block id made safe for a file name'
      export REX_BLOCK='block:01a2/x' STUB_ATTACH=hup
      run_main() { zsh -f "$CBS" -n foo 2>/dev/null; command ls -A "$S/restore"; }
      When call run_main
      The output should equal "block_01a2_x"
    End
  End

  Describe 'main --restore'
    record() { mkdir -p "$S/restore"; print -r -- "$1" >"$S/restore/blk-1"; }
    job() { mkdir -p "$S/chome/jobs/$1"; print -r -- "$2" >"$S/chome/jobs/$1/state.json"; }

    It 'attaches the recorded session when it is still running, consuming the record'
      record 6ae11e7b
      printf '%s\n' '[{"id":"6ae11e7b","sessionId":"6ae11e7b-1111","pid":42,"kind":"background"}]' >"$S/agents.json"
      run_main() { zsh -f "$CBS" --restore; echo "rc $?"; calls; command ls -A "$S/restore"; }
      When call run_main
      The output should equal "rc 0
claude agents --json
claude attach 6ae11e7b"
      The error should include "restoring"
    End

    It 'resumes the recorded session by its session id when it is no longer running'
      record 6ae11e7b
      printf '%s\n' '[{"id":"0000aaaa","sessionId":"x","pid":42}]' >"$S/agents.json"
      job 6ae11e7b '{"sessionId":"6ae11e7b-1111","resumeSessionId":"6ae11e7b-2222"}'
      run_main() { zsh -f "$CBS" --restore; echo "rc $?"; calls; command ls -A "$S/restore"; }
      When call run_main
      The output should equal "rc 0
claude agents --json
claude --bg --resume 6ae11e7b-2222
claude attach 6ae11e7b"
      The error should include "restoring"
    End

    It 'does nothing when this pane has no record'
      run_main() { zsh -f "$CBS" --restore; echo "rc $?"; calls || :; }
      When call run_main
      The output should equal "rc 1"
    End

    It 'refuses, rather than risk a copy, when the running sessions cannot be listed'
      record 6ae11e7b
      export STUB_LIST_RC=1
      run_main() { zsh -f "$CBS" --restore; echo "rc $?"; calls; command ls -A "$S/restore"; }
      When call run_main
      The output should equal "rc 1
claude agents --json"
      The error should include "claude attach 6ae11e7b"
    End

    It 'says so when the session is neither running nor resumable'
      record 6ae11e7b
      run_main() { zsh -f "$CBS" --restore; echo "rc $?"; calls; }
      When call run_main
      The output should equal "rc 1
claude agents --json"
      The error should include "6ae11e7b"
    End

    It 'ignores a record that does not hold a session id'
      record 'rm -rf /'
      run_main() { zsh -f "$CBS" --restore; echo "rc $?"; calls || :; command ls -A "$S/restore"; }
      When call run_main
      The output should equal "rc 1"
    End

    It 'prunes records older than 14 days left by panes that are gone'
      mkdir -p "$S/restore"
      print -r -- 0000aaaa >"$S/restore/old-pane"
      print -r -- 0000bbbb >"$S/restore/new-pane"
      touch -t 202001010000 "$S/restore/old-pane"
      run_main() { zsh -f "$CBS" --restore; command ls -A "$S/restore"; }
      When call run_main
      The output should equal "new-pane"
    End
  End

  Describe 'cbs::agent_view_pids'
    # A process table in $S/procs ("pid ppid args"), served the way the
    # script asks: pgrep -P <ppid,…> for children, ps -o pid=,args= -p <pid,…>.
    procs_fakes() {
      printf '%s\n' "$@" >"$S/procs"
      {
        printf '%s\n' '#!/bin/sh' 'echo "pgrep $*" >>"$S/walk.log"'
        printf '%s\n' 'awk -v l=",$2," '"'"'index(l, "," $2 ",") { print $1; n++ } END { exit !n }'"'"' "$S/procs"'
      } >"$S/pgrep"
      {
        printf '%s\n' '#!/bin/sh' 'echo "ps $*" >>"$S/walk.log"'
        printf '%s\n' 'awk -v l=",$4," '"'"'index(l, "," $1 ",") { p = $1; $1 = ""; $2 = ""; sub(/^ +/, ""); print p, $0 }'"'"' "$S/procs"'
      } >"$S/ps"
    }

    It 'finds the agent view among the descendants of the root, and only there'
      procs_fakes "100 1 zsh" "200 100 /x/claude attach ab" "300 200 /x/claude agents" "400 1 /x/claude agents" \
        "500 1 /x/node /x/claude agents" "600 200 /x/node /y/claude.exe agents --all"
      When run command zsh -f -c 'source "$CBS"; cbs::agent_view_pids 100'
      The output should equal "300
600"
    End

    It 'walks only the root'"'"'s tree: children level by level, then one ps for what it found'
      procs_fakes "100 1 zsh" "200 100 /x/claude attach ab" "300 200 /x/claude agents" "400 1 /x/other"
      walk() { zsh -f -c 'source "$CBS"; cbs::agent_view_pids 100' >/dev/null; cat "$S/walk.log"; }
      When call walk
      The output should equal "pgrep -P 100
pgrep -P 200
pgrep -P 300
ps -o pid=,args= -p 200,300"
    End
  End

  Describe 'cbs::esc_watcher'
    # The root is a reader blocked on a FIFO that the fake pgrep kills on its
    # 5th look at the root's children; its parent zsh reaps it, so the
    # watcher sees it gone. It holds none of shellspec's descriptors open: a
    # straggler would stall the run. The agent view (999) is the root's child
    # for the first two looks only.
    It 'presses Esc while the agent view is up, and stops once it is gone'
      mkfifo "$S/hold"
      {
        printf '%s\n' '#!/bin/sh' 'ROOT=$(cat "$S/root")' '[ "$2" = "$ROOT" ] || exit 1'
        printf '%s\n' 'n=$(cat "$S/pgrep.count" 2>/dev/null || echo 0); n=$((n + 1)); echo "$n" >"$S/pgrep.count"'
        printf '%s\n' '[ "$n" -lt 5 ] || kill "$ROOT" 2>/dev/null'
        printf '%s\n' '[ "$n" -gt 2 ] || { echo 999; exit 0; }' 'exit 1'
      } >"$S/pgrep"
      printf '%s\n' '#!/bin/sh' 'echo "999 /x/claude agents"' >"$S/ps"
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
