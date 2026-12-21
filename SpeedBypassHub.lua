--[[
	SpeedBypassHub.lua — "RAY HUB" · brute forces the game's speed limit
	=======================================================================
	Run: loadstring(game:HttpGet("https://raw.githubusercontent.com/kendrickfesser-eng/PackSteal-AI-Engine/main/SpeedBypassHub.lua"))()

	It opens its own little hub (bottom-left bubble "RH" brings it back · × closes):

	  SCAN      ray-field (24 rays) + the game's remotes + attributes + leaderstats
	            + LocalScript / ModuleScript source (decompile) searched for speed
	            limit words (walkspeed, maxspeed, magnitude, distance, teleport,
	            snap, anti, check, limit, cap, studs, velocity, heartbeat)
	  BRUTE     tries each movement method at growing speeds and measures how far
	            you really moved in 1s, then waits 0.45s to see if the server
	            pulls you back (the snap-back cap). The highest clean speed per
	            method is kept.
	  DONE      the status bar turns green "DONE — press COPY". COPY copies the
	            whole report (rays, source hits, limit ladder, best speed + method)
	            to the clipboard so it can be pasted back.

	It moves the character itself (you do not have to walk). Turn the steal hub's
	Auto steal / Turbo off before running it.
]]

local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local Run = game:GetService("RunService")
local LP = Players.LocalPlayer

local GENV = _G
do
	if typeof(getgenv) == "function" then
		local ok, g = pcall(getgenv)
		if ok and type(g) == "table" then GENV = g end
	end
end
local PRINT = print
if type(GENV.print) == "function" then PRINT = GENV.print end
local function copyText(t)
	if type(GENV.setclipboard) == "function" and pcall(GENV.setclipboard, t) then return true end
	if type(setclipboard) == "function" and pcall(setclipboard, t) then return true end
	if type(toclipboard) == "function" and pcall(toclipboard, t) then return true end
	return false
end

local CFG = {
	rayDirs = 24, rayDist = 160,
	phaseTime = 1.0, settle = 0.45,
	snapStuds = 12, snapBack = 5, okRatio = 0.5,
	walkSpeeds = { 20, 30, 40, 55, 75, 100, 140, 200, 280, 400 },
	tweenSpeeds = { 60, 90, 130, 180, 240, 320, 420, 560 },
	extraSpeeds = { 100, 200, 320, 500 },
	words = { "walkspeed", "maxspeed", "speedlimit", "speed", "magnitude", "distance", "teleport",
		"snap", "anti", "check", "limit", "cap", "studs", "velocity", "heartbeat", "position" },
}

local S = {
	running = false, done = false, phase = "idle",
	rays = {}, rayFree = 0, rayDir = Vector3.new(1, 0, 0),
	remotes = {}, hits = {}, unreadable = 0, scripts = 0,
	attrs = {}, stats = {},
	methods = {}, best = nil, current = nil, msg = "starting…",
}

local function log(s)
	S.msg = tostring(s)
	pcall(PRINT, "[RAY HUB] " .. tostring(s))
	if S.status and S.status.Parent then pcall(function() S.status.Text = tostring(s) end) end
end

