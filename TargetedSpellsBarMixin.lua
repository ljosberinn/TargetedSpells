---@type string, TargetedSpells
local addonName, Private = ...
local LibSharedMedia = LibStub("LibSharedMedia-3.0")

local Element = Private.Enum.Element
local BarColorMode = Private.Enum.BarColorMode
local FontFlags = Private.Enum.FontFlags

---@class TargetedSpellsBarMixin : TargetedSpellsMixin
TargetedSpellsBarMixin = CreateFromMixins(TargetedSpellsMixin)

---@type colorRGB?
local playerClassColor = nil

local function GetPlayerClassColor()
	if playerClassColor == nil then
		playerClassColor = C_ClassColor.GetClassColor(select(2, UnitClass("player")))
	end

	return playerClassColor
end

---@type string?
local playerName = nil

---@return string
local function GetPlayerName()
	if playerName == nil then
		playerName = UnitName("player")
	end

	return playerName
end

---@param region FontString
---@param maxWidth number?
local function ApplyTextWidth(region, maxWidth)
	if maxWidth ~= nil and maxWidth > 0 then
		region:SetWidth(maxWidth)
		region:SetWordWrap(false)
	else
		region:SetWidth(0)
	end
end

---@param frame TargetedSpellsBarMixin
---@param path string[]
---@return any
local function ResolveRegion(frame, path)
	local region = frame

	for index = 1, #path do
		region = region[path[index]]
	end

	return region
end

local BAR_BOX_REGIONS = {
	{ tag = Element.Icon,             path = { "Icon" },                                   applyShown = true },
	{ tag = Element.TargetMarker,     path = { "CustomElementsFrame", "TargetMarker" },    applyShown = false },
	{ tag = Element.InterruptShield,  path = { "CustomElementsFrame", "InterruptShield" }, applyShown = false },
	{ tag = Element.DurationCooldown, path = { "DurationCooldown" },                       applyShown = true },
}

local BAR_TEXT_REGIONS = {
	{ tag = Element.SpellName,       path = { "ProgressBar", "SpellName" } },
	{ tag = Element.TargetName,      path = { "ProgressBar", "TargetName" } },
	{ tag = Element.InterruptSource, path = { "ProgressBar", "InterruptSource" } },
}

local BAR_FONT_REGIONS = {
	BAR_TEXT_REGIONS[1],
	BAR_TEXT_REGIONS[2],
	BAR_TEXT_REGIONS[3],
	{ tag = Element.DurationCooldown, countdown = true },
}

function TargetedSpellsBarMixin:GetCoreElement()
	return Element.ProgressBar
end

function TargetedSpellsBarMixin:GetGlowFrame()
	return self.ProgressBar
end

function TargetedSpellsBarMixin:GetGlowTarget()
	local core = self:GetElement(Element.ProgressBar)

	if core == nil then
		return self.ProgressBar
	end

	local layout = Private.Utils.ComputeBarLayout(self:GetElements())
	return self.ProgressBar, layout.barWidth, core.height
end

function TargetedSpellsBarMixin:OnLoad()
	TargetedSpellsMixin.OnLoad(self)
	self.Bar:SetStatusBarTexture("")
	self.countdownFormatter = Private.Utils.CreateCountdownFormatter()
	self.DurationCooldown:SetCountdownFormatter(self.countdownFormatter)
	self.DurationCooldown:SetScript("OnCooldownDone", GenerateClosure(self.OnCastCooldownDone, self))
end

function TargetedSpellsBarMixin:PositionElements()
	local elements = self:GetElements()
	if elements == nil then
		return
	end

	local layout = Private.Utils.ComputeBarLayout(elements)

	local core = layout[Element.ProgressBar]
	self.ProgressBar:ClearAllPoints()
	self.ProgressBar:SetPoint("CENTER", self, "CENTER", core.centerX, core.centerY)
	self.ProgressBar:SetSize(core.width, core.height)

	local background = elements[Element.Background]
	self.ProgressBar.Background:SetShown(background == nil or background.active ~= false)

	for _, entry in ipairs(BAR_BOX_REGIONS) do
		local region = ResolveRegion(self, entry.path)
		region:ClearAllPoints()
		local geom = layout[entry.tag]

		if geom ~= nil then
			region:SetPoint("CENTER", self, "CENTER", geom.centerX, geom.centerY)
			region:SetSize(geom.width, geom.height)

			if entry.applyShown then
				region:SetShown(elements[entry.tag].active ~= false)
			end
		elseif entry.applyShown then
			region:SetShown(false)
		end
	end

	for _, entry in ipairs(BAR_TEXT_REGIONS) do
		local region = ResolveRegion(self, entry.path)
		region:ClearAllPoints()
		local geom = layout[entry.tag]

		if geom ~= nil then
			region:SetJustifyH(geom.justifyH)

			if entry.tag == Element.SpellName then
				self:ApplySpellNameWidth()
			else
				ApplyTextWidth(region, geom.maxWidth)
			end

			region:SetPoint(geom.justifyH, self, "CENTER", geom.edgeX, geom.centerY)

			local element = elements[entry.tag]
			if not element.useClassColor then
				Private.Utils.ApplyElementTextColor(region, element)
			end
		end
	end
