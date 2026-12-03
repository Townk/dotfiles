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
  # step <title> <others> <misses> — "<action> <misses>"
  step() { lua "table.concat({d.decide(\"Main (box)\", $1, $2, $3)}, \" \")"; }

  It 'keeps a window that still shows its session, whatever the tab'
    When call step '"vim notes - Main (box)"' '{}' 1
    The output should equal 'keep 0'
  End

  It 'waits out a single check without the session'
    When call step '"zsh - Main"' '{"edit - Main"}' 0
    The output should equal 'wait 1'
  End

  It 'closes once the session is gone and the window fell back to one another window shows'
    When call step '"zsh - Main"' '{"edit - Main"}' 1
    The output should equal 'close 2'
  End

  It 'forgets, never closes, a window switched to a session no other window shows'
    When call step '"zsh - Jobs"' '{"edit - Main"}' 1
    The output should equal 'drop 2'
  End

  It 'keeps waiting while the title names no session'
    When call step '"Rex"' '{"edit - Main"}' 5
    The output should equal 'wait 6'
  End

  It 'forgets a window that is gone'
    When call step 'nil' '{"edit - Main"}' 1
    The output should equal 'drop 0'
  End

  It 'reads the session after the last separator of a title'
    When call lua 'd.labelOf("Rex full migration - Ready - Main (box)")'
    The output should equal 'Main (box)'
  End
End
