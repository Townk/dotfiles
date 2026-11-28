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
  python3 -c 'import json, os, sys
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

  It 'reads the left and right arrows, which the model chooser moves with'
    keys() { panel_py 'print(panel.split_keys("\x1b[D\x1b[C\x1bOD\x1bOC"))'; }
    When call keys
    The output should equal "['left', 'right', 'left', 'right']"
  End

  It 'takes a background session for lost when it is not running and has no transcript'
    lost() {
      panel_py 'bg = {"kind": "background", "id": "6267c13d"}
print(panel.unwakeable(bg, False), panel.unwakeable(bg, True), panel.unwakeable(dict(bg, pid=42), False),
      panel.unwakeable({"kind": "interactive"}, False))'
    }
    When call lost
    The output should equal "True False False False"
  End

  It 'does not open a tab for a lost session, and says what to do with it'
    refused() { panel_py 'print(panel.open_agent({"lost": True, "pane": None, "kind": "background", "id": "x"}, ""))'; }
    When call refused
    The output should equal "Nothing to reopen; 󰘴 X removes it"
  End

  It 'takes the agents view for the tab of the session its title names'
    found() {
      panel_py 'panes = [{"block": "b1", "pid": 7, "args": "claude agents", "title": "Rex font configuration import"},
         {"block": "b2", "pid": 8, "args": "claude attach 0dc5c1c6", "title": ""},
         {"block": "b3", "pid": 9, "args": "claude", "title": ""}]
agent = lambda **kw: dict({"kind": "background", "pid": 1, "id": "x", "sessionId": "s", "name": "n"}, **kw)
hit = lambda a: (panel.find_pane(a, panes) or {}).get("block")
print(hit(agent(name="Rex font configuration import")), hit(agent(id="0dc5c1c6")), hit(agent(pid=9)),
      hit(agent(name="Another session")), hit(agent(kind="interactive", name="Rex font configuration import")))'
    }
    When call found
    The output should equal "b1 b2 b3 None None"
  End

  It 'holds a new tab open when its attach ends at once, so what it said can be read'
    held() {
      spec_sandbox
      spec_stub "$SANDBOX" claude 'echo "Could not wake $2"'
      spec_path_prepend "$SANDBOX"
      panel_py 'import subprocess
print(subprocess.run(["sh", "-c", panel.ATTACH, "sh", "6267c13d"], input="\n", capture_output=True, text=True).stdout)'
      spec_stub_calls "$SANDBOX" claude
    }
    When call held
    The output should equal "Could not wake 6267c13d

claude attach 6267c13d ended at once. Press Enter to close this tab. 
attach 6267c13d"
  End

  It 'moves the terminal through the mux shim, loaded from MUX_LIB, with the arguments kept whole'
    shim() {
      spec_sandbox
      export MUX_LIB=$SANDBOX
      printf '%s\n' 'mux::new_tab() { print -r -- "new_tab:" "${(@q-)@}"; }' >"$MUX_LIB/mux.zsh"
      panel_py 'print(panel.mux("mux::new_tab --name \"$1\" --cwd \"$2\" -- claude attach \"$3\"", "two words", "/a dir", "fb9b9985"))
print(panel.mux("no_such_function")[0] != 0)'
    }
    When call shim
    The output should equal "(0, \"new_tab: --name 'two words' --cwd '/a dir' -- claude attach fb9b9985\\n\")
True"
  End

  Describe 'changing the model'
    # The picker as `/model` draws it, under a conversation that talks about it.
    picker() {
      PICKER_SCREEN='
  as the hint says, s to use this session only
     2.  not a row of the picker
▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔
  Select model
  Your pick is the default for new sessions. For other models, use --model.

    1.  Default (recommended)  Opus 5.5 · Best for everyday, complex tasks
    2.  Opus 5.5               For complex work and everyday tasks
  ❯ 3.  Fable 5.2 ✔            For your toughest challenges
    4.  Sonnet 5.5             Most efficient for simpler tasks
    5.  Haiku 5.5              Fastest for quick answers
    ▸   More models

  ◐ Medium effort (default) ←/→ to adjust

  s to use this session only · Enter to save
'
      export PICKER_SCREEN
    }
    BeforeEach picker

    It 'reads the rows of the picker, the cursor and the model in use'
      rows() {
        panel_py 'for row in panel.picker_rows(os.environ["PICKER_SCREEN"]):
    print(row["name"], "|", "cursor" if row["cursor"] else "-", "|", "current" if row["current"] else "-")'
      }
      When call rows
      The output should equal "Default (recommended) | - | -
