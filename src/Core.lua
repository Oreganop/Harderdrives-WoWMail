local addonName, ns = ...

ns.title = "Harderdrives: WoW Mail"
ns.prefix = "|cff66ccffHDWM|r"

-- WoW Globals (C_Item/C_Container exist on every current flavour; fall back for safety)
local API_C_Item = C_Item or {}
local API_C_Container = C_Container
local API_CreateFrame = CreateFrame
local API_After = C_Timer.After

ns.API = {
	GetItemInfo = API_C_Item.GetItemInfo or GetItemInfo,
	GetItemInfoInstant = API_C_Item.GetItemInfoInstant or GetItemInfoInstant,
	GetDetailedItemLevelInfo = API_C_Item.GetDetailedItemLevelInfo or GetDetailedItemLevelInfo,
	RequestLoadItemDataByID = API_C_Item.RequestLoadItemDataByID,
	GetContainerNumSlots = API_C_Container.GetContainerNumSlots,
	GetContainerNumFreeSlots = API_C_Container.GetContainerNumFreeSlots,
	GetContainerItemInfo = API_C_Container.GetContainerItemInfo,
	PickupContainerItem = API_C_Container.PickupContainerItem,
}

ns.DAY = 86400
ns.MAIL_LIFETIME_DAYS = 30
ns.MAX_RECEIVE = ATTACHMENTS_MAX_RECEIVE or 16
ns.MAX_SEND = ATTACHMENTS_MAX_SEND or 12

local defaults = {
	version = 1,
	options = {
		pullLimit = 12, -- stacks per pull; 0 = until bags are full
		keepFreeSlots = 0, -- stop pulling when this many bag slots remain
		skipCOD = true,
		autoOpen = true, -- open the inbox window with the mailbox
		relay = "", -- characters other than the relay send storage items to the relay
		engine = "auto", -- "auto" | "builtin" | "syndicator"
	},
	rules = {
		{ name = "Cloth", target = "", search = "(#cloth&!#armor)|#tailoring", enabled = true, bags = true },
		{ name = "Leather", target = "", search = "(#leather&!#armor)|#leatherworking", enabled = true, bags = true },
		{ name = "Herbs", target = "", search = "#herb", enabled = true, bags = true },
		{ name = "Recipes", target = "", search = "#recipe", enabled = true, bags = true },
		{ name = "BoE gear", target = "", search = "#boe&#gear", enabled = true, bags = false },
	},
	characters = {},
	ledger = {},
	window = {},
}

local function applyDefaults(target, source)
	for key, value in pairs(source) do
		if target[key] == nil then
			if type(value) == "table" then
				target[key] = CopyTable(value)
			else
				target[key] = value
			end
		elseif type(value) == "table" and type(target[key]) == "table" and key ~= "rules" then
			applyDefaults(target[key], value)
		end
	end
end

-- Event dispatch -----------------------------------------------------------
local eventFrame = API_CreateFrame("Frame")
local eventHandlers = {}
local messageHandlers = {}

eventFrame:SetScript("OnEvent", function(_, event, ...)
	for _, fn in ipairs(eventHandlers[event]) do
		fn(...)
	end
end)

function ns.On(event, fn)
	if not eventHandlers[event] then
		eventHandlers[event] = {}
		eventFrame:RegisterEvent(event)
	end
	table.insert(eventHandlers[event], fn)
end

-- Internal messages (not game events)
function ns.Listen(message, fn)
	messageHandlers[message] = messageHandlers[message] or {}
	table.insert(messageHandlers[message], fn)
end

function ns.Fire(message, ...)
	for _, fn in ipairs(messageHandlers[message] or {}) do
		fn(...)
	end
end

-- Coalesces bursts of calls (e.g. MAIL_INBOX_UPDATE storms) into one call.
function ns.Debounce(delay, fn)
	local pending = false
	return function()
		if pending then
			return
		end
		pending = true
		API_After(delay, function()
			pending = false
			fn()
		end)
	end
end

-- Utilities ----------------------------------------------------------------
function ns.Print(...)
	print(ns.prefix, ...)
end

function ns.PlayerName()
	if not ns.playerName then
		local realm = GetNormalizedRealmName()
		if not realm then
			return UnitName("player")
		end
		ns.playerName = UnitName("player") .. "-" .. realm
	end
	return ns.playerName
end

-- "alice" -> "Alice-MyRealm"; keeps an explicit realm. Returns nil for blank input.
function ns.NormalizeName(name)
	if type(name) ~= "string" then
		return nil
	end
	name = strtrim(name)
	if name == "" then
		return nil
	end
	local char, realm = name:match("^([^%-]+)%-(.+)$")
	if not char then
		char, realm = name, GetNormalizedRealmName() or ""
	end
	char = char:sub(1, 1):upper() .. char:sub(2):lower()
	realm = realm:gsub("%s", "")
	if realm == "" then
		return char
	end
	return char .. "-" .. realm
end

function ns.SameName(a, b)
	a, b = ns.NormalizeName(a), ns.NormalizeName(b)
	return a ~= nil and b ~= nil and a:lower() == b:lower()
end

-- Drops the realm when it is the player's own, for display and the Send Mail box.
function ns.ShortName(name)
	local full = ns.NormalizeName(name)
	if not full then
		return ""
	end
	local char, realm = full:match("^([^%-]+)%-(.+)$")
	if char and realm == GetNormalizedRealmName() then
		return char
	end
	return full
end

function ns.IsMe(name)
	return ns.SameName(name, ns.PlayerName())
end

function ns.ExpiryColor(days)
	if days < 1 then
		return 1, 0.2, 0.2
	elseif days < 3 then
		return 1, 0.55, 0.1
	elseif days < 7 then
		return 1, 0.85, 0.2
	end
	return 0.85, 0.85, 0.85
end

function ns.FormatDays(days)
	if days >= 1 then
		return string.format("%dd", math.floor(days))
	end
	local hours = days * 24
	if hours >= 1 then
		return string.format("%dh", math.floor(hours))
	end
	return string.format("%dm", math.max(1, math.floor(hours * 60)))
end

function ns.FormatDaysLong(days)
	local d = math.floor(days)
	local h = math.floor((days - d) * 24)
	if d > 0 then
		return string.format("%dd %dh", d, h)
	end
	return ns.FormatDays(days)
end

function ns.ColorText(text, r, g, b)
	return string.format("|cff%02x%02x%02x%s|r", r * 255, g * 255, b * 255, text)
end

function ns.FreeBagSlots()
	local free = 0
	local lastBag = (NUM_BAG_SLOTS or 4) + (NUM_REAGENTBAG_SLOTS or 0)
	for bag = 0, lastBag do
		free = free + (ns.API.GetContainerNumFreeSlots(bag) or 0)
	end
	return free
end

function ns.MailboxOpen()
	return MailFrame ~= nil and MailFrame:IsShown()
end

-- Lifecycle ----------------------------------------------------------------
ns.On("ADDON_LOADED", function(loaded)
	if loaded ~= addonName then
		return
	end
	HarderdrivesWowMailDB = HarderdrivesWowMailDB or {}
	applyDefaults(HarderdrivesWowMailDB, defaults)
	ns.db = HarderdrivesWowMailDB
	ns.Fire("DB_READY")
end)

ns.On("PLAYER_LOGIN", function()
	local me = ns.PlayerName()
	local _, class = UnitClass("player")
	ns.db.characters[me] = { class = class, lastSeen = time() }
	ns.Fire("LOGIN")
end)

function HarderdrivesWowMail_OnAddonCompartmentClick()
	ns.Fire("TOGGLE_MAIN")
end
