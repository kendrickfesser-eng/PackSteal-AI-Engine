--[[
    MOVEMENT SCANNER — standalone movement method tester (executor script)
    ============================================================
    Separate from PackAI. Run it on its own:

      loadstring(game:HttpGet("https://raw.githubusercontent.com/kendrickfesser-eng/PackSteal-AI-Engine/main/MovementScanner.lua"))()

    Tests ~34 movement methods from fastest to slowest. For every method it
    measures the real displacement and whether the server SNAPPED the character
    back. When a method snaps back it logs it and keeps going with lower-speed
    methods. At the end it picks the fastest method that did not snap back,
    prints the report and COPIES it to the clipboard so you can send it back.

    Nothing is destroyed or changed in the game; the character is put back at
    the start position between tests.
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local LP = Players.LocalPlayer

if not game:IsLoaded() then game.Loaded:Wait() end
task.wait(0.2)

local function root()
	local c = LP and LP.Character
	return c and c:FindFirstChild("HumanoidRootPart")
end

local function hum()
	local c = LP and LP.Character
	return c and c:FindFirstChildOfClass("Humanoid")
end

-- wait for a live character
do
	local t0 = os.clock()
	while os.clock() - t0 < 15 and not (root() and hum() and (hum().Health or 0) > 0) do
		task.wait(0.1)
	end
end

if not root() then
	warn("[MovementScanner] no character — aborting")
	return
end

-- ============================================================
-- helpers
-- ============================================================
local ray = RaycastParams.new()
do
	local ok = pcall(function() ray.FilterType = Enum.RaycastFilterType.Exclude end)
	if not ok then pcall(function() ray.FilterType = Enum.RaycastFilterType.Blacklist end) end
end
local function setFilter()
	local c = LP and LP.Character
	ray.FilterDescendantsInstances = c and { c } or {}
end

local function ground(pos)
	setFilter()
	local hit = Workspace:Raycast(Vector3.new(pos.X, pos.Y + 60, pos.Z), Vector3.new(0, -600, 0), ray)
	if hit then return hit.Position + Vector3.new(0, 3.2, 0) end
	return pos
end

local function pickDir()
	local r = root()
	if not r then return Vector3.new(1, 0, 0) end
	setFilter()
	local dirs = {
		Vector3.new(1, 0, 0), Vector3.new(-1, 0, 0),
		Vector3.new(0, 0, 1), Vector3.new(0, 0, -1),
		Vector3.new(0.707, 0, 0.707), Vector3.new(-0.707, 0, 0.707),
		Vector3.new(0.707, 0, -0.707), Vector3.new(-0.707, 0, -0.707),
	}
	local best, bestFree = dirs[1], -1
	for _, d in ipairs(dirs) do
		local hit = Workspace:Raycast(r.Position, d * 650, ray)
		local free = hit and (hit.Position - r.Position).Magnitude or 650
		if free > bestFree then best, bestFree = d, free end
	end
	return best.Unit
end

local startWalkSpeed = 16
do
	local h = hum()
	if h and type(h.WalkSpeed) == "number" and h.WalkSpeed > 0 then startWalkSpeed = h.WalkSpeed end
end

local function restore(pos)
	local r = root()
	if r then
		pcall(function()
			r.AssemblyLinearVelocity = Vector3.zero
			r.AssemblyAngularVelocity = Vector3.zero
			r.Anchored = false
			r.CFrame = CFrame.new(pos)
		end)
	end
	local h = hum()
	if h then
		pcall(function()
			h.WalkSpeed = startWalkSpeed
			h:ChangeState(Enum.HumanoidStateType.GettingUp)
		end)
	end
	task.wait(0.12)
end

local function copyText(txt)
	if type(txt) ~= "string" or #txt == 0 then return false end
	if type(setclipboard) == "function" and pcall(setclipboard, txt) then return true end
	if type(writeclipboard) == "function" and pcall(writeclipboard, txt) then return true end
	if Delta and type(Delta.setclipboard) == "function" and pcall(Delta.setclipboard, txt) then return true end
	if type(toclipboard) == "function" and pcall(toclipboard, txt) then return true end
	return false
end

-- ============================================================
-- movement methods (~34, fastest / most aggressive first)
-- ============================================================
local METHODS = {}

local function addMethod(name, dist, speed, run)
	METHODS[#METHODS + 1] = { name = name, dist = dist, speed = speed, run = run }
end

local function teleportFn(studs)
	return function(dir, _, r)
		r.AssemblyLinearVelocity = Vector3.zero
		r.AssemblyAngularVelocity = Vector3.zero
		r.CFrame = CFrame.new(ground(r.Position + dir * studs))
	end
end

local function anchorFn(studs)
	return function(dir, _, r)
		r.Anchored = true
		r.CFrame = CFrame.new(ground(r.Position + dir * studs))
		task.wait(0.04)
		r.Anchored = false
	end
end

local function bodyVelFn(speed)
	return function(dir, dist, r)
		local bv = Instance.new("BodyVelocity")
		bv.MaxForce = Vector3.new(1e6, 0, 1e6)
		bv.Velocity = dir * speed
		bv.P = 1e5
		bv.Parent = r
		task.delay(0.22, function() pcall(function() bv:Destroy() end) end)
	end
end

local function tweenFn(speed, dist)
	return function(dir, _, r)
		local dest = ground(r.Position + dir * dist)
		local dur = math.max(0.05, dist / speed)
		local tw = TweenService:Create(r, TweenInfo.new(dur, Enum.EasingStyle.Linear), { CFrame = CFrame.new(dest) })
		tw:Play()
		tw.Completed:Wait()
	end
end

local function walkFn(speed, dist)
	return function(dir, _, r)
		local h = hum()
		if not h then return end
		h.WalkSpeed = speed
		h:MoveTo(ground(r.Position + dir * dist))
		local waitTime = math.min(3.0, dist / math.max(1, speed) + 0.5)
		task.wait(waitTime)
		h.WalkSpeed = startWalkSpeed
	end
end

local function subtickFn(steps, dist)
	return function(dir, _, r)
		local start = r.Position
		local goal = ground(start + dir * dist)
		for i = 1, steps do
			local a = i / steps
			r.CFrame = CFrame.new(start:Lerp(goal, a))
			RunService.Heartbeat:Wait()
		end
	end
end

-- teleports (biggest first)
addMethod("cframe_500", 500, 5000, teleportFn(500))
addMethod("cframe_300", 300, 3000, teleportFn(300))
addMethod("cframe_200", 200, 2000, teleportFn(200))
addMethod("cframe_150", 150, 1500, teleportFn(150))
addMethod("cframe_100", 100, 1000, teleportFn(100))
addMethod("anchor_100", 100, 950, anchorFn(100))
addMethod("subtick_100", 100, 850, subtickFn(6, 100))
addMethod("cframe_75", 75, 750, teleportFn(75))
addMethod("cframe_50", 50, 500, teleportFn(50))
addMethod("cframe_35", 35, 350, teleportFn(35))
addMethod("anchor_40", 40, 340, anchorFn(40))
addMethod("subtick_40", 40, 320, subtickFn(5, 40))
addMethod("cframe_25", 25, 250, teleportFn(25))
addMethod("cframe_15", 15, 150, teleportFn(15))
addMethod("cframe_8", 8, 80, teleportFn(8))
addMethod("cframe_4", 4, 40, teleportFn(4))

-- BodyVelocity
addMethod("bodyvel_500", 110, 500, bodyVelFn(500))
addMethod("bodyvel_350", 88, 350, bodyVelFn(350))
addMethod("bodyvel_250", 63, 250, bodyVelFn(250))
addMethod("bodyvel_180", 45, 180, bodyVelFn(180))
addMethod("bodyvel_120", 30, 120, bodyVelFn(120))
addMethod("bodyvel_80", 20, 80, bodyVelFn(80))

-- tween (vertical-speed equivalent)
addMethod("tween_400", 100, 400, tweenFn(400, 100))
addMethod("tween_250", 100, 250, tweenFn(250, 100))
addMethod("tween_150", 90, 150, tweenFn(150, 90))
addMethod("tween_100", 80, 100, tweenFn(100, 80))
addMethod("tween_60", 60, 60, tweenFn(60, 60))
addMethod("tween_30", 45, 30, tweenFn(30, 45))

-- Humanoid WalkSpeed + MoveTo
addMethod("walk_340", 40, 340, walkFn(340, 40))
addMethod("walk_250", 40, 250, walkFn(250, 40))
addMethod("walk_200", 40, 200, walkFn(200, 40))
addMethod("walk_150", 40, 150, walkFn(150, 40))
addMethod("walk_100", 40, 100, walkFn(100, 40))
addMethod("walk_60", 40, 60, walkFn(60, 40))
addMethod("walk_32", 32, 32, walkFn(32, 32))
addMethod("walk_16", 16, 16, walkFn(16, 16))

-- ============================================================
-- test runner
-- ============================================================
local function verdictFor(dist, maxD, finalD)
	if maxD < dist * 0.25 then return "FAIL" end
	if finalD >= dist * 0.6 then return "OK" end
	if maxD >= dist * 0.5 and finalD < maxD * 0.6 then return "SNAP" end
	return "PARTIAL"
end

local startPos = root().Position
local dir = pickDir()

print(("[MovementScanner] %d methods | start=%s dir=%s"):format(#METHODS, tostring(startPos), tostring(dir)))
print("[MovementScanner] testing from fastest to slowest ...")

local results = {}
local counts = { OK = 0, PARTIAL = 0, SNAP = 0, FAIL = 0, ERROR = 0 }
local snapsSeen = 0

for i = 1, #METHODS do
	local m = METHODS[i]
	restore(startPos)
	local r0 = root()
	if not r0 then
		task.wait(0.5)
		r0 = root()
	end
	if r0 then
		local before = r0.Position
		local okCall, errCall = pcall(function() m.run(dir, m.dist, r0) end)

		-- sample displacement: max = furthest it went, final = where it ended
		local maxD, finalD = 0, 0
		local t0 = os.clock()
		for _, mark in ipairs({ 0.12, 0.3, 0.55, 0.85 }) do
			local dt = mark - (os.clock() - t0)
			if dt > 0 then task.wait(dt) end
			local cur = root()
			if not cur then break end
			local d = (cur.Position - before).Magnitude
			if d > maxD then maxD = d end
			finalD = d
		end

		local verdict = (not okCall) and "ERROR" or verdictFor(m.dist, maxD, finalD)
		counts[verdict] = (counts[verdict] or 0) + 1
		if verdict == "SNAP" then snapsSeen = snapsSeen + 1 end

		local entry = {
			index = i, name = m.name, dist = m.dist, speed = m.speed,
			maxD = maxD, finalD = finalD, verdict = verdict,
			errorText = okCall and nil or tostring(errCall),
		}
		results[#results + 1] = entry

		print(("[%02d/%02d] %-15s dist=%-4d max=%-5.0f final=%-5.0f %-7s%s"):format(
			i, #METHODS, m.name, m.dist, maxD, finalD, verdict,
			entry.errorText and (" err=" .. entry.errorText) or ""))
		if verdict == "SNAP" then
			print(("            snap-back on %s -> going lower"):format(m.name))
		end
		restore(startPos)
	else
		counts.ERROR = counts.ERROR + 1
		results[#results + 1] = {
			index = i, name = m.name, dist = m.dist, speed = m.speed,
			maxD = 0, finalD = 0, verdict = "ERROR", errorText = "no character",
		}
		print(("[%02d/%02d] %-15s no character"):format(i, #METHODS, m.name))
	end
end

-- pick the best: fastest method that did not snap
local best = nil
for _, e in ipairs(results) do
	if e.verdict == "OK" and (not best or e.speed > best.speed) then best = e end
end
if not best then
	for _, e in ipairs(results) do
		if e.verdict == "PARTIAL" and (not best or e.speed > best.speed) then best = e end
	end
end

-- ============================================================
-- report + clipboard
-- ============================================================
local lines = {
	"===== MOVEMENT SCANNER REPORT =====",
	"place=" .. tostring(game.PlaceId) .. " time=" .. os.date("%Y-%m-%d %H:%M:%S"),
	"start=" .. tostring(startPos) .. " dir=" .. tostring(dir),
}
for _, e in ipairs(results) do
	lines[#lines + 1] = ("[%02d] %-15s dist=%-4d max=%-5.0f final=%-5.0f verdict=%-7s speed=%-5d%s"):format(
		e.index, e.name, e.dist, e.maxD, e.finalD, e.verdict, e.speed,
		e.errorText and (" err=" .. e.errorText) or "")
end
lines[#lines + 1] = ("OK=%d PARTIAL=%d SNAP=%d FAIL=%d ERROR=%d"):format(
	counts.OK or 0, counts.PARTIAL or 0, counts.SNAP or 0, counts.FAIL or 0, counts.ERROR or 0)
lines[#lines + 1] = "BEST: " .. (best and ("%s (speed=%d, dist=%d)"):format(best.name, best.speed, best.dist) or "none")
lines[#lines + 1] = "===== END ====="

local reportText = table.concat(lines, "\n")
print(reportText)

local copied = copyText(reportText)
print(copied and "[MovementScanner] report copied to clipboard — paste it back"
	or "[MovementScanner] clipboard copy failed — copy the report above manually")

if type(getgenv) == "function" then
	pcall(function()
		getgenv().MovementScannerResults = results
		getgenv().MovementScannerBest = best
		getgenv().MovementScannerReport = reportText
	end)
end