end

function TargetedSpellsBarMixin:OnSizeChanged()
	self:PositionElements()
end

function TargetedSpellsBarMixin:ApplyLayout()
	local core = self:GetElement(Element.ProgressBar)
	if core == nil then
		return
	end

	local stamp = Private.Utils.GetLayoutStamp(self:GetElements())

	if self.appliedLayoutStamp ~= stamp then
		self.appliedLayoutStamp = stamp

		self:SetSize(core.width, core.height)
		self:PositionElements()

		self:SetForegroundBarTexture()
		self:SetBackgroundBarTexture()
		self:SetBackgroundBarColor()
		self:SetFont(false)

		local border = self:GetElement(Element.Border)
		self:ApplyBorderStyle(border ~= nil and border.active ~= false and border.borderTexture or "None")
		self:ApplyIconBorderStyle()
	end

	-- casts recolor the bar, and the release's Cooldown:Clear() re-inherits the countdown font
	self:SetProgressBarColor()
	self:SetFont(true)

	local duration = self:GetElement(Element.DurationCooldown)
	if duration ~= nil then
		self.DurationCooldown:SetHideCountdownNumbers(duration.active == false)
		Private.Utils.ApplyFractionThreshold(self.countdownFormatter, duration.fractionThreshold)
	end
end

function TargetedSpellsBarMixin:SetForegroundBarTexture()
	local core = self:GetElement(Element.ProgressBar)
	if core == nil then
		return
	end

	self.ProgressBar:SetStatusBarTexture(LibSharedMedia:Fetch(LibSharedMedia.MediaType.STATUSBAR, core.barTexture))
end

function TargetedSpellsBarMixin:SetBackgroundBarTexture()
	local background = self:GetElement(Element.Background)
	if background == nil then
		return
	end

	self.ProgressBar.Background:SetTexture(
		LibSharedMedia:Fetch(LibSharedMedia.MediaType.BACKGROUND, background.backgroundTexture)
	)
end

function TargetedSpellsBarMixin:SetProgressBarColor()
	local core = self:GetElement(Element.ProgressBar)
	if core == nil then
		return
	end

	local color = Private.Utils.ColorFromHex(core.progressBarColor)
	self.ProgressBar:SetStatusBarColor(color.r, color.g, color.b, color.a)
end

function TargetedSpellsBarMixin:SetPreviewBarColor()
	local core = self:GetElement(Element.ProgressBar)
	if core == nil then
		return
	end

	if core.barColorMode == BarColorMode.Interruptibility then
		local hex = Private.Utils.RollDice() and core.interruptibleColor or core.uninterruptibleColor
		local color = Private.Utils.ColorFromHex(hex)

		self.ProgressBar:SetStatusBarColor(color.r, color.g, color.b, color.a)
	elseif core.barColorMode == BarColorMode.TargetClassColor then
		local color = GetPlayerClassColor()

		if color then
			self.ProgressBar:SetStatusBarColor(color.r, color.g, color.b, 0.75)
		else
			self:SetProgressBarColor()
		end
	else
		self:SetProgressBarColor()
	end
end

function TargetedSpellsBarMixin:AdjustInterruptibleColor(isInterruptible)
	local core = self:GetElement(Element.ProgressBar)

	if core == nil or core.barColorMode ~= BarColorMode.Interruptibility then
		return
	end

	local hex = isInterruptible and core.interruptibleColor or core.uninterruptibleColor
	local color = Private.Utils.ColorFromHex(hex)

	self.ProgressBar:SetStatusBarColor(color.r, color.g, color.b, color.a)
end

function TargetedSpellsBarMixin:AdjustInterruptShield(isInterruptible)
	local shield = self:GetElement(Element.InterruptShield)

	if shield == nil or not shield.active then
		return
	end

	self.CustomElementsFrame.InterruptShield:Show()
	self.CustomElementsFrame.InterruptShield:SetAlphaFromBoolean(secretwrap(not isInterruptible))
end

function TargetedSpellsBarMixin:SetBackgroundBarColor()
	local background = self:GetElement(Element.Background)
	if background == nil then
		return
	end

	local color = Private.Utils.ColorFromHex(background.backgroundColor)
	self.ProgressBar.Background:SetVertexColor(color.r, color.g, color.b, color.a)
end

