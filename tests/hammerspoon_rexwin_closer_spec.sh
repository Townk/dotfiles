# tests/hammerspoon_rexwin_closer_spec.sh
# rexwin's sequence for closing a window rexwin.decide said to close, as a
# pure Lua module (no hs.* dependency), run headless under Neovim's Lua like
# tests/hammerspoon_rexwin_decide_spec.sh.

Describe 'rexwin closer'
  MODDIR="$SHELLSPEC_PROJECT_ROOT/home/dot_config/hammerspoon/modules"

  # run <checks> [urgent] — feeds closer.step one check per "<present><main>"
  # pair (1/0 each) and prints the action of each, space-separated.
  run() {
    printf 'package.path = "%s/?.lua;%s/?/init.lua;" .. package.path
local c = require("rexwin.closer")
local s, out = nil, {}
for p, m in ("%s"):gmatch("(%%d)(%%d)") do
  local a
  a, s = c.step(s, p == "1", m == "1", %s)
  out[#out + 1] = a
end
print(table.concat(out, " "))
' "$MODDIR" "$MODDIR" "$1" "${2:-false}" > "$SHELLSPEC_TMPBASE/closer.lua"
    nvim --headless -u NONE -l "$SHELLSPEC_TMPBASE/closer.lua" 2>&1
  }

  It 'waits one check, then closes through Accessibility, and is done once the window is gone'
    When call run '10 10 00'
    The output should equal 'wait ax closed'
  End

  It 'falls back to Rex'\''s close while the window is the main one'
    When call run '11 11 11 00'
    The output should equal 'wait ax rex closed'
  End

  It 'raises the window instead of closing another one through Rex'
    When call run '10 10 10 11 00'
    The output should equal 'wait ax raise rex closed'
  End

  It 'gives up after five attempts on a window that stays'
    When call run '11 11 11 11 11 11 11'
    The output should equal 'wait ax rex rex rex rex failed'
  End

  It 'is done at once when the window went before the first attempt'
    When call run '10 00'
    The output should equal 'wait closed'
  End

  It 'closes an urgent one through Accessibility without waiting'
    When call run '10 00' true
    The output should equal 'ax closed'
  End

  It 'falls back the same way for an urgent one, and gives up after five attempts'
    When call run '11 10 11 11 11 11' true
    The output should equal 'ax raise rex rex rex failed'
  End
End
