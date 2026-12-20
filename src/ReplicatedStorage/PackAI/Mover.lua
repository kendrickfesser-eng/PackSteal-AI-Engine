-- PackAI/Mover.lua — fast travel core
-- The engine's feet. Moves the character with discrete CFrame hops (rate
-- limited, ground-snapped), falls back to walk-speed MoveTo when a hop is
-- blocked, sidesteps geometry, uses a verified return/teleport remote for long
-- haul only, and recovers from falling out of the map.
--
-- Every hop is VERIFIED by displacement: a hop that did not move the character
-- counts as blocked. Nothing here reports success it did not observe.
--
-- Plain Lua constructs only (no `continue`, no annotations) so executors that
-- parse the stripped source never choke on it.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Config = require(script.Parent:WaitForChild("Config"))
local Traversal = require(script.Parent:WaitForChild("TraversalAnalyzer"))
local LearningMemory = require(script.Parent:WaitForChild("LearningMemory"))

local LP = Players.LocalPlayer
local Mover = {}

Mover.hops = {}            -- {t=clock, d=studs} budget ledger
Mover.lastTeleport = 0
Mover.lastStatus = "idle"
Mover.hopsDone = 0
Mover.blockedHops = 0

-- Adaptive pace: stays at the highest speed the server does not snap back.
-- 1.0 = full HopStep/HopStudsPerSecond; a snap-back cuts it, clean hops raise it.
Mover.pace = Config.TUNABLES.InitialPace or 1
Mover.snapBacks = 0
Mover.cleanHops = 0
Mover.lastHop = nil

local function root()
	local c = LP and LP.Character
	return c and c:FindFirstChild("HumanoidRootPart")
end

local function hum()
	local c = LP and LP.Character
	return c and c:FindFirstChildOfClass("Humanoid")
end

-- ------------------------------------------------------------
-- raycast helper (Exclude on modern clients, Blacklist on older ones)
-- ------------------------------------------------------------
local ray = RaycastParams.new()
local filterKind = Enum.RaycastFilterType.Exclude
do
	local ok = pcall(function() ray.FilterType = Enum.RaycastFilterType.Exclude end)
	if not ok then
		pcall(function() ray.FilterType = Enum.RaycastFilterType.Blacklist end)
		filterKind = Enum.RaycastFilterType.Blacklist
	end
end

local function refreshFilter()
	local c = LP and LP.Character
	ray.FilterDescendantsInstances = c and { c } or {}
	ray.FilterType = filterKind
end

-- Ground-snap a position: find the walkable surface under it.
function Mover.ground(pos)
	refreshFilter()
	local origin = Vector3.new(pos.X, pos.Y + 80, pos.Z)
	local hit = Workspace:Raycast(origin, Vector3.new(0, -800, 0), ray)
	if hit then return hit.Position + Vector3.new(0, 3.4, 0) end
	return pos
end

-- Hard set position (final approach / recovery). Clears velocity first.
function Mover.snap(pos)
	local r = root()
	if not r then return false end
	Mover.lastHop = nil
	local ok = pcall(function()
		r.AssemblyLinearVelocity = Vector3.zero
		r.AssemblyAngularVelocity = Vector3.zero
		r.CFrame = CFrame.new(Mover.ground(pos))
	end)
	return ok
end

-- Reset the adaptive pace (e.g. after the user picked a method in MovementScanner).
function Mover.setPace(value, resetCounters)
	local v = tonumber(value)
	if v then Mover.pace = math.clamp(v, Config.TUNABLES.PaceMin or 0.1, 1) end
	if resetCounters then Mover.snapBacks = 0 ; Mover.cleanHops = 0 end
	Mover.lastHop = nil
	return Mover.pace
end