function TargetedSpellsBarMixin:ApplyBorderStyle(styleName)
	local elements = self:GetElements()
	if elements == nil then
		return
	end

	local border = elements[Element.Border]
	local core = elements[Element.ProgressBar]
	local layout = Private.Utils.ComputeBarLayout(elements)

	Private.Utils.ApplyBorderStyle(
		self.ProgressBar --[[@as TargetedSpellsBorderFrame]],
		styleName,
		{ width = layout.barWidth, height = (core and core.height) or 0 },
		border and border.borderSize,
		border and border.borderColor
	)
end

function TargetedSpellsBarMixin:ApplyIconBorderStyle()
	local border = self:GetElement(Element.IconBorder)
	local icon = self:GetElement(Element.Icon)
	if icon == nil then
		return
	end

	Private.Utils.ApplyBorderStyle(
		self.IconBorder --[[@as TargetedSpellsBorderFrame]],
		border ~= nil and border.active ~= false and icon.active ~= false and border.borderTexture or "None",
		{ width = icon.width, height = icon.height },
		border and border.borderSize,
		border and border.borderColor
	)
end

function TargetedSpellsBarMixin:SetShowDuration(showDuration)
	self.DurationCooldown:SetHideCountdownNumbers(not showDuration)
end

function TargetedSpellsBarMixin:Reset()
	TargetedSpellsMixin.Reset(self)

	self.ProgressBar.InterruptSource:SetText("")
	self.ProgressBar.InterruptSource:Hide()

	self.CustomElementsFrame.InterruptShield:SetAlpha(secretwrap(1))
	self.CustomElementsFrame.InterruptShield:Hide()

	self:SetCooldownDoneCallback(nil, nil)
	self.DurationCooldown:Clear()
end

function TargetedSpellsBarMixin:SetTargetMarker(raidTargetIndex)
	local marker = self:GetElement(Element.TargetMarker)

	if marker == nil or marker.active == false then
		self.CustomElementsFrame.TargetMarker:Hide()
		return
	end

	local index = raidTargetIndex or (self.unit and GetRaidTargetIndex(self.unit))

	if index ~= nil then
		SetRaidTargetIconTexture(self.CustomElementsFrame.TargetMarker, index)

		self.CustomElementsFrame.TargetMarker:Show()
	else
		self.CustomElementsFrame.TargetMarker:Hide()
	end
end

function TargetedSpellsBarMixin:ApplySpellNameWidth()
	local element = self:GetElement(Element.SpellName)
	local maxWidth = nil

	if element ~= nil and self.ProgressBar.TargetName:IsShown() then
		maxWidth = element.maxWidth
	end

	ApplyTextWidth(self.ProgressBar.SpellName, maxWidth)
end

---@param targetName string? may be a secret value
---@param classColor colorRGB? may be a secret value
function TargetedSpellsBarMixin:UpdateTargetName(targetName, classColor)
	local element = self:GetElement(Element.TargetName)

	if targetName == nil or element == nil or element.active == false then
		self.ProgressBar.TargetName:Hide()
	else
		Private.Utils.ApplyElementText(self.ProgressBar.TargetName, element, targetName, classColor)
		self.ProgressBar.TargetName:Show()
	end

	self:ApplySpellNameWidth()
end

---@param unit string
function TargetedSpellsBarMixin:ApplyTarget(unit)
	local core = self:GetElement(Element.ProgressBar)
	local targetNameElement = self:GetElement(Element.TargetName)
	local useClassColorForName = targetNameElement ~= nil and targetNameElement.useClassColor
	local useClassColorForBar = core ~= nil and core.barColorMode == BarColorMode.TargetClassColor

	---@type colorRGB?
	local classColor = nil

	if useClassColorForName or useClassColorForBar then
		local targetClass = UnitSpellTargetClass(unit)

		if targetClass then
			classColor = C_ClassColor.GetClassColor(targetClass)
		end
	end

	self:UpdateTargetName(UnitSpellTargetName(unit), not useClassColorForBar and classColor or nil)

	if not useClassColorForBar then
		return
	end

	if classColor then
		self.ProgressBar:SetStatusBarColor(classColor.r, classColor.g, classColor.b, 0.75)
	else
		local background = self:GetElement(Element.Background)
		local bg = Private.Utils.ColorFromHex(background and background.backgroundColor or "FF000000")

		self.ProgressBar:SetStatusBarColor(
			bg.r + (1 - bg.r) * 0.6,
			bg.g + (1 - bg.g) * 0.6,
			bg.b + (1 - bg.b) * 0.6,
			0.5
		)
	end
end

function TargetedSpellsBarMixin:RefreshTarget(unit, duration)
	TargetedSpellsMixin.RefreshTarget(self, unit, duration)
	self:ApplyTarget(unit)
end

