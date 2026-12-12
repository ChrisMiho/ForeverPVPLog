local addonName, ns = ...

-- The debug log: a record of anything that went wrong, kept in the saved file
-- (ForeverPVPLogDB.log) so it survives the /reload or logout that usually
-- follows a problem.
--
-- Off unless debug mode is on (/pvplog debug). With it off nothing is written
-- and the saved file holds no log at all; turning it off deletes what was
-- kept. While on, it holds the newest MAX_LINES lines and no more.
--
-- What is written:
--   BLOCKED / FORBIDDEN   the game refused an action "only available to the
--                         Blizzard UI" (ADDON_ACTION_BLOCKED / _FORBIDDEN):
--                         which addon was blamed, which function, the call
--                         stack, and what this addon did just before.
--   error                 a Lua error inside this addon, with its stack.
--   note                  load-time facts: events this client refused, APIs
--                         it does not have. Also an honor line World.lua
--                         could not read, word for word, and a killing blow
--                         in a PvP fight that was unreadable or not yours,
--                         why a fight was saved without the damage meter,
--                         and what an enemy's death recap held.
--
-- The breadcrumb trail (ns.Trail) is the last few things the addon did:
-- events it handled and the game calls most likely to be restricted.

local MAX_LINES = 300
local TRAIL_MAX = 16

local early = {} -- lines written before the saved file loaded
local trail = {}

local function Clock()
	return GetTime and GetTime() or 0
end

function ns.Trail(what)
	local last = trail[#trail]
	if last and last.what == what then
		last.n, last.at = last.n + 1, Clock()
		return
	end
	trail[#trail + 1] = { what = what, n = 1, at = Clock() }
	if #trail > TRAIL_MAX then
		table.remove(trail, 1)
	end
end

-- Newest first: "PVP_MATCH_COMPLETE 0.0s, call:RequestBattlefieldScoreData x3 0.4s, ..."
local function TrailText()
	local now, out = Clock(), {}
	for i = #trail, 1, -1 do
		local t = trail[i]
		out[#out + 1] = string.format("%s%s %.1fs", t.what, t.n > 1 and (" x" .. t.n) or "", now - t.at)
	end
	return table.concat(out, ", ")
end

function ns.Log(kind, text)
	if ns.db and not ns.db.debug then
		return nil
	end
	local line = date("%Y-%m-%d %H:%M:%S") .. " [" .. kind .. "] " .. tostring(text)
	local list = (ns.db and ns.db.log) or early
	list[#list + 1] = line
	while #list > MAX_LINES do
		table.remove(list, 1)
	end
	return line
end

-- Moves what was logged before the saved file loaded into it.
function ns.FlushLog()
	if not ns.db.debug then
		early, ns.db.log = {}, nil
		return
	end
	ns.db.log = ns.db.log or {}
	local list = ns.db.log
	for _, line in ipairs(early) do
		list[#list + 1] = line
	end
	early = {}
	while #list > MAX_LINES do
		table.remove(list, 1)
	end
end

local function Stack(skip)
	if not debugstack then
		return ""
	end
	local ok, stack = pcall(debugstack, skip or 2, 8, 0)
	if not ok or type(stack) ~= "string" then
		return ""
	end
	stack = stack:gsub("Interface[/\\]AddOns[/\\]", ""):gsub("%s*\n%s*", " < "):gsub("%s+$", "")
	return stack:sub(1, 900)
end
ns.Stack = Stack

local function Situation()
	local inside, kind = ns.InInstance()
	return string.format("combat=%s instance=%s window=%s doing=%s",
		tostring(ns.Call(InCombatLockdown) == true),
		inside and tostring(kind) or "none",
		tostring(ns.UI and ns.UI.IsShown and ns.UI.IsShown() or false),
		tostring(ns.doing or "nothing"))
end

local warned = {}

local function Refused(kind, addon, func)
	addon, func = ns.Plain(addon), ns.Plain(func)
	addon, func = tostring(addon or "?"), tostring(func or "?")
	local stack = Stack(3)
	-- Blamed on this addon, or this addon's code is on the stack.
	local mine = addon == addonName or stack:find(addonName, 1, true) ~= nil
	ns.Log(kind, string.format("%s%s -> %s | %s | trail: %s | stack: %s",
		mine and "" or "(other addon) ", addon, func, Situation(), TrailText(), stack))
	if mine and not warned[func] then
		warned[func] = true
		ns.Print(string.format("|cffff4040the game blocked %s (%s).|r %s", func, ns.doing or "idle",
			ns.db and ns.db.debug and "Saved to the debug log: /pvplog log"
				or "Turn on /pvplog debug to record the details next time."))
	end
end

ns.On("ADDON_ACTION_BLOCKED", function(addon, func)
	Refused("BLOCKED", addon, func)
end)
ns.On("ADDON_ACTION_FORBIDDEN", function(addon, func)
	Refused("FORBIDDEN", addon, func)
end)

-- The last `count` lines, oldest first.
function ns.LogTail(count)
	local list = (ns.db and ns.db.log) or early
	local out = {}
	for i = math.max(1, #list - count + 1), #list do
		out[#out + 1] = list[i]
	end
	return out, #list
end

function ns.LogClear()
	if ns.db then
		ns.db.log = ns.db.debug and {} or nil
	end
	early = {}
end
