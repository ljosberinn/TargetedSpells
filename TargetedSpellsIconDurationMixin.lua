---@type string, TargetedSpells
local _, Private = ...

---@class TargetedSpellsIconDurationMixin : TargetedSpellsMixin
TargetedSpellsIconDurationMixin = CreateFromMixins(TargetedSpellsMixin)

local CELL_KEYS = { "IconCell", "IconCellMirror" }

function TargetedSpellsIconDurationMixin:GetCoreElement()
	return Private.Enum.Element.Icon
end

function TargetedSpellsIconDurationMixin:OnLoad()
	TargetedSpellsMixin.OnLoad(self)

	self.Icon = self.IconCell.Icon
	self.InterruptIcon = self.IconCell.InterruptIcon

	self.Bar:SetStatusBarTexture("")

	self.durationFormatter = Private.Utils.CreateCountdownFormatter()

	self.durationBinding = C_DurationUtil.CreateDurationTextBinding()
	self.durationBinding:SetFontString(self.Duration)
	self.durationBinding:SetFormatter(self.durationFormatter)
	self.durationBinding:SetZeroDurationText("")

	for _, key in ipairs(CELL_KEYS) do
		local cell = self[key]
		cell.countdownFormatter = Private.Utils.CreateCountdownFormatter()
		cell.Cooldown:SetCountdownFormatter(cell.countdownFormatter)
		cell.Cooldown:SetCountdownFont("GameFontHighlightHugeOutline")
	end

	self.IconCell.Cooldown:SetScript("OnCooldownDone", GenerateClosure(self.OnCastCooldownDone, self))

	self:HideGlow()
end

function TargetedSpellsIconDurationMixin:PositionElements()
	local elements = self:GetElements()
	if elements == nil then
		return
	end

	local layout = Private.Utils.ComputeIconDurationLayout(elements)

	---@param region Region
	---@param geometry { width: number, height: number, centerX: number, centerY: number }
	local function Place(region, geometry)
		region:ClearAllPoints()
		region:SetSize(geometry.width, geometry.height)
		region:SetPoint("CENTER", self, "CENTER", geometry.centerX, geometry.centerY)
	end

	Place(self.IconCell, layout.iconLeft)
	Place(self.IconCellMirror, layout.iconRight)

	self.Duration:ClearAllPoints()
	self.Duration:SetPoint("CENTER", self, "CENTER", layout.duration.centerX, layout.duration.centerY)
end

function TargetedSpellsIconDurationMixin:ApplyLayout()
	local elements = self:GetElements()
	local iconElement = self:GetElement(Private.Enum.Element.Icon)
	if elements == nil or iconElement == nil then
		return
	end

	local stamp = Private.Utils.GetLayoutStamp(elements)

	if self.appliedLayoutStamp ~= stamp then
		self.appliedLayoutStamp = stamp

		local layout = Private.Utils.ComputeIconDurationLayout(elements)
		self:SetSize(layout.totalWidth, iconElement.height)

		self:PositionElements()
		self:SetDurationFont()

		local overlay = self:GetElement(Private.Enum.Element.Overlay)
		local shown = overlay == nil or overlay.active ~= false

		self.IconCell.Overlay:SetShown(shown)
		self.IconCellMirror.Overlay:SetShown(shown)

		local border = self:GetElement(Private.Enum.Element.Border)
		self:ApplyBorderStyle(border ~= nil and border.active ~= false and border.borderTexture or "None")
	end

	-- the release's Cooldown:Clear() re-inherits the countdown font, and an interrupt turns
	-- the swipe and countdown off, so these are reapplied on every acquire
	self:SetFont()

	local cooldown = self:GetElement(Private.Enum.Element.Cooldown)

	if cooldown ~= nil then
		for _, key in ipairs(CELL_KEYS) do
			local cell = self[key]
			cell.Cooldown:SetHideCountdownNumbers(cooldown.showCountdown == false)
			cell.Cooldown:SetDrawSwipe(cooldown.showSwipe)
			Private.Utils.ApplyFractionThreshold(cell.countdownFormatter, cooldown.fractionThreshold)
		end
	end

	local duration = self:GetElement(Private.Enum.Element.Duration)
	if duration ~= nil then
		Private.Utils.ApplyFractionThreshold(self.durationFormatter, duration.fractionThreshold)
	end
end

function TargetedSpellsIconDurationMixin:ApplyBorderStyle(styleName)
	local border = self:GetElement(Private.Enum.Element.Border)
	local iconElement = self:GetElement(Private.Enum.Element.Icon)
	if iconElement == nil then
		return
	end

	local box = { width = iconElement.width, height = iconElement.height }

	for _, key in ipairs(CELL_KEYS) do
		Private.Utils.ApplyBorderStyle(
			self[key] --[[@as TargetedSpellsBorderFrame]],
			styleName,
			box,
			border and border.borderSize,
			border and border.borderColor
		)
	end
end

function TargetedSpellsIconDurationMixin:HideGlow()
	self:HideGlowOn(self.IconCell)
	self:HideGlowOn(self.IconCellMirror)
end

---@param isImportant boolean secret — only ever fed to SetAlphaFromBoolean, never branched on
function TargetedSpellsIconDurationMixin:ShowGlow(isImportant)
	local group = self:GetGroup()
	local iconElement = self:GetElement(Private.Enum.Element.Icon)
	if group == nil or iconElement == nil then
		return
	end

	for _, key in ipairs(CELL_KEYS) do
		self:ShowGlowOn(self[key], iconElement.width, iconElement.height, group.GlowType, isImportant)
	end
end

function TargetedSpellsIconDurationMixin:SetIconTexture(texture)
	self.IconCell.Icon:SetTexture(texture)
	self.IconCellMirror.Icon:SetTexture(texture)
