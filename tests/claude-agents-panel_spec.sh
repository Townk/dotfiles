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
FIX="$SHELLSPEC_PROJECT_ROOT/tests/fixtures/cursor-agents"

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
    export PANEL FIX
    export THEME_PYLIB_DIR="$SHELLSPEC_PROJECT_ROOT/home/dot_local/lib"
    # No __pycache__ in the source tree: chezmoi deploys from disk.
    export PYTHONDONTWRITEBYTECODE=1
    export HOME="$SHELLSPEC_TMPBASE/panel-home"
    mkdir -p "$HOME"
    unset THEME_PALETTE_JSON XDG_CACHE_HOME XDG_CONFIG_HOME
    # Never the real Cursor CLI: an example that wants one stubs it here.
    export CURSOR_BIN="$SHELLSPEC_TMPBASE/no-cursor-agent"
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

  # A tab runs claude under claude-bg-session (a zsh script, or the panel's
  # `sh -c` hold line around it), so Rex's foreground process is that wrapper
  # and claude is a child or grandchild. One ps snapshot gives the whole tree.
  TREE_HARNESS='blocks = {"b1": 100, "b2": 200, "b3": 300, "b4": 400}
ps = """  100     1 zsh /Users/u/.local/libexec/claude-bg-session -n mb-validate
  101   100 /Users/u/.local/bin/claude attach abc12345
  102   100 zsh /Users/u/.local/libexec/claude-bg-session -n mb-validate
  200     1 sh -c start=$(date +%s); ~/.local/libexec/claude-bg-session --attach "$1"; echo sh 82f552f0
  201   200 zsh /Users/u/.local/libexec/claude-bg-session --attach 82f552f0
  202   201 /Users/u/.local/bin/claude attach 82f552f0
  300     1 -zsh
  301   300 nvim notes.md
  400     1 zsh /Users/u/.local/libexec/claude-bg-session -n other
  401   400 /Users/u/.local/bin/claude agents
"""
calls = []
def run_json(argv, timeout=8):
    if argv[:2] == ["rex", "ls"]:
        return {"sessions": [{"session_id": "S", "label": "main"}]}
    if argv[:3] == ["rex", "session", "inspect"]:
        return {"windows": [{"window_id": "w" + b, "layers": [{"blocks": [
            {"block_id": b, "flavor": "com.superlogical.terminal"}]}]} for b in sorted(blocks)]}
    if argv[-1] == "process":
        return {"foreground": {"pid": blocks[argv[-2]], "name": "zsh"}}
    if argv[-1] == "title":
        return {"title": "Agents view session"}
    return None
def run(argv, **kw):
    calls.append(argv[0])
    return (0, ps) if argv[0] == "ps" else (1, "")
panel.run_json, panel.run = run_json, run
panes = panel.rex_map()
agent = lambda **kw: dict({"kind": "background", "pid": 1, "id": "x", "sessionId": "s", "name": "n"}, **kw)
hit = lambda a: (panel.find_pane(a, panes) or {}).get("block")
'

  It 'finds the tab of a session attached under a claude-bg-session child or the hold line'
    tree() {
      panel_py "$TREE_HARNESS"'print(hit(agent(id="abc12345")), hit(agent(id="82f552f0")), hit(agent(id="nope")), calls.count("ps"))'
    }
    When call tree
    The output should equal "b1 b2 None 1"
  End

  It 'finds the tab whose descendant is the session pid, and none for an unrelated foreground'
    bypid() {
      panel_py "$TREE_HARNESS"'print(hit(agent(pid=202)), hit(agent(pid=101)), hit(agent(pid=999)), hit(agent(name="mb-validate", kind="interactive")))'
    }
    When call bypid
    The output should equal "b2 b1 None None"
  End

  It 'reads the title of a tab whose tree runs claude agents, and only that tab'
    titled() {
      panel_py "$TREE_HARNESS"'print([p["title"] for p in panes], hit(agent(name="Agents view session")))'
    }
    When call titled
    The output should equal "['', '', '', 'Agents view session'] b4"
  End

  It 'attaches a running session through claude-bg-session --attach, holding the tab when it ends at once'
    held() {
      mkdir -p "$HOME/.local/libexec"
      printf '%s\n' '#!/bin/sh' 'echo "Could not wake $1 $2"' >"$HOME/.local/libexec/claude-bg-session"
      chmod +x "$HOME/.local/libexec/claude-bg-session"
      panel_py 'import subprocess
print(subprocess.run(["sh", "-c", panel.ATTACH, "sh", "6267c13d"], input="\n", capture_output=True, text=True).stdout)'
    }
    When call held
    The output should equal "Could not wake --attach 6267c13d

claude-bg-session --attach 6267c13d ended at once. Press Enter to close this tab. "
  End

  It 'opens a running session with no tab in a new tab, through claude-bg-session --attach'
    opened() {
      spec_sandbox
      export MUX_LIB=$SANDBOX CALLS=$SANDBOX/calls
      printf '%s\n' 'mux::new_tab() { print -r -- "$@" >>"$CALLS"; }' >"$MUX_LIB/mux.zsh"
      panel_py 'row = {"key": "k1", "id": "6267c13d", "pid": 42, "kind": "background", "name": "idle one",
       "cwd": "/w/c", "pane": None, "lost": False, "provider": "claude"}
print(panel.open_refusal(row), panel.open_agent(row, "S1"))
words = open(os.environ["CALLS"]).read().rstrip("\n").split(" -- ")
print(words[0])
print(words[1] == "sh -c " + panel.ATTACH + " sh 6267c13d", "claude-bg-session --attach" in panel.ATTACH)'
    }
    When call opened
    The output should equal "None None
--interactive --session S1 --name idle one --cwd /w/c
True True"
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

  # A panel with no tty and no Rex: ask_float, and the actions an answer
  # leads to, replaced by recorders. $HOME is compared normalised: a
  # TMPDIR that ends in a slash gives it a double one. A dialog runs off the key loop, so each
  # example waits for the panel's worker threads before it reads anything.
  PANEL_HARNESS='import threading
p = panel.Panel.__new__(panel.Panel)
p.mode, p.start_cwd, p.message, p.message_until = "list", os.environ["HOME"], "", 0
p.dirty, p.lock, p.expanded = threading.Event(), threading.Lock(), set()
agent = {"key": "k1", "id": "fb9b9985", "pid": 42, "kind": "background", "name": "old name",
         "group": "idle", "pane": None, "lost": False, "provider": "claude"}
p.agents, p.selected_key = [agent], "k1"
asked, did = [], []
def answer(code, out):
    def fake(snippet, *args):
        asked.append((snippet, args, p.mode))
        return code, out
    panel.ask_float = fake
panel.rename_agent = lambda a, text: did.append(("rename", a["id"], text)) or "renamed"
panel.kill_agent = lambda a: did.append(("kill", a["id"])) or "killed"
p.my_session = "session:me"
panel.new_detached = lambda wanted, session: did.append(("new", wanted, session))
def settle():
    for t in threading.enumerate():
        if t is not threading.current_thread():
            t.join(5)
'

  # The folder the panel was opened for (where N starts a new agent) sits
  # under the title's rule, darker than the hints but lighter than the rule,
  # home as ~.
  It 'shows the folder it was opened for under the title rule, between its colour and the hints'
    drawn() {
      panel_py 'import io, re, threading
panel.HOME = "/Users/x"
os.get_terminal_size = lambda *a: os.terminal_size((60, 20))
p = panel.Panel.__new__(panel.Panel)
p.start_cwd, p.mode, p.message, p.message_until, p.scroll = "/Users/x/Projects/app", "list", "", 0, 0
p.lock, p.agents, p.loaded, p.selected_key, p.expanded = threading.Lock(), [], True, None, set()
buf, sys.stdout = io.StringIO(), io.StringIO()
p.draw()
raw = sys.stdout.getvalue()
text = re.sub(r"\x1b\[[0-9;?]*[A-Za-z]", "\n", sys.stdout.getvalue())
sys.stdout = sys.__stdout__
lines = [t.strip() for t in text.split("\n") if t.strip()]
drawn = "38;2;" + panel.rgb(panel.THEME["folder"]) + "m ~/Projects/app"
T = panel.THEME
print(lines[0], "|", lines[2][:3], "|", lines[3], "|", drawn in raw, T["rule"] < T["folder"] < T["hint"])'
    }
    When call drawn
    The output should equal "▓▓▓ Agents | ━━━ | ~/Projects/app | True True"
  End

  Describe 'asking through troupe dialogs'
    It 'offers a new agent the start folder, claude or cursor, the five model choices and an empty prompt'
      form() {
        # panel.HOME, not HOME=: a mise shim starting python3 under a fake
        # HOME warns on stderr where it cannot write its cache.
        panel_py 'panel.HOME = "/Users/x"
fields = panel.new_agent_form("/Users/x/p")
print([(f["type"], f["key"]) for f in fields])
print(fields[0]["value"], fields[1]["options"], fields[2]["options"], fields[3]["height"])'
      }
      When call form
      The output should equal "[('line', 'cwd'), ('choose', 'provider'), ('choose', 'model'), ('text', 'prompt')]