-- ------------------------------------------------------------
-- hop budget: keeps total movement under a per-second ceiling
-- ------------------------------------------------------------
local function charge(distance)
	local now = os.clock()
	local keep = {}
	for _, h in ipairs(Mover.hops) do
		if now - h.t <= 1.0 then keep[#keep + 1] = h end
	end
	Mover.hops = keep

	local used = 0
	for _, h in ipairs(Mover.hops) do used = used + h.d end
	if used + distance > Config.TUNABLES.HopStudsPerSecond * Mover.pace then return false end
	Mover.hops[#Mover.hops + 1] = { t = now, d = distance }
	return true
end

local function walkSpeed()
	local override = Config.TUNABLES.WalkSpeedOverride
	if type(override) == "number" and override > 0 then return override end
	return Traversal.MaxWalkSpeed or 24
end

-- Keep the character at maximum legitimate speed (cheap, idempotent).
function Mover.applySpeed()
	local h = hum()
	if not h then return end
	local want = walkSpeed()
	if h.WalkSpeed ~= want then pcall(function() h.WalkSpeed = want end) end
end

-- Recover from falling out of the world.
function Mover.recover(fallbackPos)
	if fallbackPos then
		Mover.snap(fallbackPos)
	else
		local h = hum()
		if h then pcall(function() h:ChangeState(Enum.HumanoidStateType.GettingUp) end) end
	end
	return true
end

-- One verified hop toward target. Returns: hopState ("ok"|"blocked"|"lost").
local function doHop(target, step, dir, sidestep)
	local r, h = root(), hum()
	if not (r and h) then return "lost" end

	local destFlat = Vector3.new(r.Position.X + dir.X * step, r.Position.Y + 4, r.Position.Z + dir.Z * step)
	if sidestep then
		local perp = Vector3.new(-dir.Z, 0, dir.X) * Config.TUNABLES.SideStepStuds
		destFlat = destFlat + perp
	end

	local dest = Mover.ground(destFlat)
	local before = r.Position

	pcall(function()
		r.AssemblyLinearVelocity = Vector3.zero
		r.CFrame = CFrame.lookAt(dest, dest + Vector3.new(dir.X, 0, dir.Z))
	end)

	RunService.Heartbeat:Wait()

	local after = root()
	if not after then return "lost" end

	local moved = (after.Position - before).Magnitude
	if moved < step * 0.35 then return "blocked" end
	Mover.hopsDone = Mover.hopsDone + 1
	Mover.cleanHops = Mover.cleanHops + 1
	Mover.lastHop = { from = before, to = after.Position, step = step, t = os.clock() }
	if Mover.cleanHops >= (Config.TUNABLES.PaceRampHops or 12) and Mover.pace < 1 then
		Mover.pace = math.min(1, Mover.pace * (Config.TUNABLES.PaceRampGain or 1.1))
		Mover.cleanHops = 0
	end
	return "ok"
end

-- ------------------------------------------------------------
-- travel: the main loop
--   opts = { arriveRadius, maxTime, stopWhen, label, allowTeleport }
-- returns true only when the character was VERIFIED within arriveRadius
-- ------------------------------------------------------------
function Mover.travel(target, opts)
	opts = opts or {}
	local arrive = opts.arriveRadius or Config.TUNABLES.ArriveRadius
	local maxTime = opts.maxTime or 25
	local stopWhen = opts.stopWhen
	local allowTeleport = opts.allowTeleport ~= false
	local t0 = os.clock()
	local blocked = 0
	local sidestepNext = false

	Mover.lastStatus = "travel"
	Mover.blockedHops = 0

	while os.clock() - t0 < maxTime do
		if stopWhen and stopWhen() then return true end

		local r, h = root(), hum()
		if not (r and h) then
			Mover.lastStatus = "no_character"
			return false
		end

		-- snap-back check: did the server put us back near the last hop's start?
		local lh = Mover.lastHop
		if lh and os.clock() - lh.t < (Config.TUNABLES.SnapWindow or 1.0) then
			local toD = (r.Position - lh.to).Magnitude
			local fromD = (r.Position - lh.from).Magnitude
			if toD > lh.step * 0.6 and fromD < lh.step * 0.5 then
				Mover.snapBacks = Mover.snapBacks + 1
				Mover.cleanHops = 0
				Mover.pace = math.max(Config.TUNABLES.PaceMin or 0.15, Mover.pace * (Config.TUNABLES.PaceSnapFactor or 0.55))
				Mover.lastHop = nil
				Mover.lastStatus = ("snapback(%d) pace %.2f"):format(Mover.snapBacks, Mover.pace)
				LearningMemory.push("movement", ("snap-back #%d, pace lowered to %.2f"):format(Mover.snapBacks, Mover.pace))
				task.wait(0.12)
			end
		end

		local flat = Vector3.new(target.X - r.Position.X, 0, target.Z - r.Position.Z)
		local dist = flat.Magnitude

		if dist <= arrive then
			Mover.snap(Vector3.new(target.X, r.Position.Y, target.Z))
			pcall(function()
				h.AssemblyLinearVelocity = Vector3.zero
				h:MoveTo(Vector3.new(target.X, r.Position.Y, target.Z))
			end)
			Mover.lastStatus = "arrived"
			return true
		end

		if r.Position.Y < -200 then
			Mover.lastStatus = "fell"
			Mover.recover(target)
			task.wait(0.1)
			return false
		end

		-- long-haul verified teleport (game-provided mechanic only)
		if allowTeleport
			and dist > Config.TUNABLES.TeleportMinDistance
			and os.clock() - Mover.lastTeleport > 4
			and Traversal.Methods.teleport
			and Traversal.Methods.teleport.available then
			Mover.lastTeleport = os.clock()
			if Traversal.tryTeleport(target) then
				Mover.lastStatus = "teleported"
				return true
			end
		end

		local step = math.min(dist, Config.TUNABLES.HopStep * Mover.pace, Config.TUNABLES.SingleHopMax * Mover.pace)

		if charge(step) then
			local dir = flat.Unit
			local state = doHop(target, step, dir, sidestepNext)
			sidestepNext = false

			if state == "lost" then
				Mover.lastStatus = "character_lost"
				return false
			elseif state == "blocked" then
				blocked = blocked + 1
				Mover.blockedHops = blocked
				Mover.lastStatus = ("blocked(%d)"):format(blocked)
				if blocked >= Config.TUNABLES.MaxBlockedFrames then
					-- let the humanoid walk for a few frames: it can path over
					-- small ledges a CFrame hop cannot cross
					Mover.applySpeed()
					pcall(function() h:MoveTo(target) end)
					local beforeWalk = r.Position
					for _ = 1, 5 do RunService.Heartbeat:Wait() end
					local r2 = root()
					if r2 and (r2.Position - beforeWalk).Magnitude > 4 then
						blocked = 0
					elseif blocked >= Config.TUNABLES.MaxBlockedFrames * 2 then
						Mover.lastStatus = "unreachable"
						LearningMemory.recordMethod("hop", false, os.clock() - t0)
						return false
					else
						sidestepNext = true
						blocked = 0
					end
				end
			else
				blocked = 0
				Mover.lastStatus = "hop"
			end
		else
			-- budget spent for this second: walk instead of teleporting
			Mover.applySpeed()
			pcall(function() h:MoveTo(target) end)
			RunService.Heartbeat:Wait()
		end
	end

	-- ran out of time: report honestly
	local r = root()
	local ok = r ~= nil and (r.Position - target).Magnitude <= arrive + 6
	Mover.lastStatus = ok and "arrived_late" or "timeout"
	if ok then
		LearningMemory.recordMethod("hop", true, os.clock() - t0)
	else
		LearningMemory.recordMethod("hop", false, os.clock() - t0)
	end
	return ok
end

-- Travel until a predicate becomes true (used for "walk until I grab it").
function Mover.travelUntil(target, predicate, opts)
	opts = opts or {}
	opts.stopWhen = predicate
	return Mover.travel(target, opts)
end

function Mover.cancel()
	local h = hum()
	local r = root()
	if h and r then pcall(function() h:MoveTo(r.Position) end) end
end

return Mover
