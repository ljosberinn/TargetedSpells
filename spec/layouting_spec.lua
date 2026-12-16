---@diagnostic disable: undefined-global, undefined-field

local b = require("spec.bootstrap")
local Private = b.Private
local Enum = Private.Enum

describe("CollectLayoutingArguments", function()
	it("horizontal + grow start: orientation, axes, and anchor points", function()
		local r = Private.Utils.CollectLayoutingArguments(Enum.Direction.Horizontal, Enum.Grow.Start, 48, 48, 2)
		assert.equals("HORIZONTAL", r.orientation)
		assert.equals(50, r.x) -- width + gap
		assert.equals(48, r.y) -- height
		assert.equals("LEFT", r.originPoint)
		assert.equals("RIGHT", r.relativePoint)
		assert.is_true(r.isHorizontal)
		assert.is_false(r.isGrowEnd)
	end)

	it("horizontal + grow end: anchor points are flipped", function()
		local r = Private.Utils.CollectLayoutingArguments(Enum.Direction.Horizontal, Enum.Grow.End, 48, 48, 2)
		assert.equals("RIGHT", r.originPoint)
		assert.equals("LEFT", r.relativePoint)
		assert.is_true(r.isGrowEnd)
	end)

	it("vertical + grow start: orientation, axes, and anchor points", function()
		local r = Private.Utils.CollectLayoutingArguments(Enum.Direction.Vertical, Enum.Grow.Start, 48, 30, 4)
		assert.equals("VERTICAL", r.orientation)
		assert.equals(34, r.x) -- height + gap
		assert.equals(48, r.y) -- width
		assert.equals("BOTTOM", r.originPoint)
		assert.equals("TOP", r.relativePoint)
		assert.is_false(r.isHorizontal)
		assert.is_false(r.isGrowEnd)
	end)

	it("vertical + grow end: anchor points are flipped", function()
		local r = Private.Utils.CollectLayoutingArguments(Enum.Direction.Vertical, Enum.Grow.End, 48, 30, 4)
		assert.equals("TOP", r.originPoint)
		assert.equals("BOTTOM", r.relativePoint)
		assert.is_true(r.isGrowEnd)
	end)

	it("gap contributes to x for both directions", function()
		local horiz = Private.Utils.CollectLayoutingArguments(Enum.Direction.Horizontal, Enum.Grow.Start, 100, 50, 10)
		assert.equals(110, horiz.x)

		local vert = Private.Utils.CollectLayoutingArguments(Enum.Direction.Vertical, Enum.Grow.Start, 100, 50, 10)
		assert.equals(60, vert.x)
	end)
end)

