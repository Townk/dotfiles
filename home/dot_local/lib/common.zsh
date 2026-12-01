#!/usr/bin/env zsh
# common.zsh — base primitives shared by every ~/.local/lib/*-common library and
# the zsh scripts in ~/.local/bin. SOURCED, never executed.
#
# Provides the cross-cutting primitives that used to be copy-pasted (with minor
# drift) into system-package-common.zsh, system-secrets-common.zsh, pick-common.zsh
# and the commit-* / system-update scripts:
#   * the ANSI palette (C_*), gated on an interactive stdout
#   * logging: log_info / log_ok / log_warn / log_error / die
#   * help-token dispatch: is_help / args_contain_help
#   * command presence: require_cmd
#
# Domain libraries keep their OWN namespaced helpers (pkg::manifest_read,
# sec::rebuild_slot, pick::start, svc::*); only these neutral primitives live
# here, under one canonical name each. Convention: library functions are
# namespaced with `::`; this shared base stays bare (it is the stdlib, not a
# module); module constants stay UPPER_SNAKE (PKG_DIR, LAUNCH_AGENTS, …) since
# `::` is not valid in shell variable names.
#
# Sourced under zsh by the ~/.local/bin scripts, the *-common libraries, and the
# ShellSpec suite (which runs under zsh).

# Idempotent: a script may pull this in more than once (e.g. transitively via a
# *-common library and again directly) without redefining everything.
[ -n "${__COMMON_SH_LOADED:-}" ] && return 0
__COMMON_SH_LOADED=1

# --- palette (full superset; only emitted when stdout is a terminal) --------
if [ -t 1 ]; then
  C_BLU=$'\e[34m'
  C_BBL=$'\e[94m'
  C_GRN=$'\e[32m'
  C_YEL=$'\e[33m'
  C_RED=$'\e[31m'
  C_DIM=$'\e[2m'
  C_BWH=$'\e[1;37m'
  C_RES=$'\e[0m'
else
  C_BLU=""
  C_BBL=""
  C_GRN=""
  C_YEL=""
  C_RED=""
  C_DIM=""
  C_BWH=""
  C_RES=""
fi

# --- Catppuccin palette (single source) -------------------------------------
# C_HEX_* (bare hex, UNGATED — passed as --theme-* args to ai-playbook input,
# which owns its own tty, so they must exist even when our stdout is captured)
# and their gated truecolor SGR twins C_* are generated from
# .chezmoidata/theme.yaml into ~/.config/theme/chezmoi-system.zsh by chezmoi — the
# single styling source of truth. THEME_* tokens (theme-common.zsh) compose from
# these. THEME_PALETTE_FILE overrides the path; the ShellSpec suite renders the
# palette to a temp and points it there, so tests don't require `chezmoi apply`.
# The palette is a GENERATED artifact: on a fresh machine .setup.sh runs
# system-onboard (which sources this lib under set -eu) before the full apply
# renders it, so tolerate the pre-generation window — consumers degrade to
# empty C_HEX_* until the theme exists.
_common_palette="${THEME_PALETTE_FILE:-${XDG_CONFIG_HOME:-$HOME/.config}/theme/chezmoi-system.zsh}"
if [[ -r "$_common_palette" ]]; then
  source "$_common_palette"
fi
unset _common_palette

# --- logging ----------------------------------------------------------------
# One house style across every tool. info/ok go to stdout; warnings and errors
# to stderr. The message rides in a %s arg, so a literal % is safe and no
# backslash escapes are interpreted.
log_info() { printf '%s→%s %s\n' "$C_BLU" "$C_RES" "$*"; }
log_ok() { printf '%s✓%s %s\n' "$C_GRN" "$C_RES" "$*"; }
log_warn() { printf '%s⚠%s  %s\n' "$C_YEL" "$C_RES" "$*" >&2; }
log_error() { printf '%serror:%s %s\n' "$C_RED" "$C_RES" "$*" >&2; }
die() {
  log_error "$*"
  exit 1
}

# --- help-token dispatch ----------------------------------------------------
# is_help: the FIRST-arg help check, where a bare `help` subcommand counts.
is_help() {
  case "${1:-}" in
    -h | --help | help) return 0 ;;
    *) return 1 ;;
  esac
}

# args_contain_help: scan a whole arg list for a help FLAG. A bare `help` token
# does NOT count here — it would collide with positional values (service names,
# subcommands, …).
args_contain_help() {
  local a
  for a in "$@"; do
    case "$a" in
      -h | --help) return 0 ;;
    esac
  done
  return 1
}

