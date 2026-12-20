-- PackAI/MoveMode.lua — selectable movement methods + auto max-studs calibration.
--
-- Modes:
--   "walk"    Humanoid:MoveTo at the game's own WalkSpeed (default, safest)
--   "drag"    smooth CFrame drag: slides toward the target in safe-size chunks
--   "hop"     discrete CFrame steps of the calibrated step size
--   "instant" one CFrame set per chunk (no interpolation)
--
-- Calibration finds the biggest step in studs the server does NOT snap back:
-- it tries 16 → 2048 studs, measuring real displacement and detecting
-- snap-backs (went there, pulled back). The largest step that stayed is kept
-- as `MoveMode.maxStuds`, and every mode stays on that limit (a snap during
-- travel halves it and the travel drops to walking if it still fails).

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local LP = Players.LocalPlayer

local MoveMode = {}

MoveMode.mode = "walk"
MoveMode.maxStuds = nil       -- nil = not calibrated yet
MoveMode.snapBacks = 0
MoveMode.calibrating = false
MoveMode.lastCalibration = nil

local VALID_MODES = { walk = true, drag = true, hop = true, instant = true }

local function charHRP()
	local c = LP and LP.Character
	return c and c:FindFirstChild("HumanoidRootPart")
end

local function charHum()
	local c = LP and LP.Character
	return c and c:FindFirstChildOfClass("Humanoid")
end

-- ------------------------------------------------------------
-- raycast helpers
-- ------------------------------------------------------------
local ray = RaycastParams.new()
do
	local ok = pcall(function() ray.FilterType = Enum.RaycastFilterType.Exclude end)
	if not ok then pcall(function() ray.FilterType = Enum.RaycastFilterType.Blacklist end) end
end

local function setFilter()
	local c = LP and LP.Character
	ray.FilterDescendantsInstances = c and { c } or {}
end

-- Ground-snap a position so a step lands on the floor, not in mid-air.
function MoveMode.ground(pos)
	setFilter()
	local hit = Workspace:Raycast(Vector3.new(pos.X, pos.Y + 80, pos.Z), Vector3.new(0, -600, 0), ray)
	if hit then return hit.Position + Vector3.new(0, 3.2, 0) end
	return pos
end

local function freeDirection(hrp)
	setFilter()
	local dirs = {
		Vector3.new(1, 0, 0), Vector3.new(-1, 0, 0),
		Vector3.new(0, 0, 1), Vector3.new(0, 0, -1),
		Vector3.new(0.707, 0, 0.707), Vector3.new(-0.707, 0, 0.707),
		Vector3.new(0.707, 0, -0.707), Vector3.new(-0.707, 0, -0.707),
	}
	local best, bestFree = dirs[1], -1
	for _, d in ipairs(dirs) do
		local hit = Workspace:Raycast(hrp.Position, d * 2300, ray)
		local free = hit and (hit.Position - hrp.Position).Magnitude or 2300
		if free > bestFree then best, bestFree = d, free end
	end
	return best.Unit, bestFree
end

local function setMode(mode)
	if not VALID_MODES[mode] then return false end
	MoveMode.mode = mode
	return true
end

MoveMode.setMode = setMode

function MoveMode.isActive()
	return MoveMode.mode ~= "walk"
end

-- ------------------------------------------------------------
-- one step (hop / instant = single CFrame, drag = interpolated)
-- ------------------------------------------------------------
local function doStep(dest, interpolate)
	local hrp = charHRP()
	if not hrp then return false end
	if interpolate then
		local from = hrp.Position
		for i = 1, 4 do
			local a = i / 4
			local p = from:Lerp(dest, a)
			pcall(function() hrp.CFrame = CFrame.new(MoveMode.ground(p)) end)
			RunService.Heartbeat:Wait()
		end
	else
		pcall(function()
			hrp.AssemblyLinearVelocity = Vector3.zero
			hrp.AssemblyAngularVelocity = Vector3.zero
			hrp.CFrame = CFrame.new(dest)
		end)
	end
	return true
end

-- ------------------------------------------------------------
-- calibration: find the largest step the server does not snap back
-- ------------------------------------------------------------
local CALIBRATION_STEPS = { 16, 24, 32, 48, 64, 96, 128, 192, 256, 384, 512, 768, 1024, 1536, 2048 }

