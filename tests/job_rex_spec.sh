# job/rex.zsh — a job's tab in Rex's Jobs session: resolving the rex client,
# opening the tab, and scheduling it from job::start. Hermetic: JOB_STATE_ROOT
# lives in a sandbox; pueue, tmux and rex are fakes (JOB_PUEUE_BIN,
# JOB_TMUX_BIN, JOB_REX_BIN) and no Rex server is ever consulted.
Describe 'job/rex.zsh'
  Include tests/job_helper.sh
  JOBLIB="$SHELLSPEC_PROJECT_ROOT/home/dot_local/lib/job.zsh"

  # The three fakes, written once for the file into a directory the examples
  # share (job_helper.sh: job_fixture_script). They keep nothing beside
  # themselves: the rex log and every fixture are named by variables the
  # example exports, and live in its own sandbox.
  fixtures() {
    JOB_FX="$SHELLSPEC_TMPBASE/job-fx"
    job_fixture_script "$JOB_FX/pueue" <<'EOS'
#!/bin/sh
case "$1" in
  add) echo 7 ;;
  status) echo '{}' ;;
esac
exit 0
EOS
    job_fixture_script "$JOB_FX/tmux" <<'EOS'
#!/bin/sh
exit 0
EOS
    # rex: records argv to JOB_FAKE_REX_LOG. `whoami` exits
    # JOB_FAKE_REX_WHOAMI_RC (4 = no server); with JOB_FAKE_REX_GATE naming a
    # FIFO it first writes a line there, so it is held until the example
    # reads it. `ls --json` prints the JOB_FAKE_REX_LS fixture. `new` exits
    # JOB_FAKE_REX_NEW_RC when set; otherwise it adds the Jobs session to the
    # ls fixture and answers like the real CLI; with JOB_FAKE_REX_NEW_HOLD
    # naming a FIFO it first writes `new` there and then stays in flight
    # until the example writes a line to <that FIFO>.go (one example holds
    # the first of two openers inside its create with it).
    # `block ls` prints the JOB_FAKE_REX_BLOCKS fixture and, like the real
    # CLI, exits 1 when the ls fixture has no Jobs session; `block close`
    # notes in JOB_FAKE_REX_CLOSING_SEEN whether $JOB_STATE_ROOT/.rex_closing
    # lists the block at that moment, then exits JOB_FAKE_REX_CLOSE_RC.
    # `window ls` prints the JOB_FAKE_REX_WINDOWS fixture when it exists
    # (the Jobs session's tabs and their labels), else no tabs.
    job_fixture_script "$JOB_FX/rex" <<'EOS'
#!/bin/sh
printf '%s\n' "$*" >> "$JOB_FAKE_REX_LOG"
# emit <file>: cat, in the shell (the fake answers every rex call of every
# example: a process saved here is saved a few hundred times).
emit() { while IFS= read -r l || [ -n "$l" ]; do printf '%s\n' "$l"; done < "$1"; }
case "$*" in
  *' whoami'*)
    [ -p "${JOB_FAKE_REX_GATE:-}" ] && echo whoami > "$JOB_FAKE_REX_GATE"
    exit "${JOB_FAKE_REX_WHOAMI_RC:-0}"
    ;;
  *' block ls '*)
    case $(emit "$JOB_FAKE_REX_LS") in *'"label":"Jobs"'*) ;; *) exit 1 ;; esac
    emit "$JOB_FAKE_REX_BLOCKS"
    ;;
  *' window ls '*)
    if [ -f "${JOB_FAKE_REX_WINDOWS:-}" ]; then emit "$JOB_FAKE_REX_WINDOWS"; else echo '{"windows":[]}'; fi
    ;;
  *' block close '*)
    for a; do last=$a; done
    if grep -q "^[0-9]* $last\$" "$JOB_STATE_ROOT/.rex_closing" 2>/dev/null; then
      echo "listed $last" >> "$JOB_FAKE_REX_CLOSING_SEEN"
    else
      echo "unlisted $last" >> "$JOB_FAKE_REX_CLOSING_SEEN"
    fi
    exit "${JOB_FAKE_REX_CLOSE_RC:-0}"
    ;;
  *' ls --json'*) emit "$JOB_FAKE_REX_LS" ;;
  *' window new '*)
    echo '{"window_id":"window:w2","block_ids":["block:b2"]}'
    ;;
  *' new Jobs '*)
    [ -n "${JOB_FAKE_REX_NEW_RC:-}" ] && exit "$JOB_FAKE_REX_NEW_RC"
    if [ -p "${JOB_FAKE_REX_NEW_HOLD:-}" ]; then
      echo new > "$JOB_FAKE_REX_NEW_HOLD"
      read -r _ < "$JOB_FAKE_REX_NEW_HOLD.go"
    fi
    printf '%s\n' '{"sessions":[{"session_id":"session:main","label":"Main"},{"session_id":"session:jobs","label":"Jobs"}]}' \
      > "$JOB_FAKE_REX_LS"
    echo '{"session_id":"session:jobs","initial_windows":[{"window_id":"window:w1","block_ids":["block:b1"]}]}'
    ;;
