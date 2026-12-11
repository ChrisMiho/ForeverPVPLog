local addonName, ns = ...

-- Shared helpers. Everything the game hands an addon on this client may be a
-- "secret" value: one that throws when compared, indexed or concatenated. So
-- every value read from the game goes through Plain (or Call / Field) first.

ns.name = addonName

local issecret = issecretvalue

-- `value` when it is safe to use, otherwise `fallback` (nil by default).
local function Plain(value, fallback)
	if issecret and issecret(value) then
		return fallback
	end
	return value
end
ns.Plain = Plain

function ns.IsSecret(value)
	return issecret ~= nil and issecret(value) == true
end

-- Calls a game function that may not exist or may throw; up to four plain results.
function ns.Call(fn, ...)
	if type(fn) ~= "function" then
		return nil
	end
	local ok, a, b, c, d = pcall(fn, ...)
	if not ok then
		return nil
	end
	return Plain(a), Plain(b), Plain(c), Plain(d)
end

local function Index(t, k)
	return t[k]
end

-- t[k], plain, for a table the game built (it may be guarded).
function ns.Field(t, k)
	if type(t) ~= "table" or (issecret and issecret(t)) then
		return nil
	end
	local ok, v = pcall(Index, t, k)
	if not ok then
		return nil
	end
	return Plain(v)
end

function ns.Now()
	local now = ns.Call(GetServerTime)
	if type(now) == "number" then
		return now
	end
	return time()
end

--------------------------------------------------------------------------
-- Names
--------------------------------------------------------------------------
-- This client names characters "First Surname". The same player arrives as
-- ("First", "Surname") from UnitName, "First Surname" in chat lines and
-- "First-Surname" in a few events. Key() folds them all to one comparison key.

function ns.Key(name)
	if type(name) ~= "string" then
		return nil
	end
	local key = name:gsub("[%s%-]", ""):lower()
	if key == "" then
		return nil
	end
	return key
end

local function IsRealm(text)
	local realm = ns.Call(GetRealmName)
	local short = ns.Call(GetNormalizedRealmName)
	return text == realm or text == short
end

-- One display name from the one or two parts the client gave, or nil.
function ns.JoinName(a, b)
	a, b = Plain(a), Plain(b)
	if type(a) ~= "string" or a == "" or a == UNKNOWNOBJECT or a == UNKNOWN then
		return nil
	end
	if type(b) == "string" and b ~= "" and not IsRealm(b) then
		a = a .. " " .. b
	end
	return (a:gsub("%-", " "))
end

function ns.UnitFullName(unit)
	local ok, a, b = pcall(UnitName, unit)
	if not ok then
		return nil
	end
	return ns.JoinName(a, b)
end

-- Who the player is; filled at login (Init.lua).
ns.me = {}

function ns.ReadMe()
	local me = ns.me
	me.name = ns.UnitFullName("player") or me.name
	me.key = ns.Key(me.name)
	me.guid = ns.Call(UnitGUID, "player") or me.guid
	me.realm = ns.Call(GetRealmName) or me.realm
	me.faction = ns.Call(UnitFactionGroup, "player") or me.faction
	local _, class = ns.Call(UnitClass, "player")
	me.class = class or me.class
	return me
end

function ns.IsMe(name)
	local key = ns.Key(name)
	return key ~= nil and key == ns.me.key
end

--------------------------------------------------------------------------
-- The client's format strings as patterns
--------------------------------------------------------------------------

local patterns = {}

