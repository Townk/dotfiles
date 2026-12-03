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
    # Grok's files under the fake HOME, never the real ~/.grok.
    unset THEME_PALETTE_JSON XDG_CACHE_HOME XDG_CONFIG_HOME GROK_HOME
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
    It 'offers a new agent the start folder, claude or grok, both agents model choices and an empty prompt'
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
~/p ['claude', 'grok'] ['default', 'fable', 'opus', 'sonnet', 'haiku', 'grok-4.7', 'claude-opus-5-5', 'claude-sonnet-5-5', 'gpt-6.2-sol', 'gemini-4-neon'] 6"
    End

    It 'reads the form answer: ~ expanded, claude by default, default as no model, the prompt kept whole'
      parsed() {
        panel_py 'got, error = panel.parse_new_agent(json.dumps({"cwd": "~", "model": "default", "prompt": "a \"b\"\nc"}))
print(got["cwd"] == os.path.abspath(os.environ["HOME"]), got["provider"], got["model"], repr(got["prompt"]), error)
print(panel.new_agent_argv(got["prompt"], got["model"]))
print(panel.parse_new_agent(json.dumps({"cwd": "~", "provider": "grok"}))[0]["provider"])'
      }
      When call parsed
      The output should equal "True claude None 'a \"b\"\\nc' None
['claude', '--bg', '--', 'a \"b\"\\nc']
grok"
    End

    # grok -m takes only Grok's full model names, and claude only its families.
    It 'refuses a model the chosen agent does not have'
      mismatched() {
        panel_py 'print(panel.parse_new_agent(json.dumps({"cwd": "~", "provider": "grok", "model": "opus"}))[1])
print(panel.parse_new_agent(json.dumps({"cwd": "~", "provider": "claude", "model": "grok-4.7"}))[1])
print(panel.parse_new_agent(json.dumps({"cwd": "~", "provider": "grok", "model": "grok-4.7"}))[0]["model"])'
      }
      When call mismatched
      The output should equal "grok has no opus model; pick default or one of grok-4.7, claude-opus-5-5, claude-sonnet-5-5, gpt-6.2-sol, gemini-4-neon
claude has no grok-4.7 model; pick default or one of fable, opus, sonnet, haiku
grok-4.7"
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

    # The folder trust question is a security gate: the panel never answers
    # it for the person.
    It 'starts a new Grok session with grok, in the folder and on the model asked for'
      tab() {
        panel_py 'calls = []
panel.mux = lambda snippet, *args, **kw: calls.append((snippet, args)) or (0, "")
print(panel.new_agent({"cwd": "/w", "provider": "grok", "model": "grok-4.7", "prompt": "-v broke"}, "session:me"))
snippet, args = calls[0]
print(args[1], args[2], args[3] == panel.GROK_START, "grok \"$@\"" in args[3], args[4:])'
      }
      When call tab
      The output should equal "None
grok /w True True ('--model', 'grok-4.7', '--', '-v broke')"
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
      The output should equal "['No agents running', 'Any claude or grok you start in a tab shows up here.', 'N starts a background agent', 'RECENT', '○ <claude> fix the build 2h ▸', 'not running · /w']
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

  # Grok sessions, read from files written where Grok keeps them under the fake
  # HOME: active_sessions.json, and each session's meta.json, model and
  # session.sqlite (a key-value table whose values include each message as JSON).
  Describe 'Grok sessions'
    # A HOME of its own for each example: the sessions one writes are not the next one's.
    grok_home() {
      spec_sandbox grok-home
      export HOME="$SANDBOX"
    }
    BeforeEach grok_home

    GROK_HARNESS='import sqlite3, tempfile, threading, time
SID = lambda n: "%08d-0000-4000-8000-%012d" % (n, n)
def session(sid, cwd, msgs=(), model="", headless=False, **meta):
    d = os.path.join(panel.GROK_SESSIONS, sid)
    os.makedirs(d, exist_ok=True)
    m = dict({"sessionId": sid, "createdAtMs": time.time() * 1000 - 120_000}, **meta)
    if cwd:
        m["workspacePaths"] = [cwd]
    with open(os.path.join(d, "meta.json"), "w") as f:
        json.dump(m, f)
    if model:
        with open(os.path.join(d, "grok-session-model"), "w") as f:
            f.write(model + "\n")
    if headless:
        open(os.path.join(d, "grok-headless"), "w").close()
    db = sqlite3.connect(os.path.join(d, "session.sqlite"))
    db.execute("CREATE TABLE cursorDiskKV (key TEXT, value BLOB)")
    for i, (role, text) in enumerate(msgs):
        value = text if isinstance(text, bytes) else json.dumps(
            {"role": role, "content": [{"type": "text", "text": text}]}).encode()
        db.execute("INSERT INTO cursorDiskKV VALUES (?, ?)", (str(i), value))
    db.commit()
    db.close()