esac
exit 0
EOS
  }
  BeforeAll 'fixtures'

  setup() {
    job_sandbox job; JOB_SANDBOX=$SANDBOX
    # job::_rex_log writes under $XDG_CACHE_HOME/jobs, never the real cache.
    export JOB_STATE_ROOT="$JOB_SANDBOX/state" JOB_CLI="$JOB_SANDBOX/job" \
      JOB_PUEUE_BIN="$JOB_FX/pueue" JOB_TMUX_BIN="$JOB_FX/tmux" JOB_REX_BIN="$JOB_FX/rex" \
      JOB_FAKE_REX_LOG="$JOB_SANDBOX/rex.log" JOB_FAKE_REX_CLOSING_SEEN="$JOB_SANDBOX/closing.seen" \
      JOB_FAKE_REX_LS="$JOB_SANDBOX/ls.json" JOB_FAKE_REX_BLOCKS="$JOB_SANDBOX/blocks.json" \
      JOB_FAKE_REX_WINDOWS="$JOB_SANDBOX/windows.json" \
      JOB_FOLLOW_DELAY=0 XDG_CACHE_HOME="$JOB_SANDBOX/cache"
    printf '%s\n' '{"blocks":[]}' > "$JOB_FAKE_REX_BLOCKS"
    printf '%s\n' '{"sessions":[{"session_id":"session:main","label":"Main"}]}' \
      > "$JOB_FAKE_REX_LS"
  }
  # After each example the sandbox goes, as it always did: with zf_rm, rm as
  # a zsh builtin (job_sandbox loads it). Silent: a hook may not write to
  # stderr, and a straggler can still be creating files in there.
  cleanup() { zf_rm -rf -- "$JOB_SANDBOX" 2>/dev/null || :; }
  BeforeEach 'setup'
  AfterEach 'cleanup'

  # -f: this repo's ~/.zshenv would re-export XDG vars over the sandbox.
  run_job() {
    zsh -f -c 'source "$1" >/dev/null 2>&1 || exit 99; shift; "$@"' \
      -- "$JOBLIB" "$@"
  }
  meta() {
    mkdir -p "$JOB_STATE_ROOT/$1"
    printf '{"title":"%s","notify":"all","pueue_id":7}\n' "$2" \
      > "$JOB_STATE_ROOT/$1/meta.json"
  }
  jobs_session() {
    printf '%s\n' '{"sessions":[{"session_id":"session:main","label":"Main"},{"session_id":"session:jobs","label":"Jobs"}]}' \
      > "$JOB_FAKE_REX_LS"
  }
  # joined <command…> — run it, then block until every process it left
  # behind has ended. job::start's tab step is disowned (`&!`) and outlives
  # the zsh that scheduled it, so there is no pid to `wait` for. It does
  # inherit fd 9, the write end of a FIFO, and holds it until it exits: the
  # reader below sees end-of-file when the last holder is gone. After that
  # the rex log is final, and "no tab was opened" is a fact, not a guess
  # about how long to look.
  joined() {
    local fifo joiner rc=0
    # One name will do: the FIFO is gone again before `joined` returns, and
    # a sandbox belongs to one example.
    fifo="$JOB_SANDBOX/join.fifo"; mkfifo "$fifo" || return 1
    cat "$fifo" > /dev/null &
    joiner=$!
    "$@" 9> "$fifo" || rc=$?
    wait "$joiner"
    zf_rm -f -- "$fifo"
    return $rc
  }
  # The rex log has a line matching $1. No polling: ask after `joined`.
  wait_log() { grep -q -- "$1" "$JOB_FAKE_REX_LOG" 2>/dev/null; }
  opens() { grep -c ' new ' "$JOB_FAKE_REX_LOG" 2>/dev/null || :; }

  Describe 'job::_rex'
    It 'falls back to the CLI bundled in the Rex app'
      bundled() {
        local app="$JOB_SANDBOX/home/Library/Application Support/com.superlogical.rex/RexServer/Versions/Current/Rex Server.app/Contents/MacOS"
        mkdir -p "$app"
        printf '#!/bin/sh\n' > "$app/rex"; chmod +x "$app/rex"
        HOME="$JOB_SANDBOX/home" PATH=/usr/bin:/bin JOB_REX_BIN= \
          run_job job::_rex
      }
      When call bundled
      The output should end with "Contents/MacOS/rex"
      The status should be success
    End

    It 'fails when no rex is found anywhere'
      When call env HOME="$JOB_SANDBOX/home" PATH=/usr/bin:/bin JOB_REX_BIN= \
        zsh -f -c 'source "$1" >/dev/null 2>&1 || exit 99; job::_rex' -- "$JOBLIB"
      The status should equal 1
      The output should equal ""
    End
  End

  Describe 'job::_rex_open_tab'
    It 'creates the Jobs session for the first job'
      opened() {
        meta j1 "Remux"
        run_job job::_rex_open_tab j1 || return 1
        cat "$JOB_FAKE_REX_LOG"
        cat "$JOB_STATE_ROOT/.rex_session"
      }
      When call opened
      The line 2 of output should equal "--autostart=false --timeout 5s new Jobs --window=Remux --json -- $JOB_CLI follow j1"
      The output should include "session:jobs"
      The status should be success
    End

    It 'adds a tab when the session exists'
      opened() {
        meta j1 "Remux"; jobs_session
        run_job job::_rex_open_tab j1 || return 1
        cat "$JOB_FAKE_REX_LOG"
        cat "$JOB_STATE_ROOT/.rex_session"
      }
      When call opened
      The line 2 of output should equal "--autostart=false --timeout 5s window new -s Jobs Remux --focus=false --json -- $JOB_CLI follow j1"
      The output should include "session:jobs"
      The status should be success
    End

    # No wait: the first opener is held INSIDE its create (the fake's `new`
    # says it is there and stays in flight), so it has seen "no Jobs
    # session" and holds the lock. The second is started then. Its wait for
    # the lock is in the kernel; job::_rex_lock announces it at the stepped
    # clock's gate (common::blocking), which is how the example knows the
    # second opener reached a HELD lock. Both events come down one FIFO:
    # with no lock the second would reach `new` instead, and the example
    # would say so rather than hang.
    It 'creates one session for two simultaneous jobs'
      Skip if 'complete-only: the second opener waits a real second in zsystem flock (lock::hold retries at 1 s)' spec_complete_only
      both() {
        local p1 p2 w first second
        export JOB_FAKE_REX_NEW_HOLD="$JOB_SANDBOX/new"
        mkfifo "$JOB_FAKE_REX_NEW_HOLD" "$JOB_FAKE_REX_NEW_HOLD.go"
        meta j1 "One"; meta j2 "Two"
        spec_clock_set 1000
        spec_clock_stepped
        run_job job::_rex_open_tab j1 & p1=$!
        read -r first < "$JOB_FAKE_REX_NEW_HOLD"
        run_job job::_rex_open_tab j2 & p2=$!
        ( spec_clock_held; echo "waits for ${SPEC_CLOCK_HELD##* }" > "$JOB_FAKE_REX_NEW_HOLD" ) & w=$!
        read -r second < "$JOB_FAKE_REX_NEW_HOLD"
        kill "$w" 2>/dev/null; wait "$w" 2>/dev/null
        # The second goes on to its blocking lock; then the first finishes.
        spec_clock_release
        echo go > "$JOB_FAKE_REX_NEW_HOLD.go"
        wait "$p1" "$p2"
        echo "new=$(grep -c ' new Jobs ' "$JOB_FAKE_REX_LOG")"
        echo "window=$(grep -c ' window new ' "$JOB_FAKE_REX_LOG")"
        echo "first: $first, second: $second"
      }
      When call both
      The line 1 of output should equal "new=1"
      The line 2 of output should equal "window=1"
      The line 3 of output should equal "first: new, second: waits for rex.lock"
    End

    It 'opens a tab for a 200-character, two-line title'
      long() {
        local t
        t="$(printf 'a%.0s' $(seq 1 100))
$(printf 'b%.0s' $(seq 1 99))"
        mkdir -p "$JOB_STATE_ROOT/j1"
        jq -n --arg t "$t" '{title:$t, notify:"all", pueue_id:7}' \
          > "$JOB_STATE_ROOT/j1/meta.json"
        run_job job::_rex_open_tab j1 || return 1
        # The label is the argument after --window: one line, ≤128 chars.
        job_lines "$JOB_FAKE_REX_LOG"
        sed -n 's/.* --window=\(.*\) --json .*/\1/p' "$JOB_FAKE_REX_LOG"
      }
      When call long
      The line 1 of output should equal 2
      The line 2 of output should equal "$(printf 'a%.0s' $(seq 1 100)) $(printf 'b%.0s' $(seq 1 27))"
    End

    It 'creates nothing when the session list cannot be read'
      unreadable() {
        meta j1 "Remux"
        printf 'not json\n' > "$JOB_FAKE_REX_LS"
        run_job job::_rex_open_tab j1
        echo "rc=$? opens=$(opens)"
      }
      When call unreadable
      The output should equal "rc=1 opens=0"
    End

    It 'passes a title starting with a dash as a label, not a flag'
      dashed() {
        meta j1 "--help me"
        run_job job::_rex_open_tab j1 || return 1
        jobs_session
        run_job job::_rex_open_tab j1 || return 2
        grep ' new ' "$JOB_FAKE_REX_LOG"
      }
      When call dashed
      The line 1 of output should equal "--autostart=false --timeout 5s new Jobs --window=--help me --json -- $JOB_CLI follow j1"
      The line 2 of output should equal "--autostart=false --timeout 5s window new -s Jobs  --help me --focus=false --json -- $JOB_CLI follow j1"
    End

    It 'records when it opened the tab and its block'
      recorded() {
        meta j1 "Remux"; jobs_session
        run_job job::_rex_open_tab j1 || return 1
        read -r epoch block < "$JOB_STATE_ROOT/j1/tab"
        [ $(( $(date +%s) - epoch )) -lt 5 ] && echo "recent $block"
      }
      When call recorded
      The output should equal "recent block:b2"
    End

    # An opener holds the lock through two rex calls of up to 5 s each: a
    # second job waiting less than that would give up and get no tab.
    It 'waits for the Jobs lock longer than an opener can hold it'
      waits() {
        meta j1 "Remux"
        export JOB_SANDBOX
        joined zsh -f -c 'source "$1" >/dev/null 2>&1 || exit 99
          lock::hold() { print -r -- "${2:-0}" >> "$JOB_SANDBOX/locks"; }
          job::_rex_open_tab j1
          job::_rex_reconcile
          job::_rex_schedule_tab j1' -- "$JOBLIB"
        tr '\n' ' ' < "$JOB_SANDBOX/locks"
      }
      When call waits
      The output should equal "15 15 15 "
    End

    It 'logs a failed open to the sandboxed rex log'
      logged() {
        meta j1 "Remux"
        JOB_FAKE_REX_NEW_RC=4 run_job job::_rex_open_tab j1
        grep -c 'j1' "$XDG_CACHE_HOME/jobs/rex.log"
      }
      When call logged
      The output should equal 1
    End
  End

  Describe 'job::_rex_reconcile'
    # blocks <block_id>… — the Jobs session's block listing, as the real
    # `block ls -s Jobs --json` prints it.
    blocks() {
      jq -nc '{blocks: [$ARGS.positional[]
        | {block_id: ., label: "shell", placement: "placed", window_id: "window:w"}]}' \
        --args "$@" > "$JOB_FAKE_REX_BLOCKS"
    }
    # A pid that is certainly dead: a child that exited and was reaped.
    dead_pid() { sh -c 'exit 0' & p=$!; wait "$p"; echo "$p"; }
    result() { echo "1700000000 $2 $3" > "$JOB_STATE_ROOT/$1/result"; }
    follower() { echo "$2 $3" > "$JOB_STATE_ROOT/$1/follower"; }
    reconcile() { run_job job::_rex_reconcile; }
    closes() { grep ' block close ' "$JOB_FAKE_REX_LOG" | sed 's/.* block close //'; }
    tabs() { grep ' window new \| new Jobs ' "$JOB_FAKE_REX_LOG" | sed 's/.* follow //'; }
    count() { "$@" | grep -c . || :; }

    It 'closes a tab that is not a live follower'
      stale() {
        jobs_session; blocks block:b9
        reconcile || return 1
        cat "$JOB_FAKE_REX_LOG"
      }
      When call stale
      The output should equal "--autostart=false --timeout 2s ls --json
