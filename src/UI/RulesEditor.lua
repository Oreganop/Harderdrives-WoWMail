local _, ns = ...

local Widgets = ns.Widgets
local Editor = {}
ns.RulesEditor = Editor

local ROW_HEIGHT = 26
local COL = { enabled = 0, name = 30, target = 170, search = 300, bags = 560, buttons = 588 }

local frame, content, rowPool

local rulesChanged = ns.Debounce(0.4, function()
	ns.Fire("RULES_CHANGED")
end)

local HELP = table.concat({
	"First matching category wins; reorder with the arrows.",
	"Search: #keyword (#cloth #leather #herb #armor #recipe #boe #gear #epic #tailoring...),",
	"plain text matches item names, ilvl>=400, & and, | or, ! not, ( ) grouping, * everything.",
	"Storage character: Name or Name-Realm. Leave blank for a view-only category (e.g. AH items).",
}, "\n")

local function setSearchValidity(row)
	local ok, err = ns.Search.Validate(strtrim(row.rule.search or ""))
	if strtrim(row.rule.search or "") == "" then
		ok, err = true, nil
	end
	row.Search:SetTextColor(ok and 1 or 1, ok and 1 or 0.3, ok and 1 or 0.3)
	row.searchError = not ok and err or nil
end

local function createRow()
	local row = CreateFrame("Frame", nil, content)
	row:SetHeight(ROW_HEIGHT)

	row.Enabled = Widgets.Check(row, nil, "Enabled", function(checked)
		row.rule.enabled = checked
		rulesChanged()
	end)
	row.Enabled:SetPoint("LEFT", COL.enabled, 0)

	row.Name = Widgets.EditBox(row, 130, function(text)
		row.rule.name = text
		rulesChanged()
	end)
	row.Name:SetPoint("LEFT", COL.name + 6, 0)

	row.Target = Widgets.EditBox(row, 120, function(text)
		row.rule.target = text
		rulesChanged()
	end)
	row.Target:SetPoint("LEFT", COL.target + 6, 0)

	row.Search = Widgets.EditBox(row, 250, function(text)
		row.rule.search = text
		setSearchValidity(row)
		rulesChanged()
	end)
	row.Search:SetPoint("LEFT", COL.search + 6, 0)
	row.Search:HookScript("OnEnter", function(self)
		if row.searchError then
			GameTooltip:SetOwner(self, "ANCHOR_TOP")
			GameTooltip:SetText("Search error: " .. row.searchError, 1, 0.3, 0.3, 1, true)
			GameTooltip:Show()
		end
	end)
	row.Search:HookScript("OnLeave", GameTooltip_Hide)

	row.Bags = Widgets.Check(row, nil, "Offer matching bag items on the Send Mail tab", function(checked)
		row.rule.bags = checked
		rulesChanged()
	end)
	row.Bags:SetPoint("LEFT", COL.bags, 0)

	row.Up = Widgets.Button(row, "^", 24, function()
		ns.Rules.Move(row.index, -1)
		Editor.Refresh()
	end)
	row.Up:SetPoint("LEFT", COL.buttons, 0)
	row.Down = Widgets.Button(row, "v", 24, function()
		ns.Rules.Move(row.index, 1)
		Editor.Refresh()
	end)
	row.Down:SetPoint("LEFT", row.Up, "RIGHT", 2, 0)
	row.Delete = Widgets.Button(row, "X", 24, function()
		ns.Rules.Remove(row.index)
		Editor.Refresh()
	end)
	row.Delete:SetPoint("LEFT", row.Down, "RIGHT", 2, 0)
	Widgets.Tooltip(row.Delete, "Delete this category")
	return row
end

