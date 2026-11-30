# tests/rex_tab_numbers_spec.sh
# ~/.config/rex/tab-numbers.lua — numbers every Rex tab by its position. Run
# headless under Neovim's LuaJIT (Lua 5.1, as Rex's) against a fake `rex`
# table: sessions and their windows in order, each terminal's `process`
# answer, and a log of the labels the script writes. Timers fire at once.
# In the printed labels the invisible markers are shown: WJ (U+2060, after
# the number) as `|`, ZW (U+200B, ending a title the script built) as `~`.

Describe 'Rex tab numbers'
  SCRIPT="$SHELLSPEC_PROJECT_ROOT/home/dot_config/rex/tab-numbers.lua"

  # Each fixture is ONE line: shellspec splices its own lines into a
  # multi-line `When call` argument.
  # run <fixture lua> [<after lua>] — define SESSIONS (sid -> list of
  # windows {id, label, block}), PROC (block -> process answer) and TITLE
  # (block -> title answer), load the
  # script, run <after lua>, then print each session's labels in order and
  # how many labels were written.
  run_tabs() {
    {
      print -r -- 'local HOME = "/Users/u"'
      print -r -- 'SESSIONS, PROC, TITLE, WRITES, HANDLERS = {}, {}, {}, 0, {}'
      print -r -- "$1"
      cat <<'LUA'
local function find(sid) return SESSIONS[sid] end
rex = {
  on = function(name, fn) HANDLERS[name] = fn end,
  after = function(_, fn) fn(); return { cancel = function() end } end,
  call = function(m, a)
    if m == "block.method" then
      assert(a.session_id, "block.method without session_id")
      if a.method == "process" then return PROC[a.block_id] end
      if a.method == "title" then return TITLE[a.block_id] end
      return nil
    end
    if m ~= "session.list" then return nil end
    local out = {}
    for sid in pairs(SESSIONS) do out[#out + 1] = { session_id = sid } end
    table.sort(out, function(a, b) return a.session_id < b.session_id end)
    return { sessions = out }
  end,
  session = {
    view = function(a)
      local ws = find(a.session_id); if not ws then return nil end
      local out = {}
      for i, w in ipairs(ws) do out[i] = { window_id = w.id, label = w.label, focused_block_id = w.block } end
      return { session_id = a.session_id, windows = out }
    end,
    set_window_label = function(a)
      WRITES = WRITES + 1
      for _, w in ipairs(find(a.session_id)) do if w.id == a.window_id then w.label = a.label end end
      return { revision = 1 }
    end,
  },
}
dofile(SCRIPT_PATH)
LUA
      print -r -- "${2:-}"
      cat <<'LUA'
local sids = {}
for sid in pairs(SESSIONS) do sids[#sids + 1] = sid end
table.sort(sids)
for _, sid in ipairs(sids) do
  for _, w in ipairs(SESSIONS[sid]) do
    print((w.label:gsub("\226\129\160", "|"):gsub("\226\128\139", "~")))
  end
end
print("writes=" .. WRITES)
LUA
    } > "$SHELLSPEC_TMPBASE/tabs.lua"
    SCRIPT_PATH="$SCRIPT" nvim --headless -u NONE \
      -c "lua SCRIPT_PATH = os.getenv('SCRIPT_PATH')" -l "$SHELLSPEC_TMPBASE/tabs.lua" 2>&1
  }
  WJ=$'⁠' ZW=$'​'

  It 'puts each named tab'"'"'s position before its name'
    When call run_tabs 'SESSIONS["s:1"] = { {id="w1", label="editor"}, {id="w2", label="notes"} }'
    The output should equal "1|  editor
2|  notes
writes=2"
  End

  # A tab nobody named shows Rex's own title (program and directory); under
  # a label it would lose that, so the script builds the same title.
  It 'gives an unnamed tab its program and directory, ~ for home'
    When call run_tabs 'SESSIONS["s:1"] = { {id="w1", label="Window 1a2b3c4d", block="b1"} }; PROC.b1 = { home = "/Users/u", foreground = { argv0 = "-zsh", name = "zsh", cwd = "/Users/u/src/app" } }'
    The output should equal "1|  zsh ~/src/app~
writes=1"
  End

  # Dragging a tab with the mouse reorders the windows; the next pass (a
  # session_view_changed) gives every tab the number of its new place.
  It 'renumbers after a reorder, keeping each tab'"'"'s name'
    When call run_tabs "SESSIONS['s:1'] = { {id='w2', label='2${WJ} notes'}, {id='w1', label='1${WJ} editor'} }"
    The output should equal "1|  notes
2|  editor
writes=2"
  End

  # A program that titles itself (Claude Code: the conversation's name) is
  # shown by that title, as Rex shows it.
  It 'shows the title the running program set'
    When call run_tabs 'SESSIONS["s:1"] = { {id="w1", label="", block="b1"} }; PROC.b1 = { foreground = { pid = 7, name = "claude.exe", argv0 = "claude", cwd = "/x" } }; TITLE.b1 = { title = "Rex settings rollout", owner = { pid = 7, name = "claude.exe" } }'
    The output should equal "1|  Rex settings rollout~
writes=1"
  End

  It 'ignores a title an earlier program left behind'
    When call run_tabs 'SESSIONS["s:1"] = { {id="w1", label="", block="b1"} }; PROC.b1 = { foreground = { pid = 7, name = "sleep", argv0 = "sleep", cwd = "/x" } }; TITLE.b1 = { title = "stale", owner = { pid = 7, name = "sh" } }'
    The output should equal "1|  sleep /x~
writes=1"
  End

  # Rex labels the tab of a registered agent with its name (`claude`) and
  # keeps showing the agent's title under it; that label is not a chosen
  # name, or numbering it would hide the conversation's name.
  It 'treats the label Rex gives an agent tab as no name, numbered or not'
    When call run_tabs "SESSIONS['s:1'] = { {id='w1', label='claude', block='b1'}, {id='w2', label='2${WJ}  claude', block='b2'} }; PROC.b1 = { foreground = { pid = 1, name = 'bash' } }; TITLE.b1 = { title = 'one chat', owner = { pid = 1, name = 'bash' } }; PROC.b2 = { foreground = { pid = 2, name = 'bash' } }; TITLE.b2 = { title = 'two chat', owner = { pid = 2, name = 'bash' } }"
    The output should equal "1|  one chat~
2|  two chat~
writes=2"
  End

  It 'renumbers the session whose terminal retitles itself'
    When call run_tabs 'SESSIONS["s:1"] = { {id="w1", label="", block="b1"} }; PROC.b1 = { foreground = { pid = 7, name = "claude.exe" } }; TITLE.b1 = { title = "old", owner = { pid = 7, name = "claude.exe" } }' 'TITLE.b1.title = "new"; HANDLERS["terminal.title_changed"]({ session_id = "s:1" })'
    The output should equal "1|  new~
writes=2"
  End

  It 'keeps a name that only starts with a number whole'
    When call run_tabs 'SESSIONS["s:1"] = { {id="w1", label="2024 notes"} }'
    The output should equal "1|  2024 notes
writes=1"
  End

  It 'rebuilds a title it built when the directory changes'
    When call run_tabs "SESSIONS['s:1'] = { {id='w1', label='1${WJ} zsh ~/old${ZW}', block='b1'} }; PROC.b1 = { home = '/Users/u', foreground = { argv0 = 'nvim', cwd = '/Users/u/new' } }"
    The output should equal "1|  nvim ~/new~
writes=1"
  End

  It 'writes nothing when every label is already right'
    When call run_tabs "SESSIONS['s:1'] = { {id='w1', label='1${WJ}  editor'}, {id='w2', label='2${WJ}  Jobs'} }"
    The output should equal "1|  editor
2|  Jobs
writes=0"
  End

  It 'numbers each session on its own'
    When call run_tabs 'SESSIONS["s:1"] = { {id="a", label="one"} }; SESSIONS["s:2"] = { {id="b", label="Jobs"}, {id="c", label="build"} }'
    The output should equal "1|  one
1|  Jobs
2|  build
writes=3"
  End

  It 'renumbers the session an event names'
    When call run_tabs 'SESSIONS["s:1"] = { {id="w1", label="a"}, {id="w2", label="b"} }' 'local ws = SESSIONS["s:1"]; ws[1], ws[2] = ws[2], ws[1]; HANDLERS.session_view_changed({ session_id = "s:1" })'
    The output should equal "1|  b
2|  a
writes=4"
  End

  It 'falls back to "shell" when the terminal cannot say what runs in it'
    When call run_tabs 'SESSIONS["s:1"] = { {id="w1", label="", block="b1"} }'
    The output should equal "1|  shell~
writes=1"
  End

  # The launchd agent's wrapper: run the script against every session while
  # a server is up; with none, wait (REX_TAB_NUMBERS_IDLE) before exiting so
  # launchd's keep_alive never restarts it in a tight loop.
  Describe 'the agent wrapper'
    WRAP_TMPL="$SHELLSPEC_PROJECT_ROOT/home/dot_local/libexec/executable_rex-tab-numbers.tmpl"
    Include tests/exec_warm_helper.sh
    wrap_once() {
      TN_FIX="$SHELLSPEC_TMPBASE/tn-fix"; mkdir -p "$TN_FIX"
      spec_render_template "$WRAP_TMPL" "$TN_FIX/wrapper"
      spec_exec_pool_warm 1
    }
    BeforeAll 'wrap_once'
    wrap_setup() {
      spec_sandbox; TN_TMP=$SANDBOX
      print -r -- '-- script' >"$TN_TMP/tab-numbers.lua"
      spec_fake_rex "$TN_TMP" '*" do --all "*) echo "ran $*" ;;'
    }
    BeforeEach 'wrap_setup'
    wrapper() {
      env HOME="$TN_TMP/home" MUX_REX_BIN="${1-$TN_TMP/rex}" REX_TAB_NUMBERS_SCRIPT="$TN_TMP/tab-numbers.lua" \
        REX_TAB_NUMBERS_IDLE=0 sh "$TN_FIX/wrapper"
      print -r -- "rc=$?"
    }

    It 'runs the script against every session, never starting a server'
      When call wrapper
      The output should equal "ran --autostart=false do --all $TN_TMP/tab-numbers.lua
rc=0"
    End

    It 'waits, then exits, with no server'
      export STUB_SERVER=down
      run() { wrapper; spec_stub_calls "$TN_TMP" rex | grep -c ' do ' || true; }
      When call run
      The output should equal "rc=0
0"
    End

    It 'waits, then exits, when the script is not there'
      rm -f "$TN_TMP/tab-numbers.lua"
      When call wrapper
      The output should equal "rc=0"
    End

    It 'waits, then exits, on a machine without rex'
      When call wrapper "$TN_TMP/no-such-rex"
      The output should equal "rc=0"
    End
  End
End