# --- command presence -------------------------------------------------------
# Die listing EVERY missing command, so the user fixes one round of installs
# instead of rerunning to discover the next gap.
require_cmd() {
  local c
  local -a missing
  missing=()
  for c in "$@"; do
    command -v "$c" >/dev/null 2>&1 || missing+=("$c")
  done
  ((${#missing[@]} == 0)) || die "missing required tool(s): ${missing[*]}"
}

# common::timeout_bin [NAME...] — print the first timeout(1) found, as
# `command -v` reports it; non-zero, printing nothing, when there is none.
# coreutils is `gtimeout` from Homebrew and `timeout` on Linux, and recent
# macOS ships a `timeout` of its own, so the order is the caller's to choose:
# the default prefers gtimeout, and a caller that wants another order names it.
common::timeout_bin() {
  local name
  (($#)) || set -- gtimeout timeout
  for name in "$@"; do
    command -v "$name" 2>/dev/null && return 0
  done
  return 1
}

# troupe::bin — print the troupe binary's path; non-zero when there is none.
# PATH first, then the two Go install dirs: a pane the mux server spawned
# carries the SERVER's PATH, without the interactive profile's go-bin, so a
# bare `command -v` fails exactly where the dialogs and dashboards run.
# Callers keep their own test seams and fallbacks in front of / behind this.
troupe::bin() {
  local p
  p="$(command -v troupe 2>/dev/null)" && [[ -n "$p" ]] && { print -r -- "$p"; return 0; }
  for p in "$HOME/.local/share/go/bin/troupe" "$HOME/go/bin/troupe"; do
    [[ -x "$p" ]] && { print -r -- "$p"; return 0; }
  done
  return 1
}

# --- terminal --------------------------------------------------------------
# have_tty: true when we can reach a controlling terminal for interaction —
# stdin is a tty, or /dev/tty is openable even when stdin is a pipe. Used by
# the prompt helpers and any tool deciding whether to show interactive UI.
have_tty() { [ -t 0 ] || { : </dev/tty; } 2>/dev/null; }

# --- scratch temp files -----------------------------------------------------
# spin::quiet, spin::streamed and system-update's step snapshots each need a
# scratch file that must not outlive the process, and each removes its own on
# the normal return path. An interrupt skips that — and a run parked on an
# unanswered sudo prompt is precisely the case people Ctrl-C. The EXIT handler
# below is what makes the removal unconditional.

# One scratch DIRECTORY per process rather than a registry of paths: callers
# take their file with `f=$(common::tmpfile)`, and a command substitution runs
# in a SUBSHELL — appending to an array there would be discarded along with the
# subshell, leaving the parent's handler with nothing to remove. A directory
# sidesteps that, because its name is derived from $$, which zsh keeps pointing
# at the MAIN shell inside subshells: a subshell's file lands in the same dir
# the parent sweeps. (This is also why the path is recomputed rather than
# cached in a variable — a variable set in a subshell doesn't survive either.)
_common_tmpdir() { print -r -- "${TMPDIR:-/tmp}/zsh-common-$$" }

_common_tmpdir_cleanup() {
  # Spelled out, not $(_common_tmpdir): this runs at the exit of every script
  # that sources the file, and the subshell was a fork each time. The rm runs
  # only for the few that made a scratch dir.
  local dir="${TMPDIR:-/tmp}/zsh-common-$$"
  [[ -d "$dir" ]] && rm -rf -- "$dir"
  return 0
}

# _common_tmpdir_sweep — drop scratch dirs whose owning process is gone.
#
# The EXIT handler cannot be the whole story: zsh skips EXIT traps on SIGTERM,
# and SIGKILL, a kernel panic or a power cut run nothing at all. Repairing
# after the fact covers every one of those, where a signal trap covers only
# some — and it costs no change to any script's signal semantics. It matters
# because $TMPDIR here is /private/tmp, which macOS never sweeps (dirhelper
# only clears the per-user /var/folders temp), so an orphan would otherwise
# sit there forever.
#
# The `U` glob qualifier keeps us to dirs we own: /private/tmp is shared, and
# another user's pid is unsignalable, which would otherwise read as "dead".
# A dead pid whose number has since been recycled reads as alive, so it is
# left alone — declining to clean is always the safe direction here.
_common_tmpdir_sweep() {
  local dir
  for dir in "${TMPDIR:-/tmp}"/zsh-common-<->(NU/); do
    kill -0 "${dir##*-}" 2>/dev/null || rm -rf -- "$dir"
  done
  return 0
}

# common::tmpfile — mktemp inside this process's scratch dir; prints the path.
# Callers may still rm their file early; the dir sweep is the backstop for the
# ones they never reach. The dir is created lazily: most scripts that source
# this file never take a temp file and shouldn't pay a mkdir for the privilege.
# Creating it is also the once-per-process seam for the stale sweep — after the
# first call the dir exists, including for subshell callers.
common::tmpfile() {
  local dir
  dir=$(_common_tmpdir)
  if [[ ! -d "$dir" ]]; then
    mkdir -p -- "$dir" || return 1
    _common_tmpdir_sweep
  fi
  mktemp "$dir/XXXXXX"
}

# common::atomic_write [--mode MODE] <target> [command [args...]]
# Replace <target> in one step: readers see the old file or the new one, never
# a part of either. The content is the command's stdout, or this function's
# stdin when no command is given; the command form is the one to use when the
# producer can fail, because only then is its failure known here — a pipeline
# into this function has already lost it.
#
# The temp file is made beside the target (a rename is atomic only within one
# filesystem) under a name of its own, so two writers never share one. Nothing
# is moved unless everything before the move succeeded; on any failure the
# target is untouched, the temp file is gone, and the status is the failing
# step's — the command's own when it was the command.
#
# The new file's mode is MODE when given, else what a plain `>target` would
# have made under the caller's umask: the same as the `>tmp && mv` this
# replaces. It is NOT the old file's mode; a file that must stay private
# needs --mode 600 on every rewrite.
common::atomic_write() {
  local mode=""
  if [[ "${1:-}" == --mode ]]; then
    mode="${2:?common::atomic_write: --mode needs a value}"
    shift 2
  fi
  local target="${1:?common::atomic_write: target path required}" tmp rc=0
  shift
  # mv would put the temp file INSIDE a directory and call that success.
  [[ ! -d "$target" ]] || return 1
  tmp=$(mktemp "$target.tmp.XXXXXX") || return 1
  if (($#)); then
    "$@" >"$tmp" || rc=$?
  else
    cat >"$tmp" || rc=$?
  fi
  # mktemp made it 0600; give it its final mode before it becomes the target.
  ((rc)) || chmod "${mode:-$(printf '%o' $((8#666 & ~8#$(umask))))}" "$tmp" || rc=$?
  ((rc)) || mv -f -- "$tmp" "$target" || rc=$?
  ((rc)) && rm -f -- "$tmp"
  return $rc
}

# Arm at source time, not inside a function: in zsh a `trap … EXIT` set within a
# function is local to it and fires when that function returns. APPEND to any
# EXIT handler the sourcing shell already has — this file reaches interactive
# shells (transitively via theme-common.zsh) and the ShellSpec harness, and
# neither trap is ours to drop. `trap` lists the current handler as a
# re-runnable `trap -- 'BODY' EXIT` line; read it through a redirect, since
# `$(trap)` would run in a subshell where zsh has already cleared the traps and
# report none. (A script that arms its own bare EXIT trap AFTER sourcing us
# replaces this one — system-package-common.zsh appends for that reason.)
if [[ -z "${_common_tmpdir_trap_armed:-}" ]]; then
  typeset -g _common_tmpdir_trap_armed=1
  _common_trap_prev=""
  # Without a fork: this runs in every script that sources the file, and
  # mktemp + awk + rm were two thirds of its load time. The capture file is
  # made exclusively and private (a trap body is not ours to publish), read
  # with $(<…) and removed with the zsh/files builtin.
  _common_trap_capture="${TMPDIR:-/tmp}/.common-trap.$$.$RANDOM$RANDOM"
  _common_trap_line=""
  # Declared base 10: sysopen would create it in the base of the last math
  # constant zsh parsed (the palette's 16# twins, on a terminal), and
  # `>&16#F` below is then a FILE named 16#F in the caller's directory.
  typeset -gi 10 _common_trap_fd
  if zmodload zsh/system 2>/dev/null && zmodload -F zsh/files b:zf_rm 2>/dev/null &&
    sysopen -w -o creat,excl -m 600 -u _common_trap_fd "$_common_trap_capture" 2>/dev/null; then
    trap >&$_common_trap_fd 2>/dev/null
    exec {_common_trap_fd}>&-
    for _common_trap_line in "${(@f)$(<"$_common_trap_capture")}"; do
      [[ "$_common_trap_line" == *" EXIT" ]] && break
      _common_trap_line=""
    done
    zf_rm -f "$_common_trap_capture"
    unset _common_trap_fd
    if [[ -n "$_common_trap_line" ]]; then
      _common_trap_line=${_common_trap_line#trap -- }  # -> 'BODY' EXIT
      _common_trap_line=${_common_trap_line% EXIT}     # -> 'BODY'
      eval "_common_trap_prev=${_common_trap_line}"
    fi
  fi
  if [[ -n "$_common_trap_prev" ]]; then
    trap "${_common_trap_prev}; _common_tmpdir_cleanup" EXIT
  else
    trap '_common_tmpdir_cleanup' EXIT
  fi
  unset _common_trap_capture _common_trap_prev _common_trap_line _common_trap_fd
fi

# --- the clock --------------------------------------------------------------
# common::now and common::sleep are how this tree reads the time and waits,
# wherever the answer decides something: a poll loop, a settle delay, a
# deadline, a TTL, an age. (A timestamp that is only WRITTEN — a log line, a
# record, an id — reads $EPOCHSECONDS / $EPOCHREALTIME directly.)
#
# common::now [-f | -m]
# Set REPLY to the current time: whole epoch seconds; with -f fractional
# seconds, as $EPOCHREALTIME gives them; with -m whole milliseconds, for
# arithmetic that must not drift (a deadline 0.3 s away, in 0.1 s steps).
# REPLY, not stdout: no subshell on a hot path. Declare `local REPLY` where
# the caller's caller may be using it.
#
# common::sleep <seconds>
# Wait that long; fractions allowed (0.05), a plain number only (no 5s/1m).
# No fork: `sleep` is external in zsh, zselect is not, and zselect is not cut
# short by a signal or a child exiting, so this is a full sleep. A zsh built
# without the module falls back to `sleep`. The resolution is a centisecond;
# anything positive below that waits one.
#
# $COMMON_CLOCK_FILE — the one reason production code knows about tests. When
# it is set AND names a readable file, both functions use that file as the
# clock instead of the real one: no test may wait or assert on elapsed time
# (tests/README-scaffolding.md), and code whose subject IS time can only be
# tested deterministically if the test owns the clock. The file is the
# journal tests/spec_helper.sh writes (spec_clock_set exports this variable
# next to its own SPEC_CLOCK_FILE), append-only, one line per event:
#
#   = <ms>             the clock was set to this many milliseconds
#   + <ms> [request]   it advanced by this many; a sleep adds what was asked
#
# "now" is the last `=` plus every `+` after it; common::sleep appends one
# `+` line (one O_APPEND write, so concurrent sleepers lose nothing) and
# returns at once. Unset, empty, or naming no file: the real clock, always.
# The format has two readers, this one and the awk in spec_helper.sh;
# tests/common_spec.sh feeds both the same journal and compares.
#
# STEPPED. The journal alone makes every wait instant, so nothing can be
# slipped in while the code is "asleep". When a test has also put a gate
# beside the journal (spec_clock_stepped: the directory
# $COMMON_CLOCK_FILE.gate, with a FIFO `go` in it), common::sleep stops there
# instead: it takes the gate's lock (one sleeper at the gate at a time, the
# others queue on the lock), leaves `<pid> <ms> <request>` in the gate's `at`
# file, and reads one line from `go`, which the test writes when it lets the
# nap through (spec_clock_step; the test advances the journal itself, before
# it writes). Any other outcome ends the wait and the sleeper advances the
# journal as it would have without a gate: the test stopped stepping
# (spec_clock_release puts a plain file where the FIFO was), the gate is gone
# (it lives in the test's tmpbase), or nothing came for
# COMMON_CLOCK_STEP_BOUND real seconds (300; a dead man's switch for a
# sleeper whose test was killed: it takes the FIFO away, so the sleepers
# queued behind it do not each wait in turn). No fork, and a signal lands in
# a blocking read, as it does in the real zselect.
#
# common::blocking <what>
# Say that the caller is about to wait where the clock cannot see it: in the
# kernel, on a lock. Under a stepped clock it stops at the gate like a nap
# (`<pid> - <what>` in `at`), so a test can know the code got there; it moves
# no clock. Anywhere else, one string test and nothing more.
zmodload zsh/datetime 2>/dev/null
# zselect times out with rc 1 and no ready fds, so module presence is probed
# once (same guarded pattern as pick-clipboard's CLIP_PROGRESS_ZSELECT).
zmodload zsh/zselect 2>/dev/null && typeset -g _common_have_zselect=1 \
  || typeset -g _common_have_zselect=0

_common_clock_virtual() {
  [[ -n "${COMMON_CLOCK_FILE:-}" && -f "$COMMON_CLOCK_FILE" && -r "$COMMON_CLOCK_FILE" ]]
}

# _common_clock_fold — REPLY = the journal's now, in milliseconds.
_common_clock_fold() {
  local op n rest
  local -i t=0
  while read -r op n rest; do
    [[ "$n" == <-> ]] || continue
    case "$op" in
      '=') t=$n ;;
      '+') (( t += n )) ;;
    esac
  done < "$COMMON_CLOCK_FILE"
  REPLY=$t
}

# _common_clock_gate <ms | -> <request> — stop at the stepped clock's gate
# (see STEPPED above). rc 0 when the test let this wait through and has
# advanced the journal for it; rc 1 when the wait ended any other way.
_common_clock_gate() {
  local gate="$COMMON_CLOCK_FILE.gate" tok="" fd=""
  local -i t0=${EPOCHSECONDS:-0} bound=${COMMON_CLOCK_STEP_BOUND:-300} cut=0
  {
    zmodload zsh/system && zsystem flock -f fd "$gate/lock" || fd=""
    # Checked again under the lock: the test may have stopped stepping
    # while this sleeper queued.
    while [[ -p "$gate/go" ]]; do
      print -r -- "${sysparams[pid]:-$$} $1 $2" >| "$gate/at"
      # <>: opening a FIFO read-write never blocks, and the line the test
      # writes stays in it until it is read here.
      read -r -t "$bound" tok <> "$gate/go" && break
      tok=""
      # A read cut short (a trap that returned) is not the bound; a read
      # that keeps failing is not a wait.
      (( ${EPOCHSECONDS:-0} - t0 < bound && ++cut < 100 )) && continue
      command rm -f -- "$gate/go"
      break
    done
    [[ -z "$fd" ]] || zsystem flock -u "$fd" || :
  } 2>/dev/null
  [[ "$tok" == go ]]
}

common::blocking() {
  [[ -n "${COMMON_CLOCK_FILE:-}" ]] || return 0
  [[ -p "$COMMON_CLOCK_FILE.gate/go" ]] || return 0
  _common_clock_gate - "${1:-wait}" || :
  return 0
}

common::now() {
  if _common_clock_virtual; then
    _common_clock_fold
    case "${1:-}" in
      -m) ;;
      -f) REPLY="$(( REPLY / 1000 )).${(l:3::0:)$(( REPLY % 1000 ))}" ;;
      *) REPLY=$(( REPLY / 1000 )) ;;
    esac
    return 0
  fi
  case "${1:-}" in
    -f) REPLY=${EPOCHREALTIME:-$(date +%s)} ;;
    -m)
      if (( ${+epochtime} )); then
        REPLY=$(( epochtime[1] * 1000 + epochtime[2] / 1000000 ))
      else
        REPLY=$(( $(date +%s) * 1000 ))
      fi
      ;;
    *) REPLY=${EPOCHSECONDS:-$(date +%s)} ;;
  esac
  return 0
}