-- AdjustLayout does two separable jobs per frame: bind the frame to its group's "spine"
-- (Bar size/orientation/fill + the frame↔Bar↔container parenting), and anchor it in the
-- chain. Only the second changes when a sibling comes or goes, so the first is stamped and
-- skipped — these tests pin down exactly when the stamp must give way (ISSUE-103 item 5).
describe("AdjustLayout", function()
	local function makeFrame()
		local statusBarTexture = { name = "statusBarTexture" }
		local frame = {
			binds = 0,
			anchors = 0,
			parents = {},
		}

		frame.Bar = {
			SetSize = function(_, width, height)
				frame.binds = frame.binds + 1
				frame.barWidth = width
				frame.barHeight = height
			end,
			SetOrientation = function(_, orientation)
				frame.binds = frame.binds + 1
				frame.orientation = orientation
			end,
			SetReverseFill = function(_, reverseFill)
				frame.binds = frame.binds + 1
				frame.reverseFill = reverseFill
			end,
			SetParent = function(_, parent)
				frame.binds = frame.binds + 1
				frame.parents.bar = parent
			end,
			GetStatusBarTexture = function()
				return statusBarTexture
			end,
			GetFrameLevel = function()
				return 5
			end,
			ClearAllPoints = function()
				frame.anchors = frame.anchors + 1
			end,
			SetPoint = function(_, point, relativeTo)
				frame.anchors = frame.anchors + 1
				frame.barPoint = point
				frame.barRelativeTo = relativeTo
			end,
			SetValue = function() end,
		}

		frame.SetParent = function(_, parent)
			frame.binds = frame.binds + 1
			frame.parents.frame = parent
		end
		frame.SetFrameLevel = function(_, level)
			frame.binds = frame.binds + 1
			frame.level = level
		end
		frame.ClearAllPoints = function()
			frame.anchors = frame.anchors + 1
		end
		frame.SetPoint = function()
			frame.anchors = frame.anchors + 1
		end
		frame.GetAlpha = function()
			return 1
		end
		frame.Show = function()
			frame.shown = true
		end

		return frame
	end

	local function vertical()
		return Private.Utils.CollectLayoutingArguments(Enum.Direction.Vertical, Enum.Grow.Start, 48, 30, 2)
	end

	local function makeContainer(name, level)
		return {
			name = name,
			level = level or 1,
			GetFrameLevel = function(self)
				return self.level
			end,
		}
	end

	local container = makeContainer("container")

	it("binds the spine on the first pass", function()
		local frame = makeFrame()

		Private.Utils.AdjustLayout({ frame }, vertical(), container, "CENTER", 0, 0)

		assert.is_true(frame.binds > 0)
		-- vertical: Bar is (y, x) = (width, height + gap)
		assert.equals(48, frame.barWidth)
		assert.equals(32, frame.barHeight)
		assert.equals("VERTICAL", frame.orientation)
		assert.is_false(frame.reverseFill)
		assert.equals(container, frame.parents.bar)
		assert.equals(frame.Bar, frame.parents.frame)
		assert.equals(15, frame.level)
		assert.is_true(frame.shown)
	end)

	it("neither rebinds nor re-anchors when nothing about the chain changed", function()
		local first, second = makeFrame(), makeFrame()

		Private.Utils.AdjustLayout({ first, second }, vertical(), container, "CENTER", 0, 0)
		local binds = first.binds + second.binds

		first.anchors, second.anchors = 0, 0
		Private.Utils.AdjustLayout({ first, second }, vertical(), container, "CENTER", 0, 0)

		assert.equals(binds, first.binds + second.binds)
		assert.equals(0, first.anchors)
		assert.equals(0, second.anchors)
	end)

	it("re-anchors only the frame whose predecessor changed", function()
		local first, second, third = makeFrame(), makeFrame(), makeFrame()

		Private.Utils.AdjustLayout({ first, second, third }, vertical(), container, "CENTER", 0, 0)
		first.anchors, second.anchors, third.anchors = 0, 0, 0

		Private.Utils.AdjustLayout({ first, third }, vertical(), container, "CENTER", 0, 0)

		assert.equals(0, first.anchors)
		assert.is_true(third.anchors > 0)
		assert.equals(first.Bar:GetStatusBarTexture(), third.barRelativeTo)
	end)

	it("re-anchors the head when the first anchor's point or offset changed", function()
		local frame = makeFrame()

		Private.Utils.AdjustLayout({ frame }, vertical(), container, "CENTER", 0, 0)
		frame.anchors = 0

		Private.Utils.AdjustLayout({ frame }, vertical(), container, "CENTER", 0, 12)

		assert.is_true(frame.anchors > 0)
	end)

	it("follows a reorder without anchoring a frame to its own successor", function()
		local first, second = makeFrame(), makeFrame()

		Private.Utils.AdjustLayout({ first, second }, vertical(), container, "CENTER", 0, 0)
		Private.Utils.AdjustLayout({ second, first }, vertical(), container, "CENTER", 0, 0)

		assert.equals(container, second.barRelativeTo)
		assert.equals(second.Bar:GetStatusBarTexture(), first.barRelativeTo)
	end)

	it("re-anchors after a rebind even when the predecessor is unchanged", function()
		local frame = makeFrame()

		Private.Utils.AdjustLayout({ frame }, vertical(), container, "CENTER", 0, 0)
		frame.anchors = 0

		frame.boundBarParent = nil
		Private.Utils.AdjustLayout({ frame }, vertical(), container, "CENTER", 0, 0)

		assert.is_true(frame.anchors > 0)
	end)

	it("rebinds when the core size or gap changed the spine extent", function()
		local frame = makeFrame()

		Private.Utils.AdjustLayout({ frame }, vertical(), container, "CENTER", 0, 0)
		local binds = frame.binds

		local resized = Private.Utils.CollectLayoutingArguments(Enum.Direction.Vertical, Enum.Grow.Start, 48, 60, 2)
		Private.Utils.AdjustLayout({ frame }, resized, container, "CENTER", 0, 0)

		assert.is_true(frame.binds > binds)
		assert.equals(62, frame.barHeight)
	end)

	it("rebinds when the direction or grow direction changed", function()
		local frame = makeFrame()

		Private.Utils.AdjustLayout({ frame }, vertical(), container, "CENTER", 0, 0)
		local binds = frame.binds

		local flipped = Private.Utils.CollectLayoutingArguments(Enum.Direction.Vertical, Enum.Grow.End, 48, 30, 2)
		Private.Utils.AdjustLayout({ frame }, flipped, container, "CENTER", 0, 0)

		assert.is_true(frame.binds > binds)
		assert.is_true(frame.reverseFill)
	end)

	it("rebinds when the group container changed", function()
		local frame = makeFrame()

		Private.Utils.AdjustLayout({ frame }, vertical(), container, "CENTER", 0, 0)
		local binds = frame.binds

		local other = makeContainer("other")
		Private.Utils.AdjustLayout({ frame }, vertical(), other, "CENTER", 0, 0)

		assert.is_true(frame.binds > binds)
		assert.equals(other, frame.parents.bar)
	end)

	it("rebinds when the container's frame level moved the Bar along with it", function()
		local frame = makeFrame()
		local raised = makeContainer("raised", 1)

		Private.Utils.AdjustLayout({ frame }, vertical(), raised, "CENTER", 0, 0)
		local binds = frame.binds

		raised.level = 39
		frame.Bar.GetFrameLevel = function()
			return 40
		end
		Private.Utils.AdjustLayout({ frame }, vertical(), raised, "CENTER", 0, 0)

		assert.is_true(frame.binds > binds)
		assert.equals(50, frame.level)
	end)

	it("reads the container's frame level once per pass, not once per frame", function()
		local frames = { makeFrame(), makeFrame(), makeFrame() }
		local reads = 0
		local counted = makeContainer("counted")

		counted.GetFrameLevel = function(self)
			reads = reads + 1
			return self.level
		end

		Private.Utils.AdjustLayout(frames, vertical(), counted, "CENTER", 0, 0)
		reads = 0
		Private.Utils.AdjustLayout(frames, vertical(), counted, "CENTER", 0, 0)

		assert.equals(1, reads)
	end)

	it("rebinds after a release cleared the stamp (what Reset does)", function()
		local frame = makeFrame()

		Private.Utils.AdjustLayout({ frame }, vertical(), container, "CENTER", 0, 0)
		local binds = frame.binds

		frame.boundBarParent = nil
		Private.Utils.AdjustLayout({ frame }, vertical(), container, "CENTER", 0, 0)

		assert.is_true(frame.binds > binds)
	end)

	it("chains the second frame off the first frame's status bar texture", function()
		local first, second = makeFrame(), makeFrame()

		Private.Utils.AdjustLayout({ first, second }, vertical(), container, "CENTER", 0, 0)

		assert.equals(container, first.barRelativeTo)
		assert.equals("statusBarTexture", second.barRelativeTo.name)
	end)
end)

