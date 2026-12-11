describe("Settings", function()
	local ns, Settings
	local changes

	before_each(function()
		changes = {}
		ns = {
			Print = function() end,
			Protect = function(fn, ...)
				fn(...)
			end,
		}
		LoadAddonFile("src/Settings.lua", ns)
		Settings = ns.Settings
		ns.db = {}
		Settings.Load(ns.db)
		Settings.OnChange(function(key, value)
			changes[#changes + 1] = { key, value }
		end)
	end)

	it("gives a fresh install every default", function()
		for _, def in ipairs(Settings.List()) do
			assert.equal(def.default, Settings.Get(def.key), def.key)
		end
		assert.is_nil(ns.db.size)
	end)

	it("carries the old single announce switch over to both chat lines", function()
		local db = { announce = false }
		Settings.Load(db)
		assert.is_false(db.settings.announceWorld)
		assert.is_false(db.settings.announceBG)
		assert.is_nil(db.announce)
		assert.is_true(db.settings.login)
	end)

	it("keeps what was saved and repairs what is not a legal value", function()
		local db = { settings = { login = false, lock = "yes", scale = 99, alpha = "dark", later = 7 } }
		Settings.Load(db)
		assert.is_false(db.settings.login)
		assert.is_false(db.settings.lock)
		assert.equal(1.5, db.settings.scale)
		assert.near(0.95, db.settings.alpha, 1e-9)
		assert.equal(7, db.settings.later) -- a newer version's setting is left alone
	end)

	it("sets, toggles and tells listeners", function()
		assert.is_true(Settings.Toggle("lock"))
		assert.is_true(ns.db.settings.lock)
		assert.is_false(Settings.Set("lock", false))
		assert.same({ { "lock", true }, { "lock", false } }, changes)
	end)

	it("refuses a value of the wrong kind and an unknown setting", function()
		assert.is_true(Settings.Set("login", "off"))
		assert.is_true(ns.db.settings.login)
		assert.is_nil(Settings.Set("nonsense", true))
		assert.is_nil(Settings.Get("nonsense"))
		assert.same({}, changes)
	end)

	it("steps a number setting and stops at its limits", function()
		assert.near(1.05, Settings.Step("scale", 1), 1e-9)
		for _ = 1, 40 do
			Settings.Step("scale", 1)
		end
		assert.near(1.5, Settings.Get("scale"), 1e-9)
		for _ = 1, 40 do
			Settings.Step("scale", -1)
		end
		assert.near(0.6, Settings.Get("scale"), 1e-9)
		assert.is_nil(Settings.Step("lock", 1))
	end)

	it("turns debug mode on with a log and off without one", function()
		assert.is_false(Settings.Get("debug"))
		assert.is_true(Settings.Toggle("debug"))
		assert.is_true(ns.db.debug)
		assert.same({}, ns.db.log)
		ns.db.log[1] = "a line"
		assert.is_false(Settings.Toggle("debug"))
		assert.is_nil(ns.db.debug)
		assert.is_nil(ns.db.log)
		assert.is_nil(ns.db.settings.debug)
	end)

	it("keeps a saved window size inside the limits", function()
		local W = Settings.WINDOW
		assert.same({ w = 1000, h = 600 }, Settings.Size({ w = 1000.2, h = 599.6 }))
		assert.same({ w = W.minWidth, h = W.minHeight }, Settings.Size({ w = 10, h = 10 }))
		assert.same({ w = W.maxWidth, h = W.maxHeight }, Settings.Size({ w = 1e9, h = 1e9 }))
		assert.is_nil(Settings.Size({ w = "wide", h = 5 }))
		assert.is_nil(Settings.Size(nil))
		local db = { size = { w = 5, h = "x" } }
		Settings.Load(db)
		assert.is_nil(db.size)
	end)

	it("answers with defaults before the saved file has loaded", function()
		ns.db = nil
		assert.is_true(Settings.Get("login"))
		assert.is_false(Settings.Get("debug"))
		assert.is_nil(Settings.Set("login", false))
	end)
end)