common::sleep() {
  local s="${1:-0}"
  if _common_clock_virtual; then
    local -i ms=$(( s * 1000 + 0.5 ))
    (( ms > 0 )) || ms=0
    # The request as the test reads it back: seconds, no trailing zeros
    # (0.2, 3, 0.05), whatever float the caller computed it from.
    local req=$(( ms / 1000 )) frac=${(l:3::0:)$(( ms % 1000 ))}
    while [[ "$frac" == *0 ]]; do frac=${frac%0}; done
    [[ -z "$frac" ]] || req+=".$frac"
    if [[ -p "$COMMON_CLOCK_FILE.gate/go" ]]; then
      _common_clock_gate "$ms" "$req" && return 0
      # Let go without a step. A gate that went away with its journal (the
      # test's tmpbase was removed) leaves nothing to advance.
      _common_clock_virtual || return 0
    fi
    print -r -- "+ $ms $req" >> "$COMMON_CLOCK_FILE"
    return 0
  fi
  (( s > 0 )) || return 0
  if (( _common_have_zselect )); then
    local -i cs=$(( s * 100 + 0.5 ))
    (( cs > 0 )) || cs=1
    # zselect exits 1 on timeout — its NORMAL outcome with no fds. The `||`
    # anchors it in a condition so a BARE common::sleep/poll::until under a
    # caller's `set -e` survives (a trailing `return 0` alone never runs:
    # errexit fires on the zselect statement itself).
    zselect -t "$cs" 2>/dev/null || true
    return 0
  fi
  sleep "$s"
}

