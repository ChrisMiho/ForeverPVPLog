local _, ns = ...

-- Damage numbers. With no combat log, they come from the game's built-in
-- damage meter (C_DamageMeter), the way Details reads them on this client
-- (Details/core/parser_nocleu1.lua):
--
--   - each of your fights is a numbered session;
--   - C_DamageMeter.GetCombatSessionFromID(id, type) lists its sources, each
--     with name, classFilename, totalAmount, isLocalPlayer;
--   - while you are in combat those values are secret. They turn plain a
--     moment after combat ends, so a read that finds a secret answers "wait"
--     and the caller tries again. No /reload is needed.
--
-- Read() sums the sessions of one encounter into your totals and one row per
-- enemy player.

local Meter = {}
ns.Meter = Meter

local T = (Enum and Enum.DamageMeterType) or {}
local TYPE = {
	dmg = T.DamageDone,
	heal = T.HealingDone,
	taken = T.DamageTaken,
	deaths = T.Deaths,
	enemyTaken = T.EnemyDamageTaken,
}
local DISPLAY_ENEMY = 2 -- sourceDisplayType of an enemy source
local FACTION_INDEX = { Horde = 0, Alliance = 1 }

function Meter.Available()
	return type(C_DamageMeter) == "table"
		and type(C_DamageMeter.GetAvailableCombatSessions) == "function"
		and type(C_DamageMeter.GetCombatSessionFromID) == "function"
		and TYPE.dmg ~= nil
end