end

function TargetedSpellsIconDurationMixin:SetInterrupted(name, color)
	TargetedSpellsMixin.SetInterrupted(self, name, color)

	self.IconCellMirror.InterruptIcon:Show()
	self.IconCellMirror.Icon:SetDesaturated(true)

	self.IconCell.Cooldown:SetDrawSwipe(false)
	self.IconCellMirror.Cooldown:SetDrawSwipe(false)
end

function TargetedSpellsIconDurationMixin:SetShowDuration(showDuration)
	self.IconCell.Cooldown:SetHideCountdownNumbers(not showDuration)
	self.IconCellMirror.Cooldown:SetHideCountdownNumbers(not showDuration)

	self.durationBinding:SetEnabled(showDuration)
end

--- shamelessly ~~stolen~~ repurposed from WeakAuras2, applied to both cells
function TargetedSpellsIconDurationMixin:OnSizeChanged()
	local iconElement = self:GetElement(Private.Enum.Element.Icon)
	if iconElement == nil then
		return
	end

	local coordinates = { 0, 0, 0, 1, 1, 0, 1, 1 }
	local aspectRatio = iconElement.width / iconElement.height

	local xRatio = aspectRatio < 1 and aspectRatio or 1
	local yRatio = aspectRatio > 1 and 1 / aspectRatio or 1

	for i = 1, #coordinates, 1 do
		local coordinate = coordinates[i]

		if i % 2 == 1 then
			coordinates[i] = (coordinate - 0.5) * (xRatio / iconElement.iconZoom) + 0.5
		else
			coordinates[i] = (coordinate - 0.5) * (yRatio / iconElement.iconZoom) + 0.5
		end
	end

	local horizontalInset = 0.15 * iconElement.width
	local verticalInset = 0.15 * iconElement.height

	for _, key in ipairs(CELL_KEYS) do
		local cell = self[key]
		cell.Icon:SetTexCoord(unpack(coordinates))

		local topleftRelativePoint = select(2, cell.Overlay:GetPointByName("TOPLEFT"))
		local bottomrightRelativePoint = select(2, cell.Overlay:GetPointByName("BOTTOMRIGHT"))
		cell.Overlay:ClearAllPoints()

		cell.Overlay:SetPoint("TOPLEFT", topleftRelativePoint, "TOPLEFT", -horizontalInset, verticalInset)
		cell.Overlay:SetPoint("BOTTOMRIGHT", bottomrightRelativePoint, "BOTTOMRIGHT", verticalInset, -verticalInset)
	end

	self:PositionElements()
end

function TargetedSpellsIconDurationMixin:PostCreate(info, OnCooldownDoneCallback)
	if info == nil then
		return
	end

	self:ApplyLayout()

	local group = self:GetGroup()

	self:SetUnit(info.unit)

	self.IconCell.Cooldown:SetCooldownFromDurationObject(info.duration)
	self.IconCellMirror.Cooldown:SetCooldownFromDurationObject(info.duration)

	self.durationBinding:SetDuration(info.duration)
	self.durationBinding:SetEnabled(true)

	self:SetSpellId(info.spellId)

	local durationAlpha = self:SetDuration(info.duration)
	self:ApplyCastAlpha(info.unit, durationAlpha)

	self.Bar:SetValue(Private.Utils.GetCollapseValue(self))

	if group ~= nil and group.GlowImportant then
		self:ShowGlow(self:IsSpellImportant())
	end

	self:SetStartTime(info.startTime)
	self:SetId(info.id)
	self:SetCooldownDoneCallback(info, OnCooldownDoneCallback)
end

function TargetedSpellsIconDurationMixin:SetDurationFont()
	local duration = self:GetElement(Private.Enum.Element.Duration)

	if duration == nil then
		return
	end

	Private.Utils.SetFontIfChanged(
		self.Duration,
		duration.countdownFont,
		duration.countdownFontSize,
		duration.countdownFontFlags[Private.Enum.FontFlags.OUTLINE] and "OUTLINE" or ""
	)

	if duration.countdownFontFlags[Private.Enum.FontFlags.SHADOW] then
		self.Duration:SetShadowOffset(1, -1)
		self.Duration:SetShadowColor(0, 0, 0, 1)
	else
		self.Duration:SetShadowOffset(0, 0)
	end
end

function TargetedSpellsIconDurationMixin:SetFont()
	local cooldown = self:GetElement(Private.Enum.Element.Cooldown)
	if cooldown == nil then
		return
	end

	local fontFlags = cooldown.countdownFontFlags[Private.Enum.FontFlags.OUTLINE] and "OUTLINE" or ""
	local hasShadow = cooldown.countdownFontFlags[Private.Enum.FontFlags.SHADOW]

	for _, key in ipairs(CELL_KEYS) do
		local fontString = self[key].Cooldown:GetCountdownFontString()

		Private.Utils.SafelySetFont(fontString, cooldown.countdownFont, cooldown.countdownFontSize, fontFlags)

		if hasShadow then
			fontString:SetShadowOffset(1, -1)
			fontString:SetShadowColor(0, 0, 0, 1)
		else
			fontString:SetShadowOffset(0, 0)
		end
	end
end

function TargetedSpellsIconDurationMixin:Reset()
	self.durationBinding:SetEnabled(false)
	self.Duration:SetText("")

	self:SetCooldownDoneCallback(nil, nil)
	self.IconCell.Cooldown:Clear()
	self.IconCellMirror.Cooldown:Clear()

	if self.wasInterrupted then
		self.IconCellMirror.InterruptIcon:Hide()
		self.IconCellMirror.Icon:SetDesaturated(false)
	end

	TargetedSpellsMixin.Reset(self)
end