ask = lambda text: ("user", "<timestamp>Thursday, Dec 3, 2026</timestamp>\n<user_query>\n" + text + "\n</user_query>")
def active(*entries):
    os.makedirs(panel.GROK_HOME, exist_ok=True)
    with open(panel.GROK_ACTIVE, "w") as f:
        json.dump([{"session_id": s, "pid": p, "cwd": c, "opened_at": "x"} for s, p, c in entries], f)
panel.run_json = lambda argv, timeout=8: None
'

    # A Grok session's tab, drawn as `rex capture` showed a real one: the
    # conversation's own ❯ lines, then the prompt boxed in │ … │. Enter runs
    # /rename and /model as Grok does, writing meta.json and grok-session-model;
    # log is what was sent.
    GROK_TERM='class Term:
    def __init__(self, sid, draft=""):
        self.sid, self.draft, self.typed, self.log = sid, draft, "", []
    def screen(self):
        rule = "─" * 44
        return "\n".join(["     ❯ an earlier question", "     an answer", "  ╭" + rule + "╮",
                          "  │ ❯ " + (self.draft + self.typed).ljust(42) + "│", "  ╰" + rule + "╯", "  Shift+Tab:mode"])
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
        line, self.typed = self.draft + self.typed, ""
        d = os.path.join(panel.GROK_SESSIONS, self.sid)
        if line.startswith("/rename "):
            with open(os.path.join(d, "meta.json"), "w") as f:
                json.dump(dict(panel.grok_meta(self.sid), title=line[8:]), f)
        elif line.startswith("/model ") and line[7:] in panel.GROK_MODELS:
            with open(os.path.join(d, "grok-session-model"), "w") as f:
                f.write(line[7:])
def bs(log):
    n = log.count("backspace")
    return [x for x in log if x != "backspace"] + [f"{n} backspaces"]
ROW = {"key": SID(1), "id": SID(1), "pid": 7, "kind": "interactive", "name": "old", "cwd": "/w",
       "group": "idle", "pane": {"block": "b1"}, "lost": False, "model": None, "provider": "grok"}
'

    It 'reads what a Grok prompt holds, and not the conversation lines above it'
      prompts() {
        panel_py "$GROK_HARNESS$GROK_TERM"'t = Term(SID(1))
print(repr(panel.grok_prompt_text(t.screen())))
t.typed = "/model grok-4.7"
print(repr(panel.grok_prompt_text(t.screen())))
print(panel.grok_prompt_text("     ❯ an earlier question"), panel.grok_prompt_text("❯ a Claude prompt"))'
      }
      When call prompts
      The output should equal "''
'/model grok-4.7'
None None"
    End

    It 'reads the messages of a session: what was typed, unwrapped, and the last reply'
      facts() {
        panel_py "$GROK_HARNESS"'session(SID(1), "/w", [("system", "rules"), ("user", "<user_info>context Grok adds</user_info>"),
    ask("first task"), ("assistant", "on it"), ("tool", "ran"), ("user", b"{\"role\": broken"),
    ask("  second\n task "), ("assistant", ""), ("assistant", "done  here")])
cache = {}
print(panel.grok_entry(SID(1), cache))
print(len(cache), panel.grok_entry(SID(1), cache) is list(cache.values())[0])
print(panel.grok_entry(SID(9), cache))'
      }
      When call facts
      The output should equal "{'first': 'first task', 'asked': 'second task', 'said': 'done here'}
1 True
{'first': '', 'asked': '', 'said': ''}"
    End

    It 'files a session by its pane status: NEEDS YOU when blocked, saying for what'
      grouped() {
        panel_py 'for status in ({"state": "blocked", "kind": "permission"}, {"state": "blocked", "kind": "question"},
               {"state": "blocked"}, {"state": "working", "msg": "x"}, {"state": "done"}, {"state": "idle"}, None):
    print(panel.grok_group(status))'
      }
      When call grouped
      The output should equal "('blocked', 'Your permission')