-- The sessions the client still has, oldest first: { id, dur }.
function Meter.Sessions()
	if not Meter.Available() then
		return {}
	end
	ns.Trail("call:C_DamageMeter.GetAvailableCombatSessions")
	local ok, list = pcall(C_DamageMeter.GetAvailableCombatSessions)
	if not ok or type(list) ~= "table" or ns.IsSecret(list) then
		return {}
	end
	local out = {}
	for i = 1, 500 do
		local s = ns.Field(list, i)
		if s == nil then
			break
		end
		local id = ns.Field(s, "sessionID")
		local dur = ns.Field(s, "durationSeconds")
		if type(id) == "number" then
			out[#out + 1] = { id = id, dur = type(dur) == "number" and dur or 0 }
		end
	end
	table.sort(out, function(a, b)
		return a.id < b.id
	end)
	return out
end

function Meter.Highest()
	local list = Meter.Sessions()
	return list[#list] and list[#list].id or 0
end

-- Whether the client will hand out plain numbers right now.
local function Ready()
	if ns.Call(InCombatLockdown) == true then
		return false
	end
	local R, E = C_RestrictedActions, Enum and Enum.AddOnRestrictionType
	if R and R.GetAddOnRestrictionState and E and E.Combat then
		local state = ns.Call(R.GetAddOnRestrictionState, E.Combat)
		if type(state) == "number" and state > 0 then
			return false
		end
	end
	return true
end

-- The sources of one session and type. Second result true when a secret was
-- met (the session is not finished on the server's side yet).
local function Sources(id, kind)
	local ok, session = pcall(C_DamageMeter.GetCombatSessionFromID, id, kind)
	if not ok or type(session) ~= "table" then
		return {}, false
	end
	if ns.IsSecret(session) then
		return {}, true
	end
	local okList, list = pcall(function()
		return session.combatSources
	end)
	if not okList or type(list) ~= "table" then
		return {}, false
	end
	if ns.IsSecret(list) then
		return {}, true
	end
	local out, secret = {}, false
	for i = 1, 200 do
		local okSrc, src = pcall(function()
			return list[i]
		end)
		if not okSrc or src == nil then
			break
		end
		if ns.IsSecret(src) then
			secret = true
		elseif type(src) == "table" then
			local okName, rawName = pcall(function()
				return src.name
			end)
			local okAmount, rawAmount = pcall(function()
				return src.totalAmount
			end)
			if (okName and ns.IsSecret(rawName)) or (okAmount and ns.IsSecret(rawAmount)) then
				secret = true
			else
				out[#out + 1] = {
					name = ns.JoinName(okName and rawName or nil),
					amount = okAmount and type(rawAmount) == "number" and rawAmount or 0,
					class = ns.Field(src, "classFilename"),
					me = ns.Field(src, "isLocalPlayer") == true,
					display = ns.Field(src, "sourceDisplayType"),
					faction = ns.Field(src, "factionGroup"),
					recap = ns.Field(src, "deathRecapID"),
				}
			end
		end
	end
	return out, secret
end

local function GroupKeys()
	local keys = {}
	local n = ns.Call(GetNumGroupMembers) or 0
	local raid = ns.Call(IsInRaid) == true
	for i = 1, (type(n) == "number" and n or 0) do
		local key = ns.Key(ns.UnitFullName((raid and "raid" or "party") .. i))
		if key then
			keys[key] = true
		end
	end
	return keys
end

local function OtherFaction(faction)
	local mine = ns.me.faction
	if type(faction) == "string" then
		return faction ~= "" and faction ~= "Neutral" and mine ~= nil and faction ~= mine
	elseif type(faction) == "number" then
		local index = FACTION_INDEX[mine or ""]
		return index ~= nil and (faction == 0 or faction == 1) and faction ~= index
	end
	return false
end

-- An enemy player: has a class, is not you or your group, and the client
-- marks it as on the other side.
local function IsEnemyPlayer(row, group)
	if row.me or type(row.class) ~= "string" or row.class == "" then
		return false
	end
	local key = ns.Key(row.name)
	if not key or key == ns.me.key or group[key] then
		return false
	end
	return row.display == DISPLAY_ENEMY or OtherFaction(row.faction)
end

-- Sums the sessions with base < id <= top:
--   { myDmg, myHeal, myTaken, sessions, enemies = { [key] = { name, class,
--     dmg, taken, died, kb } } }
-- or nil and why: "none" (no meter, no such session) or "wait" (still secret).
function Meter.Read(base, top)
	if not Meter.Available() then
		return nil, "none"
	end
	if not Ready() then
		return nil, "wait"
	end
	ns.Trail("call:C_DamageMeter read")
	local out = { myDmg = 0, myHeal = 0, myTaken = 0, sessions = 0, enemies = {} }
	local group = GroupKeys()

	local function Enemy(row)
		local key = ns.Key(row.name)
		local e = out.enemies[key]
		if not e then
			e = { name = row.name, class = row.class, dmg = 0, taken = 0 }
			out.enemies[key] = e
		end
		return e
	end

	for _, s in ipairs(Meter.Sessions()) do
		if s.id > base and s.id <= top then
			out.sessions = out.sessions + 1
			local rows, secret = Sources(s.id, TYPE.dmg)
			if secret then
				return nil, "wait"
			end
			for _, row in ipairs(rows) do
				if row.me then
					out.myDmg = out.myDmg + row.amount
				elseif IsEnemyPlayer(row, group) then
					local e = Enemy(row)
					e.dmg = e.dmg + row.amount
				end
			end
			if TYPE.heal then
				for _, row in ipairs((Sources(s.id, TYPE.heal))) do
					if row.me then
						out.myHeal = out.myHeal + row.amount
					end
				end
			end
			if TYPE.taken then
				for _, row in ipairs((Sources(s.id, TYPE.taken))) do
					if row.me then
						out.myTaken = out.myTaken + row.amount
					end
				end
			end
			if TYPE.enemyTaken then
				for _, row in ipairs((Sources(s.id, TYPE.enemyTaken))) do
					if IsEnemyPlayer(row, group) then
						local e = Enemy(row)
						e.taken = e.taken + row.amount
					end
				end
			end
			if TYPE.deaths then
				for _, row in ipairs((Sources(s.id, TYPE.deaths))) do
					if IsEnemyPlayer(row, group) then
						local e = Enemy(row)
						e.died = true
						ns.Log("note", "enemy death listed: " .. tostring(row.name) .. " | " .. ns.Recap.Describe(row.recap))
						if ns.IsMe(ns.Recap.KillerOf(row.recap)) then
							e.kb = true
						end
					end
				end
			end
		end
	end
	if out.sessions == 0 then
		return nil, "none"
	end
	return out
end
