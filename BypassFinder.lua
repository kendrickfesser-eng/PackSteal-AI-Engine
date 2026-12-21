--[[
	BypassFinder.lua — stronger bypass-method scanner (finds a way past the speed limit)
	====================================================================================
	Run: loadstring(game:HttpGet("https://raw.githubusercontent.com/kendrickfesser-eng/PackSteal-AI-Engine/main/BypassFinder.lua"))()

	It does not rely on walking. For each candidate it moves the character itself, then
	waits 0.45 s and checks whether the server PULLED IT BACK (the tween limit):

	  1 tween 120 / 180 / 240 / 300      CFrame micro-steps (WalkSpeed 0)
	  2 tween + Physics state            humanoid state = Physics while stepping
	  3 tween + PlatformStand            PlatformStand = true while stepping
	  4 tween + Anchored                  Anchored = true while stepping, release + check
	  5 tween + network owner            hrp:SetNetworkOwner(me) first
	  6 AlignPosition mover              real physics constraint, no CFrame writes
	  7 LinearVelocity mover             real physics constraint, no CFrame writes
	  8 WalkSpeed 300 / 600 + MoveTo      the game's own movement
	  9 MoveSpeed 400 + velocity          Humanoid:Move + AssemblyLinearVelocity
	 10 teleport burst 60/0.1s             direct CFrame jumps
	 11 jump-glide 300                     WalkSpeed 300 + repeated jumps
	 12 tween 180 + physics ownership + state (combination)

	Every result is a line: [bf] N name · moved X / Y studs · OK|PULLED BACK · settled
	and the report picks the BEST method that the server did not pull back, copies it to
	the clipboard + writes bypass_finder_report.txt and prints it.
]]

local DUR = 1.0
local SETTLE = 0.45
local SNAP_DOT = -5
local SNAP_STUDS = 12
local SPEED_CAP = 60
local printFn = print
do
	if typeof(getgenv) == "function" then
		local ok, g = pcall(getgenv)
		if ok and type(g) == "table" and type(g.print) == "function" then printFn = g.print end
	end
end

local Players = game:GetService("Players")
local LP = Players.LocalPlayer
_G.BypassFinder = _G.BypassFinder or {}

local function log(s)
	pcall(printFn, s)
end

local function clip(s, n)
	s = tostring(s or "")
	if #s > (n or 120) then return s:sub(1, n or 120) .. "…" end
	return s
end

local function getChar()
	local c = LP and LP.Character
	local hrp = c and c:FindFirstChild("HumanoidRootPart")
	local hum = c and c:FindFirstChildOfClass("Humanoid")
	return c, hrp, hum
end

-- 16-ray field: pick the freest direction around the character
local function rayField(ch, hrp)
	local bestDir, bestFree = Vector3.new(1, 0, 0), -1
	local rp = nil
	pcall(function()
		rp = RaycastParams.new()
		rp.FilterType = Enum.RaycastFilterType.Exclude
		rp.FilterDescendantsInstances = { ch }
	end)
	for i = 0, 15 do
		local a = (i / 16) * math.pi * 2
		local d = Vector3.new(math.cos(a), 0, math.sin(a))
		local hit = nil
		pcall(function() hit = workspace:Raycast(hrp.Position + Vector3.new(0, 2, 0), d * 140, rp or RaycastParams.new()) end)
		local free = 140
		if hit and hit.Instance then free = (hit.Position - hrp.Position).Magnitude end
		if free > bestFree then bestFree, bestDir = free, d end
	end
	return bestDir, bestFree
end

local results = {}
local keep = {}

local function begin(hrp, hum, startCF, origWS)
	pcall(function() hrp.Anchored = false end)
	pcall(function() hrp.CFrame = startCF; hrp.AssemblyLinearVelocity = Vector3.zero; hrp.AssemblyAngularVelocity = Vector3.zero end)
	pcall(function() hum.WalkSpeed = origWS end)
	pcall(function() hum:Move(Vector3.zero, false) end)
	pcall(function() hum:MoveTo(startCF.Position) end)
	pcall(function() hum.PlatformStand = false end)
	pcall(function() hum:ChangeState(Enum.HumanoidStateType.Running) end)
	task.wait(0.3)
end