--autostart=false --timeout 2s window ls -s Jobs --json
--autostart=false --timeout 2s block ls -s Jobs --json
--autostart=false --timeout 2s block close -s Jobs block:b9"
    End

    # The Jobs session keeps a tab of its own, labelled Jobs, so the session
    # (and its name in the tab bar) never goes away
    # (run_after_62-rex-jobs-session). No follower names its block, and it
    # must never be closed — after a server restart too, when only its label
    # is the same.
    # Labelled as rex-tab-numbers numbers it: "2<U+2060> Jobs".
    It 'never closes the tab labelled Jobs, and still closes the stale one'
      kept() {
        jobs_session
        jq -nc '{blocks: [
          {block_id: "block:home", label: "shell", placement: "placed", window_id: "window:home"},
          {block_id: "block:b9", label: "shell", placement: "placed", window_id: "window:w"}]}' \
          > "$JOB_FAKE_REX_BLOCKS"
        print -r -- '{"windows":[{"window_id":"window:home","label":"2\u2060 Jobs"},{"window_id":"window:w","label":"1\u2060 old job"}]}' \
          > "$JOB_FAKE_REX_WINDOWS"
        reconcile || return 1
        closes
      }
      When call kept
      The output should equal "-s Jobs block:b9"
    End

    It 'still reconciles when JOB_FOLLOW_DELAY is not a number'
      stale() {
        jobs_session; blocks block:b9
        JOB_FOLLOW_DELAY=2s reconcile || return 1
        echo "closes=$(count closes)"
      }
      When call stale
      The output should equal "closes=1"
    End

    It 'leaves a live follower alone'
      live() {
        meta j1 "One"; follower j1 block:b1 $$
        jobs_session; blocks block:b1
        reconcile || return 1
        echo "closes=$(count closes) tabs=$(count tabs)"
      }
      When call live
      The output should equal "closes=0 tabs=0"
    End

    It 'reopens a running job that lost its tab'
      lost() {
        meta j2 "Two"; follower j2 block:b2 "$(dead_pid)"
        jobs_session; blocks block:b2
        reconcile || return 1
        echo "closed: $(closes)"
        grep ' window new ' "$JOB_FAKE_REX_LOG"
      }
      When call lost
      The line 1 of output should equal "closed: -s Jobs block:b2"
      The line 2 of output should equal "--autostart=false --timeout 5s window new -s Jobs Two --focus=false --json -- $JOB_CLI follow j2"
    End

    It 'reopens a failed job that was not dismissed'
      failed() {
        meta j3 "Three"; result j3 Failed 2
        echo "1700000000 block:b3" > "$JOB_STATE_ROOT/j3/tab"
        follower j3 block:b3 "$(dead_pid)"
        jobs_session
        reconcile || return 1
        tabs
      }
      When call failed
      The output should equal "j3"
    End

    # A failure followed inline, or over within the delay, never had a Jobs
    # tab (no `tab` file): reconcile must not open one for it.
    It 'opens nothing for a failed job that never had a tab'
      tabless() {
        meta j3 "Three"; result j3 Failed 2
        jobs_session
        reconcile || return 1
        echo "tabs=$(count tabs)"
      }
      When call tabless
      The output should equal "tabs=0"
    End

    It 'closes only the stale block beside a live follower'
      mixed() {
        meta j1 "One"; follower j1 block:b1 $$
        jobs_session; blocks block:b1 block:b9
        reconcile || return 1
        closes
        echo "live=$(grep ' block close ' "$JOB_FAKE_REX_LOG" | grep -c 'block:b1' || :)"
      }
      When call mixed
      The output should equal "-s Jobs block:b9
