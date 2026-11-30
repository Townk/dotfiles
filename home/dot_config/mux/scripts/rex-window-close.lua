-- rex-window-close.lua — the watcher half of rex-window-close (see that
-- script). Run with `rex do --all` by the rex-window-close launchd service;
-- rex.on only works in a script, never in init.lua.
--
-- Every program that exits in a pane is handed to `rex-window-close
-- --after-exit`, which acts only on a pane that is still there with an
-- exit status — one opened with --keep-open (Quick Launch commands). Run
-- detached so one slow check never holds up the next event.

local HOME = os.getenv("HOME") or ""
local HELPER = HOME .. "/.config/mux/scripts/rex-window-close"
local ENV = {
  HOME = HOME,
  PATH = HOME .. "/.local/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin",
  XDG_RUNTIME_DIR = os.getenv("XDG_RUNTIME_DIR"),
  TMPDIR = os.getenv("TMPDIR"),
}

rex.on("terminal.child_exited", function(_, ev)
  if not (ev.session_id and ev.block_id) then return end
  local h, err = rex.exec.start({ HELPER, "--after-exit", ev.session_id, ev.block_id },
                                { env = ENV, detach = true })
  if h == nil then rex.log("warn", "rex-window-close: " .. tostring(err)) end
end)
