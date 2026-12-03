-- rexwin.decide — what to do with a Rex window Quick Launch opened for a
-- remote session, from window titles alone (no hs.* dependency, so the
-- spec runs it headless).
--
-- A Rex window title is "<tab> - <session label>". When the remote
-- session's last shell exits, Rex shows another session in that window,
-- in practice one another window already shows. That is the one case the
-- window is closed. A window switched to a session no other window shows
-- was repurposed by the user: it is forgotten, never closed.

local M = {}

-- Consecutive checks without the session's suffix before acting: a title
-- can blink while a tab is renamed or the host reconnects.
M.MISSES = 2

local function shows(title, label)
  local suffix = " - " .. label
  return title:sub(-#suffix) == suffix
end

-- The session label a title names: everything after its last " - ".
function M.labelOf(title)
  return title and title:match("^.* %- (.-)$") or nil
end

-- decide(label, title, others, misses) -> action, misses
--   label:  the remote session the window was opened for
--   title:  the window's title now, nil when the window is gone
--   others: the titles of every other Rex window
--   misses: consecutive checks so far without the suffix
-- action is "keep" (shows it), "wait" (not yet sure), "close", or "drop"
-- (stop tracking the window, leave it be).
function M.decide(label, title, others, misses)
  if title == nil then
    return "drop", 0
  end
  if shows(title, label) then
    return "keep", 0
  end
  misses = (misses or 0) + 1
  if misses < M.MISSES then
    return "wait", misses
  end
  local now = M.labelOf(title)
  if now == nil then
    return "wait", misses
  end
  for _, other in ipairs(others or {}) do
    if shows(other, now) then
      return "close", misses
    end
  end
  return "drop", misses
end

return M
