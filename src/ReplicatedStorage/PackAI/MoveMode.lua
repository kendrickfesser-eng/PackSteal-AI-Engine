-- PackAI/MoveMode.lua — fast travel + movement methods for StealRun.
--
-- Default is "hop": the same budgeted CFrame hop engine the big v35 script used
-- (max 200 studs per hop, 480 studs per 1s window, 780 per 2s window). It
-- starts moving immediately — no PathfindingService compute, no streaming wait.
--   "drag"    same budgeted hops but interpolated (smooth drag, 3 heartbeats)
--   "hop"     discrete CFrame.LookAt hops (default, fastest safe)
--   "instant" single CFrame per chunk (no interpolation)
--   "walk"    Humanoid:MoveTo at the game's own WalkSpeed
--
-- Snap-back handling: the server attribute MovementGraceUntil (when the game
-- has it) and a displacement check catch snap-backs; the pace is lowered for
-- the rest of the leg and after 5 failures the leg walks instead.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local LP = Players.LocalPlayer

local MoveMode = {}

local BUDGET = { maxHop = 200, window1s = 480, window2s = 780 }

MoveMode.mode = "hop"          -- hop (default, fast) | drag | instant | walk
MoveMode.maxStuds = nil        -- calibrated cap (never above BUDGET.maxHop)
MoveMode.snapBacks = 0
MoveMode.hops = {}             -- budget ledger { t = clock, d = studs }
MoveMode.calibrating = false
MoveMode.lastCalibration = nil

local VALID_MODES = { walk = true, drag = true, hop = true, instant = true }
local lastGraceUntil = 0

local function charHRP()
	local c = LP and LP.Character
	return c and c:FindFirstChild("HumanoidRootPart")
end

local function charHum()
	local c = LP and LP.Character
	return c and c:FindFirstChildOfClass("Humanoid")
end

MoveMode.charHRP = charHRP
MoveMode.charHum = charHum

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
-- raycast helpers (ground snap + free direction for calibration/tests)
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

