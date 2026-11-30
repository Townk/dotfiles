# shellcheck shell=sh
# rex-agents-panel: the toggle that floats the agents panel at the right edge
# of the tab. A stub rex (MUX_REX_BIN) answers its queries and keeps the
# session.new_layer request, so the bounds it asks for can be read back.

Describe 'rex-agents-panel'
  LAUNCHER="$SHELLSPEC_PROJECT_ROOT/home/dot_config/mux/scripts/executable_rex-agents-panel"

  setup() {
    RAP_TMP="$(mktemp -d)"
    STUB="$RAP_TMP/rex"
    cat >"$STUB" <<'EOF'
#!/bin/sh
# Answers: no panel open; the focused pane is block:a, the top half of a
# window whose tiled panes are split, holding $STUB_ROWS rows.
case "$*" in
  "block ls"*) printf '{"blocks":[]}\n' ;;
  *" pwd") printf '{"pwd":"file:///"}\n' ;;
  *" process") printf '{"foreground":{"name":"%s","cwd":"%s"}}\n' "${STUB_FG:-zsh}" "${STUB_FG_CWD:-/nowhere}" ;;
  *" size") printf '{"rows":%s,"columns":100}\n' "${STUB_ROWS:-14}" ;;
  "session inspect"*)
    if [ -n "${STUB_NO_WINDOW:-}" ]; then printf '{"windows":[]}\n'; exit 0; fi
    printf '%s\n' '{"windows":[{"window_id":"w","layers":[{"kind":"tiled","layout":{"split":{
      "before":{"rect":[0,0,1,0.5],"block_id":"block:a"},
      "after":{"rect":[0,0.5,1,0.5],"block_id":"block:b"}}}}]}]}' ;;
  "api call"*) cat >"$STUB_REQ" ;;
esac
EOF
    chmod +x "$STUB"
    export MUX_REX_BIN="$STUB" STUB_REQ="$RAP_TMP/req.json" REX_SESSION=session:s REX_BLOCK=block:a
  }
  cleanup() { rm -rf "$RAP_TMP"; }
  BeforeEach setup
  AfterEach cleanup

  # A floating layer loses about three quarters of a row to Rex's inset, so
  # it is sized two rows short of the window and centred. The focused pane
  # holds 14 rows in half the window: a 28-row window, so h = (28 - 0.75) /
  # (28 + 0.5), 26 grid rows; y splits what is left, less half a row (what
  # shows sat half a row low).
  It 'floats the panel two rows short of the window, centred'
    launch() {
      sh "$LAUNCHER" >/dev/null
      jq -c '.bounds | map(. * 100000 | round / 100000)' "$STUB_REQ"
    }
    When call launch
    The output should equal "[0.55,0.00439,0.45,0.95614]"
  End

  It 'takes the whole height when it cannot tell the window rows'
    launch() {
      STUB_NO_WINDOW=1 sh "$LAUNCHER" >/dev/null
      jq -c '.bounds | map(. * 100000 | round / 100000)' "$STUB_REQ"
    }
    When call launch
    The output should equal "[0.55,0,0.45,1]"
  End

  # The panel starts new agents in the focused pane's folder. With yazi in
  # front that is the folder yazi shows (its own working directory, which
  # Rex reports), not the one the shell under it started it in.
  It 'starts in the folder yazi shows when yazi is in front'
    launch() {
      STUB_FG=yazi STUB_FG_CWD="$RAP_TMP" sh "$LAUNCHER" >/dev/null
      jq -r --arg d "$RAP_TMP" '.layout.block.options.cwd == $d' "$STUB_REQ"
    }
    When call launch
    The output should equal "true"
  End

  It "starts in the shell's folder when another program is in front"
    launch() {
      STUB_FG=nvim STUB_FG_CWD="$RAP_TMP" sh "$LAUNCHER" >/dev/null
      jq -r '.layout.block.options.cwd' "$STUB_REQ"
    }
    When call launch
    The output should equal "/"
  End
End
