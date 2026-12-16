---@diagnostic disable: undefined-global, undefined-field, missing-fields

-- UNIT_TARGET is the most frequent event the Driver sees. A retarget that keeps the cast and
-- its target class must refresh the frames already showing it instead of releasing and
-- reacquiring them, and a unit seen idle must not be queried again until it starts casting.

local b = require("spec.bootstrap")
local Private = b.Private

local capturedDriver
_G.GenerateClosure = function(_, boundSelf)
	capturedDriver = boundSelf
	return function() end
end
_G.UIParent = _G.UIParent or {}
_G.GetTime = function()
	return 0
end

loadfile("Driver.lua")("TargetedSpells", Private)
loadfile("GroupController.lua")("TargetedSpells", Private)

local driver = capturedDriver
local GroupController = Private.GroupController

local everyone = { everyone = true }
local nobody = { nobody = true }
local duration = { duration = true }

---@param refreshed table
---@param id integer
local function MakeController(refreshed, id)
	return {
		RefreshTargetForUnit = function(_, unit, refreshedDuration)
			table.insert(refreshed, { id = id, unit = unit, duration = refreshedDuration })
		end,
	}
end

local function ResetDriver()
	driver.unitGroups = {}
	driver.unitCastIds = {}
	driver.unitTargetClasses = {}
	driver.idleUnits = {}
	driver.controllers = {}
end

