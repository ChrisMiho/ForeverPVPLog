local _, ns = ...

-- The saved log (ForeverPVPLogDB, account-wide). Two lists, oldest first, and
-- nothing is ever pruned:
--
--   db.world[i]  an open-world encounter (or a duel):
--     t, dur        when it began (server epoch seconds) and how long it ran
--     char, realm, lvl, class   the character who fought
--     zone, sub, map, x, y      where
--     kind          "world" or "duel"
--     result        "win" (they died, you lived), "loss" (you died),
--                   "trade" (both), "draw" (nobody died)
--     kills, died, honor, fled
--     dmg, heal, taken          your numbers from the damage meter, if it read
--     foes[i]       n name, c class token, r race, l level, g guild,
--                   k times they died, kb your killing blow, km they killed you,
--                   p "probably" (a guess, the recap never read),
--                   dmg they dealt, taken they took
--
--   db.bgs[i]    a battleground match:
--     t, dur, char, realm, lvl, class, name, map, side (0 Horde, 1 Alliance)
--     winner, result ("win", "loss", "draw", "left")
--     kb, hk, d, dmg, heal, bhonor   your row of the final scoreboard
--     deaths, honor, hkSeen          counted while playing
--     killers[name], victims[name]   who killed you / whose death paid honor
--     board[i]      n, s side, c class token, r race, kb, hk, d, dmg, heal, h
--
--   db.active    the battleground match being played (kept through /reload)
--   db.settings  the player's settings, one value per key (Settings.lua)
--   db.point     where the window was dragged to; db.size  { w, h } it was
--                resized to. Both absent until the player moves or resizes it.
--   db.debug     true while debug mode is on; db.log exists only then (Log.lua)

local Store = {}
ns.Store = Store

local SCHEMA = 1
local listeners = {}

local function IsValidPoint(p)
	return type(p) == "table"
		and type(p.point) == "string"
		and type(p.relativePoint) == "string"
		and type(p.x) == "number"
		and type(p.y) == "number"
end

function Store.Load(saved)
	local db = type(saved) == "table" and saved or {}
	db.schema = SCHEMA
	if type(db.world) ~= "table" then
		db.world = {}
	end
	if type(db.bgs) ~= "table" then
		db.bgs = {}
	end
	ns.Settings.Load(db) -- db.settings and db.size
	if not IsValidPoint(db.point) then
		db.point = nil
	end
	if type(db.active) ~= "table" then
		db.active = nil
	end
	if type(db.log) ~= "table" or not db.debug then
		db.log = nil -- only kept in debug mode (Log.lua)
	end
	return db
end

function Store.OnChange(fn)
	listeners[#listeners + 1] = fn
end

local function Changed(kind)
	Store.history = nil
	for _, fn in ipairs(listeners) do
		ns.Protect(fn, kind)
	end
end

function Store.AddWorld(rec)
	local list = ns.db.world
	list[#list + 1] = rec
	Changed("world")
end

function Store.AddBG(rec)
	local list = ns.db.bgs
	list[#list + 1] = rec
	Changed("bg")
end

function Store.Delete(kind, rec)
	local list = kind == "bg" and ns.db.bgs or ns.db.world
	for i = #list, 1, -1 do
		if list[i] == rec then
			table.remove(list, i)
			Changed(kind)
			return true
		end
	end
	return false
end

-- Everything ever logged against one opponent in the open world:
-- { fights, kills (times they died), deaths (times they killed you), duels }.
function Store.History(name)
	local key = ns.Key(name)
	if not key then
		return nil
	end
	if not Store.history then
		local all = {}
		for _, rec in ipairs(ns.db.world) do
			for _, foe in ipairs(rec.foes or {}) do
				local k = ns.Key(foe.n)
				if k then
					local h = all[k]
					if not h then
						h = { fights = 0, kills = 0, deaths = 0, duels = 0, duelWins = 0 }
						all[k] = h
					end
					if rec.kind == "duel" then
						h.duels = h.duels + 1
						if rec.result == "win" then
							h.duelWins = h.duelWins + 1
						end
					else
						h.fights = h.fights + 1
						h.kills = h.kills + (foe.k or 0)
						if foe.km then
							h.deaths = h.deaths + 1
						end
					end
				end
			end
		end
		Store.history = all
	end
	return Store.history[key]
end
