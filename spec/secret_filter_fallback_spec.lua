---@diagnostic disable: undefined-global, undefined-field

-- 12.2 rejects untagged secrets in StatusBar:SetValue, so the long-cast curve and OnlyImportant
-- are switched off there while the player/party filter keeps hiding casts (leaving gaps).

local b = require("spec.bootstrap")
local Private = b.Private
local TargetClass = Private.Enum.TargetClass

loadfile("TargetedSpellsMixin.lua")("TargetedSpells", Private)

local EVALUATED = "evaluated"

local function MakeDuration()
	local duration = { evaluations = 0 }

	function duration:EvaluateRemainingDuration()
		self.evaluations = self.evaluations + 1

		return EVALUATED
	end

	return duration
end

local function MakeFrame(group)
	local frame = { group = group, Bar = {} }

	for name, method in pairs(TargetedSpellsMixin) do
		frame[name] = method
	end

	function frame.Bar:SetValue(value)
		self.value = value
	end

	function frame:SetAlpha(alpha)
		self.alpha = alpha
		self.alphaBoolean = nil
	end

	function frame:SetAlphaFromBoolean(value, alphaIfTrue, alphaIfFalse)
		self.alphaBoolean = { value = value, ifTrue = alphaIfTrue, ifFalse = alphaIfFalse }
	end

	function frame:IsSpellImportant()
		return "important"
	end

	return frame
end

local function MakeGroup(filter, onlyImportant)
	return { Filter = filter, OnlyImportant = onlyImportant }
end

describe("12.2 secret filter fallback", function()
	local originalFlag, originalTargetName, originalIsTarget, originalCurveUtil

	before_each(function()
		originalFlag = Private.IsTwelvePointTwoOrLater
		originalTargetName = _G.UnitSpellTargetName
		originalIsTarget = _G.PlayerIsSpellTarget
		originalCurveUtil = _G.C_CurveUtil.EvaluateColorValueFromBoolean

		_G.UnitSpellTargetName = function()
			return "Target"
		end
		_G.PlayerIsSpellTarget = function()
			return "isTarget"
		end
		_G.C_CurveUtil.EvaluateColorValueFromBoolean = function()
			return "importantAlpha"
		end
	end)

	after_each(function()
		Private.IsTwelvePointTwoOrLater = originalFlag
		_G.UnitSpellTargetName = originalTargetName
		_G.PlayerIsSpellTarget = originalIsTarget
		_G.C_CurveUtil.EvaluateColorValueFromBoolean = originalCurveUtil
	end)

	describe("SetDuration", function()
		it("hides long casts through the curve before 12.2", function()
			Private.IsTwelvePointTwoOrLater = false
			local frame = MakeFrame(MakeGroup({}))
			local duration = MakeDuration()

			assert.equals(EVALUATED, frame:SetDuration(duration))
			assert.equals(EVALUATED, frame.alpha)
			assert.equals(EVALUATED, frame.Bar.value)
		end)

		it("shows long casts from 12.2", function()
			Private.IsTwelvePointTwoOrLater = true
			local frame = MakeFrame(MakeGroup({}))
			local duration = MakeDuration()

			assert.equals(1, frame:SetDuration(duration))
			assert.equals(1, frame.alpha)
			assert.equals(1, frame.Bar.value)
			assert.equals(0, duration.evaluations)
		end)
	end)

	describe("ApplyCastAlpha with OnlyImportant", function()
		it("hides unimportant casts before 12.2", function()
			Private.IsTwelvePointTwoOrLater = false
			local frame = MakeFrame(MakeGroup({ [TargetClass.Player] = true, [TargetClass.PartyMember] = true }, true))

			frame:ApplyCastAlpha({ unit = "nameplate1" }, 1)

			assert.same({ value = "important", ifTrue = 1, ifFalse = 0 }, frame.alphaBoolean)
		end)

		it("ignores OnlyImportant from 12.2", function()
			Private.IsTwelvePointTwoOrLater = true
			local frame = MakeFrame(MakeGroup({ [TargetClass.Player] = true, [TargetClass.PartyMember] = true }, true))

			frame:ApplyCastAlpha({ unit = "nameplate1" }, 1)

			assert.is_nil(frame.alphaBoolean)
			assert.equals(1, frame.alpha)
		end)

		it("keeps the player filter but drops OnlyImportant from it from 12.2", function()
			Private.IsTwelvePointTwoOrLater = true
			local frame = MakeFrame(MakeGroup({ [TargetClass.Player] = true }, true))

			frame:ApplyCastAlpha({ unit = "nameplate1" }, 1)

			assert.same({ value = "isTarget", ifTrue = 1, ifFalse = 0 }, frame.alphaBoolean)
		end)
	end)

	describe("ApplyCastAlpha with a player/party filter", function()
		it("still hides casts on party members for a Player-only group from 12.2", function()
			Private.IsTwelvePointTwoOrLater = true
			local frame = MakeFrame(MakeGroup({ [TargetClass.Player] = true }, false))

			frame:ApplyCastAlpha({ unit = "nameplate1" }, 1)

			assert.same({ value = "isTarget", ifTrue = 1, ifFalse = 0 }, frame.alphaBoolean)
		end)

		it("still hides casts on the player for a PartyMember-only group from 12.2", function()
			Private.IsTwelvePointTwoOrLater = true
			local frame = MakeFrame(MakeGroup({ [TargetClass.PartyMember] = true }, false))

			frame:ApplyCastAlpha({ unit = "nameplate1" }, 1)

			assert.same({ value = "isTarget", ifTrue = 0, ifFalse = 1 }, frame.alphaBoolean)
		end)
	end)
end)
