# Tests for run_after_61-rex-settings: on apply, the `settings_apply` action
# is run on every connected local Mac app — never starting a server, never
# failing the apply — until it lands once per settings/theme stamp; Remote
# Control is turned on first. Rendered and run for real against a stub `rex`
# and a stub `defaults` (never the real preferences).
Describe 'Rex settings hook'
  HOOK="$SHELLSPEC_PROJECT_ROOT/home/.chezmoiscripts/run_after_61-rex-settings.sh.tmpl"

  # The template and the client list have no per-example input: rendered and
  # read once for the file (the hook hard-linked into each sandbox). The
  # fake rex an example writes runs from a pooled inode, exec'd once here.
  Include tests/exec_warm_helper.sh
  once() {
    SH_FIX="$SHELLSPEC_TMPBASE/sh-fix"; mkdir -p "$SH_FIX"
    spec_render_template "$HOOK" "$SH_FIX/hook.sh" 2>"$SH_FIX/render.err"
    SH_RENDER_ERR=$(<"$SH_FIX/render.err")
    cat >"$SH_FIX/clients.json" <<'EOS'
{"clients":[
 {"client_id":"client:mac","info":{"kind":"app","platform":"macos"},"principal":{"transport":"unix"},"connection_state":"connected","session_ids":["session:a","session:b"]},
 {"client_id":"client:ipad","info":{"kind":"app","platform":"ios"},"principal":{"transport":"tailscale"},"connection_state":"connected","session_ids":["session:a"]},
 {"client_id":"client:remote-mac","info":{"kind":"app","platform":"macos"},"principal":{"transport":"tailscale"},"connection_state":"connected","session_ids":["session:a"]},
 {"client_id":"client:gone","info":{"kind":"app","platform":"macos"},"principal":{"transport":"unix"},"connection_state":"lost","session_ids":["session:a"]},
 {"client_id":"client:idle","info":{"kind":"app","platform":"macos"},"principal":{"transport":"unix"},"connection_state":"connected"},
 {"client_id":"client:cli","info":{"kind":"cli","platform":"macos"},"principal":{"transport":"unix"},"connection_state":"connected"}]}
EOS
    SH_CLIENTS=$(<"$SH_FIX/clients.json")
    spec_exec_pool_warm 1
  }
  BeforeAll 'once'
  setup() {
    spec_sandbox; SH_TMP=$SANDBOX
    ln "$SH_FIX/hook.sh" "$SH_TMP/hook.sh"
    # A copy, not a link: examples replace the client list in place.
    print -r -- "$SH_CLIENTS" >"$SH_TMP/clients.json"
    print -rn -- "$SH_RENDER_ERR" >"$SH_TMP/render.err"
    # `client ls` answers from clients.json, or exits 4 with no server.
    spec_fake_rex "$SH_TMP" '*settings_apply*) [ "${STUB_DO:-ok}" = ok ] ;;'
    # `defaults read` answers $STUB_RC (empty: the key is absent, exit 1).
    # On by default; the Remote Control examples say otherwise.
    spec_stub "$SH_TMP" defaults \
      'case "$1" in read) [ -n "${STUB_RC:-}" ] || exit 1; echo "$STUB_RC" ;; esac'
    STUB_RC=1
    export STUB_RC
  }
  BeforeEach 'setup'

  hook() {
    env HOME="$SH_TMP/home" XDG_STATE_HOME="$SH_TMP/home/.local/state" \
      MUX_REX_BIN="${1-$SH_TMP/rex}" REX_DEFAULTS_BIN="$SH_TMP/defaults" sh "$SH_TMP/hook.sh"
    print -r -- "rc=$?"
  }
  calls() { spec_stub_calls "$SH_TMP" rex; }
  stamp() { cat "$SH_TMP/home/.local/state/rex/settings-applied" 2>/dev/null || print none; }
  applies() { calls | grep -c settings_apply || true; }

  It 'renders'
    When call cat "$SH_TMP/render.err"
    The output should equal ""
  End

  # The stamp key must cover the settings list AND the colours, or a new
  # palette would never reach an app that already has the stamp.
  It 'keys its stamp on the settings list, the theme and its Ghostty template'
    src() { grep -c 'rexSettings | toJson) (include ".chezmoidata/theme.yaml") (include "../custom-builds/theme/templates/ghostty.tmpl") | sha256sum' "$HOOK"; }
    When call src
    The output should equal "1"
  End

  It 'runs settings_apply on the local Mac app only, in a session it shows'
    run() { hook; calls | grep settings_apply; }
    When call run
    The output should equal "🎛️  Applied the Rex app settings.