live=0"
    End

    It 'does not reopen a dismissed failure, a success, a cancel or a notify=none job'
      settled() {
        meta j4 "Four"; result j4 Failed 2; touch "$JOB_STATE_ROOT/j4/dismissed"
        meta j5 "Five"; result j5 Success 0
        meta j6 "Six"; result j6 Killed ""
        mkdir -p "$JOB_STATE_ROOT/j7"
        printf '{"title":"Seven","notify":"none","pueue_id":7}\n' \
          > "$JOB_STATE_ROOT/j7/meta.json"
        result j7 Failed 1
        jobs_session
        reconcile || return 1
        echo "tabs=$(count tabs)"
      }
      When call settled
      The output should equal "tabs=0"
    End

    It 'does nothing when there is no Jobs session'
      nosession() {
        meta j2 "Two"; follower j2 block:b2 "$(dead_pid)"
        blocks block:b2 block:b9
        reconcile || return 1
        cat "$JOB_FAKE_REX_LOG"
      }
      When call nosession
      The output should equal "--autostart=false --timeout 2s ls --json"
    End

    # Session ids change across a Rex restart, and Rex's Lua reads
    # .rex_session for the close confirmation and the show-Jobs key.
    It 'rewrites a stale .rex_session with the Jobs session id'
      stale() {
        mkdir -p "$JOB_STATE_ROOT"
        echo session:old > "$JOB_STATE_ROOT/.rex_session"
        jobs_session
        reconcile || return 1
        cat "$JOB_STATE_ROOT/.rex_session"
      }
      When call stale
      The output should equal "session:jobs"
    End

    It 'removes .rex_session when there is no Jobs session'
      gone() {
        mkdir -p "$JOB_STATE_ROOT"
        echo session:old > "$JOB_STATE_ROOT/.rex_session"
        reconcile || return 1
        [ -e "$JOB_STATE_ROOT/.rex_session" ] && echo kept || echo removed
      }
      When call gone
      The output should equal "removed"
    End

    It 'does nothing when the session list cannot be read'
      unreadable() {
        meta j2 "Two"
        printf 'garbage\n' > "$JOB_FAKE_REX_LS"
        blocks block:b9
        reconcile || return 1
        echo "closes=$(count closes) opens=$(opens)"
      }
      When call unreadable
      The output should equal "closes=0 opens=0"
    End

    It 'only ever names the Jobs session'
      named() {
        meta j2 "Two"
        jobs_session; blocks block:b8 block:b9
        reconcile || return 1
        echo "calls=$(grep -c ' block \| window new ' "$JOB_FAKE_REX_LOG")"
        echo "other=$(grep ' block \| window new ' "$JOB_FAKE_REX_LOG" | grep -vc -- ' -s Jobs ' || :)"
      }
      When call named
      The output should equal "calls=4
