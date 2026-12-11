local _, ns = ...

-- The window: two tabs (World PvP, Battlegrounds), each its own list, newest
-- first, with a search box and a detail pane for the selected entry. Built on
-- the first open; it redraws itself whenever a new entry is logged, so nothing
-- needs a /reload.
--
-- The window is dragged by its title bar and resized from the bottom right
-- corner. The list keeps its width (its columns are fixed) and gains or loses
-- rows with the height; the detail pane takes whatever width is left. Where it
-- sits and how big it is are saved (db.point, db.size).
--
-- "Options" in the title bar covers the lists with one control per row of
-- Settings.List() (Settings.lua). The controls are drawn here from plain
-- textures instead of registering with the game's own Settings panel: that
-- panel is Blizzard's protected UI, and an addon that reaches into it gets its
-- later actions blocked, the same trap as the StaticPopup note further down.

local UI = {}
ns.UI = UI

local FRAME_NAME = "ForeverPVPLogFrame"
local WHITE = "Interface\\Buttons\\WHITE8x8"

local PALETTE = {
	Alliance = { title = { 0.114, 0.302, 0.690 }, border = { 0.208, 0.408, 0.808 } },
	Horde = { title = { 0.490, 0.110, 0.110 }, border = { 0.651, 0.200, 0.200 } },
}
local BG_COLOR = { 0.06, 0.06, 0.08 }

local L = {
	title = 26, pad = 10,
	listWidth = 556,
	rowHeight = 20,
	top = 26 + 10 + 24 + 8 + 20, -- title, pad, tab bar, gap, summary line
	bottom = 24, -- under the list: the hint line
	grip = 14,
}

local RESULT = {
	win = { "Win", "ff40d040" },
	loss = { "Loss", "ffe04040" },
	trade = { "Trade", "ffe0a030" },
	draw = { "No kill", "ffaaaaaa" },
	left = { "Left", "ffaaaaaa" },
}
local SIDE = { [0] = "Horde", [1] = "Alliance" }

local function ResultText(rec)
	local r = RESULT[rec.result] or { tostring(rec.result), "ffffffff" }
	local text = r[1]
	if rec.kind == "duel" then
		text = "Duel " .. (rec.result == "win" and "won" or "lost")
	elseif rec.result == "draw" and rec.winner ~= nil then
		text = "Draw"
	end
	return "|c" .. r[2] .. text .. "|r"
end

