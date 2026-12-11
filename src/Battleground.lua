local _, ns = ...

-- Battleground matches: one entry a match, with the result, your numbers and
-- the final scoreboard.
--
-- What this client gives (learned from social_diary's Capture/Matches.lua,
-- which probed it in real matches):
--   in and out   IsInInstance "pvp" and GetInstanceInfo, on entering the
--                world, a zone change and the match's own state events.
--   the end      PVP_MATCH_COMPLETE (winner, duration); GetBattlefieldWinner
--                as a second source.
--   the board    secret while the match runs. It reads about a second after
--                the end and is empty again some 17 seconds later, so it is
--                asked for at once and read every RETRY seconds until it does.
--   deaths       PLAYER_DEAD, and the death recap for who did it.
--   honor kills  the honor line in chat, which stays plain in a match.
--
-- The match being played is kept in the saved file (db.active), so a /reload
-- or a crash in the middle loses nothing.

local BG = {}
ns.BG = BG

local Plain = ns.Plain

local FIRST, RETRY, TRIES = 1, 2, 12 -- reading the board after the end
local ASK_EVERY = 15 -- asking for fresh scores while it runs
local STALE = 3 * 3600 -- a saved open match older than this is not resumed

local cur -- the match being played (== ns.db.active)
local lastSaved -- { map, at }: so a late event cannot reopen a closed match
local lastRead = 0
local lastDeath = 0

local function FactionIndex(v)
	v = Plain(v)
	if v == "Horde" or v == 0 then
		return 0
	elseif v == "Alliance" or v == 1 then
		return 1
	end
	return nil
end

-- In a battleground (or arena) now: { id, name, kind }, or nil.
local function Here()
	local inside, kind = ns.InInstance()
	if not inside or (kind ~= "pvp" and kind ~= "arena") then
		return nil
	end
	local ok, name, _, _, _, _, _, _, id = pcall(GetInstanceInfo)
	if not ok then
		return nil
	end
	name, id = Plain(name), Plain(id)
	return {
		id = type(id) == "number" and id or 0,
		name = type(name) == "string" and name ~= "" and name or (ns.Call(GetRealZoneText) or "Battleground"),
		kind = kind,
	}
end

local function Winner()
	local winner = C_PvP and ns.Call(C_PvP.GetActiveMatchWinner)
	if winner == nil then
		winner = ns.Call(GetBattlefieldWinner)
	end
	return type(winner) == "number" and winner or nil
end

-- The match is over on the client's side.
local function Over()
	if C_PvP and C_PvP.GetActiveMatchState and Enum and Enum.PvPMatchState then
		local state = ns.Call(C_PvP.GetActiveMatchState)
		if state ~= nil and (state == Enum.PvPMatchState.Complete or state == Enum.PvPMatchState.PostRound) then
			return true
		end
	end
	return ns.Call(GetBattlefieldWinner) ~= nil
end

--------------------------------------------------------------------------
-- The scoreboard
--------------------------------------------------------------------------

local function Num(v)
	return type(v) == "number" and v or nil
end

local function ScoreRow(i)
	local row
	if C_PvP and C_PvP.GetScoreInfo then
		local ok, info = pcall(C_PvP.GetScoreInfo, i)
		if ok and type(info) == "table" and not ns.IsSecret(info) then
			local F = function(key)
				return ns.Field(info, key)
			end
			row = {
				n = ns.JoinName(F("name")),
				guid = F("guid"),
				s = FactionIndex(F("faction")),
				c = F("classToken"),
				r = F("raceName"),
				kb = Num(F("killingBlows")), hk = Num(F("honorableKills")), d = Num(F("deaths")),
				dmg = Num(F("damageDone")), heal = Num(F("healingDone")), h = Num(F("honorGained")),
			}
		end
	end
	if not row and GetBattlefieldScore then
		local ok, name, kb, hk, deaths, honor, faction, _, race, _, classToken, damage, healing =
			pcall(GetBattlefieldScore, i)
		if ok then
			row = {
				n = ns.JoinName(name),
				s = FactionIndex(faction),
				c = Plain(classToken),
				r = Plain(race),
				kb = Num(Plain(kb)), hk = Num(Plain(hk)), d = Num(Plain(deaths)),
				dmg = Num(Plain(damage)), heal = Num(Plain(healing)), h = Num(Plain(honor)),
			}
		end
	end
	if not row or not row.n then
		return nil
	end
	if type(row.c) ~= "string" then
		row.c = nil
	end
	if type(row.r) ~= "string" then
		row.r = nil
	end
	return row
