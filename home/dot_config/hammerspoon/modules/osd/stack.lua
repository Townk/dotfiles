--- osd/stack.lua
--- The right-hand column of persistent capsules — osd.status and the jobs
--- HUD — as ONE ordered stack at the top-right of the main screen, in
--- arrival order. A capsule added later sits below the ones already shown;
--- when one goes, the ones below it slide up.
---
--- Owners keep their canvases; the stack only positions them:
---   stack.place(key, canvas, h)  -- every repaint; cheap when nothing moved
---   stack.remove(key)            -- BEFORE canvas:delete()

local M = {}

--- Capsule geometry shared by every member of the stack.
M.CAPSULE_W = 300
M.CAPSULE_H = 56

local MARGIN, GAP = 12, 8
local SLIDE_SECS, SLIDE_STEP = 0.15, 1 / 60

--- @type { key: string, canvas: hs.canvas, h: number, fresh: boolean }[]
local entries = {}
--- @type hs.timer|nil
local slideTimer = nil
--- @type { canvas: hs.canvas, from: table, to: table }[]
local slides = {}
local slideStart = 0

local function stopSlide()
	if slideTimer then
		slideTimer:stop()
		slideTimer = nil
	end
	slides = {}
end

local function step()
	local t = math.min(1, (hs.timer.secondsSinceEpoch() - slideStart) / SLIDE_SECS)
	local e = 1 - (1 - t) * (1 - t)
	for _, s in ipairs(slides) do
		pcall(function()
			s.canvas:topLeft({ x = s.from.x + (s.to.x - s.from.x) * e, y = s.from.y + (s.to.y - s.from.y) * e })
		end)
	end
	if t >= 1 then stopSlide() end
end

--- Recompute every slot: new entries snap into theirs, moved ones slide.
function M.reflow()
	stopSlide()
	local frame = hs.screen.mainScreen():frame()
	local x = frame.x + frame.w - M.CAPSULE_W - MARGIN
	local y = frame.y + MARGIN
	for _, entry in ipairs(entries) do
		local to = { x = x, y = y }
		if entry.fresh then
			entry.canvas:topLeft(to)
			entry.fresh = false
		else
			local from = entry.canvas:topLeft()
			if from.x ~= to.x or from.y ~= to.y then
				slides[#slides + 1] = { canvas = entry.canvas, from = { x = from.x, y = from.y }, to = to }
			end
		end
		y = y + entry.h + GAP
	end
	if #slides > 0 then
		slideStart = hs.timer.secondsSinceEpoch()
		slideTimer = hs.timer.doEvery(SLIDE_STEP, step)
	end
end

--- Add `canvas` under `key` at the bottom of the stack, or update its height.
--- @param key string
--- @param canvas hs.canvas
--- @param h number
function M.place(key, canvas, h)
	for _, entry in ipairs(entries) do
		if entry.key == key then
			if entry.canvas == canvas and entry.h == h then return end
			entry.fresh = entry.fresh or entry.canvas ~= canvas
			entry.canvas, entry.h = canvas, h
			M.reflow()
			return
		end
	end
	entries[#entries + 1] = { key = key, canvas = canvas, h = h, fresh = true }
	M.reflow()
end

--- Take `key` out of the stack; the capsules below it slide up.
--- @param key string
function M.remove(key)
	for i, entry in ipairs(entries) do
		if entry.key == key then
			table.remove(entries, i)
			M.reflow()
			return
		end
	end
end

--- The stack's keys and frames, top to bottom.
--- @return { key: string, frame: table }[]
function M.entries()
	local out = {}
	for i, entry in ipairs(entries) do
		out[i] = { key = entry.key, frame = entry.canvas:frame() }
	end
	return out
end

function M.cleanup()
	stopSlide()
	entries = {}
end

return M
