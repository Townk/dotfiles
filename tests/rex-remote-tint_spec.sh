# The .zshrc host tint for Rex panes on a headless box: the block that paints
# the background the connecting client pushed (override.toml's `base`) when
# the pane is a Rex one, outside tmux and outside an ssh login.
#
# The block is extracted VERBATIM from the rendered dev-shell .zshrc and run
# under a pty (script(1)), since it only writes to a terminal. cat -v shows
# the escape as ^[]11;#rrggbb^G.
Describe 'zshrc Rex host tint'
  SRC="$SHELLSPEC_PROJECT_ROOT/home"

  setup() {
    RT_TMP="$(mktemp -d "$SHELLSPEC_TMPBASE/rex-tint.XXXXXX")"
    mkdir -p "$RT_TMP/dest" "$RT_TMP/cfg/theme"
    unset CHEZMOI_PROFILE
  }
  BeforeEach 'setup'

  render_for() {
    {
      printf '[data]\n'
      printf '    profile = "%s"\n' "$1"
      printf '    secretsSlot = ""\n'
      printf '    [data.pi]\n'
      printf '        [data.pi.devExtensions]\n'
      printf '            pi-cockpit = ""\n'
      printf '            pi-plannotator-bridge = ""\n'
    } > "$RT_TMP/chezmoi.toml"
    chezmoi --config "$RT_TMP/chezmoi.toml" --source "$SRC" \
      --destination "$RT_TMP/dest" execute-template < "$SRC/dot_config/zsh/dot_zshrc.tmpl"
  }

  # tint [VAR=value…] — run the dev-shell block in a Rex pane's environment
  # (plus the given overrides) on a pty; print what it wrote.
  tint() {
    {
      print -r -- "source $SRC/dot_local/lib/mux-bootstrap.zsh"
      render_for dev-shell | awk '/^# Host tint/,/^unset _rex_tint/'
    } > "$RT_TMP/case.zsh"
    if script --version >/dev/null 2>&1; then
      env -u TMUX -u SSH_CONNECTION -u SSH_CLIENT -u SSH_TTY \
        TERM_PROGRAM=rex XDG_CONFIG_HOME="$RT_TMP/cfg" "$@" \
        script -qec "zsh -f $RT_TMP/case.zsh" /dev/null
    else
      env -u TMUX -u SSH_CONNECTION -u SSH_CLIENT -u SSH_TTY \
        TERM_PROGRAM=rex XDG_CONFIG_HOME="$RT_TMP/cfg" "$@" \
        script -q /dev/null zsh -f "$RT_TMP/case.zsh"
    fi </dev/null | cat -v
  }
  pushed() {
    printf '# Pushed by ssh-prepare-connection\nbase = "#1d1f33"\n' > "$RT_TMP/cfg/theme/override.toml"
  }

  It 'paints the pushed base in a Rex pane'
    pushed
    When call tint
    The output should include '^[]11;#1d1f33^G'
  End

  It 'leaves an ssh login alone (the client tints that one)'
    pushed
    When call tint SSH_CONNECTION='10.0.0.1 1 10.0.0.2 22'
    The output should not include ']11;'
  End

  It 'leaves a tmux pane alone'
    pushed
    When call tint TMUX=/tmp/tmux-1/default,1,0
    The output should not include ']11;'
  End

  It 'does nothing without a pushed override'
    When call tint
    The output should not include ']11;'
  End

  It 'does nothing outside Rex'
    pushed
    When call tint TERM_PROGRAM=WezTerm
    The output should not include ']11;'
  End

  Parameters
    personal
    work
  End
  It "is not rendered for $1, whose panes are local"
    When call render_for "$1"
    The output should not include '_rex_tint'
  End
End
