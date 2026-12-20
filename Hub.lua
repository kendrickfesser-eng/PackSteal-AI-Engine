--[[
    ANIME PACK HUB — one-file loader (engine + PRESETS hub UI)
    ============================================================
    Execute with:
      loadstring(game:HttpGet("https://raw.githubusercontent.com/kendrickfesser-eng/PackSteal-AI-Engine/main/Hub.lua"))()

    Delta/executor compatible: this loader is plain Lua (no type
    annotations), and it strips Luau annotations from the downloaded modules
    with tools/LuauStrip.lua before loadstring — verified by CI on every push.

    • Downloads the PackAI engine modules straight from GitHub raw.
    • Opens a Rayfield control window — the AI only acts when you press a
      command (Steal Best/Selected Pack, Return Home, Deliver at Base, ...).
    • RightControl toggles the window.
    • Console: _G.PackAI.AI:status() / :stop() / :resetLearning()
]]

print("[PackHub] Loader booting...")

if not game:IsLoaded() then game.Loaded:Wait() end
task.wait(0.25)

-- ============================================================
-- 0. HTTP (multiple executor fallbacks)
-- ============================================================
local function httpGet(url)
	if type(request) == "function" then
		local ok, res = pcall(request, { Url = url, Method = "GET" })
		if ok and type(res) == "table" and res.Body and #res.Body > 50 then return res.Body end
	end
	if syn and syn.request then
		local ok, res = pcall(syn.request, { Url = url, Method = "GET" })
		if ok and type(res) == "table" and res.Body and #res.Body > 50 then return res.Body end
	end
	if http and http.request then
		local ok, res = pcall(http.request, { Url = url, Method = "GET" })
		if ok and type(res) == "table" and res.Body and #res.Body > 50 then return res.Body end
	end
	if game and game.HttpGet then
		local ok, body = pcall(function() return game:HttpGet(url, true) end)
		if ok and type(body) == "string" and #body > 50 then return body end
	end
	return nil
end

local ROOT = "https://raw.githubusercontent.com/kendrickfesser-eng/PackSteal-AI-Engine/main/"
local BASE = ROOT .. "src/ReplicatedStorage/PackAI/"

-- ============================================================
-- 1. Luau annotation stripper (plain Lua, CI-tested)
-- ============================================================
local strip
do
	local src = httpGet(ROOT .. "tools/LuauStrip.lua")
	if not src then
		warn("[PackHub] could not download LuauStrip.lua — aborting (modules use Luau annotations)")
		return
	end
	local fn, err = loadstring(src, "LuauStrip")
	if not fn then
		warn("[PackHub] LuauStrip failed to compile: " .. tostring(err))
		return
	end
	local ok, res = pcall(fn)
	if not ok or type(res) ~= "table" or type(res.strip) ~= "function" then
		warn("[PackHub] LuauStrip failed to run: " .. tostring(res))
		return
	end
	strip = res.strip
end

-- ============================================================
-- 2. Module system: fetch, strip, rewrite requires, loadstring
-- ============================================================
local loaded = {}

_G.PACKAI_REQUIRE = function(name)
	local m = loaded[name]
	if not m then error("[PackHub] module not loaded yet: " .. tostring(name), 2) end
	return m
end