rc=0
--autostart=false -C client:mac do -s session:a settings_apply"
  End

  It 'stamps a push that landed, and is a no-op on the next apply'
    run() { hook >/dev/null; hook; applies; stamp | grep -c -E '^[0-9a-f]{64}$'; }
    When call run
    The output should equal "rc=0
1
1"
  End

  It 'pushes again when the stamp is for other settings'
    run() {
      mkdir -p "$SH_TMP/home/.local/state/rex"
      print -r -- stale >"$SH_TMP/home/.local/state/rex/settings-applied"
      hook >/dev/null; applies
    }
    When call run
    The output should equal "1"
  End

  # The first apply on a new Mac (work laptop, 2026-11-30) ran with no app to
  # tell; run_onchange spent the hook on it and the settings never arrived.
  It 'retries on the next apply after a no-op with no server, then lands'
    run() {
      STUB_SERVER=down hook; stamp
      hook >/dev/null; applies; stamp | grep -c -E '^[0-9a-f]{64}$'
    }
    When call run
    The output should equal "rc=0
none
1
1"
  End

  It 'does not stamp a push the app refused, so the next apply retries'
    export STUB_DO=refused
    run() { hook 2>/dev/null; stamp; }
    When call run
    The output should equal "rc=0
none"
  End

  Describe 'Remote Control'
    It 'turns it on when it is off, before telling the app anything'
      export STUB_RC=0
      run() { hook >/dev/null; spec_stub_calls "$SH_TMP" defaults; }
      When call run
      The output should equal "read com.superlogical.rex rex.client.remoteControl
write com.superlogical.rex rex.client.remoteControl -bool true"
    End

    It 'turns it on when the key was never set (a fresh install)'
      export STUB_RC=
      run() { hook; spec_stub_calls "$SH_TMP" defaults | grep -c write; }
      When call run
      The output should equal "🔓  Turned on Remote Control in the Rex app.
🎛️  Applied the Rex app settings.
rc=0
1"
    End

    It 'leaves it alone when it is already on'
      export STUB_RC=1
      run() { hook >/dev/null; spec_stub_calls "$SH_TMP" defaults | grep -c write || true; }
      When call run
      The output should equal "0"
    End

    It 'never touches it when there is no app to tell'
      export STUB_SERVER=down STUB_RC=0
      run() { hook >/dev/null; spec_stub_calls "$SH_TMP" defaults | wc -l | tr -d ' '; }
      When call run
      The output should equal "0"
    End

    It 'never touches it once the stamp is current'
      export STUB_RC=0
      run() { hook >/dev/null; : >"$SH_TMP/defaults.log"; hook >/dev/null; wc -l <"$SH_TMP/defaults.log" | tr -d ' '; }
      When call run
      The output should equal "0"
    End
  End

  It 'never calls rex without --autostart=false'
    run() { hook >/dev/null; calls | grep -c -v -- '--autostart=false' || true; }
    When call run
    The output should equal "0"
  End

  It 'is a silent no-op with no server'
    export STUB_SERVER=down
    When call hook
    The output should equal "rc=0"
  End

  It 'is a silent no-op on a machine without rex'
    When call hook "$SH_TMP/no-such-rex"
    The output should equal "rc=0"
  End

  It 'is a silent no-op when no local app is connected'
    print -r -- '{"clients":[{"client_id":"client:cli","info":{"kind":"cli"},"principal":{"transport":"unix"},"connection_state":"connected"}]}' >"$SH_TMP/clients.json"
    run() { hook; calls | grep -c settings_apply || true; }
    When call run
    The output should equal "rc=0
0"
  End

  It 'says the next apply retries when the app refuses, without failing the apply'
    export STUB_DO=refused
    When call hook
    The output should equal "rc=0"
    The error should include "the next 'chezmoi apply' tries again"
  End
End