('blocked', 'An answer from you')
('blocked', 'Your reply')
('working', None)
('idle', None)
('idle', None)
('idle', None)"
    End

    It 'takes the Grok CLI by its name or the agent-host binary it runs as'
      When call panel_py 'print([panel.is_grok(w) for w in ("grok", "/Users/u/.local/bin/grok", "/x/agent-host-2.0.9-macos-aarch64", "agent", "groks")])'
      The output should equal "[True, True, True, False, False]"
    End

    It 'lists a running session with its pane, its title or first prompt, its model, and what it is doing'
      running() {
        panel_py "$GROK_HARNESS"'session(SID(1), "/w/a", [ask("fix the build"), ("assistant", "fixed")], model="grok-4.7", title="Build fix")
session(SID(2), "/w/a", [ask("look at the logs")], model="claude-opus-5-5")
session(SID(3), "/w/a")
session(SID(4), "/w/a", [ask("scripted")], headless=True)
session(SID(5), "/w/a", [ask("its pid is not grok")])
active((SID(1), 101, "/w/a"), (SID(2), 102, "/w/a"), (SID(3), 103, "/w/a"), (SID(4), 104, "/w/a"),
       (SID(5), 105, "/w/a"), (SID(6), 106, "/w/a"))
panel.process_table = lambda: {101: (1, "grok"), 102: (1, "/x/agent-host-2.0.9 --resume y"), 103: (1, "grok"),
                               104: (1, "grok -p scripted"), 105: (1, "vim")}
panes = [{"block": "b1", "window": "w1", "session": "S", "session_label": "Main", "tab": 2, "pid": 90,
          "tree": [(90, "zsh"), (101, "grok")]}]
statuses = {"b1": {"state": "working", "msg": "Waiting for response…"}}
panel.pane_status = lambda pane: statuses.get((pane or {}).get("block"))
live, recent = panel.grok_rows("S", "w0", "/w/a", {}, panes)
for r in live:
    print(r["name"], r["group"], r["kind"], r["pid"], r["model"], r["where"], r["provider"], r["age"], r["sub"])
print(live[0]["facts"])
print(live[0]["key"] == live[0]["id"] == SID(1), live[1]["pane"], [r["name"] for r in recent])'
      }
      When call running
      The output should equal "Build fix working interactive 101 ('other', 'grok-4.7') tab 2 grok 2m Waiting for response… · /w/a
look at the logs idle interactive 102 ('high', 'opus 5.5') no tab grok 2m idle · /w/a
00000003 idle interactive 103 None no tab grok 2m idle · /w/a
[('now', 'Waiting for response…'), ('asked', 'fix the build'), ('said', 'fixed'), ('model', 'grok-4.7'), ('kind', 'Grok session in a terminal (pid 101)'), ('folder', '/w/a')]
True None ['its pid is not grok']"
    End

    It 'files a session waiting on a prompt under NEEDS YOU, saying so'
      blocked() {
        panel_py "$GROK_HARNESS"'session(SID(1), "/w")
panel.pane_status = lambda pane: {"state": "blocked", "kind": "permission", "msg": "Trust this folder?"}
row = panel.grok_row(SID(1), "/w", 7, {"block": "b1", "window": "w1", "session": "S", "tab": 1}, {}, "S", "w1")
print(row["group"], row["facts"][0], row["sub"], row["where"])'
      }
      When call blocked
      The output should equal "blocked ('needs', 'Your permission', 'warn') waiting for you · /w this tab"
    End

    It 'has no Grok rows when Grok has never run, or its list is unreadable'
      none() {
        panel_py "$GROK_HARNESS"'print(panel.grok_rows("S", "w", "/w", {}, []))
os.makedirs(panel.GROK_HOME)
open(panel.GROK_ACTIVE, "w").write("{not json")
print(panel.grok_rows("S", "w", "/w", {}, []))'
      }
      When call none
      The output should equal "([], [])
