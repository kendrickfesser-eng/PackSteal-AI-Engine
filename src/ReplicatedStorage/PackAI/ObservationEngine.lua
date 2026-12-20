--!strict
-- PackAI/ObservationEngine.lua — continuous environment snapshots
-- Builds a self-validating world snapshot (position, state, packs, safe zone,
-- base, slots, pursuit) at a controlled interval with caching: consumers read
-- Observation.latest() and know exactly how old the data is. Decisions never
-- use observations older than STALE_AFTER.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local Config = require(script.Parent:WaitForChild("Config"))
local PackDetector = require(script.Parent:WaitForChild("PackDetector"))
local PursuitMonitor = require(script.Parent:WaitForChild("PursuitMonitor"))
local BaseFinder = require(script.Parent:WaitForChild("BaseFinder"))

local LP = Players.LocalPlayer

local Observation = {}

-- forward declarations (defined further down; used by build())
local CarryingCheck: (any) -> boolean
local ObstructionProbe: (BasePart?) -> boolean

local STALE_AFTER = 0.6 -- seconds; snapshot older than this triggers refresh
local latest = nil
local lastBuild = 0
local building = false

local function characterSnapshot()
	local char = LP and LP.Character
	local hrp = char and char:FindFirstChild("HumanoidRootPart")
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	return {
		character = char,
		rootPart = hrp,
		humanoid = hum,
		position = hrp and hrp.Position or nil,
		alive = hum ~= nil and hum.Health > 0,
		speed = hum and hum.WalkSpeed or 16,
		seatPart = hum and hum.SeatPart or nil,
	}
end

-- Safe zone: prefer a real zone part; otherwise the game's protection is the
-- area around your OWN plot, so report the base with a radius instead of
-- pretending no safe zone exists.
local function safeZoneSnapshot(charPos: Vector3?, basePos: Vector3?)
	local zone: any = { position = nil, part = nil, inside = false, radius = 0 }
	if not charPos then return zone end
	local candidates = {
		Workspace:FindFirstChild("SafeZone"), Workspace:FindFirstChild("Safe Zone"),
		Workspace:FindFirstChild("Map") and Workspace.Map:FindFirstChild("SafeZone", true),
	}
	for _, c in ipairs(candidates) do
		if c and c.Parent then
			if c:IsA("BasePart") then
				zone.part = c
				zone.position = c.Position
				zone.radius = math.max(c.Size.X, c.Size.Z) / 2
				local rel = c.CFrame:PointToObjectSpace(charPos)
				zone.inside = math.abs(rel.X) <= c.Size.X / 2
					and math.abs(rel.Y) <= c.Size.Y / 2
					and math.abs(rel.Z) <= c.Size.Z / 2
			elseif c:IsA("Model") then
				zone.position = c:GetPivot().Position
				zone.radius = 120
			end
			if zone.position then break end
		end
	end
	if not zone.position and basePos then
		zone.position = basePos
		zone.radius = 160
		zone.source = "base_area"
		zone.inside = (charPos - basePos).Magnitude <= zone.radius
	elseif zone.position then
		zone.source = zone.part and "zone_part" or "zone_model"
	end
	return zone
end

-- Base/home: the plot that actually belongs to the local player.
local function baseSnapshot(charPos: Vector3?)
	local found = BaseFinder.find()
	local base = {
		plot = found.plot,
		position = found.position,
		confidence = found.confidence,
		strategy = found.strategy,
		slots = found.slots or {},
	}
	if not base.position then
		base.position = charPos
		base.strategy = "character_position"
	end
	return base
end

function Observation.build(): any
	if building then return latest end
	building = true
	local ok, result = pcall(function()
		local char = characterSnapshot()
		local charPos = char.position
		local packs = PackDetector.scan()
		local base = baseSnapshot(charPos)
		local zone = safeZoneSnapshot(charPos, base.position)
		local pursuit = PursuitMonitor.snapshot(charPos, char.rootPart)
		local carrying = CarryingCheck(char)
		return {
			t = os.clock(),
			character = char,
			packs = packs,
			safeZone = zone,
			base = base,
			pursuit = pursuit,
			carrying = carrying,
			obstructionAhead = ObstructionProbe(char.rootPart),
		}
	end)
	building = false
	if ok and result then
		latest = result
		lastBuild = os.clock()
	else
		warn("[PackAI] observation build failed; keeping previous snapshot")
	end
	return latest
end

function Observation.latest(maxAge: number?): any
	local maxAgeVal = maxAge or STALE_AFTER
	if (not latest) or os.clock() - lastBuild > maxAgeVal then
		return Observation.build()
	end
	return latest
end

function Observation.stale(): boolean
	return latest == nil or os.clock() - lastBuild > STALE_AFTER
end

-- ============================================================
-- Carrying check: only server-authoritative evidence counts.
-- 1) LocalPlayer attribute (Stealing/Carrying/...) if the game sets one.
-- 2) Remote confirmation (dev harness CarryState or real CarryingState remote).
-- A held Tool or local-only visual is NOT sufficient.
-- ============================================================
local carryingRemotePath: string? = nil
local function findCarryingRemote(): Instance?
	if carryingRemotePath ~= nil then return Config.remote(carryingRemotePath) end
	for path in pairs(Config.Capabilities.Remotes) do
		local lower = path:lower()
		if lower:find("carrystate", 1, true) or lower:find("carrystate", 1, true)
			or lower:find("packai.carrystate", 1, true) then
			carryingRemotePath = path
			return Config.remote(path)
		end
	end
	carryingRemotePath = "" -- cached negative
	return nil
end

function CarryingCheck(char: any): boolean
	-- Evidence 1: server-set attribute
	local attr = Config.Capabilities.StealingAttr
	if attr then
		local v = LP:GetAttribute(attr)
		if v == true then return true end
		if v == false then return false end
		-- attribute exists but nil: fall through
	end
	-- Evidence 2: carrying remote query
	local remote = findCarryingRemote()
	if remote and remote:IsA("RemoteFunction") then
		local ok, state = pcall(function() return remote:InvokeServer() end)
		if ok and type(state) == "boolean" then return state end
	end
	return false
end

-- Obstruction probe: short raycasts ahead (cheap, cached per snapshot)
local rayParams = RaycastParams.new()
rayParams.FilterType = Enum.RaycastFilterType.Exclude
rayParams.FilterDescendantsInstances = { LP and LP.Character }

function ObstructionProbe(rootPart: BasePart?): boolean
	if not rootPart then return false end
	rayParams.FilterDescendantsInstances = { rootPart.Parent }
	local dirs = { rootPart.CFrame.LookVector, rootPart.CFrame.LookVector + Vector3.new(0, 2, 0) }
	for _, dir in ipairs(dirs) do
		local result = Workspace:Raycast(rootPart.Position, dir.Unit * 12, rayParams)
		if result and result.Instance and result.Instance.CanCollide then
			return true
		end
	end
	return false
end

-- Event-driven nudge: CarryingController calls this when carry state changes
-- so the next decision uses fresh data instead of waiting a full interval.
function Observation.invalidate()
	lastBuild = 0
	Observation.build()
end

return Observation
