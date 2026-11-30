# Tests for run_after_62-rex-jobs-session: on apply, Rex's Jobs session is
# kept open with a tab of its own labelled Jobs, so a second session always
# exists and Rex always shows the session name. Never starts a server, never
# fails the apply. Rendered and run for real against a stub `rex`.
Describe 'Rex Jobs session hook'
  HOOK="$SHELLSPEC_PROJECT_ROOT/home/.chezmoiscripts/run_after_62-rex-jobs-session.sh.tmpl"

  # The template has no per-example input: rendered once for the file and
  # hard-linked into each sandbox.
  Include tests/exec_warm_helper.sh
  once() {
    JS_FIX="$SHELLSPEC_TMPBASE/js-fix"; mkdir -p "$JS_FIX"
    spec_render_template "$HOOK" "$JS_FIX/hook.sh" 2>"$JS_FIX/render.err"
    JS_RENDER_ERR=$(<"$JS_FIX/render.err")
    spec_exec_pool_warm 1
  }
  BeforeAll 'once'
  setup() {
    spec_sandbox; JS_TMP=$SANDBOX
    ln "$JS_FIX/hook.sh" "$JS_TMP/hook.sh"
    print -rn -- "$JS_RENDER_ERR" >"$JS_TMP/render.err"
    # `ls --json` answers sessions.json (default: Main only); `window ls`
    # answers windows.json (default: no tabs); `new` and `window new`
    # succeed unless STUB_NEW=fail.
    spec_fake_rex "$JS_TMP" \
      '*" window ls "*) answer windows.json '"'"'{"windows":[]}'"'"' ;;' \
      '*" new Jobs "*|*" window new "*) [ "${STUB_NEW:-ok}" = ok ] ;;'
  }
  BeforeEach 'setup'

  hook() {
    env HOME="$JS_TMP/home" JOB_STATE_ROOT="$JS_TMP/jobs" MUX_REX_BIN="${1-$JS_TMP/rex}" \
      zsh -f "$JS_TMP/hook.sh"
    print -r -- "rc=$?"
  }
  calls() { spec_stub_calls "$JS_TMP" rex; }
  made() { calls | grep -E ' new Jobs | window new ' || print none; }
  with_jobs() {
    print -r -- '{"sessions":[{"session_id":"session:main","label":"Main"},{"session_id":"session:jobs","label":"Jobs"}]}' \
      >"$JS_TMP/sessions.json"
  }

  It 'renders'
    When call cat "$JS_TMP/render.err"
    The output should equal ""
  End

  It 'opens the Jobs session, with its Jobs tab, when there is none'
    run() { hook; made; }
    When call run
    The output should equal "🗂️  Opened Rex's Jobs session, so the session name always shows.
rc=0
--autostart=false --timeout 5s new Jobs --window=Jobs"
  End

  # Closing the Jobs tab by hand, or the last job tab before this hook
  # existed, left Jobs without it.
  It 'adds the Jobs tab, without switching to it, when the session lacks it'
    with_jobs
    print -r -- '{"windows":[{"window_id":"window:w","label":"a job"}]}' >"$JS_TMP/windows.json"
    run() { hook; made; }
    When call run
    The output should equal "🗂️  Reopened the Jobs tab in Rex's Jobs session.
rc=0
--autostart=false --timeout 5s window new -s Jobs Jobs --focus=false"
  End

  It 'leaves a Jobs session that has its tab alone'
    with_jobs
    print -r -- '{"windows":[{"window_id":"window:j","label":"Jobs"},{"window_id":"window:w","label":"a job"}]}' >"$JS_TMP/windows.json"
    run() { hook; made; }
    When call run
    The output should equal "rc=0
none"
  End

  # rex-tab-numbers labels it "2<U+2060> Jobs": still the Jobs tab.
  It 'knows its Jobs tab under the number tab-numbers gives it'
    with_jobs
    print -r -- '{"windows":[{"window_id":"window:w","label":"1\u2060 a job"},{"window_id":"window:j","label":"2\u2060 Jobs"}]}' >"$JS_TMP/windows.json"
    run() { hook; made; }
    When call run
    The output should equal "rc=0
none"
  End

  It 'says the next apply retries when Rex refuses, without failing the apply'
    export STUB_NEW=fail
    When call hook
    The output should equal "rc=0"
    The error should include "the next 'chezmoi apply' tries again"
  End

  It 'is a silent no-op with no server'
    export STUB_SERVER=down
    run() { hook; made; }
    When call run
    The output should equal "rc=0
none"
  End

  It 'is a silent no-op on a machine without rex'
    When call hook "$JS_TMP/no-such-rex"
    The output should equal "rc=0"
  End

  It 'never calls rex without --autostart=false'
    run() { hook >/dev/null; calls | grep -c -v -- '--autostart=false' || true; }
    When call run
    The output should equal "0"
  End

  It 'holds the Jobs lock the job openers take'
    run() { hook >/dev/null; [ -e "$JS_TMP/jobs/.rex.lock" ] && print locked; }
    When call run
    The output should equal "locked"
  End
End