-- ---- hub UI ----------------------------------------------------------------------
local gui, frame, bubble, status, copyBtn, stopBtn
local function makeUI()
	pcall(function()
		gui = Instance.new("ScreenGui")
		gui.Name = "SpeedBypassHub"
		gui.ResetOnSpawn = false
		gui.IgnoreGuiInset = true
		gui.DisplayOrder = 1000005
		local parented = false
		if typeof(gethui) == "function" then
			local ok, hui = pcall(gethui)
			if ok and hui then pcall(function() gui.Parent = hui; parented = true end) end
		end
		if not parented then
			local ok = pcall(function() gui.Parent = game:GetService("CoreGui") end)
			if not ok or gui.Parent == nil then
				pcall(function() gui.Parent = LP:WaitForChild("PlayerGui") end)
			end
		end
		frame = Instance.new("Frame")
		frame.Name = "RayHub"
		frame.AnchorPoint = Vector2.new(0, 1)
		frame.Position = UDim2.new(0, 10, 1, -64)
		frame.Size = UDim2.fromOffset(236, 104)
		frame.BackgroundColor3 = Color3.fromRGB(14, 17, 24)
		frame.BorderSizePixel = 0
		frame.Parent = gui
		local corner = Instance.new("UICorner")
		corner.CornerRadius = UDim.new(0, 12)
		corner.Parent = frame
		local stroke = Instance.new("UIStroke")
		stroke.Color = Color3.fromRGB(46, 54, 70)
		stroke.Thickness = 1
		stroke.Parent = frame
		local title = Instance.new("TextLabel")
		title.BackgroundTransparency = 1
		title.Position = UDim2.fromOffset(12, 8)
		title.Size = UDim2.new(1, -24, 0, 16)
		title.Font = Enum.Font.GothamBold
		title.TextSize = 12
		title.TextColor3 = Color3.fromRGB(64, 196, 255)
		title.TextXAlignment = Enum.TextXAlignment.Left
		title.Text = "RAY HUB · speed bypass"
		title.Parent = frame
		local dot = Instance.new("Frame")
		dot.Position = UDim2.new(1, -22, 0, 12)
		dot.Size = UDim2.fromOffset(8, 8)
		dot.BackgroundColor3 = Color3.fromRGB(255, 196, 80)
		dot.BorderSizePixel = 0
		dot.Parent = frame
		local dc = Instance.new("UICorner")
		dc.CornerRadius = UDim.new(1, 0)
		dc.Parent = dot
		S.dot = dot
		status = Instance.new("TextLabel")
		status.BackgroundTransparency = 1
		status.Position = UDim2.fromOffset(12, 28)
		status.Size = UDim2.new(1, -24, 0, 30)
		status.Font = Enum.Font.Code
		status.TextSize = 10
		status.TextColor3 = Color3.fromRGB(180, 190, 206)
		status.TextWrapped = true
		status.TextXAlignment = Enum.TextXAlignment.Left
		status.TextYAlignment = Enum.TextYAlignment.Top
		status.Text = "starting…"
		status.Parent = frame
		S.status = status
		local function button(text, x, width, colour, textColour)
			local b = Instance.new("TextButton")
			b.Position = UDim2.fromOffset(x, 62)
			b.Size = UDim2.fromOffset(width, 30)
			b.BackgroundColor3 = colour
			b.BorderSizePixel = 0
			b.AutoButtonColor = false
			b.Font = Enum.Font.GothamBold
			b.TextSize = 10
			b.TextColor3 = textColour
			b.Text = text
			b.Parent = frame
			local c = Instance.new("UICorner")
			c.CornerRadius = UDim.new(0, 8)
			c.Parent = b
			return b
		end
		copyBtn = button("COPY", 12, 110, Color3.fromRGB(64, 196, 255), Color3.fromRGB(10, 12, 16))
		stopBtn = button("STOP", 130, 94, Color3.fromRGB(32, 38, 54), Color3.fromRGB(180, 190, 206))
		bubble = Instance.new("TextButton")
		bubble.Position = UDim2.fromOffset(10, 10)
		bubble.Size = UDim2.fromOffset(42, 42)
		bubble.BackgroundColor3 = Color3.fromRGB(18, 21, 30)
		bubble.BorderSizePixel = 0
		bubble.AutoButtonColor = false
		bubble.Font = Enum.Font.GothamBold
		bubble.TextSize = 12
		bubble.TextColor3 = Color3.fromRGB(64, 196, 255)
		bubble.Text = "RH"
		bubble.Visible = false
		bubble.Parent = gui
		local bc = Instance.new("UICorner")
		bc.CornerRadius = UDim.new(1, 0)
		bc.Parent = bubble
		bubble.Activated:Connect(function()
			bubble.Visible = false
			frame.Visible = true
		end)
	end)