# --- spinner ----------------------------------------------------------------
# One spinner for the whole tree. Everything animates on STDERR, so a caller's
# stdout stays pipeable and the frames never contaminate captured data.
#
# spin::active
# True when a human is watching. SPIN_PROGRESS forces it on (1) or off (0) —
# the seam for tests, schedulers, and callers with their own progress policy.
spin::active() {
  case "${SPIN_PROGRESS:-}" in
    1) return 0 ;;
    0) return 1 ;;
  esac
  [ -t 2 ]
}

# spin::nap [centiseconds]
# One animation tick (default 0.1s) without forking: `sleep` is external in
# zsh, so a spinner would otherwise fork+exec 10×/second for its whole life —
# the only fork in the common silent case. common::sleep is the fork-free
# wait (and the clock seam).
spin::nap() {
  common::sleep "$(( ${1:-10} / 100.0 ))"
}

# spin::wait <pid> [title]
# Animate a braille spinner with elapsed seconds while <pid> runs, so a silent
# long job never looks frozen. Returns as soon as the process is gone; the
# CALLER still has to `wait` for its exit status. No-op when nobody's watching.
spin::wait() {
  local pid="$1" title="${2:-}"
  spin::active || return 0
  local frames=('⠋' '⠙' '⠹' '⠸' '⠼' '⠴' '⠦' '⠧' '⠇' '⠏')
  local start=$SECONDS s=1 elapsed
  while kill -0 "$pid" 2>/dev/null; do
    elapsed=$((SECONDS - start))
    print -nu2 -- "\r  ${C_BLU}${frames[s]}${C_RES} ${title:+$title }${elapsed}s  "
    spin::nap
    s=$((s % 10 + 1))
  done
  print -nu2 -- "\r\e[K"
}

# _spin_sudo_pending <root_pid>
# True when a `sudo` is running somewhere below <root_pid>. sudo asks for the
# password on the TERMINAL DEVICE, not on the stdout/stderr spin::run captured,
# so the ask lands on the very line the spinner repaints ten times a second: it
# is scribbled out within 100ms and the run reads as frozen while it is really
# waiting on input. Callers stand the spinner down while this holds.
_spin_sudo_pending() {
  ps -Ao pid=,ppid=,comm= 2>/dev/null | awk -v root="$1" '
    { parent[$1] = $2; command[$1] = $3 }
    END {
      for (p in command) {
        if (command[p] !~ /(^|\/)sudo$/) continue
        q = p
        # The hop cap guards against a cycle in a torn ps snapshot, where a
        # walk up the tree would otherwise never terminate.
        for (hops = 0; (q in parent) && q + 0 > 1 && hops < 64; hops++) {
          q = parent[q]
          if (q == root) exit 0
        }
      }
      exit 1
    }'
}

# _spin_sudo_askpass <root_pid>
# True when a pending sudo below <root_pid> was invoked with -A, which means it
# will ask through $SUDO_ASKPASS and will never read this terminal.
#
# Without this the advice below is actively wrong, and it was: Homebrew runs
# `sudo -u root -A -E` for its own cask work, so a run that hit an askpass
# prompt told the user to type where nothing was listening, and the keystrokes
# echoed into the shell. The two features each assumed they owned the sudo
# prompt. `-A` in the argv is what distinguishes them, and it is a property of
# the invocation rather than a guess about the environment.
_spin_sudo_askpass() {
  ps -Ao pid=,ppid=,args= 2>/dev/null | awk -v root="$1" '
    { parent[$1] = $2; line[$1] = $0 }
    END {
      for (p in line) {
        # The pid columns come first, so sudo is always preceded by a space or
        # a slash; anchoring on either keeps "pseudo-foo" out.
        if (line[p] !~ /[ \/]sudo[ \t]/) continue
        if (line[p] !~ /[ \t]-[A-Za-z]*A([ \t]|$)/) continue
        q = p
        for (hops = 0; (q in parent) && q + 0 > 1 && hops < 64; hops++) {
          q = parent[q]
          if (q == root) exit 0
        }
      }
      exit 1
    }'
}

# _spin_say <text>
# Put one notice on the spinner's own row, in place of the frame.
#
# Two things make this more than a `print`. It must NOT end in a newline: a
# committed row cannot be reached again, which is why the first version of this
# message sat on screen for the rest of the run looking like the error that
# stopped it. And it must not wrap, because `\r\e[K` erases exactly one row —
# a wrapped notice would leave its first line stranded, which is the same bug
# one line further up. The width comes from the tty rather than $COLUMNS, which
# reads as 0 in a non-interactive zsh; same idiom, same reason, as theme::rule.
_spin_say() {
  local text="$1" cols
  cols=$({ stty size </dev/tty; } 2>/dev/null | awk '{print $2}') || true
  [[ -z "$cols" ]] && cols="${COLUMNS:-80}"
  ((cols < 20)) && cols=80
  print -nu2 -- "\r\e[K  ${C_YEL}${text[1,cols-3]}${C_RES}"
}