-- ------------------------------------------------------------
-- budget ledger (same windows as the v35 hop engine)
-- ------------------------------------------------------------
local function usedInWindow(seconds)
	local now = os.clock()
	local total = 0
	local keep = {}
	for _, h in ipairs(MoveMode.hops) do
		if now - h.t <= seconds then
			total = total + h.d
			keep[#keep + 1] = h
		end
	end
	MoveMode.hops = keep
	return total
end

local function recordHop(d)
	MoveMode.hops[#MoveMode.hops + 1] = { t = os.clock(), d = d }
end

local function checkGraceSnap()
	local ok, untilT = pcall(function() return LP:GetAttribute("MovementGraceUntil") end)
	if ok and tonumber(untilT) and tonumber(untilT) > lastGraceUntil then
		lastGraceUntil = tonumber(untilT)
		return true
	end
	return false
end

-- ------------------------------------------------------------
-- travel
-- ------------------------------------------------------------
function MoveMode.travel(target, opts)
	opts = opts or {}
	local arrive = opts.arrive or 6
	local stopWhen = opts.stopWhen
	local t0 = os.clock()
	local timeout = opts.maxTime or 60
	local mode = MoveMode.mode
	local stepCap = math.min(MoveMode.maxStuds or BUDGET.maxHop, BUDGET.maxHop)
	local pace = 1
	local fails = 0
	local sideDir = 1
	local moved = 0

	while os.clock() - t0 < timeout do
		if stopWhen and stopWhen() then
			local hum, hrp = charHum(), charHRP()
			if hum and hrp then pcall(function() hum:MoveTo(hrp.Position) end) end
			return true, "stopped"
		end
		local hrp = charHRP()
		local hum = charHum()
		if not hrp then return false, "no_character" end
		if hum and (hum.Health or 0) <= 0 then return false, "dead" end
		if hrp.Position.Y < -200 then return false, "fell" end

		local flat = Vector3.new(target.X - hrp.Position.X, 0, target.Z - hrp.Position.Z)
		local dist = flat.Magnitude
		if dist <= arrive then
			if hum then pcall(function() hum:MoveTo(hrp.Position) end) end
			return true, "arrived"
		end

		if mode == "walk" then
			if hum then pcall(function() hum:MoveTo(target) end) end
			task.wait(0.05)
		else
			local u1 = usedInWindow(1.0)
			local u2 = usedInWindow(2.0)
			local avail = math.min(BUDGET.window1s * pace - u1, BUDGET.window2s * pace - u2)
			if avail >= 30 then
				local step = math.min(dist, stepCap * pace, avail)
				local dir = flat.Unit
				if fails >= 2 then
					local perp = Vector3.new(-dir.Z, 0, dir.X) * sideDir
					dir = (dir + perp * 0.8).Unit
				end
				local before = hrp.Position
				local dest = Vector3.new(before.X + dir.X * step, before.Y + 1, before.Z + dir.Z * step)

				if mode == "drag" then
					for i = 1, 3 do
						local a = i / 3
						pcall(function()
							hrp.CFrame = CFrame.lookAt(before:Lerp(dest, a), dest + Vector3.new(dir.X, 0, dir.Z))
						end)
						RunService.Heartbeat:Wait()
					end
				else
					pcall(function()
						hrp.AssemblyLinearVelocity = Vector3.zero
						hrp.AssemblyAngularVelocity = Vector3.zero
						hrp.CFrame = CFrame.lookAt(dest, dest + Vector3.new(dir.X, 0, dir.Z))
					end)
				end
				recordHop(step)
				task.wait(0.03)

				local hrp2 = charHRP()
				if not hrp2 then return false, "no_character" end
				moved = (hrp2.Position - before).Magnitude
				if checkGraceSnap() or moved < step * 0.35 then
					fails = fails + 1
					MoveMode.snapBacks = MoveMode.snapBacks + 1
					pace = math.max(0.35, pace * 0.6)
					if fails >= 5 then
						mode = "walk" -- too many: finish this leg walking
					elseif fails >= 2 then
						sideDir = -sideDir
					else
						MoveMode.maxStuds = math.max(16, math.floor(stepCap * 0.6))
						stepCap = MoveMode.maxStuds
					end
				else
					fails = 0
				end
			else
				-- budget spent for this window: nudge with walking + tiny wait
				if hum then pcall(function() hum:MoveTo(target) end) end
				task.wait(0.03)
			end
		end
	end

	local hrp = charHRP()
	if hrp and Vector3.new(target.X - hrp.Position.X, 0, target.Z - hrp.Position.Z).Magnitude <= arrive + 6 then
		return true, "arrived_late"
	end
	return false, "timeout"
end

-- ------------------------------------------------------------
-- calibration (max studs the server accepts in one step)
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
		task.wait(0.1)
		r = charHRP()
		if not r then break end
		local before = r.Position
		local dest = MoveMode.ground(Vector3.new(before.X + dir.X * step, before.Y + 2, before.Z + dir.Z * step))
		local okSet = pcall(function() r.CFrame = CFrame.new(dest) end)

		local maxD, finalD = 0, 0
		local samples = { 0.08, 0.25, 0.5 }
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
			break
		end
	end

	local rr = charHRP()
	if rr then
		pcall(function()
			rr.AssemblyLinearVelocity = Vector3.zero
			rr.CFrame = CFrame.new(startPos)
		end)
	end

	MoveMode.maxStuds = (maxOK > 0) and math.min(maxOK, BUDGET.maxHop) or 16
	MoveMode.calibrating = false
	MoveMode.lastCalibration = results
	log(("MAX SAFE STEP = %d studs (hop engine uses at most %d per hop)"):format(
		maxOK > 0 and maxOK or 0, MoveMode.maxStuds))
	return MoveMode.maxStuds, results
end

function MoveMode.resetCalibration()
	MoveMode.maxStuds = nil
	MoveMode.lastCalibration = nil
	MoveMode.snapBacks = 0
end

-- Movement-tab test: one visible move with `mode`, reports what really happened.
function MoveMode.test(mode)
	if not VALID_MODES[mode] then return false, "bad_mode" end
	local hrp = charHRP()
	if not hrp then return false, "no_character" end
	local dir = freeDirection(hrp)
	local target = hrp.Position + dir * (mode == "walk" and 24 or 80)
	local prev = MoveMode.mode
	MoveMode.mode = mode
	local ok, why = MoveMode.travel(target, { arrive = 6, maxTime = 5 })
	MoveMode.mode = prev
	if mode == "walk" and not ok then
		return false, why == "timeout" and "did_not_move" or why
	end
	return ok, why
end

return MoveMode
