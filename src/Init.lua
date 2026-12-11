local addonName, ns = ...

local COMMANDS = {
	{ "/pvplog", "open or close the log" },
	{ "/pvplog world", "open the open-world list" },
	{ "/pvplog bg", "open the battleground list" },
	{ "/pvplog stats", "print your totals in chat" },
	{ "/pvplog announce", "turn the chat line for each new entry on or off" },
	{
		"/pvplog debug",
		"turn debug mode on or off: tracking notes in chat, and a saved log of blocked actions and errors",
	},
	{ "/pvplog log", "show the debug log (debug mode only)" },
	{ "/pvplog log clear", "empty the debug log" },
}

local function Stats()
	local wins, losses, kills, deaths, duels = 0, 0, 0, 0, 0
	for _, r in ipairs(ns.db.world) do
		if r.kind == "duel" then
			duels = duels + 1
		else
			kills = kills + (r.kills or 0)
			deaths = deaths + (r.died and 1 or 0)
			wins = wins + (r.result == "win" and 1 or 0)
			losses = losses + (r.result == "loss" and 1 or 0)
		end
	end
	ns.Print(string.format("World: %d fights (%d won, %d lost), %d kills, %d deaths, %d duels.",
		#ns.db.world - duels, wins, losses, kills, deaths, duels))
	local bgWins, bgLosses = 0, 0
	for _, r in ipairs(ns.db.bgs) do
		bgWins = bgWins + (r.result == "win" and 1 or 0)
		bgLosses = bgLosses + (r.result == "loss" and 1 or 0)
	end
	ns.Print(string.format("Battlegrounds: %d matches (%d won, %d lost).", #ns.db.bgs, bgWins, bgLosses))
end

SLASH_FOREVERPVPLOG1 = "/pvplog"
SLASH_FOREVERPVPLOG2 = "/fpl"
SlashCmdList.FOREVERPVPLOG = function(text)
	if not ns.db then
		return
	end
	local cmd = (text or ""):match("^%s*(.-)%s*$"):lower()
	if cmd == "" then
		ns.UI.Toggle()
	elseif cmd == "world" then
		ns.UI.Show("world")
	elseif cmd == "bg" or cmd == "bgs" then
		ns.UI.Show("bg")
	elseif cmd == "stats" then
		Stats()
	elseif cmd == "announce" then
		ns.db.announce = not ns.db.announce
		ns.Print("chat line for new entries: " .. (ns.db.announce and "on" or "off"))
	elseif cmd == "log clear" then
		ns.LogClear()
		ns.Print("debug log emptied.")
	elseif cmd == "log" then
		local lines, total = ns.LogTail(15)
		if not ns.db.debug then
			ns.Print("the debug log is off. /pvplog debug turns it on.")
		elseif total == 0 then
			ns.Print("the debug log is empty: nothing has been blocked and nothing has failed.")
		else
			ns.Print(string.format("debug log, last %d of %d lines:", #lines, total))
			for _, line in ipairs(lines) do
				print(line)
			end
		end
	elseif cmd == "debug" then
		ns.db.debug = not ns.db.debug or nil
		-- The log exists only while debug mode is on; off deletes it.
		ns.db.log = ns.db.debug and {} or nil
		ns.Print(ns.db.debug and "debug mode on: tracking notes in chat, problems saved to /pvplog log."
			or "debug mode off: the debug log was deleted and nothing more is saved.")
		if ns.db.debug and ns.missingEvents then
			ns.Print("events this client does not have: " .. table.concat(ns.missingEvents, ", "))
		end
	else
		for _, entry in ipairs(COMMANDS) do
			ns.Print(entry[1] .. " - " .. entry[2])
		end
	end
end

function ForeverPVPLog_OnAddonCompartmentClick()
	if ns.db then
		ns.UI.Toggle()
	end
end

ns.On("ADDON_LOADED", function(name)
	if name ~= addonName or ns.db then
		return
	end
	ForeverPVPLogDB = ns.Store.Load(ForeverPVPLogDB)
	ns.db = ForeverPVPLogDB
	ns.FlushLog()
	ns.ReadMe()
	ns.World.Start()
	ns.BG.Start()
end)

ns.On("PLAYER_LOGIN", function()
	if not ns.db then
		return
	end
	ns.ReadMe()
	local version = C_AddOns and C_AddOns.GetAddOnMetadata and C_AddOns.GetAddOnMetadata(addonName, "Version") or ""
	ns.Print(string.format("%s loaded: %d world fights, %d battlegrounds. Type /pvplog.",
		version, #ns.db.world, #ns.db.bgs))
	-- Problems from the last session that nobody has looked at yet.
	local problems = 0
	for _, line in ipairs(ns.db.log or {}) do
		if line:find("[BLOCKED]", 1, true) or line:find("[FORBIDDEN]", 1, true) or line:find("[error]", 1, true) then
			problems = problems + 1
		end
	end
	if problems > 0 then
		ns.Print(string.format(
			"|cffff4040%d problem(s) in the debug log.|r /pvplog log to read, /pvplog log clear to empty.",
			problems))
	end
end)
