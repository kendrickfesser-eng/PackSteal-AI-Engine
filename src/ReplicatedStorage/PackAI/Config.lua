--!strict
-- PackAI/Config.lua — ConfigurationManager
-- Owns all tunables and performs FEATURE DETECTION at runtime. Nothing is
-- assumed to exist: every remote path, tag and attribute this engine uses is
-- probed once here and recorded as available/unavailable. Modules must query
-- Config instead of hardcoding paths, so a game update that renames something
-- degrades to "feature unavailable" instead of a runtime error.

local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = {}

-- ============================================================
-- Tunables (safe defaults; override via Config.apply(overrides))
-- ============================================================
Config.TUNABLES = {
	DecisionInterval = 0.35,       -- seconds between AI brain ticks
	ObservationInterval = 0.15,    -- seconds between environment snapshots
	NavigationTick = 0.05,         -- seconds between navigation corrections
	StuckWindow = 2.5,             -- seconds with no displacement => stuck
	StuckAbortTime = 8.0,          -- seconds with no displacement => abort route
	WaypointReachRadius = 7,       -- studs; waypoint considered reached
	MaxRouteRecalcs = 12,          -- per journey before recovery is forced
	MaxAcquireAttempts = 3,        -- per pack per session
	MaxRecoveryAttempts = 4,       -- per failure before objective abandoned
	PursuitDangerDistance = 60,    -- studs; closer than this => threat
	PursuitPanicDistance = 25,     -- studs; closer than this => panic
	LearningEnabled = true,
	PersistLearning = false,       -- true only if writefile/readfile detected
	LearningSavePath = "PackAI_Memory.json",
	MaxMemoryEntries = 400,        -- prune oldest beyond this
	BlacklistSeconds = 20,         -- target unavailable window after hard fail
	ThreatPenaltyWeight = 0.55,    -- route scoring: enemy proximity weight
	ObstructionPenaltyPerBlocked = 120,
}

-- ============================================================
-- Runtime-detected capabilities (filled by probe())
-- ============================================================
Config.Capabilities = {
	Remotes = {},          -- name -> Remote instance (only verified ones)
	HasTags = false,       -- CollectionService usable
	HasStreamReq = false,  -- workspace:RequestStreamAroundAsync
	HasWriteFile = false,  -- executor writefile (Studio-safe detection)
	HasReadFile = false,
	HasHttp = false,
	HasMoveTo = false,
	AttributeCarrying = nil as string?, -- attribute name that reports carrying, if found
	StealingAttr = nil as string?,
	GraceAttr = nil as string?,
}

-- Candidate paths/attr names to PROBE. A hit is only recorded when the
-- instance genuinely exists; nothing is invented.
local REMOTE_CANDIDATES = {
	-- real game paths first, dev-harness paths second
	"Remotes.Packs.PlaceOwned", "Remotes.Packs.OpenOwned", "Remotes.Packs.Merge",
	"Remotes.Packs.CarryAction", "Remotes.Packs.Equip", "Remotes.Packs.EquipBest",
	"Remotes.Tools.EquipWeapon", "Remotes.Tools.RequestEquip",
	"Remotes.Christmas.DropGift", "Remotes.Christmas.OpenGift",
	"Remotes.FX.PackGrab", "Remotes.Christmas.Delivered",
	"Remotes.Economy.SellHeld", "Remotes.Rebirth.Request",
	"Remotes.FreeGift.Claim", "Remotes.Daily.Claim",
	-- dev harness (Studio test environment)
	"Remotes.PackAI.StealPack", "Remotes.PackAI.CarryState", "Remotes.PackAI.PlacePack",
	"Remotes.PackAI.Slots", "Remotes.PackAI.Pursuit", "Remotes.PackAI.SafeZone",
}

local CARRYING_ATTR_CANDIDATES = { "Stealing", "Carrying", "CarryingPack", "HoldingPack" }
local GRACE_ATTR_CANDIDATES = { "MovementGraceUntil" }

local function resolvePath(root: Instance?, path: string): Instance?
	if not root then return nil end
	local cur = root
	for seg in string.gmatch(path, "[^%.]+") do
		if not cur then return nil end
		cur = cur:FindFirstChild(seg)
	end
	return cur
end

function Config.apply(overrides: {[string]: any})
	for k, v in pairs(overrides) do
		if Config.TUNABLES[k] ~= nil then
			Config.TUNABLES[k] = v
		end
	end
end

-- Probes environment once at startup. Idempotent.
local probed = false
function Config.probe()
	if probed then return Config.Capabilities end
	probed = true

	local CS = game:GetService("CollectionService")
	local ok = pcall(function() return CS:GetTagged("__probe__") end)
	Config.Capabilities.HasTags = ok

	ok = pcall(function() return workspace.RequestStreamAroundAsync end)
	Config.Capabilities.HasStreamReq = ok

	ok = pcall(function() return (writefile :: any) end)
	Config.Capabilities.HasWriteFile = ok and (type(writefile) == "function")
	ok = pcall(function() return (readfile :: any) end)
	Config.Capabilities.HasReadFile = ok and (type(readfile) == "function")
	-- (game:HttpGet is added by executors: probe the member value directly —
	-- a method reference `obj:Method` without a call is not valid Lua)
	local okHttp, httpGetFn = pcall(function() return (game :: any).HttpGet end)
	Config.Capabilities.HasHttp = okHttp and type(httpGetFn) == "function"

	-- Remotes: probe every candidate, keep only verified instances
	local caps = Config.Capabilities
	for _, path in ipairs(REMOTE_CANDIDATES) do
		local inst = resolvePath(ReplicatedStorage, path)
		if inst and (inst:IsA("RemoteEvent") or inst:IsA("RemoteFunction")) then
			caps.Remotes[path] = inst
		end
	end

	-- Carrying attribute detection: check local player attributes once, and
	-- re-check lazily via CarryingController (attrs may appear on first steal).
	local LP = game:GetService("Players").LocalPlayer
	if LP then
		for _, name in ipairs(CARRYING_ATTR_CANDIDATES) do
			if LP:GetAttribute(name) ~= nil then
				caps.StealingAttr = name
				break
			end
		end
		for _, name in ipairs(GRACE_ATTR_CANDIDATES) do
			if LP:GetAttribute(name) ~= nil then
				caps.GraceAttr = name
				break
			end
		end
	end

	local hm = LP and LP.Character and LP.Character:FindFirstChildOfClass("Humanoid")
	Config.Capabilities.HasMoveTo = hm ~= nil and hm.MoveTo ~= nil

	return Config.Capabilities
end

function Config.remote(path: string): Instance?
	return Config.Capabilities.Remotes[path]
end

function Config.isServer(): boolean
	return RunService:IsServer()
end

function Config.log(label: string, detail: string?)
	return ("[PackAI:%s] %s"):format(label, detail or "")
end

Config.probe()
return Config
