# Tests for functions.d/claude.sh — the `claude` function that routes plain
# interactive starts inside Rex through claude-bg-session.
Describe 'functions.d/claude.sh — claude_bg::eligible and claude()'
  _src="$SHELLSPEC_PROJECT_ROOT/home/dot_config/zsh/functions.d/claude.sh"

  # elig ARGS… — run eligibility in a clean zsh child under a Rex-like env.
  elig() {
    zsh -f -c '
      source "'"$_src"'"
      claude_bg::eligible "$@"; print -r -- "rc=$?"
    ' elig "$@"
  }
  elig_env() { # elig_env VAR=val… -- ARGS… (env -i style overrides)
    local -a e=(); while [[ $1 != -- ]]; do e+=("$1"); shift; done; shift
    env "${e[@]}" zsh -f -c '
      source "'"$_src"'"
      claude_bg::eligible "$@"; print -r -- "rc=$?"
    ' elig "$@"
  }
  base() { printf '%s\n' REX_BLOCK=1 CLAUDE_BG_TTY=1; }

  Describe 'eligible'
    export REX_BLOCK=1 CLAUDE_BG_TTY=1
    unset CLAUDECODE CLAUDE_FOREGROUND
    It 'no args'
      When call elig
      The output should equal 'rc=0'
    End
    It '-n foo'
      When call elig -n foo
      The output should equal 'rc=0'
    End
    It '--model opus "fix it"'
      When call elig --model opus "fix it"
      The output should equal 'rc=0'
    End
    It '--model=opus'
      When call elig --model=opus
      The output should equal 'rc=0'
    End
    It '--resume ID'
      When call elig --resume 4fe906e3-31e0-4eea-89f5-dba57970e6c9
      The output should equal 'rc=0'
    End
    It '--dangerously-skip-permissions'
      When call elig --dangerously-skip-permissions
      The output should equal 'rc=0'
    End
  End

  Describe 'not eligible'
    export REX_BLOCK=1 CLAUDE_BG_TTY=1
    unset CLAUDECODE CLAUDE_FOREGROUND
    It '-p hi'
      When call elig -p hi
      The output should equal 'rc=1'
    End
    It '--resume'
      When call elig --resume
      The output should equal 'rc=1'
    End
    It '-r'
      When call elig -r
      The output should equal 'rc=1'
    End
    It 'agents'
      When call elig agents
      The output should equal 'rc=1'
    End
    It 'stop abc'
      When call elig stop abc
      The output should equal 'rc=1'
    End
    It '--help'
      When call elig --help
      The output should equal 'rc=1'
    End
    It '--print x'
      When call elig --print x
      The output should equal 'rc=1'
    End
    It '-c'
      When call elig -c
      The output should equal 'rc=1'
    End
    It 'a b'
      When call elig a b
      The output should equal 'rc=1'
    End
    It '--name'
      When call elig --name
      The output should equal 'rc=1'
    End
    It 'prompt starting with -'
      When call elig -n x -- -p
      The output should equal 'rc=1'
    End
  End

  Describe 'environment gates'
    It 'REX_BLOCK unset'
      When call elig_env -u REX_BLOCK CLAUDE_BG_TTY=1 --
      The output should equal 'rc=1'
    End
    It 'CLAUDECODE=1'
      When call elig_env REX_BLOCK=1 CLAUDE_BG_TTY=1 CLAUDECODE=1 --
      The output should equal 'rc=1'
    End
    It 'CLAUDE_FOREGROUND=1'
      When call elig_env REX_BLOCK=1 CLAUDE_BG_TTY=1 CLAUDE_FOREGROUND=1 --
      The output should equal 'rc=1'
    End
    It 'CLAUDE_BG_TTY=0'
      When call elig_env REX_BLOCK=1 CLAUDE_BG_TTY=0 --
      The output should equal 'rc=1'
    End
  End

  Describe 'claude()'
    setup() {
      D=$(mktemp -d)
      printf '#!/bin/sh\nprintf "stub:%%s\\n" "$*"\n' >"$D/claude"
      printf '#!/bin/sh\nprintf "bg:%%s\\n" "$*"\n' >"$D/bgs"
      chmod +x "$D/claude" "$D/bgs"
    }
    cleanup() { rm -rf "$D"; }
    BeforeEach setup
    AfterEach cleanup
    run() {
      env -u CLAUDECODE -u CLAUDE_FOREGROUND REX_BLOCK=1 CLAUDE_BG_TTY=1 \
        PATH="$D:$PATH" CLAUDE_BG_SESSION="$D/bgs" zsh -f -c '
        source "'"$_src"'"; claude "$@"' run "$@"
    }
    It 'passes -p hi through to the real claude unchanged'
      When call run -p hi
      The output should equal 'stub:-p hi'
    End
    It 'routes -n x through claude-bg-session'
      When call run -n x
      The output should equal 'bg:-n x'
    End
  End

  # A Rex pane restored after a server stop: its first prompt finds the
  # record claude-bg-session left for its block and runs --restore, once.
  Describe 'claude_bg::restore_once'
    setup() {
      D=$(mktemp -d)
      printf '#!/bin/sh\nprintf "bg:%%s\\n" "$*"\n' >"$D/bgs"
      chmod +x "$D/bgs"
      mkdir -p "$D/restore"
    }
    cleanup() { rm -rf "$D"; }
    BeforeEach setup
    AfterEach cleanup
    # first_prompt [VAR=val…] — register the hook as an interactive shell
    # would, run the precmd hooks twice, and show what is left registered.
    first_prompt() {
      env -u CLAUDECODE -u TMUX REX_BLOCK='block:01a2' CLAUDE_BG_TTY=1 \
        CBS_RESTORE_DIR="$D/restore" CLAUDE_BG_SESSION="$D/bgs" "$@" zsh -f -c '
        source "'"$_src"'"; precmd_functions+=(claude_bg::restore_once)
        local f; for f in $precmd_functions; $f; for f in $precmd_functions; $f
        print -r -- "left:${precmd_functions[*]}"'
    }
    It 'runs claude-bg-session --restore when the pane has a record, and only once'
      print -r -- 6ae11e7b >"$D/restore/block_01a2"
      When call first_prompt
      The output should equal 'bg:--restore
left:'
    End
    It 'does nothing for a pane with no record'
      When call first_prompt
      The output should equal 'left:'
    End
    It 'does nothing inside a Claude session'
      print -r -- 6ae11e7b >"$D/restore/block_01a2"
      When call first_prompt CLAUDECODE=1
      The output should equal 'left:'
    End
    It 'does nothing without a terminal'
      print -r -- 6ae11e7b >"$D/restore/block_01a2"
      When call first_prompt CLAUDE_BG_TTY=0
      The output should equal 'left:'
    End
    It 'registers itself in an interactive shell'
      When run command env REX_BLOCK=1 zsh -f -i -c 'source "'"$_src"'"; print -r -- ${precmd_functions[(I)claude_bg::restore_once]}'
      The output should equal '1'
    End
  End
End
