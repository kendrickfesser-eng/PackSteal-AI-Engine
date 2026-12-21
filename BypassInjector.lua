--[[
	BypassInjector.lua — live anti-cheat snap-back injector (not a test)
	=========================================================================
	Run: loadstring(game:HttpGet("https://raw.githubusercontent.com/kendrickfesser-eng/PackSteal-AI-Engine/main/BypassInjector.lua"))()

	It stays running in the game and actively counters the snap-back:

	  1. SNAPBACK CANCEL — watches the HumanoidRootPart every frame. When the
	     server teleports you back (a sudden backward jump), it re-injects the
	     furthest position you had reached + your current heading, so the snap
	     does not stick.
	  2. SPEED RE-INJECT — if the game resets your WalkSpeed (Slow Mode,
	     treadmill ending, respawn, potion timeout), it writes it back to the
	     hidden speed right away (`sethiddenproperty` when available).
	  3. NETWORK OWNER — pins `hrp:SetNetworkOwner(me)` and re-pins after a
	     respawn so your client owns the character simulation.
	  4. NO TWEEN LIMIT — it does not move you: you walk / use the hub's
	     tween / steal as usual; it only cancels what the server pulls back.

	Console:
	  _G.BypassInjector.on()
	  _G.BypassInjector.off()
	  _G.BypassInjector.status()
	  _G.BypassInjector.cfg.speed = 60      -- hidden WalkSpeed it holds
	  _G.BypassInjector.cfg.snapStuds = 14  -- jump size that counts as a snap-back
	  _G.BypassInjector.cfg.rewind = true   -- re-inject the furthest position
]]

local Players = game:GetService("Players")
local LP = Players.LocalPlayer
local GENV = _G
do
	if typeof(getgenv) == "function" then
		local ok, g = pcall(getgenv)
		if ok and type(g) == "table" then GENV = g end
	end
end
local PRINT = print
do
	if type(GENV.print) == "function" then PRINT = GENV.print end
end

local cfg = {
	speed = 60, -- hidden WalkSpeed to hold
	snapStuds = 14, -- a single jump bigger than this counts as a server snap-back
	rewind = true, -- re-inject the furthest point after a snap-back
	quiet = true,
}

local state = {
	on = false,
	hrp = nil,
	hum = nil,
	lastPos = nil,
	lastT = 0,
	goodPos = nil,
	heading = Vector3.new(1, 0, 0),
	snaps = 0,
	writes = 0,
	rewinds = 0,
	speedFixes = 0,
	lastSnap = 0,
	lastMsg = "-",
	sentSpeed = 0,
}

local conns = {}

local function log(s, quietOk)
	if cfg.quiet and quietOk then return end
	pcall(PRINT, "[inject] " .. tostring(s))
end

local function getChar()
	local c = LP and LP.Character
	local hrp = c and c:FindFirstChild("HumanoidRootPart")
	local hum = c and c:FindFirstChildOfClass("Humanoid")
	return c, hrp, hum
end

local function hiddenWalkSpeed(hum, value)
	local done = false
	local okS, shp = pcall(function() return getgenv().sethiddenproperty end)
	if not okS or type(shp) ~= "function" then pcall(function() shp = GENV.sethiddenproperty end) end
	if type(shp) == "function" then
		local ok, res = pcall(shp, hum, "WalkSpeed", value)
		done = ok and res ~= false
	end
	if not done then pcall(function() hum.WalkSpeed = value end) end
	return done
end

local function applySpeed(hum)
	pcall(function()
		local cur = tonumber(hum.WalkSpeed) or 0
		local want = tonumber(cfg.speed) or 60
		if math.abs(cur - want) > 0.5 then
			hiddenWalkSpeed(hum, want)
			state.sentSpeed = want
			state.speedFixes = state.speedFixes + 1
		end
	end)
end

local function writeCFrame(hrp, cf)
	pcall(function() hrp.CFrame = cf end)
	pcall(function() hrp.AssemblyLinearVelocity = Vector3.zero end)
	state.writes = state.writes + 1
end

