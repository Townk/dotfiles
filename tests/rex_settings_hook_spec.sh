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
    # settings_apply: STUB_DO=ok succeeds, anything else is refused with an
    # error of Rex's shape. A window opened (client.window.new, or `new Main`
    # making the first session) shows by swapping in clients.after.json; with
    # STUB_WIN=refused the app refuses the window the way a windowless one does.
    # STUB_SETTLE=N: the first N settings_apply calls get "no window", as a
    # just-opened window does on a real app before it settles.
    spec_fake_rex "$SH_TMP" \
      '*settings_apply*) n=$(cat "$STUB_DIR/settle" 2>/dev/null || echo "${STUB_SETTLE:-0}"); if [ "$n" -gt 0 ]; then echo $((n - 1)) >"$STUB_DIR/settle"; echo "Error: settings_apply ran, but client action 1 of 17, client.theme.import, failed: Rex has no window to act in." >&2; exit 1; fi; [ "${STUB_DO:-ok}" = ok ] || { echo "Error: refused (test)" >&2; exit 1; } ;;' \
      '*client.window.new*) [ "${STUB_WIN:-ok}" = ok ] || { echo "Error: Rex has no window to act in." >&2; exit 1; }; [ ! -f "$STUB_DIR/clients.after.json" ] || cp "$STUB_DIR/clients.after.json" "$STUB_DIR/clients.json" ;;' \
      '*" new Main "*) [ ! -f "$STUB_DIR/clients.after.json" ] || cp "$STUB_DIR/clients.after.json" "$STUB_DIR/clients.json" ;;'
    # `defaults` keeps one file per key (pref.<key>), as the real one keeps
    # the domain: `write` stores (a bool as 1/0), `read` answers it or exits 1
    # for an absent key. Remote Control falls back to $STUB_RC — on by
    # default; the Remote Control examples say otherwise.
    spec_stub "$SH_TMP" defaults \
      'case "$1" in' \
      '  read) f="$STUB_DIR/pref.$3"; if [ -f "$f" ]; then cat "$f"; elif [ "$3" = rex.client.remoteControl ] && [ -n "${STUB_RC:-}" ]; then echo "$STUB_RC"; else exit 1; fi ;;' \
      '  write) v="$5"; case "$4:$5" in -bool:true) v=1 ;; -bool:false) v=0 ;; esac; printf "%s\n" "$v" >"$STUB_DIR/pref.$3" ;;' \
      'esac'
    STUB_RC=1
    export STUB_RC
    # `open -g <app>` brings the app up by swapping in clients.launched.json
    # (when an example provides one); exits 1 with STUB_OPEN=fail.
    spec_stub "$SH_TMP" open \
      '[ "${STUB_OPEN:-ok}" = ok ] || exit 1' \
      '[ ! -f "$STUB_DIR/clients.launched.json" ] || cp "$STUB_DIR/clients.launched.json" "$STUB_DIR/clients.json"'
    # No Rex.app unless an example installs one (SH_APP).
    SH_APP=
  }
  BeforeEach 'setup'

  hook() {
    env HOME="$SH_TMP/home" XDG_STATE_HOME="$SH_TMP/home/.local/state" \
      MUX_REX_BIN="${1-$SH_TMP/rex}" REX_DEFAULTS_BIN="$SH_TMP/defaults" \
      REX_WINDOW_WAIT_STEPS=3 REX_WINDOW_WAIT_STEP=0 REX_APPLY_RETRIES=2 REX_APPLY_STEP=0 \
      REX_APP_PATH="$SH_APP" REX_OPEN_BIN="$SH_TMP/open" REX_LAUNCH_WAIT_STEPS=3 REX_LAUNCH_WAIT_STEP=0 \
      sh "$SH_TMP/hook.sh"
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

  # rexPrefs: what no action can set (tabs along the bottom edge), written
  # into the app's defaults on every apply where Rex.app is installed.
  prefs_match() {
    print -r -- horizontal >"$SH_TMP/pref.Workspace.tabStyle"
    print -r -- bottom >"$SH_TMP/pref.Workspace.tabBarEdge"
    print -r -- off >"$SH_TMP/pref.Workspace.tabIconTintMode"
  }
  pref() { cat "$SH_TMP/pref.$1" 2>/dev/null || print absent; }
  pref_writes() { spec_stub_calls "$SH_TMP" defaults | grep -c '^write com.superlogical.rex Workspace\.' || true; }

  Describe 'Rex preferences no action can set'
    It 'writes each one that differs, and says it shows when Rex starts'
      SH_APP="$SH_TMP/Rex.app"; mkdir -p "$SH_APP"
      print -r -- top >"$SH_TMP/pref.Workspace.tabBarEdge"
      run() { hook | grep '📝'; pref Workspace.tabStyle; pref Workspace.tabBarEdge; pref Workspace.tabIconTintMode; }
      When call run
      The output should equal "📝  Set Rex's Workspace.tabStyle to horizontal (Rex reads it when it starts).
📝  Set Rex's Workspace.tabBarEdge to bottom (Rex reads it when it starts).
📝  Set Rex's Workspace.tabIconTintMode to off (Rex reads it when it starts).
horizontal
bottom
off"
    End

    It 'leaves the ones that already match alone'
      SH_APP="$SH_TMP/Rex.app"; mkdir -p "$SH_APP"; prefs_match
      run() { hook >/dev/null; pref_writes; }
      When call run
      The output should equal "0"
    End

    # A running Rex that quits may write back what it holds in memory (the
    # mini, 2026-11-30: tabs on top after a probe); the next apply fixes it
    # even though the settings stamp is current.
    It 'puts one right on the next apply even when the settings stamp is current'
      SH_APP="$SH_TMP/Rex.app"; mkdir -p "$SH_APP"; prefs_match
      mkdir -p "$SH_TMP/home/.local/state/rex"
      sed -n 's/^want="\(.*\)"$/\1/p' "$SH_TMP/hook.sh" >"$SH_TMP/home/.local/state/rex/settings-applied"
      print -r -- top >"$SH_TMP/pref.Workspace.tabBarEdge"
      run() { hook | grep -c '📝'; pref Workspace.tabBarEdge; calls | grep -c settings_apply || true; }
      When call run
      The output should equal "1
bottom
0"
    End

    It 'never touches them where Rex.app is not installed'
      run() { hook >/dev/null; pref_writes; pref Workspace.tabBarEdge; }
      When call run
      The output should equal "0
absent"
    End

  End

  # The work laptop, 2026-11-30, third try: closing Rex's last window had
  # quit it, and the apply could only report "no server". On a fresh Mac the
  # apply is the one chance to set Rex up, so it starts the app itself.
  Describe 'Rex installed but not running'
    installed() {
      SH_APP="$SH_TMP/Rex.app"; mkdir -p "$SH_APP"; prefs_match
      # Before the launch only a CLI client is there; after it, the app.
      print -r -- '{"clients":[{"client_id":"client:cli","info":{"kind":"cli","platform":"macos"},"principal":{"transport":"unix"},"connection_state":"connected"}]}' >"$SH_TMP/clients.json"
      print -r -- "$SH_CLIENTS" >"$SH_TMP/clients.launched.json"
    }
    opens() { spec_stub_calls "$SH_TMP" open; }

    # A fresh Mac: the prefs are unset too, and are written BEFORE the
    # launch, so the first launch reads them.
    It 'writes the prefs, launches the app in the background, waits for it, and pushes'
      installed; rm -f "$SH_TMP"/pref.Workspace.*
      run() { hook; opens; calls | grep settings_apply; stamp | grep -c -E '^[0-9a-f]{64}$'; }
      When call run
      The output should equal "📝  Set Rex's Workspace.tabStyle to horizontal (Rex reads it when it starts).
📝  Set Rex's Workspace.tabBarEdge to bottom (Rex reads it when it starts).
📝  Set Rex's Workspace.tabIconTintMode to off (Rex reads it when it starts).
🚀  Launched Rex to apply its settings.
🎛️  Applied the Rex app settings.
rc=0
-g $SH_TMP/Rex.app
--autostart=false -C client:mac do -s session:a settings_apply
1"
    End

    It 'turns Remote Control on before the launch'
      installed
      export STUB_RC=
      When call hook
      The line 1 of output should equal "🔓  Turned on Remote Control in the Rex app."
      The line 2 of output should equal "🚀  Launched Rex to apply its settings."
      The line 3 of output should equal "🎛️  Applied the Rex app settings."
    End

    It 'never launches an app that is already running'
      SH_APP="$SH_TMP/Rex.app"; mkdir -p "$SH_APP"
      run() { hook >/dev/null; opens | wc -l | tr -d ' '; }
      When call run
      The output should equal "0"
    End

    It 'never launches once the stamp is current'
      installed
      mkdir -p "$SH_TMP/home/.local/state/rex"
      sed -n 's/^want="\(.*\)"$/\1/p' "$SH_TMP/hook.sh" >"$SH_TMP/home/.local/state/rex/settings-applied"
      run() { hook >/dev/null; opens | wc -l | tr -d ' '; }
      When call run
      The output should equal "0"
    End

    It 'launches nothing where Rex.app is not installed, and says the app is not running'
      print -r -- '{"clients":[]}' >"$SH_TMP/clients.json"
      run() { hook; opens | wc -l | tr -d ' '; }
      When call run
      The output should equal "rc=0
0"
      The error should include "the Rex app is not running"
    End

    It 'gives up when the launched app never connects, without a stamp'
      installed; rm -f "$SH_TMP/clients.launched.json"
      run() { hook; stamp; }
      When call run
      The output should equal "🚀  Launched Rex to apply its settings.
rc=0
none"
      The error should include "the Rex app is not running"
    End
  End

  # The work laptop, 2026-11-30: Rex.app launched with its first-run wizard
  # skipped is connected but has NO WINDOW, and the server no session. Every
  # client action fails there ("Rex has no window to act in").
  Describe 'an app with no window open'
    fresh() {
      print -r -- '{"clients":[{"client_id":"client:fresh","info":{"kind":"app","platform":"macos"},"principal":{"transport":"unix"},"connection_state":"connected","session_ids":[]}]}' >"$SH_TMP/clients.json"
      print -r -- '{"clients":[{"client_id":"client:fresh","info":{"kind":"app","platform":"macos"},"principal":{"transport":"unix"},"connection_state":"connected","session_ids":["session:new"]}]}' >"$SH_TMP/clients.after.json"
    }
    no_sessions() { print -r -- '{"sessions":[]}' >"$SH_TMP/sessions.json"; }

    It 'opens a window, then applies the settings in the session it shows'
      fresh
      run() { hook; calls | grep -E 'window.new|new Main|settings_apply'; stamp | grep -c -E '^[0-9a-f]{64}$'; }
      When call run
      The output should equal "🪟  Opened a Rex window to apply the settings in.
🎛️  Applied the Rex app settings.
rc=0
--autostart=false -C client:fresh do client.window.new
--autostart=false -C client:fresh do -s session:new settings_apply
1"
    End

    It 'makes the first session when the app refuses a window and the server has none'
      fresh; no_sessions
      export STUB_WIN=refused
      run() { hook; calls | grep -E 'new Main|settings_apply'; }
      When call run
      The output should equal "🪟  Made Rex's first session (Main) to apply the settings in.
🎛️  Applied the Rex app settings.
rc=0
--autostart=false new Main
--autostart=false -C client:fresh do -s session:new settings_apply"
    End

    It 'never adds a session when the server already has one, and says why'
      fresh
      export STUB_WIN=refused
      run() { hook; calls | grep -c -E ' new Main|settings_apply' || true; stamp; }
      When call run
      The output should equal "rc=0
0
none"
      The error should include "Could not open a Rex window"
      The error should include "Rex has no window to act in."
    End

    # The work laptop, 2026-11-30, second try: the window opened and the app
    # listed its session, but the push right after still got "no window".
    It 'retries the push while the window it just opened settles'
      fresh
      export STUB_SETTLE=3
      run() { hook; applies; stamp | grep -c -E '^[0-9a-f]{64}$'; }
      When call run
      The output should equal "🪟  Opened a Rex window to apply the settings in.
🎛️  Applied the Rex app settings.
rc=0
4
1"
    End

    # Each round tries every route: the shown session, then none (no server
    # sessions here, which keeps the example inside its time budget).
    It 'stops retrying after its limit, quoting Rex, without a stamp'
      fresh; no_sessions
      export STUB_SETTLE=99
      run() { hook 2>/dev/null; applies; stamp; }
      When call run
      The output should equal "🪟  Opened a Rex window to apply the settings in.
rc=0
4
none"
    End

    It 'gives up when the app never shows the window, and the next apply retries'
      fresh; rm -f "$SH_TMP/clients.after.json"
      run() { hook; stamp; }
      When call run
      The output should equal "rc=0
none"
      The error should include "did not open a window"
    End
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
      STUB_SERVER=down hook 2>/dev/null; stamp
      hook >/dev/null; applies; stamp | grep -c -E '^[0-9a-f]{64}$'
    }
    When call run
    The output should equal "rc=0