describe("GetCollapseValue", function()
	local secret = { secret = true }
	local originalFlag, originalIsSecretValue

	local function MakeFrame(alpha)
		return {
			GetAlpha = function()
				return alpha
			end,
		}
	end

	before_each(function()
		originalFlag = Private.IsTwelvePointTwoOrLater
		originalIsSecretValue = _G.issecretvalue
		_G.issecretvalue = function(value)
			return value == secret
		end
	end)

	after_each(function()
		Private.IsTwelvePointTwoOrLater = originalFlag
		_G.issecretvalue = originalIsSecretValue
	end)

	it("forwards a secret alpha before 12.2", function()
		Private.IsTwelvePointTwoOrLater = false

		assert.equals(secret, Private.Utils.GetCollapseValue(MakeFrame(secret)))
	end)

	it("keeps the slot for a secret alpha from 12.2", function()
		Private.IsTwelvePointTwoOrLater = true

		assert.equals(1, Private.Utils.GetCollapseValue(MakeFrame(secret)))
	end)

	it("still collapses a plain alpha from 12.2", function()
		Private.IsTwelvePointTwoOrLater = true

		assert.equals(0, Private.Utils.GetCollapseValue(MakeFrame(0)))
	end)
end)

describe("SortFrames", function()
	local function makeFrame(startTime)
		return {
			GetStartTime = function()
				return startTime
			end,
		}
	end

	it("ascending: earlier start times come first", function()
		local frames = { makeFrame(3), makeFrame(1), makeFrame(2) }
		Private.Utils.SortFrames(frames, Enum.SortOrder.Ascending)
		assert.equals(1, frames[1]:GetStartTime())
		assert.equals(2, frames[2]:GetStartTime())
		assert.equals(3, frames[3]:GetStartTime())
	end)

	it("descending: later start times come first", function()
		local frames = { makeFrame(3), makeFrame(1), makeFrame(2) }
		Private.Utils.SortFrames(frames, Enum.SortOrder.Descending)
		assert.equals(3, frames[1]:GetStartTime())
		assert.equals(2, frames[2]:GetStartTime())
		assert.equals(1, frames[3]:GetStartTime())
	end)

	it("single frame is unchanged", function()
		local frames = { makeFrame(5) }
		Private.Utils.SortFrames(frames, Enum.SortOrder.Ascending)
		assert.equals(5, frames[1]:GetStartTime())
	end)

	it("empty list does not error", function()
		assert.has_no_error(function()
			Private.Utils.SortFrames({}, Enum.SortOrder.Ascending)
		end)
	end)
end)