local function FoeNames(rec)
	local names = {}
	for i, foe in ipairs(rec.foes or {}) do
		if i > 3 then
			names[#names + 1] = "+" .. (#rec.foes - 3)
			break
		end
		names[#names + 1] = ns.ClassText(foe.n, foe.c)
	end
	return table.concat(names, ", ")
end

local function N(v)
	return v ~= nil and tostring(v) or "-"
end

-- The columns of each tab: label, width, alignment, text.
local TABS = {
	world = {
		label = "World PvP",
		list = function()
			return ns.db.world
		end,
		columns = {
			{ "Date", 112, "LEFT", function(r) return ns.Date(r.t) end },
			{ "Result", 62, "LEFT", ResultText },
			{ "Opponents", 196, "LEFT", FoeNames },
			{ "Zone", 132, "LEFT", function(r) return r.zone or "-" end },
			{ "Time", 40, "RIGHT", function(r) return ns.Duration(r.dur) end },
		},
	},
	bg = {
		label = "Battlegrounds",
		list = function()
			return ns.db.bgs
		end,
		columns = {
			{ "Date", 112, "LEFT", function(r) return ns.Date(r.t) end },
			{ "Result", 62, "LEFT", ResultText },
			{ "Battleground", 126, "LEFT", function(r) return r.name or "-" end },
			{ "KB", 28, "RIGHT", function(r) return N(r.kb) end },
			{ "HK", 28, "RIGHT", function(r) return N(r.hk or (r.hkSeen and r.hkSeen > 0 and r.hkSeen) or nil) end },
			{ "D", 28, "RIGHT", function(r) return N(r.d or r.deaths) end },
			{ "Dmg", 50, "RIGHT", function(r) return ns.Short(r.dmg) end },
			{ "Heal", 50, "RIGHT", function(r) return ns.Short(r.heal) end },
			{ "Time", 48, "RIGHT", function(r) return ns.Duration(r.dur) end },
		},
	},
}
local MAX_COLUMNS = 9

local window -- the built parts; nil until the first open
local state = { tab = "world", offset = 0, rows = 1, search = "", selected = {}, shown = {} }

--------------------------------------------------------------------------
-- What is listed
--------------------------------------------------------------------------

local haystacks = setmetatable({}, { __mode = "k" })

local function Haystack(rec)
	local hay = haystacks[rec]
	if hay then
		return hay
	end
	local parts = { rec.zone, rec.sub, rec.name, rec.char, rec.result, rec.kind, ns.Date(rec.t) }
	for _, foe in ipairs(rec.foes or {}) do
		parts[#parts + 1] = foe.n
		parts[#parts + 1] = foe.g
		parts[#parts + 1] = foe.c
	end
	for _, row in ipairs(rec.board or {}) do
		parts[#parts + 1] = row.n
	end
	local out = {}
	for _, part in pairs(parts) do
		if type(part) == "string" then
			out[#out + 1] = part:lower()
		end
	end
	hay = table.concat(out, "\n")
	haystacks[rec] = hay
	return hay
end

-- The tab's entries, newest first, that match the search box.
local function Collect()
	local all = TABS[state.tab].list()
	local needle = state.search
	local shown = {}
	for i = #all, 1, -1 do
		local rec = all[i]
		if needle == "" or Haystack(rec):find(needle, 1, true) then
			shown[#shown + 1] = rec
		end
	end
	state.shown = shown
	return shown
end

local function Summary(shown)
	if state.tab == "world" then
		local fights, wins, losses, kills, deaths, duels, duelWins = 0, 0, 0, 0, 0, 0, 0
		for _, r in ipairs(shown) do
			if r.kind == "duel" then
				duels = duels + 1
				if r.result == "win" then
					duelWins = duelWins + 1
				end
			else
				fights = fights + 1
				kills = kills + (r.kills or 0)
				if r.died then
					deaths = deaths + 1
				end
				if r.result == "win" then
					wins = wins + 1
				elseif r.result == "loss" then
					losses = losses + 1
				end
			end
		end
		return string.format("%d fights  |cff40d040%d won|r  |cffe04040%d lost|r   %d kills, %d deaths   Duels %d-%d",
			fights, wins, losses, kills, deaths, duelWins, duels - duelWins)
	end
	local wins, losses, kb, hk, deaths = 0, 0, 0, 0, 0
	for _, r in ipairs(shown) do
		if r.result == "win" then
			wins = wins + 1
		elseif r.result == "loss" then
			losses = losses + 1
		end
		kb = kb + (r.kb or 0)
		hk = hk + (r.hk or r.hkSeen or 0)
		deaths = deaths + (r.d or r.deaths or 0)
	end
	return string.format(
		"%d matches  |cff40d040%d won|r  |cffe04040%d lost|r   %d killing blows, %d honor kills, %d deaths",
		#shown, wins, losses, kb, hk, deaths)
end

--------------------------------------------------------------------------
-- The detail pane's text
--------------------------------------------------------------------------

local GOLD, GREY = "|cffffd100", "|cff999999"

local function WorldDetail(rec)
	local lines = {}
	local function Add(text)
		lines[#lines + 1] = text
	end
	local place = rec.zone or "Unknown place"
	if rec.sub then
		place = place .. " (" .. rec.sub .. ")"
	end
	Add(ResultText(rec) .. (rec.fled and " (fled)" or "") .. "  " .. GOLD .. place .. "|r")
	Add(ns.Date(rec.t) .. "   lasted " .. ns.Duration(rec.dur))
	Add("On " .. ns.ClassText(rec.char or "?", rec.class) .. (rec.lvl and (", level " .. rec.lvl) or ""))
	if rec.x and rec.y then
		Add(string.format("%sAt %.1f, %.1f|r", GREY, rec.x, rec.y))
	end
	if rec.kind ~= "duel" then
		Add(string.format("Kills %d   You died: %s%s", rec.kills or 0, rec.died and "yes" or "no",
			rec.honor and ("   Honor " .. rec.honor) or ""))
	end
	if rec.dmg or rec.taken or rec.heal then
		Add(string.format("You dealt %s, took %s, healed %s", ns.Short(rec.dmg), ns.Short(rec.taken), ns.Short(rec.heal)))
	end
	Add(" ")
	Add(GOLD .. (#(rec.foes or {}) == 1 and "Opponent" or "Opponents") .. "|r")
	for _, foe in ipairs(rec.foes or {}) do
		local who = ns.ClassText(foe.n, foe.c)
		if foe.g then
			who = who .. " " .. GREY .. "<" .. foe.g .. ">|r"
		end
		Add(who)
		local what = {}
		if foe.l then
			what[#what + 1] = foe.l < 0 and "level ??" or ("level " .. foe.l)
		end
		what[#what + 1] = foe.r
		what[#what + 1] = ns.ClassName(foe.c)
		if #what > 0 then
			Add("   " .. table.concat(what, " "))
		end
		local did = {}
		if foe.k then
			did[#did + 1] = "|cff40d040died" .. (foe.k > 1 and (" x" .. foe.k) or "")
				.. (foe.kb and ", your killing blow" or "") .. "|r"
		end
		if foe.km then
			did[#did + 1] = "|cffe04040" .. (foe.p and "probably killed you" or "killed you") .. "|r"
		end
		if #did > 0 then
			Add("   " .. table.concat(did, "; "))
		end
		if foe.dmg or foe.taken then
			Add(string.format("   dealt %s, took %s", ns.Short(foe.dmg), ns.Short(foe.taken)))
		end
		local h = ns.Store.History(foe.n)
		if h and (h.fights > 1 or h.duels > 1 or (h.fights > 0 and h.duels > 0)) then
			local parts = {}
			if h.fights > 0 then
				parts[#parts + 1] = string.format("%d fights, they died %d, killed you %d", h.fights, h.kills, h.deaths)
			end
			if h.duels > 0 then
				parts[#parts + 1] = string.format("duels %d-%d", h.duelWins, h.duels - h.duelWins)
			end
			Add("   " .. GREY .. "All time: " .. table.concat(parts, "; ") .. "|r")
		end
	end
	return table.concat(lines, "\n")
end

local function Counted(map)
	local list = {}
	for name, n in pairs(map) do
		list[#list + 1] = { name = name, n = n }
	end
	table.sort(list, function(a, b)
		if a.n ~= b.n then
			return a.n > b.n
		end
		return a.name < b.name
	end)
	local out = {}
	for _, item in ipairs(list) do
		out[#out + 1] = item.name .. (item.n > 1 and (" x" .. item.n) or "")
	end
	return table.concat(out, ", ")
end

local function BGDetail(rec)
	local lines = {}
	local function Add(text)
		lines[#lines + 1] = text
	end
	Add(ResultText(rec) .. "  " .. GOLD .. (rec.name or "Battleground") .. "|r")
	Add(ns.Date(rec.t) .. "   lasted " .. ns.Duration(rec.dur))
	Add("On " .. ns.ClassText(rec.char or "?", rec.class) .. (rec.lvl and (", level " .. rec.lvl) or "")
		.. (SIDE[rec.side] and (", " .. SIDE[rec.side]) or ""))
	Add(" ")
	Add(GOLD .. "You|r")
	if rec.kb or rec.hk or rec.d then
		Add(string.format("%s killing blows, %s honor kills, %s deaths", N(rec.kb), N(rec.hk), N(rec.d)))
		Add(string.format("%s damage, %s healing", ns.Short(rec.dmg), ns.Short(rec.heal)))
	else
		Add(string.format("%d honor kills seen, %d deaths", rec.hkSeen or 0, rec.deaths or 0))
		Add(GREY .. "The final scoreboard was not read.|r")
	end
	local honor = rec.bhonor or (rec.honor and rec.honor > 0 and rec.honor) or nil
	if honor then
		Add("Honor " .. honor)
	end
	if rec.killers then
		Add("Killed by: " .. Counted(rec.killers))
	end
	if rec.victims then
		Add("Honor kills: " .. Counted(rec.victims))
	end
	if rec.board then
		local sides = { [0] = {}, [1] = {} }
		local other = {}
		for _, row in ipairs(rec.board) do
			local list = sides[row.s] or other
			list[#list + 1] = row
		end
		local function Team(title, rows)
			if #rows == 0 then
				return
			end
			table.sort(rows, function(a, b)
				if (a.kb or 0) ~= (b.kb or 0) then
					return (a.kb or 0) > (b.kb or 0)
				end
				return (a.dmg or 0) > (b.dmg or 0)
			end)
			Add(" ")
			Add(GOLD .. title .. " (" .. #rows .. ")|r")
			for _, row in ipairs(rows) do
				local name = ns.ClassText(row.n, row.c)
				if ns.Key(row.n) == ns.Key(rec.char) then
					name = name .. " " .. GOLD .. "(you)|r"
				end
				Add(name)
				Add(string.format("   %s%s KB, %s HK, %s D, %s dmg, %s heal|r", GREY, N(row.kb), N(row.hk), N(row.d),
					ns.Short(row.dmg), ns.Short(row.heal)))
			end
		end
		local mine = rec.side == 1 and 1 or 0
		Team(SIDE[mine], sides[mine])
		Team(SIDE[1 - mine], sides[1 - mine])
		Team("Others", other)
	end
	return table.concat(lines, "\n")
end

-- The detail text of one entry ("world" or "bg").
function UI.Detail(tab, rec)
	return tab == "bg" and BGDetail(rec) or WorldDetail(rec)
end

--------------------------------------------------------------------------
-- Building
--------------------------------------------------------------------------

local function Tint()
	return PALETTE[UnitFactionGroup("player")] or PALETTE.Alliance
end

-- Where the window sits and, once it has been resized, how big it is.
local function SavePosition(frame, sized)
	local point, _, relativePoint, x, y = frame:GetPoint(1)
	if point then
		ns.db.point = { point = point, relativePoint = relativePoint, x = x, y = y }
	end
	if sized then
		ns.db.size = ns.Settings.Size({ w = frame:GetWidth(), h = frame:GetHeight() })
	end
end

local function Panel(parent, tint)
	local panel = CreateFrame("Frame", nil, parent, "BackdropTemplate")
	panel:SetBackdrop({ bgFile = WHITE, edgeFile = WHITE, edgeSize = 1 })
	panel:SetBackdropColor(0, 0, 0, 0.35)
	panel:SetBackdropBorderColor(tint.border[1], tint.border[2], tint.border[3], 0.6)
	return panel
end

local function BuildTitle(frame, tint)
	local bar = CreateFrame("Frame", nil, frame)
	bar:SetPoint("TOPLEFT", frame, "TOPLEFT", 1, -1)
	bar:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -1, -1)
	bar:SetHeight(L.title)
	bar:EnableMouse(true)
	bar:RegisterForDrag("LeftButton")
	bar:SetScript("OnDragStart", function()
		if not ns.Settings.Get("lock") then
			frame:StartMoving()
		end
	end)
	bar:SetScript("OnDragStop", function()
		frame:StopMovingOrSizing()
		frame:SetUserPlaced(false)
		SavePosition(frame)
	end)
	local bg = bar:CreateTexture(nil, "BACKGROUND")
	bg:SetAllPoints()
	bg:SetColorTexture(unpack(tint.title))
	local title = bar:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	title:SetPoint("LEFT", bar, "LEFT", L.pad, 0)
	title:SetText("ForeverPVPLog")
	local close = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
	close:SetSize(L.title, L.title)
	close:SetPoint("TOPRIGHT", frame, "TOPRIGHT", 0, 0)
	close:SetFrameLevel(bar:GetFrameLevel() + 1)

	local options = CreateFrame("Button", nil, frame)
	options:SetSize(70, L.title)
	options:SetPoint("RIGHT", close, "LEFT", -2, 0)
	options:SetFrameLevel(bar:GetFrameLevel() + 1)
	options.text = options:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	options.text:SetPoint("CENTER")
	local hl = options:CreateTexture(nil, "HIGHLIGHT")
	hl:SetAllPoints()
	hl:SetColorTexture(1, 1, 1, 0.12)
	options:SetScript("OnClick", function()
		UI.ShowOptions(not UI.OptionsShown())
	end)
	return options
end

local function BuildTabs(frame, tint)
	local tabs = {}
	local x = L.pad
	for _, key in ipairs({ "world", "bg" }) do
		local tab = CreateFrame("Button", nil, frame, "BackdropTemplate")
		tab:SetSize(130, 24)
		tab:SetPoint("TOPLEFT", frame, "TOPLEFT", x, -(L.title + L.pad))
		tab:SetBackdrop({ bgFile = WHITE, edgeFile = WHITE, edgeSize = 1 })
		tab.text = tab:CreateFontString(nil, "OVERLAY", "GameFontNormal")
		tab.text:SetPoint("CENTER")
		tab.text:SetText(TABS[key].label)
		tab:SetScript("OnClick", function()
			UI.SetTab(key)
		end)
		tab.tint = tint
		tabs[key] = tab
		x = x + 134
	end
	return tabs
end

local function BuildSearch(frame)
	local box = CreateFrame("EditBox", nil, frame, "InputBoxTemplate")
	box:SetSize(170, 20)
	box:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -(L.pad + 2), -(L.title + L.pad + 2))
	box:SetAutoFocus(false)
	box:SetMaxLetters(40)
	box:SetScript("OnTextChanged", function(self)
		local text = (self:GetText() or ""):lower():match("^%s*(.-)%s*$")
		if text ~= state.search then
			state.search = text
			state.offset = 0
			UI.Refresh()
		end
	end)
	box:SetScript("OnEscapePressed", function(self)
		self:ClearFocus()
	end)
	box:SetScript("OnEnterPressed", function(self)
		self:ClearFocus()
	end)
	local label = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	label:SetPoint("RIGHT", box, "LEFT", -10, 0)
	label:SetText("Search")
	return box
end

local function NewRow(list, r, tint)
	local row = CreateFrame("Button", nil, list)
	row:SetHeight(L.rowHeight)
	row:SetPoint("TOPLEFT", list, "TOPLEFT", 4, -(4 + r * L.rowHeight))
	row:SetPoint("TOPRIGHT", list, "TOPRIGHT", -16, -(4 + r * L.rowHeight))
	local hl = row:CreateTexture(nil, "HIGHLIGHT")
	hl:SetAllPoints()
	hl:SetColorTexture(1, 1, 1, 0.08)
	row.pick = row:CreateTexture(nil, "BACKGROUND")
	row.pick:SetAllPoints()
	row.pick:SetColorTexture(tint.border[1], tint.border[2], tint.border[3], 0.35)
	row.pick:Hide()
	row.cells = {}
	for i = 1, MAX_COLUMNS do
		local fs = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		fs:SetHeight(L.rowHeight)
		fs:SetWordWrap(false)
		row.cells[i] = fs
	end
	row:SetScript("OnClick", function(self)
		if self.rec then
			state.selected[state.tab] = self.rec
			UI.Refresh()
		end
	end)
	row:Hide()
	return row
end

local function BuildList(frame, tint)
	local list = Panel(frame, tint)
	list:SetPoint("TOPLEFT", frame, "TOPLEFT", L.pad, -L.top)
	list:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", L.pad, L.bottom)
	list:SetWidth(L.listWidth)
	list:EnableMouseWheel(true)
	list:SetScript("OnMouseWheel", function(_, delta)
		UI.Scroll(-delta * 3)
	end)

	local headers = {}
	for i = 1, MAX_COLUMNS do
		local fs = list:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
		fs:SetHeight(L.rowHeight)
		headers[i] = fs
	end

	-- Rows are made by EnsureRows, as many as the window's height shows.
	local rows = {}

	local bar = CreateFrame("Slider", nil, list)
	bar:SetOrientation("VERTICAL")
	bar:SetPoint("TOPRIGHT", list, "TOPRIGHT", -3, -(4 + L.rowHeight))
	bar:SetPoint("BOTTOMRIGHT", list, "BOTTOMRIGHT", -3, 4)
	bar:SetWidth(8)
	local track = bar:CreateTexture(nil, "BACKGROUND")
	track:SetAllPoints()
	track:SetColorTexture(1, 1, 1, 0.05)
	local thumb = bar:CreateTexture(nil, "OVERLAY")
	thumb:SetColorTexture(tint.border[1], tint.border[2], tint.border[3], 0.9)
	thumb:SetSize(8, 36)
	bar:SetThumbTexture(thumb)
	bar:SetMinMaxValues(0, 0)
	bar:SetValueStep(1)
	bar:SetValue(0)
	bar:SetScript("OnValueChanged", function(_, value)
		local offset = math.floor((value or 0) + 0.5)
		if offset ~= state.offset then
			state.offset = offset
			UI.Refresh()
		end
	end)

	local empty = list:CreateFontString(nil, "OVERLAY", "GameFontDisable")
	empty:SetPoint("CENTER", list, "CENTER", 0, 0)
	empty:SetWidth(L.listWidth - 60)

	return { frame = list, headers = headers, rows = rows, bar = bar, empty = empty }
end

local function BuildDetail(frame, tint, listFrame)
	local panel = Panel(frame, tint)
	panel:SetPoint("TOPLEFT", listFrame, "TOPRIGHT", 8, 0)
	panel:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -L.pad, L.pad + 28)

	local scroll = CreateFrame("ScrollFrame", nil, panel)
	scroll:SetPoint("TOPLEFT", panel, "TOPLEFT", 8, -8)
	scroll:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", -8, 8)
	local child = CreateFrame("Frame", nil, scroll)
	child:SetSize(10, 10) -- Relayout gives both their width
	scroll:SetScrollChild(child)
	local text = child:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	text:SetPoint("TOPLEFT", child, "TOPLEFT", 0, 0)
	text:SetJustifyH("LEFT")
	text:SetJustifyV("TOP")
	text:SetSpacing(3)
	scroll:EnableMouseWheel(true)
	scroll:SetScript("OnMouseWheel", function(self, delta)
		local range = math.max(0, child:GetHeight() - self:GetHeight())
		local to = math.min(range, math.max(0, self:GetVerticalScroll() - delta * 40))
		self:SetVerticalScroll(to)
	end)

	local delete = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
	delete:SetSize(130, 22)
	delete:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -(L.pad + L.grip), L.pad)
	delete:SetText("Delete entry")
	-- Two clicks instead of a game popup: the game's StaticPopup tables are
	-- shared with Blizzard's own protected dialogs, and an addon touching them
	-- gets itself blocked ("action only available to the Blizzard UI").
	delete:SetScript("OnClick", function(self)
		local rec = state.selected[state.tab]
		if not rec then
			return
		end
		if self.armed == rec then
			self.armed = nil
			self:SetText("Delete entry")
			if ns.Store.Delete(state.tab, rec) then
				state.selected[state.tab] = nil
				UI.Refresh()
			end
			return
		end
		self.armed = rec
		self:SetText("Click to confirm")
		ns.After(4, function()
			if self.armed == rec then
				self.armed = nil
				self:SetText("Delete entry")
			end
		end)
	end)

	local hint = frame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	hint:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", L.pad, L.pad + 4)
	hint:SetText("/pvplog   Entries are kept forever, for every character on this account.")

	return { scroll = scroll, child = child, text = text, delete = delete }
end

--------------------------------------------------------------------------
-- The Options panel
--------------------------------------------------------------------------

local function Checkbox(parent, def, tint)
	local row = CreateFrame("Button", nil, parent)
	row:SetHeight(22)
	local box = row:CreateTexture(nil, "BORDER")
	box:SetSize(16, 16)
	box:SetPoint("LEFT", row, "LEFT", 0, 0)
	box:SetColorTexture(tint.border[1], tint.border[2], tint.border[3], 1)
	local inner = row:CreateTexture(nil, "ARTWORK")
	inner:SetPoint("TOPLEFT", box, "TOPLEFT", 1, -1)
	inner:SetPoint("BOTTOMRIGHT", box, "BOTTOMRIGHT", -1, 1)
	inner:SetColorTexture(0, 0, 0, 1)
	local check = row:CreateTexture(nil, "OVERLAY")
	check:SetSize(22, 22)
	check:SetPoint("CENTER", box, "CENTER", 0, 0)
	check:SetTexture("Interface\\Buttons\\UI-CheckBox-Check")
	local text = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	text:SetPoint("LEFT", box, "RIGHT", 8, 0)
	text:SetPoint("RIGHT", row, "RIGHT", 0, 0)
	text:SetJustifyH("LEFT")
	text:SetWordWrap(false)
	text:SetText(def.label .. (def.note and ("   " .. GREY .. def.note .. "|r") or ""))
	local hl = row:CreateTexture(nil, "HIGHLIGHT")
	hl:SetAllPoints()
	hl:SetColorTexture(1, 1, 1, 0.06)
	row:SetScript("OnClick", function()
		ns.Settings.Toggle(def.key)
	end)
	row.Update = function()
		check:SetShown(ns.Settings.Get(def.key) == true)
	end
	return row
end

local function Stepper(parent, def)
	local row = CreateFrame("Frame", nil, parent)
	row:SetHeight(22)
	local function Arrow(label, direction, x)
		local button = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
		button:SetSize(24, 20)
		button:SetPoint("LEFT", row, "LEFT", x, 0)
		button:SetText(label)
		button:SetScript("OnClick", function()
			ns.Settings.Step(def.key, direction)
		end)
		return button
	end
	local less = Arrow("-", -1, 0)
	local value = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	value:SetPoint("LEFT", less, "RIGHT", 0, 0)
	value:SetWidth(52)
	value:SetJustifyH("CENTER")
	local more = Arrow("+", 1, 24 + 52)
	local text = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	text:SetPoint("LEFT", more, "RIGHT", 10, 0)
	text:SetText(def.label)
	row.Update = function()
		local now = ns.Settings.Get(def.key)
		value:SetText(string.format("%d%%", math.floor(now * 100 + 0.5)))
		less:SetEnabled(now > def.min + def.step / 2)
		more:SetEnabled(now < def.max - def.step / 2)
	end
	return row
end

local function BuildOptions(frame, tint)
	local panel = CreateFrame("Frame", nil, frame)
	panel:SetPoint("TOPLEFT", frame, "TOPLEFT", 1, -(L.title + 1))
	panel:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -1, 1)
	panel:SetFrameLevel(frame:GetFrameLevel() + 10) -- over the lists and their rows
	panel:EnableMouse(true)
	panel:EnableMouseWheel(true)
	panel:SetScript("OnMouseWheel", function() end) -- keep the wheel off the list underneath
	local bg = panel:CreateTexture(nil, "BACKGROUND")
	bg:SetAllPoints()
	bg:SetColorTexture(BG_COLOR[1], BG_COLOR[2], BG_COLOR[3], 1)

	local controls = {}
	local y = -L.pad
	local section
	for _, def in ipairs(ns.Settings.List()) do
		if def.section ~= section then
			section = def.section
			y = y - (#controls > 0 and 8 or 0)
			local header = panel:CreateFontString(nil, "OVERLAY", "GameFontNormal")
			header:SetPoint("TOPLEFT", panel, "TOPLEFT", L.pad + 2, y)
			header:SetText(section)
			y = y - 22
		end
		local control = def.min and Stepper(panel, def) or Checkbox(panel, def, tint)
		control:SetPoint("TOPLEFT", panel, "TOPLEFT", L.pad + 10, y)
		control:SetPoint("RIGHT", panel, "RIGHT", -L.pad, 0)
		controls[#controls + 1] = control
		y = y - 24
	end

	local reset = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
	reset:SetSize(210, 22)
	reset:SetPoint("TOPLEFT", panel, "TOPLEFT", L.pad + 10, y - 6)
	reset:SetText("Reset position and size")
	reset:SetScript("OnClick", function()
		UI.ResetWindow()
	end)

	panel:Hide()
	return { frame = panel, controls = controls }
end

--------------------------------------------------------------------------
-- Size, place and look
--------------------------------------------------------------------------

local function Place(frame)
	local W = ns.Settings.WINDOW
	local size = ns.db.size
	frame:SetSize(size and size.w or W.width, size and size.h or W.height)
	frame:ClearAllPoints()
	local p = ns.db.point
	if p then
		frame:SetPoint(p.point, UIParent, p.relativePoint, p.x, p.y)
	else
		frame:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
	end
end

-- Rows for the list's height, and the detail text as wide as its pane.
local function Relayout()
	local frame, list, detail = window.frame, window.list, window.detail
	local listHeight = frame:GetHeight() - L.top - L.bottom
	state.rows = math.max(1, math.floor((listHeight - 8) / L.rowHeight) - 1)
	for r = #list.rows + 1, state.rows do
		list.rows[r] = NewRow(list.frame, r, window.tint)
		window.laidOut = nil -- the new rows need their columns placed
	end
	local width = math.max(60, frame:GetWidth() - L.listWidth - 2 * L.pad - 8 - 16)
	detail.child:SetWidth(width)
	detail.text:SetWidth(width)
end

local function SetEscape(on)
	for i = #UISpecialFrames, 1, -1 do
		if UISpecialFrames[i] == FRAME_NAME then
			if on then
				return
			end
			table.remove(UISpecialFrames, i)
		end
	end
	if on then
		tinsert(UISpecialFrames, FRAME_NAME)
	end
end

-- Everything the settings decide about the window.
local function ApplySettings()
	local frame = window.frame
	frame:SetScale(ns.Settings.Get("scale"))
	frame:SetBackdropColor(BG_COLOR[1], BG_COLOR[2], BG_COLOR[3], ns.Settings.Get("alpha"))
	window.grip:SetShown(not ns.Settings.Get("lock"))
	SetEscape(ns.Settings.Get("escape"))
	for _, control in ipairs(window.options.controls) do
		control.Update()
	end
end

local function BuildGrip(frame)
	local grip = CreateFrame("Button", nil, frame)
	grip:SetSize(L.grip, L.grip)
	grip:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -2, 2)
	grip:SetFrameLevel(frame:GetFrameLevel() + 20) -- over the Options panel too
	grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
	grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
	grip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
	grip:SetScript("OnMouseDown", function(_, button)
		if button == "LeftButton" and not ns.Settings.Get("lock") then
			frame.sizing = true
			frame:StartSizing("BOTTOMRIGHT")
		end
	end)
	local function Stop()
		if frame.sizing then
			frame.sizing = nil
			frame:StopMovingOrSizing()
			frame:SetUserPlaced(false)
			SavePosition(frame, true)
		end
	end
	grip:SetScript("OnMouseUp", Stop)
	grip:SetScript("OnHide", Stop)
	return grip
end

local function Build()
	local tint = Tint()
	local W = ns.Settings.WINDOW
	local frame = CreateFrame("Frame", FRAME_NAME, UIParent, "BackdropTemplate")
	frame:SetFrameStrata("HIGH")
	frame:SetMovable(true)
	frame:SetResizable(true)
	-- Older clients name the limits differently; this one may have either.
	if frame.SetResizeBounds then
		frame:SetResizeBounds(W.minWidth, W.minHeight, W.maxWidth, W.maxHeight)
	elseif frame.SetMinResize then
		frame:SetMinResize(W.minWidth, W.minHeight)
		frame:SetMaxResize(W.maxWidth, W.maxHeight)
	end
	frame:SetClampedToScreen(true)
	frame:EnableMouse(true)
	frame:SetBackdrop({ bgFile = WHITE, edgeFile = WHITE, edgeSize = 1 })
	frame:SetBackdropBorderColor(unpack(tint.border))
	frame:Hide()
	Place(frame)

	local optionsButton = BuildTitle(frame, tint)
	local tabs = BuildTabs(frame, tint)
	local search = BuildSearch(frame)
	local summary = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	summary:SetPoint("TOPLEFT", frame, "TOPLEFT", L.pad + 2, -(L.title + L.pad + 24 + 6))
	summary:SetJustifyH("LEFT")
	local list = BuildList(frame, tint)
	local detail = BuildDetail(frame, tint, list.frame)

	window = {
		frame = frame, tabs = tabs, search = search, summary = summary, list = list, detail = detail, tint = tint,
		optionsButton = optionsButton,
		options = BuildOptions(frame, tint),
		grip = BuildGrip(frame),
	}
	optionsButton.text:SetText("Options")
	Relayout()
	ApplySettings()
	frame:SetScript("OnSizeChanged", function()
		Relayout()
		UI.Refresh()
	end)
end

--------------------------------------------------------------------------
-- Drawing
--------------------------------------------------------------------------

local function LayoutColumns(columns)
	local list = window.list
	local x = 4
	for i = 1, MAX_COLUMNS do
		local col = columns[i]
		local header = list.headers[i]
		header:ClearAllPoints()
		if col then
			header:SetPoint("TOPLEFT", list.frame, "TOPLEFT", x + 4, -4)
			header:SetWidth(col[2] - 6)
			header:SetJustifyH(col[3])
			header:SetText(col[1])
			header:Show()
		else
			header:Hide()
		end
		for _, row in ipairs(list.rows) do
			local cell = row.cells[i]
			cell:ClearAllPoints()
			if col then
				cell:SetPoint("LEFT", row, "LEFT", x, 0)
				cell:SetWidth(col[2] - 6)
				cell:SetJustifyH(col[3])
				cell:Show()
			else
				cell:Hide()
			end
		end
		if col then
			x = x + col[2]
		end
	end
end

function UI.Refresh()
	if not window or not window.frame:IsShown() then
		return
	end
	local tab = TABS[state.tab]
	for key, button in pairs(window.tabs) do
		local on = key == state.tab
		local c = button.tint
		button:SetBackdropColor(c.title[1], c.title[2], c.title[3], on and 0.95 or 0.25)
		button:SetBackdropBorderColor(c.border[1], c.border[2], c.border[3], on and 1 or 0.4)
	end

	local shown = Collect()
	local maxOffset = math.max(0, #shown - state.rows)
	state.offset = math.min(math.max(0, state.offset), maxOffset)
	window.summary:SetText(Summary(shown))

	local selected = state.selected[state.tab]
	local columns = tab.columns
	if window.laidOut ~= state.tab then
		window.laidOut = state.tab
		LayoutColumns(columns)
	end
	for r, row in ipairs(window.list.rows) do
		local rec = r <= state.rows and shown[state.offset + r] or nil
		row.rec = rec
		if rec then
			for i, col in ipairs(columns) do
				row.cells[i]:SetText(col[4](rec) or "")
			end
			row.pick:SetShown(rec == selected)
			row:Show()
		else
			row:Hide()
		end
	end

	local bar = window.list.bar
	bar:SetMinMaxValues(0, maxOffset)
	bar:SetValue(state.offset)
	bar:SetShown(maxOffset > 0)

	local empty = window.list.empty
	if #shown == 0 then
		if state.search ~= "" then
			empty:SetText("Nothing matches the search.")
		elseif state.tab == "world" then
			empty:SetText("No open-world fights logged yet. "
				.. "Fight another player outside an instance, or duel one, and it appears here.")
		else
			empty:SetText("No battlegrounds logged yet. A match appears here when it ends.")
		end
		empty:Show()
	else
		empty:Hide()
	end

	-- The selected entry may be filtered out or deleted.
	local present = false
	for _, rec in ipairs(shown) do
		if rec == selected then
			present = true
			break
		end
	end
	local detail = window.detail
	if present then
		detail.text:SetText(state.tab == "world" and WorldDetail(selected) or BGDetail(selected))
		detail.delete:Enable()
	else
		detail.text:SetText(#shown > 0 and "|cff999999Click an entry to see it in full.|r" or "")
		detail.delete:Disable()
	end
	detail.child:SetHeight(math.max(10, detail.text:GetStringHeight() or 10))
	if detail.shownRec ~= (present and selected or nil) then
		detail.shownRec = present and selected or nil
		detail.scroll:SetVerticalScroll(0)
	end
end

function UI.Scroll(by)
	state.offset = state.offset + by
	UI.Refresh()
end

function UI.SetTab(key)
	if not TABS[key] then
		return
	end
	state.tab = key
	state.offset = 0
	UI.Refresh()
end

function UI.Show(tab)
	if not ns.db then
		return
	end
	ns.Trail("ui:show")
	if not window then
		ns.Trail("ui:build")
		Build()
	end
	if tab and TABS[tab] then
		state.tab = tab
		state.offset = 0
		UI.ShowOptions(false) -- asked for a list: show it
	end
	window.frame:Show()
	UI.Refresh()
end

function UI.IsShown()
	return window ~= nil and window.frame:IsShown() == true
end

function UI.Toggle()
	if window and window.frame:IsShown() then
		window.frame:Hide()
	else
		UI.Show()
	end
end

function UI.OptionsShown()
	return window ~= nil and window.options.frame:IsShown() == true
end

-- Shows the Options panel over the lists (opening the window if need be), or
-- puts the lists back.
function UI.ShowOptions(on)
	if on then
		UI.Show()
	end
	if not window then
		return
	end
	window.options.frame:SetShown(on == true)
	window.optionsButton.text:SetText(on and "Back to log" or "Options")
end

-- Back to the middle of the screen at the first size and scale, unlocked.
function UI.ResetWindow()
	if not ns.db then
		return
	end
	ns.db.point, ns.db.size = nil, nil
	if window then
		Place(window.frame)
	end
	ns.Settings.Set("scale", 1)
	ns.Settings.Set("lock", false)
end

ns.Store.OnChange(function()
	UI.Refresh()
end)

ns.Settings.OnChange(function()
	if window then
		ApplySettings()
	end
end)