local function endCheck(label, hrp, hum, startCF, dir, origWS, before, t0, speed)
	local after = hrp.Position
	local moved = (after - before).Magnitude
	local expected = speed * (os.clock() - t0)
	local endPos = after
	task.wait(SETTLE)
	local settled = hrp.Position
	local drift = settled - endPos
	local pulled = drift:Dot(dir) < SNAP_DOT and drift.Magnitude > 3
	local jumped = drift.Magnitude > SNAP_STUDS
	local ok = moved >= expected * 0.5 and not pulled
	local status = "OK"
	if pulled then status = "PULLED BACK" elseif jumped then status = "JUMPED-BACK" elseif not ok then status = "SLOW" end
	pcall(function() hrp.Anchored = false end)
	pcall(function() hum.PlatformStand = false end)
	pcall(function() hum.WalkSpeed = origWS end)
	pcall(function() hrp.CFrame = startCF; hrp.AssemblyLinearVelocity = Vector3.zero end)
	pcall(function() hum:MoveTo(startCF.Position) end)
	task.wait(0.2)
	local line = ("[bf] %-34s moved %5.1f / %5.1f · %s · settle %.1f"):format(
		label, moved, expected, status, drift.Magnitude)
	results[#results + 1] = { label = label, moved = moved, expected = expected, status = status,
		settle = drift.Magnitude, speed = speed, score = moved }
	keep[#keep + 1] = line
	log(line)
	return ok
end

-- method runners -------------------------------------------------------------------
local function runTween(label, speed, ch, hrp, hum, startCF, dir, origWS, opts)
	opts = opts or {}
	begin(hrp, hum, startCF, origWS)
	if opts.netOwner then pcall(function() hrp:SetNetworkOwner(LP) end) end
	local before = hrp.Position
	local goalPos = before
	local stepDist = speed * 0.05
	local t0 = os.clock()
	if opts.state == "physics" then
		pcall(function() hum:ChangeState(Enum.HumanoidStateType.Physics) end)
	elseif opts.platform then
		pcall(function() hum.PlatformStand = true end)
	elseif opts.anchored then
		pcall(function() hrp.Anchored = true end)
	end
	while os.clock() - t0 < DUR do
		goalPos = goalPos + dir * stepDist
		pcall(function()
			local gp = goalPos + Vector3.new(0, opts.lift or 0, 0)
			hrp.CFrame = CFrame.lookAt(gp, gp + dir)
		end)
		task.wait(0.05)
		if opts.releaseThenCheck and not opts.released and os.clock() - t0 > DUR * 0.6 then
			opts.released = true
			pcall(function() hrp.Anchored = false end)
		end
	end
	if opts.anchored then pcall(function() hrp.Anchored = false end) end
	return endCheck(label, hrp, hum, startCF, dir, origWS, before, t0, speed)
end

local function runMoveSpeed(label, speed, ch, hrp, hum, startCF, dir, origWS, opts)
	opts = opts or {}
	begin(hrp, hum, startCF, origWS)
	local before = hrp.Position
	pcall(function() hum.WalkSpeed = speed end)
	local goal = before + dir * (speed * DUR * 1.3)
	local t0 = os.clock()
	while os.clock() - t0 < DUR do
		pcall(function() hum:MoveTo(goal) end)
		if opts.velocity then
			pcall(function()
				hrp.AssemblyLinearVelocity = Vector3.new(dir.X * (speed * 0.5), hrp.AssemblyLinearVelocity.Y, dir.Z * (speed * 0.5))
			end)
		end
		if opts.jump and ((os.clock() - t0) % 0.4) < 0.06 then
			pcall(function() hum.Jump = true end)
		end
		task.wait(0.05)
	end
	return endCheck(label, hrp, hum, startCF, dir, origWS, before, t0, speed)
end

local function runMoveDir(label, speed, ch, hrp, hum, startCF, dir, origWS)
	begin(hrp, hum, startCF, origWS)
	local before = hrp.Position
	pcall(function() hum.WalkSpeed = speed end)
	local t0 = os.clock()
	while os.clock() - t0 < DUR do
		pcall(function() hum:Move(dir, false) end)
		task.wait(0.05)
	end
	return endCheck(label, hrp, hum, startCF, dir, origWS, before, t0, speed)
end

local function runAlign(label, speed, ch, hrp, hum, startCF, dir, origWS, kind)
	begin(hrp, hum, startCF, origWS)
	local before = hrp.Position
	local att, mover = nil, nil
	pcall(function()
		att = Instance.new("Attachment")
		att.Parent = hrp
		if kind == "linear" then
			mover = Instance.new("LinearVelocity")
			mover.Attachment0 = att
			mover.MaxForce = math.huge
			mover.RelativeTo = Enum.ActuatorRelativeTo.World
			mover.VectorVelocity = Vector3.zero
			mover.Parent = hrp
		else
			mover = Instance.new("AlignPosition")
			mover.Mode = Enum.PositionAlignmentMode.OneAttachment
			mover.Attachment0 = att
			mover.MaxForce = math.huge
			mover.MaxVelocity = math.huge
			mover.Responsiveness = 200
			mover.ApplyAtCenterOfMass = false
			mover.Position = before
			mover.Parent = hrp
		end
	end)
	local t0 = os.clock()
	while os.clock() - t0 < DUR do
		pcall(function()
			if kind == "linear" then
				mover.VectorVelocity = dir * speed
			else
				mover.Position = before + dir * (speed * (os.clock() - t0 + 0.1))
			end
		end)
		task.wait(0.05)
	end
	pcall(function() if mover then mover:Destroy() end end)
	pcall(function() if att then att:Destroy() end end)
	return endCheck(label, hrp, hum, startCF, dir, origWS, before, t0, speed)
end

local function runTeleport(label, jump, tick, ch, hrp, hum, startCF, dir, origWS)
	begin(hrp, hum, startCF, origWS)
	local before = hrp.Position
	local t0 = os.clock()
	while os.clock() - t0 < DUR do
		pcall(function() hrp.CFrame = hrp.CFrame + dir * jump end)
		task.wait(tick)
	end
	return endCheck(label, hrp, hum, startCF, dir, origWS, before, t0, jump / tick)
end

-- run all --------------------------------------------------------------------------
_G.BypassFinder.run = function()
	results = {}
	keep = {}
	local ch, hrp, hum = getChar()
	if not (hrp and hum) then
		log("[bf] no character — wait for your avatar to spawn")
		return {}
	end
	local startCF = hrp.CFrame
	local origWS = tonumber(hum.WalkSpeed) or 16
	local dir, free = rayField(ch, hrp)
	log(("[bf] ray-field · best %.2f,%.2f free %.0f studs · WalkSpeed %s"):format(dir.X, dir.Z, free, tostring(origWS)))

	runTween("tween 120", 120, ch, hrp, hum, startCF, dir, origWS, {})
	runTween("tween 180", 180, ch, hrp, hum, startCF, dir, origWS, {})
	runTween("tween 240", 240, ch, hrp, hum, startCF, dir, origWS, {})
	runTween("tween 300", 300, ch, hrp, hum, startCF, dir, origWS, {})
	runTween("tween 180 + Physics state", 180, ch, hrp, hum, startCF, dir, origWS, { state = "physics" })
	runTween("tween 180 + PlatformStand", 180, ch, hrp, hum, startCF, dir, origWS, { platform = true })
	runTween("tween 180 + Anchored", 180, ch, hrp, hum, startCF, dir, origWS, { anchored = true })
	runTween("tween 180 + network owner", 180, ch, hrp, hum, startCF, dir, origWS, { netOwner = true })
	runTween("tween 240 + Physics + owner", 240, ch, hrp, hum, startCF, dir, origWS, { state = "physics", netOwner = true })
	runTween("tween 240 + anchored (release)", 240, ch, hrp, hum, startCF, dir, origWS, { anchored = true, releaseThenCheck = true })
	runAlign("AlignPosition 180", 180, ch, hrp, hum, startCF, dir, origWS, "align")
	runAlign("AlignPosition 300", 300, ch, hrp, hum, startCF, dir, origWS, "align")
	runAlign("LinearVelocity 180", 180, ch, hrp, hum, startCF, dir, origWS, "linear")
	runAlign("LinearVelocity 300", 300, ch, hrp, hum, startCF, dir, origWS, "linear")
	runMoveSpeed("walk 180 MoveTo", 180, ch, hrp, hum, startCF, dir, origWS, {})
	runMoveSpeed("walk 300 MoveTo", 300, ch, hrp, hum, startCF, dir, origWS, {})
	runMoveSpeed("walk 600 MoveTo", 600, ch, hrp, hum, startCF, dir, origWS, {})
	runMoveSpeed("walk 300 + velocity", 300, ch, hrp, hum, startCF, dir, origWS, { velocity = true })
	runMoveSpeed("walk 300 + jumps", 300, ch, hrp, hum, startCF, dir, origWS, { jump = true })
	runMoveDir("Move dir 180", 180, ch, hrp, hum, startCF, dir, origWS)
	runMoveDir("Move dir 300", 300, ch, hrp, hum, startCF, dir, origWS)
	runTeleport("teleport 60 / 0.1s", 60, 0.1, ch, hrp, hum, startCF, dir, origWS)
	runTeleport("teleport 120 / 0.1s", 120, 0.1, ch, hrp, hum, startCF, dir, origWS)

	pcall(function() hum.WalkSpeed = origWS end)
	pcall(function() hrp.CFrame = startCF; hrp.AssemblyLinearVelocity = Vector3.zero end)
	pcall(function() hum:Move(Vector3.zero, false); hum:MoveTo(startCF.Position) end)

	local best = nil
	for _, r in ipairs(results) do
		if r.status == "OK" and (best == nil or r.score > best.score) then best = r end
	end
	local lines = {}
	local function add(s) lines[#lines + 1] = s end
	add("=== BYPASS FINDER REPORT ===")
	add(("placeId=%s"):format(tostring(game.PlaceId)))
	add(("free direction %.2f,%.2f · free %.0f studs"):format(dir.X, dir.Z, free))
	add("")
	for _, l in ipairs(keep) do add(l) end
	add("")
	if best then
		add(("BEST BYPASS: %s · moved %.1f studs in 1s · settle %.1f"):format(best.label, best.moved, best.settle))
	else
		add("BEST BYPASS: none — every method was pulled back")
	end
	add("=== END BYPASS FINDER REPORT ===")
	local text = table.concat(lines, "\n")
	pcall(function() setclipboard(text) end)
	pcall(function() writefile("bypass_finder_report.txt", text) end)
	log(text)
	return results, best
end

log("[BypassFinder] run _G.BypassFinder.run() — it moves the character itself and finds the best bypass method")
