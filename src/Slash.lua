local _, ns = ...

local commands
commands = {
	show = {
		help = "toggle the storage window (works away from a mailbox for snapshots)",
		fn = function()
			ns.InboxWindow.Toggle()
		end,
	},
	rules = {
		help = "edit categories and storage characters",
		fn = function()
			ns.RulesEditor.Show()
		end,
	},
	pull = {
		help = "<character> - pull attachments bound for that storage character",
		fn = function(arg)
			if arg == "" then
				ns.Print("Usage: /hdwm pull <character>")
				return
			end
			ns.Taker.PullTarget(ns.NormalizeName(arg))
		end,
	},
	stop = {
		help = "stop the current pull",
		fn = function()
			ns.Taker.Stop()
		end,
	},
	forget = {
		help = "<character> - delete a character's mailbox snapshot",
		fn = function(arg)
			local name = ns.NormalizeName(arg)
			for stored in pairs(ns.db.ledger) do
				if ns.SameName(stored, name) then
					ns.db.ledger[stored] = nil
					ns.Print("Forgot " .. stored .. ".")
					ns.Fire("LEDGER_CHANGED")
					return
				end
			end
			ns.Print("No snapshot for " .. tostring(arg) .. ".")
		end,
	},
	help = {
		help = "print this list",
		fn = function()
			ns.Print(ns.title .. " - /hdwm commands:")
			for name, command in pairs(commands) do
				print("  " .. name .. ": " .. command.help)
			end
		end,
	},
}

SLASH_HARDERDRIVESWOWMAIL1 = "/hdwm"
SLASH_HARDERDRIVESWOWMAIL2 = "/harderdrives"
SlashCmdList["HARDERDRIVESWOWMAIL"] = function(input)
	local name, arg = strtrim(input or ""):match("^(%S*)%s*(.-)$")
	local command = commands[name:lower()] or (name == "" and commands.show) or commands.help
	command.fn(arg)
end