~/p ['claude', 'cursor'] ['default', 'fable', 'opus', 'sonnet', 'haiku'] 6"
    End

    It 'reads the form answer: ~ expanded, claude by default, default as no model, the prompt kept whole'
      parsed() {
        panel_py 'got, error = panel.parse_new_agent(json.dumps({"cwd": "~", "model": "default", "prompt": "a \"b\"\nc"}))
print(got["cwd"] == os.path.abspath(os.environ["HOME"]), got["provider"], got["model"], repr(got["prompt"]), error)
print(panel.new_agent_argv(got["prompt"], got["model"]))
print(panel.parse_new_agent(json.dumps({"cwd": "~", "provider": "cursor"}))[0]["provider"])'
      }
      When call parsed
      The output should equal "True claude None 'a \"b\"\\nc' None
['claude', '--bg', '--', 'a \"b\"\\nc']
cursor"
    End

    It 'refuses a folder that does not exist'
      When call panel_py 'print(panel.parse_new_agent(json.dumps({"cwd": "/nonexistent", "model": "opus", "prompt": ""})))'
      The output should equal "(None, 'No such folder: /nonexistent')"
    End

    It 'starts an idle agent when the prompt is blank, on the model asked for'
      When call panel_py 'print(panel.new_agent_argv("   ", "opus"))'
      The output should equal "['claude', '--bg', '--model', 'opus']"
    End

    It 'ends the options before the prompt, so one that starts with a dash stays a prompt'
      When call panel_py 'print(panel.new_agent_argv("-v is broken", "opus"))'
      The output should equal "['claude', '--bg', '--model', 'opus', '--', '-v is broken']"
    End

    It 'asks for a new agent through a form float, and starts nothing on cancel'
      cancelled() {
        panel_py "$PANEL_HARNESS"'answer(130, "")
p.on_key("n"); settle()
snippet, args, mode = asked[0]
print(snippet.startswith("mux::form --json"), mode, p.mode, did, os.path.exists(args[0]))
print("--draft" in snippet, args[1] == panel.NEW_AGENT_DRAFT)'
      }
      When call cancelled
      The output should equal "True dialog list [] False
True True"
    End

    # The status line's "something typed there" message and the N form's draft
    # file are different things: neither may stand in for the other.
    It 'keeps its typed-text message apart from the new-agent draft file'
      When call panel_py 'print(panel.DRAFT.startswith("It has something typed"), panel.NEW_AGENT_DRAFT.endswith("new-agent.json"))'
      The output should equal "True True"
    End

    # troupe drops the draft on any submit; when the panel then refuses the
    # answer (a mistyped folder), it puts the answer back as the draft.
    It 'puts a refused answer back as the draft, so a typo loses nothing'
      refused() {
        panel_py "$PANEL_HARNESS"'import tempfile
panel.NEW_AGENT_DRAFT = os.path.join(tempfile.mkdtemp(), "d", "new-agent.json")
sent = {"cwd": "/nonexistent/x", "model": "opus", "prompt": "a long prompt"}
answer(0, json.dumps(sent))
p.on_key("n"); settle()
print(p.message, did, p.leaving)
print(json.load(open(panel.NEW_AGENT_DRAFT)) == sent)'
      }
      When call refused
      The output should equal "No such folder: /nonexistent/x [] False
True"
    End

    # A new agent opens in a tab of its own, attached, as Enter opens one: the
    # panel hands it to a worker and closes, rather than leaving it to be found
    # in the list.
    It 'opens the agent the form describes in a tab of its own, and closes'
      started() {
        panel_py "$PANEL_HARNESS"'answer(0, json.dumps({"cwd": "~", "model": "sonnet", "prompt": "go"}))
p.on_key("n"); settle()
wanted = {"cwd": os.path.abspath(os.environ["HOME"]), "provider": "claude", "model": "sonnet", "prompt": "go"}
print(did == [("new", wanted, "session:me")], p.mode, p.leaving)'
      }
      When call started
      The output should equal "True list True"
    End

    It 'stays open when the form is cancelled'
      kept() {
        panel_py "$PANEL_HARNESS"'answer(130, "")
p.on_key("n"); settle(); print(p.leaving)'
      }
      When call kept
      The output should equal "False"
    End

    It 'starts the new tab with claude-bg-session, in the folder and on the model asked for'
      tab() {
        panel_py 'calls = []
panel.mux = lambda snippet, *args, **kw: calls.append((snippet, args)) or (0, "")
print(panel.new_agent({"cwd": "/w", "provider": "claude", "model": "opus", "prompt": "-v broke"}, "session:me"))
snippet, args = calls[0]
print(snippet.startswith("mux::new_tab --interactive --session"), args[0], args[1], args[2], "claude-bg-session \"$@\"" in args[3], args[4:])
panel.mux = lambda snippet, *args, **kw: (1, "")
print(panel.new_agent({"cwd": "/w", "provider": "claude", "model": None, "prompt": ""}, "session:me"))'
      }
      When call tab
      The output should equal "None
True session:me claude /w True ('--model', 'opus', '--', '-v broke')
Rex could not open a tab"
    End

    # The Workspace Trust question is a security gate: the panel never answers
    # it for the person with --trust.
    It 'starts a new Cursor agent with cursor-bg-session, in the folder and on the model asked for, never trusted'
      tab() {
        panel_py 'calls = []
panel.mux = lambda snippet, *args, **kw: calls.append((snippet, args)) or (0, "")
print(panel.new_agent({"cwd": "/w", "provider": "cursor", "model": "sonnet", "prompt": "go"}, "session:me"))
snippet, args = calls[0]
print(args[1], args[2], args[3] == panel.CURSOR_START, "cursor-bg-session \"$@\"" in args[3], args[4:])
print("--trust" in " ".join(args) + panel.CURSOR_START)'
      }
      When call tab
      The output should equal "None
cursor /w True True ('--model', 'sonnet', '--', 'go')
False"
    End

    It 'renames through a line float that holds the current name'
      renamed() {
        panel_py "$PANEL_HARNESS"'answer(0, "new name\n")
p.on_key("r"); settle()
print(asked[0][0], asked[0][1], did, p.mode)'
      }
      When call renamed
      The output should equal "mux::line --title \"Rename\" --value \"\$1\" \"New name\" ('old name',) [('rename', 'fb9b9985', 'new name')] list"
    End

    It 'stops only on a yes from the confirm float'
      stopped() {
        panel_py "$PANEL_HARNESS"'answer(1, "no")
p.on_key("ctrl+x"); settle(); print(did)
answer(0, "yes")
p.on_key("ctrl+x"); settle(); print(asked[-1][0].startswith("mux::confirm --danger "), did)'
      }
      When call stopped
      The output should equal "[]
True [('kill', 'fb9b9985')]"
    End

    It 'says so when no dialog could open, and ignores keys while one is up'
      refused() {
        panel_py "$PANEL_HARNESS"'answer(3, "")
p.on_key("r"); settle(); print(p.message, did)
p.mode = "dialog"; print(p.on_key("esc"), p.on_key("n"), asked[-1:] == asked[:1])'
      }
      When call refused
      The output should equal "Could not open a dialog []
False False True"
    End

    # The panel and its dialogs close only when the focus moved elsewhere in
    # the same OS window. A focus report cannot say where the focus went, so
    # the panel asks Rex (focus_left) and, while focus is out, keeps asking.
    It 'stays open when focus leaves it, and lets the focus check decide'
      leaves() {
        panel_py "$PANEL_HARNESS"'print(panel.split_keys("\x1b[O\x1b[Ix"))
left = []
panel.focus_left = lambda session, window, data=None: (left.append(1), True)[1]
print(p.on_key("focus-out"), p.focused)            # never closes by itself
print(p.poll_focus(100.0), len(left))              # out: asks at once, and goes
p.focused = True; left.clear()
print(p.poll_focus(200.0), left)                   # focused: nothing asked
p.mode = "dialog"; p.focused = False
print(p.on_key("focus-out"), p.poll_focus(300.0), left)  # its own dialog: nothing asked'
      }
      When call leaves
      The output should equal "['focus-out', 'focus-in', 'x']