function TargetedSpellsBarMixin:PostCreate(info, OnCooldownDoneCallback)
	self:SetUnit(info and info.unit or nil)
	self:ApplyLayout()
	self:SetTargetMarker()

	local group = self:GetGroup()
	local core = self:GetElement(Element.ProgressBar)

	if info == nil then
		self:UpdateTargetName(GetPlayerName(), GetPlayerClassColor())
		self:SetPreviewBarColor()

		return
	end

	self:SetStartTime(info.startTime)
	self:SetSpellId(info.spellId)
	self:SetId(info.id)
	local durationAlpha = self:SetDuration(info.duration)

	self:ApplyCastAlpha(info.unit, durationAlpha)
	self.Bar:SetValue(Private.Utils.GetCollapseValue(self))

	if group ~= nil and group.GlowImportant then
		self:ShowGlow(self:IsSpellImportant())
	end

	self.ProgressBar:SetTimerDuration(info.duration, Enum.StatusBarInterpolation.Immediate, info.isChannel and 1 or 0)

	self:ApplyTarget(info.unit)

	local barColorMode = core ~= nil and core.barColorMode
	local shield = self:GetElement(Element.InterruptShield)
	local shieldActive = shield ~= nil and shield.active

	if barColorMode == BarColorMode.Interruptibility or shieldActive then
		local uninterruptible = select(8, UnitCastingInfo(info.unit))

		if uninterruptible == nil then
			uninterruptible = select(7, UnitChannelInfo(info.unit))
		end

		if uninterruptible ~= nil then
			if barColorMode == BarColorMode.Interruptibility then
				self.ProgressBar:GetStatusBarTexture():SetVertexColorFromBoolean(
					uninterruptible,
					Private.Utils.ColorFromHex(core.uninterruptibleColor),
					Private.Utils.ColorFromHex(core.interruptibleColor)
				)
			end

			if shieldActive then
				self.CustomElementsFrame.InterruptShield:Show()
				self.CustomElementsFrame.InterruptShield:SetAlphaFromBoolean(uninterruptible)
			end
		end
	end

	self:SetCooldownDoneCallback(info, OnCooldownDoneCallback)
end

function TargetedSpellsBarMixin:SetInterrupted(name, color)
	TargetedSpellsMixin.SetInterrupted(self, name, color)
	local now = GetTime()

	self.DurationCooldown:Clear()
	self.ProgressBar:GetTimerDuration():SetTimeSpan(now - 1, now)
	self.ProgressBar.SpellName:Hide()
	self.ProgressBar.TargetName:Hide()

	if name == nil then
		return
	end

	local interruptSource = self:GetElement(Element.InterruptSource)

	if interruptSource ~= nil and interruptSource.active then
		Private.Utils.ApplyElementText(self.ProgressBar.InterruptSource, interruptSource, name, color)
		self.ProgressBar.InterruptSource:Show()
	else
		self.ProgressBar.InterruptSource:Hide()
	end
end

function TargetedSpellsBarMixin:SetSpellId(spellId)
	local element = self:GetElement(Element.SpellName)

	if element ~= nil and element.active ~= false then
		self.ProgressBar.SpellName:SetText(spellId == nil and addonName or C_Spell.GetSpellName(spellId))
		self.ProgressBar.SpellName:Show()
	else
		self.ProgressBar.SpellName:Hide()
	end

	TargetedSpellsMixin.SetSpellId(self, spellId)
end

function TargetedSpellsBarMixin:SetDuration(duration)
	local element = self:GetElement(Element.DurationCooldown)
	self:SetShowDuration(element ~= nil and element.active ~= false)
	self.DurationCooldown:SetCooldownFromDurationObject(duration)

	return TargetedSpellsMixin.SetDuration(self, duration)
end

---@param countdown boolean the cooldown's countdown, or the text regions
function TargetedSpellsBarMixin:SetFont(countdown)
	local elements = self:GetElements()
	if elements == nil then
		return
	end

	for _, target in ipairs(BAR_FONT_REGIONS) do
		local element = elements[target.tag]

		if element ~= nil and (target.countdown == true) == countdown then
			local font = target.countdown and element.countdownFont or element.font
			local fontSize = target.countdown and element.countdownFontSize or element.fontSize
			local fontFlags = target.countdown and element.countdownFontFlags or element.fontFlags

			local fontString = target.countdown and self.DurationCooldown:GetCountdownFontString()
				or ResolveRegion(self, target.path)

			local SetFont = target.countdown and Private.Utils.SafelySetFont or Private.Utils.SetFontIfChanged

			SetFont(fontString, font, fontSize, fontFlags[FontFlags.OUTLINE] and "OUTLINE" or "")

			local hasShadow = fontFlags[FontFlags.SHADOW]
			fontString:SetShadowOffset(hasShadow and 1 or 0, hasShadow and -1 or 0)

			if hasShadow then
				fontString:SetShadowColor(0, 0, 0, 1)
			end
		end
	end
end