describe("TryRefreshTargetInPlace", function()
	local refreshed

	before_each(function()
		ResetDriver()
		refreshed = {}
		driver.controllers = { [1] = MakeController(refreshed, 1), [2] = MakeController(refreshed, 2) }
		driver.unitGroups = { nameplate1 = { [1] = true, [2] = true } }
		driver.unitCastIds = { nameplate1 = 42 }
		driver.unitTargetClasses = { nameplate1 = everyone }
	end)

	it("refreshes every group displaying the same cast with the same target class", function()
		assert.is_true(driver:TryRefreshTargetInPlace("nameplate1", 42, everyone, duration))

		assert.equals(2, #refreshed)

		for _, call in ipairs(refreshed) do
			assert.equals("nameplate1", call.unit)
			assert.equals(duration, call.duration)
		end
	end)

	it("declines a different cast", function()
		assert.is_false(driver:TryRefreshTargetInPlace("nameplate1", 43, everyone, duration))
		assert.equals(0, #refreshed)
	end)

	it("declines a cast without an id", function()
		driver.unitCastIds.nameplate1 = nil

		assert.is_false(driver:TryRefreshTargetInPlace("nameplate1", nil, everyone, duration))
		assert.equals(0, #refreshed)
	end)

	it("declines a change of target class, which may route to other groups", function()
		assert.is_false(driver:TryRefreshTargetInPlace("nameplate1", 42, nobody, duration))
		assert.equals(0, #refreshed)
	end)

	it("declines a unit it is not displaying", function()
		assert.is_false(driver:TryRefreshTargetInPlace("nameplate2", 42, everyone, duration))
	end)

	it("forgets the cast once the unit's frames were released", function()
		driver.controllers = {
			[1] = {
				ReleaseForUnit = function()
					return true, false
				end,
			},
		}
		driver.unitGroups = { nameplate1 = { [1] = true } }

		driver:ReleaseFrameForUnit("nameplate1", true, nil, {})

		assert.is_nil(driver.unitCastIds.nameplate1)
		assert.is_nil(driver.unitTargetClasses.nameplate1)
	end)

	it("declines after ForgetCasts", function()
		driver:ForgetCasts()

		assert.is_false(driver:TryRefreshTargetInPlace("nameplate1", 42, everyone, duration))
	end)
end)

describe("HandleUnitTarget", function()
	local castInformation
	local castInformationCalls
	local delayedStarts
	local refreshed
	local originals = {}

	before_each(function()
		ResetDriver()
		castInformation = { false, nil, nil, nil }
		castInformationCalls = 0
		delayedStarts = {}
		refreshed = {}

		for _, name in ipairs({ "GetCastInformation", "UnitIsIrrelevant", "GetTargetClasses", "HandleDelayedStart", "EnsureShardForUnit" }) do
			originals[name] = driver[name]
		end

		driver.GetCastInformation = function()
			castInformationCalls = castInformationCalls + 1

			return unpack(castInformation, 1, 4)
		end
		driver.UnitIsIrrelevant = function()
			return false
		end
		driver.GetTargetClasses = function()
			return everyone
		end
		driver.HandleDelayedStart = function(_, info, reverify)
			table.insert(delayedStarts, { info = info, reverify = reverify })
		end
		driver.EnsureShardForUnit = function() end
		driver.controllers = { [1] = MakeController(refreshed, 1) }
	end)

	after_each(function()
		for name, original in pairs(originals) do
			driver[name] = original
		end
	end)

	it("skips a unit seen idle until it starts casting", function()
		driver:HandleUnitTarget("nameplate1")
		driver:HandleUnitTarget("nameplate1")

		assert.equals(1, castInformationCalls)

		driver.UnitIsIrrelevant = function()
			return true
		end
		driver:HandleCastStart("nameplate1")
		driver:HandleUnitTarget("nameplate1")

		assert.equals(2, castInformationCalls)
	end)

	it("forgets idleness when the nameplate is reassigned", function()
		driver:HandleUnitTarget("nameplate1")

		driver.UnitIsIrrelevant = function()
			return true
		end
		driver:HandleNameplateAdded("nameplate1")
		driver:HandleUnitTarget("nameplate1")

		assert.equals(2, castInformationCalls)
	end)

	it("refreshes in place when the displayed cast keeps its target class", function()
		castInformation = { false, 100, 42, duration }
		driver.unitGroups = { nameplate1 = { [1] = true } }
		driver.unitCastIds = { nameplate1 = 42 }
		driver.unitTargetClasses = { nameplate1 = everyone }

		driver:HandleUnitTarget("nameplate1")

		assert.equals(1, #refreshed)
		assert.equals(0, #delayedStarts)
	end)

	it("reacquires as a retarget otherwise, reusing the computed target classes", function()
		castInformation = { true, 100, 43, duration }
		driver.unitGroups = { nameplate1 = { [1] = true } }
		driver.unitCastIds = { nameplate1 = 42 }
		driver.unitTargetClasses = { nameplate1 = everyone }

		driver:HandleUnitTarget("nameplate1")

		assert.equals(0, #refreshed)
		assert.equals(1, #delayedStarts)

		local info = delayedStarts[1].info
		assert.is_false(delayedStarts[1].reverify)
		assert.is_true(info.isRetarget)
		assert.is_true(info.isChannel)
		assert.equals(43, info.id)
		assert.equals(everyone, info.targetClasses)
	end)

	it("ignores an irrelevant caster without marking it idle", function()
		castInformation = { false, 100, 42, duration }
		driver.UnitIsIrrelevant = function()
			return true
		end

		driver:HandleUnitTarget("nameplate1")

		assert.is_nil(driver.idleUnits.nameplate1)
		assert.equals(0, #delayedStarts)
	end)
end)

describe("GroupController:RefreshTargetForUnit", function()
	---@param unit string
	---@param wasInterrupted boolean
	---@param log table
	local function MakeFrame(unit, wasInterrupted, log)
		return {
			wasInterrupted = wasInterrupted,
			GetUnit = function()
				return unit
			end,
			RefreshTarget = function(self, refreshedUnit, refreshedDuration)
				table.insert(log, { frame = self, unit = refreshedUnit, duration = refreshedDuration })
			end,
		}
	end

	it("refreshes the unit's live frame even when a lingering interrupted one precedes it", function()
		local log = {}
		local other = MakeFrame("nameplate2", false, log)
		local lingering = MakeFrame("nameplate1", true, log)
		local live = MakeFrame("nameplate1", false, log)

		GroupController.RefreshTargetForUnit({ frames = { other, lingering, live } }, "nameplate1", duration)

		assert.equals(1, #log)
		assert.equals(live, log[1].frame)
		assert.equals(duration, log[1].duration)
	end)

	it("stops looking once the live frame was refreshed", function()
		local log = {}
		local live = MakeFrame("nameplate1", false, log)
		local unvisited = {
			GetUnit = function()
				error("visited a frame past the match")
			end,
		}

		GroupController.RefreshTargetForUnit({ frames = { live, unvisited } }, "nameplate1", duration)

		assert.equals(1, #log)
	end)
end)