False False
True 1
False []
False False []"
    End

    It 'keeps asking, at most twice a second, while the focus is out of the window'
      polls() {
        panel_py "$PANEL_HARNESS"'answers = [False, False, True]
panel.focus_left = lambda session, window, data=None: answers.pop(0)
p.on_key("focus-out")
print(p.poll_focus(100.0), p.poll_focus(100.2), p.poll_focus(100.6), p.poll_focus(101.2), answers)
p.on_key("focus-in"); answers[:] = [True]
print(p.poll_focus(105.0), answers)'
      }
      When call polls
      The output should equal "False False False True []
False [True]"
    End

    It 'asks at once after its dialog closes, and stays when focus came back'
      after() {
        panel_py "$PANEL_HARNESS"'def fake(snippet, *args):
    p.on_key("focus-out")  # the float takes focus
    return 130, ""         # ...and is cancelled
panel.ask_float = fake
answers = [False]
panel.focus_left = lambda session, window, data=None: answers.pop(0)
p.on_key("r"); settle()
print(p.poll_focus(100.0), answers)   # Rex shows the panel focused: stay
p.on_key("focus-in")
print(p.poll_focus(200.0))'
      }
      When call after
      The output should equal "False []
False"
    End

    It 'finds the focus left only for another tab or a tiled pane of its own tab'
      where() {
        panel_py 'def tabs(active, focused):
    return {"active_window_id": active, "windows": [
        {"window_id": "window:other", "focused_block_id": "block:x",
         "layers": [{"kind": "tiled", "blocks": [{"block_id": "block:x"}]}]},
        {"window_id": "window:w", "focused_block_id": focused,
         "layers": [{"kind": "tiled", "blocks": [{"block_id": "block:chat"}]},
                    {"kind": "floating", "blocks": [{"block_id": "block:me"}]},
                    {"kind": "floating", "blocks": [{"block_id": "block:dialog"}]}]}]}
fl = lambda data: panel.focus_left("session:s", "window:w", data)
print(fl(tabs("window:w", "block:me")), fl(tabs("window:w", "block:dialog")))  # ours
print(fl(tabs("window:w", "block:chat")), fl(tabs("window:other", "block:me")))  # left
print(fl({}), fl(tabs("window:w", None)), panel.focus_left("", "window:w", tabs("window:w", "block:chat")))
# For a dialog, a click on the panel itself (its owner) is leaving the dialog.
print(panel.focus_left("session:s", "window:w", tabs("window:w", "block:me"), owner="block:me"),
      panel.focus_left("session:s", "window:w", tabs("window:w", "block:dialog"), owner="block:me"))'
      }
      When call where
      The output should equal "False False
True True
False False False
True False"
    End

    It 'answers the focus check from the command line: 0 when the focus left'
      cli() {
        stub="$(mktemp -d)"
        printf '#!/bin/sh\nprintf "%%s" "$STUB_TABS"\n' > "$stub/rex"; chmod +x "$stub/rex"
        mine='{"active_window_id":"window:w","windows":[{"window_id":"window:w","focused_block_id":"block:me","layers":[{"kind":"floating","blocks":[{"block_id":"block:me"}]}]}]}'
        other='{"active_window_id":"window:o","windows":[]}'
        STUB_TABS="$other" PATH="$stub:$PATH" python3 "$PANEL" --focus-left session:s window:w; echo "left=$?"
        STUB_TABS="$mine" PATH="$stub:$PATH" python3 "$PANEL" --focus-left session:s window:w; echo "left=$?"
        STUB_TABS="$mine" PATH="$stub:$PATH" python3 "$PANEL" --focus-left session:s window:w block:me; echo "left=$?"
        rm -rf "$stub"
      }
      When call cli
      The output should equal "left=0
left=1
left=0"
    End

    It 'asks its dialogs to cancel on a blur only when the focus left, and to signal it'
      blur() {
        panel_py 'seen = []
panel.mux = lambda snippet, *args, **kw: (seen.append(snippet), (0, ""))[1]
panel.HOME_TAB = ("session:s", "window:w")
panel.SELF_BLOCK = "block:me"
panel.ask_float("mux::line x")
print("export TROUPE_CANCEL_ON_BLUR=1" in seen[0])
print(("export TROUPE_BLUR_CMD=%s" % repr("kill -USR1 %d" % os.getpid())) in seen[0])
print("export TROUPE_BLUR_CHECK=" in seen[0] and "--focus-left session:s window:w block:me" in seen[0])'
      }
      When call blur
      The output should equal "True
True
True"
    End

    It 'closes with its dialog when the dialog signals it and the focus left'
      signalled() {
        panel_py "$PANEL_HARNESS"'where = []
panel.focus_left = lambda session, window, data=None: where.pop(0)
print(p.dialog_left())                       # no signal: nothing asked
p.dialog_blurred = True; where[:] = [False]
print(p.dialog_left(), p.dialog_blurred)     # another app, or the panel itself
p.dialog_blurred = True; where[:] = [True]
print(p.dialog_left())'
      }
      When call signalled
      The output should equal "False
