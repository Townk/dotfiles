-- rexwin.decide — what to do with a Rex window Quick Launch opened for a
-- remote session, from its title, or from the box saying its session ended
-- (no hs.* dependency, so the spec runs it headless).
--
-- A Rex window title is "<tab> - <session label>"; a session with no tabs
-- left shows its bare label. The window was opened for that one remote
-- session, so once its title names another session, or the session's bare
-- label (it ended in place, empty), the session is gone from it: the
-- window is closed. Closing a window ends no session.
local M = {}

-- Consecutive checks without the session's suffix before closing: a title
-- can blink while a tab is renamed or the host reconnects.
M.MISSES = 2

-- Consecutive checks without the session's suffix, and naming no other
-- session, before the window is forgotten (left open).
M.PATIENCE = 30

local function shows(title, label)
  local suffix = " - " .. label
  return title:sub(-#suffix) == suffix
end

-- The session label a title names: everything after its last " - ".
function M.labelOf(title)
  return title and title:match("^.* %- (.-)$") or nil
end

-- decide(label, title, misses) -> action, misses
--   label:  the remote session the window was opened for
--   title:  the window's title now, nil when the window is gone
--   misses: consecutive checks so far without the suffix
-- action is "keep" (shows it), "wait" (not yet sure), "close", or "drop"
-- (stop tracking the window, leave it be).
function M.decide(label, title, misses)
  if title == nil then
    return "drop", 0
  end
  if shows(title, label) then
    return "keep", 0
  end
  misses = (misses or 0) + 1
  local now = M.labelOf(title)
  if title == label or (now ~= nil and now ~= label) then
    return misses >= M.MISSES and "close" or "wait", misses
  end
  return misses >= M.PATIENCE and "drop" or "wait", misses
end

-- ended(entries, label) -> the registry entry of the one window opened for
-- the session the box said has ended, or nil. A label names one box's
-- session ("Main (<host>)" by default), but a workspace's own rex_session
-- may repeat on two boxes, and the box knows no host the registry would: two
-- windows for the label close neither, and are left to decide.
function M.ended(entries, label)
  local found
  for _, e in ipairs(entries) do
    if e.label == label then
      if found then
        return nil
      end
      found = e
    end
  end
  return found
end

-- successor(ordered, closingId, focusedId) -> the window to focus once the
-- closing one is gone, or nil. ordered lists the app's windows front to
-- back as {id =, standard =, minimized =}; only a focused closing window
-- hands focus on, to the frontmost other standard, unminimized one.
function M.successor(ordered, closingId, focusedId)
  if focusedId ~= closingId then
    return nil
  end
  for _, w in ipairs(ordered) do
    if w.id ~= closingId and w.standard and not w.minimized then
      return w
    end
  end
  return nil
end

return M
