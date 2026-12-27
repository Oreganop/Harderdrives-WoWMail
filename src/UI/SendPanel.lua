local _, ns = ...

-- Strip beside the Send Mail tab: one button per destination with bag items
-- bound for it. Clicking fills recipient, subject and up to 12 attachments.

local Widgets = ns.Widgets

local panel, pool

local function refresh()
	if not panel or not panel:IsShown() then
		return
	end
	pool:ReleaseAll()
	local plan = ns.Send.Plan()
	local previous
	for _, group in ipairs(plan) do
		local button = pool:Acquire()
		button.group = group
		button:SetText(string.format("%s (%d)", ns.ShortName(group.destination), #group.items))
		button:ClearAllPoints()
		if previous then
			button:SetPoint("TOPLEFT", previous, "BOTTOMLEFT", 0, -4)
		else
			button:SetPoint("TOPLEFT", panel, "TOPLEFT", 10, -30)
		end
		previous = button
	end
	panel.Empty:SetShown(#plan == 0)
	panel:SetHeight(math.max(70, 40 + #plan * 26))
end

local refreshSoon = ns.Debounce(0.2, refresh)

local function buttonOnEnter(self)
	local group = self.group
	GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
	GameTooltip:SetText("Mail to " .. ns.ShortName(group.destination), 1, 1, 1)
	GameTooltip:AddLine(table.concat(group.ruleNames, ", "), 0.7, 0.7, 0.7, true)
	GameTooltip:AddLine(string.format("%d stacks in bags; attaches up to %d per mail.", #group.items, ns.MAX_SEND), 0.5, 0.8, 0.5, true)
	GameTooltip:Show()
end

local function create()
	panel = CreateFrame("Frame", "HarderdrivesWowMailSendPanel", SendMailFrame, "BasicFrameTemplateWithInset")
	panel:SetSize(190, 70)
	panel:SetPoint("TOPLEFT", MailFrame, "TOPRIGHT", 4, 0)
	if panel.CloseButton then
		panel.CloseButton:Hide()
	end
	local title = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	title:SetPoint("TOP", 0, -5)
	title:SetText("Send to storage")
	panel.Empty = panel:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	panel.Empty:SetPoint("TOPLEFT", 12, -32)
	panel.Empty:SetPoint("RIGHT", -12, 0)
	panel.Empty:SetJustifyH("LEFT")
	panel.Empty:SetText("No bag items match a rule with a storage character.")
	pool = Widgets.Pool(function()
		local button = Widgets.Button(panel, "", 170, function(self)
			ns.Send.Fill(self.group)
			refreshSoon()
		end)
		button:SetScript("OnEnter", buttonOnEnter)
		button:SetScript("OnLeave", GameTooltip_Hide)
		return button
	end)
	panel:SetScript("OnShow", refresh)
	ns.On("BAG_UPDATE_DELAYED", refreshSoon)
	ns.On("MAIL_SEND_SUCCESS", refreshSoon)
	ns.Listen("RULES_CHANGED", refreshSoon)
end

ns.Listen("LOGIN", function()
	if SendMailFrame then
		create()
	end
end)