False False
True"
    End

    # The panel's canvas is the dialog canvas: a dialog over it would not
    # stand out, so the panel steps back, halfway to the pane background.
    It 'dims its canvas under a dialog, halfway to the pane background'
      dimmed() {
        panel_py 'c, b, u = panel.THEME["canvas"], panel.THEME["bg"], panel.THEME["canvas-under"]
print(u == tuple((x + y + 1) // 2 for x, y in zip(c, b)), u != c)
line = panel.paint([("text", "hi")], 10)
d = panel.under_dialog([line])[0]
print(panel.BG["canvas"] in line, panel.BG["canvas"] in d, panel.BG["canvas-under"] in d)'
      }
      When call dimmed
      The output should equal "True True
True False True"
    End

    It 'asks with no stdin, refusing when the shim has no float'
      floats() {
        spec_sandbox
        export MUX_LIB=$SANDBOX
        printf '%s\n' '_mux::widgets_float() { [[ -n "${FLOATS:-}" ]]; }' \
          'mux::line() { read -r x && print -rn -- read || print -rn -- "line:$*"; }' >"$MUX_LIB/mux.zsh"
        panel_py 'print(panel.ask_float("mux::line \"$1\"", "two words"))'
        FLOATS=1 panel_py 'print(panel.ask_float("mux::line \"$1\"", "two words"))'
      }
      When call floats
      The output should equal "(3, '')
(0, 'line:two words')"
    End
  End

  Describe 'liveness and the needs-you rule'
    It 'files a session under NEEDS YOU only for a real request: a waiting status, or a Rex status with a kind'
      groups() {
        panel_py 'idle = {"state": "blocked", "status": "idle"}
print(panel.group_of(idle, None, {}),
      panel.group_of({"state": "blocked", "status": "waiting", "waitingFor": "permission prompt"}, None, {}),
      panel.group_of(idle, {"state": "blocked", "kind": "permission", "msg": "approve Write: /x"}, {}),
      panel.group_of(idle, {"state": "blocked"}, {}),
      panel.group_of({"state": "working", "status": "busy"}, None, {}),
      panel.group_of({"state": "done", "status": "idle"}, {"state": "done"}, {}))'
      }
      When call groups
      The output should equal "idle blocked blocked idle working idle"
    End
  End

  Describe 'recent sessions of the start folder'
    # Transcripts under the fake HOME, in the project folder claude would use
    # for the start folder; mtimes set by hand, newest first is what counts.
    RECENT_HARNESS='import shutil, time
def project(cwd):
    d = os.path.join(panel.CLAUDE, "projects", panel.project_slug(cwd))
    shutil.rmtree(d, ignore_errors=True)
    os.makedirs(d)
    return d
def uid(n):
    return "%08d-0000-4000-8000-%012d" % (n, n)
def write(d, name, rows, mtime):
    path = os.path.join(d, name)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w") as f:
        for r in rows:
            f.write((r if isinstance(r, str) else json.dumps(r)) + "\n")
    os.utime(path, (mtime, mtime))
    return path
user = lambda text: {"type": "user", "message": {"role": "user", "content": text}}
ai = lambda t: {"type": "ai-title", "aiTitle": t, "sessionId": "s"}
custom = lambda t: {"type": "custom-title", "customTitle": t, "sessionId": "s"}
reply = lambda text, model: {"type": "assistant", "message": {"model": model, "usage": {"input_tokens": 10},
                                                              "content": [{"type": "text", "text": text}]}}
now = time.time()
'

    It 'titles a session by its own title, else the one claude gave it, else what it was first asked'
      titles() {
        panel_py "$RECENT_HARNESS"'d = project("/w/titles")
cache = {}
caveat = {"type": "user", "isMeta": True, "message": {"content": "<local-command-caveat>x</local-command-caveat>"}}
paths = [write(d, "a.jsonl", [user("hi"), ai("AI one"), custom("Mine"), ai("AI two")], now),
         write(d, "b.jsonl", [user("hi"), ai("AI one"), ai("AI two")], now),
         write(d, "c.jsonl", [caveat, user([{"type": "text", "text": "  fix the\n  build  "}]), user("second")], now),
         write(d, "d.jsonl", [ai("Only a title"), user("<command-name>/exit</command-name>")], now)]
print([panel.session_title(p, cache) for p in paths])
with open(paths[1], "a") as f:
    f.write(json.dumps(ai("AI three")) + "\n")
os.utime(paths[1], (now, now))
print(panel.session_title(paths[1], cache))
os.utime(paths[1], (now + 5, now + 5))
print(panel.session_title(paths[1], cache), len(cache))'
      }
      When call titles
      The output should equal "['Mine', 'AI two', 'fix the build', '']
AI two
AI three 4"
    End

    It 'lists the five newest that are not running, with what they last said and on what model'
      newest() {
        panel_py "$RECENT_HARNESS"'d = project("/w/seven")
for n in range(7):
    write(d, uid(n) + ".jsonl", [user(f"task {n}"), reply(f"done {n}", "claude-opus-5-5")], now - 100 * (7 - n))
write(d, uid(9) + ".jsonl", [ai("never talked")], now)
rows = panel.recent_sessions("/w/seven", {uid(5)}, {uid(4): {"id": "abc12345", "sessionId": uid(4)}}, {})
print([r["name"] for r in rows])
r = rows[0]
print(r["group"], r["kind"], r["key"] == uid(6), r["id"], rows[1]["id"], r["pid"], r["pane"], repr(r["where"]),
      r["where_kind"], r["lost"], r["age"], r["model"], r["sub"])
print(r["facts"])'
      }
      When call newest
      The output should equal "['task 6', 'task 4', 'task 3', 'task 2', 'task 1']
recent recent True None abc12345 None None '' none False 1m ('high', 'opus 5.5') not running · /w/seven
[('said', 'done 6'), ('model', 'claude-opus-5-5'), ('folder', '/w/seven'), ('kind', 'Not running; Enter reopens it in a new tab')]"
    End

    It 'takes only top-level session transcripts, skips a broken line, and has nothing without a folder'
      odd() {
        panel_py "$RECENT_HARNESS"'d = project("/w/odd")
write(d, uid(1) + ".jsonl", ["{not json", user("real one")], now - 10)
write(d, uid(1) + "/subagents/agent-a1.jsonl", [user("a subagent")], now)
write(d, "notes.jsonl", [user("not a session")], now)
print([r["name"] for r in panel.recent_sessions("/w/odd", set(), {}, {})])
print(panel.recent_sessions("/w/missing", set(), {}, {}))'
      }
      When call odd
      The output should equal "['real one']
[]"
    End

    It 'leaves out sessions claude -p and the SDK started, which claude --resume does not offer'
      sdk() {
        panel_py "$RECENT_HARNESS"'d = project("/w/sdk")
said = lambda text, entry: dict(user(text), entrypoint=entry)
write(d, uid(1) + ".jsonl", [{"type": "queue-operation"}, said("scripted", "sdk-cli"), ai("Scripted run")], now)
write(d, uid(2) + ".jsonl", [{"type": "queue-operation"}, said("typed", "cli"), ai("Kept one")], now - 10)
print([r["name"] for r in panel.recent_sessions("/w/sdk", set(), {}, {})])'
      }
      When call sdk
      The output should equal "['Kept one']"
    End

    It 'lists a stopped session with nothing to reopen once, by when it started, so it can be removed'
      lost() {
        panel_py "$RECENT_HARNESS"'d = project("/w/lost")
for n, ago in ((1, 100), (2, 300), (3, 500)):
    write(d, uid(n) + ".jsonl", [user(f"task {n}")], now - ago)
bg = lambda n, ago, **kw: dict({"sessionId": uid(n), "kind": "background", "cwd": "/w/lost",
                                "startedAt": (now - ago) * 1000}, **kw)
listed = {uid(1): bg(1, 900, id="has1"), uid(7): bg(7, 200, id="lost7", name="stopped early"),
          uid(8): bg(8, 10, id="away8", cwd="/elsewhere"), uid(9): bg(9, 50, id="lost9")}
rows = panel.recent_sessions("/w/lost", set(), listed, {})
print([(r["name"], r["id"], r["lost"]) for r in rows])
r = rows[2]
print(r["group"], r["kind"], r["key"] == uid(7), r["sub"], r["model"], r["age"], r["facts"])
print(panel.open_refusal(r))'
      }
      When call lost
      The output should equal "[('lost9', 'lost9', True), ('task 1', 'has1', False), ('stopped early', 'lost7', True), ('task 2', None, False), ('task 3', None, False)]
recent recent True stopped, nothing to reopen · /w/lost None 3m [('folder', '/w/lost'), ('kind', 'Background session, not running now')]
Nothing to reopen; 󰘴 X removes it"
    End

    It 'refuses Enter on a stopped session with nothing to reopen, and removes it after a confirm'
      lost_keys() {
        panel_py "$PANEL_HARNESS"'row = {"key": "s7", "id": "lost7", "pid": None, "kind": "recent", "name": "stopped early",
       "group": "recent", "pane": None, "lost": True, "model": None, "provider": "claude"}
p.agents, p.selected_key = [row], "s7"
answer(0, "yes")
print(p.on_key("enter"), p.message)
p.on_key("ctrl+x"); settle()
print(asked[-1][1], did)'
      }
      When call lost_keys
      The output should equal "False Nothing to reopen; 󰘴 X removes it
('Remove “stopped early” from the list?',) [('kill', 'lost7')]"
    End

    It 'says no agents are running above RECENT when nothing is running'
      empty() {
        panel_py 'import re, threading
p = panel.Panel.__new__(panel.Panel)
p.loaded, p.expanded, p.selected_key = True, set(), "s1"
p.agents = [{"key": "s1", "id": None, "pid": None, "kind": "recent", "name": "fix the build", "group": "recent",
             "pane": None, "where": "", "where_kind": "none", "age": "2h", "model": None,
             "sub": "not running · /w", "facts": [], "lost": False, "provider": "claude"}]
lines, at, height = p.body_lines(70)
text = [" ".join(re.sub(r"\x1b\[[0-9;]*m", "", line).split()).replace("\U0010E861", "<claude>") for line in lines]
print([t for t in text if t])
print(text[at].startswith("○ <claude> fix the build"), height)'
      }
      When call empty
      The output should equal "['No agents running', 'Any claude you start in a tab shows up here.', 'N starts a background agent', 'RECENT', '○ <claude> fix the build 2h ▸', 'not running · /w']
True 2"
    End

    It 'keeps only running sessions live; a listed one that is not running joins RECENT after IDLE'
      collected() {
        panel_py "$RECENT_HARNESS"'d = project("/w/c")
listed = [{"id": "aaaa", "sessionId": uid(1), "pid": 42, "kind": "background", "cwd": "/w/c",
           "state": "blocked", "status": "idle"},
          {"id": "bbbb", "sessionId": uid(2), "kind": "background", "cwd": "/w/c", "state": "done", "status": "idle"},
          {"id": "cccc", "sessionId": uid(3), "kind": "background", "cwd": "/elsewhere", "state": "done"}]
panel.run_json = lambda argv, timeout=8: listed if argv[:2] == ["claude", "agents"] else None
for n, age in ((1, 1), (2, 5), (4, 9)):
    write(d, uid(n) + ".jsonl", [user(f"task {n}")], now - age)
print([(a["group"], a["id"]) for a in panel.collect("", "", "/w/c", {})])'
      }
      When call collected
      The output should equal "[('idle', 'aaaa'), ('recent', 'bbbb'), ('recent', None)]"
    End

    It 'reopens a recent session through claude-bg-session, holding the tab when it ends at once'
      held() {
        mkdir -p "$HOME/.local/libexec"
        printf '%s\n' '#!/bin/sh' 'echo "Could not resume $2"' >"$HOME/.local/libexec/claude-bg-session"
        chmod +x "$HOME/.local/libexec/claude-bg-session"
        panel_py 'import subprocess
print(subprocess.run(["sh", "-c", panel.RESUME, "sh", "6bd6b5d0"], input="\n", capture_output=True, text=True).stdout)'
      }
      When call held
      The output should equal "Could not resume 6bd6b5d0

claude-bg-session --resume 6bd6b5d0 ended at once. Press Enter to close this tab. "
    End

    It 'opens a recent session in a new tab in the start folder, by its session id'
      opened() {
        spec_sandbox
        export MUX_LIB=$SANDBOX CALLS=$SANDBOX/calls
        printf '%s\n' 'mux::new_tab() { print -r -- "$@" >>"$CALLS"; }' >"$MUX_LIB/mux.zsh"
        panel_py 'row = {"key": "6bd6b5d0-uuid", "id": None, "pid": None, "kind": "recent", "name": "fix the build",
       "cwd": "/w/c", "pane": None, "lost": False, "provider": "claude"}
print(panel.open_refusal(row), panel.open_agent(row, "S1"))
words = open(os.environ["CALLS"]).read().rstrip("\n").split(" -- ")
print(words[0])
print(words[1] == "sh -c " + panel.RESUME + " sh 6bd6b5d0-uuid")'
      }
      When call opened
      The output should equal "None None