other=0"
    End

    # The rule for a tab still starting: its follower may not have written
    # the follower file yet, so a tab opened less than JOB_FOLLOW_DELAY + 5
    # seconds ago is neither closed nor reopened.
    It 'leaves a tab opened moments ago alone'
      starting() {
        meta j1 "One"; echo "$(date +%s) block:b3" > "$JOB_STATE_ROOT/j1/tab"
        jobs_session; blocks block:b3
        reconcile || return 1
        echo "closes=$(count closes) tabs=$(count tabs)"
      }
      When call starting
      The output should equal "closes=0 tabs=0"
    End

    It 'reopens a tab opened long ago whose follower never started'
      never() {
        meta j1 "One"; echo "1700000000 block:b3" > "$JOB_STATE_ROOT/j1/tab"
        jobs_session; blocks block:b3
        reconcile || return 1
        echo "closed: $(closes)"
        tabs
      }
      When call never
      The output should equal "closed: -s Jobs block:b3
j1"
    End

    It 'leaves a job started moments ago to its own scheduled step'
      young() {
        mkdir -p "$JOB_STATE_ROOT/j1"
        printf '{"title":"One","notify":"all","pueue_id":7,"created":%s}\n' \
          "$(date +%s)" > "$JOB_STATE_ROOT/j1/meta.json"
        jobs_session
        reconcile || return 1
        echo "tabs=$(count tabs)"
      }
      When call young
      The output should equal "tabs=0"
    End

    It 'does not reopen a job followed inline in another session'
      inline() {
        meta j1 "One"; follower j1 block:elsewhere $$
        jobs_session
        reconcile || return 1
        echo "tabs=$(count tabs)"
      }
      When call inline
      The output should equal "tabs=0"
    End

    It 'logs every close and reopen to the sandboxed rex log'
      logged() {
        meta j2 "Two"
        jobs_session; blocks block:b9
        reconcile || return 1
        grep -c 'block:b9' "$XDG_CACHE_HOME/jobs/rex.log"
        grep -c 'j2' "$XDG_CACHE_HOME/jobs/rex.log"
      }
      When call logged
      The output should equal "1
