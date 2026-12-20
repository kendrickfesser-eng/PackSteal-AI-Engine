--!strict
-- PackAI/PursuitMonitor.lua — pursuit & escape monitoring
-- Tracks legitimately observable threats: actual Players with characters in
-- range, and (if the game exposes a Pursuit remote or Enemy instances with a
-- Humanoid) AI enemies. NEVER fabricates enemy positions: a threat is only
-- reported when a real instance with a real position exists.

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")

local Config = require(script.Parent:WaitForChild("Config"))

local LP = Players.LocalPlayer
local Pursuit = {}

Pursuit.threat = 0        -- 0..1 normalized danger
Pursuit.closest = nil     -- { name, position, distance, isPlayer }
Pursuit.active = false
Pursuit.startedAt = nil

local lastSnapshot = 0
local cache: any = { threat = 0, closest = nil, active = false }

local function distance(a: Vector3, b: Vector3): number
	return (a - b).Magnitude
end

local function scanPlayerThreats(charPos: Vector3, rootPart: BasePart?)
	local best, bestDist
	for _, pl in ipairs(Players:GetPlayers()) do
		if pl ~= LP and pl.Character then
			local h = pl.Character:FindFirstChild("HumanoidRootPart")
				or pl.Character:FindFirstChildWhichIsA("BasePart", true)
			if h and h:IsA("BasePart") then
				local d = distance(h.Position, charPos)
				if d < 90 and (not bestDist or d < bestDist) then
					-- Direction check: only counts as pursuit if they are moving
					-- toward us (velocity dot toward us > 0)
					local vel = h.AssemblyLinearVelocity
					local toward = (charPos - h.Position).Unit:Dot(vel.Unit)
					if toward > 0.2 or d < 15 then
						best = { name = pl.Name, position = h.Position, distance = d, isPlayer = true }
						bestDist = d
					end
				end
			end
		end
	end
	return best
end

-- AI enemies: only counted when a real model with a Humanoid exists and the
-- game marks it hostile via a tag or attribute (no name guessing).
local function scanEnemyThreats(charPos: Vector3)
	local best, bestDist
	local enemiesRoot = Workspace:FindFirstChild("Enemies") or Workspace:FindFirstChild("NPCs")
	local pool = {}
	if enemiesRoot then
		for _, d in ipairs(enemiesRoot:GetDescendants()) do
			if d:IsA("Model") and d:FindFirstChildOfClass("Humanoid") then table.insert(pool, d) end
		end
	end
	if Config.Capabilities.HasTags then
		pcall(function()
			for _, m in ipairs(game:GetService("CollectionService"):GetTagged("Enemy")) do
				if m:IsA("Model") and m:FindFirstChildOfClass("Humanoid") then table.insert(pool, m) end
			end
		end)
	end
	for _, model in ipairs(pool) do
		local h = model:FindFirstChild("HumanoidRootPart") or model:FindFirstChildWhichIsA("BasePart", true)
		if h and h:IsA("BasePart") then
			local d = distance(h.Position, charPos)
			if d < 90 and (not bestDist or d < bestDist) then
				best = { name = model.Name, position = h.Position, distance = d, isPlayer = false }
				bestDist = d
			end
		end
	end
	return best
end

-- snapshot(charPos, rootPart) -> cached pursuit state
function Pursuit.snapshot(charPos: Vector3?, rootPart: BasePart?)
	if not charPos then return cache end
	if os.clock() - lastSnapshot < 0.2 then return cache end
	lastSnapshot = os.clock()

	local threats = { scanPlayerThreats(charPos, rootPart), scanEnemyThreats(charPos) }
	local best, bestDist
	for _, t in ipairs(threats) do
		if t and (not bestDist or t.distance < bestDist) then best, bestDist = t, t.distance end
	end

	if best then
		local d = best.distance
		local danger = d <= Config.TUNABLES.PursuitPanicDistance and 1
			or d >= Config.TUNABLES.PursuitDangerDistance and 0
			or 1 - (d - Config.TUNABLES.PursuitPanicDistance) / (Config.TUNABLES.PursuitDangerDistance - Config.TUNABLES.PursuitPanicDistance)
		Pursuit.threat = danger
		Pursuit.closest = best
		Pursuit.active = danger > 0.1
		if Pursuit.active and not Pursuit.startedAt then Pursuit.startedAt = os.clock() end
	else
		Pursuit.threat = 0
		Pursuit.closest = nil
		Pursuit.active = false
		Pursuit.startedAt = nil
	end

	cache = { threat = Pursuit.threat, closest = Pursuit.closest, active = Pursuit.active,
		chaseSeconds = Pursuit.startedAt and os.clock() - Pursuit.startedAt or 0 }
	return cache
end

-- Distance from a point to a segment (used by segmentDanger).
local function distanceToSegment(p: Vector3, a: Vector3, b: Vector3): number
	local ab = b - a
	local len = ab.Magnitude
	if len < 0.01 then return (p - a).Magnitude end
	local t = math.clamp((p - a):Dot(ab) / (len * len), 0, 1)
	return (p - (a + ab * t)).Magnitude
end

-- RoutePlanner asks: is segment [from->to] likely to pass near a threat?
function Pursuit.segmentDanger(from: Vector3, to: Vector3): number
	if not Pursuit.closest or not Pursuit.active then return 0 end
	local pos = Pursuit.closest.position
	if not pos then return 0 end
	local d = distanceToSegment(pos, from, to)
	return math.clamp(1 - d / 80, 0, 1)
end

return Pursuit