--interactive --session S1 --name fix the build --cwd /w/c
True"
    End

    It 'answers R and M on a recent row with a word, and removes only a listed one, after a confirm'
      keyed() {
        panel_py "$PANEL_HARNESS"'recent = {"key": "s1", "id": None, "pid": None, "kind": "recent", "name": "fix the build",
          "group": "recent", "pane": None, "lost": False, "model": None, "provider": "claude"}
p.agents, p.selected_key = [recent], "s1"
answer(0, "yes")
for k in ("r", "m", "ctrl+x"):
    p.on_key(k); print(p.message, "|", p.mode)
settle(); print(asked, did)
recent["id"] = "abc12345"
p.on_key("ctrl+x"); settle()
print(asked[-1][0].startswith("mux::confirm"), asked[-1][1], did, p.message)'
      }
      When call keyed
      The output should equal "Not running; open it first | list
Not running; open it first | list
Only a listed session can be removed | list
[] []
True ('Remove “fix the build” from the list?',) [('kill', 'abc12345')] killed"
    End

    It 'removes a listed recent session with claude rm'
      removed() {
        spec_sandbox
        spec_stub "$SANDBOX" claude 'exit 0'
        spec_path_prepend "$SANDBOX"
        panel_py 'print(panel.kill_agent({"kind": "recent", "id": "abc12345", "pid": None, "provider": "claude"}))'
        spec_stub_calls "$SANDBOX" claude
      }
      When call removed
      The output should equal "Removed from the list
rm abc12345"
    End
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

  # Cursor agents under `agent persist`, read from the captured fixtures
  # (tests/fixtures/cursor-agents). `agent persist list` is answered by a fake
  # panel.run, or by a stub behind CURSOR_BIN; the chats and transcripts are
  # written under the fake HOME where Cursor keeps them.
  Describe 'Cursor agents'
    # A HOME of its own for each example: the chats one writes are not the next one's.
    cursor_home() {
      spec_sandbox cursor-home
      export HOME="$SANDBOX"
    }
    BeforeEach cursor_home

    CURSOR_HARNESS='import hashlib, shutil, tempfile, threading, time
FIX = os.environ["FIX"]
WS = "/private/tmp/cursor-persist-probe"
CHAT = "acf1eadc-8a64-4501-85a5-f4fcf14a0735"
SESSION = "cursor-cursor-persist-probe-b79188b078-1-532758"
read = lambda name: open(os.path.join(FIX, name)).read()
def listing(name):
    panel.run = lambda argv, **kw: (0, read(name)) if argv[1:] == ["persist", "list"] else (1, "")
def transcript(cwd, chat, fixture):
    path = panel.cursor_transcript(cwd, chat)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    shutil.copy(os.path.join(FIX, fixture), path)
    return path
def meta(cwd, chat, **kw):
    d = os.path.join(panel.CURSOR_CHATS, hashlib.md5(os.path.realpath(cwd).encode()).hexdigest(), chat)
    os.makedirs(d, exist_ok=True)
    with open(os.path.join(d, "meta.json"), "w") as f:
        json.dump(dict(json.loads(read("chat-meta.json")), cwd=cwd, **kw), f)
panel.run_json = lambda argv, timeout=8: None
'

    # A Cursor agent's tab, drawn as `rex capture` showed a real one: the
    # prompt (→), the footer naming the model, and the picker that `/model
    # NAME` opens under the prompt while NAME is typed, when a model matches.
    # Enter runs /rename and /model as Cursor does; log is what was sent.
    CURSOR_TERM='MODELS = {"auto": "Auto", "composer-2.5": "Composer 2.5", "claude-opus-5-5": "Claude Opus 5.5"}
class Term:
    def __init__(self, draft="", on_rename=None):
        self.draft, self.typed, self.on_rename = draft, "", on_rename
        self.model, self.notes, self.log = "Claude Opus 5.5", [], []
    def matches(self, line):
        if self.draft or not line.startswith("/model "):
            return []
        return [v for k, v in MODELS.items() if line[7:] in k]
    def screen(self):
        line = self.draft + self.typed
        out = ["  Cursor Agent", "", "  → " + (line or "Plan, search, build anything"), "", ""]
        rows = self.matches(line)
        if rows:
            head = f"Models matching \"{line[7:]}\"" if line[7:] else "Available models"
            out += [f" {head:<64} Max mode: OFF", ""]
            out += [(" →  " if i == 0 else "    ") + f"{r:<24} Fast (Tab to modify)" for i, r in enumerate(rows)]
            out += ["", " Edit prompt to filter • Enter to select • Tab to edit"]
        else:
            out += [f"  {self.model:<62}Run Everything", "  /private/tmp/w", ""] + self.notes
        return "\n".join(out)
    def run(self, argv, **kw):
        if argv[:2] == ["rex", "capture"]:
            return 0, self.screen()
        if argv[:2] == ["rex", "send"]:
            self.typed += argv[4]
            self.log.append("send " + argv[4])
        elif argv[:2] == ["rex", "send-key"]:
            self.log.append(argv[4])
            if argv[4] == "backspace":
                self.typed = self.typed[:-1]
            elif argv[4] == "enter":
                self.enter()
        return 0, ""
    def enter(self):
        line, rows, self.typed = self.draft + self.typed, self.matches(self.draft + self.typed), ""
        if rows:
            self.model = rows[0]
        elif line.startswith("/rename "):
            self.notes.append("  Renamed chat to " + line[8:])
            if self.on_rename:
                self.on_rename(line[8:])
def bs(log):
    n = log.count("backspace")
    return [x for x in log if x != "backspace"] + [f"{n} backspaces"]
ROW = {"key": CHAT, "id": CHAT, "chat": CHAT, "pid": 7, "kind": "interactive", "name": "old", "cwd": WS,
       "group": "idle", "pane": {"block": "b1"}, "lost": False, "model": None, "provider": "cursor"}
'

    It 'reads what a Cursor prompt holds, and not the picker cursor row under it'
      prompts() {
        panel_py "$CURSOR_HARNESS$CURSOR_TERM"'t = Term()
print(repr(panel.cursor_prompt_text(t.screen())), panel.cursor_picker_open(t.screen()))
t.typed = "/model composer"
s = t.screen()
print(repr(panel.cursor_prompt_text(s)), panel.cursor_picker_open(s), repr(panel.cursor_picker_pick(s, "composer")),
      repr(panel.cursor_picker_pick(s, "auto")))
t.typed = "/model a"
print(repr(panel.cursor_picker_pick(t.screen(), "a")))
t.typed = "/model nothing"
s = t.screen()
print(repr(panel.cursor_prompt_text(s)), panel.cursor_picker_open(s), repr(panel.cursor_picker_pick(s, "nothing")))
print(panel.cursor_prompt_text("❯ a Claude prompt"))'
      }
      When call prompts
      The output should equal "'Plan, search, build anything' False
