local _, ns = ...

-- Rules are an ordered list; the first enabled rule whose search matches wins.
-- rule = { name, target ("" = view-only category), search, enabled, bags }

local Rules = {}
ns.Rules = Rules

Rules.UNCATEGORIZED = { name = "Uncategorized", target = "", search = "", uncategorized = true }

function Rules.List()
	return ns.db.rules
end

function Rules.Classify(details)
	for _, rule in ipairs(ns.db.rules) do
		if rule.enabled ~= false and rule.search and strtrim(rule.search) ~= "" then
			if ns.Search.Matches(strtrim(rule.search), details) then
				return rule
			end
		end
	end
	return Rules.UNCATEGORIZED
end

function Rules.Target(rule)
	return rule and ns.NormalizeName(rule.target)
end

-- Distinct storage targets in rule order.
function Rules.Targets()
	local seen, targets = {}, {}
	for _, rule in ipairs(ns.db.rules) do
		local target = rule.enabled ~= false and Rules.Target(rule)
		if target and not seen[target:lower()] then
			seen[target:lower()] = true
			table.insert(targets, target)
		end
	end
	return targets
end

-- Where an item matching this rule should be mailed from the current character,
-- or nil if it should stay. Non-relay characters ship everything to the relay.
function Rules.Destination(rule)
	local target = Rules.Target(rule)
	if not target or ns.IsMe(target) then
		return nil
	end
	local relay = ns.NormalizeName(ns.db.options.relay)
	if relay and not ns.IsMe(relay) then
		return relay
	end
	return target
end

function Rules.Add()
	table.insert(ns.db.rules, { name = "New category", target = "", search = "", enabled = true, bags = true })
	ns.Fire("RULES_CHANGED")
end

function Rules.Remove(index)
	table.remove(ns.db.rules, index)
	ns.Fire("RULES_CHANGED")
end

function Rules.Move(index, delta)
	local rules = ns.db.rules
	local other = index + delta
	if other < 1 or other > #rules then
		return
	end
	rules[index], rules[other] = rules[other], rules[index]
	ns.Fire("RULES_CHANGED")
end
