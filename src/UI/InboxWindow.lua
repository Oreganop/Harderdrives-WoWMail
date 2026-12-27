local _, ns = ...

-- The "inbox as a bag" window: attachments grouped by category, soonest expiry
-- first. Shows the live inbox at a mailbox, or any character's last snapshot.

local Widgets = ns.Widgets
local Window = {}
ns.InboxWindow = Window

local COLUMNS = 9
local PAD = 12
local WIDTH = PAD * 2 + COLUMNS * (Widgets.ITEM_SIZE + Widgets.ITEM_GAP) + 20
local HEIGHT = 540
local LIVE = "__live"

local frame, scroll, content, status, toolbar
local itemPool, headerPool, pullPool
local sourceIndex = 1

local function sources()
	local list = {}
	if ns.MailboxOpen() then
		table.insert(list, LIVE)
	end
	for _, name in ipairs(ns.Ledger.Characters()) do
		if not (ns.MailboxOpen() and ns.IsMe(name)) then
			table.insert(list, name)
		end
	end
	return list
end

local function currentSource()
	local list = sources()
	if sourceIndex > #list then
		sourceIndex = 1
	end
	return list[sourceIndex], #list
end

-- View model -----------------------------------------------------------------
local function liveItems()
	local groups, items = {}, {}
	for _, entry in ipairs(ns.Inbox.entries) do
		local id = tostring(entry.rule) .. "|" .. tostring(entry.key)
		local item = groups[id]
		if not item then
			item = {
				key = entry.key, rule = entry.rule, itemID = entry.itemID, link = entry.link, name = entry.name,
				texture = entry.texture, quality = entry.quality,
				count = 0, stacks = 0, daysLeft = entry.daysLeft, returned = entry.returned,
			}
			groups[id] = item
			table.insert(items, item)
		end
		item.count = item.count + entry.count
		item.stacks = item.stacks + 1
		if entry.daysLeft < item.daysLeft then
			item.daysLeft, item.returned = entry.daysLeft, entry.returned
		end
	end
	return items
end

local function ledgerItems(name)
	local items = ns.Ledger.Items(name)
	for _, item in ipairs(items) do
		local details = ns.Search.BuildDetails(item)
		item.rule = ns.Rules.Classify(details)
	end
	return items
end

local function buildSections(items)
	local byRule, sections = {}, {}
	for _, item in ipairs(items) do
		local section = byRule[item.rule]
		if not section then
			section = { rule = item.rule, items = {}, stacks = 0, soonest = math.huge }
			byRule[item.rule] = section
		end
		table.insert(section.items, item)
		section.stacks = section.stacks + item.stacks
		section.soonest = math.min(section.soonest, item.daysLeft)
	end
	for _, rule in ipairs(ns.db.rules) do
		if byRule[rule] then
			table.insert(sections, byRule[rule])
		end
	end
	if byRule[ns.Rules.UNCATEGORIZED] then
		table.insert(sections, byRule[ns.Rules.UNCATEGORIZED])
	end
	for _, section in ipairs(sections) do
		table.sort(section.items, function(a, b)
			if math.abs(a.daysLeft - b.daysLeft) > 0.01 then
				return a.daysLeft < b.daysLeft
			end
			return (a.name or "") < (b.name or "")
		end)
	end
	return sections
end

-- Actions --------------------------------------------------------------------
local function onItemClick(item, mouseButton)
	if mouseButton == "LeftButton" then
		ns.Taker.PullItem(item.key, IsShiftKeyDown())
	end
end

local function onHeaderClick(self, mouseButton)
	local rule = self.section.rule
	if mouseButton == "RightButton" then
		if self.live then
			ns.Taker.PullRule(rule)
		end
		return
	end
	local collapsed = ns.db.window.collapsed
	collapsed[rule.name] = not collapsed[rule.name] or nil
	Window.Refresh()
end

local function headerOnEnter(self)
	local rule = self.section.rule
	GameTooltip:SetOwner(self, "ANCHOR_TOP")
	GameTooltip:SetText(rule.name, 1, 1, 1)
	if rule.search ~= "" then
		GameTooltip:AddLine(rule.search, 0.7, 0.7, 0.7, true)
	end
	local target = ns.Rules.Target(rule)
	GameTooltip:AddLine(target and ("Storage: " .. ns.ShortName(target)) or "No storage character", 0.6, 0.8, 1)
	GameTooltip:AddLine("Click: collapse / expand", 0.5, 0.8, 0.5)
	if self.live then
		local limit = ns.db.options.pullLimit
		GameTooltip:AddLine(string.format("Right-click: take %s from this category",
			limit > 0 and ("up to " .. limit .. " stacks") or "everything"), 0.5, 0.8, 0.5)
	end
	GameTooltip:Show()
end