'/model composer' True 'Composer 2.5' ''
'Auto'
'/model nothing' False ''
None"
    End

    It 'renames a Cursor agent in its tab with /rename, checked against the chat meta.json title'
      renamed() {
        panel_py "$CURSOR_HARNESS$CURSOR_TERM"'meta(WS, CHAT)
t = Term(on_rename=lambda name: meta(WS, CHAT, title=name)); panel.run = t.run
print(panel.rename_agent(ROW, "panel rename"), panel.cursor_meta(WS, CHAT)["title"], t.log)
t = Term(); panel.run = t.run
print(panel.rename_agent(dict(ROW, chat=None), "no chat yet"), t.log)
t = Term(draft="half a thought"); panel.run = t.run
said = panel.rename_agent(ROW, "x")
print(repr(t.draft + t.typed), bs(t.log), said == panel.DRAFT)
print("no tab:", panel.rename_agent(dict(ROW, pane=None, kind="background", pid=None), "x"))
print("blocked:", panel.rename_agent(dict(ROW, group="blocked"), "x"))'
      }
      When call renamed
      The output should equal "Renamed to panel rename panel rename ['send /rename panel rename', 'enter']
Renamed to no chat yet ['send /rename no chat yet', 'enter']
'half a thought' ['send /rename x', '9 backspaces'] True
no tab: It has no tab; open it with Enter first
blocked: It is waiting on a prompt; answer that first, then rename"
    End

    It 'switches a Cursor model with /model NAME, pressing Enter only once the picker shows a match'
      switched() {
        panel_py "$CURSOR_HARNESS$CURSOR_TERM"'t = Term(); panel.run = t.run
print(panel.set_cursor_model(ROW, "composer-2.5"), "|", t.model, t.log)
t = Term(); panel.run = t.run
print(panel.set_cursor_model(ROW, "gemini-4-neon"), "|", t.model, repr(t.typed), bs(t.log))
t = Term(draft="half"); panel.run = t.run
said = panel.set_cursor_model(ROW, "auto")
print(said == panel.DRAFT, "|", t.model, repr(t.draft + t.typed), bs(t.log))
t = Term(); t.typed = "/model "; panel.run = t.run
print(panel.set_cursor_model(ROW, "auto"), "|", t.log)
print("no tab:", panel.set_cursor_model(dict(ROW, pane=None, kind="background", pid=None), "auto"))'
      }
      When call switched
      The output should equal "Now on Composer 2.5; Cursor keeps it as the default for new agents too | Composer 2.5 ['send /model composer-2.5', 'enter']
Cursor has no gemini-4-neon model to pick | Claude Opus 5.5 '' ['send /model gemini-4-neon', '20 backspaces']
True | Claude Opus 5.5 'half' ['send /model auto', '11 backspaces']
Its model picker is already open; finish there first | []
no tab: It has no tab; open it with Enter first"
    End

    It 'offers Cursor models in the chooser, each with its number and tier colour'
      chooser() { panel_py 'print(" ".join(f"{style}={text.strip()}" for style, text in panel.model_chooser(2, panel.CURSOR_MODELS) if text.strip() and not style.startswith("cap-")))'; }
      When call chooser
      The output should equal "link=Model: tier-other=1 auto tier-other=2 composer-2.5 pill-high=3 claude-opus-5-5 tier-other=4 gpt-6.2-sol tier-other=5 gemini-4-neon"
    End

    It 'reads agent persist list: none, ready, working, and held at the Workspace Trust question'
      listed() {
        panel_py "$CURSOR_HARNESS"'print(panel.parse_persist_list(read("persist-list-empty.txt")))
for name in ("persist-list-ready.txt", "persist-list-working.txt", "persist-list-trust-blocked.txt"):
    s = panel.parse_persist_list(read(name))[0]
    print(s["session"][-6:], repr(s["chat"][:8]), s["workspace"], s["status"], panel.cursor_group(s["task"], None, not s["chat"]))
s = panel.parse_persist_list(read("persist-list-ready.txt"))[0]
print(panel.cursor_group(s["task"], {"state": "blocked", "kind": "permission"}), panel.cursor_group(s["task"], {"state": "blocked"}))'
      }
      When call listed
      The output should equal "[]
532758 'acf1eadc' /private/tmp/cursor-persist-probe Detached (running in background) ('idle', None)
532758 'acf1eadc' /private/tmp/cursor-persist-probe Detached (running in background) ('working', None)
18a12d '' /private/tmp/cursor-persist-probe Detached (running in background) ('blocked', 'Workspace trust')
('blocked', 'Your permission') ('idle', None)"
    End

    It 'reads a transcript under the folder slug: what was typed, unwrapped, and the last reply'
      facts() {
        panel_py "$CURSOR_HARNESS"'print(panel.cursor_slug(WS), panel.cursor_slug("/Users/u/.config/rex"), panel.cursor_slug("/w/robot.car_x"))
path = transcript(WS, CHAT, "transcript-success.jsonl")
print(path == os.path.join(os.environ["HOME"], ".cursor", "projects", "private-tmp-cursor-persist-probe",
                           "agent-transcripts", CHAT, CHAT + ".jsonl"))
print(panel.cursor_entry(path, {}))
with open(path, "a") as f:
    f.write(json.dumps({"role": "assistant", "message": {"content": [{"type": "tool_use", "name": "Shell"}]}}) + "\n")
print(panel.cursor_entry(path, {})["said"])
print(panel.cursor_entry(transcript("/w/a", CHAT, "transcript-aborted.jsonl"), {}))'
      }
      When call facts
      The output should equal "private-tmp-cursor-persist-probe Users-u-config-rex w-robot-car-x
True
{'first': 'Reply with the single word OK and nothing else.', 'asked': 'Reply with the single word OK and nothing else.', 'said': 'OK'}
OK
{'first': '', 'asked': '', 'said': ''}"
    End

    It 'takes the Cursor CLI by its name or its versions folder, and finds the pane attached to a session'
      found() {
        panel_py 'print([panel.is_cursor(w) for w in ("agent", "/u/.local/bin/cursor-agent",
       "/u/.local/share/cursor-agent/versions/v/node", "node", "claude")])
panes = [{"block": "b1", "tree": [(1, "/u/node /u/.local/share/cursor-agent/versions/v/index.js persist attach s1")]},
         {"block": "b2", "tree": [(2, "/x/other persist attach s2")]},
         {"block": "b3", "tree": [(3, "zsh cursor-bg-session --attach s3"), (4, "agent persist attach '"'"'s3'"'"'")]}]
print([(panel.find_cursor_pane(s, panes) or {}).get("block") for s in ("s1", "s2", "s3", "s4")])'
      }
      When call found
      The output should equal "[True, True, True, False, False]
['b1', None, 'b3', None]"
    End

    It 'lists a running session with its pane, its chat title or first prompt, and no model'
      rows() {
        panel_py "$CURSOR_HARNESS"'listing("persist-list-ready.txt")
transcript(WS, CHAT, "transcript-success.jsonl")
attach = "/u/.local/bin/agent --use-system-ca /u/.local/share/cursor-agent/versions/v/index.js persist attach " + SESSION
panes = [{"block": "b1", "window": "w1", "session": "S", "session_label": "main", "tab": 2, "pid": 5,
          "tree": [(5, "zsh /u/.local/libexec/cursor-bg-session --attach " + SESSION), (6, attach)]}]
live, recent = panel.cursor_rows("S", "w0", "/w/none", {}, panes)
r = live[0]
print(r["provider"], r["group"], r["kind"], r["key"] == r["id"] == SESSION, r["chat"] == CHAT, r["model"],
      r["where"], r["pane"]["block"], r["sub"], recent)
print(r["name"])
print(r["facts"])
meta(WS, CHAT, title="Probe chat")
print(panel.cursor_rows("S", "w0", "/w/none", {}, panes)[0][0]["name"])'
      }
      When call rows
      The output should equal "cursor idle background True True None tab 2 b1 idle · /private/tmp/cursor-persist-probe []
Reply with the single word OK and nothing else.
[('asked', 'Reply with the single word OK and nothing else.'), ('said', 'OK'), ('title', 'Cursor Agent - ✅ Ready'), ('kind', 'Cursor persistent session'), ('folder', '/private/tmp/cursor-persist-probe')]
Probe chat"
    End

    # An interactive agent (`agent` in a pane, not `persist`) names no chat on
    # its command line: the chat is the one whose store.db it holds open.
    It 'finds the chat an interactive agent has open, passing over subagent chats'
      chat() {
        panel_py "$CURSOR_HARNESS"'d = os.path.join(panel.CURSOR_CHATS, hashlib.md5(WS.encode()).hexdigest())
db = lambda c: "n" + os.path.join(d, c, "store.db")
meta(WS, CHAT, updatedAtMs=2)
meta(WS, "c-older", updatedAtMs=1)
meta(WS, "c-sub", updatedAtMs=9, isSubagent=True)
ran = []
out = "\n".join(["p75813", "fcwd", "n/Users/u/x", db("cb4c350c-0000-4000-8000-000000000000"), db(CHAT) + "-wal",
                 db("c-sub"), db("c-older"), db(CHAT)])
panel.run = lambda argv, **kw: ran.append(argv) or (0, out)
c, m = panel.open_chat(75813)
print(c == CHAT, m["updatedAtMs"], ran)
panel.run = lambda argv, **kw: (1, "")
print(panel.open_chat(1))'
      }
      When call chat
      The output should equal "True 2 [['lsof', '-Fn', '-p', '75813']]