([], [])"
    End

    It 'lists the start folder sessions that are not running, newest first, titled by meta or first prompt'
      recents() {
        panel_py "$GROK_HARNESS"'start = os.path.join(tempfile.mkdtemp(), "ws")
os.makedirs(start)
os.symlink(start, start + "-link")
real = os.path.realpath(start)
now = time.time() * 1000
session(SID(1), real, [ask("asked first"), ("assistant", "OK")], model="grok-4.7", title="Titled", updatedAtMs=now - 60_000)
session(SID(2), real, [ask("untitled one")], updatedAtMs=now - 120_000)
session(SID(3), real, [], updatedAtMs=now - 10_000)
session(SID(4), None, [ask("a subagent")], updatedAtMs=now - 10_000)
session(SID(5), real, [ask("running now")], updatedAtMs=now - 10_000)
session(SID(6), real, [ask("archived")], updatedAtMs=now - 10_000, isArchived=True)
session(SID(7), real, [ask("scripted")], updatedAtMs=now - 10_000, headless=True)
session(SID(8), "/elsewhere", [ask("another folder")], updatedAtMs=now - 10_000)
session(SID(9), real, [ask("never updated")], createdAtMs=now - 900_000)
rows = panel.grok_recent(start + "-link", {SID(5)}, {})
print([r["name"] for r in rows])
r = rows[0]
print(r["provider"], r["group"], r["kind"], r["key"] == r["id"] == SID(1), r["cwd"] == real, r["age"], r["model"],
      r["pane"], r["lost"], r["sub"] == "not running · " + real, r["at"] == now - 60_000)
print(r["facts"][:2], r["facts"][3])
print(len(panel.grok_recent(start, set(), {}, limit=2)))'
      }
      When call recents
      The output should equal "['Titled', 'untitled one', 'never updated']
grok recent recent True True 60s ('other', 'grok-4.7') None False True True
[('said', 'OK'), ('model', 'grok-4.7')] ('kind', 'Grok session, not running; Enter reopens it in a new tab')
2"
    End

    It 'interleaves Claude and Grok RECENT rows by recency, five in all, after the running ones'
      merged() {
        panel_py "$GROK_HARNESS"'start = "/w/mixed"
now = time.time()
d = os.path.join(panel.CLAUDE, "projects", panel.project_slug(start))
os.makedirs(d)
for n, ago in ((1, 30), (2, 90), (3, 150), (4, 300), (5, 400)):
    path = os.path.join(d, "%08d-0000-4000-8000-%012d.jsonl" % (n, n))
    with open(path, "w") as f:
        f.write(json.dumps({"type": "user", "message": {"content": f"task {n}"}}) + "\n")
    os.utime(path, (now - ago, now - ago))
session(SID(11), start, [ask("x")], title="Grok one", updatedAtMs=(now - 60) * 1000)
session(SID(12), start, [ask("x")], title="Grok two", updatedAtMs=(now - 120) * 1000)
session(SID(13), start, [ask("x")], title="Grok live")
active((SID(13), 4242, start))
panel.process_table = lambda: {4242: (1, "grok")}
panel.run_json = lambda argv, timeout=8: [] if argv[:2] == ["claude", "agents"] else None
print([(r["provider"], r["group"], r["name"]) for r in panel.collect("", "", start, {})])'
      }
      When call merged
      The output should equal "[('grok', 'idle', 'Grok live'), ('claude', 'recent', 'task 1'), ('grok', 'recent', 'Grok one'), ('claude', 'recent', 'task 2'), ('grok', 'recent', 'Grok two'), ('claude', 'recent', 'task 3')]"
    End

    # The glyphs are the patched font's fa-claude (U+10E861) and fa-robot
    # (U+F544): the font has no Grok logo. Named here for reading.
    It 'starts each row title with its provider glyph and one space'
      tagged() {
        panel_py 'import re
p = panel.Panel.__new__(panel.Panel)
p.loaded, p.expanded, p.selected_key = True, set(), "s1"
row = lambda key, provider, name: {"key": key, "id": key, "pid": None, "kind": "background", "name": name,
    "group": "idle", "pane": None, "where": "no tab", "where_kind": "none", "age": "1m", "model": None,
    "sub": "idle · /w", "facts": [], "lost": False, "provider": provider}
p.agents = [row("s1", "grok", "probe session"), row("s2", "claude", "fix the build")]
named = lambda t: t.replace("\U0010E861", "<claude>").replace("\uF544", "<grok>")
print({k: [hex(ord(c)) for c in v] for k, v in panel.PROVIDER_TAG.items()})
for width in (70, 40):
    lines = p.body_lines(width)[0]
    print([named(t) for t in (" ".join(re.sub(r"\x1b\[[0-9;]*m", "", line).split()) for line in lines) if "<" in named(t)])'
      }
      When call tagged
      The output should equal "{'claude': ['0x10e861', '0x20'], 'grok': ['0xf544', '0x20']}
