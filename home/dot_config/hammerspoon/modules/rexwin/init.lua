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
-- says what to do with each window, and rexwin.closer how a window to close
-- gets closed. Only registered windows are touched.
--
-- The check only sees the session gone once the app shows another one in
-- the window. So the box's exit hook (rex-window-close) opens
-- hammerspoon://rexwin-close?session=<label> through the app as its shell
-- exits, and that window is closed at once; the check stays for a box whose
-- rex cannot.

local closer = require("rexwin.closer")
local decide = require("rexwin.decide")

local M = {}

local log = hs.logger.new("rexwin", "info")
local HOME = os.getenv("HOME")
local STATE = os.getenv("XDG_STATE_HOME") or (HOME .. "/.local/state")
local REGISTRY = STATE .. "/rex-window-close/windows"
local BUNDLE = "com.superlogical.rex"
local TICK_SECS = 1
-- Where the CLI is (mux/rex.zsh, _mux_rx_bin): Hammerspoon's PATH has none.
local REX_BINS = {
  HOME .. "/Library/Application Support/com.superlogical.rex/RexServer/Versions/Current/Rex Server.app/Contents/MacOS/rex",
  "/opt/homebrew/bin/rex",
  "/usr/local/bin/rex",
  HOME .. "/.local/bin/rex",
}

local watcher = nil
local timer = nil
local misses = {} -- window id -> consecutive checks without its session
local closing = {} -- window id -> rexwin.closer state
local heirs = {} -- window id -> id of the window to focus once it is gone
local tasks = {} -- running `rex do` tasks, kept from the collector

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
  closing[e.id] = nil
  heirs[e.id] = nil
  print(string.format("rexwin: %s window %d (%s)", why, e.id, e.label))
end

-- The server socket is under $XDG_RUNTIME_DIR, which Hammerspoon (a
-- launchd child) lacks: the same fallback rex-window-close uses.
local function runtimeDir()
  local dir = os.getenv("XDG_RUNTIME_DIR")
  if dir then
    return dir
  end
  local uid = hs.execute("/usr/bin/id -u"):gsub("%s+$", "")
  return (os.getenv("TMPDIR") or "/tmp/"):gsub("/$", "") .. "/runtime-" .. uid
end

-- rexClose — Rex's own close of the app's main window, through this Mac's
-- app (its label is the ComputerName). Does not wait.
local function rexClose()
  local bin
  for _, c in ipairs(REX_BINS) do
    if hs.fs.attributes(c, "mode") then
      bin = c
      break
    end
  end
  if not bin then
    print("rexwin: no rex CLI found")
    return
  end
  local task
  task = hs.task.new(bin, function(code, _, err)
    tasks[task] = nil
    if code ~= 0 then
      print(string.format("rexwin: rex close exited %d: %s", code, (err or ""):gsub("%s+$", "")))
    end
  end, { "--autostart=false", "--timeout", "3s", "-C", hs.host.localizedName(), "do", "client.window.close" })
  task:setEnvironment({
    HOME = HOME,
    PATH = "/usr/bin:/bin",
    TMPDIR = os.getenv("TMPDIR") or "/tmp/",
    XDG_RUNTIME_DIR = runtimeDir(),
  })
  tasks[task] = true
  task:start()
end

-- close(e, urgent) — one step of closing a registered window (rexwin.closer).
local function close(e, urgent)
  local w = hs.window.get(e.id)
  local main = w and w:application() and w:application():mainWindow()
  if closing[e.id] == nil then
    local ordered = {}
    for _, o in ipairs(hs.window.orderedWindows()) do
      local app = o:application()
      if app and app:bundleID() == BUNDLE then
        ordered[#ordered + 1] = { id = o:id(), standard = o:isStandard(), minimized = o:isMinimized() }
      end
    end
    local focused = hs.window.focusedWindow()
    local heir = decide.successor(ordered, e.id, focused and focused:id())
    heirs[e.id] = heir and heir.id
  end
  local action
  action, closing[e.id] = closer.step(closing[e.id], w ~= nil, main ~= nil and main:id() == e.id, urgent)
  if action == "closed" then
    local heir = heirs[e.id] and hs.window.get(heirs[e.id])
    forget(e, "closed")
    local front = hs.application.frontmostApplication()
    -- Leave focus be once the user has moved to another app.
    if heir and (hs.window.focusedWindow() == nil or (front and front:bundleID() == BUNDLE)) then
      heir:focus()
    end
  elseif action == "failed" then
    forget(e, "close failed")
  elseif action == "ax" then
    w:close()
  elseif action == "raise" then
    w:focus()
  elseif action == "rex" then
    rexClose()
  end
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
    closing = {}
    heirs = {}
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
    if closing[e.id] then
      close(e)
    else
      local action
      action, misses[e.id] = decide.decide(e.label, titles[e.id], misses[e.id])
      if action == "close" then
        close(e)
      elseif action == "drop" then
        forget(e, "forgot")
      end
    end
  end
end

local function arm()
  if not timer then
    timer = hs.timer.doEvery(TICK_SECS, tick)
  end
end

local function ended(_, params)
  local label = params and params.session
  local e = label and decide.ended(entries(), label)
  if not e then
    log.d("rexwin-close: no single window for " .. tostring(label))
    return
  end
  close(e, true)
  arm()
end

function M.setup()
  hs.fs.mkdir(STATE .. "/rex-window-close")
  hs.fs.mkdir(REGISTRY)
  watcher = hs.pathwatcher.new(REGISTRY, arm)
  watcher:start()
  hs.urlevent.bind("rexwin-close", ended)
  if #entries() > 0 then
    arm()
  end
end

function M.cleanup()
  hs.urlevent.bind("rexwin-close", nil)
  if watcher then
    watcher:stop()
    watcher = nil
  end
  stop()
  misses = {}
  closing = {}
  heirs = {}
end

M._tick = tick
M._registry = REGISTRY

return M
