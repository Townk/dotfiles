# Tests for the Claude agents panel (home/dot_local/libexec/
# executable_claude-agents-panel), the Rex side panel that lists every running
# Claude Code session.
#
# What is pinned here is the part that has no terminal and no Rex in it: how a
# line is cut to the pane, the footer hints in the dialog standard's shape
# (pick::hints: "KEY label · KEY label", keys and labels coloured apart), the
# context meter, and the bytes a key press arrives as. The panel is loaded as
# a module, so nothing here opens a tty or calls rex or claude.
#
# THEME_PYLIB_DIR points the panel at the repo copy of theme_palette.py, as
# the viewers' spec does.

PANEL="$SHELLSPEC_PROJECT_ROOT/home/dot_local/libexec/executable_claude-agents-panel"

# Run Python with the panel loaded as `panel`.
panel_py() {
  python3 -c 'import os, sys
import importlib.util
from importlib.machinery import SourceFileLoader
_loader = SourceFileLoader("panel", os.environ["PANEL"])
panel = importlib.util.module_from_spec(importlib.util.spec_from_loader("panel", _loader))
_loader.exec_module(panel)
'"$1"
}

Describe 'claude-agents-panel'
  setup() {
    export PANEL
    export THEME_PYLIB_DIR="$SHELLSPEC_PROJECT_ROOT/home/dot_local/lib"
    # No __pycache__ in the source tree: chezmoi deploys from disk.
    export PYTHONDONTWRITEBYTECODE=1
    export HOME="$SHELLSPEC_TMPBASE/panel-home"
    mkdir -p "$HOME"
    unset THEME_PALETTE_JSON XDG_CACHE_HOME XDG_CONFIG_HOME
  }
  BeforeEach setup

  It 'cuts a line to the cells it has, with an ellipsis'
    When call panel_py 'print(panel.clip("Rex font configuration import", 12)); print(panel.clip("short", 12))'
    The output should equal "Rex font co…
short"
  End

  It 'writes hints as KEY label pairs, two cells after a glyph key and one after a plain one'
    plain() {
      panel_py 'rows = [[("N", "new"), ("R", "rename")], [("\U000F0312", "details"), ("\U000F0311", "open")]]
for line in panel.hint_lines(rows, 60):
    print("".join(text for _, text in line).replace(panel.NBSP, "_"))'
    }
    When call plain
    The output should equal "N_new · R_rename
󰌒__details · 󰌑__open"
  End

  It 'colours the keys and the labels apart'
    styles() {
      panel_py 'print([style for style, _ in panel.hint_lines([[("N", "new"), ("R", "rename")]], 60)[0]])'
    }
    When call styles
    The output should equal "['key', 'hint', 'hint', 'key', 'hint']"
  End

  It 'wraps a hint line by whole items when the pane is narrower than the line'
    wrapped() {
      panel_py 'rows = [[("N", "new"), ("R", "rename"), ("X", "kill")]]
print(len(panel.hint_lines(rows, 60)), len(panel.hint_lines(rows, 16)))'
    }
    When call wrapped
    The output should equal "1 2"
  End

  It 'draws the context meter against the window it is given'
    meter() {
      panel_py 'for tokens, window in ((50_000, 200_000), (900_000, 1_000_000)):
    segs = panel.context_bar(tokens, window, 40)
    print(segs[0][0], len(segs[0][1]), len(segs[1][1]), segs[2][1].strip(), segs[3][1])'
    }
    When call meter
    The output should equal "working 4 12 25%  · 50k/200k
blocked 14 2 90%  · 900k/1M"
  End

  It 'reads a model id as a capability tier and a short label'
    tags() {
      panel_py 'for m in ("claude-fable-5-2", "claude-mythos-5-2", "claude-opus-5-5", "claude-sonnet-4-5[1m]",
          "claude-3-5-haiku-20241022", "gpt-oss-120b", ""):
    print(panel.model_tag(m))'
    }
    When call tags
    The output should equal "('top', 'fable 5.2')
('top', 'mythos 5.2')
('high', 'opus 5.5')
('mid', 'sonnet 4.5')
('light', 'haiku 3.5')
('other', 'gpt-oss-120b')
None"
  End

  It 'draws the model as a pill: a cap, the label on the tier colour, a cap'
    drawn() {
      panel_py 'segs, cells = panel.pill(("high", "opus 5.5"))
print([style for style, _ in segs], segs[1][1], cells)
print(panel.pill(None))'
    }
    When call drawn
    The output should equal "['cap-high', 'pill-high', 'cap-high'] opus 5.5 10
([], 0)"
  End

  It 'reads Ctrl+X, Tab, Enter, Escape and the arrows from the bytes a terminal sends'
    keys() { panel_py 'print(panel.split_keys("\x18\t\r\x1b[A\x1b[Bn\x1b"))'; }
    When call keys
    The output should equal "['ctrl+x', 'tab', 'enter', 'up', 'down', 'n', 'esc']"
  End

  It 'skips an escape sequence it has no use for'
    keys() { panel_py 'print(panel.split_keys("\x1b[1;5Cx"))'; }
    When call keys
    The output should equal "['x']"
  End
End