end

-- ---- helpers ----------------------------------------------------------------------
local function getChar()
	local c = LP and LP.Character
	local hrp = c and c:FindFirstChild("HumanoidRootPart")
	local hum = c and c:FindFirstChildOfClass("Humanoid")
	return c, hrp, hum
end

local function rayField(ch, hrp, n, dist)
	local rays, best, bestFree = {}, Vector3.new(1, 0, 0), -1
	local rp = nil
	pcall(function()
		rp = RaycastParams.new()
		rp.FilterType = Enum.RaycastFilterType.Exclude
		rp.FilterDescendantsInstances = { ch }
	end)
	if not rp then return rays, best, 0 end
	for i = 0, n - 1 do
		local a = (i / n) * math.pi * 2
		local d = Vector3.new(math.cos(a), 0, math.sin(a))
		local hit = nil
		pcall(function() hit = workspace:Raycast(hrp.Position + Vector3.new(0, 2, 0), d * dist, rp) end)
		local free = dist
		if hit and hit.Instance then free = (hit.Position - hrp.Position).Magnitude end
		rays[#rays + 1] = { dir = d, free = free }
		if free > bestFree then bestFree, best = free, d end
	end
	return rays, best, bestFree
end

local function scanGame()
	for _, d in ipairs(RS:GetDescendants()) do
		local ok, cls = pcall(function() return d.ClassName end)
		if ok and (cls == "RemoteEvent" or cls == "RemoteFunction" or cls == "UnreliableRemoteEvent") then
			local p = "?"
			pcall(function() p = d:GetFullName() end)
			S.remotes[#S.remotes + 1] = p
		end
	end
	pcall(function()
		for _, inst in ipairs(LP:GetDescendants()) do
			if inst:IsA("LocalScript") or inst:IsA("ModuleScript") then
				S.scripts = S.scripts + 1
				if S.scripts <= 80 then
					local src = nil
					if type(GENV.decompile) == "function" then
						local ok, code = pcall(GENV.decompile, inst)
						if ok and type(code) == "string" then src = code end
					end
					if src then
						local lineNo = 0
						for line in string.gmatch(src, "[^\n]+") do
							lineNo = lineNo + 1
							local lower = string.lower(line)
							for _, w in ipairs(CFG.words) do
								if string.find(lower, w, 1, true) and #S.hits < 60 then
									local p = "?"
									pcall(function() p = inst:GetFullName() end)
									S.hits[#S.hits + 1] = ("%s:%d — %s"):format(p, lineNo, line:sub(1, 150))
									break
								end
							end
						end
					else
						S.unreadable = S.unreadable + 1
					end
				end
			end
		end
	end)
	pcall(function()
		for k, v in pairs(LP:GetAttributes()) do
			S.attrs[#S.attrs + 1] = ("Player.%s = %s"):format(tostring(k), tostring(v))
		end
		local ls = LP:FindFirstChild("leaderstats")
		if ls then
			for _, v in ipairs(ls:GetChildren()) do
				local ok, val = pcall(function() return v.Value end)
				if ok then S.stats[#S.stats + 1] = ("%s = %s"):format(tostring(v.Name), tostring(val)) end
			end
		end
	end)
end

-- ---- brute force ------------------------------------------------------------------
local function resetTo(hrp, hum, startCF, origWS)
	pcall(function() hrp.Anchored = false end)
	pcall(function() hrp.CFrame = startCF; hrp.AssemblyLinearVelocity = Vector3.zero; hrp.AssemblyAngularVelocity = Vector3.zero end)
	pcall(function() hum.WalkSpeed = origWS; hum.PlatformStand = false end)
	pcall(function() hum:Move(Vector3.zero, false); hum:MoveTo(startCF.Position) end)
	pcall(function() hum:ChangeState(Enum.HumanoidStateType.Running) end)
	task.wait(0.25)
end

-- kind: walk | jump | movedir | tween | vel | align | linear | teleport
local function try(kind, speed, ch, hrp, hum, startCF, dir, origWS, lift)
	resetTo(hrp, hum, startCF, origWS)
	local before = hrp.Position
	local goal = before + dir * (speed * 1.3)
	local goalPos = before
	local stepDist = speed * 0.05
	local t0 = os.clock()
	local pullAt = nil
	if kind == "align" or kind == "linear" then
		pcall(function()
			local att = Instance.new("Attachment")
			att.Parent = hrp
			local m
			if kind == "linear" then
				m = Instance.new("LinearVelocity")
				m.Attachment0 = att
				m.MaxForce = math.huge
				m.RelativeTo = Enum.ActuatorRelativeTo.World
				m.VectorVelocity = Vector3.zero
			else
				m = Instance.new("AlignPosition")
				m.Mode = Enum.PositionAlignmentMode.OneAttachment
				m.Attachment0 = att
				m.MaxForce = math.huge
				m.MaxVelocity = math.huge
				m.Responsiveness = 200
				m.Position = before
			end
			m.Parent = hrp
			pullAt = m
		end)
	end
	while os.clock() - t0 < CFG.phaseTime do
		if kind == "walk" or kind == "jump" then
			pcall(function() hum.WalkSpeed = speed end)
			pcall(function() hum:MoveTo(goal) end)
			if kind == "jump" and ((os.clock() - t0) % 0.5) < 0.06 then pcall(function() hum.Jump = true end) end
		elseif kind == "movedir" then
			pcall(function() hum.WalkSpeed = speed end)
			pcall(function() hum:Move(dir, false) end)
		elseif kind == "vel" then
			pcall(function() hum.WalkSpeed = speed end)
			pcall(function()
				hum:MoveTo(before + dir * (speed * ((os.clock() - t0) + 0.2)))
				hrp.AssemblyLinearVelocity = Vector3.new(dir.X * speed, hrp.AssemblyLinearVelocity.Y, dir.Z * speed)
			end)
		elseif kind == "align" then
			pcall(function() if pullAt then pullAt.Position = before + dir * (speed * (os.clock() - t0 + 0.1)) end end)
		elseif kind == "linear" then
			pcall(function() if pullAt then pullAt.VectorVelocity = dir * speed end end)
		elseif kind == "tween" then
			pcall(function() hum.WalkSpeed = 0 end)
			goalPos = goalPos + dir * stepDist
			pcall(function()
				local gp = goalPos + Vector3.new(0, lift or 0, 0)
				hrp.CFrame = CFrame.lookAt(gp, gp + dir)
			end)
		elseif kind == "teleport" then
			pcall(function() hrp.CFrame = hrp.CFrame + dir * stepDist end)
		end
		task.wait(0.05)
	end
	local after = hrp.Position
	local moved = (after - before).Magnitude
	local expected = speed * (os.clock() - t0)
	-- stop our own mover before the settle window: drift must show only the server pulling us back
	pcall(function() if pullAt then pullAt:Destroy() end end)
	pullAt = nil
	pcall(function() hum.WalkSpeed = origWS end)
	pcall(function() hum:Move(Vector3.zero, false); hum:MoveTo(after) end)
	pcall(function() hrp.AssemblyLinearVelocity = Vector3.zero; hrp.AssemblyAngularVelocity = Vector3.zero end)
	pcall(function() hum:ChangeState(Enum.HumanoidStateType.Running) end)
	task.wait(CFG.settle)
	local settled = hrp.Position
	local drift = settled - after
	local pulled = drift:Dot(dir) < -CFG.snapBack and drift.Magnitude > 3
	local jumped = drift.Magnitude > CFG.snapStuds
	local ok = moved >= expected * CFG.okRatio and not pulled and not jumped
	local verdict = ok and "OK" or (pulled and "PULLED BACK" or (jumped and "JUMPED" or "SLOW"))
	pcall(function() hum.WalkSpeed = origWS; hum.PlatformStand = false; hrp.Anchored = false end)
	pcall(function() hrp.CFrame = startCF; hrp.AssemblyLinearVelocity = Vector3.zero end)
	pcall(function() hum:Move(Vector3.zero, false); hum:MoveTo(startCF.Position) end)
	task.wait(0.15)
	local line = ("[bf] %-14s %4d → moved %6.1f/%6.1f · %s · drift %.1f"):format(kind, speed, moved, expected, verdict, drift.Magnitude)
	if #S.methods < 90 then S.methods[#S.methods + 1] = line end
	if ok and (not S.best or moved / expected > S.best.ratio) then
		S.best = { kind = kind, speed = speed, moved = moved, expected = expected, ratio = moved / expected, drift = drift.Magnitude }
	end
	pcall(function() S.status.Text = ("brute %s %d · best %s"):format(kind, speed,
		S.best and (S.best.kind .. " " .. S.best.speed) or "-") end)
	pcall(PRINT, line)
	return ok
end

local function brute()
	local ch, hrp, hum = getChar()
	if not (hrp and hum) then
		log("no character — wait for your avatar, then press COPY")
		return
	end
	local startCF = hrp.CFrame
	local origWS = tonumber(hum.WalkSpeed) or 16
	local rays, dir, free = rayField(ch, hrp, CFG.rayDirs, CFG.rayDist)
	S.rays, S.rayDir, S.rayFree = rays, dir, free
	pcall(PRINT, ("[RAY HUB] ray-field %d rays · best %.2f,%.2f free %.0f studs"):format(#rays, dir.X, dir.Z, free))
	S.status.Text = ("ray-field free %.0f · brute forcing…"):format(free)
	for _, sp in ipairs(CFG.walkSpeeds) do if S.running then try("walk", sp, ch, hrp, hum, startCF, dir, origWS, 0) end end
	for _, sp in ipairs(CFG.walkSpeeds) do if S.running then try("jump", sp, ch, hrp, hum, startCF, dir, origWS, 0) end end
	for _, sp in ipairs(CFG.walkSpeeds) do if S.running then try("movedir", sp, ch, hrp, hum, startCF, dir, origWS, 0) end end
	for _, sp in ipairs(CFG.tweenSpeeds) do if S.running then try("tween", sp, ch, hrp, hum, startCF, dir, origWS, 4) end end
	for _, sp in ipairs(CFG.extraSpeeds) do if S.running then try("vel", sp, ch, hrp, hum, startCF, dir, origWS, 0) end end
	for _, sp in ipairs(CFG.extraSpeeds) do if S.running then try("align", sp, ch, hrp, hum, startCF, dir, origWS, 0) end end
	for _, sp in ipairs(CFG.extraSpeeds) do if S.running then try("linear", sp, ch, hrp, hum, startCF, dir, origWS, 0) end end
	for _, sp in ipairs({ 60, 120, 240 }) do if S.running then try("teleport", sp, ch, hrp, hum, startCF, dir, origWS, 0) end end
	pcall(function() hum.WalkSpeed = origWS end)
	pcall(function() hrp.CFrame = startCF; hrp.AssemblyLinearVelocity = Vector3.zero end)
	pcall(function() hum:Move(Vector3.zero, false); hum:MoveTo(startCF.Position) end)
end

-- ---- report -----------------------------------------------------------------------
local reportText = "-"
local function buildReport()
	local lines = {}
	local function add(s) lines[#lines + 1] = s end
	add("=== RAY HUB · SPEED BYPASS REPORT ===")
	add(("placeId=%s player=%s"):format(tostring(game.PlaceId), tostring(LP and LP.Name or "?")))
	add(("ray-field %d rays · best %.2f,%.2f free %.0f studs"):format(#S.rays, S.rayDir.X, S.rayDir.Z, S.rayFree))
	add("")
	add("--- ATTRIBUTES ---")
	for _, l in ipairs(S.attrs) do add("  " .. l) end
	add("--- LEADERSTATS ---")
	for _, l in ipairs(S.stats) do add("  " .. l) end
	add("")
	add(("--- REMOTES (%d) ---"):format(#S.remotes))
	for i, p in ipairs(S.remotes) do if i <= 60 then add("  " .. p) end end
	add("")
	add(("--- SOURCE HITS (%d hits · %d scripts · %d unreadable) ---"):format(#S.hits, S.scripts, S.unreadable))
	for _, l in ipairs(S.hits) do add("  " .. l) end
	add("")
	add("--- BRUTE FORCE (method · speed → moved / expected · verdict) ---")
	for _, l in ipairs(S.methods) do add("  " .. l) end
	add("")
	if S.best then
		add(("BEST · %s speed %d → moved %.1f / %.1f studs (%.0f%%) · drift %.1f"):format(
			S.best.kind, S.best.speed, S.best.moved, S.best.expected, S.best.ratio * 100, S.best.drift))
	else
		add("BEST · none — every method was pulled back")
	end
	add("=== END RAY HUB REPORT ===")
	return table.concat(lines, "\n")
end

local function finish()
	S.running = false
	S.done = true
	reportText = buildReport()
	local copied = copyText(reportText)
	pcall(function() writefile("ray_hub_report.txt", reportText) end)
	local short = ("DONE · best %s"):format(S.best and (S.best.kind .. " " .. S.best.speed .. " (" .. math.floor(S.best.ratio * 100) .. "%)") or "none")
	log(short .. (copied and " · COPIED" or " · press COPY"))
	pcall(PRINT, reportText)
	if S.status then pcall(function() S.status.Text = short .. (copied and "\nCOPIED — paste it" or "\npress COPY") end) end
	if S.status then pcall(function() S.status.TextColor3 = Color3.fromRGB(84, 230, 150) end) end
	if S.dot then pcall(function() S.dot.BackgroundColor3 = Color3.fromRGB(84, 230, 150) end) end
end

local function start()
	if S.running then return end
	S.running, S.done = true, false
	S.hits, S.methods, S.rays, S.remotes, S.attrs, S.stats = {}, {}, {}, {}, {}, {}
	S.best = nil
	if S.status then
		pcall(function() S.status.TextColor3 = Color3.fromRGB(180, 190, 206) end)
		pcall(function() S.status.Text = "scanning the game…" end)
	end
	if S.dot then pcall(function() S.dot.BackgroundColor3 = Color3.fromRGB(255, 196, 80) end) end
	log("scanning game data (remotes · source · attributes)…")
	task.spawn(function()
		local ok, err = pcall(function()
			scanGame()
			log(("scan done · %d remotes · %d source hits · brute forcing…"):format(#S.remotes, #S.hits))
			brute()
		end)
		if not ok then log("error · " .. tostring(err)) end
		if S.running then finish() end
	end)
end

makeUI()
if copyBtn then
	copyBtn.Activated:Connect(function()
		if not S.done then reportText = buildReport() end
		local ok = copyText(reportText)
		log(ok and "report copied — paste it back" or "clipboard failed (copy the console text)")
	end)
end
if stopBtn then
	stopBtn.Activated:Connect(function()
		if S.running then
			S.running = false
			finish()
		else
			if frame then frame.Visible = false end
			if bubble then bubble.Visible = true end
		end
	end)
end
do
	local prev = GENV.RayHub or GENV.SpeedBypassHub
	if type(prev) == "table" and type(prev.destroy) == "function" then pcall(prev.destroy) end
end
GENV.RayHub = {
	start = start,
	stop = function() S.running = false; finish() end,
	report = function() reportText = buildReport(); pcall(PRINT, reportText); return reportText end,
	destroy = function() S.running = false; pcall(function() if gui then gui:Destroy() end end) end,
	state = S,
}
GENV.SpeedBypassHub = GENV.RayHub
start()
