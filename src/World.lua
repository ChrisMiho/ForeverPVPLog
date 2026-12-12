local _, ns = ...

-- Open-world PvP: every fight against another player outside an instance,
-- and duels.
--
-- The combat log is closed to addons on this client, so a fight is pieced
-- together from what is left:
--
--   who          your target, your mouseover and the nameplates: an enemy
--                player who is fighting, or who has you targeted.
--   that it was  UNIT_COMBAT (your target took a hit while you fought; you
--   a fight      took a hit while an enemy player had you targeted), an honor
--                kill line, a death recap naming a player, or the damage
--                meter listing an enemy player. Only opponents with one of
--                these are kept; a bystander you merely targeted is not.
--   their death  the honor line ("X dies, honorable kill ..."), your target
--                turning dead, PARTY_KILL for your own or your pet's killing
--                blow, or the damage meter's death list.
--   your death   PLAYER_DEAD, and the death recap for who did it. When the
--                recap never reads, the last enemy who had you targeted is
--                kept as "probably".
--   numbers      the damage meter, read a moment after combat ends (Meter.lua).
--
-- One encounter runs from the start of combat until LINGER seconds after it
-- ends, so a fight that drops combat for a moment stays one entry.

local World = {}
ns.World = World

local Plain = ns.Plain

local LINGER = 8 -- seconds out of combat before a PvP encounter is closed
local LINGER_QUIET = 3 -- the same, when no player has been fought (yet)
local RECAP_TRIES = { 0.5, 1, 1.5, 3 } -- seconds between tries after a death
local KILL_DEDUPE = 20 -- two death signals this close are one death
local METER_TRIES = 20
local METER_EVERY = 1.5

local enc -- the encounter being fought, or nil
local combat = false
local combatSerial = 0 -- counts combats, so a late timer can tell it is stale
local combatBase = 0 -- the damage meter's newest session when combat began
local combatEnded = 0
local closeToken = 0
local death -- { at, localAt, pending }
local duel = { active = false }
local plates = {} -- nameplate unit tokens in view
local guidKey = {} -- player GUID -> name key, for PARTY_KILL

local function InWorld()
	return not ns.InInstance()
end

local function Is(v)
	return Plain(v) == true
end

local function Exists(unit)
	local ok, v = pcall(UnitExists, unit)
	return ok and Is(v)
end

local function EnemyPlayer(unit)
	return Exists(unit)
		and Is(UnitIsPlayer(unit))
		and Is(UnitCanAttack("player", unit))
		and not Is(UnitIsUnit(unit, "player"))
end

-- What can be read about the player on `unit`, or nil without a name.
local function ReadUnit(unit)
	local name = ns.UnitFullName(unit)
	if not name then
		return nil
	end
	local _, class = ns.Call(UnitClass, unit)
	local race = ns.Call(UnitRace, unit)
	local level = ns.Call(UnitLevel, unit)
	local guild = ns.Call(GetGuildInfo, unit)
	local guid = ns.Call(UnitGUID, unit)
	return {
		name = name,
		class = type(class) == "string" and class or nil,
		race = type(race) == "string" and race or nil,
		level = type(level) == "number" and level or nil,
		guild = type(guild) == "string" and guild ~= "" and guild or nil,
		guid = type(guid) == "string" and guid:sub(1, 7) == "Player-" and guid or nil,
	}
end

local function NewEncounter(now)
	local e = {
		t = now,
		where = ns.Where(),
		level = ns.Call(UnitLevel, "player"),
		foes = {},
		list = {},
		kills = 0,
		honor = 0,
		base = (combat or now - combatEnded < 15) and combatBase or ns.Meter.Highest(),
		duel = duel.active or nil,
	}
	return e
end