# spin::stream <pid> <file> [title]
# Animate the spinner while <file> stays empty, then — the moment <pid> writes
# its first byte — clear the spinner and mirror <file> to stdout as it grows.
# A silent command shows life; a talking one streams live instead of being
# buffered to the end. Returns once <pid> is gone (after flushing the tail);
# the CALLER still has to `wait` for its exit status.
#
# Mirroring happens even when nobody is watching (no TTY): the animation is
# optional, delivering the command's output never is.
spin::stream() {
  local pid="$1" file="$2" title="${3:-}"
  local frames=('⠋' '⠙' '⠹' '⠸' '⠼' '⠴' '⠦' '⠧' '⠇' '⠏')
  local start=$SECONDS s=1 elapsed off=1 size spinning=1 active=1 stall=0
  local sudo_poll=0 sudo_pending=0 sudo_shown=0
  spin::active || { spinning=0; active=0 }
  # `[[ -s ]]` costs no fork, so the common silent case never pays for the
  # size arithmetic below — that starts only once there IS output to mirror.
  while kill -0 "$pid" 2>/dev/null; do
    if [[ -s "$file" ]]; then
      size=$(wc -c <"$file" 2>/dev/null) || size=0
      if ((size >= off)); then
        if ((spinning)); then
          print -nu2 -- "\r\e[K"
          spinning=0
          # Whatever was on that row went with it, including the sudo notice,
          # which must be able to come back if the ask is still waiting.
          sudo_shown=0
        fi
        tail -c "+$off" "$file"
        off=$((size + 1))
        stall=0
      elif ((active && ++stall >= 5)); then
        # Quiet for ~0.5s mid-stream, so bring the spinner BACK rather than
        # retiring it at the first byte: `brew bundle` announces "Upgrading
        # google-chrome" and then downloads it in silence for minutes, which
        # is exactly the dead air the spinner exists to cover.
        spinning=1
      fi
    fi
    if ((spinning)); then
      elapsed=$((SECONDS - start))
      # _spin_sudo_pending costs a fork, so keep it off the common path: poll
      # every ~2s, and only once a spin has already outlasted the short silences
      # that make up almost every call.
      if ((elapsed >= 5 && ++sudo_poll >= 20)); then
        sudo_poll=0
        _spin_sudo_pending "$pid" && sudo_pending=1 || sudo_pending=0
      fi
      if ((sudo_pending)); then
        # sudo already printed its own prompt and we overwrote it, and it cannot
        # be asked to print again — so say what is wanted and stop repainting.
        # Where to type depends on who is asking: a terminal prompt takes the
        # keystrokes with echo off, an askpass prompt is somewhere else entirely
        # and the terminal is not listening at all.
        if ((!sudo_shown)); then
          if _spin_sudo_askpass "$pid"; then
            _spin_say "waiting for your sudo password — answer the prompt in the floating pane"
          else
            _spin_say "waiting for your sudo password — type it here (input is hidden)"
          fi
          sudo_shown=1
        fi
      else
        # The ask has been answered, so take the instruction back down: left up,
        # a stale "type it here" reads as an error that stopped the run.
        if ((sudo_shown)); then
          print -nu2 -- "\r\e[K"
          sudo_shown=0
        fi
        print -nu2 -- "\r  ${C_BLU}${frames[s]}${C_RES} ${title:+$title }${elapsed}s  "
        s=$((s % 10 + 1))
      fi
    fi
    spin::nap
  done
  ((spinning)) && print -nu2 -- "\r\e[K"
  # Whatever landed between the last poll and exit. Without this the final
  # lines of a fast-finishing command would be dropped.
  size=$(wc -c <"$file" 2>/dev/null) || size=0
  ((size >= off)) && tail -c "+$off" "$file"
  return 0
}

# spin::run [--merge-stderr] [--stream] <title> <outfile> <-- cmd...>
# Run <cmd> with its stdout captured to <outfile> while the spinner animates,
# and return <cmd>'s exit status. Only stdout is redirected by default, so
# <outfile> stays clean when it is DATA the caller parses; --merge-stderr folds
# stderr in too, for callers silencing a command purely to cut noise.
#
# Without --stream a captured command that fails dies SILENTLY — the caller
# owns surfacing <outfile> on a non-zero return, or the error is simply lost.
# With --stream the output is mirrored live (see spin::stream) and <outfile> is
# just the conduit, so there is nothing left for the caller to surface.
spin::run() {
  local merge=0 stream=0
  while true; do
    case "${1:-}" in
      --merge-stderr)
        merge=1
        shift
        ;;
      --stream)
        stream=1
        shift
        ;;
      *) break ;;
    esac
  done
  local title="$1" outfile="$2"
  shift 2
  [[ "${1:-}" == -- ]] && shift
  local rc=0 pid
  if ((merge)); then
    "$@" >"$outfile" 2>&1 &
  else
    "$@" >"$outfile" &
  fi
  pid=$!
  if ((stream)); then
    spin::stream "$pid" "$outfile" "$title"
  else
    spin::wait "$pid" "$title"
  fi
  wait "$pid" || rc=$?
  return $rc
}

# spin::quiet <title> <cmd...>
# Run a command behind a spinner with its output captured, surfacing that
# output ONLY if it fails. For tools whose SUCCESS output is pure noise — npm
# announcing "changed 1 package" when the version is identical, uv listing every
# resolved transitive dependency — where the caller reports the real outcome by
# other means. A failure must never be silenced along with the noise, hence the
# dump. Returns the command's exit status.
spin::quiet() {
  local title="$1"
  shift
  local out rc=0
  out=$(common::tmpfile)
  spin::run --merge-stderr "$title" "$out" -- "$@" || rc=$?
  ((rc == 0)) || cat "$out" >&2
  rm -f "$out"
  return $rc
}

# spin::streamed <title> <cmd...>
# Run a command that is SILENT when there is nothing to do but narrates real
# work (brew bundle, cargo, go install, ya pkg upgrade). Spins through the dead
# air, then streams the output live the instant it speaks, so a long build
# reports progress as it happens instead of arriving in one lump at the end.
# Returns the command's exit status.
#
# Prefer this over spin::quiet whenever the output is signal rather than noise:
# nothing is withheld, so there is nothing for the caller to surface on failure.
spin::streamed() {
  local title="$1"
  shift
  local out rc=0
  out=$(common::tmpfile)
  spin::run --merge-stderr --stream "$title" "$out" -- "$@" || rc=$?
  rm -f "$out"
  return $rc
}