local function onStep(now)
	local _, hrp, hum = getChar()
	if not (hrp and hum) then
		state.hrp, state.hum = nil, nil
		state.lastPos = nil
		return
	end
	if hrp ~= state.hrp then
		-- new character (respawn): pin network ownership and the hidden speed
		state.hrp, state.hum = hrp, hum
		state.lastPos = nil
		pcall(function() hrp:SetNetworkOwner(LP) end)
		applySpeed(hum)
		return
	end
	local p = hrp.Position
	if state.lastPos then
		local delta = p - state.lastPos
		local dt = now - state.lastT
		if delta.Magnitude > 0.5 then
			state.heading = Vector3.new(delta.X, 0, delta.Z)
			if state.heading.Magnitude > 0.05 then state.heading = state.heading.Unit end
		end
		-- a sudden backward jump (or any teleport) bigger than snapStuds = server snap-back
		local back = 0
		if state.heading.Magnitude > 0.5 then back = -delta:Dot(state.heading) end
		if delta.Magnitude > (tonumber(cfg.snapStuds) or 14) and dt < 0.12 then
			state.snaps = state.snaps + 1
			state.lastSnap = now
			state.lastMsg = ("snap-back %.0f studs (%.0f back) → re-injected"):format(delta.Magnitude, math.max(back, 0))
			log(state.lastMsg)
			if cfg.rewind and state.goodPos then
				-- cancel the snap: put the body back where it was + continue the heading
				local target = state.goodPos
				if delta.Magnitude > 70 then
					-- big teleport: re-inject from the furthest good point + a step
					local step = math.min(delta.Magnitude, 200)
					target = state.goodPos + state.heading * step
				end
				local look = target + state.heading
				local cf = nil
				pcall(function() cf = CFrame.lookAt(target, look) end)
				if cf then
					writeCFrame(hrp, cf)
					state.rewinds = state.rewinds + 1
					state.lastPos = target
					state.goodPos = target
				end
			end
			applySpeed(hum)
		end
	end
	state.lastPos = p
	state.lastT = now
	if not state.goodPos then state.goodPos = p end
	if (state.lastPos - state.goodPos).Magnitude > 0 then
		-- remember the furthest point we reached in the heading direction
		local rel = p - state.goodPos
		if rel:Dot(state.heading) > 0 or rel.Magnitude > 2 then
			if rel:Dot(state.heading) > -1 then state.goodPos = p end
		end
	end
	applySpeed(hum)
end

local function stop()
	if not state.on then return end
	state.on = false
	for i = #conns, 1, -1 do
		pcall(function() conns[i]:Disconnect() end)
		conns[i] = nil
	end
	pcall(PRINT, ("[inject] off · snaps=%d rewinds=%d speedFixes=%d"):format(
		state.snaps, state.rewinds, state.speedFixes))
end

local function start()
	if state.on then return end
	state.on = true
	state.lastPos = nil
	state.goodPos = nil
	local ok, conn = pcall(function()
		return game:GetService("RunService").Heartbeat:Connect(function()
			if not state.on then return end
			pcall(onStep, os.clock())
		end)
	end)
	if ok and conn then conns[#conns + 1] = conn end
	local _, hrp, hum = getChar()
	if hrp then
		state.hrp, state.hum = hrp, hum
		pcall(function() hrp:SetNetworkOwner(LP) end)
		applySpeed(hum)
	end
	pcall(PRINT, ("[inject] ON · holds WalkSpeed %s hidden · re-injects the point after any snap > %s studs"):format(
		tostring(cfg.speed), tostring(cfg.snapStuds)))
end

local api = {
	cfg = cfg,
	state = state,
	on = start,
	off = stop,
	status = function()
		local s = state
		local msg = ("[inject] %s · snaps=%d rewinds=%d writes=%d speedFixes=%d · last: %s"):format(
			s.on and "ON" or "off", s.snaps, s.rewinds, s.writes, s.speedFixes, tostring(s.lastMsg))
		pcall(PRINT, msg)
		return msg
	end,
	-- re-apply right now (e.g., after you turned Slow Mode / a potion)
	pulse = function()
		local _, hrp, hum = getChar()
		if hrp then pcall(function() hrp:SetNetworkOwner(LP) end) end
		if hum then applySpeed(hum) end
		pcall(PRINT, "[inject] pulse · WalkSpeed " .. tostring(cfg.speed))
	end,
}

-- re-inject after being pulled back to the spawn / a teleport
local function onCharAdded(child)
	pcall(function()
		if child:IsA("Model") and child:FindFirstChild("HumanoidRootPart") then
			task.wait(0.5)
			pcall(function() child.HumanoidRootPart:SetNetworkOwner(LP) end)
			local hum = child:FindFirstChildOfClass("Humanoid")
			if hum then applySpeed(hum) end
			state.hrp, state.hum, state.lastPos, state.goodPos = nil, nil, nil, nil
		end
	end)
end
pcall(function()
	local c = LP.CharacterAdded:Connect(onCharAdded)
	conns[#conns + 1] = c
end)

GENV.BypassInjector = api
api.on()