(None, {})"
    End

    It 'lists an interactive agent in a pane as running, grouped by its title, and not under RECENT'
      live() {
        panel_py "$CURSOR_HARNESS"'listing("persist-list-empty.txt")
start = "/w/live"
now = time.time() * 1000
meta(start, CHAT, updatedAtMs=now - 5_000, title="Live chat")
meta(start, "%08d-0000-4000-8000-%012d" % (2, 2), updatedAtMs=now - 60_000, title="Old chat")
transcript(start, CHAT, "transcript-success.jsonl")
d = os.path.join(panel.CURSOR_CHATS, hashlib.md5(start.encode()).hexdigest())
node = "/u/.local/bin/agent --disable-sigusr1 --use-system-ca /u/.local/share/cursor-agent/versions/v/index.js"
panes = [{"block": "b1", "window": "w1", "session": "S", "session_label": "main", "tab": 3, "pid": 75813, "cwd": start,
          "tree": [(75813, node), (75900, node + " worker-server"), (75950, "/u/.local/bin/zsh -c snap")]},
         {"block": "b2", "window": "w2", "session": "S", "session_label": "main", "tab": 4, "pid": 7,
          "tree": [(7, "agent persist attach s1")]}]
title = {"title": "Cursor Agent - ⏳ Working .··"}
status = {}
panel.run_json = lambda argv, timeout=8: title if argv[-1] == "title" else status
panel.run = lambda argv, **kw: ((0, "n" + os.path.join(d, CHAT, "store.db")) if argv[0] == "lsof"
                                else (0, "") if argv[1:] == ["persist", "list"] else (1, ""))
live, recent = panel.cursor_rows("S", "w0", start, {}, panes)
r = live[0]
print(len(live), r["provider"], r["kind"], r["group"], r["pid"], r["pane"]["block"], r["where"], r["id"] == r["key"] == r["chat"] == CHAT,
      r["cwd"], r["name"], r["facts"][-2])
print([x["name"] for x in recent])
print(panel.open_refusal(r))
title = {"title": "Cursor Agent - ✅ Ready"}
print(panel.cursor_rows("S", "w0", start, {}, panes)[0][0]["group"])
status = {"records": [{"state": "blocked", "kind": "permission"}]}
print(panel.cursor_rows("S", "w0", start, {}, panes)[0][0]["facts"][0])'
      }
      When call live
      The output should equal "1 cursor interactive working 75813 b1 tab 3 True /w/live Live chat ('kind', 'Cursor agent in a terminal (pid 75813)')
['Old chat']
None
idle
('needs', 'Your permission', 'warn')"
    End

    It 'stops an interactive agent with SIGTERM to its pid, not agent persist stop'
      termed() {
        panel_py 'import subprocess
ran = []
panel.run = lambda argv, **kw: ran.append(argv) or (0, "")
child = subprocess.Popen(["sleep", "30"])
print(panel.kill_agent({"provider": "cursor", "kind": "interactive", "id": "c1", "pid": child.pid}))
print(child.wait(5), ran)'
      }
      When call termed
      The output should equal "Stopped; its chat is kept
-15 []"
    End

    It 'files a session held at the Workspace Trust question under NEEDS YOU, saying so'
      blocked() {
        panel_py "$CURSOR_HARNESS"'listing("persist-list-trust-blocked.txt")
r = panel.cursor_rows("", "", "/w/none", {}, [])[0][0]
print(r["group"], r["name"][-6:], r["where"], r["sub"], r["facts"][0])'
      }
      When call blocked
      The output should equal "blocked 18a12d no tab waiting for you · /private/tmp/cursor-persist-probe ('needs', 'Workspace trust', 'warn')"
    End

    It 'asks the CLI behind CURSOR_BIN, and has no Cursor rows when it is missing or fails'
      seam() {
        panel_py 'print(panel.cursor_rows("", "", "/w/none", {}, []))'
        spec_sandbox
        spec_stub "$SANDBOX" agent 'cat "$FIX/persist-list-ready.txt"'
        CURSOR_BIN="$SANDBOX/agent" panel_py 'print([r["key"] for r in panel.cursor_rows("", "", "/w/none", {}, [])[0]])'
        spec_stub_calls "$SANDBOX" agent
        spec_stub "$SANDBOX" agent 'echo "1 persistent session:"' 'exit 1'
        CURSOR_BIN="$SANDBOX/agent" panel_py 'print(panel.cursor_rows("", "", "/w/none", {}, []))'
      }
      When call seam
      The output should equal "([], [])
['cursor-cursor-persist-probe-b79188b078-1-532758']
persist list
([], [])"
    End

    # `agent` is the same CLI under its short name, and `cursor` is the GUI
    # app's launcher: with no CURSOR_BIN, only `cursor-agent` may run. The
    # example stops before running anything unless PATH finds its stub first.
    It 'runs cursor-agent when CURSOR_BIN is unset, never agent or the cursor GUI launcher'
      defaults() {
        spec_sandbox
        spec_stub "$SANDBOX" cursor-agent 'cat "$FIX/persist-list-ready.txt"'
        spec_stub "$SANDBOX" agent
        spec_stub "$SANDBOX" cursor
        spec_path_prepend "$SANDBOX"
        export SANDBOX
        unset CURSOR_BIN
        panel_py 'import shutil
assert shutil.which("cursor-agent") == os.path.join(os.environ["SANDBOX"], "cursor-agent"), "not the stub"
print(panel.CURSOR_BIN, len(panel.cursor_rows("", "", "/w/none", {}, [])[0]),
      panel.kill_agent({"provider": "cursor", "kind": "background", "id": "s1", "pid": None}))'
        spec_stub_calls "$SANDBOX" cursor-agent
        spec_stub_calls "$SANDBOX" agent
        spec_stub_calls "$SANDBOX" cursor
      }
      When call defaults
      The output should equal "cursor-agent 1 Stopped; its chat is kept
persist list
persist stop s1"
    End

    # A chat is filed under the md5 of its REAL folder: /tmp/x is under the
    # md5 of /private/tmp/x. The temp folder here is reached through a symlink.
    It 'lists the start folder chats that are not running, newest first, titled by meta or first prompt'
      recents() {
        panel_py "$CURSOR_HARNESS"'start = os.path.join(tempfile.mkdtemp(), "ws")
os.makedirs(start)
os.symlink(start, start + "-link")
real = os.path.realpath(start)
now = time.time() * 1000
chat = lambda n: "%08d-0000-4000-8000-%012d" % (n, n)
meta(real, chat(1), updatedAtMs=now - 60_000, title="Titled chat")
meta(real, chat(2), updatedAtMs=now - 120_000)
transcript(real, chat(2), "transcript-success.jsonl")
meta(real, chat(3), updatedAtMs=now - 10_000, hasConversation=False)
meta(real, chat(4), updatedAtMs=now - 10_000, isSubagent=True)
meta(real, chat(5), updatedAtMs=now - 10_000, title="Running now")
meta(real, chat(6), updatedAtMs=now - 900_000)
rows = panel.cursor_recent(start + "-link", {chat(5)}, {})
print([r["name"] for r in rows])
r = rows[0]
print(r["provider"], r["group"], r["kind"], r["key"] == r["id"] == chat(1), r["cwd"] == real, r["age"], r["model"],
      r["pane"], r["lost"], r["sub"] == "not running · " + real, r["at"] == now - 60_000)
print(rows[1]["facts"][0], rows[1]["facts"][2])'
      }
      When call recents
      The output should equal "['Titled chat', 'Reply with the single word OK and nothing else.', '00000006']