end

-- Writes the board into the match if its numbers read: true when it did.
local function ReadBoard(m)
	local n = ns.Call(GetNumBattlefieldScores)
	if type(n) ~= "number" or n < 1 then
		return false
	end
	local rows, readable, mine = {}, 0, nil
	for i = 1, n do
		local row = ScoreRow(i)
		if row then
			if row.kb then
				readable = readable + 1
			end
			if (row.guid and row.guid == ns.me.guid) or ns.Key(row.n) == ns.me.key then
				mine = row
			end
			row.guid = nil
			rows[#rows + 1] = row
		end
	end
	if readable == 0 then
		return false
	end
	m.board = rows
	if mine then
		m.kb, m.hk, m.d, m.dmg, m.heal, m.bhonor = mine.kb, mine.hk, mine.d, mine.dmg, mine.heal, mine.h
		m.side = mine.s or m.side
	end
	return true
end

local function Ask()
	if RequestBattlefieldScoreData then
		ns.Trail("call:RequestBattlefieldScoreData")
		pcall(RequestBattlefieldScoreData)
	end
end

-- While the match runs the board is usually secret; when it is not, the
-- latest reading is kept so leaving early still leaves numbers.
local function Peek()
	if not cur or cur.winner ~= nil then
		return
	end
	local now = GetTime()
	if now - lastRead < 10 then
		return
	end
	lastRead = now
	ReadBoard(cur)
end

--------------------------------------------------------------------------
-- Open and close
--------------------------------------------------------------------------

local RESULT_TEXT = { win = "Win", loss = "Loss", draw = "Draw", left = "Left early" }

local function Close(m, complete)
	local now = ns.Now()
	if complete and (m.winner == 0 or m.winner == 1) and m.side then
		m.result = m.winner == m.side and "win" or "loss"
	elseif complete then
		m.result = "draw"
	else
		m.result = "left"
	end
	if type(m.dur) ~= "number" then
		m.dur = math.max(0, (m.seenAt or now) - (m.began or m.t))
	end
	m.began, m.seenAt, m.sweeping = nil, nil, nil
	m.killers, m.victims = m.killers or {}, m.victims or {}
	if not next(m.killers) then
		m.killers = nil
	end
	if not next(m.victims) then
		m.victims = nil
	end
	lastSaved = { map = m.map, at = now }
	if cur == m then
		cur = nil
	end
	ns.db.active = nil
	ns.Store.AddBG(m)
	if ns.Settings.Get("announceBG") then
		ns.Print(string.format("Battleground logged: %s, %s", m.name or "?", RESULT_TEXT[m.result]))
	end
end

local function Open(here)
	local now = ns.Now()
	cur = {
		t = now,
		char = ns.me.name, realm = ns.me.realm, class = ns.me.class,
		lvl = ns.Call(UnitLevel, "player"),
		name = here.name, map = here.id, kind = here.kind == "arena" and "arena" or nil,
		side = FactionIndex(ns.me.faction),
		deaths = 0, honor = 0, hkSeen = 0,
		killers = {}, victims = {},
		seenAt = now,
	}
	ns.db.active = cur
	ns.Debug("match opened:", here.name)
	Ask()
end

local function Check()
	local here = Here()
	local saved = ns.db.active
	if here then
		if cur then
			cur.seenAt = ns.Now()
			return
		end
		if saved then
			-- A /reload in the middle of the match: carry on with it.
			if saved.map == here.id and saved.char == ns.me.name and ns.Now() - (saved.t or 0) < STALE then
				cur = saved
				cur.killers, cur.victims = cur.killers or {}, cur.victims or {}
				if cur.winner ~= nil then
					BG.Sweep(cur, 1)
				end
				return
			end
			saved.killers, saved.victims = saved.killers or {}, saved.victims or {}
			Close(saved, saved.winner ~= nil)
		end
		if Over() or (lastSaved and lastSaved.map == here.id and ns.Now() - lastSaved.at < 600) then
			return -- the match already logged, still standing in it
		end
		Open(here)
	else
		local m = cur or saved
		if m then
			m.killers, m.victims = m.killers or {}, m.victims or {}
			Close(m, m.winner ~= nil)
		end
	end
end

function BG.Sweep(m, try)
	if cur ~= m then
		return
	end
	if ReadBoard(m) or try >= TRIES then
		Close(m, true)
		return
	end
	Ask()
	ns.After(RETRY, function()
		BG.Sweep(m, try + 1)
	end)
end

local function Complete(winner, duration)
	if not cur then
		Check()
	end
	local m = cur
	if not m or m.sweeping then
		return
	end
	winner = Plain(winner)
	if type(winner) ~= "number" then
		winner = Winner()
	end
	duration = Plain(duration)
	if type(duration) ~= "number" and C_PvP then
		duration = ns.Call(C_PvP.GetActiveMatchDuration)
	end
	if type(duration) == "number" and duration > 6 * 3600 then
		duration = duration / 1000 -- milliseconds
	end
	m.winner = winner or 255
	m.dur = type(duration) == "number" and duration > 0 and math.floor(duration + 0.5) or nil
	m.seenAt = ns.Now()
	m.sweeping = true
	ns.Debug("match complete: winner", tostring(winner))
	Ask()
	ns.After(FIRST, function()
		BG.Sweep(m, 1)
	end)
end

--------------------------------------------------------------------------
-- Wiring
--------------------------------------------------------------------------

function BG.Current()
	return cur
end

function BG.Start()
	ns.On("PLAYER_ENTERING_WORLD", function()
		ns.After(1, Check)
	end)
	ns.On("ZONE_CHANGED_NEW_AREA", Check)
	ns.On("PVP_MATCH_ACTIVE", Check)
	ns.On("PVP_MATCH_STATE_CHANGED", function()
		Check()
		if cur and not cur.began and C_PvP and C_PvP.GetActiveMatchState and Enum and Enum.PvPMatchState then
			if ns.Call(C_PvP.GetActiveMatchState) == Enum.PvPMatchState.Engaged then
				cur.began = ns.Now() -- the gates open
			end
		end
	end)
	ns.On("PVP_MATCH_COMPLETE", Complete)
	ns.On("UPDATE_BATTLEFIELD_SCORE", function()
		if not cur then
			return
		end
		cur.seenAt = ns.Now()
		-- Clients without PVP_MATCH_COMPLETE: the winner appearing is the end.
		if not cur.sweeping and ns.Call(GetBattlefieldWinner) ~= nil then
			Complete()
		else
			Peek()
		end
	end)

	ns.On("CHAT_MSG_COMBAT_HONOR_GAIN", function(text)
		text = Plain(text)
		if not cur or type(text) ~= "string" then
			return
		end
		cur.honor = cur.honor + (tonumber(text:match("(%d+)%D*$")) or 0)
		local name = ns.MatchFormat(text, COMBATLOG_HONORGAIN) or ns.MatchFormat(text, COMBATLOG_HONORGAIN_NO_RANK)
		name = ns.JoinName(name)
		if name then
			cur.hkSeen = cur.hkSeen + 1
			cur.victims[name] = (cur.victims[name] or 0) + 1
		end
	end)

	ns.On("PLAYER_DEAD", function()
		if not cur or cur.winner ~= nil then
			return
		end
		if UnitIsFeignDeath and Plain(UnitIsFeignDeath("player")) == true then
			return
		end
		local now = ns.Now()
		if now - lastDeath < 3 then
			return
		end
		lastDeath = now
		local m, localAt = cur, time()
		m.deaths = m.deaths + 1
		local function Try(left)
			local recap = ns.Recap.Read(now, localAt)
			if recap and recap.killer then
				m.killers = m.killers or {}
				m.killers[recap.killer] = (m.killers[recap.killer] or 0) + 1
			elseif not recap and left > 0 then
				ns.After(1.5, function()
					Try(left - 1)
				end)
			end
		end
		ns.After(1, function()
			Try(3)
		end)
	end)

	local function Tick()
		if cur and cur.winner == nil then
			cur.seenAt = ns.Now()
			Ask()
		end
		ns.After(ASK_EVERY, Tick)
	end
	ns.After(ASK_EVERY, Tick)
end