none
1
1"
  End

  It 'never retries a "no window" refusal from an app that already had one'
    export STUB_SETTLE=99
    run() { hook 2>/dev/null; applies; }
    When call run
    The output should equal "rc=0
3"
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
      run() { hook >/dev/null 2>&1; spec_stub_calls "$SH_TMP" defaults | wc -l | tr -d ' '; }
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

  It 'says why and does nothing with no server'
    export STUB_SERVER=down
    When call hook
    The output should equal "rc=0"
    The error should include "could not reach the Rex server"
  End

  It 'is a silent no-op on a machine without rex'
    When call hook "$SH_TMP/no-such-rex"
    The output should equal "rc=0"
  End

  It 'says why and does nothing when no local app is connected'
    print -r -- '{"clients":[{"client_id":"client:cli","info":{"kind":"cli"},"principal":{"transport":"unix"},"connection_state":"connected"}]}' >"$SH_TMP/clients.json"
    run() { hook; calls | grep -c settings_apply || true; }
    When call run
    The output should equal "rc=0
0"
    The error should include "the Rex app is not running"
  End

  It 'says the next apply retries when the app refuses, without failing the apply'
    export STUB_DO=refused
    When call hook
    The output should equal "rc=0"
    The error should include "the next 'chezmoi apply' tries again"
    The error should include "(refused (test))"
  End
End
