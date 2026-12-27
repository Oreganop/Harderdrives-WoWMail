local _, ns = ...

-- Takes attachments one at a time. Mail indices shift whenever an emptied mail
-- is deleted, so after every take we wait for the inbox to settle, rescan, and
-- pick the best remaining candidate again.

local Taker = {}
ns.Taker = Taker

local API_TakeInboxItem = TakeInboxItem
local API_GetInboxItemLink = GetInboxItemLink
local API_GetInboxItem = GetInboxItem
local API_After = C_Timer.After
local API_GetTime = GetTime

local STEP_DELAY = 0.15
local TIMEOUT = 3

local job -- { label, filter, limit, taken, moved, skip = {}, waiting }

function Taker.Busy()
	return job ~= nil
end

function Taker.Label()
	return job and job.label
end

local function finish(reason)
	if not job then
		return
	end
	local done = job
	job = nil
	ns.Print(string.format("%s: took %d stack%s (%s).", done.label, done.taken, done.taken == 1 and "" or "s", reason))
	ns.Fire("TAKER_CHANGED")
	ns.Inbox.RequestScan()
end

function Taker.Stop()
	finish("stopped")
end

local step

-- Only the most recently scheduled step runs, so an early nudge replaces the timeout.
local function scheduleStep(delay)
	if not job then
		return
	end
	job.token = job.token + 1
	local current, token = job, job.token
	API_After(delay or STEP_DELAY, function()
		if job == current and job.token == token then
			step()
		end
	end)
end

local function attachKey(entry)
	return entry.mail .. ":" .. entry.attach .. ":" .. (entry.link or entry.name)
end

-- Did the last take land? The slot changed or emptied -> yes.
local function resolveWaiting()
	local waiting = job.waiting
	if not waiting then
		return true
	end
	local link = API_GetInboxItemLink(waiting.mail, waiting.attach)
	local count = select(4, API_GetInboxItem(waiting.mail, waiting.attach))
	if link ~= waiting.link or count ~= waiting.count then
		job.waiting = nil
		job.taken = job.taken + 1
		if not waiting.fitsStack then
			job.newStacks = job.newStacks + 1
		end
		return true
	end
	if API_GetTime() - waiting.at < TIMEOUT then
		return false
	end
	-- Server never moved it (unique item, locked mail...): skip it.
	job.skip[waiting.key] = true
	job.waiting = nil
	return true
end

function step()
	if not job then
		return
	end
	if not ns.MailboxOpen() then
		return finish("mailbox closed")
	end
	if not resolveWaiting() then
		return scheduleStep(0.25)
	end
	if job.limit > 0 and job.newStacks >= job.limit then
		return finish("limit reached")
	end
	if job.maxTakes and job.taken >= job.maxTakes then
		return finish("done")
	end

	local candidates = {}
	for _, entry in ipairs(ns.Inbox.Scan()) do
		if not job.skip[attachKey(entry)] and job.filter(entry)
			and not (ns.db.options.skipCOD and entry.cod > 0) then
			table.insert(candidates, entry)
		end
	end
	ns.Fire("INBOX_SCANNED")
	if #candidates == 0 then
		return finish("no more matches")
	end
	ns.Inbox.SortForPull(candidates, ns.Inbox.BagStackRoom())

	local free = ns.FreeBagSlots()
	local pick
	for _, entry in ipairs(candidates) do
		if entry.fitsStack or free > ns.db.options.keepFreeSlots then
			pick = entry
			break
		end
	end
	if not pick then
		return finish("bags full")
	end

	job.waiting = {
		mail = pick.mail, attach = pick.attach, link = pick.link, count = pick.count,
		fitsStack = pick.fitsStack, key = attachKey(pick), at = API_GetTime(),
	}
	API_TakeInboxItem(pick.mail, pick.attach)
	scheduleStep(TIMEOUT)
end

-- filter(entry) -> bool. limit = max new bag stacks (0 = no limit);
-- merges into existing bag stacks don't count. maxTakes caps attachments taken.
function Taker.Start(label, filter, limit, maxTakes)
	if job then
		Taker.Stop()
	end
	if not ns.MailboxOpen() then
		ns.Print("Open a mailbox first.")
		return
	end
	job = {
		label = label,
		filter = filter,
		limit = limit or ns.db.options.pullLimit,
		maxTakes = maxTakes,
		token = 0,
		taken = 0,
		newStacks = 0,
		skip = {},
	}
	ns.Fire("TAKER_CHANGED")
	step()
end

function Taker.PullTarget(target)
	Taker.Start("Pull for " .. ns.ShortName(target), function(entry)
		return ns.SameName(ns.Rules.Target(entry.rule), target)
	end)
end

function Taker.PullRule(rule)
	Taker.Start("Pull " .. rule.name, function(entry)
		return entry.rule == rule
	end)
end

function Taker.PullItem(key, all)
	Taker.Start("Pull item", function(entry)
		return entry.key == key
	end, 0, not all and 1 or nil)
end

-- The take landed (or the inbox changed under us): move on quickly.
local function nudge()
	if job and job.waiting then
		scheduleStep(STEP_DELAY)
	end
end
ns.On("MAIL_INBOX_UPDATE", nudge)
ns.On("BAG_UPDATE_DELAYED", nudge)

ns.On("UI_ERROR_MESSAGE", function(_, message)
	if not job then
		return
	end
	if message == ERR_INV_FULL then
		finish("bags full")
	elseif job.waiting and (message == ERR_ITEM_MAX_COUNT or message == ERR_MAIL_DATABASE_ERROR) then
		job.skip[job.waiting.key] = true
		job.waiting = nil
		scheduleStep(STEP_DELAY)
	end
end)

ns.Listen("MAILBOX_CLOSED", function()
	if job then
		finish("mailbox closed")
	end
end)
