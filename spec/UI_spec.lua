-- The window against a stand-in for the game's frames: enough to open it,
-- resize it and use the Options panel, which catches code that would error in
-- game. How it looks can only be judged in the game.

local function Noop() end

local methods = {}
function methods:SetSize(w, h)
	self.width, self.height = w, h
	if self.scripts.OnSizeChanged then
		self.scripts.OnSizeChanged(self, w, h)
	end
end
function methods:SetWidth(w)
	self.width = w
end
function methods:SetHeight(h)
	self.height = h
end
function methods:GetWidth()
	return self.width
end
function methods:GetHeight()
	return self.height
end
function methods:Show()
	self.shown = true
end
function methods:Hide()
	self.shown = false
end
function methods:SetShown(on)
	self.shown = on and true or false
end
function methods:IsShown()
	return self.shown
end
function methods:SetScript(name, fn)
	self.scripts[name] = fn
end
function methods:SetScale(scale)
	self.scale = scale
end
function methods:SetText(text)
	self.text = text
end
function methods:GetText()
	return self.text
end
function methods:SetBackdropColor(_, _, _, a)
	self.alpha = a
end
function methods:ClearAllPoints()
	self.point = nil
end
function methods:SetPoint(point, _, relativePoint, x, y)
	self.point = self.point or { point, relativePoint, x, y }
end
function methods:GetPoint()
	local p = self.point
	if p then
		return p[1], nil, p[2], p[3], p[4]
	end
end
function methods.GetFrameLevel()
	return 1
end
function methods.GetStringHeight()
	return 12
end
function methods.GetVerticalScroll()
	return 0
end

local function Widget(all, kind)
	local w = { kind = kind, shown = true, width = 0, height = 0, scripts = {} }
	local function Child()
		return Widget(all, "Region")
	end
	w.CreateTexture, w.CreateFontString = Child, Child
	all[#all + 1] = w
	return setmetatable(w, {
		__index = function(_, key)
			-- Methods are capitalised; anything else is a plain field the
			-- addon has not set.
			if type(key) == "string" and key:find("^%u") then
				return methods[key] or Noop
			end
		end,
	})
end

describe("UI", function()
	local ns, all, frame
	local STUBBED = {
		"CreateFrame", "UIParent", "UISpecialFrames", "UnitFactionGroup", "tinsert", "date", "GetTime", "C_Timer",
	}
	local saved = {}

	local function RowsShowing()
		local n = 0
		for _, w in ipairs(all) do
			if w.cells and w.shown and w.rec then
				n = n + 1
			end
		end
		return n
	end

	local function EscapeCloses()
		for _, name in ipairs(_G.UISpecialFrames) do
			if name == "ForeverPVPLogFrame" then
				return true
			end
		end
		return false
	end

	before_each(function()
		for _, name in ipairs(STUBBED) do
			saved[name] = _G[name]
		end
		all = {}
		frame = nil
		_G.CreateFrame = function(kind, name)
			local w = Widget(all, kind)
			if name == "ForeverPVPLogFrame" then
				frame = w
			end
			return w
		end
		_G.UIParent = {}
		_G.UISpecialFrames = {}
		_G.UnitFactionGroup = function()
			return "Horde"
		end
		_G.tinsert = table.insert
		_G.date = os.date
		_G.GetTime = os.clock
		_G.C_Timer = { After = Noop }
		ns = LoadAddonFile("src/Util.lua")
		for _, file in ipairs({ "Log", "Store", "Settings", "UI" }) do
			LoadAddonFile("src/" .. file .. ".lua", ns)
		end
		ns.db = ns.Store.Load(nil)
		for i = 1, 40 do
			ns.db.world[i] = { t = 1700000000 + i, kind = "world", result = "win", foes = { { n = "Foe " .. i } } }
		end
	end)

	after_each(function()
		for _, name in ipairs(STUBBED) do
			_G[name] = saved[name]
		end
	end)

	it("opens at the first size with a row for each line that fits", function()
		ns.UI.Show()
		assert.is_true(ns.UI.IsShown())
		assert.equal(900, frame.width)
		assert.equal(520, frame.height)
		assert.equal(19, RowsShowing())
		assert.is_true(EscapeCloses())
	end)

	it("shows more rows when made taller and fewer when made shorter", function()
		ns.UI.Show()
		frame:SetSize(900, 700)
		assert.equal(28, RowsShowing())
		frame:SetSize(900, 340)
		assert.equal(10, RowsShowing())
	end)

	it("opens at the size and place that were saved", function()
		ns.db.size = { w = 1000, h = 600 }
		ns.db.point = { point = "TOPLEFT", relativePoint = "TOPLEFT", x = 30, y = -40 }
		ns.UI.Show()
		assert.equal(1000, frame.width)
		assert.equal(600, frame.height)
		assert.same({ "TOPLEFT", "TOPLEFT", 30, -40 }, frame.point)
	end)

	it("applies a changed setting to the open window", function()
		ns.UI.Show()
		assert.equal(1, frame.scale)
		ns.Settings.Set("scale", 1.2)
		assert.near(1.2, frame.scale, 1e-9)
		ns.Settings.Set("alpha", 0.5)
		assert.near(0.5, frame.alpha, 1e-9)
		ns.Settings.Set("escape", false)
		assert.is_false(EscapeCloses())
		ns.Settings.Set("escape", true)
		assert.is_true(EscapeCloses())
		assert.equal(1, #_G.UISpecialFrames)
	end)

	it("opens the Options panel, and a list command puts the list back", function()
		ns.UI.ShowOptions(true)
		assert.is_true(ns.UI.IsShown())
		assert.is_true(ns.UI.OptionsShown())
		ns.UI.Show("bg")
		assert.is_false(ns.UI.OptionsShown())
	end)

	it("resets the window to the middle, first size, unlocked", function()
		ns.db.size = { w = 1000, h = 600 }
		ns.db.point = { point = "TOPLEFT", relativePoint = "TOPLEFT", x = 30, y = -40 }
		ns.UI.Show()
		ns.Settings.Set("scale", 1.3)
		ns.Settings.Set("lock", true)
		ns.UI.ResetWindow()
		assert.is_nil(ns.db.size)
		assert.is_nil(ns.db.point)
		assert.equal(900, frame.width)
		assert.equal("CENTER", frame.point[1])
		assert.equal(1, frame.scale)
		assert.is_false(ns.Settings.Get("lock"))
	end)

	it("resets a window that was never opened", function()
		ns.db.size = { w = 1000, h = 600 }
		ns.UI.ResetWindow()
		assert.is_nil(ns.db.size)
	end)
end)