-- Load order = dependency order (every module only requires earlier ones)
local LOAD_ORDER = {
	"Config",                -- feature detection / tunables (no deps)
	"LearningMemory",        -- Config
	"PursuitMonitor",        -- Config
	"TraversalAnalyzer",     -- Config, LearningMemory
	"BaseFinder",            -- Config (lazy: Mover)
	"Mover",                 -- Config, TraversalAnalyzer, LearningMemory
	"PackDetector",          -- Config, LearningMemory, BaseFinder
	"DeepScan",              -- Config, PackDetector
	"VulnScan",              -- Config
	"PerformanceEvaluator",  -- LearningMemory
	"ObservationEngine",     -- Config, PackDetector, PursuitMonitor, BaseFinder
	"RoutePlanner",          -- Config, TraversalAnalyzer, PursuitMonitor, LearningMemory
	"NavigationController",  -- Config, TraversalAnalyzer, RoutePlanner, LearningMemory, Mover
	"CarryingController",    -- Config, ObservationEngine, LearningMemory
	"AcquisitionController", -- Config, PackDetector, CarryingController, LearningMemory, Mover
	"DeliveryController",    -- Config, CarryingController, LearningMemory, Mover, BaseFinder
	"RecoveryManager",       -- Config, ObservationEngine, CarryingController, NavigationController, LearningMemory
	"DecisionEngine",        -- Config, PackDetector, LearningMemory, PursuitMonitor
	"AIController",          -- everything above
	"HubUI",                 -- no PackAI deps
}

local function loadOne(name)
	local src = httpGet(BASE .. name .. ".lua")
	if not src then
		warn("[PackHub] could not download module: " .. name)
		return false
	end
	local okStrip, stripped = pcall(strip, src)
	if not okStrip or type(stripped) ~= "string" then
		warn("[PackHub] stripper failed on module " .. name .. ": " .. tostring(stripped))
		return false
	end
	stripped = stripped:gsub('require%(script%.Parent:WaitForChild%("([%w]+)"%)%)', '_G.PACKAI_REQUIRE("%1")')
	local fn, err = loadstring(stripped, name)
	if not fn then
		warn("[PackHub] syntax error in module " .. name .. ": " .. tostring(err))
		return false
	end
	local ok, res = pcall(fn)
	if not ok then
		warn("[PackHub] runtime error loading module " .. name .. ": " .. tostring(res))
		return false
	end
	loaded[name] = res
	print("[PackHub] loaded " .. name)
	return true
end

for _, name in ipairs(LOAD_ORDER) do
	if not loadOne(name) then
		warn("[PackHub] aborting — dependency " .. name .. " failed to load")
		return
	end
end

local Loaded = loaded
local PackAI = {
	AI = Loaded.AIController,
	HubUI = Loaded.HubUI,
	Config = Loaded.Config,
	PackDetector = Loaded.PackDetector,
	Observation = Loaded.ObservationEngine,
	Decision = Loaded.DecisionEngine,
	Navigation = Loaded.NavigationController,
	RoutePlanner = Loaded.RoutePlanner,
	Traversal = Loaded.TraversalAnalyzer,
	Pursuit = Loaded.PursuitMonitor,
	Carrying = Loaded.CarryingController,
	Acquisition = Loaded.AcquisitionController,
	Delivery = Loaded.DeliveryController,
	Recovery = Loaded.RecoveryManager,
	LearningMemory = Loaded.LearningMemory,
	Performance = Loaded.PerformanceEvaluator,
	BaseFinder = Loaded.BaseFinder,
	Mover = Loaded.Mover,
	DeepScan = Loaded.DeepScan,
	VulnScan = Loaded.VulnScan,
}
_G.PackAI = PackAI

-- ============================================================
-- 3. Start engine + hub UI
-- ============================================================
PackAI.Config.probe()

-- The AI stays idle: every action runs from a button in the Rayfield window
-- (Steal / Return & Deliver / Learning / Diagnostics tabs).
PackAI.HubUI.show()

-- RightControl toggles the hub window
local UIS = game:GetService("UserInputService")
UIS.InputBegan:Connect(function(input, processed)
	if processed then return end
	if input.KeyCode == Enum.KeyCode.RightControl then
		PackAI.HubUI.toggle()
	end
end)

-- Lightweight status print every 15s
task.spawn(function()
	while true do
		task.wait(15)
		if PackAI.AI.enabled then
			print("[PackHub] " .. PackAI.AI.status())
		end
	end
end)

print("[PackHub] ready — engine " .. PackAI.AI.state .. " | hub window shown (RightControl to toggle)")
print("[PackHub] console: _G.PackAI.AI:status() / :stop() / :resetLearning()")
