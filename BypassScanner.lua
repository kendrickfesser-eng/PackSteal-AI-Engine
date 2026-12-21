--[[
	BypassScanner.lua — standalone anti-cheat evidence scanner (separate from the hub)
	===================================================================
	Run: loadstring(game:HttpGet("https://raw.githubusercontent.com/kendrickfesser-eng/PackSteal-AI-Engine/main/BypassScanner.lua"))()

	What it does for 90 seconds:
	  • records every remote call (FireServer / InvokeServer) and every server->client call
	  • samples your character every 0.05s and flags snap-backs (any sudden position jump)
	  • flags WalkSpeed / JumpPower / HipHeight / Humanoid state changes the game makes
	  • reads leaderstats, player attributes, the HUD buttons (Slow Mode, Speed Potion, …)
	  • lists the remotes with listener counts
	  • reads LocalScript / ModuleScript source (decompile) and greps anti-cheat words with lines
	When it ends it copies the whole report to the clipboard AND writes bypass_scan_report.txt and
	prints it in the console. Paste that report back.

	Stop early: _G.BypassScan.stop()   Report now: _G.BypassScan.report()
]]

local DURATION = 90 -- seconds of watching (walk around, trigger a snap-back if you can)
local CONFIG = {
	SampleInterval = 0.05,
	SnapJumpStuds = 16, -- a single-step move bigger than this = snap-back / teleport
	SpeedChange = 0.5,
	ScriptHitCap = 70,
	RemoteLogCap = 220,
	LineCap = 180,
	MaxScripts = 600,
}

local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local LP = Players.LocalPlayer
local GENV = _G
do
	if typeof(getgenv) == "function" then
		local ok, g = pcall(getgenv)
		if ok and type(g) == "table" then GENV = g end
	end
end

local startedAt = os.clock()
local running = true
local report

local function clip(s, n)
	s = tostring(s or "")
	n = n or 120
	if #s > n then return s:sub(1, n) .. "…" end
	return s
end

local function fullPath(i)
	local ok, p = pcall(function() return i:GetFullName() end)
	if ok and type(p) == "string" then return p end
	return "?"
end

local function getChar()
	local c = LP and LP.Character
	local hrp = c and c:FindFirstChild("HumanoidRootPart")
	local hum = c and c:FindFirstChildOfClass("Humanoid")
	return c, hrp, hum
end