cursor recent recent True True 60s None None False True True
('said', 'OK') ('kind', 'Cursor chat, not running; Enter reopens it in a new tab')"
    End

    It 'interleaves Claude and Cursor RECENT rows by recency, five in all, after the running ones'
      merged() {
        panel_py "$CURSOR_HARNESS"'start = "/w/mixed"
now = time.time()
d = os.path.join(panel.CLAUDE, "projects", panel.project_slug(start))
os.makedirs(d)
for n, ago in ((1, 30), (2, 90), (3, 150), (4, 300), (5, 400)):
    path = os.path.join(d, "%08d-0000-4000-8000-%012d.jsonl" % (n, n))
    with open(path, "w") as f:
        f.write(json.dumps({"type": "user", "message": {"content": f"task {n}"}}) + "\n")
    os.utime(path, (now - ago, now - ago))
meta(start, CHAT, updatedAtMs=(now - 60) * 1000, title="Cursor one")
meta(start, "c2", updatedAtMs=(now - 120) * 1000, title="Cursor two")
listing("persist-list-working.txt")
panel.run_json = lambda argv, timeout=8: [] if argv[:2] == ["claude", "agents"] else None
print([(r["provider"], r["group"], r["name"]) for r in panel.collect("", "", start, {})])'
      }
      When call merged
      The output should equal "[('cursor', 'working', 'cursor-cursor-persist-probe-b79188b078-1-532758'), ('claude', 'recent', 'task 1'), ('claude', 'recent', 'task 2'), ('cursor', 'recent', 'Cursor two'), ('claude', 'recent', 'task 3'), ('claude', 'recent', 'task 4')]"
    End

    # The glyphs are the patched font's fa-claude (U+10E861) and usr-cursor-ai
    # (U+10FB00), the ones ai-commit's harness picker shows; named here for reading.
    It 'starts each row title with its provider glyph and one space'
      tagged() {
        panel_py 'import re
p = panel.Panel.__new__(panel.Panel)
p.loaded, p.expanded, p.selected_key = True, set(), "s1"
row = lambda key, provider, name: {"key": key, "id": key, "pid": None, "kind": "background", "name": name,
    "group": "idle", "pane": None, "where": "no tab", "where_kind": "none", "age": "1m", "model": None,
    "sub": "idle · /w", "facts": [], "lost": False, "provider": provider}
p.agents = [row("s1", "cursor", "probe chat"), row("s2", "claude", "fix the build")]
named = lambda t: t.replace("\U0010E861", "<claude>").replace("\U0010FB00", "<cursor>")
print({k: [hex(ord(c)) for c in v] for k, v in panel.PROVIDER_TAG.items()})
for width in (70, 40):
    lines = p.body_lines(width)[0]
    print([named(t) for t in (" ".join(re.sub(r"\x1b\[[0-9;]*m", "", line).split()) for line in lines) if "<" in named(t)])'
      }
      When call tagged
      The output should equal "{'claude': ['0x10e861', '0x20'], 'cursor': ['0x10fb00', '0x20']}
['○ <cursor> probe chat no tab 1m ▸', '○ <claude> fix the build no tab 1m ▸']
['○ <cursor> probe chat ▸', '○ <claude> fix the build ▸']"
    End

    It 'opens a running session in its pane or attached in a new tab, and a chat resumed in a new tab'
      opened() {
        panel_py "$CURSOR_HARNESS"'calls, ran = [], []
panel.mux = lambda snippet, *args, **kw: calls.append(args) or (0, "")
panel.run = lambda argv, **kw: ran.append(argv[:2]) or (0, "")
running = {"key": SESSION, "id": SESSION, "pid": None, "kind": "background", "name": "probe", "cwd": WS,
           "pane": None, "lost": False, "provider": "cursor"}
recent = dict(running, key=CHAT, id=CHAT, kind="recent")
print(panel.open_refusal(running), panel.open_agent(running, "S1"), panel.open_refusal(recent), panel.open_agent(recent, "S1"))
print(calls[0][3] == panel.CURSOR_ATTACH, calls[0][4] == SESSION, calls[0][2] == WS,
      calls[1][3] == panel.CURSOR_RESUME, calls[1][4] == CHAT)
print(panel.open_agent(dict(running, pane={"session": "S", "block": "b1", "window": "w1"}), "S1"), ran, len(calls))
seen = []
panel.subprocess.Popen = lambda argv, **kw: seen.append(json.loads(argv[3]))
panel.open_detached(recent, "S1")
print(seen[0]["provider"], seen[0]["kind"], seen[0]["key"] == CHAT)'
      }
      When call opened
      The output should equal "None None None None
True True True True True
None [['rex', 'focus']] 3
cursor recent True"
    End

    It 'attaches through cursor-bg-session --attach, holding the tab when it ends at once'
      held() {
        mkdir -p "$HOME/.local/libexec"
        printf '%s\n' '#!/bin/sh' 'echo "Could not attach $1 $2"' >"$HOME/.local/libexec/cursor-bg-session"
        chmod +x "$HOME/.local/libexec/cursor-bg-session"
        panel_py 'import subprocess
for script in (panel.CURSOR_ATTACH, panel.CURSOR_RESUME):
    print(subprocess.run(["sh", "-c", script, "sh", "x1"], input="\n", capture_output=True, text=True).stdout)'
      }
      When call held
      The output should equal "Could not attach --attach x1

cursor-bg-session --attach x1 ended at once. Press Enter to close this tab. 
Could not attach --resume x1

cursor-bg-session --resume x1 ended at once. Press Enter to close this tab. "
    End

    It 'renames a running session and changes its model among Cursor models, stops it after a confirm, and never removes a chat'
      keyed() {
        panel_py "$CURSOR_HARNESS"'p = panel.Panel.__new__(panel.Panel)
p.mode, p.start_cwd, p.message, p.message_until = "list", os.environ["HOME"], "", 0
p.dirty, p.lock, p.expanded, p.my_session = threading.Event(), threading.Lock(), set(), "session:me"
asked, did = [], []
panel.ask_float = lambda snippet, *args: asked.append((snippet, args)) or (0, "yes")
panel.kill_agent = lambda a: did.append(("kill", a["id"])) or "killed"
panel.rename_agent = lambda a, text: did.append(("rename", a["id"], text)) or "renamed"
panel.set_cursor_model = lambda a, model: did.append(("model", a["id"], model)) or "switched"
panel.open_detached = lambda a, session: did.append(("open", a["kind"]))
def settle():
    for t in threading.enumerate():
        if t is not threading.current_thread():
            t.join(5)
running = {"key": SESSION, "id": SESSION, "pid": None, "kind": "background", "name": "probe", "cwd": WS,
           "group": "idle", "pane": None, "lost": False, "model": None, "provider": "cursor"}
recent = dict(running, key=CHAT, id=CHAT, kind="recent", group="recent")
p.agents, p.selected_key = [running, recent], SESSION
p.on_key("r"); settle()
print(asked[-1][0].startswith("mux::line"), asked[-1][1], did[-1][2], p.message)
p.on_key("m"); print(p.mode, p.choices == panel.CURSOR_MODELS, p.choice)
p.on_key("2"); settle(); print(p.mode, did[-1][2], p.message)
p.on_key("ctrl+x"); settle()
print(asked[-1][0].startswith("mux::confirm --danger"), asked[-1][1], did[-1])
p.selected_key = CHAT; asked.clear(); did.clear()
for k in ("r", "m", "ctrl+x"):
    p.on_key(k); print(p.message)
print(asked, did)
print(p.on_key("enter"), did)'
      }
      When call keyed
      The output should equal "True ('probe',) yes renamed
choose True 0
list composer-2.5 switched
True ('Stop “probe”? It keeps its history.',) ('kill', 'cursor-cursor-persist-probe-b79188b078-1-532758')
Not running; open it first
Not running; open it first
Not running; a Cursor chat is kept, not removed
[] []
True [('open', 'recent')]"
    End

    It 'stops a running session with agent persist stop'
      stopped() {
        spec_sandbox
        spec_stub "$SANDBOX" agent 'echo "Stopped persistent session: $3"'
        export CURSOR_BIN="$SANDBOX/agent"
        panel_py 'print(panel.kill_agent({"provider": "cursor", "kind": "background", "id": "sess1", "pid": None}))'
        spec_stub_calls "$SANDBOX" agent
        spec_stub "$SANDBOX" agent 'echo "Cursor-managed persistent session not found: $3"' 'exit 1'
        panel_py 'print(panel.kill_agent({"provider": "cursor", "kind": "background", "id": "bogus-id", "pid": None}))'
      }
      When call stopped
      The output should equal "Stopped; its chat is kept
persist stop sess1
cursor-agent persist stop failed"
    End
  End
End