-- "%2$s has fled from %1$s in a duel" -> a Lua pattern and which argument
-- each capture is ({ 2, 1 }).
local function FormatPattern(fmt)
	local cached = patterns[fmt]
	if cached then
		return cached[1], cached[2]
	end
	local out, order, i, n = {}, {}, 1, 0
	while i <= #fmt do
		local pos, kind = fmt:match("^%%(%d+)%$([sd])", i)
		local len
		if pos then
			len = #pos + 3
		else
			kind = fmt:match("^%%([sd])", i)
			len = 2
		end
		if kind then
			n = n + 1
			order[n] = tonumber(pos) or n
			out[#out + 1] = kind == "d" and "(%-?%d+)" or "(.-)"
			i = i + len
		else
			local c = fmt:sub(i, i)
			out[#out + 1] = (c:gsub("[%^%$%(%)%%%.%[%]%*%+%-%?]", "%%%0"))
			i = i + 1
		end
	end
	local pattern = "^" .. table.concat(out) .. "$"
	patterns[fmt] = { pattern, order }
	return pattern, order
end

-- The arguments `text` was formatted with, in argument order, or nil.
function ns.MatchFormat(text, fmt)
	if type(text) ~= "string" or type(fmt) ~= "string" or fmt == "" then
		return nil
	end
	local pattern, order = FormatPattern(fmt)
	local found = { text:match(pattern) }
	if #found == 0 or #found ~= #order then
		return nil
	end
	local args = {}
	for i, position in ipairs(order) do
		args[position] = found[i]
	end
	return unpack(args, 1, #order)
end

--------------------------------------------------------------------------
-- Where the player stands
--------------------------------------------------------------------------

function ns.Where()
	local where = {
		zone = ns.Call(GetRealZoneText) or ns.Call(GetZoneText),
		sub = ns.Call(GetSubZoneText),
	}
	if where.sub == "" or where.sub == where.zone then
		where.sub = nil
	end
	if C_Map and C_Map.GetBestMapForUnit then
		local map = ns.Call(C_Map.GetBestMapForUnit, "player")
		if type(map) == "number" then
			where.map = map
			local ok, pos = pcall(C_Map.GetPlayerMapPosition, map, "player")
			if ok and type(pos) == "table" and not ns.IsSecret(pos) and pos.GetXY then
				local okXY, x, y = pcall(pos.GetXY, pos)
				x, y = Plain(x), Plain(y)
				if okXY and type(x) == "number" and type(y) == "number" and (x > 0 or y > 0) then
					where.x = math.floor(x * 1000 + 0.5) / 10
					where.y = math.floor(y * 1000 + 0.5) / 10
				end
			end
		end
	end
	return where
end

function ns.InInstance()
	local inside, kind = ns.Call(IsInInstance)
	return inside == true, kind
end

--------------------------------------------------------------------------
-- Text
--------------------------------------------------------------------------

function ns.Duration(seconds)
	if type(seconds) ~= "number" or seconds < 0 then
		return "-"
	end
	seconds = math.floor(seconds + 0.5)
	if seconds >= 3600 then
		return string.format("%d:%02d:%02d", math.floor(seconds / 3600), math.floor(seconds % 3600 / 60), seconds % 60)
	end
	return string.format("%d:%02d", math.floor(seconds / 60), seconds % 60)
end

function ns.Short(n)
	if type(n) ~= "number" then
		return "-"
	end
	if n >= 1000000 then
		return string.format("%.1fm", n / 1000000)
	elseif n >= 10000 then
		return string.format("%.0fk", n / 1000)
	elseif n >= 1000 then
		return string.format("%.1fk", n / 1000)
	end
	return tostring(math.floor(n + 0.5))
end

function ns.Date(t)
	if type(t) ~= "number" then
		return "-"
	end
	return date("%Y-%m-%d %H:%M", t)
end

-- `text` in the class's colour; white when the class is not known.
function ns.ClassText(text, class)
	local color = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
	if not color then
		return text
	end
	return string.format("|cff%02x%02x%02x%s|r", color.r * 255, color.g * 255, color.b * 255, text)
end

function ns.ClassName(class)
	if not class then
		return nil
	end
	return (LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[class]) or class
end

function ns.Print(text)
	print("|cffffd100ForeverPVPLog|r " .. tostring(text))
end

function ns.Debug(...)
	if ns.db and ns.db.debug then
		print("|cff888888FPL|r", ...)
	end
end

--------------------------------------------------------------------------
-- Events and timers
--------------------------------------------------------------------------

local handlers = {}
local frame = CreateFrame("Frame")
local reported = {}

-- Runs fn; an error is told once in chat instead of breaking the game's UI.
local function OnError(err)
	err = tostring(err)
	local stack = ns.Stack and ns.Stack(3) or ""
	if ns.Log then
		ns.Log("error", err .. " | doing=" .. tostring(ns.doing) .. " | stack: " .. stack)
	end
	return err
end

function ns.Protect(fn, ...)
	local ok, err = xpcall(fn, OnError, ...)
	if not ok and not reported[err] then
		reported[err] = true
		ns.Print("error: " .. tostring(err))
	end
	return ok
end

frame:SetScript("OnEvent", function(_, event, ...)
	local list = handlers[event]
	if not list then
		return
	end
	-- The game's "blocked" events arrive in the middle of whatever caused
	-- them: they must not overwrite the note of what that was.
	if event == "ADDON_ACTION_BLOCKED" or event == "ADDON_ACTION_FORBIDDEN" then
		for i = 1, #list do
			ns.Protect(list[i], ...)
		end
		return
	end
	local outer = ns.doing
	ns.doing = event
	if ns.Trail then
		ns.Trail(event)
	end
	for i = 1, #list do
		ns.Protect(list[i], ...)
	end
	ns.doing = outer
end)

-- fn(...) on `event`. With units, only for those units. An event this client
-- does not know is skipped quietly.
function ns.On(event, fn, ...)
	if not handlers[event] then
		local ok
		if ... then
			ok = pcall(frame.RegisterUnitEvent, frame, event, ...)
		else
			ok = pcall(frame.RegisterEvent, frame, event)
		end
		if not ok then
			ns.missingEvents = ns.missingEvents or {}
			ns.missingEvents[#ns.missingEvents + 1] = event
			if ns.Log then
				ns.Log("note", "this client refused the event " .. event)
			end
			return false
		end
		handlers[event] = {}
	end
	local list = handlers[event]
	list[#list + 1] = fn
	return true
end

function ns.After(seconds, fn)
	local from = ns.doing
	C_Timer.After(seconds, function()
		local outer = ns.doing
		ns.doing = "timer after " .. tostring(from or "load")
		ns.Protect(fn)
		ns.doing = outer
	end)
end