local function getAttrSnapshot()
	local out = {}
	local ch, hrp, hum = getChar()
	local targets = {
		{ "Player", LP },
		{ "Character", ch },
		{ "Humanoid", hum },
		{ "HRP", hrp },
	}
	for _, pair in ipairs(targets) do
		local name, inst = pair[1], pair[2]
		if inst then
			pcall(function()
				for k, v in pairs(inst:GetAttributes()) do
					if type(v) ~= "function" and type(v) ~= "table" then
						out[#out + 1] = ("%s.%s = %s"):format(name, tostring(k), clip(tostring(v), 60))
					end
				end
			end)
		end
	end
	pcall(function()
		local ls = LP:FindFirstChild("leaderstats")
		if ls then
			for _, v in ipairs(ls:GetChildren()) do
				local ok, val = pcall(function() return v.Value end)
				if ok then out[#out + 1] = ("leaderstats.%s = %s"):format(tostring(v.Name), clip(tostring(val), 60)) end
			end
		end
	end)
	return out
end

local function describeArg(v, depth)
	depth = depth or 0
	local t = typeof(v)
	if t == "string" then return string.format("%q", clip(v, 80)) end
	if t == "number" or t == "boolean" or t == "nil" then return tostring(v) end
	if t == "Instance" then return fullPath(v) end
	if t == "Vector3" then return ("Vector3(%s, %s, %s)"):format(v.X, v.Y, v.Z) end
	if t == "CFrame" then
		local p = v.Position
		return ("CFrame(%s, %s, %s)"):format(p.X, p.Y, p.Z)
	end
	if t == "table" and depth < 2 then
		local parts = {}
		local n = 0
		for k, val in pairs(v) do
			n = n + 1
			if n > 8 then parts[#parts + 1] = "…"; break end
			parts[#parts + 1] = ("%s=%s"):format(tostring(k), describeArg(val, depth + 1))
		end
		return "{" .. table.concat(parts, ", ") .. "}"
	end
	return t
end

-- ---- remotes + spy ---------------------------------------------------------------
local remotes = {}
local calls = {}
local incoming = {}

local function collectRemotes()
	remotes = {}
	pcall(function()
		for _, d in ipairs(RS:GetDescendants()) do
			local ok, cls = pcall(function() return d.ClassName end)
			if ok and (cls == "RemoteEvent" or cls == "RemoteFunction" or cls == "UnreliableRemoteEvent") then
				remotes[#remotes + 1] = { inst = d, class = cls, path = fullPath(d) }
			end
		end
	end)
	for _, r in ipairs(remotes) do
		if r.class ~= "RemoteFunction" then
			pcall(function()
				r.inst.OnClientEvent:Connect(function(...)
					if #incoming < 80 then
						incoming[#incoming + 1] = { t = os.clock(), path = r.path, args = table.pack(...) }
					end
				end)
			end)
		end
	end
end

local function addCall(r, method, pack)
	if #calls >= CONFIG.RemoteLogCap then return end
	local parts = {}
	for i = 1, math.min(pack and pack.n or 0, 8) do
		parts[#parts + 1] = describeArg(pack[i])
	end
	calls[#calls + 1] = {
		t = os.clock(),
		method = method,
		path = fullPath(r),
		args = table.concat(parts, ", "),
	}
end

local oldNamecall, hooked = nil, false
local function hookRemotes()
	local getMethod = GENV.getnamecallmethod
	local hookMeta = GENV.hookmetamethod
	if type(hookMeta) ~= "function" or type(getMethod) ~= "function" then return end
	local ok, result = pcall(function()
		return hookMeta(game, "__namecall", function(self, ...)
			local method = getMethod()
			if method == "FireServer" or method == "InvokeServer" or method == "Fire" or method == "Invoke" then
				pcall(addCall, self, method, table.pack(...))
			end
			return oldNamecall(self, ...)
		end)
	end)
	if ok then
		oldNamecall = result
		hooked = true
	end
end

-- ---- timeline: position jumps, walkspeed, states -----------------------------------
local events = {}
local samples = { hrp = 0, jumps = 0, speedChanges = 0 }
local lastPos, lastSpeed, lastHip, lastState = nil, nil, nil, nil

local function lastCallBefore(t, window)
	window = window or 1.2
	local pick = nil
	for i = #calls, 1, -1 do
		local c = calls[i]
		if c.t <= t and t - c.t <= window then pick = c; break end
	end
	return pick
end

local function addEvent(kind, text, extra)
	if #events >= 90 then return end
	events[#events + 1] = {
		t = os.clock(),
		kind = kind,
		text = text,
		lag = extra and extra.lag or nil,
		call = extra and extra.call or nil,
	}
end

local function sampleStep()
	local _, hrp, hum = getChar()
	if not hrp or not hum then
		lastPos = nil
		return
	end
	pcall(function()
		local p = hrp.Position
		if lastPos then
			local d = (p - lastPos).Magnitude
			if d > CONFIG.SnapJumpStuds then
				samples.jumps = samples.jumps + 1
				local now = os.clock()
				local call = lastCallBefore(now, 1.2)
				addEvent("JUMP", ("teleported %s studs in one step (%s → %s)"):format(
					clip(string.format("%.1f", d), 8),
					clip(string.format("%.1f, %.1f, %.1f", lastPos.X, lastPos.Y, lastPos.Z), 32),
					clip(string.format("%.1f, %.1f, %.1f", p.X, p.Y, p.Z), 32)), { call = call })
			end
		end
		lastPos = p
		samples.hrp = samples.hrp + 1
	end)
	pcall(function()
		local ws = tonumber(hum.WalkSpeed) or 0
		if lastSpeed and math.abs(ws - lastSpeed) > CONFIG.SpeedChange then
			samples.speedChanges = samples.speedChanges + 1
			addEvent("SPEED", ("WalkSpeed %s → %s"):format(clip(string.format("%.2f", lastSpeed), 8), clip(string.format("%.2f", ws), 8)),
				{ call = lastCallBefore(os.clock(), 1.2) })
		end
		lastSpeed = ws
	end)
	pcall(function()
		local hh = tonumber(hum.HipHeight) or 0
		if lastHip and math.abs(hh - lastHip) > 0.2 then
			addEvent("HIP", ("HipHeight %s → %s"):format(tostring(lastHip), tostring(hh)), { call = lastCallBefore(os.clock(), 1.2) })
		end
		lastHip = hh
	end)
	pcall(function()
		local st = tostring(hum:GetState())
		if lastState and st ~= lastState then
			addEvent("STATE", ("humanoid state %s → %s"):format(lastState, st))
		end
		lastState = st
	end)
end

-- ---- static scans ----------------------------------------------------------------
local function scanHud()
	local out = {}
	pcall(function()
		local pg = LP:FindFirstChild("PlayerGui")
		if not pg then return end
		for _, d in ipairs(pg:GetDescendants()) do
			local ok, isB = pcall(function() return d:IsA("GuiButton") end)
			if ok and isB then
				local hay = ""
				pcall(function() hay = tostring(d.Name):lower() end)
				pcall(function() if type(d.Text) == "string" then hay = hay .. " " .. d.Text:lower() end end)
				for _, word in ipairs({ "slow mode", "slow", "speed potion", "potion", "x2", "x3", "treadmill", "speed" }) do
					if hay:find(word, 1, true) then
						local vis = true
						pcall(function() vis = d.Visible ~= false end)
						if #out < 40 then
							out[#out + 1] = ("%s | %s | visible=%s"):format(fullPath(d), clip(hay, 90), tostring(vis))
						end
						break
					end
				end
			end
		end
	end)
	return out
end

local function scanScripts()
	local hits = {}
	local scripts = {}
	local seen = {}
	local function addScript(inst)
		if not inst or seen[inst] then return end
		seen[inst] = true
		pcall(function()
			if #scripts >= CONFIG.MaxScripts then return end
			local cls = inst.ClassName
			if cls == "LocalScript" or cls == "ModuleScript" or cls == "Script" then
				scripts[#scripts + 1] = inst
			end
		end)
	end
	pcall(function()
		for _, d in ipairs(LP:GetDescendants()) do addScript(d) end
	end)
	pcall(function()
		for _, d in ipairs(RS:GetDescendants()) do addScript(d) end
	end)
	pcall(function()
		for _, d in ipairs(workspace:GetDescendants()) do
			if d:IsA("LocalScript") or d:IsA("ModuleScript") then addScript(d) end
		end
	end)
	local words = { "magnitude", "distance", "speed", "walkspeed", "teleport", "cframe", "snap", "anti",
		"exploit", "detect", "velocity", "position", "heartbeat", "renderstepped", "kick", "ban", "maxspeed", "studs" }
	local decompile = GENV.decompile
	local unreadable = {}
	for _, s in ipairs(scripts) do
		if #hits < CONFIG.ScriptHitCap then
			local src = nil
			if type(decompile) == "function" then
				local ok, code = pcall(decompile, s)
				if ok and type(code) == "string" and #code > 0 then src = code end
			end
			if src then
				local lineNo = 0
				for line in string.gmatch(src, "[^\n]+") do
					lineNo = lineNo + 1
					local lower = string.lower(line)
					for _, w in ipairs(words) do
						if string.find(lower, w, 1, true) then
							if #hits < CONFIG.ScriptHitCap then
								hits[#hits + 1] = ("%s:%d — %s"):format(fullPath(s), lineNo, clip(line, CONFIG.LineCap))
							end
							break
						end
					end
					if #hits >= CONFIG.ScriptHitCap then break end
				end
			else
				if #unreadable < 12 then unreadable[#unreadable + 1] = fullPath(s) end
			end
		end
	end
	return hits, unreadable, #scripts
end

-- ---- start -----------------------------------------------------------------------
collectRemotes()
hookRemotes()
local attrLines = getAttrSnapshot()
local hudLines = scanHud()
local scriptHits, unreadable, scriptCount = scanScripts()
local remoteLines = {}
for _, r in ipairs(remotes) do
	remoteLines[#remoteLines + 1] = ("%s (%s)"):format(r.path, r.class)
end

local loopThread = coroutine.create(function()
	while running and os.clock() - startedAt < DURATION do
		pcall(sampleStep)
		task.wait(CONFIG.SampleInterval)
	end
end)
task.spawn(loopThread)

-- ---- report ----------------------------------------------------------------------
report = function()
	running = false
	pcall(function() task.cancel(loopThread) end)
	if hooked and oldNamecall then
		pcall(function() GENV.hookmetamethod(game, "__namecall", oldNamecall) end)
		hooked = false
	end
	local _, hrp, hum = getChar()
	local lines = {}
	local function add(s) lines[#lines + 1] = s end
	local t = startedAt
	local dt = os.clock() - t
	local jobId = "?"
	pcall(function() jobId = tostring(game.JobId) end)
	add("=== BYPASS SCANNER REPORT ===")
	add(("placeId=%s jobId=%s"):format(tostring(game.PlaceId), jobId))
	add(("watched=%.0fs · hrp samples=%d · jumps=%d · speed changes=%d · remote calls=%d · incoming=%d"):format(
		dt, samples.hrp, samples.jumps, samples.speedChanges, #calls, #incoming))
	add("")
	add("--- CHARACTER NOW ---")
	if hum then
		pcall(function()
			add(("WalkSpeed=%s JumpPower=%s JumpHeight=%s HipHeight=%s Health=%s MaxHealth=%s"):format(
				tostring(hum.WalkSpeed), tostring(hum.JumpPower), tostring(hum.JumpHeight), tostring(hum.HipHeight),
				tostring(hum.Health), tostring(hum.MaxHealth)))
		end)
		pcall(function() add("State=" .. tostring(hum:GetState()) .. " PlatformStand=" .. tostring(hum.PlatformStand) .. " AutoRotate=" .. tostring(hum.AutoRotate)) end)
	end
	if hrp then
		pcall(function()
			local owner = "?"
			pcall(function() owner = tostring(hrp:GetNetworkOwner()) end)
			add(("HRP pos=%.1f,%.1f,%.1f · networkOwner=%s"):format(hrp.Position.X, hrp.Position.Y, hrp.Position.Z, owner))
		end)
		pcall(function() add(("HRP velocity=%.1f,%.1f,%.1f · anchored=%s"):format(
			hrp.AssemblyLinearVelocity.X, hrp.AssemblyLinearVelocity.Y, hrp.AssemblyLinearVelocity.Z, tostring(hrp.Anchored))) end)
	end
	pcall(function()
		local ping = LP:GetNetworkPing()
		add(("ping=%.0f ms"):format((tonumber(ping) or 0) * 1000))
	end)
	add("")
	add("--- LEADERSTATS / ATTRIBUTES ---")
	for _, l in ipairs(attrLines) do add("  " .. l) end
	add("")
	add("--- HUD SPEED / SLOW MODE BUTTONS ---")
	for _, l in ipairs(hudLines) do add("  " .. l) end
	add("")
	add("--- TIMELINE (jumps / speed / state changes) ---")
	for _, e in ipairs(events) do
		local extra = ""
		if e.call then
			extra = ("  ⟶ before: %s(%s) %s"):format(e.call.method, e.call.path, clip(e.call.args, 90))
		end
		add(("  +%6.2fs %-5s %s%s"):format(e.t - t, e.kind, e.text, extra))
	end
	if #events == 0 then add("  (no jumps or speed changes seen)") end
	add("")
	add("--- SERVER → CLIENT CALLS ---")
	for _, c in ipairs(incoming) do
		local parts = {}
		for i = 1, math.min(c.args.n, 6) do parts[#parts + 1] = describeArg(c.args[i]) end
		add(("  +%6.2fs %s(%s)"):format(c.t - t, c.path, clip(table.concat(parts, ", "), 110)))
	end
	if #incoming == 0 then add("  (none)") end
	add("")
	add("--- CLIENT → SERVER CALLS ---")
	for _, c in ipairs(calls) do
		add(("  +%6.2fs %s %s(%s)"):format(c.t - t, c.method, c.path, clip(c.args, 110)))
	end
	if #calls == 0 then add("  (none — no remote was fired in this window)") end
	add("")
	add("--- REMOTES ---")
	for _, l in ipairs(remoteLines) do add("  " .. l) end
	add("")
	add(("--- SCRIPT SOURCE HITS (%d hit cap, %d scripts read) ---"):format(CONFIG.ScriptHitCap, scriptCount))
	for _, l in ipairs(scriptHits) do add("  " .. l) end
	if #unreadable > 0 then
		add("  unreadable (no decompile): " .. table.concat(unreadable, " · "))
	end
	add("=== END BYPASS SCANNER REPORT ===")
	local text = table.concat(lines, "\n")
	pcall(function() setclipboard(text) end)
	pcall(function() writefile("bypass_scan_report.txt", text) end)
	local printFn = GENV.print or print
	pcall(printFn, text)
	return text
end

GENV.BypassScan = {
	stop = function()
		running = false
		pcall(function() task.cancel(loopThread) end)
	end,
	report = report,
	startedAt = startedAt,
}

task.delay(DURATION, function()
	if GENV.BypassScan and running then
		pcall(report)
	end
end)

pcall(function()
	local printFn = GENV.print or print
	printFn("[BypassScanner] watching for 90s — walk around / trigger a snap-back. It copies the report at the end. _G.BypassScan.stop() ends it early.")
end)
