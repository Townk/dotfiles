# tests/hammerspoon_rexwin_decide_spec.sh
# rexwin's decision about a Rex window Quick Launch opened for a remote
# session, as a pure Lua module (no hs.* dependency), run headless under
# Neovim's Lua like tests/hammerspoon_jobs_classify_spec.sh.

Describe 'rexwin decide'
  MODDIR="$SHELLSPEC_PROJECT_ROOT/home/dot_config/hammerspoon/modules"

  lua() {  # lua <expression> — prints the expression's value
    printf 'package.path = "%s/?.lua;%s/?/init.lua;" .. package.path\nlocal d = require("rexwin.decide")\nprint(%s)\n' \
      "$MODDIR" "$MODDIR" "$1" > "$SHELLSPEC_TMPBASE/rexwin.lua"
    nvim --headless -u NONE -l "$SHELLSPEC_TMPBASE/rexwin.lua" 2>&1
  }
  # step <title> <misses> — "<action> <misses>"
  step() { lua "table.concat({d.decide(\"Main (box)\", $1, $2)}, \" \")"; }

  It 'keeps a window that still shows its session, whatever the tab'
    When call step '"vim notes - Main (box)"' 1
    The output should equal 'keep 0'
  End

  It 'waits out a single check without the session'
    When call step '"zsh - Main"' 0
    The output should equal 'wait 1'
  End

  It 'closes once the window has named another session for two checks'
    When call step '"zsh - Main"' 1
    The output should equal 'close 2'
  End

  It 'closes a window switched to a session no other window shows'
    When call step '"zsh - Jobs"' 1
    The output should equal 'close 2'
  End

  It 'closes a window whose session ended in place, showing its bare label'
    When call step '"Main (box)"' 1
    The output should equal 'close 2'
  End

  It 'keeps waiting while the title names no session'
    When call step '"Rex"' 5
    The output should equal 'wait 6'
  End

  It 'forgets a window whose title names no session for too long'
    When call step '""' 29
    The output should equal 'drop 30'
  End

  It 'forgets a window that is gone'
    When call step 'nil' 1
    The output should equal 'drop 0'
  End

  It 'reads the session after the last separator of a title'
    When call lua 'd.labelOf("Rex full migration - Ready - Main (box)")'
    The output should equal 'Main (box)'
  End

  # ended <label> — the window id closed when the box says <label> ended.
  ended() {
    lua "(d.ended({{id = 1, label = \"Main (box)\"}, {id = 2, label = \"Main (other)\"}, {id = 3, label = \"Proj\"}, {id = 4, label = \"Proj\"}}, \"$1\") or {}).id"
  }

  It 'closes the one window opened for a session the box says has ended'
    When call ended 'Main (other)'
    The output should equal '2'
  End

  It 'closes no window for a session it did not open one for'
    When call ended 'Main'
    The output should equal 'nil'
  End

  It 'closes neither of two windows opened for the same label'
    When call ended 'Proj'
    The output should equal 'nil'
  End

  # successor <ordered> <focused> — the window id focused once window 1 closes.
  successor() { lua "(d.successor($1, 1, $2) or {}).id"; }

  It 'hands focus on from no window that is not focused'
    When call successor '{{id = 2, standard = true}, {id = 1, standard = true}}' 2
    The output should equal 'nil'
  End

  It 'hands focus on from the only window to none'
    When call successor '{{id = 1, standard = true}}' 1
    The output should equal 'nil'
  End

  It 'skips minimized and non-standard windows'
    When call successor '{{id = 1, standard = true}, {id = 2, standard = true, minimized = true}, {id = 3, standard = false}, {id = 4, standard = true}}' 1
    The output should equal '4'
  End

  It 'hands focus to the frontmost eligible window'
    When call successor '{{id = 1, standard = true}, {id = 2, standard = true}, {id = 3, standard = true}}' 1
    The output should equal '2'
  End

  It 'hands focus on past a closing window in the middle of the order'
    When call successor '{{id = 2, standard = false}, {id = 1, standard = true}, {id = 3, standard = true}}' 1
    The output should equal '3'
  End

  It 'hands focus to no window when the app has none'
    When call successor '{}' 1
    The output should equal 'nil'
  End
End
