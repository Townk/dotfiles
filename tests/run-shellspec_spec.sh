# Tests for tests/run-shellspec.sh — the gate wrapper every make lane runs.
#
# shellspec 0.28.1 (the latest release) exits 0 whenever its error handler
# sees a stderr line: the handler `exit`s its pipeline subshell before the
# status echo, the third status arrives empty, and the empty value overwrites
# a real 101. One corrupted report record therefore turns a red run green.
# Each example below runs a throwaway shellspec project, isolated from this
# run's own SHELLSPEC_* environment with `env -i`.
Describe 'run-shellspec.sh'
  RUNNER="$PWD/tests/run-shellspec.sh"

  setup() {
    PROJ="$(mktemp -d)"
    mkdir "$PROJ/spec"
    echo '--shell zsh' > "$PROJ/.shellspec"
    # A US byte followed by an RS byte in a reported value (a US/RS record,
    # like input::form's output) breaks shellspec's report stream, so the
    # reporter writes to stderr and the error handler fires.
    { echo "Describe 'corrupts the report'"
      echo "  It 'has a US/RS record in its expectation'"
      echo "    When call printf 'a\\037b\\036c'"
      echo "    The output should equal \"a\$(printf '\\037')b\$(printf '\\036')c\""
      echo '  End'
      echo 'End'
    } > "$PROJ/spec/corrupt_spec.sh"
    { echo "Describe 'fails'"
      echo "  It 'fails'"
      echo '    When call false'
      echo '    The status should be success'
      echo '  End'
      echo 'End'
    } > "$PROJ/spec/fail_spec.sh"
    { echo "Describe 'passes'"
      echo "  It 'passes'"
      echo '    When call true'
      echo '    The status should be success'
      echo '  End'
      echo 'End'
    } > "$PROJ/spec/pass_spec.sh"
    { echo "Describe 'skips'"
      echo "  It 'skips'"
      echo "    Skip 'not today'"
      echo '    When call true'
      echo '    The status should be success'
      echo '  End'
      echo 'End'
    } > "$PROJ/spec/skip_spec.sh"
  }
  cleanup() { rm -rf "$PROJ"; }
  BeforeEach 'setup'
  AfterEach 'cleanup'

  inner() { (cd "$PROJ" && env -i PATH="$PATH" HOME="$HOME" "$@"); }

  It 'pins the upstream bug: plain shellspec exits 0 on an aborted run with a failure'
    Skip if 'complete-only: measured at 0.39 s in the fast suite' spec_complete_only
    spec_complete_only && return 0
    # If this starts failing, shellspec fixed its exit status; the wrapper
    # can go.
    When run inner shellspec spec/corrupt_spec.sh spec/fail_spec.sh
    The status should be success
    The output should include '1 failure'
    The error should include 'Aborted with status code'
  End

  It 'fails an aborted run that plain shellspec would pass'
    Skip if 'complete-only: measured at 0.40 s in the fast suite' spec_complete_only
    spec_complete_only && return 0
    When run inner "$RUNNER" spec/corrupt_spec.sh spec/fail_spec.sh
    The status should eq 102
    The output should include '1 failure'
    The error should include 'run-shellspec: shellspec aborted'
    The error should include 'run-shellspec: 2 examples, 1 failures, 0 skips in '
  End

  It 'fails an aborted run even when every example passed'
    Skip if 'complete-only: measured at 0.37 s in the fast suite' spec_complete_only
    spec_complete_only && return 0
    When run inner "$RUNNER" spec/corrupt_spec.sh spec/pass_spec.sh
    The status should eq 102
    The output should include '0 failures'
    The error should include 'run-shellspec: shellspec aborted'
  End

  It 'keeps the failure status of a clean run'
    Skip if 'complete-only: measured at 0.39 s in the fast suite' spec_complete_only
    spec_complete_only && return 0
    When run inner "$RUNNER" spec/fail_spec.sh
    The status should eq 101
    The output should include '1 failure'
    The error should include 'run-shellspec: 1 examples, 1 failures, 0 skips in '
  End

  It 'passes a clean green run'
    Skip if 'complete-only: measured at 0.38 s in the fast suite' spec_complete_only
    spec_complete_only && return 0
    When run inner "$RUNNER" spec/pass_spec.sh
    The status should be success
    The output should include '0 failures'
    The error should include 'run-shellspec: 1 examples, 0 failures, 0 skips in '
  End

  It 'counts skips in the summary line'
    Skip if 'complete-only: measured at 0.39 s in the fast suite' spec_complete_only
    spec_complete_only && return 0
    When run inner "$RUNNER" spec/skip_spec.sh spec/pass_spec.sh
    The status should be success
    The output should include '1 skip'
    The error should match pattern 'run-shellspec: 2 examples, 0 failures, 1 skips in [0-9]*m [0-9]*s'
  End

  It 'writes the summary line to stderr only'
    Skip if 'complete-only: measured at 0.38 s in the fast suite' spec_complete_only
    spec_complete_only && return 0
    When run inner "$RUNNER" spec/pass_spec.sh
    The status should be success
    The output should not include 'run-shellspec:'
    The error should include 'run-shellspec: 1 examples'
  End

  # Run from a shell, the specs must not see its terminal: a spec that read
  # it from a background job stopped the whole run (`suspended (tty input)`),
  # and specs that saw a tty failed where an agent's or CI's run passes. A
  # fake shellspec reports what it can reach, run under a pty (with_tty).
  It 'gives the specs no terminal, even run from one'
    reach() {
      bin="$PROJ/bin"; mkdir -p "$bin"
      { echo '#!/bin/sh'
        echo '[ -t 0 ] && echo "stdin: tty" || echo "stdin: not a tty"'
        echo '(: </dev/tty) 2>/dev/null && echo "/dev/tty: open" || echo "/dev/tty: none"'
        echo 'echo "colour: ${FORCE_COLOR:-unset} $*"'
        echo 'echo "1 example, 0 failures"'
      } > "$bin/shellspec"
      chmod +x "$bin/shellspec"
      with_tty env RUN_SHELLSPEC_BIN="$bin/shellspec" SPEC_RUN_TOAST=0 zsh -f "$RUNNER" 2>/dev/null |
        tr -d '\r' | grep -oE '(stdin|/dev/tty|colour): [a-z -]+'
    }
    When call reach
    # Colour for shellspec's own report through --color, never FORCE_COLOR:
    # every spec would inherit that (python 3.13 colours its tracebacks).
    The output should equal "stdin: not a tty
/dev/tty: none
colour: unset --color"
  End
End