# --- change reporting -------------------------------------------------------
# report::changes <before_file> <after_file> [singular_noun]
# The post-update status report. Both files are "name<TAB>version" TSV
# snapshots taken either side of the work — versions, git hashes, lockfile
# commits, whatever identifies a thing's state. This is what lets a caller
# silence a chatty tool: the report states the outcome from observed fact
# rather than from parsing the tool's prose.
#
# Prints a line per entry that actually moved, then a single tally for the
# rest. Unchanged entries deliberately get NO line of their own: on a
# Homebrew-sized ecosystem they bury the handful of lines that matter.
#
# Transitions are reported without claiming a direction — a version that moves
# backwards (a pin, a downgrade) is as real a change as an upgrade, and
# comparing arbitrary version strings to tell them apart isn't worth it.
report::changes() {
  local before="$1" after="$2" noun="${3:-package}"
  local unchanged=0 name verb detail
  # awk classifies and pre-formats, emitting "name<TAB>verb<TAB>detail". No
  # INTERIOR field may be empty: tab counts as IFS whitespace, so `read` folds
  # a run of tabs into one delimiter and an empty middle column would silently
  # shift every field after it left.
  #
  # FILENAME (not NR==FNR) for the same reason as pkg::changed_versions: with
  # an EMPTY before file the classic idiom reads the after file's first rows as
  # "before" and swallows them.
  while IFS=$'\t' read -r name verb detail; do
    case "$verb" in
      +) log_ok "$name installed: $detail" ;;
      -) log_ok "$name removed: $detail" ;;
      '~') log_ok "$name $detail" ;;
      =) unchanged=$((unchanged + 1)) ;;
    esac
  done < <(awk -F'\t' -v before="$before" '
      FILENAME == before { old[$1] = $2; next }
      {
        seen[$1] = 1
        if (!($1 in old))        printf "%s\t+\t%s\n", $1, $2
        else if (old[$1] != $2)  printf "%s\t~\t%s → %s\n", $1, old[$1], $2
        else                     printf "%s\t=\t%s\n", $1, $2
      }
      END { for (n in old) if (!(n in seen)) printf "%s\t-\t%s\n", n, old[n] }
    ' "$before" "$after" | sort)
  if ((unchanged > 0)); then
    # <noun> arrives singular; the -y/-ies rule covers every caller's word
    # (crate, tool, package, formula, binary, snap, plugin, extension).
    if ((unchanged != 1)); then
      if [[ "$noun" == *y ]]; then
        noun="${noun%y}ies"
      else
        noun="${noun}s"
      fi
    fi
    log_info "$unchanged $noun already up to date"
  fi
  return 0
}

# --- iteration with a failure tally -----------------------------------------
# for_each <label> <fn>   (items on stdin, one per line)
# Run <fn> "<item>" for each non-empty line, counting the ones that return
# non-zero. <fn> is responsible for any per-item message; for_each emits a
# "<label>: N of M failed" summary when any failed and returns the failure
# count (0 = all succeeded). The loop runs in the caller's shell — feed it with
# `for_each ... < <(producer)` rather than a pipe so the tally is reliable
# (a piped last stage runs in a subshell, which would lose the count).
for_each() {
  local label="$1" fn="$2" item total=0 failures=0
  while IFS= read -r item; do
    [ -n "$item" ] || continue
    total=$((total + 1))
    "$fn" "$item" || failures=$((failures + 1))
  done
  [ "$failures" -gt 0 ] && log_warn "$label: $failures of $total failed"
  return "$failures"
}

# --- bounded polling --------------------------------------------------------
# poll::until <timeout_s> <interval_s> <cmd...>
# Run <cmd> repeatedly until it succeeds (rc 0) or <timeout_s> wall-clock
# seconds elapse. The IN-PROCESS twin of the `wait-until` bin: <cmd> runs in
# THIS shell, so it can be a shell function closing over the caller's locals
# (dynamic scope) — where `wait-until` execs an external program and is the
# right tool for an external-command condition. Same contract otherwise:
#
#   * <cmd> is checked ONCE before the first sleep, so an already-true
#     condition returns immediately (rc 0);
#   * the budget is a WALL CLOCK — the elapsed check happens BEFORE each nap,
#     so a slow condition cannot overrun the timeout by more than one probe;
#   * a non-positive interval is not a cadence: check exactly once.
#
# Returns 0 the instant <cmd> succeeds, 1 on timeout. Both args accept floats.
poll::until() {
  local timeout="$1" interval="$2"
  shift 2
  if (( interval <= 0 )); then
    "$@" && return 0
    return 1
  fi
  # Fork-free nap via spin::nap (centiseconds, min 1 so a tiny float interval
  # can't degenerate into a busy loop).
  local -i interval_cs=$(( interval * 100 ))
  (( interval_cs < 1 )) && interval_cs=1
  # The budget in whole milliseconds off the clock seam: integers, so a
  # budget that is a multiple of the interval ends on the same probe every
  # time. `local REPLY` keeps the caller's (and <cmd>'s) REPLY out of it.
  local REPLY
  local -i start_ms timeout_ms=$(( timeout * 1000 + 0.5 ))
  common::now -m
  start_ms=$REPLY
  while true; do
    "$@" && return 0
    common::now -m
    (( REPLY - start_ms >= timeout_ms )) && return 1
    spin::nap "$interval_cs"
  done
}

# --- run locks --------------------------------------------------------------
# lock::hold <lockfile> [timeout_s]
# Acquire a run-lock via `zsystem flock`, held until the process exits (flock
# keeps the fd open). timeout defaults to 0 = NON-BLOCKING: rc 1 when the lock
# is already held (callers coalesce/skip rather than queue). A positive timeout
# waits up to that many seconds for the current holder to finish. Returns the
# `zsystem flock` status: 0 on acquire; 2 when a positive timeout ran out with
# the lock still held; 1 when busy with timeout 0, or on an error (a file that
# cannot be opened).
#
# The lockfile touch is CONDITIONAL (only when the file is absent) — NOT an
# unconditional `: >> file`. This is load-bearing under fcntl: `zsystem flock`
# is backed by POSIX fcntl record locks, which are owned by the PROCESS, so
# opening-then-closing ANY fd on the file (which `: >> file` does) drops EVERY
# lock that process already holds on it. A caller re-locking a file it already
# holds on another fd — e.g. clipboard-mount's `ensure` (holding the lock)
# calling `teardown` (which re-locks) in the same process — would have its
# outer lock silently dropped by an unconditional touch, opening a window a
# concurrent process can steal. Skipping the touch when the file exists never
# opens that fd, so the existing hold survives; when the file is absent the
# process holds no lock on it yet, so creating it is safe. (See the
# clipboard-mount cm::teardown comment, which this shared default preserves.)
lock::hold() {
  local lockfile="$1" timeout="${2:-0}"
  zmodload zsh/system 2>/dev/null
  [[ -e "$lockfile" ]] || : >> "$lockfile" 2>/dev/null
  # -i: zsh retries a busy lock once a SECOND by default, so a waiter noticed
  # a lock released 10 ms later only after a full second. 0.05 s keeps a
  # contended caller responsive at a negligible cost while it waits. zsh 5.8
  # has no -i and fails at once with rc 1, as for any error (a wait that runs
  # out is rc 2), so rc 1 is retried once without it.
  if [[ "$timeout" == (0|0.0|) ]]; then
    zsystem flock -t 0 "$lockfile" 2>/dev/null
  else
    local rc
    zsystem flock -t "$timeout" -i 0.05 "$lockfile" 2>/dev/null
    rc=$?
    ((rc == 1)) || return $rc
    zsystem flock -t "$timeout" "$lockfile" 2>/dev/null
  fi
}

