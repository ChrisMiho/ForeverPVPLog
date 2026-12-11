describe("Util", function()
	local ns
	local STUBBED = { "CreateFrame", "issecretvalue" }
	local saved = {}

	before_each(function()
		for _, name in ipairs(STUBBED) do
			saved[name] = _G[name]
		end
		_G.CreateFrame = function()
			return { SetScript = function() end }
		end
		ns = LoadAddonFile("src/Util.lua")
	end)

	after_each(function()
		for _, name in ipairs(STUBBED) do
			_G[name] = saved[name]
		end
	end)

	it("folds every spelling of a player's name to one key", function()
		assert.equal("firstsurname", ns.Key("First Surname"))
		assert.equal("firstsurname", ns.Key("First-Surname"))
		assert.equal("firstsurname", ns.Key("FirstSurname"))
		assert.is_nil(ns.Key(""))
		assert.is_nil(ns.Key(nil))
	end)

	it("reads the arguments back out of a client format string", function()
		local a, b = ns.MatchFormat("Bob has defeated Al in a duel", "%s has defeated %s in a duel")
		assert.same({ "Bob", "Al" }, { a, b })
	end)

	it("returns positional arguments in argument order", function()
		local a, b = ns.MatchFormat("Al has fled from Bob in a duel", "%2$s has fled from %1$s in a duel")
		assert.same({ "Bob", "Al" }, { a, b })
	end)

	it("does not match a line of another format", function()
		assert.is_nil(ns.MatchFormat("Bob waves", "%s has defeated %s in a duel"))
	end)

	it("formats durations and large numbers", function()
		assert.equal("1:05", ns.Duration(65))
		assert.equal("1:01:01", ns.Duration(3661))
		assert.equal("-", ns.Duration(nil))
		assert.equal("999", ns.Short(999))
		assert.equal("1.5k", ns.Short(1500))
		assert.equal("2.0m", ns.Short(2000000))
	end)

	it("hands back the fallback for a secret value", function()
		local secret = {}
		_G.issecretvalue = function(v)
			return rawequal(v, secret)
		end
		ns = LoadAddonFile("src/Util.lua")
		assert.is_nil(ns.Plain(secret))
		assert.equal("safe", ns.Plain(secret, "safe"))
		assert.equal(5, ns.Plain(5))
		assert.is_true(ns.IsSecret(secret))
	end)
end)