-- Layout ---------------------------------------------------------------------
local function layoutToolbar(live)
	pullPool:ReleaseAll()
	local x, y = 0, 0
	local width = toolbar:GetWidth()
	local function place(button)
		local w = button:GetWidth()
		if x > 0 and x + w > width then
			x, y = 0, y - 24
		end
		button:ClearAllPoints()
		button:SetPoint("TOPLEFT", toolbar, "TOPLEFT", x, y)
		x = x + w + 4
	end
	if not live then
		toolbar:SetHeight(1)
		return
	end
	if ns.Taker.Busy() then
		local stop = pullPool:Acquire()
		stop:SetText("Stop: " .. ns.Taker.Label())
		stop:SetWidth(stop:GetTextWidth() + 24)
		stop.target = nil
		place(stop)
	else
		local stacksByTarget = {}
		for _, entry in ipairs(ns.Inbox.entries) do
			local target = ns.Rules.Target(entry.rule)
			if target then
				stacksByTarget[target:lower()] = (stacksByTarget[target:lower()] or 0) + 1
			end
		end
		for _, target in ipairs(ns.Rules.Targets()) do
			local stacks = stacksByTarget[target:lower()]
			if stacks then
				local button = pullPool:Acquire()
				button:SetText(string.format("Pull for %s (%d)", ns.ShortName(target), stacks))
				button:SetWidth(button:GetTextWidth() + 24)
				button.target = target
				place(button)
			end
		end
	end
	toolbar:SetHeight(-y + 22)
end

local function statusText(source)
	if source == LIVE then
		local inbox = ns.Inbox
		local text = string.format("Inbox: %d of %d mails loaded, %d stacks", inbox.shown, inbox.total, #inbox.entries)
		if inbox.total > inbox.shown then
			text = text .. "\n|cffaaaaaa" .. (inbox.total - inbox.shown)
				.. " more mails are hidden until loaded mail is cleared (Refresh to reload).|r"
		end
		return text
	end
	local record = ns.db.ledger[source]
	local parts = { ns.ShortName(source) }
	if record.scannedAt > 0 then
		table.insert(parts, string.format("snapshot %s ago, %d of %d mails",
			ns.FormatDays((time() - record.scannedAt) / ns.DAY), record.shown, record.total))
	else
		table.insert(parts, "never scanned")
	end
	if record.inTransit and #record.inTransit > 0 then
		table.insert(parts, #record.inTransit .. " stacks sent since")
	end
	return table.concat(parts, " - ")
end

function Window.Refresh()
	if not frame or not frame:IsShown() then
		return
	end
	local source, count = currentSource()
	frame.Prev:SetEnabled(count > 1)
	frame.Next:SetEnabled(count > 1)
	frame.Refresh:SetEnabled(ns.MailboxOpen())
	if not source then
		status:SetText("Open a mailbox to see its contents.")
		itemPool:ReleaseAll()
		headerPool:ReleaseAll()
		layoutToolbar(false)
		return
	end
	local live = source == LIVE
	frame.Source:SetText(live and "This mailbox" or ns.ShortName(source))
	status:SetText(statusText(source))
	layoutToolbar(live)
	scroll:ClearAllPoints()
	scroll:SetPoint("TOPLEFT", toolbar, "BOTTOMLEFT", 0, -6)
	scroll:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -PAD - 22, 40)

	local sections = buildSections(live and liveItems() or ledgerItems(source))
	itemPool:ReleaseAll()
	headerPool:ReleaseAll()
	local step = Widgets.ITEM_SIZE + Widgets.ITEM_GAP
	local y = 0
	local collapsed = ns.db.window.collapsed
	for _, section in ipairs(sections) do
		local rule = section.rule
		local header = headerPool:Acquire()
		header.section, header.live = section, live
		header:ClearAllPoints()
		header:SetPoint("TOPLEFT", content, "TOPLEFT", 0, y)
		header:SetPoint("RIGHT", content, "RIGHT")
		local target = ns.Rules.Target(rule)
		local r, g, b = ns.ExpiryColor(section.soonest)
		header.Text:SetText(string.format("%s %s%s", collapsed[rule.name] and "+" or "-", rule.name,
			target and ("  |cff88bbff> " .. ns.ShortName(target) .. "|r") or ""))
		header.Info:SetText(string.format("%d stacks  %s", section.stacks, ns.ColorText(ns.FormatDays(section.soonest), r, g, b)))
		y = y - 20
		if not collapsed[rule.name] then
			for index, item in ipairs(section.items) do
				local col = (index - 1) % COLUMNS
				if col == 0 and index > 1 then
					y = y - step
				end
				local button = itemPool:Acquire()
				button:ClearAllPoints()
				button:SetPoint("TOPLEFT", content, "TOPLEFT", col * step, y)
				button:SetItem(item, live)
			end
			y = y - step - 6
		end
	end
	content:SetHeight(math.max(1, -y))
end

local refreshSoon = ns.Debounce(0.05, Window.Refresh)

-- Construction ---------------------------------------------------------------
local function create()
	frame = Widgets.Window("HarderdrivesWowMailInbox", WIDTH, HEIGHT, ns.title)
	ns.db.window.collapsed = ns.db.window.collapsed or {}

	frame.Prev = Widgets.Button(frame, "<", 24, function()
		sourceIndex = sourceIndex - 1
		if sourceIndex < 1 then
			sourceIndex = select(2, currentSource())
		end
		Window.Refresh()
	end)
	frame.Prev:SetPoint("TOPLEFT", frame, "TOPLEFT", PAD, -30)
	frame.Next = Widgets.Button(frame, ">", 24, function()
		sourceIndex = sourceIndex + 1
		Window.Refresh()
	end)
	frame.Next:SetPoint("LEFT", frame.Prev, "RIGHT", 2, 0)
	frame.Source = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	frame.Source:SetPoint("LEFT", frame.Next, "RIGHT", 8, 0)

	status = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	status:SetPoint("TOPLEFT", frame.Prev, "BOTTOMLEFT", 0, -6)
	status:SetPoint("RIGHT", frame, "RIGHT", -PAD, 0)
	status:SetJustifyH("LEFT")

	toolbar = CreateFrame("Frame", nil, frame)
	toolbar:SetPoint("TOPLEFT", status, "BOTTOMLEFT", 0, -6)
	toolbar:SetPoint("RIGHT", frame, "RIGHT", -PAD, 0)
	toolbar:SetHeight(1)
	pullPool = Widgets.Pool(function()
		return Widgets.Button(toolbar, "", 80, function(self)
			if self.target then
				ns.Taker.PullTarget(self.target)
			else
				ns.Taker.Stop()
			end
		end)
	end)

	scroll, content = Widgets.Scroll(frame)

	itemPool = Widgets.Pool(function()
		return Widgets.ItemButton(content, onItemClick)
	end)
	headerPool = Widgets.Pool(function()
		local header = CreateFrame("Button", nil, content)
		header:SetHeight(18)
		header:RegisterForClicks("LeftButtonUp", "RightButtonUp")
		header:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
		header.Text = header:CreateFontString(nil, "OVERLAY", "GameFontNormal")
		header.Text:SetPoint("LEFT", 2, 0)
		header.Info = header:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		header.Info:SetPoint("RIGHT", -2, 0)
		header:SetScript("OnClick", onHeaderClick)
		header:SetScript("OnEnter", headerOnEnter)
		header:SetScript("OnLeave", GameTooltip_Hide)
		return header
	end)

	local rules = Widgets.Button(frame, "Rules", 70, function()
		ns.RulesEditor.Toggle()
	end)
	rules:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", PAD, 10)
	frame.Refresh = Widgets.Button(frame, "Refresh", 70, function()
		CheckInbox()
		ns.Inbox.RequestScan()
	end)
	frame.Refresh:SetPoint("LEFT", rules, "RIGHT", 4, 0)
	Widgets.Tooltip(frame.Refresh, "Ask the server for more mail. It only answers about once a minute.")

	local legend = frame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	legend:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -PAD, 16)
	legend:SetText("|TInterface\\Buttons\\WHITE8X8:8:8:0:0:8:8:0:8:0:8:255:26:26|t returned (deleted at expiry)")

	frame:SetScript("OnShow", Window.Refresh)
