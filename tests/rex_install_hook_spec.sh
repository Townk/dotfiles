# Tests for run_after_58-install-rex: install the Rex server on every Linux
# box with the official installer (--user), unless a Superlogical rex is
# already there; keep the account lingering; never fail the apply.
#
# The template is Linux-only as a whole, so the examples run its body: the
# template with its outer `if` and `end` lines taken off, rendered here.
# curl, loginctl and rex are stubs; the "installer" curl prints is a script
# that logs the arguments sh hands it.
Describe 'Rex install hook'
  HOOK="$SHELLSPEC_PROJECT_ROOT/home/.chezmoiscripts/run_after_58-install-rex.sh.tmpl"

  render_body() {
    RI_FIX="$SHELLSPEC_TMPBASE/ri-fix"; mkdir -p "$RI_FIX"
    sed '1d;$d' "$HOOK" >"$RI_FIX/body.sh.tmpl"
    spec_render_template "$RI_FIX/body.sh.tmpl" "$RI_FIX/install.sh"
  }
  BeforeAll 'render_body'

  setup() {
    spec_sandbox; RI=$SANDBOX
    mkdir -p "$RI/home" "$RI/bin"
    # The installer: logs its argv and, like the real one, puts rex in place.
    spec_stub "$RI/bin" curl \
      '[ "${STUB_CURL:-ok}" = ok ] || exit 22' \
      "cat <<'EOS'" \
      'printf "%s\n" "$*" >>"$HOME/installer.log"' \
      'mkdir -p "$HOME/.local/bin"' \
      'printf "#!/bin/sh\necho rex 0.1.0-preview.26\n" >"$HOME/.local/bin/rex"' \
      'chmod +x "$HOME/.local/bin/rex"' \
      '[ "${STUB_INSTALL:-ok}" = ok ]' \
      'EOS'
    spec_stub "$RI/bin" loginctl \
      'case "$*" in' \
      '  "show-user "*) echo "${STUB_LINGER:-no}" ;;' \
      '  "enable-linger "*) [ "${STUB_ENABLE:-ok}" = ok ] ;;' \
      'esac'
  }
  BeforeEach 'setup'

  install() { env HOME="$RI/home" USER=alice PATH="$RI/bin:/usr/bin:/bin" sh "$RI_FIX/install.sh"; }
  superlogical_rex() {
    mkdir -p "$1"
    printf '#!/bin/sh\necho rex 0.1.0-preview.26\n' >"$1/rex"; chmod +x "$1/rex"
  }

  It 'is rendered empty off Linux'
    Skip if 'renders only off Linux' [ "$(uname -s)" = Linux ]
    When call chezmoi -S "$SHELLSPEC_PROJECT_ROOT" execute-template <"$HOOK"
    The output should equal ''
  End

  It 'does nothing when ~/.local/bin/rex is Superlogical Rex'
    superlogical_rex "$RI/home/.local/bin"
    When call install
    The status should be success
    The output should equal ''
    The path "$RI/home/installer.log" should not be exist
  End

  It 'does nothing when the rex on PATH is Superlogical Rex'
    superlogical_rex "$RI/bin"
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
End
