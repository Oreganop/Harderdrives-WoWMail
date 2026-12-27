local _, ns = ...

local Widgets = {}
ns.Widgets = Widgets

local API_CreateFrame = CreateFrame

Widgets.ITEM_SIZE = 37
Widgets.ITEM_GAP = 4

function Widgets.Window(name, width, height, titleText)
	local frame = API_CreateFrame("Frame", name, UIParent, "BasicFrameTemplateWithInset")
	frame:SetSize(width, height)
	frame:SetFrameStrata("HIGH")
	frame:SetClampedToScreen(true)
	frame:SetMovable(true)
	frame:EnableMouse(true)
	frame:RegisterForDrag("LeftButton")
	frame:SetScript("OnDragStart", frame.StartMoving)
	frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
	frame:Hide()

	local title = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	title:SetPoint("TOP", frame, "TOP", 0, -5)
	title:SetText(titleText)
	frame.Title = title
	table.insert(UISpecialFrames, name)
	return frame
end

function Widgets.Button(parent, text, width, onClick)
	local button = API_CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
	button:SetSize(width or 80, 22)
	button:SetText(text)
	button:SetScript("OnClick", onClick)
	return button
end

function Widgets.Check(parent, label, tooltip, onClick)
	local check = API_CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
	check:SetSize(24, 24)
	if label then
		local text = check:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		text:SetPoint("LEFT", check, "RIGHT", 2, 0)
		text:SetText(label)
		check.Label = text
	end
	check:SetScript("OnClick", function(self)
		onClick(self:GetChecked() and true or false)
	end)
	if tooltip then
		Widgets.Tooltip(check, tooltip)
	end
	return check
end

function Widgets.EditBox(parent, width, onChange)
	local box = API_CreateFrame("EditBox", nil, parent, "InputBoxTemplate")
	box:SetSize(width, 20)
	box:SetAutoFocus(false)
	box:SetScript("OnEnterPressed", box.ClearFocus)
	box:SetScript("OnEscapePressed", box.ClearFocus)
	box:SetScript("OnTextChanged", function(self, userInput)
		if userInput then
			onChange(self:GetText())
		end
	end)
	return box
end

function Widgets.Tooltip(frame, text)
	frame:HookScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetText(text, 1, 1, 1, 1, true)
		GameTooltip:Show()
	end)
	frame:HookScript("OnLeave", GameTooltip_Hide)
end

-- Scroll area whose child is laid out by the caller. Returns scrollFrame, content.
function Widgets.Scroll(parent)
	local scroll = API_CreateFrame("ScrollFrame", nil, parent, "UIPanelScrollFrameTemplate")
	local content = API_CreateFrame("Frame", nil, scroll)
	content:SetSize(1, 1)
	scroll:SetScrollChild(content)
	scroll:SetScript("OnSizeChanged", function(self, width)
		content:SetWidth(width)
	end)
	return scroll, content
end

-- Item slot -----------------------------------------------------------------
local function itemOnEnter(self)
	local item = self.item
	if not item then
		return
	end
	GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
	if item.link then
		GameTooltip:SetHyperlink(item.link)
	else
		GameTooltip:SetText(item.name or "?")
	end
	GameTooltip:AddLine(" ")
	GameTooltip:AddLine(string.format("%d in %d stack%s", item.count, item.stacks, item.stacks == 1 and "" or "s"), 1, 1, 1)
	local r, g, b = ns.ExpiryColor(item.daysLeft)
	if item.inTransit then
		GameTooltip:AddLine("Sent " .. date("%b %d", item.sentAt) .. " - not yet seen in that mailbox", 0.6, 0.8, 1)
	end
	GameTooltip:AddLine((item.returned and "Deleted in " or "Returns in ") .. ns.FormatDaysLong(item.daysLeft), r, g, b)
	if item.returned then
		GameTooltip:AddLine("Returned mail is deleted when it expires.", 1, 0.3, 0.3, true)
	end
	if self.clickable then
		GameTooltip:AddLine("Click: take soonest-expiring stack", 0.5, 0.8, 0.5)
		GameTooltip:AddLine("Shift-click: take all stacks", 0.5, 0.8, 0.5)
	end
	GameTooltip:Show()
end

function Widgets.ItemButton(parent, onClick)
	local button = API_CreateFrame("Button", nil, parent)
	button:SetSize(Widgets.ITEM_SIZE, Widgets.ITEM_SIZE)
	button:RegisterForClicks("LeftButtonUp", "RightButtonUp")

	local icon = button:CreateTexture(nil, "ARTWORK")
	icon:SetAllPoints()
	icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
	button.Icon = icon

	local border = button:CreateTexture(nil, "OVERLAY")
	border:SetTexture("Interface\\Buttons\\UI-ActionButton-Border")
	border:SetBlendMode("ADD")
	border:SetPoint("CENTER")
	border:SetSize(Widgets.ITEM_SIZE * 1.8, Widgets.ITEM_SIZE * 1.8)
	button.Border = border

	local returned = button:CreateTexture(nil, "OVERLAY", nil, 1)
	returned:SetColorTexture(1, 0.1, 0.1, 0.9)
	returned:SetPoint("TOPLEFT")
	returned:SetSize(6, 6)
	button.Returned = returned

	local count = button:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
	count:SetPoint("BOTTOMRIGHT", -2, 2)
	button.Count = count

	local expiry = button:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall")
	expiry:SetPoint("TOPRIGHT", -1, -2)
	button.Expiry = expiry

	button:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
	button:SetScript("OnEnter", itemOnEnter)
	button:SetScript("OnLeave", GameTooltip_Hide)
	button:SetScript("OnClick", function(self, mouseButton)
		if self.clickable and self.item then
			onClick(self.item, mouseButton)
		end
	end)

	function button:SetItem(item, clickable)
		self.item = item
		self.clickable = clickable
		self.Icon:SetTexture(item.texture or 134400)
		self.Icon:SetDesaturated(item.inTransit and true or false)
		self.Count:SetText(item.count > 1 and item.count or "")
		self.Expiry:SetText(ns.FormatDays(item.daysLeft))
		self.Expiry:SetTextColor(ns.ExpiryColor(item.daysLeft))
		self.Returned:SetShown(item.returned)
		local quality = item.quality or 1
		if quality >= 2 and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[quality] then
			local c = ITEM_QUALITY_COLORS[quality]
			self.Border:SetVertexColor(c.r, c.g, c.b)
			self.Border:Show()
		else
			self.Border:Hide()
		end
		self:Show()
	end

	return button
end

-- Simple frame pool: Acquire() reuses hidden frames, ReleaseAll() hides them.
function Widgets.Pool(create)
	local pool = { frames = {}, used = 0 }
	function pool:Acquire()
		self.used = self.used + 1
		local frame = self.frames[self.used]
		if not frame then
			frame = create()
			self.frames[self.used] = frame
		end
		frame:Show()
		return frame
	end
	function pool:ReleaseAll()
		for _, frame in ipairs(self.frames) do
			frame:Hide()
		end
		self.used = 0
	end
	return pool
end