function Editor.Refresh()
	if not frame then
		return
	end
	rowPool:ReleaseAll()
	local rules = ns.db.rules
	for index, rule in ipairs(rules) do
		local row = rowPool:Acquire()
		row.index, row.rule = index, rule
		row:ClearAllPoints()
		row:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -(index - 1) * ROW_HEIGHT)
		row:SetPoint("RIGHT", content, "RIGHT")
		row.Enabled:SetChecked(rule.enabled ~= false)
		row.Name:SetText(rule.name or "")
		row.Target:SetText(rule.target or "")
		row.Search:SetText(rule.search or "")
		row.Name:SetCursorPosition(0)
		row.Target:SetCursorPosition(0)
		row.Search:SetCursorPosition(0)
		row.Bags:SetChecked(rule.bags ~= false)
		row.Up:SetEnabled(index > 1)
		row.Down:SetEnabled(index < #rules)
		setSearchValidity(row)
	end
	content:SetHeight(math.max(1, #rules * ROW_HEIGHT))

	local options = ns.db.options
	frame.Relay:SetText(options.relay or "")
	frame.Limit:SetText(tostring(options.pullLimit))
	frame.KeepFree:SetText(tostring(options.keepFreeSlots))
	frame.SkipCOD:SetChecked(options.skipCOD)
	frame.AutoOpen:SetChecked(options.autoOpen)
	frame.Syndicator:SetChecked(ns.Search.UsingSyndicator())
	frame.Syndicator:SetEnabled(ns.Search.SyndicatorAvailable())
	frame.Syndicator.Label:SetText(ns.Search.SyndicatorAvailable() and "Use Syndicator search"
		or "|cff888888Use Syndicator search (not loaded)|r")
end

local function label(parent, text, anchor, x, y)
	local fs = parent:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	fs:SetPoint("TOPLEFT", anchor, "TOPLEFT", x, y)
	fs:SetText(text)
	return fs
end

local function numberOption(key)
	return function(text)
		local value = tonumber(text)
		if value and value >= 0 then
			ns.db.options[key] = math.floor(value)
		end
	end
end

local function create()
	frame = Widgets.Window("HarderdrivesWowMailRules", 720, 500, ns.title .. " - Categories")
	frame:SetPoint("CENTER")
	frame:SetFrameStrata("DIALOG")

	local inset = 14
	-- Options
	label(frame, "Relay character", frame, inset, -32)
	frame.Relay = Widgets.EditBox(frame, 130, function(text)
		ns.db.options.relay = text
		rulesChanged()
	end)
	frame.Relay:SetPoint("TOPLEFT", frame, "TOPLEFT", inset + 6, -46)
	Widgets.Tooltip(frame.Relay, "Characters other than the relay mail every storage item to the relay;"
		.. " the relay mails each item on to its category's storage character. Leave blank to send direct.")

	label(frame, "Pull limit", frame, 160, -32)
	frame.Limit = Widgets.EditBox(frame, 40, numberOption("pullLimit"))
	frame.Limit:SetPoint("TOPLEFT", frame, "TOPLEFT", 166, -46)
	frame.Limit:SetNumeric(true)
	Widgets.Tooltip(frame.Limit, "New bag stacks per pull (12 fills one outgoing mail). 0 = until bags are full."
		.. " Attachments that merge into stacks already in your bags don't count.")

	label(frame, "Keep free", frame, 225, -32)
	frame.KeepFree = Widgets.EditBox(frame, 30, numberOption("keepFreeSlots"))
	frame.KeepFree:SetPoint("TOPLEFT", frame, "TOPLEFT", 231, -46)
	frame.KeepFree:SetNumeric(true)
	Widgets.Tooltip(frame.KeepFree, "Stop pulling into new slots when this many bag slots are left.")

	frame.SkipCOD = Widgets.Check(frame, "Skip COD mail", nil, function(checked)
		ns.db.options.skipCOD = checked
	end)
	frame.SkipCOD:SetPoint("TOPLEFT", frame, "TOPLEFT", 280, -42)
	frame.AutoOpen = Widgets.Check(frame, "Open with mailbox", nil, function(checked)
		ns.db.options.autoOpen = checked
	end)
	frame.AutoOpen:SetPoint("TOPLEFT", frame, "TOPLEFT", 390, -42)
	frame.Syndicator = Widgets.Check(frame, "Use Syndicator search", "Use Baganator/Syndicator's search engine"
		.. " for category searches, so any search that works in Baganator works here.", function(checked)
		ns.db.options.engine = checked and "auto" or "builtin"
		Editor.Refresh()
		rulesChanged()
	end)
	frame.Syndicator:SetPoint("TOPLEFT", frame, "TOPLEFT", 520, -42)

	-- Column headers
	local headerY = -76
	label(frame, "On", frame, inset + COL.enabled + 2, headerY)
	label(frame, "Category", frame, inset + COL.name + 6, headerY)
	label(frame, "Storage character", frame, inset + COL.target + 6, headerY)
	label(frame, "Search", frame, inset + COL.search + 6, headerY)
	label(frame, "Bags", frame, inset + COL.bags - 2, headerY)

	local scroll
	scroll, content = Widgets.Scroll(frame)
	scroll:SetPoint("TOPLEFT", frame, "TOPLEFT", inset, headerY - 16)
	scroll:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -34, 110)
	rowPool = Widgets.Pool(createRow)

	local add = Widgets.Button(frame, "Add category", 110, function()
		ns.Rules.Add()
		Editor.Refresh()
	end)
	add:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", inset, 78)

	local help = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	help:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", inset, 12)
	help:SetPoint("RIGHT", frame, "RIGHT", -inset, 0)
	help:SetJustifyH("LEFT")
	help:SetSpacing(2)
	help:SetText(HELP)

	frame:SetScript("OnShow", Editor.Refresh)
end

function Editor.Toggle()
	if not frame then
		create()
	end
	frame:SetShown(not frame:IsShown())
end

function Editor.Show()
	if not frame then
		create()
	end
	frame:Show()
end