function MoveMode.calibrate(log)
	log = log or function() end
	if MoveMode.calibrating then return nil, "already_calibrating" end
	local hrp0 = charHRP()
	if not hrp0 then return nil, "no_character" end
	MoveMode.calibrating = true

	local startPos = hrp0.Position
	local dir = freeDirection(hrp0)
	log(("calibrating max step (direction %s) ..."):format(tostring(dir)))

	local maxOK = 0
	local results = {}
	for _, step in ipairs(CALIBRATION_STEPS) do
		local r = charHRP()
		if not r then break end
		pcall(function()
			r.AssemblyLinearVelocity = Vector3.zero
			r.CFrame = CFrame.new(startPos)
		end)
		task.wait(0.12)
		r = charHRP()
		if not r then break end
		local before = r.Position
		local dest = MoveMode.ground(Vector3.new(before.X + dir.X * step, before.Y + 2, before.Z + dir.Z * step))
		local okSet = pcall(function() r.CFrame = CFrame.new(dest) end)

		local maxD, finalD = 0, 0
		local samples = { 0.10, 0.30, 0.55 }
		local t0 = os.clock()
		for _, mark in ipairs(samples) do
			local dt = mark - (os.clock() - t0)
			if dt > 0 then task.wait(dt) end
			local rr = charHRP()
			if not rr then break end
			local d = (rr.Position - before).Magnitude
			if d > maxD then maxD = d end
			finalD = d
		end

		local verdict
		if not okSet then
			verdict = "ERR"
		elseif maxD < step * 0.25 then
			verdict = "BLOCKED"
		elseif finalD >= step * 0.6 then
			verdict = "OK"
		elseif maxD >= step * 0.5 and finalD < maxD * 0.6 then
			verdict = "SNAP"
		else
			verdict = "PARTIAL"
		end

		results[#results + 1] = { step = step, maxD = maxD, finalD = finalD, verdict = verdict }
		log(("  %4d studs: max=%d final=%d -> %s"):format(step, math.floor(maxD), math.floor(finalD), verdict))

		if verdict == "OK" then
			maxOK = step
		else
			break -- first failure is the limit (or the map blocked the ray)
		end
	end

	local rr = charHRP()
	if rr then
		pcall(function()
			rr.AssemblyLinearVelocity = Vector3.zero
			rr.CFrame = CFrame.new(startPos)
		end)
	end

	MoveMode.maxStuds = (maxOK > 0) and maxOK or 8
	MoveMode.calibrating = false
	MoveMode.lastCalibration = results
	log(("MAX SAFE STEP = %d studs — every mode now stays on that limit"):format(MoveMode.maxStuds))
	return MoveMode.maxStuds, results
end

-- ------------------------------------------------------------
-- travel with the selected method, capped at maxStuds
-- returns true when arrived, false + reason otherwise
-- ("fallback_walk" = let the walker handle the rest)
-- ------------------------------------------------------------
local function flatDistTo(a, b)
	return Vector3.new(b.X - a.X, 0, b.Z - a.Z).Magnitude
end

function MoveMode.travel(target, opts)
	opts = opts or {}
	local arrive = opts.arrive or 6
	if MoveMode.mode == "walk" then return false, "fallback_walk" end

	if not MoveMode.maxStuds then
		-- Not calibrated yet: use a safe default step instead of blocking the
		-- journey with a long calibration (press Find Max Studs in the tab).
		MoveMode.defaultUsed = true
	end

	local hrp = charHRP()
	if not hrp then return false, "no_character" end
	if flatDistTo(hrp.Position, target) <= arrive then return true, "arrived" end

	local t0 = os.clock()
	local timeout = opts.maxTime or math.clamp(flatDistTo(hrp.Position, target) / 20 + 10, 10, 120)
	local step = math.max(8, MoveMode.maxStuds or 32)
	local fails = 0
	local interpolate = (MoveMode.mode == "drag")

	while os.clock() - t0 < timeout do
		if opts.stopWhen and opts.stopWhen() then return true, "stopped" end
		local r = charHRP()
		local hum = charHum()
		if not r then return false, "no_character" end
		if hum and (hum.Health or 0) <= 0 then return false, "dead" end
		if r.Position.Y < -150 then return false, "fell" end

		local flat = Vector3.new(target.X - r.Position.X, 0, target.Z - r.Position.Z)
		local dist = flat.Magnitude
		if dist <= arrive then return true, "arrived" end

		local dir = flat.Unit
		local thisStep = math.min(step, dist)
		local before = r.Position
		local dest = MoveMode.ground(before + dir * thisStep)

		doStep(dest, interpolate)
		task.wait(0.08)

		local r2 = charHRP()
		if not r2 then return false, "no_character" end
		local movedEarly = (r2.Position - before).Magnitude
		task.wait(0.22)
		local r3 = charHRP()
		if not r3 then return false, "no_character" end
		local movedLate = (r3.Position - before).Magnitude

		if movedEarly >= thisStep * 0.5 and movedLate < movedEarly * 0.55 then
			-- went there, got pulled back: snap-back -> stay lower
			MoveMode.snapBacks = MoveMode.snapBacks + 1
			step = math.max(8, math.floor(step * 0.5))
			MoveMode.maxStuds = math.min(MoveMode.maxStuds or step, step)
			fails = fails + 1
			if fails >= 2 then
				return false, "fallback_walk"
			end
		elseif movedLate >= thisStep * 0.55 then
			fails = 0
		else
			-- blocked by geometry -> the walker pathfinds around it
			return false, "fallback_walk"
		end
	end
	return false, "timeout"
end

-- Reset the calibrated limit so the next use calibrates again.
function MoveMode.resetCalibration()
	MoveMode.maxStuds = nil
	MoveMode.lastCalibration = nil
	MoveMode.snapBacks = 0
end

-- Movement-tab test buttons: do one visible test move with `mode` and report
-- what really happened (arrived / snap / blocked). No guessing.
function MoveMode.test(mode)
	if not VALID_MODES[mode] then return false, "bad_mode" end
	local hrp = charHRP()
	if not hrp then return false, "no_character" end
	local dir = freeDirection(hrp)
	local dist
	if mode == "walk" then
		dist = 24
	else
		dist = math.min(MoveMode.maxStuds or 32, 64)
	end
	local target = hrp.Position + dir * dist

	if mode == "walk" then
		local hum = charHum()
		if not hum then return false, "no_character" end
		local before = hrp.Position
		pcall(function() hum:MoveTo(MoveMode.ground(target)) end)
		local t0 = os.clock()
		while os.clock() - t0 < 2.0 do
			task.wait(0.1)
			local r = charHRP()
			if not r then return false, "no_character" end
			if (r.Position - before).Magnitude >= dist * 0.6 then return true, "arrived" end
		end
		return false, "did_not_move"
	end

	local prev = MoveMode.mode
	MoveMode.mode = mode
	local ok, why = MoveMode.travel(target, { arrive = 4, maxTime = 6 })
	MoveMode.mode = prev
	if ok then return true, why end
	if why == "fallback_walk" then return false, "snap_or_blocked" end
	return false, why
end

return MoveMode
