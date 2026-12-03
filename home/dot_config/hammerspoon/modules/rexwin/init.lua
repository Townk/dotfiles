-- rexwin — closes a Rex window Quick Launch opened for a REMOTE session once
-- that session has ended in it.
--
-- The remote box cannot see this Mac's windows, and no Rex action names
-- one: `client.window.close` from the box takes whichever window is the
-- app's main one, which with windows on several hosts closed the wrong
-- window. So the decision is made here, by window id. dispatch-rex.zsh
-- (ql_rx_open_workspace_window) registers each such window as one file in
-- REGISTRY, named after the hs window id and holding "<session label>\t<ssh
-- host>". A 1 s check runs while the registry has entries; rexwin.decide
-- says what to do with each window. Only registered windows are touched. A
-- close the app refuses is tried again for a few checks, then given up.

local decide = require("rexwin.decide")

local M = {}

local STATE = os.getenv("XDG_STATE_HOME") or (os.getenv("HOME") .. "/.local/state")
local REGISTRY = STATE .. "/rex-window-close/windows"
local BUNDLE = "com.superlogical.rex"
local TICK_SECS = 1
local CLOSE_TRIES = 5

local watcher = nil
local timer = nil
local misses = {} -- window id -> consecutive checks without its session
local tries = {} -- window id -> close attempts that did not close it

local function entries()
  local out = {}
  if not hs.fs.attributes(REGISTRY, "mode") then
    return out
  end
  for name in hs.fs.dir(REGISTRY) do
    local id = tonumber(name)
    if id then
      local f = io.open(REGISTRY .. "/" .. name, "r")
      local line = f and f:read("*l") or nil
      if f then
        f:close()
      end
      local label = line and line:match("^([^\t]+)")
      if label then
        out[#out + 1] = { id = id, label = label, file = REGISTRY .. "/" .. name }
      end
    end
  end
  return out
end

local function forget(e, why)
  os.remove(e.file)
  misses[e.id] = nil
  tries[e.id] = nil
  print(string.format("rexwin: %s window %d (%s)", why, e.id, e.label))
end

local function stop()
  if timer then
    timer:stop()
    timer = nil
  end
end

local function tick()
  local list = entries()
  if #list == 0 then
    misses = {}
    tries = {}
    stop()
    return
  end
  local titles = {}
  for _, app in ipairs(hs.application.applicationsForBundleID(BUNDLE)) do
    for _, w in ipairs(app:allWindows()) do
      if w:isStandard() then
        titles[w:id()] = w:title() or ""
      end
    end
  end
  for _, e in ipairs(list) do
    local action
    action, misses[e.id] = decide.decide(e.label, titles[e.id], misses[e.id])
    if action == "close" then
      local w = hs.window.get(e.id)
      if w and w:close() then
        forget(e, "closed")
      else
        tries[e.id] = (tries[e.id] or 0) + 1
        if tries[e.id] >= CLOSE_TRIES then
          forget(e, "close failed")
        end
      end
    elseif action == "drop" then
      forget(e, "forgot")
    end
  end
end

local function arm()
  if not timer then
    timer = hs.timer.doEvery(TICK_SECS, tick)
  end
end

function M.setup()
  hs.fs.mkdir(STATE .. "/rex-window-close")
  hs.fs.mkdir(REGISTRY)
  watcher = hs.pathwatcher.new(REGISTRY, arm)
  watcher:start()
  if #entries() > 0 then
    arm()
  end
end

function M.cleanup()
  if watcher then
    watcher:stop()
    watcher = nil
  end
  stop()
  misses = {}
  tries = {}
end

M._tick = tick
M._registry = REGISTRY

return M
