--[[
	InventoryDashboard/embed.luau — embed entry (used by PackHub's INV tab)
	Fetches the same modules as init.luau once and returns a mount function:
	  local mount = loadstring(game:HttpGet(BASE .. "InventoryDashboard/embed.luau"))()
	  local app = mount(hostFrame)   -- builds the dashboard inside hostFrame
	  app:Destroy()
]]

local BASE = "https://raw.githubusercontent.com/kendrickfesser-eng/PackSteal-AI-Engine/main/InventoryDashboard/"

local function httpGet(url)
	local ok, body = pcall(function() return game:HttpGet(url) end)
	if ok and type(body) == "string" and #body > 0 then return body end
	return nil
end

local cache = {}
local function loadModule(path)
	if cache[path] ~= nil then return cache[path] end
	local src = httpGet(BASE .. path .. ".luau")
	if not src then error("module missing: " .. path) end
	local chunk, err = loadstring(src, "InventoryDashboard/" .. path)
	if chunk == nil then error("compile error in " .. path .. ": " .. tostring(err)) end
	cache[path] = chunk
	return chunk
end

local ctx = {
	Players = game:GetService("Players"),
	CoreGui = game:GetService("CoreGui"),
}

ctx.Types = loadModule("Shared/Types")
ctx.Config = loadModule("Shared/Config")
ctx.Theme = loadModule("Shared/Theme")
ctx.Util = loadModule("Shared/Util")
ctx.ErrorManager = loadModule("Shared/ErrorManager")(ctx)

local ordered = {
	{ "Provider", "Data/Provider" },
	{ "Normalizer", "Data/Normalizer" },
	{ "Store", "State/Store" },
	{ "Income", "Logic/Income" },
	{ "Ranking", "Logic/Ranking" },
	{ "Duplicates", "Logic/Duplicates" },
	{ "SortSearch", "Logic/SortSearch" },
	{ "Mutations", "Logic/Mutations" },
	{ "Diff", "Logic/Diff" },
	{ "Cleaner", "UI/Cleaner" },
	{ "Components", "UI/Components" },
	{ "Layout", "UI/Layout" },
	{ "Notifications", "UI/Notifications" },
	{ "FilterSheet", "UI/FilterSheet" },
	{ "PageOverview", "Pages/Overview" },
	{ "PageUnits", "Pages/Units" },
	{ "PagePacks", "Pages/Packs" },
	{ "PageAnalytics", "Pages/Analytics" },
	{ "PageIndex", "Pages/IndexPage" },
	{ "PageDetails", "Pages/Details" },
	{ "PageSettings", "Pages/Settings" },
}

for _, pair in ipairs(ordered) do
	local ok, mod = pcall(loadModule, pair[2])
	if ok and mod then
		if type(mod) == "function" then
			local okInit, built = pcall(mod, ctx)
			if okInit and built then
				ctx[pair[1]] = built
			elseif ctx.ErrorManager then
				ctx.ErrorManager.report("embed", pair[1], built)
			end
		else
			ctx[pair[1]] = mod
		end
	elseif ctx.ErrorManager then
		ctx.ErrorManager.report("embed", "load " .. pair[2], mod)
	end
end

local App = loadModule("App")(ctx)

return function(host: Instance)
	local app = App.new({ Source = "auto", Embedded = true, Parent = host })
	local ok, err = xpcall(function()
		app:start()
		app:go("Units")
	end, debug.traceback)
	if not ok then
		warn("[InventoryDashboard] embed failed: " .. tostring(err))
	end
	return app
end
