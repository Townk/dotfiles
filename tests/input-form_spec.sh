# Tests for input::form — native binary shim.
# The shell no longer runs a per-field loop; it delegates to ai-playbook
# --type form --spec FILE. These tests verify the shim wiring via the aii stub.
Describe 'input::form'
  # Stubs an example makes executable run from pooled inodes (spec_helper.sh):
  # their first exec is paid here, once, not inside the first examples.
  Include tests/exec_warm_helper.sh
  BeforeAll 'spec_exec_pool_warm 1'
  Include home/dot_local/lib/input-common.zsh

  US=$(printf '\037'); RS=$(printf '\036')

  setup() {
    TEST_TMP="$(mktemp -d)"
    aii="$TEST_TMP/ai-playbook"
    { echo '#!/usr/bin/env zsh'
      echo 'print -r -- "$@" >> "'"$TEST_TMP"'/aii.args"'
      echo 'printf "%s" "${AII_OUT:-}"'
      echo 'exit ${AII_RC:-0}'
    } > "$aii"; chmod +x "$aii"; export AI_PLAYBOOK_INPUT_BIN="$aii"
  }
  cleanup() { rm -rf "$TEST_TMP"; unset AI_PLAYBOOK_INPUT_BIN AII_OUT AII_RC; }
  BeforeEach 'setup'
  AfterEach 'cleanup'

  It 'collects answers from a 2-field spec into US/RS output'
    export AII_OUT="name${US}Ada${RS}email${US}yes"
    printf 'name%sline%sName%s%semail%sconfirm%sSubscribe%syes' \
      "$US" "$US" "$US" "$RS" "$US" "$US" "$US" > "$TEST_TMP/spec"
    When call show_separators input::form --title "Sign up" --spec "$TEST_TMP/spec"
    The contents of file "$TEST_TMP/aii.args" should include "--type form"
    The contents of file "$TEST_TMP/aii.args" should include "--spec"
    The output should equal "name<US>Ada<RS>email<US>yes"
    The status should be success
  End

  It 'continues past a confirm "no" (exit 1) and records both fields'
    export AII_OUT="ok${US}no${RS}note${US}after"
    printf 'ok%sconfirm%sProceed%s%snote%sline%sNote' \
      "$US" "$US" "$US" "$RS" "$US" "$US" > "$TEST_TMP/spec"
    When call show_separators input::form --spec "$TEST_TMP/spec"
    The contents of file "$TEST_TMP/aii.args" should include "--type form"
    The output should equal "ok<US>no<RS>note<US>after"
    The status should be success
  End

  It 'aborts the whole form (130) when the binary exits non-zero'
    export AII_RC=130
    printf 'a%sline%sA%s%sb%sline%sB' "$US" "$US" "$US" "$RS" "$US" "$US" > "$TEST_TMP/spec"
    When call show_separators input::form --spec "$TEST_TMP/spec"
    The status should eq 130
  End

  It 'passes --title to the binary'
    export AII_OUT="solo${US}val"
    printf 'a%sline%sA%s%sb%sline%sB' "$US" "$US" "$US" "$RS" "$US" "$US" > "$TEST_TMP/spec"
    When call show_separators input::form --title "My Form" --spec "$TEST_TMP/spec"
    The contents of file "$TEST_TMP/aii.args" should include "--title My Form"
    The output should equal "solo<US>val"
    The status should be success
  End
End

# input::form --json: the spec is a JSON array (troupe's `form` command), the
# only form protocol that can pre-fill a line field. troupe alone speaks it.
Describe 'input::form --json'
  Include tests/exec_warm_helper.sh
  BeforeAll 'spec_exec_pool_warm 2'
  Include home/dot_local/lib/input-common.zsh

  setup() {
    TEST_TMP="$(mktemp -d)"
    for name in troupe ai-playbook; do
      { echo '#!/usr/bin/env zsh'
        echo 'print -r -- "$@" >> "'"$TEST_TMP"'/bin.args"'
        echo 'printf "%s" "${BIN_OUT:-}"'
        echo 'exit ${BIN_RC:-0}'
      } > "$TEST_TMP/$name"; chmod +x "$TEST_TMP/$name"
    done
    export AI_PLAYBOOK_INPUT_BIN="$TEST_TMP/troupe"
    print -r -- '[{"type":"line","key":"cwd","prompt":"Folder","value":"~"}]' > "$TEST_TMP/spec.json"
  }
  cleanup() { rm -rf "$TEST_TMP"; unset AI_PLAYBOOK_INPUT_BIN BIN_OUT BIN_RC; }
  BeforeEach 'setup'
  AfterEach 'cleanup'

  It 'runs troupe form --json on the spec and prints its JSON answer'
    export BIN_OUT='{"cwd":"~/p"}'
    When call input::form --json --title "New agent" --spec "$TEST_TMP/spec.json"
    The output should equal '{"cwd":"~/p"}'
    The contents of file "$TEST_TMP/bin.args" should start with "form --spec $TEST_TMP/spec.json --json --title New agent"
    The status should be success
  End

  It 'measures through troupe form, never reading stdin'
    export BIN_OUT=11
    When call input::form --measure --width 64 --json --spec "$TEST_TMP/spec.json"
    The output should equal 11
    The contents of file "$TEST_TMP/bin.args" should start with "form --spec $TEST_TMP/spec.json"
    The contents of file "$TEST_TMP/bin.args" should include "--measure --width 64"
    The contents of file "$TEST_TMP/bin.args" should not include "--json"
    The status should be success
  End

  # A draft file keeps the values as they are typed until a submit (troupe
  # form --draft): the answer path passes it on; the measure has no use for it.
  It 'passes --draft to troupe form, but not to the measure'
    export BIN_OUT=11
    draft() {
      input::form --json --draft "$TEST_TMP/d.json" --spec "$TEST_TMP/spec.json" >/dev/null
      input::form --measure --width 64 --json --draft "$TEST_TMP/d.json" --spec "$TEST_TMP/spec.json" >/dev/null
      grep -c -- "--draft $TEST_TMP/d.json" "$TEST_TMP/bin.args"
      grep -c -- "--spec $TEST_TMP/spec.json" "$TEST_TMP/bin.args"
    }
    When call draft
    The output should equal "1
2"
  End

  It 'passes a cancel (130) back'
    export BIN_RC=130
    When call input::form --json --spec "$TEST_TMP/spec.json"
    The output should equal ""
    The status should equal 130
  End

  It 'refuses with 2 when the widget binary is not troupe'
    export AI_PLAYBOOK_INPUT_BIN="$TEST_TMP/ai-playbook"
    When call input::form --json --spec "$TEST_TMP/spec.json"
    The error should include "troupe"
    The status should equal 2
    The file "$TEST_TMP/bin.args" should not be exist
  End
End