# --- notifications ----------------------------------------------------------
# notify::available [--path]
# True when the running Hammerspoon's `hs` CLI is reachable, i.e. an OSD
# notification can actually be shown. A set $HS is the whole answer (no
# fallback: a caller that names a CLI must never reach another one); unset, the
# Homebrew path, then PATH. With --path it also prints the resolved hs path on stdout
# (nothing + rc 1 when unavailable). This is the probe `notify` uses to bail
# quietly with no `hs`. It answers "can this machine paint an OSD", NOT "will
# the user see one" — over ssh those differ, and only notify itself knows which
# screen a message is bound for, so callers should call notify and read its rc
# rather than pre-flighting with this.
notify::available() {
  local hs="${HS:-}"
  if [ -z "$hs" ]; then
    hs=/opt/homebrew/bin/hs
    [ -x "$hs" ] || hs="$(command -v hs 2>/dev/null || true)"
  fi
  [ -n "$hs" ] && [ -x "$hs" ] || return 1
  [ "${1:-}" = --path ] && printf '%s' "$hs"
  return 0
}

# Directory holding this file, for the sibling libs the bridge route pulls in
# lazily. Resolved the same way pick-common.zsh does (`%x` is the file being
# sourced), so it is correct in the repo checkout, the installed tree and the
# ShellSpec sandbox alike.
_COMMON_LIB_DIR="${${(%):-%x}:A:h}"

# _notify_bridge_target — true when this notification belongs on ANOTHER
# machine's screen.
#
# Whether `hs` exists is not the question: on a Mac reached over SSH it exists
# and it is the wrong screen. The question is only where the human is, which is
# the canonical remote test (mux::is_remote).
#
# Deliberately does NOT probe the bridge. Folding reachability into this gate
# would make an unreachable bridge fall through to the local `hs` and paint the
# OSD on the remote box's screen — the precise bug this route exists to remove.
# Destination and deliverability are separate questions; only the first one
# chooses a path.
#
# NOTIFY_VIA_BRIDGE exists because a tmux server does not inherit SSH_* — it
# was born from whatever session started it, possibly days ago. Callers running
# in that context (tmux-alert-notify, copy-pwd) already resolve remoteness the
# only way that works there, per attached client via mux::session_is_remote,
# and pass the verdict in. It is that helper's answer, not a second probe.
_notify_bridge_target() {
  [ -n "${NOTIFY_VIA_BRIDGE:-}" ] && return 0
  [ -r "$_COMMON_LIB_DIR/mux-bootstrap.zsh" ] || return 1
  source "$_COMMON_LIB_DIR/mux-bootstrap.zsh" 2>/dev/null || return 1
  mux::is_remote
}

# _notify_bridge_send STYLE ICON SOUND TEXT — one `osd.notify` to the origin.
# STYLE is the closed enum plain|ansi (§6.6): the Lua global name the old `n`
# payload carried never crosses the wire anymore — the handler maps the enum
# to its callable internally (P5). The text rides the invoker's stdin, so
# newlines and ANSI stay byte-exact with no scratch file to outlive.
#
# No pre-flight probe: the send IS the reachability test, and against loopback
# a missing listener refuses immediately rather than burning the timeout.
_notify_bridge_send() {
  local style="$1" icon="$2" sound="$3" text="$4"
  [ -r "$_COMMON_LIB_DIR/clipboard-bridge-client.zsh" ] || return 1
  source "$_COMMON_LIB_DIR/clipboard-bridge-client.zsh" 2>/dev/null || return 1
  local host
  host=$(source "$_COMMON_LIB_DIR/clipboard-store-core.zsh" 2>/dev/null && clip::self_host) || return 1
  [ -n "$host" ] || return 1
  print -rn -- "$text" | clipbridge::notify "$style" "$icon" "$sound" "$host"
}

# notify [--icon SPEC] [--sound NAME] [--ansi] MESSAGE...
#
# Show a transient on-screen notification through the already-running
# Hammerspoon's custom OSD (the same widget used for volume/brightness), via
# the global `notify`/`notifyAnsi` Lua helpers it exposes. This is our
# replacement for terminal-notifier: ephemeral, consistent, with a chosen icon
# and system sound — and it actually honours both on current macOS.
#
#   --icon  SPEC   OSD icon: an SVG name, `glyph:<nerd-font-name>`, or
#                  `swatch:#RRGGBB`. Omitted → no icon.
#   --sound NAME   System sound (System Settings → Sound), e.g. Frog/Glass.
#                  Omitted/empty → silent.
#   --ansi         MESSAGE may carry ANSI SGR colour escapes (routes to the
#                  `notifyAnsi` helper instead of `notify`).
#
# notify::_history_append STYLE ICON SOUND TEXT KIND SOURCE META ACK
# One JSON line per toast into the notification history (phase 3, job-runner
# spec §8): `${XDG_STATE_HOME:-~/.local/state}/notify/history.jsonl`, seam
# NOTIFY_HISTORY_FILE. Built with jq (proper escaping); META must be a JSON
# value and is dropped silently when it is not (history must never fail the
# toast — every exit here is a quiet return 0). Rotation: past 512KB the file
# is atomically rewritten to its last 1000 lines (tmp + mv; a lost race just
# means the other writer's rotation won).
notify::_history_append() {
  local style="$1" icon="$2" sound="$3" text="$4" kind="$5" src="$6" meta="$7" ack="${8:-0}"
  local file="${NOTIFY_HISTORY_FILE:-${XDG_STATE_HOME:-$HOME/.local/state}/notify/history.jsonl}"
  command -v jq >/dev/null 2>&1 || return 0
  mkdir -p -- "${file:h}" 2>/dev/null || return 0
  zmodload zsh/datetime 2>/dev/null
  local ts="${EPOCHSECONDS:-$(date +%s)}"
  local line
  local ack_json=false
  [ "$ack" = 1 ] && ack_json=true
  line=$(jq -nc --argjson ts "$ts" \
    --arg icon "$icon" --arg text "$text" --arg sound "$sound" \
    --arg style "$style" --arg kind "$kind" --arg source "$src" \
    --argjson ack "$ack_json" \
    '{ts:$ts, icon:$icon, text:$text, sound:$sound, style:$style,
      kind:$kind, source:$source, ack:$ack}') || return 0
  if [ -n "$meta" ]; then
    local with_meta
    if with_meta=$(jq -c --argjson m "$meta" '. + {meta:$m}' <<<"$line" 2>/dev/null); then
      line="$with_meta"
    fi
  fi
  print -r -- "$line" >> "$file" 2>/dev/null || return 0
  local -a _sz
  if zmodload -F zsh/stat b:zstat 2>/dev/null && zstat -A _sz +size -- "$file" 2>/dev/null; then
    if (( _sz[1] > 524288 )); then
      local tmp="${file}.rot.$$"
      if tail -n 1000 -- "$file" > "$tmp" 2>/dev/null; then
        mv -f -- "$tmp" "$file" 2>/dev/null || rm -f -- "$tmp"
      else
        rm -f -- "$tmp"
      fi
    fi
  fi
  return 0
}

