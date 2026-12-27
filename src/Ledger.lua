local _, ns = ...

-- Account-wide record of what each character has in its mailbox, so the relay
-- can see what is stored on every drive (and when it bounces) without logging in.
--
-- ledger[name] = {
--   scannedAt, shown, total,
--   items = { { key, itemID, link, name, texture, quality, count, stacks, expiresAt, returned } },
--   inTransit = { { itemID, link, name, texture, quality, count, sentAt, expiresAt, from } },
-- }

local Ledger = {}
ns.Ledger = Ledger

local API_GetSendMailItem = GetSendMailItem
local API_GetSendMailItemLink = GetSendMailItemLink

function Ledger.Record(entries, shown, total)
	local now = time()
	local groups, items = {}, {}
	for _, entry in ipairs(entries) do
		local expiresAt = now + entry.daysLeft * ns.DAY
		local group = groups[entry.key]
		if not group then
			group = {
				key = entry.key, itemID = entry.itemID, link = entry.link, name = entry.name,
				texture = entry.texture, quality = entry.quality,
				count = 0, stacks = 0, expiresAt = expiresAt, returned = false,
			}
			groups[entry.key] = group
			table.insert(items, group)
		end
		group.count = group.count + entry.count
		group.stacks = group.stacks + 1
		if expiresAt < group.expiresAt then
			group.expiresAt = expiresAt
			group.returned = entry.returned
		end
	end
	ns.db.ledger[ns.PlayerName()] = {
		scannedAt = now,
		shown = shown,
		total = total,
		items = items,
		-- Anything sent to us before this scan has arrived and is in the items list.
		inTransit = {},
	}
end

function Ledger.Characters()
	local names = {}
	for name in pairs(ns.db.ledger) do
		table.insert(names, name)
	end
	table.sort(names)
	return names
end

-- Items for a character, with in-transit mail folded in. Each result has daysLeft.
function Ledger.Items(name)
	local record = ns.db.ledger[name]
	if not record then
		return {}
	end
	local now, result = time(), {}
	for _, item in ipairs(record.items or {}) do
		local copy = CopyTable(item)
		copy.daysLeft = (item.expiresAt - now) / ns.DAY
		table.insert(result, copy)
	end
	for _, sent in ipairs(record.inTransit or {}) do
		local copy = CopyTable(sent)
		copy.key = "transit:" .. (sent.link or sent.itemID)
		copy.stacks = 1
		copy.inTransit = true
		copy.daysLeft = (sent.expiresAt - now) / ns.DAY
		table.insert(result, copy)
	end
	return result
end

-- Mail we send to our own characters: remember the attachments until that
-- character next opens its mailbox.
local outgoing

local function onSendMail(recipient)
	local target = ns.NormalizeName(recipient)
	if not target or not ns.db.characters[target] then
		outgoing = nil
		return
	end
	outgoing = { target = target, items = {} }
	for i = 1, ns.MAX_SEND do
		local name, itemID, texture, count, quality = API_GetSendMailItem(i)
		if name then
			table.insert(outgoing.items, {
				itemID = itemID, link = API_GetSendMailItemLink(i), name = name,
				texture = texture, quality = quality, count = count or 1,
			})
		end
	end
end

if SendMail then
	hooksecurefunc("SendMail", onSendMail)
end

ns.On("MAIL_SEND_SUCCESS", function()
	if not outgoing then
		return
	end
	local now = time()
	local record = ns.db.ledger[outgoing.target]
	if not record then
		record = { scannedAt = 0, shown = 0, total = 0, items = {}, inTransit = {} }
		ns.db.ledger[outgoing.target] = record
	end
	record.inTransit = record.inTransit or {}
	for _, item in ipairs(outgoing.items) do
		item.sentAt = now
		item.expiresAt = now + ns.MAIL_LIFETIME_DAYS * ns.DAY
		item.from = ns.PlayerName()
		table.insert(record.inTransit, item)
	end
	outgoing = nil
	ns.Fire("LEDGER_CHANGED")
end)

ns.On("MAIL_FAILED", function()
	outgoing = nil
end)

ns.Listen("INBOX_SCANNED", function()
	local inbox = ns.Inbox
	Ledger.Record(inbox.entries, inbox.shown, inbox.total)
end)
