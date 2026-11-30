-- rex-pane-tint.lua — the watcher half of rex-pane-tint (see that script).
--
-- Run with `rex do --all` by the rex-pane-tint launchd service; rex.on only
-- works in a script, never in init.lua. When a pane's foreground process
-- becomes ssh, the script asks rex-pane-tint to tint it; when a tinted pane's
-- foreground is something else again (the shell is back), it is reset.
-- Only panes this run tinted are reset, so a pane is never sent an escape on
-- every command. A watcher restarted while a pane is tinted forgets it: that
-- pane keeps its tint until its next ssh ends.

local HOME = os.getenv("HOME") or ""
local HELPER = HOME .. "/.config/mux/scripts/rex-pane-tint"
local ENV = {
  HOME = HOME,
  PATH = HOME .. "/.local/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin",
  XDG_RUNTIME_DIR = os.getenv("XDG_RUNTIME_DIR"),
  TMPDIR = os.getenv("TMPDIR"),
}

local tinted = {}

local function helper(mode, pid)
  local r, err = rex.exec({ HELPER, mode, tostring(pid) }, { env = ENV, timeout = 10 })
  if r == nil then
    rex.log("warn", "rex-pane-tint " .. mode .. ": " .. tostring(err))
    return false
  end
  return r.ok and (r.stdout or ""):find("tinted", 1, true) ~= nil
end

rex.on("terminal.process_changed", function(_, ev)
  local fg = ev.foreground
  if fg == nil or fg.pid == nil then return end
  local block = ev.block_id
  if fg.name == "ssh" then
    if helper("set", fg.pid) then
      tinted[block] = true
    elseif tinted[block] then
      -- An ssh that is not a remote session (or no longer resolves): undo.
      helper("reset", fg.pid)
      tinted[block] = nil
    end
  elseif tinted[block] then
    helper("reset", fg.pid)
    tinted[block] = nil
  end
end)

rex.on("block_closed", function(_, ev)
  tinted[ev.block_id] = nil
end)