# notify::_ack_ledger_add — one line into the unacked ledger
# (${XDG_STATE_HOME:-~/.local/state}/notify/unacked, seam
# NOTIFY_UNACKED_FILE; appends are atomic, wc -l is the count) and a
# status-bar poke so the 󰂚 element appears immediately. Quiet best-effort
# throughout — the ledger must never fail the toast.
notify::_ack_ledger_add() {
  local file="${NOTIFY_UNACKED_FILE:-${XDG_STATE_HOME:-$HOME/.local/state}/notify/unacked}"
  mkdir -p -- "${file:h}" 2>/dev/null || return 0
  zmodload zsh/datetime 2>/dev/null
  print -r -- "${EPOCHSECONDS:-0}" >> "$file" 2>/dev/null || return 0
  notify::statusbar_refresh || :
  return 0
}

# notify::statusbar_refresh — repaint the tmux status bar NOW (the 󰀲/󰂚
# elements read live state, so a repaint is all an event needs). Addressed
# at the default server regardless of $TMUX — writers may run from daemon
# environments — and fire-and-forget: no server, no problem.
# NOTIFY_TMUX_BIN is the seam.
notify::statusbar_refresh() {
  local tmux_bin="${NOTIFY_TMUX_BIN:-tmux}"
  command -v "$tmux_bin" >/dev/null 2>&1 || return 0
  "$tmux_bin" refresh-client -S 2>/dev/null || :
  return 0
}

# Best-effort by design: it drives the running Hammerspoon through its `hs`
# CLI (path overridable via $HS). Returns 1 (quietly) when `hs` is unavailable
# and 2 when there is nothing to show, so callers on hot paths can ignore the
# result. Synchronous — background it (`notify ... &`) where a stray OSD hiccup
# must never delay the caller.
#
# Over SSH the notification is sent to the machine the human is sitting at,
# through the clipboard bridge's `n` op, instead of being painted on the remote
# box's own screen. That route is exclusive: once taken, the local `hs` is not
# consulted even on failure, because falling back would reintroduce exactly the
# wrong-screen OSD the route exists to avoid.
#
# Every toast is also appended to the notification history (phase 3, job-runner
# spec §8) BEFORE dispatch — sender-side: a toast that fails to deliver still
# happened; delivery is transport. `--kind <k>` (default generic), `--source
# <s>` (default the invoking script's name), and `--meta <json>` (opaque extra,
# e.g. a job's ids) tag the entry for pick-notifications; existing callers need
# none of them.
#
# `--ack` marks the toast as ACKNOWLEDGABLE (user ruling, phase 3 UI rev):
# beyond the history tag, it appends one line to the unacked ledger and pokes
# the tmux status bar — the 󰂚 element counts unacknowledged toasts until
# pick-notifications is opened (opening is the acknowledgment), and the
# picker renders ack-able entries distinctly.
notify() {
  local icon="" sound="" style="plain"
  local kind="generic" source_tag="${ZSH_ARGZERO:t}" meta="" ack=0 record_only=0
  while [ $# -gt 0 ]; do
    case "$1" in
      --ack)
        ack=1
        shift
        ;;
      # The history entry (and the --ack ledger) and nothing shown or
      # played: for a notification something else is already raising.
      --record-only)
        record_only=1
        shift
        ;;
      --kind)
        if [ $# -ge 2 ]; then kind="$2"; shift 2; else shift; fi
        ;;
      --kind=*)
        kind="${1#--kind=}"
        shift
        ;;
      --source)
        if [ $# -ge 2 ]; then source_tag="$2"; shift 2; else shift; fi
        ;;
      --source=*)
        source_tag="${1#--source=}"
        shift
        ;;
      --meta)
        if [ $# -ge 2 ]; then meta="$2"; shift 2; else shift; fi
        ;;
      --meta=*)
        meta="${1#--meta=}"
        shift
        ;;
      -i | --icon)
        if [ $# -ge 2 ]; then
          icon="$2"
          shift 2
        else shift; fi
        ;;
      --icon=*)
        icon="${1#--icon=}"
        shift
        ;;
      -s | --sound)
        if [ $# -ge 2 ]; then
          sound="$2"
          shift 2
        else shift; fi
        ;;
      --sound=*)
        sound="${1#--sound=}"
        shift
        ;;
      --ansi)
        style="ansi"
        shift
        ;;
      --)
        shift
        break
        ;;
      *) break ;;
    esac
  done

  local text="$*"
  [ -n "$text" ] || [ -n "$icon" ] || return 2

  notify::_history_append "$style" "$icon" "$sound" "$text" "$kind" "$source_tag" "$meta" "$ack" 2>/dev/null || :
  if [ "$ack" = 1 ]; then
    notify::_ack_ledger_add 2>/dev/null || :
  fi
  [ "$record_only" = 1 ] && return 0

  if _notify_bridge_target; then
    _notify_bridge_send "$style" "$icon" "$sound" "$text" && return 0
    return 1
  fi

  local hs
  hs="$(notify::available --path)" || return 1

  # `hs -c` runs inside the already-running Hammerspoon process, so client
  # environment variables are invisible there; pass every argument as a Lua
  # string literal (or bare `nil` when empty). The style→global mapping lives
  # here only for the LOCAL route — on the wire, style is the enum (P5).
  local fn="notify" cmd
  [ "$style" = "ansi" ] && fn="notifyAnsi"
  cmd="$fn($(_notify_lua_arg "$icon"), $(_notify_lua_arg "$text"), $(_notify_lua_arg "$sound"))"

  # The `hs` CLI blocks on its Mach-port lookup when it can't reach the running
  # Hammerspoon (it's not running, or we're in a different launch context), and
  # its own `-t` timeout does not bound that wait. Cap it with timeout(1) so a
  # stuck lookup can never wedge the caller; on its own this stays synchronous.
  # -q on EVERY hs CLI call (the clipboard snappiness rule): Hammerspoon
  # 1.1.1's hs.ipc console mirror has an upstream recursion bug — a print
  # landing while a mirrored CLI request is active wedges the instance
  # into "already recursing", every later request is refused WITH a
  # console warning, and laying those out blocks the main thread/event
  # taps (live 2026-08-17: the GUI picker's DOWN key stalled 2-3s under
  # hundreds of cascade warnings). notify is the most frequent CLI caller
  # in the system, so it must never open a mirrored request.
  local tbin
  if tbin=$(common::timeout_bin); then
    "$tbin" 5 "$hs" -q -t 4 -c "$cmd"
  else
    "$hs" -q -t 4 -c "$cmd"
  fi
}

# _notify_lua_arg VALUE — emit a Lua literal on stdout: a double-quoted,
# escaped string, or bare `nil` when VALUE is empty. Private to notify().
_notify_lua_arg() {
  [ -n "$1" ] || {
    printf 'nil'
    return 0
  }
  local v="$1"
  v="${v//\\/\\\\}"
  v="${v//\"/\\\"}"
  v="${v//$'\033'/\\27}"
  v="${v//$'\n'/\\n}"
  v="${v//$'\r'/\\r}"
  v="${v//$'\t'/\\t}"
  printf '"%s"' "$v"
}
