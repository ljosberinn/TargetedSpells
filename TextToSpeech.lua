---@type string, TargetedSpells
local _, Private = ...

---@class TargetedSpellsTextToSpeechUtil
Private.TextToSpeechUtil = {}

---@type table<string, number>
local announcementCache = {}

---@type table<number, fun(unit: string): boolean>
local encounterTtsExecutionGuards = {
	[3333] = function(unit) -- Lothraxion, Nexus-Point Xenas
		if UnitLevel(unit) == -1 then
			local id = string.gsub(unit, "nameplate", "")
			-- ignores casts by a boss unit if the nameplateN id is greater than 1
			return tonumber(id) > 1
		end

		return false
	end,
	[2001] = function(unit) -- Ick and Krick, Pit of Saron
		return UnitLevel(unit) == 91 and UnitIsLieutenant(unit)
	end,
	[2067] = function(unit) -- Viceroy Nezhar, Seat of the Triumvirate
		return UnitLevel(unit) == 90
	end,
	[3457] = function(unit)      -- The Writhing Coil, Altar of Fangs
		return not UnitIsBossMob(unit) -- ignores casts by the intermission adds
	end,

	[2127] = function(unit)      -- Avatar of Sethraliss, Temple of Sethraliss
		return not UnitIsBossMob(unit) -- ignores casts by the intermission adds
	end
}

---@type table<number, fun(info: SpellCastInfo, seenEncounterIds: table<number, true>): boolean>
local challengeModeTtsExecutionGuards = {
	[2813] = function(info, seenEncounterIds)             -- Murder Row
		return info.isChannel and next(seenEncounterIds) == nil -- ignores channels before the first boss
	end,
}

---@param info SpellCastInfo
---@param encounterState TargetedSpellsEncounterState
---@return boolean
local function SituationPreventsTTSExecution(info, encounterState)
	if encounterState.activeEncounterId ~= nil then
		local encounterGuard = encounterTtsExecutionGuards[encounterState.activeEncounterId]

		if encounterGuard then
			return encounterGuard(info.unit)
		end
	end

	if encounterState.challengeModeMapId ~= nil then
		local challengeModeGuard = challengeModeTtsExecutionGuards[encounterState.challengeModeMapId]

		if challengeModeGuard then
			local result = challengeModeGuard(info, encounterState.seenEncounterIds)

			return result
		end
	end

	return false
end

---@param unit string
---@return boolean
local function UnitMatchesTTSCriteria(unit)
	local settings = UnitSpellTargetName(unit) == nil and TargetedSpellsSaved.TextToSpeech.AnnounceUntargetedSpells or
		TargetedSpellsSaved.TextToSpeech.AnnounceTargetedSpells

	if
		not settings[Private.Enum.NpcType.Minion]
		and not settings[Private.Enum.NpcType.Lieutenant]
		and not settings[Private.Enum.NpcType.Boss]
		and not settings[Private.Enum.NpcType.Other]
	then
		return false
	end

	local classification = UnitClassification(unit)

	if UnitIsMinion(unit) or classification == "normal" or classification == "trivial" or classification == "minus" then
		return settings[Private.Enum.NpcType.Minion]
	end

	if UnitIsLieutenant(unit) or UnitLevel(unit) - 1 == UnitLevel("player") then
		return settings[Private.Enum.NpcType.Lieutenant]
	end

	if UnitIsBossMob(unit) or UnitLevel(unit) - 2 == UnitLevel("player") then
		return settings[Private.Enum.NpcType.Boss]
	end

	return settings[Private.Enum.NpcType.Other]
end

function Private.TextToSpeechUtil.MaybeAnnounceSpell(info, contentType, encounterState)
	if
	-- Suppress open-world announcements outside combat.
		(contentType == Private.Enum.ContentType.OpenWorld and (not InCombatLockdown() or not UnitAffectingCombat(
			info.unit
		)))
		or SituationPreventsTTSExecution(info, encounterState)
		or not UnitMatchesTTSCriteria(info.unit)
	then
		return
	end

	local now = GetTime()

	if announcementCache[info.unit] ~= nil and now - announcementCache[info.unit] < 3 then
		return
	end

	local spellName = C_Spell.GetSpellName(info.spellId)

	if spellName == nil then
		return
	end

	announcementCache[info.unit] = now

	local configuredVoice = TargetedSpellsSaved.TextToSpeech.TextToSpeechVoice
	local voiceId = configuredVoice ~= nil and configuredVoice > -1 and configuredVoice
		or C_TTSSettings.GetVoiceOptionID(Enum.TtsVoiceType.Standard)


	C_VoiceChat.SpeakText(voiceId, spellName, 2, C_TTSSettings.GetSpeechVolume(), true)
end

function Private.TextToSpeechUtil.ClearAnnouncementCacheForUnit(unit)
	announcementCache[unit] = nil
end