['○ <grok> probe session no tab 1m ▸', '○ <claude> fix the build no tab 1m ▸']
['○ <grok> probe session ▸', '○ <claude> fix the build ▸']"
    End

    It 'focuses a running session in its pane, refuses one outside Rex, and resumes a recent one in a new tab'
      opened() {
        panel_py "$GROK_HARNESS"'calls, ran = [], []
panel.mux = lambda snippet, *args, **kw: calls.append(args) or (0, "")
panel.run = lambda argv, **kw: ran.append(argv[:2]) or (0, "")
running = {"key": SID(1), "id": SID(1), "pid": 7, "kind": "interactive", "name": "probe", "cwd": "/w",
           "pane": None, "lost": False, "provider": "grok"}
recent = dict(running, key=SID(2), id=SID(2), pid=None, kind="recent")
print(panel.open_refusal(running))
print(panel.open_refusal(recent), panel.open_agent(recent, "S1"), calls[0][3] == panel.GROK_RESUME,
      calls[0][4] == SID(2), calls[0][2] == "/w")
print(panel.open_agent(dict(running, pane={"session": "S", "block": "b1", "window": "w1"}), "S1"), ran, len(calls))
seen = []
panel.subprocess.Popen = lambda argv, **kw: seen.append(json.loads(argv[3]))
panel.open_detached(recent, "S1")
print(seen[0]["provider"], seen[0]["kind"], seen[0]["key"] == SID(2))'
      }
      When call opened
      The output should equal "That session runs outside Rex, so there is no tab to focus
None None True True True
None [['rex', 'focus']] 2
grok recent True"
    End

    It 'resumes and starts through grok, holding the tab when it ends at once'
      held() {
        spec_sandbox
        spec_stub "$SANDBOX" grok 'echo "grok refused: $*"' 'exit 1'
        spec_path_prepend "$SANDBOX"
        panel_py 'import subprocess
for script, args in ((panel.GROK_RESUME, ["x1"]), (panel.GROK_START, ["--model", "grok-4.7", "--", "-v go"])):
    print(subprocess.run(["sh", "-c", script, "sh", *args], input="\n", capture_output=True, text=True).stdout)'
        spec_stub_calls "$SANDBOX" grok
      }
      When call held
      The output should equal "grok refused: --resume x1

grok --resume x1 ended at once. Press Enter to close this tab. 
grok refused: --model grok-4.7 -- -v go

grok ended at once. Press Enter to close this tab. 
--resume x1
--model grok-4.7 -- -v go"
    End

    It 'renames a session in its tab with /rename, checked against the meta.json title'
      renamed() {
        panel_py "$GROK_HARNESS$GROK_TERM"'session(SID(1), "/w", title="old")
t = Term(SID(1)); panel.run = t.run
print(panel.rename_agent(ROW, "panel rename"), panel.grok_meta(SID(1))["title"], t.log)
t = Term(SID(1), draft="half a thought"); panel.run = t.run
said = panel.rename_agent(ROW, "x")
print(repr(t.draft + t.typed), bs(t.log), said == panel.DRAFT, panel.grok_meta(SID(1))["title"])
print("no tab:", panel.rename_agent(dict(ROW, pane=None), "x"))
print("blocked:", panel.rename_agent(dict(ROW, group="blocked"), "x"))'
      }
      When call renamed
      The output should equal "Renamed to panel rename panel rename ['send /rename panel rename', 'enter']
'half a thought' ['send /rename x', '9 backspaces'] True panel rename
no tab: It runs outside Rex, so it cannot be reached from here
blocked: It is waiting on a prompt; answer that first, then rename"
    End

    It 'switches a model with /model NAME, checked against grok-session-model'
      switched() {
        panel_py "$GROK_HARNESS$GROK_TERM"'session(SID(1), "/w", model="claude-opus-5-5")
t = Term(SID(1)); panel.run = t.run
print(panel.set_grok_model(ROW, "grok-4.7"), "|", panel.grok_model(SID(1)), t.log)
t = Term(SID(1), draft="half"); panel.run = t.run
said = panel.set_grok_model(ROW, "gpt-6.2-sol")
print(said == panel.DRAFT, "|", panel.grok_model(SID(1)), repr(t.draft + t.typed), bs(t.log))
panel.grok_confirm = lambda check, seconds: check()
t = Term(SID(1)); panel.run = t.run
print(panel.set_grok_model(ROW, "no-such-model"), "|", panel.grok_model(SID(1)))
print("no tab:", panel.set_grok_model(dict(ROW, pane=None), "grok-4.7"))
print("blocked:", panel.set_grok_model(dict(ROW, group="blocked"), "grok-4.7"))'
      }
      When call switched
      The output should equal "Now on grok-4.7; Grok keeps it as the default for new sessions too | grok-4.7 ['send /model grok-4.7', 'enter']
