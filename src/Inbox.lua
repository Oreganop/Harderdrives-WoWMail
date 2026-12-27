local _, ns = ...

-- Reads the visible (loaded) part of the inbox into a flat list of attachments.

local Inbox = {}
ns.Inbox = Inbox

local API_GetInboxNumItems = GetInboxNumItems
local API_GetInboxHeaderInfo = GetInboxHeaderInfo
local API_GetInboxItem = GetInboxItem
local API_GetInboxItemLink = GetInboxItemLink

Inbox.entries = {}
Inbox.shown, Inbox.total = 0, 0
Inbox.scannedAt = 0

-- Gear with the same itemID can differ (ilvl, sockets), so it groups by link.
function Inbox.GroupKey(details)
	if (details.classID == 2 or details.classID == 4) and details.link then
		return details.link
	end
	return details.itemID or details.link or details.name
end

function Inbox.Scan()
	local entries = {}
	local shown, total = API_GetInboxNumItems()
	local pending = false
	for mail = 1, shown do
		local _, _, sender, subject, _, cod, daysLeft, numAttachments, _, wasReturned = API_GetInboxHeaderInfo(mail)
		if numAttachments and numAttachments > 0 then
			for attach = 1, ns.MAX_RECEIVE do
				local name, itemID, texture, count, quality = API_GetInboxItem(mail, attach)
				if name or itemID then
					local link = API_GetInboxItemLink(mail, attach)
					local details = ns.Search.BuildDetails({
						itemID = itemID, link = link, name = name, quality = quality, count = count,
					})
					local entry = {
						mail = mail,
						attach = attach,
						sender = sender,
						subject = subject,
						daysLeft = daysLeft or 0,
						returned = wasReturned and true or false,
						cod = cod or 0,
						itemID = itemID or details.itemID,
						link = link,
						name = name or details.name,
						texture = texture,
						count = count or 1,
						quality = quality or details.quality,
						details = details,
					}
					entry.rule = ns.Rules.Classify(details)
					entry.key = Inbox.GroupKey(details)
					pending = pending or details.pending
					table.insert(entries, entry)
				end
			end
		end
	end
	Inbox.entries, Inbox.shown, Inbox.total = entries, shown, total or shown
	Inbox.scannedAt = time()
	Inbox.pending = pending
	return entries
end

-- Free room in partial stacks already in the bags, by itemID.
function Inbox.BagStackRoom()
	local room = {}
	local lastBag = (NUM_BAG_SLOTS or 4) + (NUM_REAGENTBAG_SLOTS or 0)
	for bag = 0, lastBag do
		for slot = 1, ns.API.GetContainerNumSlots(bag) or 0 do
			local info = ns.API.GetContainerItemInfo(bag, slot)
			if info and info.itemID then
				local maxStack = select(8, ns.API.GetItemInfo(info.itemID))
				if maxStack and maxStack > 1 and info.stackCount < maxStack then
					room[info.itemID] = (room[info.itemID] or 0) + maxStack - info.stackCount
				end
			end
		end
	end
	return room
end

-- Pull order: attachments that merge into bag stacks (no new slot needed),
-- then soonest to expire, returned mail first on ties (it is deleted, not bounced),
-- then older mail.
function Inbox.SortForPull(entries, stackRoom)
	for _, entry in ipairs(entries) do
		local room = entry.itemID and stackRoom[entry.itemID] or 0
		entry.fitsStack = entry.count <= room
	end
	table.sort(entries, function(a, b)
		if a.fitsStack ~= b.fitsStack then
			return a.fitsStack
		end
		if math.abs(a.daysLeft - b.daysLeft) > 0.01 then
			return a.daysLeft < b.daysLeft
		end
		if a.returned ~= b.returned then
			return a.returned
		end
		if a.mail ~= b.mail then
			return a.mail > b.mail
		end
		return a.attach < b.attach
	end)
	return entries
end

local rescan
local pendingRetries = 0
rescan = ns.Debounce(0.2, function()
	if not ns.MailboxOpen() then
		return
	end
	Inbox.Scan()
	ns.Fire("INBOX_SCANNED")
	-- Syndicator's search data loads without an event we can watch, so poll a few times.
	if Inbox.pending and pendingRetries < 5 then
		pendingRetries = pendingRetries + 1
		C_Timer.After(1, rescan)
	elseif not Inbox.pending then
		pendingRetries = 0
	end
end)
Inbox.RequestScan = rescan

ns.On("MAIL_SHOW", function()
	CheckInbox()
	rescan()
	ns.Fire("MAILBOX_OPENED")
end)

ns.On("MAIL_INBOX_UPDATE", rescan)

ns.On("MAIL_CLOSED", function()
	ns.Fire("MAILBOX_CLOSED")
end)

-- Item names/levels arrive asynchronously; re-categorize once they do.
ns.On("GET_ITEM_INFO_RECEIVED", function()
	if Inbox.pending then
		rescan()
	end
end)

ns.Listen("RULES_CHANGED", rescan)
