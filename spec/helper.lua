local ADDON_NAME = "ForeverPVPLog"

function _G.LoadAddonFile(path, ns)
	ns = ns or {}
	local chunk, err = loadfile(path)
	if not chunk then
		error(err, 2)
	end
	chunk(ADDON_NAME, ns)
	return ns
end