1"
    End

    # A follower in a block reconcile closes must not take the hangup for
    # its owner closing the tab: the block is listed in .rex_closing before
    # the close, and entries older than 60 s are dropped on the way.
    It 'lists a block in .rex_closing before closing it'
      listed() {
        local epoch block
        mkdir -p "$JOB_STATE_ROOT"
        printf '%s block:old\n%s block:recent\n' "$(( $(date +%s) - 61 ))" \
          "$(date +%s)" > "$JOB_STATE_ROOT/.rex_closing"
        jobs_session; blocks block:b8 block:b9
        reconcile || return 1
        cat "$JOB_FAKE_REX_CLOSING_SEEN"
        sed 's/^[0-9]* //' "$JOB_STATE_ROOT/.rex_closing"
        while read -r epoch block; do
          [ $(( $(date +%s) - epoch )) -lt 5 ] || echo "stale $block"
        done < "$JOB_STATE_ROOT/.rex_closing"
      }
      When call listed
      The output should equal "listed block:b8
listed block:b9
block:recent
block:b8
block:b9"
    End

    It 'succeeds when a close fails'
      closefail() {
        jobs_session; blocks block:b9
        JOB_FAKE_REX_CLOSE_RC=4 reconcile
        echo "rc=$?"
      }
      When call closefail
      The output should equal "rc=0"
    End
  End

  # The close keys ask before closing a running job's tab: Rex's Lua asks
  # `job owns-block <block>` whether the focused pane is one.
  Describe 'job::_rex_block_job'
    follower() { echo "$2 $3" > "$JOB_STATE_ROOT/$1/follower"; }

    It 'prints the title of the running job the block follows'
      running() {
        meta j1 "One"; follower j1 block:b1 $$
        meta j2 "Two"; follower j2 block:b2 $$
        run_job job::_rex_block_job block:b2
      }
      When call running
      The status should be success
      The output should equal "Two"
    End

    It 'fails for a block whose job has finished'
      finished() {
        meta j1 "One"; follower j1 block:b1 $$
        echo "1700000000 Success 0" > "$JOB_STATE_ROOT/j1/result"
        run_job job::_rex_block_job block:b1
      }
      When call finished
      The status should equal 1
      The output should equal ""
    End

    # A follower that died without removing its file: closing its tab
    # cancels nothing, so there is nothing to ask about.
    It 'fails for a block whose follower is dead'
      dead() {
        local p
        sh -c 'exit 0' & p=$!; wait "$p"
        meta j1 "One"; follower j1 block:b1 "$p"
        run_job job::_rex_block_job block:b1
      }
      When call dead
      The status should equal 1
      The output should equal ""
    End

    It 'fails for a block no job follows'
      unknown() {
        meta j1 "One"; follower j1 block:b1 $$
        run_job job::_rex_block_job block:b9
      }
      When call unknown
      The status should equal 1
      The output should equal ""
    End

    It 'answers through the job command as owns-block'
      cli() {
        meta j1 "One"; follower j1 block:b1 $$
        zsh -f "$SHELLSPEC_PROJECT_ROOT/home/dot_local/libexec/executable_job" \
          owns-block block:b1
      }
      When call cli
      The status should be success
      The output should equal "One"
    End
  End

  Describe 'job::start'
    It 'opens the tab in the background after the delay'
      started() {
        id=$(joined run_job job::start --title "plan check" -- true) || return 1
        wait_log " follow $id" || return 2
        grep -c " new Jobs --window=plan check --json -- $JOB_CLI follow $id" \
          "$JOB_FAKE_REX_LOG"
      }
      When call started
      The output should equal 1
    End

    It 'returns at once while the tab waits for its delay'
      Skip if 'complete-only: measured at 0.18 s in the fast suite' spec_complete_only
      spec_complete_only && return 0
      # A $(…) capture waits for every holder of its pipe: a background step
      # that kept stdout would hold this until the step is over. The step is
      # held at its first question to the server (the gate), which comes
      # after the delay; the capture has to return while it is held there,
      # and the step is still running then (its joiner has seen no
      # end-of-file). The delay itself is on the virtual clock: 3 s asked
      # for, none spent. A step that kept stdout would hang here.
      quick() {
        local fifo joiner held=no
        spec_clock_set 1000
        export JOB_FAKE_REX_GATE="$JOB_SANDBOX/gate"
        mkfifo "$JOB_FAKE_REX_GATE"
        fifo="$JOB_SANDBOX/join"; mkfifo "$fifo"
        cat "$fifo" > /dev/null &
        joiner=$!
        id=$(JOB_FOLLOW_DELAY=3 run_job job::start -- true 9> "$fifo") || return 1
        kill -0 "$joiner" 2>/dev/null && held=yes
        read -r _ < "$JOB_FAKE_REX_GATE"
        wait "$joiner"
        [ "$held" = yes ] && [ "$(spec_clock_slept)" = 3 ] && echo fast || echo slow
      }
      When call quick
      The output should equal fast
    End

    It 'never passes a call without --autostart=false'
      Skip if 'complete-only: measured at 0.27 s in the fast suite' spec_complete_only
      spec_complete_only && return 0
      calls() {
        id=$(joined run_job job::start --title "plan check" -- true) || return 1
        wait_log " follow $id" || return 2
        jobs_session
        id=$(joined run_job job::start --title "second" -- true) || return 1
        wait_log " follow $id" || return 2
        echo "calls=$(job_lines "$JOB_FAKE_REX_LOG")"
        echo "without=$(grep -vc '^--autostart=false ' "$JOB_FAKE_REX_LOG")"
      }
      When call calls
      # First job: whoami, reconcile's ls (no Jobs session), the opener's
      # ls and new. Second: whoami, reconcile's ls, window ls (the Jobs tab)
      # and block ls, then the opener's ls and window new.
      The line 1 of output should equal "calls=10"
      The line 2 of output should equal "without=0"
    End

    # The background step reconciles first, and reconcile itself opens the
    # scheduled job's tab: the step must not open a second one.
    It 'opens one tab for the scheduled job when it reconciles first'
      Skip if 'complete-only: measured at 0.15 s in the fast suite' spec_complete_only
      spec_complete_only && return 0
      once() {
        jobs_session
        id=$(joined run_job job::start --title "plan check" -- true) || return 1
        wait_log " follow $id" || return 2
        echo "block_ls=$(grep -c ' block ls ' "$JOB_FAKE_REX_LOG")"
        echo "tabs=$(grep -c " follow $id" "$JOB_FAKE_REX_LOG")"
      }
      When call once
      The line 1 of output should equal "block_ls=1"
      The line 2 of output should equal "tabs=1"
    End

    It 'reopens another job that lost its tab when a job starts'
      Skip if 'complete-only: measured at 0.20 s in the fast suite' spec_complete_only
      spec_complete_only && return 0
      repaired() {
        meta j2 "Two"
        jobs_session
        id=$(joined run_job job::start --title "plan check" -- true) || return 1
        wait_log " follow $id" || return 2
        echo "j2=$(grep -c ' follow j2$' "$JOB_FAKE_REX_LOG")"
        echo "new=$(grep -c " follow $id" "$JOB_FAKE_REX_LOG")"
      }
      When call repaired
      The line 1 of output should equal "j2=1"
      The line 2 of output should equal "new=1"
    End

    # The job has its result before its step is scheduled, so the step
    # cannot win a race against the result being written. A control job
    # scheduled after it, with the same delay, proves the steps ran; both
    # steps are joined, so a tab opened late would be in the log. The delay
    # is on the virtual clock.
    It 'opens no tab for a job that finished within the delay'
      Skip if 'complete-only: measured at 0.19 s in the fast suite' spec_complete_only
      spec_complete_only && return 0
      finished() {
        spec_clock_set 1000
        export JOB_FOLLOW_DELAY=0.5
        meta quick "quick"
        echo "1700000000 Success 0" > "$JOB_STATE_ROOT/quick/result"
        joined run_job job::_rex_schedule_tab quick || return 1
        b=$(joined run_job job::start --title "control" -- true) || return 1
        wait_log " follow $b" || return 2
        [ "$(spec_clock_slept | tr '\n' ' ')" = "0.5 0.5 " ] || return 3
        grep -c " follow quick" "$JOB_FAKE_REX_LOG" || :
      }
      When call finished
      The output should equal 0
    End

    It 'opens no tab for a --notify none job'
      Skip if 'complete-only: measured at 0.17 s in the fast suite' spec_complete_only
      spec_complete_only && return 0
      silent() {
        a=$(joined run_job job::start --notify none --title "quiet" -- true) || return 1
        b=$(joined run_job job::start --title "control" -- true) || return 1
        wait_log " follow $b" || return 2
        grep -c " follow $a" "$JOB_FAKE_REX_LOG" || :
      }
      When call silent
      The output should equal 0
    End

    It 'opens no tab for a --modal job'
      Skip if 'complete-only: measured at 0.17 s in the fast suite' spec_complete_only
      spec_complete_only && return 0
      modal() {
        a=$(joined run_job job::start --modal --title "watched" -- true 2>/dev/null) \
          || return 1
        b=$(joined run_job job::start --title "control" -- true) || return 1
        wait_log " follow $b" || return 2
        grep -c " follow $a" "$JOB_FAKE_REX_LOG" || :
      }
      When call modal
      The output should equal 0
    End

    # A tty stand-in: with_tty gives the child a pty, so `[ -t 2 ]` is
    # true. The child sources job.zsh, stubs job::follow/job::watch to record
    # their arguments, runs "$@" and writes what it printed (job::start: the
    # job id) to $JOB_SANDBOX/printed.
    run_tty() {
      with_tty zsh -f -c '
        source "$1" >/dev/null 2>&1 || exit 99; shift
        job::follow() { print -r -- "follow $*" >> "$JOB_SANDBOX/calls"; }
        job::watch() { print -r -- "watch $*" >> "$JOB_SANDBOX/calls"; }
        "$@" > "$JOB_SANDBOX/printed"
      ' -- "$JOBLIB" "$@" >/dev/null 2>&1
    }
    calls() { cat "$JOB_SANDBOX/calls" 2>/dev/null; }
    # The sandbox's one job, read from the state root — not from anything
    # job::start printed. Fails when there is not exactly one.
    only_job() {
      local -a dirs
      dirs=("$JOB_STATE_ROOT"/[0-9]*(N/:t))
      (( ${#dirs} == 1 )) || return 1
      print -r -- "${dirs[1]}"
    }

    It 'follows a --modal job inline in a Rex pane, with no watch or tab'
      Skip if 'complete-only: measured at 0.18 s in the fast suite' spec_complete_only
      spec_complete_only && return 0
      inline() {
        export JOB_SANDBOX REX_BLOCK=block:x
        unset TMUX
        run_tty job::start --modal --title "watched" -- true || return 1
        id=$(cat "$JOB_SANDBOX/printed")
        [ -d "$JOB_STATE_ROOT/$id" ] || return 3
        [ "$(calls)" = "follow --inline $id" ] || { calls; return 2; }
        # A control job's tab proves a background step had time to run.
        b=$(joined run_job job::start --title "control" -- true) || return 4
        wait_log " follow $b" || return 5
        echo "tabs=$(grep -c " follow $id" "$JOB_FAKE_REX_LOG" || :)"
      }
      When call inline
      The output should equal "tabs=0"
    End

    # No terminal on stderr: nothing can be followed or watched here, Rex
    # pane or not.
    It 'neither follows nor watches a --modal job without a terminal'
      headless() {
        export JOB_SANDBOX REX_BLOCK=block:x
        unset TMUX
        zsh -f -c '
          source "$1" >/dev/null 2>&1 || exit 99; shift
          job::follow() { print -r -- "follow $*" >> "$JOB_SANDBOX/calls"; }
          job::watch() { print -r -- "watch $*" >> "$JOB_SANDBOX/calls"; }
          "$@"
        ' -- "$JOBLIB" job::start --modal --title "watched" -- true \
          > "$JOB_SANDBOX/printed" 2> "$JOB_SANDBOX/err" < /dev/null || return 1
        [ -d "$JOB_STATE_ROOT/$(cat "$JOB_SANDBOX/printed")" ] || return 2
        echo "calls=$(calls | grep -c . || :)"
        grep -c 'headless' "$JOB_SANDBOX/err"
      }
      When call headless
      The output should equal "calls=0
1"
    End

    # A tmux started inside a Rex pane inherits REX_BLOCK, but its own
    # panes are where we are: Rex is detected last.
    It 'opens the watch dashboard inside tmux in a Rex pane'
      nested() {
        export JOB_SANDBOX REX_BLOCK=block:x
        TMUX="fake/sock,1,0" run_tty job::start --modal --title "watched" \
          -- true || return 1
        unset TMUX
        calls | sed 's/ *$//'
      }
      When call nested
      The output should equal "watch"
    End

    It 'still opens the watch dashboard for a --modal job outside Rex'
      outside() {
        export JOB_SANDBOX
        unset REX_BLOCK
        run_tty job::start --modal --title "watched" -- true || return 1
        calls
      }
      When call outside
      The output should equal "watch "
    End

    It 'keeps the caller alive when the inline follower exits'
      survive() {
        export JOB_SANDBOX REX_BLOCK=block:x
        unset TMUX
        with_tty zsh -f -c '
          source "$1" >/dev/null 2>&1 || exit 99
          job::follow() { exit 7; }
          job::start --modal --title "watched" -- true >/dev/null
          rc=$?
          echo "after rc=$rc" > "$JOB_SANDBOX/after"
        ' -- "$JOBLIB" >/dev/null 2>&1
        cat "$JOB_SANDBOX/after"
      }
      When call survive
      The output should equal "after rc=0"
    End

    # Callers read the id through $(…): the inline follower's log and
    # reports must reach the terminal, not that capture.
    It 'prints only the job id from a --modal job followed inline'
      captured() {
        local id
        export JOB_SANDBOX REX_BLOCK=block:x
        unset TMUX
        with_tty zsh -f -c '
          source "$1" >/dev/null 2>&1 || exit 99
          job::follow() { print -r -- follower-marker; }
          jid=$(job::start --modal --title "watched" -- true)
          print -r -- "$jid" > "$JOB_SANDBOX/jid"
        ' -- "$JOBLIB" > "$JOB_SANDBOX/tty" 2>&1
        id=$(only_job) || return 1
        [ "$(cat "$JOB_SANDBOX/jid")" = "$id" ] && echo id-only \
          || echo "jid=$(cat "$JOB_SANDBOX/jid")"
        grep -c follower-marker "$JOB_SANDBOX/tty" || :
      }
      When call captured
      The output should equal "id-only
1"
    End

    It 'does nothing and succeeds when no server answers'
      down() {
        export JOB_FAKE_REX_WHOAMI_RC=4
        id=$(joined run_job job::start --title "plan check" -- true) || return 1
        [ -d "$JOB_STATE_ROOT/$id" ] || return 2
        wait_log ' whoami' || return 3
        echo "opens=$(opens)"
      }
      When call down
      The output should equal "opens=0"
    End

    It 'survives Rex vanishing between the check and the open'
      vanish() {
        export JOB_FAKE_REX_NEW_RC=4
        id=$(joined run_job job::start --title "plan check" -- true) || return 1
        [ -d "$JOB_STATE_ROOT/$id" ] || return 2
        wait_log " follow $id" || return 3
        echo "session=$([ -e "$JOB_STATE_ROOT/.rex_session" ] && echo yes || echo no)"
      }
      When call vanish
      The output should equal "session=no"
      The status should be success
    End

    It 'returns rc 1 from the opener when Rex vanishes'
      meta j1 "Remux"
      export JOB_FAKE_REX_NEW_RC=4
      When call run_job job::_rex_open_tab j1
      The status should equal 1
    End
  End
End
