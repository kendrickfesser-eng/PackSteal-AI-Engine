--[[
	InventoryDashboard/init.luau — executor entry point
	Run: loadstring(game:HttpGet("https://raw.githubusercontent.com/kendrickfesser-eng/PackSteal-AI-Engine/main/InventoryDashboard/init.luau"))()
	Console: _G.InventoryDashboard / getgenv().InventoryDashboard
	  .open() .hide() .toggle() .setSource("gameui"|"mock") .destroy()
	The modules live next to this file in the repo and are fetched once, then cached.
]]

local BASE = "https://raw.githubusercontent.com/kendrickfesser-eng/PackSteal-AI-Engine/main/InventoryDashboard/"
local GENV = _G
do
	if typeof(getgenv) == "function" then
		local ok, shared = pcall(getgenv)
		if ok and type(shared) == "table" then GENV = shared end
	end
end

local existing = GENV.InventoryDashboard
if type(existing) == "table" and type(existing.destroy) == "function" then
	pcall(existing.destroy)
end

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
				ctx.ErrorManager.report("init", pair[1], built)
			end
		else
			ctx[pair[1]] = mod
		end
	elseif ctx.ErrorManager then
		ctx.ErrorManager.report("init", "load " .. pair[2], mod)
	end
end

local AppInit = loadModule("App")
local App = AppInit(ctx)
local app = App.new({ Source = "auto" })

local ok, err = xpcall(function()
	app:start()
end, debug.traceback)
if not ok then
	warn("[InventoryDashboard] start failed: " .. tostring(err))
end

GENV.InventoryDashboard = {
	app = app,
	open = function() app:setVisible(true) end,
	hide = function() app:setVisible(false) end,
	toggle = function()
		if app.Window then app:setVisible(not (app.Window.Visible == true)) end
	end,
	go = function(pageId) app:go(pageId) end,
	setSource = function(kind) app:setSource(kind) end,
	destroy = function()
		pcall(function() app:Destroy() end)
		if GENV.InventoryDashboard then GENV.InventoryDashboard = nil end
	end,
}