-- Adds or updates an opponent. `proof` (a word, for /pvplog debug) marks them
-- as really fought.
local function AddFoe(e, info, proof)
	local key = ns.Key(info.name)
	if not key or key == ns.me.key then
		return nil
	end
	local f = e.foes[key]
	if not f then
		f = { name = info.name, key = key, kills = 0 }
		e.foes[key] = f
		e.list[#e.list + 1] = f
	end
	f.class = info.class or f.class
	f.race = info.race or f.race
	f.guild = info.guild or f.guild
	if info.level then
		f.level = info.level
	end
	if info.guid then
		guidKey[info.guid] = key
	end
	if proof and not f.proof then
		f.proof = proof
		e.confirmed = true
		ns.Debug("fought", f.name, "(" .. proof .. ")")
	end
	return f
end

local function MarkKilled(e, f, now)
	f.alive = false
	if f.deadAt and now - f.deadAt < KILL_DEDUPE then
		return false
	end
	f.deadAt = now
	f.kills = f.kills + 1
	e.kills = e.kills + 1
	ns.Debug("died:", f.name)
	return true
end

--------------------------------------------------------------------------
-- Saving
--------------------------------------------------------------------------

local RESULT_TEXT = { win = "Win", loss = "Loss", trade = "Trade", draw = "No kill" }

local function Announce(rec)
	if not ns.Settings.Get("announceWorld") then
		return
	end
	local names = {}
	for i, foe in ipairs(rec.foes) do
		if i > 3 then
			names[#names + 1] = "+" .. (#rec.foes - 3) .. " more"
			break
		end
		names[#names + 1] = ns.ClassText(foe.n, foe.c)
	end
	local what = rec.kind == "duel" and "Duel" or "World PvP"
	ns.Print(string.format("%s logged: %s vs %s%s", what, RESULT_TEXT[rec.result] or rec.result,
		table.concat(names, ", "), rec.zone and (" in " .. rec.zone) or ""))
end

-- Writes the encounter down. `m` is the damage meter's reading, if it read.
function World.Save(e, m)
	if e.saved or e.duel then
		return nil
	end
	e.saved = true
	if m then
		e.dmg, e.heal, e.taken = m.myDmg, m.myHeal, m.myTaken
		for _, p in pairs(m.enemies) do
			local f = AddFoe(e, p, "meter")
			if f then
				f.dmg = p.dmg > 0 and p.dmg or nil
				f.taken = p.taken > 0 and p.taken or nil
				if p.died and f.kills == 0 then
					MarkKilled(e, f, e.t)
				end
				if p.kb then
					f.kb = true
				end
			end
		end
	end
	-- The meter only ever adds: how it marks an enemy player is the least
	-- certain reading here, so it never talks a fight out of the log.
	if not e.confirmed then
		return nil
	end

	local foes = {}
	for _, f in ipairs(e.list) do
		if f.proof then
			foes[#foes + 1] = {
				n = f.name, c = f.class, r = f.race, l = f.level, g = f.guild,
				k = f.kills > 0 and f.kills or nil,
				kb = f.kb or nil, km = f.killedMe or nil, p = f.probable or nil,
				dmg = f.dmg, taken = f.taken,
			}
		end
	end
	if #foes == 0 then
		return nil
	end

	local result
	if e.died then
		result = e.kills > 0 and "trade" or "loss"
	else
		result = e.kills > 0 and "win" or "draw"
	end
	local ended = e.deathAt or e.ended or ns.Now()
	local rec = {
		t = e.t,
		dur = math.max(0, ended - e.t),
		char = ns.me.name, realm = ns.me.realm, class = ns.me.class,
		lvl = type(e.level) == "number" and e.level or nil,
		zone = e.where.zone, sub = e.where.sub, map = e.where.map, x = e.where.x, y = e.where.y,
		kind = "world",
		result = result,
		kills = e.kills,
		died = e.died or nil,
		honor = e.honor > 0 and e.honor or nil,
		dmg = e.dmg, heal = e.heal, taken = e.taken,
		foes = foes,
	}
	ns.Store.AddWorld(rec)
	Announce(rec)
	return rec
end

-- Takes the encounter out of play and saves it once the meter has read (or
-- has had its tries).
local function Detach(e, now)
	e.ended = e.ended or now
	local serial = combatSerial
	local top = ns.Meter.Highest()
	local tries = 0
	local function Step()
		tries = tries + 1
		-- A session can be listed a moment late; look again unless another
		-- combat has begun since (its session would be taken for this one's).
		if top <= e.base and serial == combatSerial then
			top = ns.Meter.Highest()
		end
		local m, why = ns.Meter.Read(e.base, top)
		if not m and why == "wait" and tries < METER_TRIES then
			ns.After(METER_EVERY, Step)
			return
		end
		if not m then
			ns.Log("note", "meter did not read: " .. tostring(why) .. " after " .. tries .. " tries, sessions "
				.. tostring(e.base) .. " to " .. tostring(top))
		end
		World.Save(e, m)
	end
	if not ns.Meter.Available() then
		World.Save(e, nil)
	else
		ns.After(METER_EVERY, Step)
	end
end

function World.Close()
	if not enc then
		return
	end
	if death and death.pending then
		closeToken = closeToken + 1
		local my = closeToken
		ns.After(1, function()
			if my == closeToken then
				World.Close()
			end
		end)
		return
	end
	local e = enc
	enc = nil
	Detach(e, combatEnded > e.t and combatEnded or ns.Now())
end

local function ScheduleClose(delay)
	closeToken = closeToken + 1
	local my = closeToken
	ns.After(delay, function()
		if my == closeToken and not combat then
			World.Close()
		end
	end)
end

-- Saves at once, with no meter: the game is going away (logout, a loading screen).
local function Flush()
	if enc then
		local e = enc
		enc = nil
		e.ended = ns.Now()
		if e.confirmed then
			ns.Log("note", "fight saved without the meter: the game was going away")
		end
		World.Save(e, nil)
	end
end

--------------------------------------------------------------------------
-- Who is being fought
--------------------------------------------------------------------------

local function Tracking()
	return enc ~= nil and combat and not duel.active
end

-- The enemy players who have you targeted, among the units that can be read.
local function OnMe()
	local found = {}
	local function Look(unit)
		if EnemyPlayer(unit) and Is(UnitIsUnit(unit .. "target", "player")) then
			local info = ReadUnit(unit)
			local f = info and AddFoe(enc, info)
			if f then
				f.alive = true
				enc.lastOnMe = f.key
				found[#found + 1] = { foe = f, fighting = Is(UnitAffectingCombat(unit)) }
			end
		end
	end
	Look("target")
	Look("mouseover")
	for unit in pairs(plates) do
		Look(unit)
	end
	return found
end

local function Scan()
	if not Tracking() then
		return
	end
	if EnemyPlayer("target") and (Is(UnitAffectingCombat("target")) or Is(UnitIsUnit("targettarget", "player"))) then
		local info = ReadUnit("target")
		local f = info and AddFoe(enc, info)
		if f and not Is(UnitIsDeadOrGhost("target")) then
			f.alive = true
		end
	end
	OnMe()
end

local function TargetDied()
	if not enc or not Exists("target") then
		return
	end
	local f = enc.foes[ns.Key(ns.UnitFullName("target")) or ""]
	if f and f.proof and f.alive and Is(UnitIsDeadOrGhost("target")) then
		MarkKilled(enc, f, ns.Now())
	end
end

--------------------------------------------------------------------------
-- Your death
--------------------------------------------------------------------------

local function ResolveDeath(recap)
	local d = death
	d.pending = false
	if recap and #recap.attackers > 0 then
		enc = enc or NewEncounter(d.at)
		for _, name in ipairs(recap.attackers) do
			AddFoe(enc, { name = name }, "recap")
		end
		enc.died, enc.deathAt = true, d.at
		if recap.byPlayer then
			local f = AddFoe(enc, { name = recap.killer }, "recap")
			if f then
				f.killedMe = true
			end
		end
	elseif recap then
		ns.Debug("died, and the recap names no player")
	elseif enc and enc.confirmed then
		-- The recap never read. You died in a fight with players: the last
		-- one who had you targeted is the best guess.
		enc.died, enc.deathAt = true, d.at
		local f = enc.lastOnMe and enc.foes[enc.lastOnMe]
		if not (f and f.proof) then
			f = nil
			for _, other in ipairs(enc.list) do
				if other.proof then
					f = other
				end
			end
		end
		if f then
			f.killedMe, f.probable = true, true
		end
	end
	if enc and not combat then
		ScheduleClose(enc.confirmed and 2 or LINGER_QUIET)
	end
end

local function TryRecap(try)
	ns.After(RECAP_TRIES[try], function()
		local d = death
		if not d or not d.pending then
			return
		end
		local recap = ns.Recap.Read(d.at, d.localAt)
		if recap or try >= #RECAP_TRIES then
			ResolveDeath(recap)
		else
			TryRecap(try + 1)
		end
	end)
end

--------------------------------------------------------------------------
-- Duels
--------------------------------------------------------------------------

local function FindPlayer(key)
	local function Try(unit)
		if Exists(unit) and Is(UnitIsPlayer(unit)) and ns.Key(ns.UnitFullName(unit)) == key then
			return ReadUnit(unit)
		end
	end
	local info = Try("target") or Try("mouseover")
	if info then
		return info
	end
	for unit in pairs(plates) do
		info = Try(unit)
		if info then
			return info
		end
	end
end

local function DuelResult(winner, loser, fled)
	local won
	if ns.IsMe(winner) then
		won = true
	elseif ns.IsMe(loser) then
		won = false
	else
		return -- somebody else's duel nearby
	end
	local now = ns.Now()
	local other = ns.JoinName(won and loser or winner)
	if not other then
		return
	end
	local info = FindPlayer(ns.Key(other))
	if not info and duel.opponent and ns.Key(duel.opponent.name) == ns.Key(other) then
		info = duel.opponent
	end
	info = info or { name = other }
	local began = duel.t or now
	local where = ns.Where()
	local rec = {
		t = began,
		dur = math.max(0, now - began),
		char = ns.me.name, realm = ns.me.realm, class = ns.me.class,
		lvl = ns.Call(UnitLevel, "player"),
		zone = where.zone, sub = where.sub, map = where.map, x = where.x, y = where.y,
		kind = "duel",
		result = won and "win" or "loss",
		fled = fled or nil,
		kills = 0,
		foes = { { n = info.name, c = info.class, r = info.race, l = info.level, g = info.guild } },
	}
	duel.recorded = true
	ns.Store.AddWorld(rec)
	Announce(rec)
end

local function OnSystemLine(text)
	text = Plain(text)
	if type(text) ~= "string" then
		return
	end
	if ns.MatchFormat(text, DUEL_COUNTDOWN) then
		if not duel.active then
			duel.active, duel.t = true, ns.Now()
			if Exists("target") and Is(UnitIsPlayer("target")) and not Is(UnitIsUnit("target", "player")) then
				duel.opponent = ReadUnit("target")
			end
		end
		if enc then
			enc.duel = true
		end
		return
	end
	local winner, loser = ns.MatchFormat(text, DUEL_WINNER_KNOCKOUT)
	if winner then
		DuelResult(winner, loser, false)
		return
	end
	winner, loser = ns.MatchFormat(text, DUEL_WINNER_RETREAT)
	if winner then
		DuelResult(winner, loser, true)
	end
end

--------------------------------------------------------------------------
-- Wiring
--------------------------------------------------------------------------

function World.Start()
	ns.On("PLAYER_REGEN_DISABLED", function()
		combat = true
		combatSerial = combatSerial + 1
		closeToken = closeToken + 1
		if not InWorld() then
			return
		end
		local now = ns.Now()
		-- A leftover with no player fought is finished: it must not lend its
		-- start time to whatever comes next.
		if enc and not enc.confirmed then
			local e = enc
			enc = nil
			Detach(e, now)
		end
		if not enc then
			combatBase = ns.Meter.Highest()
			enc = NewEncounter(now)
		end
		Scan()
	end)

	ns.On("PLAYER_REGEN_ENABLED", function()
		combat = false
		combatEnded = ns.Now()
		if enc then
			TargetDied()
			ScheduleClose(enc.confirmed and LINGER or LINGER_QUIET)
		end
	end)

	ns.On("PLAYER_TARGET_CHANGED", Scan)
	ns.On("UPDATE_MOUSEOVER_UNIT", Scan)
	ns.On("UNIT_SPELLCAST_SUCCEEDED", Scan, "player")

	ns.On("NAME_PLATE_UNIT_ADDED", function(unit)
		unit = Plain(unit)
		if type(unit) == "string" then
			plates[unit] = true
			if Tracking() then
				OnMe()
			end
		end
	end)
	ns.On("NAME_PLATE_UNIT_REMOVED", function(unit)
		unit = Plain(unit)
		if type(unit) == "string" then
			plates[unit] = nil
		end
	end)

	-- (unit, action, flag, amount, school): what a unit took, not who dealt it.
	ns.On("UNIT_COMBAT", function(unit, action)
		if not Tracking() or Plain(action) ~= "WOUND" then
			return
		end
		unit = Plain(unit)
		if unit == "target" then
			if EnemyPlayer("target") then
				local info = ReadUnit("target")
				local f = info and AddFoe(enc, info, "hit")
				if f then
					f.alive = true
				end
			end
		elseif unit == "player" then
			for _, seen in ipairs(OnMe()) do
				if seen.fighting then
					AddFoe(enc, { name = seen.foe.name }, "hit you")
				end
			end
		end
	end, "target", "player")

	ns.On("UNIT_HEALTH", TargetDied, "target")
	ns.On("UNIT_FLAGS", TargetDied, "target")

	-- "X dies, honorable kill Rank: Y (Estimated Honor Points: N)"
	ns.On("CHAT_MSG_COMBAT_HONOR_GAIN", function(raw)
		local text = Plain(raw)
		if type(text) ~= "string" then
			ns.Log("note", "honor line unreadable: " .. (ns.IsSecret(raw) and "secret" or type(raw)))
			return
		end
		if not InWorld() or duel.active then
			return
		end
		local name = ns.MatchFormat(text, COMBATLOG_HONORGAIN) or ns.MatchFormat(text, COMBATLOG_HONORGAIN_NO_RANK)
		name = ns.JoinName(name)
		if not name then
			-- Kept word for word (debug mode only): a kill line that is not
			-- understood is a kill that goes unlogged.
			ns.Log("note", "honor line not understood: [" .. text .. "] formats: ["
				.. tostring(Plain(COMBATLOG_HONORGAIN)) .. "] [" .. tostring(Plain(COMBATLOG_HONORGAIN_NO_RANK)) .. "]")
			return
		end
		local now = ns.Now()
		enc = enc or NewEncounter(now)
		local f = AddFoe(enc, { name = name }, "honor")
		if f then
			MarkKilled(enc, f, now)
			enc.honor = enc.honor + (tonumber(text:match("(%d+)%D*$")) or 0)
		end
		if not combat then
			ScheduleClose(LINGER)
		end
	end)

	-- Your own killing blow, or your pet's: the game names the pet as the
	-- attacker, and its kill is yours.
	ns.On("PARTY_KILL", function(attacker, target)
		attacker, target = Plain(attacker), Plain(target)
		if not enc then
			return
		end
		if type(attacker) ~= "string" or type(target) ~= "string" then
			if enc.confirmed then
				ns.Log("note", "killing blow unreadable during a PvP fight")
			end
			return
		end
		local f = enc.foes[guidKey[target] or ""]
		if attacker ~= ns.me.guid and attacker ~= ns.Call(UnitGUID, "pet") then
			if f then
				ns.Log("note", "killing blow on " .. f.name .. " by another: " .. (attacker:match("^%a+") or "?"))
			end
			return
		end
		if f then
			AddFoe(enc, { name = f.name }, "killing blow")
			f.kb = true
			MarkKilled(enc, f, ns.Now())
		end
	end)

	ns.On("PLAYER_DEAD", function()
		if not InWorld() or duel.active then
			return
		end
		if UnitIsFeignDeath and Is(UnitIsFeignDeath("player")) then
			return
		end
		local now = ns.Now()
		if death and now - death.at < 3 then
			return -- the client tells one death twice
		end
		death = { at = now, localAt = time(), pending = true }
		if enc then
			OnMe()
		end
		TryRecap(1)
	end)

	ns.On("CHAT_MSG_SYSTEM", OnSystemLine)
	ns.On("DUEL_FINISHED", function()
		-- The result line comes in the same moment, before or after.
		ns.After(1.5, function()
			duel = { active = false }
		end)
	end)

	ns.On("PLAYER_ENTERING_WORLD", function()
		ns.ReadMe()
		wipe(plates)
		combat = ns.Call(UnitAffectingCombat, "player") == true
		if not InWorld() then
			Flush()
		end
	end)
	ns.On("PLAYER_LEAVING_WORLD", Flush)
	ns.On("PLAYER_LOGOUT", Flush)
end