True | grok-4.7 'half' ['send /model gpt-6.2-sol', '18 backspaces']
Asked for no-such-model, but the session did not confirm it; look at the session | grok-4.7
no tab: It runs outside Rex, so it cannot be reached from here
blocked: It is waiting on a prompt; answer that first, then change the model"
    End

    It 'offers Grok models in the chooser, each with its number and tier colour'
      chooser() { panel_py 'print(" ".join(f"{style}={text.strip()}" for style, text in panel.model_chooser(1, panel.GROK_MODELS) if text.strip() and not style.startswith("cap-")))'; }
      When call chooser
      The output should equal "link=Model: tier-other=1 grok-4.7 pill-high=2 claude-opus-5-5 tier-mid=3 claude-sonnet-5-5 tier-other=4 gpt-6.2-sol tier-other=5 gemini-4-neon"
    End

    It 'renames a running session and changes its model among Grok models, stops it after a confirm, and never removes a recent one'
      keyed() {
        panel_py "$GROK_HARNESS"'session(SID(1), "/w", model="claude-opus-5-5")
p = panel.Panel.__new__(panel.Panel)
p.mode, p.start_cwd, p.message, p.message_until = "list", os.environ["HOME"], "", 0
p.dirty, p.lock, p.expanded, p.my_session = threading.Event(), threading.Lock(), set(), "session:me"
asked, did = [], []
panel.ask_float = lambda snippet, *args: asked.append((snippet, args)) or (0, "yes")
panel.kill_agent = lambda a: did.append(("kill", a["id"])) or "killed"
panel.rename_agent = lambda a, text: did.append(("rename", a["id"], text)) or "renamed"
panel.set_grok_model = lambda a, model: did.append(("model", a["id"], model)) or "switched"
panel.open_detached = lambda a, session: did.append(("open", a["kind"]))
def settle():
    for t in threading.enumerate():
        if t is not threading.current_thread():
            t.join(5)
running = {"key": SID(1), "id": SID(1), "pid": 7, "kind": "interactive", "name": "probe", "cwd": "/w",
           "group": "idle", "pane": {"block": "b1"}, "lost": False, "model": ("high", "opus 5.5"), "provider": "grok"}
recent = dict(running, key=SID(2), id=SID(2), pid=None, kind="recent", group="recent", pane=None)
p.agents, p.selected_key = [running, recent], SID(1)
p.on_key("r"); settle()
print(asked[-1][0].startswith("mux::line"), asked[-1][1], did[-1][2], p.message)
p.on_key("m"); print(p.mode, p.choices == panel.GROK_MODELS, p.choice)
p.on_key("1"); settle(); print(p.mode, did[-1][2], p.message)
p.on_key("ctrl+x"); settle()
print(asked[-1][0].startswith("mux::confirm --danger"), asked[-1][1], did[-1] == ("kill", SID(1)))
p.selected_key = SID(2); asked.clear(); did.clear()
for k in ("r", "m", "ctrl+x"):
    p.on_key(k); print(p.message)
print(asked, did)
print(p.on_key("enter"), did)'
      }
      When call keyed
      The output should equal "True ('probe',) yes renamed
choose True 1
list grok-4.7 switched
True ('Stop “probe”? It keeps its history.',) True
Not running; open it first
Not running; open it first
Not running; a Grok session is kept, not removed
[] []
True [('open', 'recent')]"
    End

    It 'stops a running session with SIGTERM to its pid'
      stopped() {
        panel_py 'import subprocess
child = subprocess.Popen(["sleep", "30"])
print(panel.kill_agent({"provider": "grok", "kind": "interactive", "id": "s1", "pid": child.pid}))
print(child.wait(5) == -15)
print(panel.kill_agent({"provider": "grok", "kind": "interactive", "id": "s1", "pid": child.pid}))'
      }
      When call stopped
      The output should equal "Stopped; resume it with grok --resume
True
Could not stop it: No such process"
    End
  End
End
