--!strict
-- PackAI/TraversalAnalyzer.lua — discovers & rates legitimate movement options
-- Feature-detects what the CURRENT game version actually provides: walk speed
-- limits, jump power, sprint abilities, tools that confer movement, body
-- movers, and any game-defined teleport/return mechanic (e.g. a "Return to
-- Base" remote). Anything not verified present is reported as unavailable
-- rather than invented. Also probes obstacle passability with raycasts.

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(script.Parent:WaitForChild("Config"))
local LearningMemory = require(script.Parent:WaitForChild("LearningMemory"))

local LP = Players.LocalPlayer
local Traversal = {}

Traversal.Methods = {} -- name -> { available=bool, score=number, describe=string }

local function aliveHumanoid(): (Humanoid?, BasePart?)
	local char = LP and LP.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	local hrp = char and (char:FindFirstChild("HumanoidRootPart") :: BasePart?)
	return hum, hrp
end

-- ============================================================
-- Detection
-- ============================================================
local function detectWalkSpeed()
	local hum = aliveHumanoid()
	local maxSpeed = 16
	local ok, cfg = pcall(function()
		local sc = ReplicatedStorage:FindFirstChild("Shared")
		local cc = sc and sc:FindFirstChild("Configs")
		local speedCfg = cc and cc:FindFirstChild("SpeedConfig")
		return speedCfg and require(speedCfg) or nil
	end)
	if ok and type(cfg) == "table" and tonumber(cfg.MaximumWalkSpeed) then
		maxSpeed = cfg.MaximumWalkSpeed
		Traversal.Methods["walk"] = { available = true, score = 1, describe = ("WalkTo maxSpeed=%d"):format(maxSpeed) }
		return maxSpeed
	end
	if hum then
		maxSpeed = hum.WalkSpeed
	end
	Traversal.Methods["walk"] = { available = true, score = 1, describe = ("WalkTo speed=%d"):format(maxSpeed) }
	return maxSpeed
end

local function detectJump()
	local hum = aliveHumanoid()
	local ok = hum ~= nil and hum.JumpPower ~= nil
	Traversal.Methods["jump"] = { available = ok, score = ok and 0.6 or 0, describe = "Humanoid jump (shortcuts/elevation)" }
	return ok
end

local function detectSprintAbility()
	-- Detect an actual ability: attribute/tool/config that grants higher speed.
	local hum, _ = aliveHumanoid()
	local hasSprint = false
	local desc = "none"
	if hum and hum:GetAttribute("Sprint") ~= nil then hasSprint = true ; desc = "Humanoid:Sprint attribute" end
	if LP and LP.Character then
		for _, tool in ipairs(LP.Character:GetChildren()) do
			if tool:IsA("Tool") and (tool.Name:lower():find("sprint", 1, true) or tool.Name:lower():find("run", 1, true)) then
				hasSprint = true ; desc = "sprint tool equipped"
			end
		end
	end
	Traversal.Methods["sprint"] = { available = hasSprint, score = hasSprint and 0.8 or 0, describe = desc }
	return hasSprint
end

local function detectTeleportRemote()
	-- A real, game-defined "return home" mechanic. Only accepted when the
	-- remote genuinely exists AND its name indicates return/teleport home.
	for path, remote in pairs(Config.Capabilities.Remotes) do
		local lower = path:lower()
		if (lower:find("return", 1, true) or lower:find("teleport", 1, true) or lower:find("hometp", 1, true))
			and not lower:find("packai", 1, true) then
			Traversal.Methods["teleport"] = { available = true, score = 0.9, describe = ("remote %s"):format(path), remote = remote }
			return true
		end
	end
	Traversal.Methods["teleport"] = { available = false, score = 0, describe = "no verified return remote" }
	return false
end

local function detectMovementConfig()
	-- does the game expose a MovementAbilities / Abilities config with
	-- dash/grapple-style traversal? Verified by table inspection, not guessing.
	local ok, res = pcall(function()
		local shared = ReplicatedStorage:FindFirstChild("Shared")
		local cfgs = shared and shared:FindFirstChild("Configs")
		if not cfgs then return nil end
		for _, name in ipairs({ "MovementConfig", "AbilitiesConfig", "MovementAbilities" }) do
			local mod = cfgs:FindFirstChild(name)
			if mod then
				local cfg = require(mod)
				if type(cfg) == "table" then return { name = name, cfg = cfg } end
			end
		end
		return nil
	end)
	if ok and res then
		Traversal.MovementConfig = res
		Traversal.Methods["configAbility"] = { available = true, score = 0.7, describe = ("config %s"):format(res.name) }
	else
		Traversal.Methods["configAbility"] = { available = false, score = 0, describe = "no movement-ability config found" }
	end
end

-- Probe everything once; re-run after respawn (character-dependent checks).
function Traversal.analyze()
	Traversal.MaxWalkSpeed = detectWalkSpeed()
	detectJump()
	detectSprintAbility()
	detectTeleportRemote()
	detectMovementConfig()
	return Traversal.Methods
end

-- ============================================================
-- Obstacle analysis for RoutePlanner
-- ============================================================
local rayParams = RaycastParams.new()
rayParams.FilterType = Enum.RaycastFilterType.Exclude

-- classifyObstacle(part) -> "low" (jumpable), "steep" (must route around), "none"
function Traversal.classifyObstacle(part: BasePart): string
	local hum = aliveHumanoid()
	local jumpHeight = hum and (hum.JumpPower * hum.JumpPower / (2 * 196.2)) or 5 -- physics estimate
	local topY = part.Position.Y + part.Size.Y / 2
	local footY = hum and hum.RootPart and hum.RootPart.Position.Y or part.Position.Y
	if topY - footY <= math.max(5, jumpHeight) then return "low" end
	return "steep"
end

-- segmentBlocked(from, to): fraction of the straight segment obstructed by
-- terrain/parts that are NOT pack/base/plot objects (those get excluded).
function Traversal.segmentBlocked(from: Vector3, to: Vector3): number
	local hum, hrp = aliveHumanoid()
	rayParams.FilterDescendantsInstances = { LP and LP.Character }
	local dir = to - from
	local len = dir.Magnitude
	if len < 1 then return 0 end
	local blockedCount = 0
	local probes = math.clamp(math.floor(len / 20) + 1, 1, 6)
	for i = 1, probes do
		local t = i / (probes + 1)
		local origin = from:Lerp(to, t) + Vector3.new(0, 3, 0)
		local result = Workspace:Raycast(origin, Vector3.new(0, -30, 0), rayParams)
		-- ground check only marks obstruction when ground is missing (void/path gap)
		if not result then blockedCount += 1 end
	end
	-- lateral wall check at midpoint
	local mid = from:Lerp(to, 0.5) + Vector3.new(0, 3, 0)
	local wall = Workspace:Raycast(mid, dir.Unit * 10, rayParams)
	local wallBlocked = wall and wall.Instance.CanCollide and Traversal.classifyObstacle(wall.Instance) == "steep"
	return (blockedCount / probes) + (wallBlocked and 0.5 or 0)
end

-- Invoke a verified teleport-style mechanic; returns success only when the
-- game confirms (we verify by displacement check afterwards in Navigation).
function Traversal.tryTeleport(target: Vector3): boolean
	local method = Traversal.Methods["teleport"]
	if not method or not method.available or not method.remote then return false end
	local remote = method.remote
	local start = select(2, aliveHumanoid()) and select(2, aliveHumanoid()).Position
	local t0 = os.clock()
	local ok = pcall(function()
		if remote:IsA("RemoteEvent") then remote:FireServer(target)
		elseif remote:IsA("RemoteFunction") then remote:InvokeServer(target) end
	end)
	if not ok then return false end
	-- verify: position should change toward target within 2s
	local deadline = os.clock() + 2
	while os.clock() < deadline do
		local _, hrp = aliveHumanoid()
		if hrp and (hrp.Position - target).Magnitude < 25 then
			LearningMemory.recordMethod("teleport", true, os.clock() - t0)
			return true
		end
		task.wait(0.1)
	end
	LearningMemory.recordMethod("teleport", false, os.clock() - t0)
	return false
end

return Traversal
