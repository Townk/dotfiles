# rex-pane-tint: the helper the Rex tint watcher calls. Only the refusals are
# testable without a terminal: the tint itself is an OSC 11 written to a
# pane's tty, checked live (docs/mux-parity.md, "Per-host background tint").

Describe 'rex-pane-tint'
  helper() {
    MUX_LIB="$SHELLSPEC_PROJECT_ROOT/home/dot_local/lib" \
      zsh "$SHELLSPEC_PROJECT_ROOT/home/dot_config/mux/scripts/executable_rex-pane-tint" "$@"
  }

  It 'does not tint a process that is not ssh'
    sleep 5 &
    pid=$!
    When call helper set "$pid"
    The status should eq 1
    The output should equal ''
    kill "$pid" 2>/dev/null
  End

  It 'writes nothing for a process with no terminal'
    # The suite runs with no controlling terminal (tests/run-shellspec.sh).
    sleep 5 &
    pid=$!
    When call helper reset "$pid"
    The status should eq 1
    kill "$pid" 2>/dev/null
  End

  It 'refuses an unknown mode'
    When call helper bogus
    The status should eq 2
    The stderr should include 'usage: rex-pane-tint'
  End
End
