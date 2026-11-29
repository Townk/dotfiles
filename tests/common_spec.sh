# Tests for the shared base library (home/dot_local/lib/common.zsh): the
# logging/dispatch/command-presence primitives every other library builds on.
Describe 'common.zsh'
  Include home/dot_local/lib/common.zsh

  Describe 'log_info'
    It 'writes the message to stdout'
      When call log_info "hello world"
      The output should include "hello world"
      The status should be success
    End
  End

  Describe 'log_warn / log_error'
    It 'write to stderr, not stdout'
      When call log_warn "warnmsg"
      The error should include "warnmsg"
      The output should equal ""
      The status should be success
    End
  End

  Describe 'die'
    It 'writes an error and exits non-zero'
      When run die "boom"
      The status should be failure
      The stderr should include "boom"
    End
  End

  Describe 'is_help accepts help tokens'
    Parameters
      -h
      --help
      help
    End
    It "recognizes [$1]"
      When call is_help "$1"
      The status should be success
    End
  End

  Describe 'is_help rejects non-help tokens'
    Parameters
      list
      --update
    End
    It "rejects [$1]"
      When call is_help "$1"
      The status should be failure
    End

    It 'rejects an empty token'
      When call is_help ""
      The status should be failure
    End
  End

  Describe 'args_contain_help'
    It 'finds a help flag anywhere in the list'
      When call args_contain_help --update --help
      The status should be success
    End
    It 'finds a lone -h'
      When call args_contain_help -h
      The status should be success
    End
    It 'finds -h among other args'
      When call args_contain_help --all -h --update
      The status should be success
    End
    It 'returns failure for an empty list'
      When call args_contain_help
      The status should be failure
    End
    It 'returns failure when no help flag is present'
      When call args_contain_help --update --all
      The status should be failure
    End
    It 'ignores a bare help token (collides with positionals)'
      When call args_contain_help help
      The status should be failure
    End
  End

  Describe 'require_cmd'
    It 'passes when every command is present'
      When call require_cmd awk sort sed
      The status should be success
    End
    It 'dies listing the missing command(s)'
      When run require_cmd awk definitely_missing_xyz sort
      The status should be failure
      The stderr should include "definitely_missing_xyz"
    End
  End

  Describe 'common::timeout_bin (which timeout(1) is there)'
    # coreutils is gtimeout under Homebrew and timeout on Linux, and recent
    # macOS has a timeout of its own, so the order is part of the contract.
    setup_tb() {
      TB=$(mktemp -d)
      printf '#!/bin/sh\n' >"$TB/gtimeout"
      printf '#!/bin/sh\n' >"$TB/timeout"
      chmod +x "$TB/gtimeout" "$TB/timeout"
    }
    cleanup_tb() { rm -rf "$TB"; }
    BeforeEach 'setup_tb'
    AfterEach 'cleanup_tb'
    tb() { PATH="$TB" common::timeout_bin "$@"; }

    It 'prefers gtimeout by default'
      When call tb
      The output should equal "$TB/gtimeout"
    End
    It 'falls back to timeout'
      rm "$TB/gtimeout"
      When call tb
      The output should equal "$TB/timeout"
    End
    It 'takes the order from the caller'
      When call tb timeout gtimeout
      The output should equal "$TB/timeout"
    End
    It 'fails, printing nothing, when there is none'
      rm "$TB/gtimeout" "$TB/timeout"
      When call tb
      The status should be failure
      The output should equal ""
    End
  End

  Describe 'common::atomic_write (replace a file in one step)'
    setup_aw() {
      AW=$(mktemp -d)
      print -r -- "old" >"$AW/f"
    }
    cleanup_aw() { rm -rf "$AW"; }
    BeforeEach 'setup_aw'
    AfterEach 'cleanup_aw'
    # What is in the directory afterwards: a temp file left behind shows here.
    aw_names() { print -r -- "$AW"/*(DN:t); }
    aw_mode() { zmodload -F zsh/stat b:zstat && zstat -o +mode -- "$1" | tail -c 4; }

    It 'writes stdin to the target'
      run() { print -r -- "new" | common::atomic_write "$AW/f" && cat "$AW/f" && aw_names; }
      When call run
      The output should equal "new
f"
    End

    It 'creates a target that did not exist'
      run() { print -r -- "new" | common::atomic_write "$AW/g" && cat "$AW/g" && aw_names; }
      When call run
      The output should equal "new
f g"
    End

    It 'writes the output of a command'
      run() { common::atomic_write "$AW/f" printf '%s\n' a b && cat "$AW/f" && aw_names; }
      When call run
      The output should equal "a
b
f"
    End

    It 'leaves the target and no temp file when the command fails, with its status'
      producer() { print -r -- "half"; return 7; }
      run() { common::atomic_write "$AW/f" producer; print -r -- "rc=$? $(<"$AW/f") [$(aw_names)]"; }
      When call run
      The output should equal "rc=7 old [f]"
    End

    # mv onto a directory moves the file into it and succeeds.
    It 'refuses a target that is a directory'
      mkdir "$AW/d"
      run() { print -r -- "new" | common::atomic_write "$AW/d"; print -r -- "rc=$? [$(aw_names)] [$(print -r -- "$AW"/d/*(DN:t))]"; }
      When call run
      The output should equal "rc=1 [d f] []"
    End

    It 'fails without touching anything when the directory is missing'
      run() { print -r -- "new" | common::atomic_write "$AW/absent/f" 2>/dev/null; print -r -- "rc=$? [$(aw_names)]"; }
      When call run
      The output should equal "rc=1 [f]"
    End

    It 'gives the file the mode a plain redirect would'
      run() { (umask 027; print -r -- "new" | common::atomic_write "$AW/f"); aw_mode "$AW/f"; }
      When call run
      The output should equal "640"
    End

    It 'does not keep the old file mode'
      chmod 600 "$AW/f"
      run() { (umask 022; print -r -- "new" | common::atomic_write "$AW/f"); aw_mode "$AW/f"; }
      When call run
      The output should equal "644"
    End

    It 'sets the mode asked for'
      run() { (umask 022; print -r -- "new" | common::atomic_write --mode 600 "$AW/f"); aw_mode "$AW/f"; cat "$AW/f"; }
      When call run
      The output should equal "600
new"
    End

    It 'works under set -eu, as the workers run'
      run() { zsh -f -c 'set -eu; source "$1"; common::atomic_write "$2" false; print reached' _ "$SHELLSPEC_PROJECT_ROOT/home/dot_local/lib/common.zsh" "$AW/f"; print -r -- "rc=$? $(<"$AW/f")"; }
      When call run
      The output should equal "rc=1 old"
    End
  End

  Describe 'for_each'
    ok_one() { return 0; }
    act() { [ "$1" = bad ] && return 1; return 0; }

    It 'runs the action per non-empty line and returns 0 when all pass'
      Data
        #|a
        #|
        #|b
        #|c
      End
      When call for_each demo ok_one
      The status should be success
    End

    It 'tallies failures, warns, and returns the failure count'
      Data
        #|good
        #|bad
        #|good
        #|bad
      End
      When call for_each demo act
      The status should eq 2
      The stderr should include "demo: 2 of 4 failed"
    End

    It "exposes the caller's locals to the action via dynamic scope"
      need_ctx() { [ "$PREFIX" = ctx ] || return 1; return 0; }
      outer() { local PREFIX=ctx; printf 'x\n' | for_each demo need_ctx; }
      When call outer
      The status should be success
    End
  End

  Describe 'notify::available (Hammerspoon OSD probe)'
    # The probe `notify` uses to decide whether the running Hammerspoon's `hs`
    # CLI is reachable — extracted so copy-pwd (and any OSD caller) shares the
    # one implementation. $HS overrides the path; PATH is the fallback.
    # A fresh dir per example — TMPBASE is shared across examples, so a stub
    # left by one example must not leak onto the next one's PATH.
    setup_hs() { HSDIR=$(mktemp -d "$SHELLSPEC_TMPBASE/hsbin.XXXXXX"); }
    BeforeEach 'setup_hs'

    It 'is true when the hs CLI is present and executable'
      present() {
        printf '#!/bin/sh\nexit 0\n' >"$HSDIR/hs"; chmod +x "$HSDIR/hs"
        HS="$HSDIR/hs" notify::available
      }
      When call present
      The status should be success
    End

    It 'prints the resolved hs path with --path'
      with_path() {
        printf '#!/bin/sh\n' >"$HSDIR/hs"; chmod +x "$HSDIR/hs"
        HS="$HSDIR/hs" notify::available --path
      }
      When call with_path
      The status should be success
      The output should equal "$HSDIR/hs"
    End

    It 'is false when hs is absent (no override, none on PATH)'
      absent() { HS="$HSDIR/nope" PATH="$HSDIR" notify::available; }
      When call absent
      The status should be failure
    End

    It 'takes a set $HS as the whole answer: no fallback to an hs on PATH'
      # How specs used to raise real toasts: HS pointed at nothing, and the
      # probe went on to find the real CLI on PATH.
      set_but_missing() {
        printf '#!/bin/sh\nexit 0\n' >"$HSDIR/hs"; chmod +x "$HSDIR/hs"
        HS="$HSDIR/nope" PATH="$HSDIR:$PATH" notify::available --path
      }
      When call set_but_missing
      The status should be failure
      The output should equal ""
    End

    It 'still looks on PATH when $HS is unset'
      from_path() {
        printf '#!/bin/sh\nexit 0\n' >"$HSDIR/hs"; chmod +x "$HSDIR/hs"
        local found
        found=$(unset HS; PATH="$HSDIR:$PATH" notify::available --path) || return 1
        # The default location wins where it exists; the PATH one otherwise.
        [ "$found" = /opt/homebrew/bin/hs ] || [ "$found" = "$HSDIR/hs" ]
      }
      When call from_path
      The status should be success
    End
  End

  Describe 'poll::until (bounded in-process wall-clock poll)'
    # The in-process twin of the `wait-until` bin: run a shell command/function
    # until it succeeds or the wall-clock budget elapses. Checked once before
    # the first sleep; wall-clock bounded; a non-positive interval collapses to
    # one check. On the virtual clock: the budget is the code's own, and each
    # example says how long poll::until believes it waited.
    setup_poll() { PDIR=$(mktemp -d "$SHELLSPEC_TMPBASE/poll.XXXXXX"); spec_clock_set 1000; }
    BeforeEach 'setup_poll'

    It 'returns 0 as soon as the condition becomes true within budget'
      # True on the 3rd probe (counter in a file).
      becomes_true() {
        local n; n=$(( $(cat "$PDIR/c" 2>/dev/null || echo 0) + 1 ))
        print -r -- "$n" >"$PDIR/c"
        (( n >= 3 ))
      }
      drive() { poll::until 5 0.01 becomes_true; }
      When call drive
      The status should be success
    End

    It 'returns non-zero when the condition never holds, bounded by the wall clock'
      # 0.2s budget on an always-false condition: it gives up when ITS clock
      # says 0.2 s have gone, to the millisecond; a wait that ran past the
      # budget is a distinct failure.
      never() { false; }
      drive() {
        poll::until 0.2 0.01 never
        local rc=$?
        [ "$(spec_clock_now ms)" = 1000200 ] || return 3
        return $rc
      }
      When call drive
      The status should equal 1
    End

    It 'checks once before sleeping (an already-true condition returns immediately)'
      # A huge interval would hang here if the first check came after a sleep.
      yes_now() { true; }
      drive() { poll::until 5 999 yes_now; }
      When call drive
      The status should be success
    End

    It 'respects the interval — a coarser interval means far fewer probes'
      bump() { printf x >>"$PDIR/probes"; false; }
      probe_count() {
        poll::until 0.3 0.1 bump
        local n; n=$(wc -c <"$PDIR/probes" | tr -d ' ')
        # Probes at 0, 0.1, 0.2 and 0.3 s; a 0.01s poll would be 31.
        [ "$n" -eq 4 ]
      }
      When call probe_count
      The status should be success
    End
  End

  Describe 'the clock seam (common::now / common::sleep)'
    # Production reads the time and waits through these two. On the real clock
    # neither forks; under $COMMON_CLOCK_FILE (which spec_clock_set exports
    # next to SPEC_CLOCK_FILE) they read and advance the test's journal.
    LIB="$SHELLSPEC_PROJECT_ROOT/home/dot_local/lib/common.zsh"

    Describe 'on the real clock'
      # THE REAL-CLOCK CHECK OF THE SEAM. These examples are the suite's one
      # deliberate exception to "no test waits": they prove that, with no
      # journal, common::now IS the system clock and common::sleep really
      # naps without forking. Two of them nap for real, 0.01 s each (marked
      # REAL below); nothing else in this file may.
      # With nothing on PATH there is no external clock or wait to fork: had
      # the seam reached for one, the call would fail with "command not found".
      no_fork() { local PATH=/var/empty; "$@"; }

      It 'gives whole seconds in REPLY, without a child process'
        run() { local REPLY; common::now; [[ "$REPLY" == <-> ]] && (( REPLY > 1700000000 )) && print ok; }
        When call no_fork run
        The output should equal "ok"
      End

      It 'gives fractional seconds with -f, and milliseconds with -m'
        run() {
          local REPLY f m
          common::now -f; f=$REPLY
          common::now -m; m=$REPLY
          [[ "$f" == <->.<-> && "$m" == <-> ]] || return 1
          # The same instant, in two units: within a second of each other.
          (( m / 1000.0 - f > -1 && m / 1000.0 - f < 1 )) && print ok
        }
        When call no_fork run
        The output should equal "ok"
      End

      It 'sleeps without a child process, fractions included'
        # REAL: one nap of 0.01 s.
        run() { common::sleep 0.01 && common::sleep 0 && print ok; }
        When call no_fork run
        The output should equal "ok"
      End

      It 'is the real clock when the variable is empty or names no file'
        run() {
          local REPLY
          COMMON_CLOCK_FILE= common::now; (( REPLY > 1700000000 )) || return 1
          COMMON_CLOCK_FILE="$SHELLSPEC_TMPBASE/no-such-journal" common::now; (( REPLY > 1700000000 )) || return 1
          # REAL: one nap of 0.01 s.
          COMMON_CLOCK_FILE="$SHELLSPEC_TMPBASE/no-such-journal" common::sleep 0.01 || return 1
          [ ! -e "$SHELLSPEC_TMPBASE/no-such-journal" ] && print ok
        }
        When call no_fork run
        The output should equal "ok"
      End
    End

    Describe 'on the virtual clock'
      BeforeEach 'spec_clock_set 1000'
      now() { local REPLY; common::now "$@"; print -r -- "$REPLY"; }

      It 'follows the clock as the test sets and advances it'
        run() { now; spec_clock_advance 90; now; spec_clock_advance 0.25; now; now -f; now -m; spec_clock_set 5; now; now -f; }
        When call run
        The output should equal "1000
1090
1090
1090.250
1090250
5
5.000"
      End

      It 'reads the journal as the test helper does, whatever was written to it'
        # One format, two readers (awk in spec_helper, a read loop in
        # common.zsh): the same journal must give both the same now.
        run() {
          local REPLY
          print -rl -- "+ 7" "= 12345" "+ 200 0.2" "+ 1" "junk line" "= 99000" "+ 61001 1m 1.001" "+ 0" >>"$SPEC_CLOCK_FILE"
          common::now -m
          print -r -- "$REPLY $(spec_clock_now ms)"
          common::now
          print -r -- "$REPLY $(spec_clock_now)"
        }
        When call run
        The output should equal "160001 160001
160 160"
      End

      It 'advances by exactly what was asked, and returns at once'
        run() {
          local i; for i in {1..25}; do common::sleep 0.2; done
          spec_clock_now ms
          spec_clock_slept | sort | uniq -c | tr -s ' '
        }
        When call run
        The output should equal "1005000
 25 0.2"
      End

      It 'records each request in seconds, in order'
        run() {
          common::sleep 0.05; common::sleep 0.20; common::sleep 3; spin::nap; common::sleep 1.5
          spec_clock_slept | tr '\n' ' '
          spec_clock_now ms
        }
        When call run
        The output should equal "0.05 0.2 3 0.1 1.5 1004850"
      End

      It 'is the same clock in a child zsh that sources common.zsh'
        run() {
          zsh -fc 'source "$1"; common::sleep 2; common::now; print -r -- "$REPLY"; common::sleep 1; common::now -f; print -r -- "$REPLY"' zsh "$LIB"
          now -m
        }
        When call run
        The output should equal "1002
1003.000
1003000"
      End

      It 'loses no update when processes sleep at the same time'
        run() {
          local p
          for p in 1 2 3 4; do ( local i; for i in {1..25}; do common::sleep 0.1; done ) & done
          wait
          now -m
        }
        When call run
        The output should equal "1010000"
      End
    End

    Describe 'poll::until on the virtual clock'
      BeforeEach 'spec_clock_set 1000'

      It 'gives up at its deadline, after as many probes as the arithmetic says'
        run() {
          local -i n=0
          probe() { (( n += 1 )); false; }
          poll::until 0.3 0.1 probe
          print -r -- "rc=$? probes=$n now=$(spec_clock_now ms)"
          spec_clock_slept | sort | uniq -c | tr -s ' '
        }
        When call run
        The output should equal "rc=1 probes=4 now=1000300
 3 0.1"
      End

      It 'returns as soon as the condition holds'
        run() {
          local -i n=0
          probe() { (( (n += 1) >= 3 )); }
          poll::until 5 0.2 probe
          print -r -- "rc=$? probes=$n now=$(spec_clock_now ms)"
        }
        When call run
        The output should equal "rc=0 probes=3 now=1000400"
      End
    End
  End

  Describe 'lock::hold (zsystem flock run-lock)'
    LIB="$SHELLSPEC_PROJECT_ROOT/home/dot_local/lib/common.zsh"
    setup_lock() { LKDIR=$(mktemp -d "$SHELLSPEC_TMPBASE/lock.XXXXXX"); }
    cleanup_lock() { rm -rf "$LKDIR"; }
    BeforeEach 'setup_lock'
    AfterEach 'cleanup_lock'

    It 'acquires an unheld lock (rc 0)'
      acq() { lock::hold "$LKDIR/a.lock"; }
      When call acq
      The status should be success
    End

    It 'a second process cannot take a held lock (non-blocking default)'
      contend() {
        lock::hold "$LKDIR/a.lock" || return 1
        print first
        zsh -f -c 'source "'"$LIB"'"; lock::hold "'"$LKDIR"'/a.lock"' && print oops || print blocked
      }
      When run contend
      The line 1 should equal "first"
      The line 2 should equal "blocked"
    End

    It 'the lock dies with its holder'
      afterlife() {
        zsh -f -c 'source "'"$LIB"'"; lock::hold "'"$LKDIR"'/a.lock"'   # exits, releasing
        lock::hold "$LKDIR/a.lock" && print free
      }
      When run afterlife
      The output should equal "free"
    End

    It 'a positive timeout waits for the holder to finish, then acquires'
      # On the real clock, but short: the wait is `zsystem flock -t`, which
      # knows no clock seam; lock::hold has it retry every 0.05 s (zsh's own
      # default is once a second). The example itself does not nap: the holder says "held" on a FIFO once
      # it has the lock and keeps it until told to release; a non-blocking
      # acquire then fails (the lock IS held), and the release is sent from
      # the background while the 3s-timeout acquire is under way.
      waits() {
        mkfifo "$LKDIR/held" "$LKDIR/release"
        zsh -f -c 'source "'"$LIB"'"; lock::hold "'"$LKDIR"'/a.lock"; echo held >"'"$LKDIR"'/held"; read -r _ <"'"$LKDIR"'/release"' &
        local bg=$!
        read -r _ <"$LKDIR/held"
        zsh -f -c 'source "'"$LIB"'"; lock::hold "'"$LKDIR"'/a.lock"' && print not-held || print held
        ( echo release >"$LKDIR/release" ) &
        lock::hold "$LKDIR/a.lock" 3 && print acquired || print timedout
        wait "$bg" 2>/dev/null
      }
      When run waits
      The output should equal "held
acquired"
    End

    # fcntl record locks are owned by the PROCESS: closing ANY fd on the file
    # drops EVERY lock that process holds on it. An unconditional `: >> file`
    # opens-then-closes an fd, so it drops a lock the process is holding — the
    # exact hazard clipboard-mount documents. This pins that fcntl behavior, and
    # the next example pins that lock::hold's conditional touch avoids it.
    It 'the unconditional touch idiom drops an fcntl lock the process holds (the hazard)'
      hazard() {
        zmodload zsh/system
        local lk="$LKDIR/hz.lock"; : >> "$lk"
        zsystem flock -t 0 "$lk"   # hold via this call's fd
        : >> "$lk"                 # unconditional touch: opens+closes another fd → drops it
        zsh -f -c 'zmodload zsh/system; zsystem flock -t 0 "'"$lk"'"' && print DROPPED || print HELD
      }
      When run hazard
      The output should equal "DROPPED"
    End

    It 'lock::hold keeps a held lock (conditional touch) — clipboard-mount ensure→teardown'
      # Model ensure holding the lock, then calling teardown (an inner
      # lock::hold on the same file). The conditional touch must not open+close
      # an fd on the existing file, so the process keeps exclusive hold and a
      # separate process still sees it busy.
      survives() {
        source "$LIB"
        zmodload zsh/system
        local lk="$LKDIR/re.lock"; : >> "$lk"
        zsystem flock -t 0 "$lk"    # outer hold (ensure)
        lock::hold "$lk"            # inner re-lock (teardown) — must not orphan the hold
        zsh -f -c 'zmodload zsh/system; zsystem flock -t 0 "'"$lk"'" 2>/dev/null' && print LOST || print HELD
      }
      When run survives
      The output should equal "HELD"
    End
  End

  Describe 'have_tty'
    It 'is callable and yields a boolean (0/1) status'
      yields_boolean() { have_tty; rc=$?; [ "$rc" -eq 0 ] || [ "$rc" -eq 1 ]; }
      When call yields_boolean
      The status should be success
    End
  End

  # HI-1: have_tty must test whether /dev/tty can be OPENED, not merely whether
  # the node exists. /dev/tty always exists, but opening it fails (ENXIO) when
  # the process has no controlling terminal (setsid/launchd/CI). The two
  # environments below — a session with no controlling terminal, and a real pty
  # on stdin — are exactly what `[ -e /dev/tty ]` cannot tell apart but the
  # openability test can.
  #
  # Simulation note: `setsid(1)` is absent on this macOS host, so python3's
  # os.setsid()/pty.openpty() stand in for it. The child sources the real
  # common.zsh and exits with have_tty's status, which python propagates.
  Describe 'have_tty controlling-terminal semantics (HI-1)'
    LIB="$SHELLSPEC_PROJECT_ROOT/home/dot_local/lib/common.zsh"

    setup() {
      HELPER="$SHELLSPEC_TMPBASE/have_tty_probe.py"
      cat >"$HELPER" <<'PY'
import os, sys, pty
lib = os.environ["COMMON_LIB"]
mode = sys.argv[1]
child_stdin = None
if mode == "tty":
    # Give the child a real terminal on stdin so `[ -t 0 ]` is true.
    _, child_stdin = pty.openpty()
pid = os.fork()
if pid == 0:
    os.setsid()  # new session => no controlling terminal => /dev/tty unopenable
    if child_stdin is not None:
        os.dup2(child_stdin, 0)
    os.execvp("zsh", ["zsh", "-c", 'source "$COMMON_LIB"; have_tty'])
if child_stdin is not None:
    os.close(child_stdin)
_, status = os.waitpid(pid, 0)
sys.exit(os.waitstatus_to_exitcode(status))
PY
    }
    BeforeEach 'setup'

    no_ctty()  { COMMON_LIB="$LIB" python3 "$HELPER" notty </dev/null; }
    tty_stdin() { COMMON_LIB="$LIB" python3 "$HELPER" tty; }

    It 'returns non-zero with no controlling terminal and stdin not a tty'
      When run no_ctty
      The status should be failure
    End

    It 'returns zero when stdin is a tty'
      When run tty_stdin
      The status should be success
    End
  End
End

# The spinner stands down when a sudo is pending and tells the user what to do.
# Getting that advice wrong is worse than silence: an askpass sudo never reads
# the terminal, so "type it here" sends keystrokes into a shell that echoes
# them. Homebrew's cask work runs `sudo -u root -A -E`, which is exactly this
# case, and it is what the wrong message was measured against.
Describe '_spin_sudo_askpass (is the pending sudo asking here, or elsewhere?)'
  Include home/dot_local/lib/common.zsh

  It 'recognises the shape Homebrew really uses'
    ps() {
      printf '%s\n' \
        '  900     1 /bin/zsh /Users/x/.local/bin/system-update' \
        '  910   900 /opt/homebrew/Library/Homebrew/vendor/portable-ruby/bin/ruby brew' \
        '  920   910 /usr/bin/sudo -u root -A -E -- /usr/sbin/kextstat -l -b com.example.fs'
    }
    When call _spin_sudo_askpass 900
    The status should be success
  End

  It 'leaves an ordinary terminal-prompting sudo alone'
    ps() {
      printf '%s\n' \
        '  900     1 /bin/zsh /Users/x/.local/bin/system-update' \
        '  920   900 sudo -v'
    }
    When call _spin_sudo_askpass 900
    The status should be failure
  End

  It 'ignores an askpass sudo belonging to somebody else'
    ps() {
      printf '%s\n' \
        '  900     1 /bin/zsh /Users/x/.local/bin/system-update' \
        '  920     1 /usr/bin/sudo -A -E -- /bin/true'
    }
    When call _spin_sudo_askpass 900
    The status should be failure
  End
End

# The notice the spinner shows has to be takeable back down once the ask is
# answered, or it reads as the error that stopped the run. Two properties make
# that possible, and the first version of the message had neither.
Describe '_spin_say (a notice that can be erased again)'
  Include home/dot_local/lib/common.zsh
  # No terminal to measure, in either direction: the fallback width is the one
  # under test, and leaving it to the environment would make the length depend
  # on the window the suite happened to run in.
  stty() { return 1 }

  It 'does not end in a newline, because a committed row can never be reached again'
    tail_byte() {
      local f="$SHELLSPEC_TMPBASE/notice"
      _spin_say "some notice" 2>"$f"
      # A file ending in a newline yields "" here; anything else yields a byte.
      [[ -z "$(tail -c 1 "$f")" ]] && print -r -- committed || print -r -- erasable
    }
    When call tail_byte
    The output should equal "erasable"
  End

  It 'truncates to the width, because \e[K erases one row and a wrapped notice has two'
    narrow() {
      local out v
      out=$(COLUMNS=40 _spin_say 'waiting for your sudo password — answer the prompt in the floating pane' 2>&1)
      v=${out//$'\e'\[[0-9;]##[a-zA-Z]/}
      v=${v//$'\e'\[[a-zA-Z]/}
      v=${v//$'\r'/}
      print -r -- "${#v}"
    }
    When call narrow
    The output should equal "39"
  End
End

# spin::nap's zselect exits 1 on timeout — its NORMAL outcome with no fds.
# Left as a plain statement it trips a caller's `set -e` on the very first
# nap, so a BARE (non-condition-context) poll::until or spinner call dies
# silently (bit system-service-launchd's synchronous bootout drain).
Describe 'poll::until under a bare set -e call'
  It 'survives errexit when called outside a condition context'
    Skip if 'complete-only: two real 0.1 s naps (the subject is the exit status of the real zselect under errexit, which the virtual clock replaces)' spec_complete_only
    When run zsh -f -c '
      set -eu -o pipefail
      source home/dot_local/lib/common.zsh
      n=0
      probe() { n=$((n+1)); (( n >= 3 )); }
      poll::until 5 0.1 probe
      print -r -- "polls=$n"
    '
    The status should be success
    The output should equal 'polls=3'
  End

End

Describe 'the EXIT-trap capture (sourcing it leaves no stray file)'
  # zsh's sysopen creates its -u variable in the base of the last
  # arithmetic constant parsed. After any 0x…/16#… math (the palette's
  # truecolor twins do it, on a terminal) fd 15 reads "16#F", and
  # `trap >&$fd` then redirects into a FILE of that name in the current
  # directory: the stray 16#F / 16#10 files found in the repo root.
  It 'captures the prior trap through a decimal fd after hex arithmetic'
    dir=$(mktemp -d)
    print -r -- ': $(( 16#1f ))' > "$dir/palette.zsh"
    When run zsh -fc '
      cd "$1" || exit 1
      trap "print -r -- prior-trap-ran" EXIT
      THEME_PALETTE_FILE=$1/palette.zsh
      source "$2/home/dot_local/lib/common.zsh"
      f=(*(N)); f=(${f:#palette.zsh}); print -r -- "files:$f"
    ' _ "$dir" "$SHELLSPEC_PROJECT_ROOT"
    The status should be success
    The line 1 of output should equal 'files:'
    The line 2 of output should equal 'prior-trap-ran'
    rm -rf "$dir"
  End
End
