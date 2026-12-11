local _, ns = ...

-- The player's settings: what the addon says in chat and how the window looks.
-- Saved in ForeverPVPLogDB.settings, one plain value per key. The one exception
-- is debug mode, which lives in db.debug because the debug log (Log.lua) is
-- created and deleted with it.
--
-- To add a setting, add one row to DEFS: the Options panel (UI.lua) draws a
-- tick box for a boolean and a stepper for a number, in this order, and
-- Settings.Load fills in the default for players who saved an older version.
-- Code that cares about a change listens with Settings.OnChange.
--
-- Also here: the size limits of the window, so the saved size can be checked
-- without the game.

local Settings = {}
ns.Settings = Settings

Settings.WINDOW = {
	width = 900, height = 520,
	minWidth = 760, minHeight = 340,
	maxWidth = 1600, maxHeight = 1200,
}

local DEFS = {
	{
		key = "login", section = "Chat messages", default = true,
		label = "Login line",
		note = "how many fights are logged, once when you log in",
	},
	{
		key = "announceWorld", section = "Chat messages", default = true,
		label = "World PvP entries",
		note = "a line for each open-world fight or duel that is logged",
	},
	{
		key = "announceBG", section = "Chat messages", default = true,
		label = "Battleground entries",
		note = "a line for each battleground match that is logged",
	},
	{
		key = "debug", section = "Chat messages", default = false,
		label = "Debug mode",
		note = "tracking notes in chat, and a saved log of errors (/pvplog log)",
		get = function()
			return ns.db ~= nil and ns.db.debug == true
		end,
		set = function(on)
			ns.db.debug = on or nil
			-- The log exists only while debug mode is on; off deletes it.
			ns.db.log = on and {} or nil
			ns.Print(on and "debug mode on: tracking notes in chat, problems saved to /pvplog log."
				or "debug mode off: the debug log was deleted and nothing more is saved.")
			if on and ns.missingEvents then
				ns.Print("events this client does not have: " .. table.concat(ns.missingEvents, ", "))
			end
		end,
	},
	{
		key = "lock", section = "Window", default = false,
		label = "Lock the window",
		note = "it cannot be dragged or resized",
	},
	{
		key = "escape", section = "Window", default = true,
		label = "Close with Escape",
		note = "the Escape key closes the window",
	},
	{
		key = "scale", section = "Window", default = 1,
		min = 0.6, max = 1.5, step = 0.05,
		label = "Size of text and window",
	},
	{
		key = "alpha", section = "Window", default = 0.95,
		min = 0.3, max = 1, step = 0.05,
		label = "Background",
	},
}

local byKey = {}
for _, def in ipairs(DEFS) do
	byKey[def.key] = def
end

local listeners = {}

-- `value` as a legal value of the setting, or nil when it is not one.
local function Checked(def, value)
	if def.min then
		if type(value) ~= "number" or value ~= value then
			return nil
		end
		value = math.min(def.max, math.max(def.min, value))
		-- Whole steps, so 0.1 + 0.05 + 0.05 does not drift. Divided by a whole
		-- number so the result is the same number as the one typed in DEFS.
		local perOne = math.floor(1 / def.step + 0.5)
		return math.floor(value * perOne + 0.5) / perOne
	end
	if type(value) ~= "boolean" then
		return nil
	end
	return value
end

-- The settings in the order they are shown: key, section, label, note, default,
-- and min / max / step for a number.
function Settings.List()
	return DEFS
end

function Settings.Get(key)
	local def = byKey[key]
	if not def then
		return nil
	end
	if def.get then
		return def.get()
	end
	local saved = ns.db and ns.db.settings
	local value = saved and Checked(def, saved[key])
	if value == nil then
		return def.default
	end
	return value
end

-- Returns the value now in force. A value that is not legal changes nothing.
function Settings.Set(key, value)
	local def = byKey[key]
	if not def or not ns.db then
		return nil
	end
	value = Checked(def, value)
	if value == nil then
		return Settings.Get(key)
	end
	if def.set then
		def.set(value)
	else
		ns.db.settings[key] = value
	end
	for _, fn in ipairs(listeners) do
		ns.Protect(fn, key, value)
	end
	return value
end

function Settings.Toggle(key)
	return Settings.Set(key, not Settings.Get(key))
end

-- One step up (direction 1) or down (-1) for a number setting.
function Settings.Step(key, direction)
	local def = byKey[key]
	if not def or not def.min then
		return nil
	end
	return Settings.Set(key, Settings.Get(key) + direction * def.step)
end

-- fn(key, value) after a setting changes.
function Settings.OnChange(fn)
	listeners[#listeners + 1] = fn
end

-- A saved window size within the limits, or nil when it is not a size.
function Settings.Size(size)
	if type(size) ~= "table" or type(size.w) ~= "number" or type(size.h) ~= "number"
		or size.w ~= size.w or size.h ~= size.h then
		return nil
	end
	local W = Settings.WINDOW
	return {
		w = math.floor(math.min(W.maxWidth, math.max(W.minWidth, size.w)) + 0.5),
		h = math.floor(math.min(W.maxHeight, math.max(W.minHeight, size.h)) + 0.5),
	}
end

-- Makes db.settings whole: every setting present and legal. Called by
-- Store.Load. Versions before the Options panel saved one switch, db.announce,
-- for both kinds of chat line; it is carried over to both.
function Settings.Load(db)
	local saved = type(db.settings) == "table" and db.settings or {}
	if type(db.announce) == "boolean" then
		if saved.announceWorld == nil then
			saved.announceWorld = db.announce
		end
		if saved.announceBG == nil then
			saved.announceBG = db.announce
		end
	end
	db.announce = nil
	for _, def in ipairs(DEFS) do
		if not def.get then
			local value = Checked(def, saved[def.key])
			if value == nil then
				value = def.default
			end
			saved[def.key] = value
		end
	end
	db.settings = saved
	db.size = Settings.Size(db.size)
	return saved
end