Opus 5.5 | - | -
Fable 5.2 | cursor | current
Sonnet 5.5 | - | -
Haiku 5.5 | - | -"
    End

    It 'counts the rows from the cursor to a family, never taking the Default row for one'
      steps() {
        panel_py 'rows = panel.picker_rows(os.environ["PICKER_SCREEN"])
print([panel.picker_steps(rows, w) for w in ("opus", "fable", "sonnet", "haiku", "current", "mythos")])'
      }
      When call steps
      The output should equal "[-1, 0, 1, 2, 0, None]"
    End

    It 'has no way to a row when the screen shows no cursor'
      lost() { panel_py 'print(panel.picker_steps(panel.picker_rows(os.environ["PICKER_SCREEN"].replace("❯", " ")), "opus"))'; }
      When call lost
      The output should equal "None"
    End

    It 'takes the picker for open only when the screen ends with it'
      open_or_not() {
        panel_py 'screen = os.environ["PICKER_SCREEN"]
print(panel.picker_open(screen), panel.picker_open(screen + "\n❯ \n────\n  auto mode on\n"), panel.picker_open(""))'
      }
      When call open_or_not
      The output should equal "True False False"
    End

    It 'reads what a prompt holds, to tell a command typed alone from one typed after a draft'
      prompts() {
        panel_py 'for screen in ("⏺ hi\n────\n❯ /model\n────\n  auto mode on", "❯ old turn\n⏺ hi\n❯ half a thought/model   \n────", "❯ \n────", "  Switch model?\n  ❯ 1. Yes"):
    print(repr(panel.prompt_text(screen)))'
      }
      When call prompts
      The output should equal "'/model'
'half a thought/model'
''
None"
    End

    It 'reads a model change from the transcript line /model leaves'
      switches() {
        panel_py 'row = lambda kind, content: json.dumps({"type": kind, "timestamp": "2026-11-28T10:46:05.720Z", "message": {"content": content}})
out = "<local-command-stdout>Set model to `Haiku 5.5` for this session only</local-command-stdout>"
print(panel.model_switch(row("user", out)))
print(panel.model_switch(row("user", out.replace("for this session only", "and saved as your default for new sessions")))[0])
print(panel.model_switch(row("assistant", [{"type": "text", "text": out}])), panel.model_switch(row("user", "I typed Set model to x")))
print(panel.model_tag(panel.model_switch(row("user", out))[0]))' 
      }
      When call switches
      The output should equal "('Haiku 5.5', 1795862765720.0)
Haiku 5.5
None None
('light', 'haiku 5.5')"
    End

    It 'moves the choice with H and L as with the arrows, and picks by number, not by letter'
      chosen() {
        panel_py 'p = panel.Panel.__new__(panel.Panel)
picked = []
def start():
    p.mode, p.choice, p.choose_done = "choose", 0, picked.append
start(); [p.on_key(k) for k in ("l", "L", "right", "h")]; print(p.choice, p.mode)
p.on_key("H"); p.on_key("left"); print(p.choice)
p.on_key("3"); print(picked, p.mode)
start(); p.on_key("s"); print(picked, p.mode)'
      }
      When call chosen
      The output should equal "2 choose
0
['sonnet'] list
['sonnet'] list"
    End

    It 'offers the four families, each with its number, the chosen one as a pill'
      chooser() { panel_py 'print(" ".join(f"{style}={text.strip()}" for style, text in panel.model_chooser(1) if text.strip() and not style.startswith("cap-")))'; }
      When call chooser
      The output should equal "link=Model: tier-top=1 fable pill-high=2 opus tier-mid=3 sonnet tier-light=4 haiku"
    End
  End
End
