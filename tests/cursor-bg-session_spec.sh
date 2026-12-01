# Tests for cursor-bg-session (home/dot_local/libexec/
# executable_cursor-bg-session): start a Cursor agent as a persistent session
# (`agent persist`), attach to one, or resume a chat, and close the pane when
# that returns 0.
#
# cursor-agent and rex are fakes behind the script's seams (CURSOR_BIN, REX_BIN).
# Both write to ONE ordered log, because what is pinned is the order: the
# agent's command, then the close.

CUS="$SHELLSPEC_PROJECT_ROOT/home/dot_local/libexec/executable_cursor-bg-session"

Describe 'cursor-bg-session'
  setup() {
    spec_sandbox
    S=$SANDBOX
    export S LOG="$SANDBOX/calls.log" CUS
    : >"$LOG"
    # agent: logs its arguments and returns STUB_RC (a /detach is 0).
    printf '%s\n' '#!/bin/sh' 'printf "agent %s\n" "$*" >>"$LOG"' 'exit "${STUB_RC:-0}"' >"$S/agent"
    printf '%s\n' '#!/bin/sh' 'printf "rex %s\n" "$*" >>"$LOG"' >"$S/rex"
    chmod +x "$S/agent" "$S/rex"
    export CURSOR_BIN="$S/agent" REX_BIN="$S/rex"
    export MUX_LIB="$SHELLSPEC_PROJECT_ROOT/home/dot_local/lib" REX_BLOCK=blk-1
    unset REX_SESSION TMUX MUX_BACKEND MUX_REX_BIN STUB_RC
  }
  BeforeEach setup

  # The log without the shim's own calls (they all carry --autostart=false).
  calls() { command grep -v -e '--autostart=false' "$LOG"; }

  It 'starts a persistent session with the arguments it was given, then closes the pane'
    run_main() { zsh -f "$CUS" --model sonnet -- "-v is broken"; echo "rc $?"; calls; }
    When call run_main
    The output should equal "rc 0
agent persist --model sonnet -- -v is broken
rex block close blk-1"
  End

  It 'never adds --trust: the Workspace Trust question is left to the person'
    run_main() { zsh -f "$CUS"; calls; }
    When call run_main
    The output should equal "agent persist
rex block close blk-1"
  End

  It 'attaches a running session with --attach, then closes the pane'
    run_main() { zsh -f "$CUS" --attach cursor-x-1-abc; echo "rc $?"; calls; }
    When call run_main
    The output should equal "rc 0
agent persist attach cursor-x-1-abc
rex block close blk-1"
  End

  It 'resumes a chat in the foreground with --resume, then closes the pane'
    run_main() { zsh -f "$CUS" --resume acf1eadc; echo "rc $?"; calls; }
    When call run_main
    The output should equal "rc 0
agent --resume acf1eadc
rex block close blk-1"
  End

  It 'keeps the pane when the command failed, and returns what it returned'
    export STUB_RC=3
    run_main() { zsh -f "$CUS" --attach bogus-id; echo "rc $?"; calls; }
    When call run_main
    The output should equal "rc 3
agent persist attach bogus-id"
  End

  It 'refuses --attach and --resume without their argument'
    run_main() { zsh -f "$CUS" --attach; echo "rc $?"; zsh -f "$CUS" --resume ""; echo "rc $?"; calls || :; }
    When call run_main
    The output should equal "rc 2
rc 2"
    The error should include "usage"
  End

  It 'closes nothing outside Rex'
    unset REX_BLOCK
    run_main() { zsh -f "$CUS" --attach s1; echo "rc $?"; calls; }
    When call run_main
    The output should equal "rc 0
agent persist attach s1"
  End

  # `agent` is the same CLI under its short name, and `cursor` is the GUI
  # app's launcher: with no CURSOR_BIN, only `cursor-agent` may run. Nothing
  # runs unless PATH finds the stub first.
  It 'runs cursor-agent from PATH when CURSOR_BIN is unset, never agent or cursor'
    for n in cursor-agent agent cursor; do
      printf '%s\n' '#!/bin/sh' "printf \"$n %s\\n\" \"\$*\" >>\"\$LOG\"" >"$S/$n"
      chmod +x "$S/$n"
    done
    spec_path_prepend "$S"
    unset CURSOR_BIN
    run_main() {
      [ "$(command -v cursor-agent)" = "$S/cursor-agent" ] || { echo "not the stub"; return 1; }
      zsh -f "$CUS" --resume acf1eadc; zsh -f "$CUS" --attach s1; calls
    }
    When call run_main
    The output should equal "cursor-agent --resume acf1eadc
rex block close blk-1
cursor-agent persist attach s1
rex block close blk-1"
  End

  It 'runs nothing when sourced'
    sourced() { zsh -f -c 'source "$CUS"; whence -w cus::close_pane main'; calls || :; }
    When call sourced
    The output should equal "cus::close_pane: function
main: function"
  End
End
