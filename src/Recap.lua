local _, ns = ...

-- Who killed you. The combat log is closed to addons on this client, so the
-- only source is the game's own death recap (C_DeathRecap): the last hits you
-- took, each with its source's GUID and name. It may not read for a moment
-- after the death, so callers retry.

local Recap = {}
ns.Recap = Recap

-- How far the recap's newest hit may be from the death we saw. A recap further
-- away than this is an older death's.
local SLACK = 20

local function IsPlayerGUID(guid)
	return type(guid) == "string" and guid:sub(1, 7) == "Player-"
end

-- The newest death recap, if it is this death's:
--   { killer = name or nil, byPlayer = bool, attackers = { names of players } }
-- or nil when it cannot be read (yet) or belongs to another death.
-- diedAt, diedLocal: the death's time by the server's clock and by this PC's.
function Recap.Read(diedAt, diedLocal)
	local api = C_DeathRecap
	if type(api) ~= "table" or type(api.GetRecapEvents) ~= "function" then
		return nil
	end
	ns.Trail("call:C_DeathRecap.GetRecapEvents")
	local ok, events = pcall(api.GetRecapEvents)
	if not ok or type(events) ~= "table" or ns.IsSecret(events) then
		return nil
	end

	local out = { attackers = {} }
	local seen = {}
	local newest, newestTime, overkill
	for i = 1, 50 do
		local event = ns.Field(events, i)
		if event == nil then
			break
		end
		if type(event) == "table" then
			local stamp = ns.Field(event, "timestamp")
			local guid = ns.Field(event, "sourceGUID")
			local name = ns.Field(event, "sourceName")
			local over = ns.Field(event, "overkill")
			if type(stamp) == "number" and (not newestTime or stamp > newestTime) then
				newest, newestTime = event, stamp
			end
			if type(over) == "number" and over > 0 then
				overkill = event
			end
			if IsPlayerGUID(guid) and guid ~= ns.me.guid then
				local full = ns.JoinName(name)
				local key = ns.Key(full)
				if key and not seen[key] then
					seen[key] = true
					out.attackers[#out.attackers + 1] = full
				end
			end
		end
	end

	if not newestTime then
		return nil
	end
	local near = math.abs(newestTime - diedAt) <= SLACK
		or (diedLocal and math.abs(newestTime - diedLocal) <= SLACK)
	if not near then
		return nil
	end

	local blow = overkill or newest
	local guid = ns.Field(blow, "sourceGUID")
	if IsPlayerGUID(guid) and guid ~= ns.me.guid then
		out.killer = ns.JoinName(ns.Field(blow, "sourceName"))
		out.byPlayer = out.killer ~= nil
	end
	return out
end

local function Show(t, k)
	local ok, v = pcall(function()
		return t[k]
	end)
	if not ok then
		return "?"
	elseif ns.IsSecret(v) then
		return "secret"
	end
	return tostring(v)
end

-- What a recap the damage meter listed holds, as one line for the debug log:
-- it is not yet known whether this client names the spell of an enemy's death.
function Recap.Describe(recapID)
	local api = C_DeathRecap
	if type(recapID) ~= "number" or recapID <= 0 then
		return "no recap id (" .. tostring(recapID) .. ")"
	end
	if type(api) ~= "table" or type(api.GetRecapEvents) ~= "function" then
		return "no recap API"
	end
	local ok, events = pcall(api.GetRecapEvents, recapID)
	if not ok or type(events) ~= "table" then
		return "recap " .. recapID .. " not given"
	elseif ns.IsSecret(events) then
		return "recap " .. recapID .. " secret"
	end
	local rows = {}
	for i = 1, 10 do
		local okRow, event = pcall(function()
			return events[i]
		end)
		if not okRow or event == nil then
			break
		end
		if ns.IsSecret(event) or type(event) ~= "table" then
			rows[#rows + 1] = "[" .. i .. "] secret"
		else
			rows[#rows + 1] = string.format("[%d] %s src=%s spell=%s/%s amount=%s overkill=%s", i,
				Show(event, "event"), Show(event, "sourceName"), Show(event, "spellId"), Show(event, "spellName"),
				Show(event, "amount"), Show(event, "overkill"))
		end
	end
	return ("recap " .. recapID .. ": " .. (#rows > 0 and table.concat(rows, "; ") or "empty")):sub(1, 700)
end

-- Who dealt the killing blow in a recap the damage meter listed (an enemy's
-- death), or nil.
function Recap.KillerOf(recapID)
	local api = C_DeathRecap
	if type(recapID) ~= "number" or recapID <= 0 or type(api) ~= "table" or type(api.GetRecapEvents) ~= "function" then
		return nil
	end
	local ok, events = pcall(api.GetRecapEvents, recapID)
	if not ok or type(events) ~= "table" or ns.IsSecret(events) then
		return nil
	end
	local killer
	for i = 1, 50 do
		local event = ns.Field(events, i)
		if event == nil then
			break
		end
		local over = ns.Field(event, "overkill")
		if type(over) == "number" and over > 0 then
			killer = ns.JoinName(ns.Field(event, "sourceName"))
		end
	end
	return killer
end
