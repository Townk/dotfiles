-- ~/.config/rex/tab-numbers.lua — number every Rex tab by its position.
--
-- Rex has no setting to show a tab's number, and a tab shows its LABEL when
-- it has one (else a title Rex builds: the program and its directory). So
-- the number goes into the label: "3  claude". This script keeps every tab
-- of every session numbered in its current order — through new and closed
-- tabs, renames, and tabs reordered with the mouse, all of which end in a
-- `session_view_changed` — and runs for as long as the server does:
--
--   rex --autostart=false do --all ~/.config/rex/tab-numbers.lua
--
-- started and restarted by the rex-tab-numbers launchd agent
-- (~/.local/libexec/rex-tab-numbers, services.toml). Not in init.lua: the
-- configuration file is never sent events.
--
-- A tab whose label nobody chose (Rex's "Window 1a2b3c4d") would lose Rex's
-- built title under a label, so this builds the same title itself — the
-- foreground program and its directory, ~ for $HOME — and keeps it current
-- as the program or directory changes.
--
-- Two invisible characters keep the script's own text apart from a name
-- someone chose, so it is never mistaken for one — after a server restart
-- too, which keeps labels:
--   WJ  U+2060 WORD JOINER after the number: "3<WJ>  name". Only a number
--       followed by it is ours, so a label like "2024 notes" is left whole.
--   ZW  U+200B ZERO WIDTH SPACE ending a title this script built. A label
--       ending in it is rebuilt; any other label is a chosen name and kept.
-- Renaming a tab in the app keeps working: the new name gets its number.

local WJ = "\226\129\160"
local ZW = "\226\128\139"
local SEP = "  " -- between the number and the name: two spaces, for air
local MAX = 128 -- Rex's label limit, in bytes

local pending = {}

-- Labels Rex gives a tab itself when an agent registers there (the Claude
-- Code SessionStart hook runs `rex __internal session-start --agent claude`):
-- Rex keeps showing the agent's own title — the conversation's name — under
-- them. Rewritten as a chosen name they would hide it, so they are read as
-- no name at all and the tab gets its built title, which is that title.
local AGENT_LABELS = { claude = true, codex = true }

-- The chosen name in <label>, or nil when the label is not a chosen name
-- (Rex's generated default, an agent's label, empty, or a title this script
-- built).
local function chosen(label)
  label = label or ""
  -- Any run of spaces after the marker is the separator, so a label written
  -- with an older SEP is read the same and rewritten with the current one.
  local rest = label:match("^%d+" .. WJ .. " +(.*)$")
  if rest then label = rest end
  if label == "" or label:match("^Window %x%x%x%x%x%x%x%x$") then return nil end
  if AGENT_LABELS[label] then return nil end
  if label:sub(-#ZW) == ZW then return nil end
  return label
end

-- What Rex shows for a tab nobody named: the title its program set, when
-- the program running now is the one that set it (a title an earlier
-- program left behind is not used: measured, a `sleep` exec'd by the `sh`
-- that set a title showed "sleep <dir>"); else "<program> <directory>".
-- "shell" when the terminal cannot say.
-- Through `block.method` with the session named: rex.block.call takes its
-- session from the context, and a timer in a script run with --all has none
-- (measured: every built title came back "shell").
local function built_title(sid, block)
  if not block then return "shell" end
  local p = rex.call("block.method", { session_id = sid, block_id = block, method = "process" })
  local fg = type(p) == "table" and (p.foreground or p.child) or nil
  if not fg then return "shell" end
  local t = rex.call("block.method", { session_id = sid, block_id = block, method = "title" })
  if type(t) == "table" and type(t.title) == "string" and t.title ~= ""
      and type(t.owner) == "table" and t.owner.pid == fg.pid and t.owner.name == fg.name then
    return t.title
  end
  local name = (fg.argv0 or fg.name or "shell"):gsub("^%-", "")
  name = name:match("([^/]+)$") or name
  local cwd = fg.cwd
  local home = (type(p) == "table" and p.home) or os.getenv("HOME") or ""
  if cwd and home ~= "" and (cwd == home or cwd:sub(1, #home + 1) == home .. "/") then
    cwd = "~" .. cwd:sub(#home + 1)
  end
  return cwd and (name .. " " .. cwd) or name
end

-- Clip <s> to <n> bytes without cutting a UTF-8 character in two.
local function clip(s, n)
  if #s <= n then return s end
  s = s:sub(1, n)
  while #s > 0 and s:byte(#s) >= 0x80 and s:byte(#s) < 0xC0 do s = s:sub(1, -2) end
  if #s > 0 and s:byte(#s) >= 0xC0 then s = s:sub(1, -2) end
  return s
end

local function renumber(sid)
  local view = rex.session.view({ session_id = sid })
  if type(view) ~= "table" or type(view.windows) ~= "table" then return end
  for i, w in ipairs(view.windows) do
    local prefix = tostring(i) .. WJ .. SEP
    local name = chosen(w.label)
    local want
    if name then
      want = prefix .. clip(name, MAX - #prefix)
    else
      want = prefix .. clip(built_title(sid, w.focused_block_id), MAX - #prefix - #ZW) .. ZW
    end
    -- Only a change is written: the write is itself a session_view_changed,
    -- and the pass it schedules finds nothing left to do.
    if want ~= w.label then
      rex.session.set_window_label({ session_id = sid, window_id = w.window_id, label = want })
    end
  end
end

-- Events come in bursts (a drag, a new tab with its first prompt): one pass
-- per session, shortly after the last of a burst.
local function schedule(sid)
  if not sid then return end
  if pending[sid] then pending[sid]:cancel() end
  pending[sid] = rex.after(0.3, function()
    pending[sid] = nil
    renumber(sid)
  end)
end

rex.on("session_view_changed", function(ctx) schedule(ctx.session_id) end)
rex.on("terminal.process_changed", function(ctx) schedule(ctx.session_id) end)
rex.on("terminal.pwd_changed", function(ctx) schedule(ctx.session_id) end)
rex.on("terminal.title_changed", function(ctx) schedule(ctx.session_id) end)

-- Number what is already there.
local list = rex.call("session.list")
for _, s in ipairs(type(list) == "table" and list.sessions or {}) do
  schedule(s.session_id)
end
