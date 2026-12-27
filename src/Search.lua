local _, ns = ...

-- Item search expressions.
--
-- Two engines share one syntax (the Baganator/Syndicator one):
--   terms joined by & (and), | (or), ! or ~ (not), grouped with ( ).
--   #keyword   tag match: item class/subclass, quality, slot, profession, bind type...
--   text       item name contains text (spaces are part of the term)
--   ilvl>=400  comparisons on ilvl, count, q (quality 0-7), id (itemID)
--   *          matches everything
-- When Syndicator is loaded the "auto" engine hands searches to it, so any
-- search that works in Baganator works here too.

local Search = {}
ns.Search = Search

local API = ns.API

local function normTag(s)
	return (s:lower():gsub("[^%w]", ""))
end

local function addWords(tags, s)
	if type(s) ~= "string" or s == "" then
		return
	end
	tags[normTag(s)] = true
	for word in s:lower():gmatch("[%w]+") do
		tags[word] = true
	end
end

local classAliases = {
	[0] = { "consumable" },
	[1] = { "container", "bag" },
	[2] = { "weapon", "gear", "equipment" },
	[3] = { "gem" },
	[4] = { "armor", "gear", "equipment" },
	[5] = { "reagent" },
	[7] = { "tradeskill", "tradegoods", "mats" },
	[8] = { "enhancement" },
	[9] = { "recipe", "pattern" },
	[12] = { "quest" },
	[15] = { "misc", "miscellaneous" },
	[16] = { "glyph" },
	[17] = { "battlepet", "pet" },
	[19] = { "profession", "tool" },
}

-- Trade goods (classID 7) subclasses -> the professions that use them.
local tradeGoodsAliases = {
	[1] = { "parts", "engineering" },
	[2] = { "explosives", "engineering" },
	[3] = { "devices", "engineering" },
	[4] = { "jewelcrafting" },
	[5] = { "cloth", "tailoring" },
	[6] = { "leather", "leatherworking" },
	[7] = { "metal", "stone", "ore", "mining", "blacksmithing" },
	[8] = { "cooking", "meat" },
	[9] = { "herb", "herbalism", "alchemy" },
	[10] = { "elemental" },
	[12] = { "enchanting" },
	[16] = { "inscription" },
}

local qualityNames = {
	[0] = { "poor", "junk", "grey", "gray" },
	[1] = { "common", "white" },
	[2] = { "uncommon", "green" },
	[3] = { "rare", "blue" },
	[4] = { "epic", "purple" },
	[5] = { "legendary", "orange" },
	[6] = { "artifact" },
	[7] = { "heirloom" },
	[8] = { "token" },
}

local bindNames = {
	[1] = { "bop" },
	[2] = { "boe" },
	[3] = { "bou" },
	[4] = { "quest" },
	[7] = { "boa", "warbound", "accountbound" },
	[8] = { "boa", "warbound", "accountbound" },
	[9] = { "warbound", "boe", "accountbound" },
}

local expansionNames = {
	[0] = { "classic", "vanilla" },
	[1] = { "tbc", "bc", "burningcrusade" },
	[2] = { "wrath", "wotlk" },
	[3] = { "cata", "cataclysm" },
	[4] = { "mop", "pandaria" },
	[5] = { "wod", "draenor" },
	[6] = { "legion" },
	[7] = { "bfa" },
	[8] = { "shadowlands", "sl" },
	[9] = { "dragonflight", "df" },
	[10] = { "tww", "warwithin" },
	[11] = { "midnight" },
}

local function addList(tags, list)
	for _, tag in ipairs(list or {}) do
		tags[tag] = true
	end
end

-- Builds the item description both engines match against.
-- source = { itemID, link, name, quality, count }
function Search.BuildDetails(source)
	local details = {
		itemID = source.itemID,
		link = source.link,
		name = source.name or "",
		quality = source.quality or 0,
		count = source.count or 1,
		tags = {},
	}
	local itemRef = source.link or source.itemID
	if not itemRef then
		return details
	end

	local itemID, itemType, itemSubType, equipLoc, _, classID, subclassID = API.GetItemInfoInstant(itemRef)
	details.itemID = details.itemID or itemID
	details.classID, details.subclassID = classID, subclassID

	local tags = details.tags
	addWords(tags, itemType)
	addWords(tags, itemSubType)
	addList(tags, classAliases[classID])
	if classID == 7 then
		addList(tags, tradeGoodsAliases[subclassID])
	end
	if equipLoc and equipLoc ~= "" and _G[equipLoc] then
		addWords(tags, _G[equipLoc])
	end
	addList(tags, qualityNames[details.quality])

	local name, _, quality, _, _, _, _, _, _, _, _, _, _, bindType, expansionID, _, isReagent = API.GetItemInfo(itemRef)
	if name then
		if details.name == "" then
			details.name = name
		end
		details.quality = source.quality or quality or 0
		addList(tags, bindNames[bindType])
		addList(tags, expansionNames[expansionID])
		if isReagent then
			tags.reagent = true
			tags.crafting = true
		end
		if source.link and API.GetDetailedItemLevelInfo then
			details.ilvl = API.GetDetailedItemLevelInfo(source.link)
		end
	else
		details.pending = true
		if details.itemID and API.RequestLoadItemDataByID then
			API.RequestLoadItemDataByID(details.itemID)
		end
	end
	details.lowerName = details.name:lower()
	return details
