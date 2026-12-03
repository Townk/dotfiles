-- rexwin.closer — how a window rexwin.decide said to close gets closed, one
-- check at a time (no hs.* dependency, so the spec runs it headless).
--
-- The Accessibility close is not to be trusted: it reports success while
-- the app may ignore it, as it did right after a session switch (measured).
-- So a close is only taken as done once the window is gone. The first
-- check after the decision does nothing, letting the app finish the
-- switch; then the Accessibility close; then Rex's own
-- `client.window.close`, which acts on the app's MAIN window, so it is
-- asked for only while this window is the main one, and the window is
-- raised instead when it is not.
local M = {}

-- Attempts (Accessibility close, raise, Rex close) before giving up.
M.TRIES = 5

-- step(state, present, main) -> action, state
--   state:   nil at the decision, then what step returned
--   present: the window is still there
--   main:    it is the app's main window
-- action is "wait", "ax" (Accessibility close), "raise", "rex" (Rex's
-- close), "closed" (it is gone) or "failed" (give up).
function M.step(state, present, main)
  if not present then
    return "closed", nil
  end
  if state == nil then
    return "wait", { tries = 0 }
  end
  if state.tries >= M.TRIES then
    return "failed", nil
  end
  local tries = state.tries + 1
  if tries == 1 then
    return "ax", { tries = tries }
  end
  return main and "rex" or "raise", { tries = tries }
end

return M
