std = "lua51"
max_line_length = 120
codes = true

exclude_files = {
	"Libs/",
	".release/",
	".lua/",      -- Lua installed by CI (leafo/gh-actions-lua)
	".luarocks/", -- LuaRocks installed by CI (leafo/gh-actions-luarocks)
	".luacheckrc",
	".claude/worktrees/", -- agent worktrees (whole checkouts; linted in their own tree)
	".superpowers/", -- local tooling state
}

-- Globals this addon creates
globals = {
	"SlashCmdList",
	"SLASH_FOREVERPVPLOG1",
	"SLASH_FOREVERPVPLOG2",
	"ForeverPVPLog_OnAddonCompartmentClick",
	"ForeverPVPLogDB",
}

-- WoW API this addon reads. Add each new API here as it is used,
-- so a typo in an API name fails lint instead of failing in game.
read_globals = {
	"C_AddOns",
	"C_DamageMeter",
	"C_DeathRecap",
	"C_Map",
	"C_PvP",
	"C_RestrictedActions",
	"C_Timer",
	"COMBATLOG_HONORGAIN",
	"COMBATLOG_HONORGAIN_NO_RANK",
	"CreateFrame",
	"DUEL_COUNTDOWN",
	"DUEL_WINNER_KNOCKOUT",
	"DUEL_WINNER_RETREAT",
	"Enum",
	"GetBattlefieldScore",
	"GetBattlefieldWinner",
	"GetGuildInfo",
	"GetInstanceInfo",
	"GetNormalizedRealmName",
	"GetNumBattlefieldScores",
	"GetNumGroupMembers",
	"GetRealZoneText",
	"GetRealmName",
	"GetServerTime",
	"GetSubZoneText",
	"GetTime",
	"GetZoneText",
	"InCombatLockdown",
	"IsInInstance",
	"IsInRaid",
	"LOCALIZED_CLASS_NAMES_MALE",
	"RAID_CLASS_COLORS",
	"RequestBattlefieldScoreData",
	"UIParent",
	"UISpecialFrames",
	"UNKNOWN",
	"UNKNOWNOBJECT",
	"UnitAffectingCombat",
	"UnitCanAttack",
	"UnitClass",
	"UnitExists",
	"UnitFactionGroup",
	"UnitGUID",
	"UnitIsDeadOrGhost",
	"UnitIsFeignDeath",
	"UnitIsPlayer",
	"UnitIsUnit",
	"UnitLevel",
	"UnitName",
	"UnitRace",
	"date",
	"debugstack",
	"issecretvalue",
	"time",
	"tinsert",
	"wipe",
}

files["spec/"] = {
	std = "+busted",
	read_globals = { "LoadAddonFile" },
}

files["spec/helper.lua"] = {
	globals = { "LoadAddonFile" },
}
