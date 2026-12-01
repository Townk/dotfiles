--- osd/status.lua
--- One persistent status capsule for a step someone is waiting on — e.g.
--- quick-launch reaching a remote Rex host, ~12s through poppy. Unlike the
--- toast it never fades on its own: `set` shows the busy look until `clear`
--- or `fail`, and a failure stays until it is clicked.
---
--- Driven over hs.ipc, like job::hud (always -q, see common.zsh's notify):
---   hs -q -c 'require("osd.status").set("Connecting to Cruise Shell…")'
---   hs -q -c 'require("osd.status").clear()'
---   hs -q -c 'require("osd.status").fail("Rex for Mac is not connected")'
---
--- Looks like a jobs HUD capsule and sits in its top row, just left of the
--- jobs column, so the two never overlap.

local osd = require("osd")
local jobs = require("jobs")

local M = {}

--- Seconds a `set` may go without `clear`/`fail` before it reads as timed
--- out: its caller died (rex.exec's 30s kill) and nobody will clear it.
M.defaultExpiry = 45

local BUSY_ICON = "glyph:nf-md-cloud_sync"
local FAIL_ICON = "glyph:nf-md-cloud_alert"
local FAIL_BORDER = { red = 1, green = 0.35, blue = 0.35, alpha = 0.9 }
local PAD_H, PAD_V, ICON_SIZE, LABEL_SIZE, LINE_H = 14, 10, 18, 11.5, 15
local AUX_W, MAX_LINES = 30, 6

local layout = jobs.layout
local theme = osd.capsuleTheme

--- @type hs.canvas|nil
local canvas = nil
--- @type hs.timer|nil  Repaints the busy capsule's elapsed seconds.
local ticker = nil
--- @type hs.timer|nil
local expiry = nil
--- @type { kind: "busy"|"fail", text: string, started: integer }|nil
local state = nil

local function stopTimers()
	if ticker then
		ticker:stop()
		ticker = nil
	end
	if expiry then
		expiry:stop()
		expiry = nil
	end
end

local function drop()
	stopTimers()
	state = nil
	if canvas then
		canvas:delete()
		canvas = nil
	end
end

local function buildElements(w, h, lines, failed)
	local fg = theme.barOn
	local elements = {}
	local bw2 = theme.borderW / 2
	elements[#elements + 1] = {
		type = "rectangle",
		id = "capsule-bg",
		action = "strokeAndFill",
		trackMouseDown = true,
		frame = { x = bw2, y = bw2, w = w - theme.borderW, h = h - theme.borderW },
		fillColor = theme.bg,
		strokeColor = failed and FAIL_BORDER or theme.border,
		strokeWidth = theme.borderW,
		roundedRectRadii = { xRadius = layout.h / 4, yRadius = layout.h / 4 },
	}
	local icon = osd.resolveNamedIcon(failed and FAIL_ICON or BUSY_ICON)
	if type(icon) == "table" and icon.type == "glyphIcon" then
		elements[#elements + 1] = {
			type = "text",
			frame = { x = PAD_H, y = (h - ICON_SIZE) / 2, w = ICON_SIZE, h = ICON_SIZE + 4 },
			text = hs.styledtext.new(icon.char, {
				font = { name = osd.NERD_FONT_NAME, size = ICON_SIZE },
				color = failed and FAIL_BORDER or fg,
				paragraphStyle = { alignment = "center" },
			}),
		}
	end
	local contentX = PAD_H + ICON_SIZE + 10
	local textH = lines * LINE_H
	elements[#elements + 1] = {
		type = "text",
		frame = { x = contentX, y = (h - textH) / 2 - 1, w = w - contentX - PAD_H - AUX_W, h = textH + 2 },
		text = hs.styledtext.new(state.text, {
			font = { name = ".AppleSystemUIFont", size = LABEL_SIZE },
			color = fg,
			paragraphStyle = { alignment = "left", lineBreak = failed and "wordWrap" or "truncateMiddle" },
		}),
	}
	-- Busy: seconds so far, so a wait reads as alive. Failed: the ✕ that
	-- says a click dismisses it (anywhere on the capsule does).
	elements[#elements + 1] = {
		type = "text",
		frame = { x = w - PAD_H - AUX_W, y = (h - 16) / 2, w = AUX_W, h = 16 },
		text = hs.styledtext.new(failed and "✕" or string.format("%ds", os.time() - state.started), {
			font = { name = ".AppleSystemUIFont", size = failed and 13 or 12 },
			color = fg,
			paragraphStyle = { alignment = "right" },
		}),
	}
	return elements
end

local function paint()
	if not state then return end
	local failed = state.kind == "fail"
	local w = layout.w
	local lines = 1
	if failed then
		-- Wrapped height is estimated from the one-line width: getTextDrawingSize
		-- does not wrap. The 1.15 covers words pushed to the next line.
		local textW = w - (PAD_H + ICON_SIZE + 10) - PAD_H - AUX_W
		local ok, size = pcall(hs.drawing.getTextDrawingSize,
			hs.styledtext.new(state.text, { font = { name = ".AppleSystemUIFont", size = LABEL_SIZE } }))
		local textWidth = (ok and size and size.w) or (#state.text * 6.5)
		lines = math.min(MAX_LINES, math.max(1, math.ceil(textWidth * 1.15 / textW)))
	end
	local h = math.max(layout.h, 2 * PAD_V + lines * LINE_H)
	local frame = hs.screen.mainScreen():frame()
	local rect = {
		x = frame.x + frame.w - layout.margin - layout.w - layout.gap - w,
		y = frame.y + layout.margin,
		w = w,
		h = h,
	}
	if not canvas then
		canvas = hs.canvas.new(rect)
		if not canvas then return end
		canvas:behavior(hs.canvas.windowBehaviors.canJoinAllSpaces
			+ hs.canvas.windowBehaviors.stationary)
		canvas:level(hs.canvas.windowLevels.overlay)
		canvas:canvasMouseEvents(true)
		canvas:mouseCallback(function(_, event)
			if event == "mouseDown" and state and state.kind == "fail" then
				-- Defer: drop() deletes this very canvas, and deleting it from
				-- inside its own mouseCallback risks a use-after-free in AppKit.
				hs.timer.doAfter(0, drop)
			end
		end)
	else
		canvas:frame(rect)
	end
	canvas:replaceElements(buildElements(w, h, lines, failed))
	if not canvas:isShowing() then canvas:show() end
end

--- Show `text` as in progress, replacing whatever is shown. After
--- `expirySecs` (default M.defaultExpiry) without `clear`/`fail`, it fails
--- as timed out.
--- @param text string
--- @param expirySecs number|nil
function M.set(text, expirySecs)
	stopTimers()
	state = { kind = "busy", text = text or "", started = os.time() }
	paint()
	ticker = hs.timer.doEvery(1, paint)
	expiry = hs.timer.doAfter(expirySecs or M.defaultExpiry, function()
		local what = state and state.text:gsub("…$", "") or ""
		M.fail(what .. " timed out")
	end)
end

--- Show `text` as failed, replacing whatever is shown, until it is clicked.
--- @param text string
function M.fail(text)
	stopTimers()
	state = { kind = "fail", text = text or "", started = os.time() }
	paint()
end

--- Remove the capsule, whatever it shows.
function M.clear()
	drop()
end

--- What is shown: "busy" or "fail" and its text, or nil.
--- @return string|nil, string|nil
function M.current()
	if not state then return nil end
	return state.kind, state.text
end

--- Warm the glyphs: a repaint must never do cold glyph I/O (as in jobs).
function M.setup()
	osd.resolveNamedIcon(BUSY_ICON)
	osd.resolveNamedIcon(FAIL_ICON)
end

M.cleanup = drop

return M
