# Tests for run_after_58-install-rex: install the Rex server on every Linux
# box with the official installer (--user), and run it again when the channel
# has a newer version than the installed Superlogical rex; after an upgrade,
# restart an idle server; keep the account lingering; never fail the apply.
#
# The template is Linux-only as a whole, so the examples run its body: the
# template with its outer `if` and `end` lines taken off, rendered here.
# curl, loginctl, systemctl and rex are stubs; curl answers the release list
# with $LATEST, and the "installer" it prints is a script that logs the
# arguments sh hands it and puts a rex of $LATEST in place.
Describe 'Rex install hook'
  HOOK="$SHELLSPEC_PROJECT_ROOT/home/.chezmoiscripts/run_after_58-install-rex.sh.tmpl"
  LATEST=1.0.1-preview.1
  OLDER=1.0.0-preview.3

  render_body() {
    RI_FIX="$SHELLSPEC_TMPBASE/ri-fix"; mkdir -p "$RI_FIX"
    sed '1d;$d' "$HOOK" >"$RI_FIX/body.sh.tmpl"
    spec_render_template "$RI_FIX/body.sh.tmpl" "$RI_FIX/install.sh"
  }
  BeforeAll 'render_body'

  # superlogical_rex <dir> <version> — a rex that answers `version` like the
  # real one, and `ls --json` per $STUB_LS: idle (default), busy or fail.
  superlogical_rex() {
    mkdir -p "$1"
    printf '%s\n' '#!/bin/sh' 'case "$*" in' \
      "  version) printf 'rex %s\\ncommit: abc\\n' ;;" \
      '  *"ls --json"*) case "${STUB_LS:-idle}" in' \
      "    idle) printf '{\\n  \"sessions\": []\\n}\\n' ;;" \
      "    busy) echo '{\"sessions\":[{\"session_id\":\"session:a\",\"label\":\"Main\"}]}' ;;" \
      '    *) exit 4 ;; esac ;;' \
      'esac' | sed "s/%s/$2/" >"$1/rex"
    chmod +x "$1/rex"
  }

  setup() {
    spec_sandbox; RI=$SANDBOX
    mkdir -p "$RI/home" "$RI/bin"
    superlogical_rex "$RI/new" "$LATEST"
    spec_stub "$RI/bin" curl \
      '[ "${STUB_CURL:-ok}" = ok ] || exit 22' \
      'case "$*" in' \
      "  *api/releases/rex/preview) [ \"\${STUB_RELEASES:-ok}\" = ok ] || exit 22; echo '{\"schemaVersion\":1,\"channel\":\"preview\",\"version\":\"$LATEST\",\"artifacts\":[]}' ;;" \
      "  *) cat <<'EOS'" \
      'printf "%s\n" "$*" >>"$HOME/installer.log"' \
      'mkdir -p "$HOME/.local/bin"' \
      'cp "$HOME/../new/rex" "$HOME/.local/bin/rex"' \
      '[ "${STUB_INSTALL:-ok}" = ok ]' \
      'EOS' \
      ';; esac'
    spec_stub "$RI/bin" loginctl \
      'case "$*" in' \
      '  "show-user "*) echo "${STUB_LINGER:-no}" ;;' \
      '  "enable-linger "*) [ "${STUB_ENABLE:-ok}" = ok ] ;;' \
      'esac'
    spec_stub "$RI/bin" systemctl \
      'case "$*" in' \
      '  *" is-active "*) [ "${STUB_ACTIVE:-yes}" = yes ] ;;' \
      'esac'
  }
  BeforeEach 'setup'

  install() { env HOME="$RI/home" USER=alice PATH="$RI/bin:/usr/bin:/bin" sh "$RI_FIX/install.sh"; }
  restarts() { grep -c 'restart rex.service' "$RI/bin/systemctl.log" 2>/dev/null || true; }

  It 'is rendered empty off Linux'
    Skip if 'renders only off Linux' [ "$(uname -s)" = Linux ]
    When call chezmoi -S "$SHELLSPEC_PROJECT_ROOT" execute-template <"$HOOK"
    The output should equal ''
  End

  It 'does nothing when ~/.local/bin/rex is the latest Superlogical Rex'
    superlogical_rex "$RI/home/.local/bin" "$LATEST"
    When call install
    The status should be success
    The output should equal ''
    The contents of file "$RI/bin/curl.log" should equal '-fsSL https://blob.superlogical.com/api/releases/rex/preview'
    The path "$RI/home/installer.log" should not be exist
  End

  It 'does nothing when the rex on PATH is the latest Superlogical Rex'
    superlogical_rex "$RI/bin" "$LATEST"
    When call install
    The status should be success
    The path "$RI/home/installer.log" should not be exist
  End

  It 'installs from the preview channel for this account, then keeps it lingering'
    STUB_LINGER=yes
    export STUB_LINGER
    When call install
    The status should be success
    The contents of file "$RI/home/installer.log" should equal '--channel preview --user'
    The contents of file "$RI/bin/loginctl.log" should equal 'show-user alice -p Linger --value'
    The path "$RI/bin/systemctl.log" should not be exist
  End

  It 'turns linger on when it is off'
    When call install
    The status should be success
    The line 2 of contents of file "$RI/bin/loginctl.log" should equal 'enable-linger alice'
    The error should equal ''
  End

  It 'names the command when linger cannot be turned on'
    STUB_ENABLE=fail
    export STUB_ENABLE
    When call install
    The status should be success
    The error should equal '⚠️  Rex: the server stops when you log out. To keep it running, run: sudo loginctl enable-linger alice'
  End

  It 'installs over a rex that is not Superlogical (Perl Rex)'
    printf '#!/bin/sh\n[ "$1" = -v ] && echo "(R)?ex 1.14.3" && exit 0\necho "No Rexfile found." >&2; exit 1\n' >"$RI/bin/rex"
    chmod +x "$RI/bin/rex"
    When call install
    The status should be success
    The contents of file "$RI/home/installer.log" should equal '--channel preview --user'
  End

  It 'warns and succeeds when the download fails'
    STUB_CURL=fail
    export STUB_CURL
    When call install
    The status should be success
    The error should include 'Rex: could not download https://pkgs.superlogical.com/rex/install.sh'
    The path "$RI/home/installer.log" should not be exist
  End

  It 'says how to finish when rex landed but the installer failed'
    STUB_INSTALL=fail
    export STUB_INSTALL
    When call install
    The status should be success
    The error should include "then run: $RI/home/.local/bin/rex server install"
  End

  It 'passes --dry-run through, and stops there'
    REX_INSTALL_DRY_RUN=1
    export REX_INSTALL_DRY_RUN
    When call install
    The status should be success
    The contents of file "$RI/home/installer.log" should equal '--channel preview --user --dry-run'
    The path "$RI/bin/loginctl.log" should not be exist
  End

  Describe 'upgrade'
    BeforeEach 'superlogical_rex "$RI/home/.local/bin" "$OLDER"'

    It 'warns and succeeds when the latest version cannot be fetched'
      STUB_RELEASES=fail
      export STUB_RELEASES
      When call install
      The status should be success
      The error should equal '⚠️  Rex: could not read the latest version from https://blob.superlogical.com/api/releases/rex/preview; the next chezmoi apply tries again.'
      The path "$RI/home/installer.log" should not be exist
    End

    It 'runs the installer again, then restarts the server when it has no sessions'
      When call install
      The status should be success
      The output should equal "🔁  Rex: restarted the idle server on $LATEST."
      The contents of file "$RI/home/installer.log" should equal '--channel preview --user'
      The result of function restarts should equal 1
    End

    It 'upgrades an older Superlogical rex on PATH too'
      rm "$RI/home/.local/bin/rex"
      superlogical_rex "$RI/bin" "$OLDER"
      When call install
      The status should be success
      The output should include 'restarted the idle server'
      The contents of file "$RI/home/installer.log" should equal '--channel preview --user'
    End

    It 'leaves a server with sessions running, and says how to restart it'
      STUB_LS=busy
      export STUB_LS
      When call install
      The status should be success
      The output should equal "ℹ️  Rex: $LATEST is installed; the running server keeps the old version. Restart it when convenient, which ends the programs in its sessions: systemctl --user restart rex.service"
      The result of function restarts should equal 0
    End

    It 'does not restart when the sessions cannot be listed'
      STUB_LS=fail
      export STUB_LS
      When call install
      The status should be success
      The output should include 'Restart it when convenient'
      The result of function restarts should equal 0
    End

    It 'restarts nothing when rex.service is not running'
      STUB_ACTIVE=no
      export STUB_ACTIVE
      When call install
      The status should be success
      The output should equal ''
      The result of function restarts should equal 0
    End
  End
End