end

-- Built-in engine ----------------------------------------------------------
local function tokenize(text)
	local tokens = {}
	local index = 1
	while index <= #text do
		local s, e, op = text:find("%s*([&|!~()])%s*", index)
		local lead = text:sub(index, (s or #text + 1) - 1)
		lead = strtrim(lead)
		if lead ~= "" then
			table.insert(tokens, { term = lead })
		end
		if not op then
			break
		end
		table.insert(tokens, { op = op == "~" and "!" or op })
		index = e + 1
	end
	return tokens
end

local comparators = {
	[">"] = function(a, b) return a > b end,
	["<"] = function(a, b) return a < b end,
	[">="] = function(a, b) return a >= b end,
	["<="] = function(a, b) return a <= b end,
	["="] = function(a, b) return a == b end,
	[":"] = function(a, b) return a == b end,
}

local fieldGetters = {
	ilvl = function(d) return d.ilvl end,
	count = function(d) return d.count end,
	q = function(d) return d.quality end,
	quality = function(d) return d.quality end,
	id = function(d) return d.itemID end,
}

local function compileTerm(term)
	if term == "*" then
		return function() return true end
	end
	if term:sub(1, 1) == "#" then
		local tag = normTag(term:sub(2))
		if tag == "" then
			error("empty #keyword")
		end
		return function(d) return d.tags[tag] == true end
	end
	local field, cmp, value = term:lower():match("^(%a+)%s*([<>=:]=?)%s*(%d+)$")
	if field and fieldGetters[field] and comparators[cmp] then
		local get, compare, number = fieldGetters[field], comparators[cmp], tonumber(value)
		return function(d)
			local v = get(d)
			return v ~= nil and compare(v, number)
		end
	end
	local needle = term:lower():gsub('^"(.*)"$', "%1")
	return function(d) return d.lowerName:find(needle, 1, true) ~= nil end
end

-- Recursive descent: or := and ('|' and)* ; and := unary ('&' unary)* ;
-- unary := '!' unary | '(' or ')' | term
local function parse(tokens)
	local pos = 1
	local parseOr

	local function peek()
		return tokens[pos]
	end

	local function parseUnary()
		local tok = peek()
		if not tok then
			error("expression ends early")
		end
		pos = pos + 1
		if tok.op == "!" then
			local inner = parseUnary()
			return function(d) return not inner(d) end
		elseif tok.op == "(" then
			local inner = parseOr()
			local close = peek()
			if not close or close.op ~= ")" then
				error("missing )")
			end
			pos = pos + 1
			return inner
		elseif tok.term then
			return compileTerm(tok.term)
		end
		error("unexpected " .. tok.op)
	end

	local function parseAnd()
		local left = parseUnary()
		while peek() and peek().op == "&" do
			pos = pos + 1
			local a, b = left, parseUnary()
			left = function(d) return a(d) and b(d) end
		end
		return left
	end

	function parseOr()
		local left = parseAnd()
		while peek() and peek().op == "|" do
			pos = pos + 1
			local a, b = left, parseAnd()
			left = function(d) return a(d) or b(d) end
		end
		return left
	end

	local fn = parseOr()
	if pos <= #tokens then
		error("unexpected " .. (tokens[pos].op or tokens[pos].term))
	end
	return fn
end

local compiled = {}

-- Returns matcher or nil, errorMessage
function Search.Compile(text)
	local cached = compiled[text]
	if cached == nil then
		local ok, result = pcall(function()
			local tokens = tokenize((text:gsub("||", "|")))
			if #tokens == 0 then
				error("empty search")
			end
			return parse(tokens)
		end)
		if ok then
			cached = { fn = result }
		else
			cached = { err = tostring(result):gsub("^.-:%d+: ", "") }
		end
		compiled[text] = cached
	end
	return cached.fn, cached.err
end

-- Engine selection ---------------------------------------------------------
function Search.SyndicatorAvailable()
	return Syndicator ~= nil and Syndicator.Search ~= nil and Syndicator.Search.CheckItem ~= nil
		and Syndicator.Search.GetBaseInfo ~= nil
end

function Search.UsingSyndicator()
	local engine = ns.db and ns.db.options.engine or "auto"
	return engine ~= "builtin" and Search.SyndicatorAvailable()
end

local function matchSyndicator(text, details)
	if not details.link then
		return false
	end
	if not details.syndicator then
		details.syndicator = Syndicator.Search.GetBaseInfo({
			itemLink = details.link,
			itemID = details.itemID,
			quality = details.quality,
			itemCount = details.count,
		})
	end
	local ok, result = pcall(Syndicator.Search.CheckItem, details.syndicator, text:lower())
	if not ok then
		return false
	end
	if result == nil then
		-- Syndicator is still loading item data; caller retries later.
		details.pending = true
		return false
	end
	return result
end

-- Returns true/false; sets details.pending when data was missing.
function Search.Matches(text, details)
	if text == "*" then
		return true
	end
	if Search.UsingSyndicator() then
		return matchSyndicator(text, details)
	end
	local fn = Search.Compile(text)
	if not fn then
		return false
	end
	local ok, result = pcall(fn, details)
	return ok and result == true
end

-- Validation for the rules editor (only the built-in engine can report syntax errors).
function Search.Validate(text)
	if Search.UsingSyndicator() then
		return true
	end
	local fn, err = Search.Compile(text)
	return fn ~= nil, err
end