end

function Window.Show(attachToMail)
	if not frame then
		create()
	end
	frame:ClearAllPoints()
	if attachToMail and MailFrame and MailFrame:IsShown() then
		frame:SetPoint("TOPLEFT", MailFrame, "TOPRIGHT", 4, 0)
		sourceIndex = 1
	else
		frame:SetPoint("CENTER")
	end
	frame:Show()
	Window.Refresh()
end

function Window.Hide()
	if frame then
		frame:Hide()
	end
end

function Window.Toggle()
	if frame and frame:IsShown() then
		frame:Hide()
	else
		Window.Show(ns.MailboxOpen())
	end
end

ns.Listen("TOGGLE_MAIN", Window.Toggle)
ns.Listen("INBOX_SCANNED", refreshSoon)
ns.Listen("TAKER_CHANGED", refreshSoon)
ns.Listen("RULES_CHANGED", refreshSoon)
ns.Listen("LEDGER_CHANGED", refreshSoon)

ns.Listen("MAILBOX_OPENED", function()
	if ns.db.options.autoOpen then
		Window.Show(true)
	end
end)

ns.Listen("MAILBOX_CLOSED", function()
	if frame and frame:IsShown() then
		frame:Hide()
	end
end)

-- Toggle button on the Blizzard inbox; the Send tab gets its own side panel.
ns.Listen("LOGIN", function()
	if not InboxFrame then
		return
	end
	if SendMailFrame then
		SendMailFrame:HookScript("OnShow", Window.Hide)
	end
	InboxFrame:HookScript("OnShow", function()
		if ns.db.options.autoOpen and ns.MailboxOpen() then
			Window.Show(true)
		end
	end)
	local button = Widgets.Button(InboxFrame, "Storage", 70, Window.Toggle)
	if OpenAllMail then
		button:SetPoint("LEFT", OpenAllMail, "RIGHT", 6, 0)
	else
		button:SetPoint("BOTTOMRIGHT", MailFrame, "BOTTOMRIGHT", -12, 8)
	end
	Widgets.Tooltip(button, ns.title .. ": browse and pull attachments by category.")
end)
