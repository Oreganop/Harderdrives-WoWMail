local _, ns = ...

-- Fills the Send Mail form with bag items bound for a storage character.

local Send = {}
ns.Send = Send

local API_GetSendMailItem = GetSendMailItem
local API_ClickSendMailItemButton = ClickSendMailItemButton
local API_CursorHasItem = CursorHasItem
local API_ClearCursor = ClearCursor

local function canMail(info, details)
	if not info.isBound then
		return true
	end
	-- Account-bound items can still go to our own alts.
	return details.tags.warbound or details.tags.boa
end

-- Returns an ordered list of { destination, items = { {bag, slot, rule} }, ruleNames = {} }.
function Send.Plan()
	local byDest, plan = {}, {}
	local ruleOrder = {}
	for index, rule in ipairs(ns.db.rules) do
		ruleOrder[rule] = index
	end
	local lastBag = (NUM_BAG_SLOTS or 4) + (NUM_REAGENTBAG_SLOTS or 0)
	for bag = 0, lastBag do
		for slot = 1, ns.API.GetContainerNumSlots(bag) or 0 do
			local info = ns.API.GetContainerItemInfo(bag, slot)
			if info and info.itemID and not info.isLocked then
				local details = ns.Search.BuildDetails({
					itemID = info.itemID, link = info.hyperlink, quality = info.quality, count = info.stackCount,
				})
				local rule = ns.Rules.Classify(details)
				local dest = not rule.uncategorized and rule.bags ~= false and ns.Rules.Destination(rule)
				if dest and canMail(info, details) then
					local group = byDest[dest:lower()]
					if not group then
						group = { destination = dest, items = {}, ruleNames = {}, seenRules = {} }
						byDest[dest:lower()] = group
						table.insert(plan, group)
					end
					table.insert(group.items, { bag = bag, slot = slot, rule = rule })
					if not group.seenRules[rule] then
						group.seenRules[rule] = true
						table.insert(group.ruleNames, rule.name)
					end
				end
			end
		end
	end
	for _, group in ipairs(plan) do
		table.sort(group.items, function(a, b)
			if a.rule ~= b.rule then
				return ruleOrder[a.rule] < ruleOrder[b.rule]
			end
			if a.bag ~= b.bag then
				return a.bag < b.bag
			end
			return a.slot < b.slot
		end)
	end
	return plan
end

local function freeAttachmentSlots()
	local free = 0
	for i = 1, ns.MAX_SEND do
		if not API_GetSendMailItem(i) then
			free = free + 1
		end
	end
	return free
end

function Send.Fill(group)
	if not (SendMailFrame and SendMailFrame:IsShown()) then
		ns.Print("Open the Send Mail tab first.")
		return
	end
	if InCombatLockdown() then
		return
	end
	SendMailNameEditBox:SetText(ns.ShortName(group.destination))
	if strtrim(SendMailSubjectEditBox:GetText() or "") == "" then
		SendMailSubjectEditBox:SetText("Harderdrives: " .. table.concat(group.ruleNames, ", "))
	end
	local attached = 0
	for _, item in ipairs(group.items) do
		if freeAttachmentSlots() == 0 then
			break
		end
		ns.API.PickupContainerItem(item.bag, item.slot)
		API_ClickSendMailItemButton()
		if API_CursorHasItem() then
			-- Refused (soulbound, quest item...): put it back.
			API_ClearCursor()
		else
			attached = attached + 1
		end
	end
	local remaining = #group.items - attached
	ns.Print(string.format("Attached %d stack%s for %s%s.", attached, attached == 1 and "" or "s",
		ns.ShortName(group.destination), remaining > 0 and string.format(" (%d more after this mail)", remaining) or ""))
end
