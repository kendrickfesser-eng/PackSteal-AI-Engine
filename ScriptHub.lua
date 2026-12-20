--[[
	VPZ HUB — mobile-friendly game scanner (Roblox executor script)
	================================================================
	One file. Runs in Delta, Solara, Wave, Xeno and any executor.

	Run:
	  loadstring(game:HttpGet("https://raw.githubusercontent.com/kendrickfesser-eng/PackSteal-AI-Engine/main/ScriptHub.lua"))()

	Inside (one tab — the scanner):
	  • DataModel walk + getinstances() memory sweep → every RemoteEvent,
	    RemoteFunction, UnreliableRemoteEvent, BindableEvent, BindableFunction
	  • Bypass probe: executor API (hookmetamethod, sethiddenproperty,
	    setthreadidentity, firesignal, fireproximityprompt, …), game
	    metatable, client listeners per remote, prompts / click detectors /
	    touch transmitters, hot remote names, check scripts
	  • Bottom live console: timestamped activity + live clock
	  • COPY copies the full report to the clipboard (paste it back for analysis)
	  • Mobile: window fits the viewport, touch drag, big buttons, a VPZ
	    bubble brings the window back when minimized. RightControl toggles.

	Console: _G.VPZ.show() / hide() / toggle() / rescan() / copy() / report()
]]

-- ============================================================
-- 1. LOOK — one dark terminal palette (no settings, no themes)
-- ============================================================
local COLOR = {
	bg = Color3.fromRGB(8, 10, 12),
	panel = Color3.fromRGB(12, 15, 18),
	surface = Color3.fromRGB(16, 20, 24),
	raised = Color3.fromRGB(23, 28, 34),
	line = Color3.fromRGB(31, 38, 46),
	text = Color3.fromRGB(228, 236, 242),
	muted = Color3.fromRGB(120, 136, 148),
	dim = Color3.fromRGB(78, 92, 102),
	green = Color3.fromRGB(116, 255, 154),
	cyan = Color3.fromRGB(108, 228, 255),
	amber = Color3.fromRGB(255, 205, 92),
	red = Color3.fromRGB(255, 108, 108),
	accent = Color3.fromRGB(170, 140, 255),
}

-- Base design size; fitWindow() zooms the whole window to the viewport
local BASE_W = 420
local BASE_H = 440
local TOP_H = 40
local TABS_H = 34
local STATS_H = 42
local CONSOLE_H = 100
local FOOT = 8
local LIST_Y = TOP_H + TABS_H + STATS_H + 4      -- 120
local CONSOLE_Y = BASE_H - FOOT - CONSOLE_H      -- 332
local LIST_H = CONSOLE_Y - LIST_Y - 6            -- 206
local CARD_W = 400

-- ============================================================
-- 2. ENVIRONMENT — executor-safe helpers
-- ============================================================
local function getEnv()
	if type(getgenv) == "function" then
		local ok, env = pcall(getgenv)
		if ok and type(env) == "table" then return env end
	end
	return _G
end
local GENV = getEnv()

local function getFn(name)
	local fn = GENV[name]
	if type(fn) ~= "function" then fn = _G[name] end
	if type(fn) == "function" then return fn end
	return nil
end

local function hasFn(name)
	return getFn(name) ~= nil
end

local function copyText(txt)
	if type(txt) ~= "string" or #txt == 0 then return false end
	local fn = getFn("setclipboard")
	if fn and pcall(fn, txt) then return true end
	if type(writeclipboard) == "function" and pcall(writeclipboard, txt) then return true end
	if type(toclipboard) == "function" and pcall(toclipboard, txt) then return true end
	return false
end

local services = {}
local function service(name)
	local found = services[name]
	if not found then
		found = game:GetService(name)
		services[name] = found
	end
	return found
end

local Players = service("Players")
local TweenService = service("TweenService")
local UserInputService = service("UserInputService")
local LP = Players.LocalPlayer

local function fmt(n)
	local s = tostring(math.floor(tonumber(n) or 0))
	local out = s:reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "")
	return out
end

local function fmtSec(dt)
	dt = tonumber(dt) or 0
	if dt < 1 then return string.format("%.2fs", dt) end
	return string.format("%.1fs", dt)
end

local function shortJob()
	local ok, id = pcall(function() return tostring(game.JobId) end)
	if ok and type(id) == "string" and #id > 0 then return id:sub(1, 8) end
	return "local"
end

-- ============================================================
-- 3. SCANNER — data collection only (no UI here)
-- ============================================================
local REMOTE_TAG = {
	RemoteEvent = "REMOTE",
	RemoteFunction = "FUNC",
	UnreliableRemoteEvent = "UNREL",
	BindableEvent = "BIND",
	BindableFunction = "BFN",
}

local HOT_WORDS = {
	"admin", "kick", "ban", "give", "reward", "cash", "coin", "money", "buy",
	"purchase", "claim", "redeem", "steal", "win", "spin", "daily", "chest",
	"crate", "gift", "verify", "auth", "key", "unlock", "grant", "command",
	"cmd", "shop", "gem", "gold", "egg", "pet", "trade", "sell", "pass",
	"level", "xp", "robux", "donate", "promo", "code",
}

local CHECK_WORDS = {
	"anti", "check", "guard", "shield", "detect", "protect", "secure",
	"verify", "admin", "staff", "sanity", "watch", "audit", "validate",
	"filter", "monitor", "kick", "ban",
}

local API_PROBES = {
	{ "hookmetamethod", "hook __namecall / __index in game methods" },
	{ "hookfunction", "swap game functions and C closures" },
	{ "checkcaller", "tell game code apart from your hooks" },
	{ "getnamecallmethod", "read the current __namecall method" },
	{ "getrawmetatable", "reach game.__index / __namecall table" },
	{ "setrawmetatable", "write game metatable fields" },
	{ "setreadonly", "unlock readonly tables" },
	{ "sethiddenproperty", "write hidden / server-side properties" },
	{ "gethiddenproperty", "read hidden / server-side properties" },
	{ "setthreadidentity", "raise thread identity — pass identity checks" },
	{ "getthreadidentity", "read thread identity" },
	{ "setidentity", "old-style identity spoof" },
	{ "getconnections", "list event connections (firesignal targets)" },
	{ "firesignal", "run client event handlers without the server" },
	{ "fireproximityprompt", "trigger prompts from any distance" },
	{ "fireclickdetector", "trigger click detectors without clicking" },
	{ "firetouchinterest", "send touch begin / end (touch bypass)" },
	{ "getgc", "sweep the GC for closures and tables" },
	{ "getinstances", "memory sweep for hidden instances" },
	{ "getnilinstances", "list nil-parented instances" },
	{ "getloadedmodules", "list loaded ModuleScripts" },
	{ "getscripts", "list loaded scripts (find checks)" },
	{ "getcallingscript", "see which script called your hook" },
	{ "cloneref", "bypass reference equality checks" },
	{ "gethui", "hidden GUI parent (coreui / gethui)" },
	{ "getgenv", "shared executor env" },
	{ "setclipboard", "copy text to the clipboard" },
	{ "queue_on_teleport", "run code after a teleport" },
	{ "decompile", "read script source (find check logic)" },
	{ "getscriptbytecode", "raw bytecode of a script" },
	{ "request", "HTTP requests (web checks, key systems)" },
}

local function newScan()
	return {
		remotes = {},
		prompts = {},
		clickers = {},
		checkScripts = {},
		checkSeen = {},
		bypass = {},
		touches = 0,
		nodes = 0,
		extraNodes = 0,
		apiOn = 0,
		listenerRemotes = 0,
		listenerTotal = 0,
		hotCount = 0,
		outsideCount = 0,
		executor = "unknown",
		identity = nil,
		startedAt = os.clock(),
		endedAt = nil,
		elapsed = nil,
	}
end

local function pushFinding(scan, title, detail, state)
	scan.bypass[#scan.bypass + 1] = {
		title = tostring(title),
		detail = tostring(detail or ""),
		state = state or "info",
	}
end

local function countGood(scan)
	local n = 0
	for _, f in ipairs(scan.bypass) do
		if f.state == "on" then n = n + 1 end
	end
	return n
end

local function isInteresting(r)
	return r.hot == true or r.outside == true or (r.listeners or 0) > 0
end

local function fullPath(inst)
	local ok, name = pcall(function() return inst:GetFullName() end)
	if ok and type(name) == "string" and #name > 0 then return name end
	local okN, plain = pcall(function() return tostring(inst.Name) end)
	if okN and type(plain) == "string" then return plain end
	return "?"
end

local function listenersFor(inst, class)
	if type(getconnections) ~= "function" then return nil end
	local count = nil
	pcall(function()
		local signal = nil
		if class == "RemoteEvent" or class == "UnreliableRemoteEvent" then
			signal = inst.OnClientEvent
		elseif class == "RemoteFunction" then
			signal = inst.OnClientInvoke
		elseif class == "BindableEvent" then
			signal = inst.Event
		elseif class == "BindableFunction" then
			signal = inst.OnInvoke
		end
		if signal then
			local conns = getconnections(signal)
			if type(conns) == "table" then count = #conns end
		end
	end)
	return count
end

local function hotWordFor(name)
	local lower = tostring(name or ""):lower()
	for _, word in ipairs(HOT_WORDS) do
		if lower:find(word, 1, true) then return word end
	end
	return nil
end

local function isCheckName(name)
	local lower = tostring(name or ""):lower()
	for _, word in ipairs(CHECK_WORDS) do
		if lower:find(word, 1, true) then return word end
	end
	return nil
end

local function addRemote(scan, inst, outside, class)
	class = class or "RemoteEvent"
	local name = "?"
	pcall(function() name = tostring(inst.Name) end)
	local path = "?"
	if outside then
		path = name .. "  (outside DataModel)"
	else
		path = fullPath(inst)
	end
	local parentClass = "nil"
	pcall(function()
		local parent = inst.Parent
		if parent then parentClass = tostring(parent.ClassName) end
	end)
	local hotWord = hotWordFor(name)
	scan.remotes[#scan.remotes + 1] = {
		class = class,
		name = name,
		path = path,
		parentClass = parentClass,
		listeners = listenersFor(inst, class),
		outside = outside == true,
		hot = hotWord ~= nil,
		hotWord = hotWord,
	}
end

local function addPrompt(scan, inst)
	local p = { path = fullPath(inst), action = "", object = "", hold = 0, dist = 0, enabled = false }
	pcall(function()
		p.action = tostring(inst.ActionText)
		p.object = tostring(inst.ObjectText)
		p.hold = tonumber(inst.HoldDuration) or 0
		p.dist = tonumber(inst.MaxActivationDistance) or 0
		p.enabled = inst.Enabled == true
	end)
	scan.prompts[#scan.prompts + 1] = p
end

local function addClicker(scan, inst)
	local c = { path = fullPath(inst), dist = 0 }
	pcall(function() c.dist = tonumber(inst.MaxActivationDistance) or 0 end)
	scan.clickers[#scan.clickers + 1] = c
end

local function addCheckScript(scan, path, name)
	local key = tostring(path)
	if scan.checkSeen[key] then return end
	scan.checkSeen[key] = true
	scan.checkScripts[#scan.checkScripts + 1] = { path = key, name = tostring(name or "?") }
end

local function readExecutor()
	local ex = "unknown"
	local identify = getFn("identifyexecutor")
	if identify then
		local ok, a = pcall(identify)
		if ok and a ~= nil then ex = tostring(a) end
	elseif type(identifyexecutor) == "function" then
		local ok, a = pcall(identifyexecutor)
		if ok and a ~= nil then ex = tostring(a) end
	elseif type(getexecutorname) == "function" then
		local ok, a = pcall(getexecutorname)
		if ok and a ~= nil then ex = tostring(a) end
	end
	local id = nil
	local names = { "getthreadidentity", "getidentity" }
	for _, n in ipairs(names) do
		local fn = getFn(n)
		if fn then
			local ok, v = pcall(fn)
			if ok and v ~= nil then id = v break end
		end
	end
	return ex, id
end

local function scanTree(scan, log)
	local descendants
	local ok = pcall(function() descendants = game:GetDescendants() end)
	if not ok or type(descendants) ~= "table" then
		descendants = {}
		local stack = { game }
		while #stack > 0 do
			local node = table.remove(stack)
			descendants[#descendants + 1] = node
			local okK, kids = pcall(function() return node:GetChildren() end)
			if okK and type(kids) == "table" then
				for i = 1, #kids do stack[#stack + 1] = kids[i] end
			end
		end
	end
	scan.nodes = #descendants
	for i = 1, #descendants do
		local inst = descendants[i]
		local okC, class = pcall(function() return inst.ClassName end)
		if okC and type(class) == "string" then
			if REMOTE_TAG[class] then
				addRemote(scan, inst, false, class)
			elseif class == "ProximityPrompt" then
				addPrompt(scan, inst)
			elseif class == "ClickDetector" then
				addClicker(scan, inst)
			elseif class == "TouchTransmitter" then
				scan.touches = scan.touches + 1
			elseif class == "Script" or class == "LocalScript" or class == "ModuleScript" then
				local okN, name = pcall(function() return tostring(inst.Name) end)
				if okN and isCheckName(name) then
					addCheckScript(scan, fullPath(inst), name)
				end
			end
		end
		if i % 4000 == 0 then
			task.wait()
			if log and i % 12000 == 0 then
				log(("walk %s / %s …"):format(fmt(i), fmt(scan.nodes)), "dim")
			end
		end
	end
	if log then
		log(("DataModel · %s instances · %d remotes · %d prompts"):format(fmt(scan.nodes), #scan.remotes, #scan.prompts), "cyan")
	end
end

local function scanMemory(scan, log)
	local fetch = getFn("getinstances")
	if not fetch then
		if log then log("getinstances · missing (tree scan only)", "dim") end
		pushFinding(scan, "memory sweep", "getinstances missing — DataModel tree only", "off")
		return
	end
	local ok, all = pcall(fetch)
	if not ok or type(all) ~= "table" then
		if log then log("getinstances · failed", "red") end
		pushFinding(scan, "memory sweep", "getinstances() failed", "off")
		return
	end
	scan.extraNodes = #all
	local found = 0
	for i = 1, #all do
		local inst = all[i]
		local okC, class = pcall(function() return inst.ClassName end)
		if okC and type(class) == "string" and REMOTE_TAG[class] then
			local inside = false
			pcall(function() inside = inst:IsDescendantOf(game) == true end)
			if not inside then
				addRemote(scan, inst, true, class)
				found = found + 1
			end
		end
		if i % 4000 == 0 then task.wait() end
	end
	scan.outsideCount = found
	if log then
		log(("getinstances · %s in memory · %d remotes outside the tree"):format(fmt(#all), found), found > 0 and "amber" or "muted")
	end
end

local function probeInteraction(scan, log)
	local promptFn = hasFn("fireproximityprompt")
	local clickFn = hasFn("fireclickdetector")
	local touchFn = hasFn("firetouchinterest")

	if #scan.prompts > 0 then
		pushFinding(scan, "proximity prompts",
			("%d found · fireproximityprompt %s"):format(#scan.prompts, promptFn and "ready" or "missing"),
			promptFn and "on" or "off")
	else
		pushFinding(scan, "proximity prompts", "none in the player's view", "info")
	end

	if #scan.clickers > 0 then
		pushFinding(scan, "click detectors",
			("%d found · fireclickdetector %s"):format(#scan.clickers, clickFn and "ready" or "missing"),
			clickFn and "on" or "off")
	else
		pushFinding(scan, "click detectors", "none in the player's view", "info")
	end

	if (scan.touches or 0) > 0 then
		pushFinding(scan, "touch transmitters",
			("%s found · firetouchinterest %s"):format(fmt(scan.touches), touchFn and "ready" or "missing"),
			touchFn and "on" or "off")
	else
		pushFinding(scan, "touch transmitters", "none in the player's view", "info")
	end

	if log then
		log(("interaction · %d prompts · %d clickers · %s touches"):format(#scan.prompts, #scan.clickers, fmt(scan.touches)), "cyan")
	end
end

local function probeTargets(scan, log)
	-- client-side event handlers per remote (firesignal target list)
	local withListeners, handlers = 0, 0
	for _, r in ipairs(scan.remotes) do
		local n = r.listeners or 0
		if n > 0 then
			withListeners = withListeners + 1
			handlers = handlers + n
		end
	end
	scan.listenerRemotes = withListeners
	scan.listenerTotal = handlers
	if hasFn("firesignal") then
		pushFinding(scan, "client listeners",
			withListeners > 0
				and ("%d remotes · %d handlers — firesignal targets"):format(withListeners, handlers)
				or "0 handlers on remotes — firesignal has no targets yet",
			withListeners > 0 and "on" or "info")
	else
		pushFinding(scan, "client listeners",
			withListeners > 0
				and ("%d remotes · %d handlers (firesignal missing)"):format(withListeners, handlers)
				or "0 handlers found",
			withListeners > 0 and "info" or "info")
	end
	if log then
		log(("listeners · %d remotes with client handlers (%d total)"):format(withListeners, handlers), withListeners > 0 and "cyan" or "muted")
	end

	-- remotes outside the DataModel (getinstances sweep)
	if hasFn("getinstances") then
		local outside = scan.outsideCount or 0
		pushFinding(scan, "outside DataModel",
			outside > 0
				and ("%d remotes exist only in memory — hidden surface"):format(outside)
				or "0 remotes outside the tree",
			outside > 0 and "on" or "info")
	end

	-- hot remote names
	local hotCount = 0
	for _, r in ipairs(scan.remotes) do
		if r.hot then hotCount = hotCount + 1 end
	end
	scan.hotCount = hotCount
	pushFinding(scan, "hot remotes",
		hotCount > 0
			and ("%d name-matched (give / kick / admin / shop / …)"):format(hotCount)
			or "none matched high-value names",
		"info")
	if log then
		log(("hot remotes · %d matched give/kick/admin/key/…"):format(hotCount), hotCount > 0 and "amber" or "muted")
	end

	-- scripts named like checks / anti-cheat
	if hasFn("getscripts") then
		local ok, list = pcall(getscripts)
		if ok and type(list) == "table" then
			for _, s in ipairs(list) do
				local okN, name = pcall(function() return tostring(s.Name) end)
				if okN and isCheckName(name) then
					local okP, path = pcall(function() return s:GetFullName() end)
					addCheckScript(scan, (okP and type(path) == "string") and path or name, name)
				end
			end
		end
	end
	local checks = scan.checkScripts
	if #checks > 0 then
		local names = {}
		for i = 1, math.min(#checks, 3) do
			names[i] = checks[i].name
		end
		pushFinding(scan, "check scripts",
			("%d named like checks: %s%s"):format(#checks, table.concat(names, ", "), #checks > 3 and ", …" or ""),
			"info")
	else
		pushFinding(scan, "check scripts", "no script names matched anti-cheat words", "info")
	end
	if log then
		log(("check scripts · %d named like checks"):format(#checks), #checks > 0 and "amber" or "muted")
	end
end

local function probeMetatable(scan, log)
	local getraw = getFn("getrawmetatable")
	if not getraw then
		pushFinding(scan, "game metatable", "getrawmetatable missing — no __namecall hook exposed", "off")
		return
	end
	local ok, mt = pcall(getraw, game)
	if not ok or not mt then
		pushFinding(scan, "game metatable", "getrawmetatable(game) failed", "off")
		return
	end
	local ro = nil
	local isro = getFn("isreadonly")
	if isro then
		local okR, r = pcall(isro, mt)
		if okR then ro = r end
	end
	if ro == false then
		pushFinding(scan, "game metatable", "writable — direct __namecall / __index hook", "on")
		if log then log("game metatable · writable", "green") end
	elseif ro == true then
		pushFinding(scan, "game metatable", "readonly — hook through hookmetamethod", "on")
		if log then log("game metatable · readonly", "green") end
	else
		pushFinding(scan, "game metatable", "found — hook through hookmetamethod", "on")
		if log then log("game metatable · found", "green") end
	end
end

local function probeFunctions(scan, log)
	local available, missing = 0, {}
	for _, probe in ipairs(API_PROBES) do
		local name = probe[1]
		if hasFn(name) then
			available = available + 1
			pushFinding(scan, name, probe[2], "on")
		else
			missing[#missing + 1] = name
		end
	end
	scan.apiOn = available
	if #missing > 0 then
		local shown = {}
		for i = 1, math.min(#missing, 8) do
			shown[i] = missing[i]
		end
		if #missing > 8 then
			shown[#shown + 1] = "+" .. tostring(#missing - 8)
		end
		pushFinding(scan, "missing api", table.concat(shown, " "), "off")
	end
	if log then
		log(("api · %d/%d bypass functions available"):format(available, #API_PROBES), available > 0 and "green" or "muted")
	end
end

-- Runs the whole scan; onPhase (optional) lets the UI refresh between phases.
local function scanGame(scan, log, onPhase)
	local phase = function()
		if onPhase then onPhase() end
	end

	local ex, id = readExecutor()
	scan.executor = ex
	scan.identity = id
	pushFinding(scan, "executor", tostring(ex) .. " · identity " .. tostring(id ~= nil and id or "?"), "info")
	if log then log("executor " .. tostring(ex) .. " · identity " .. tostring(id ~= nil and id or "?"), "accent") end
	task.wait()

	if log then log("walking DataModel …", "cyan") end
	task.wait()
	scanTree(scan, log)
	phase()

	if log then log("memory sweep · getinstances", "cyan") end
	task.wait()
	scanMemory(scan, log)
	phase()

	if log then log("probing bypass surface …", "cyan") end
	task.wait()
	probeInteraction(scan, log)
	probeTargets(scan, log)
	probeMetatable(scan, log)
	probeFunctions(scan, log)
	phase()
end

local function buildReport(scan)
	local lines = {}
	local add = function(line) lines[#lines + 1] = line end

	add("=== VPZ HUB SCAN REPORT ===")
	add(("place=%s  job=%s  time=%s"):format(tostring(game.PlaceId), tostring(game.JobId), os.date("%Y-%m-%d %H:%M:%S")))
	add(("executor=%s  identity=%s"):format(tostring(scan.executor or "?"), tostring(scan.identity ~= nil and scan.identity or "?")))
	add(("instances=%d  remotes=%d  prompts=%d  clickers=%d  touches=%d  bypass_on=%d  scan=%s"):format(
		(scan.nodes or 0) + (scan.extraNodes or 0), #scan.remotes, #scan.prompts, #scan.clickers,
		scan.touches or 0, countGood(scan), fmtSec(scan.elapsed or 0)))

	add("")
	add(("-- BYPASS (%d) --"):format(#scan.bypass))
	for _, f in ipairs(scan.bypass) do
		local mark = "+"
		if f.state == "off" then
			mark = "-"
		elseif f.state == "info" then
			mark = "~"
		end
		add(("%s %s | %s"):format(mark, f.title, f.detail))
	end

	add("")
	add(("-- REMOTES (%d) --"):format(#scan.remotes))
	for i, r in ipairs(scan.remotes) do
		if i > 400 then
			add(("... +%d more"):format(#scan.remotes - 400))
			break
		end
		local flags = {}
		if r.outside then flags[#flags + 1] = "OUTSIDE" end
		if r.hot then flags[#flags + 1] = "HOT:" .. tostring(r.hotWord or "?") end
		if r.listeners then flags[#flags + 1] = "listeners=" .. tostring(r.listeners) end
		add(("[%s] %s | parent=%s | %s"):format(
			r.class, r.path, tostring(r.parentClass), #flags > 0 and table.concat(flags, " ") or "-"))
	end

	add("")
	add(("-- INTERACTIONS · prompts=%d clickers=%d touches=%d --"):format(#scan.prompts, #scan.clickers, scan.touches or 0))
	for i, p in ipairs(scan.prompts) do
		if i > 40 then
			add(("... +%d more prompts"):format(#scan.prompts - 40))
			break
		end
		add(("[prompt] %s | %s / %s | hold=%s dist=%s enabled=%s"):format(
			p.path, p.action, p.object, tostring(p.hold), tostring(p.dist), tostring(p.enabled)))
	end
	for i, c in ipairs(scan.clickers) do
		if i > 20 then
			add(("... +%d more clickers"):format(#scan.clickers - 20))
			break
		end
		add(("[click] %s | dist=%s"):format(c.path, tostring(c.dist)))
	end

	add("")
	add(("-- CHECK SCRIPTS (%d) --"):format(#scan.checkScripts))
	for i, s in ipairs(scan.checkScripts) do
		if i > 30 then
			add(("... +%d more"):format(#scan.checkScripts - 30))
			break
		end
		add(("[check] %s"):format(s.path))
	end

	add("")
	add(("-- HOT REMOTES (%d) --"):format(scan.hotCount or 0))
	local listed = 0
	for _, r in ipairs(scan.remotes) do
		if r.hot then
			listed = listed + 1
			if listed > 60 then break end
			add(("[hot] %s | %s | %s"):format(r.class, r.path, tostring(r.hotWord or "?")))
		end
	end
	if listed > 60 then add("... more in the REMOTES list") end

	add("=== END VPZ REPORT ===")
	return table.concat(lines, "\n")
end

-- ============================================================
-- 4. UI KIT
-- ============================================================
local function new(class, props)
	local obj = Instance.new(class)
	if props then
		for k, v in pairs(props) do
			obj[k] = v
		end
	end
	return obj
end

local function corner(obj, radius)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, radius or 8)
	c.Parent = obj
	return c
end

local function stroke(obj, color, thickness)
	local s = Instance.new("UIStroke")
	s.Thickness = thickness or 1
	s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	s.Color = color or COLOR.line
	s.Parent = obj
	return s
end

local function tween(obj, props, duration)
	local info = TweenInfo.new(duration or 0.14, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
	local tw = TweenService:Create(obj, info, props)
	tw:Play()
	return tw
end

local function autoCanvas(scroll, layout)
	local function update()
		scroll.CanvasSize = UDim2.new(0, scroll.AbsoluteSize.X, 0, layout.AbsoluteContentSize.Y)
	end
	layout:GetPropertyChangedSignal("AbsoluteContentSize"):Connect(update)
	scroll:GetPropertyChangedSignal("AbsoluteSize"):Connect(update)
	update()
	return update
end

-- ============================================================
-- 5. HUB — window, scanner tab, console, copy, input
-- ============================================================
local ui = {}
local connections = {}
local scanning = false
local api = nil
local keyCode = Enum.KeyCode.RightControl
local dragging = false
local dragStart = nil
local dragOrigin = nil

local function track(conn)
	connections[#connections + 1] = conn
	return conn
end

local function destroyHub()
	for _, conn in ipairs(connections) do
		pcall(function() conn:Disconnect() end)
	end
	connections = {}
	if ui.gui then
		pcall(function() ui.gui:Destroy() end)
	end
	ui = {}
	if api and GENV.VPZ == api then
		GENV.VPZ = nil
	end
end

-- ---- live console + status ----------------------------------------------
local function log(text, tone)
	local stamp = os.date("%H:%M:%S")
	local message = tostring(text or "")
	print(("[VPZ] %s %s"):format(stamp, message))
	if not ui.consoleList then return end

	local line = new("TextLabel", {
		Parent = ui.consoleList, Name = "Line",
		Size = UDim2.fromOffset(384, 16),
		BackgroundTransparency = 1,
		Font = Enum.Font.Code, TextSize = 12,
		Text = stamp .. "  " .. message,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextTruncate = Enum.TextTruncate.AtEnd,
		TextColor3 = COLOR[tone or "muted"] or COLOR.muted,
	})
	ui.logOrder = ui.logOrder + 1
	line.LayoutOrder = ui.logOrder
	ui.logLines[#ui.logLines + 1] = line
	while #ui.logLines > 80 do
		local old = table.remove(ui.logLines, 1)
		if old then old:Destroy() end
	end
	task.defer(function()
		if ui.console and ui.console.Parent then
			ui.console.CanvasPosition = Vector2.new(0, ui.consoleLayout.AbsoluteContentSize.Y)
		end
	end)
end

local function setStatus(text, tone)
	if not ui.statusPill then return end
	ui.statusPill.Text = tostring(text or "")
	ui.statusPill.TextColor3 = COLOR[tone or "muted"] or COLOR.muted
end

local function setLive(on)
	if not ui.liveDot then return end
	ui.liveDot.BackgroundColor3 = on and COLOR.green or COLOR.dim
	ui.liveLabel.Text = on and "LIVE" or "IDLE"
	ui.liveLabel.TextColor3 = on and COLOR.green or COLOR.dim
end

-- ---- stats + chips --------------------------------------------------------
local function updateStats()
	local scan = ui.scan
	if not scan then return end
	if ui.statRemotes then ui.statRemotes.Text = fmt(#scan.remotes) end
	if ui.statNodes then ui.statNodes.Text = fmt((scan.nodes or 0) + (scan.extraNodes or 0)) end
	if ui.statBypass then ui.statBypass.Text = fmt(countGood(scan)) end
	if ui.statTime and scan.elapsed ~= nil then ui.statTime.Text = fmtSec(scan.elapsed) end
end

local function styleChips()
	for key, chip in pairs(ui.chips or {}) do
		if key == ui.filter then
			chip.btn.BackgroundTransparency = 0
			chip.btn.BackgroundColor3 = COLOR.raised
			chip.btn.TextColor3 = COLOR.cyan
		else
			chip.btn.BackgroundTransparency = 1
			chip.btn.TextColor3 = COLOR.muted
		end
	end
end

local function updateChips()
	if not ui.chips then return end
	local counts = { remotes = 0, hot = 0, bypass = 0 }
	local scan = ui.scan
	if scan then
		counts.remotes = #scan.remotes
		counts.bypass = #scan.bypass
		local hotCount = 0
		for _, r in ipairs(scan.remotes) do
			if isInteresting(r) then hotCount = hotCount + 1 end
		end
		counts.hot = hotCount
	end
	for key, chip in pairs(ui.chips) do
		local text = chip.label .. " " .. fmt(counts[key] or 0)
		chip.btn.Text = text
		chip.btn.Size = UDim2.fromOffset(math.max(52, 18 + #text * 7), 26)
	end
end

-- ---- list rows ------------------------------------------------------------
local function addRemoteRow(r, order)
	local card = new("Frame", {
		Parent = ui.listView, Name = "Card", LayoutOrder = order,
		Size = UDim2.fromOffset(CARD_W, 44),
		BackgroundTransparency = 0, BorderSizePixel = 0,
		BackgroundColor3 = COLOR.surface,
	})
	corner(card, 8)
	local edge = COLOR.line
	if r.outside then
		edge = COLOR.cyan
	elseif r.hot then
		edge = COLOR.amber
	end
	stroke(card, edge, 1)

	local tag = REMOTE_TAG[r.class] or "REMOTE"
	local tagColor = COLOR.muted
	if r.class == "RemoteFunction" then
		tagColor = COLOR.amber
	elseif r.class == "RemoteEvent" then
		tagColor = COLOR.cyan
	elseif r.class == "UnreliableRemoteEvent" then
		tagColor = COLOR.accent
	end

	local tagLabel = new("TextLabel", {
		Parent = card,
		Position = UDim2.fromOffset(8, 7),
		Size = UDim2.fromOffset(46, 15),
		BackgroundTransparency = 0, BorderSizePixel = 0,
		BackgroundColor3 = COLOR.raised,
		Font = Enum.Font.Code, TextSize = 9,
		Text = tag, TextColor3 = tagColor,
	})
	corner(tagLabel, 4)

	local badges = {}
	if r.outside then badges[#badges + 1] = "OUT" end
	if r.hot then badges[#badges + 1] = "HOT" end
	if r.listeners then badges[#badges + 1] = "×" .. tostring(r.listeners) end
	local badgeText = #badges > 0 and table.concat(badges, " ") or ""

	local badgeLabel = new("TextLabel", {
		Parent = card,
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -8, 0, 7),
		Size = UDim2.fromOffset(86, 15),
		BackgroundTransparency = 1,
		Font = Enum.Font.Code, TextSize = 9,
		Text = badgeText,
		TextXAlignment = Enum.TextXAlignment.Right,
		TextColor3 = (r.outside and COLOR.cyan) or ((r.hot or (r.listeners or 0) > 0) and COLOR.amber) or COLOR.muted,
	})

	local nameLabel = new("TextLabel", {
		Parent = card,
		Position = UDim2.fromOffset(60, 6),
		Size = UDim2.fromOffset(CARD_W - 60 - 90, 17),
		BackgroundTransparency = 1,
		Font = Enum.Font.GothamSemibold, TextSize = 13,
		Text = tostring(r.name), TextXAlignment = Enum.TextXAlignment.Left,
		TextTruncate = Enum.TextTruncate.AtEnd,
		TextColor3 = COLOR.text,
	})

	local pathLabel = new("TextLabel", {
		Parent = card,
		Position = UDim2.fromOffset(8, 25),
		Size = UDim2.fromOffset(CARD_W - 16, 13),
		BackgroundTransparency = 1,
		Font = Enum.Font.Code, TextSize = 10,
		Text = tostring(r.path), TextXAlignment = Enum.TextXAlignment.Left,
		TextTruncate = Enum.TextTruncate.AtEnd,
		TextColor3 = COLOR.muted,
	})

	return card
end

local function addFindingRow(f, order)
	local card = new("Frame", {
		Parent = ui.listView, Name = "Card", LayoutOrder = order,
		Size = UDim2.fromOffset(CARD_W, 44),
		BackgroundTransparency = 0, BorderSizePixel = 0,
		BackgroundColor3 = COLOR.surface,
	})
	corner(card, 8)
	local edge = COLOR.line
	local tone = COLOR.muted
	if f.state == "on" then
		edge = COLOR.line
		tone = COLOR.green
	elseif f.state == "off" then
		edge = COLOR.line
		tone = COLOR.red
	else
		tone = COLOR.amber
	end
	stroke(card, edge, 1)

	local dot = new("Frame", {
		Parent = card,
		Position = UDim2.fromOffset(10, 19),
		Size = UDim2.fromOffset(6, 6),
		BackgroundTransparency = 0, BorderSizePixel = 0,
		BackgroundColor3 = tone,
	})
	corner(dot, 3)

	local title = new("TextLabel", {
		Parent = card,
		Position = UDim2.fromOffset(24, 5),
		Size = UDim2.fromOffset(CARD_W - 34, 17),
		BackgroundTransparency = 1,
		Font = Enum.Font.GothamSemibold, TextSize = 12,
		Text = tostring(f.title), TextXAlignment = Enum.TextXAlignment.Left,
		TextTruncate = Enum.TextTruncate.AtEnd,
		TextColor3 = f.state == "off" and COLOR.muted or COLOR.text,
	})

	local detail = new("TextLabel", {
		Parent = card,
		Position = UDim2.fromOffset(24, 24),
		Size = UDim2.fromOffset(CARD_W - 34, 13),
		BackgroundTransparency = 1,
		Font = Enum.Font.Code, TextSize = 10,
		Text = tostring(f.detail), TextXAlignment = Enum.TextXAlignment.Left,
		TextTruncate = Enum.TextTruncate.AtEnd,
		TextColor3 = tone,
	})

	return card
end

local function clearList()
	if not ui.listView then return end
	for _, child in ipairs(ui.listView:GetChildren()) do
		if child.Name == "Card" then child:Destroy() end
	end
end

local function rebuildList()
	if not ui.listView then return end
	clearList()
	local scan = ui.scan
	local order = 0
	local count = 0

	if scan then
		if ui.filter == "bypass" then
			for _, f in ipairs(scan.bypass) do
				order = order + 1
				addFindingRow(f, order)
				count = count + 1
			end
		else
			local list = scan.remotes
			if ui.filter == "hot" then
				list = {}
				for _, r in ipairs(scan.remotes) do
					if isInteresting(r) then list[#list + 1] = r end
				end
				table.sort(list, function(a, b)
					if a.outside ~= b.outside then return a.outside == true end
					local la, lb = a.listeners or -1, b.listeners or -1
					if la ~= lb then return la > lb end
					if a.hot ~= b.hot then return a.hot == true end
					return tostring(a.name) < tostring(b.name)
				end)
			end
			for _, r in ipairs(list) do
				order = order + 1
				addRemoteRow(r, order)
				count = count + 1
			end
		end
	end

	ui.emptyLabel.Visible = count == 0
	if count == 0 then
		if scanning then
			ui.emptyLabel.Text = "Scanning…"
		elseif scan and ui.filter == "bypass" then
			ui.emptyLabel.Text = "No bypass findings yet — press RESCAN."
		elseif scan and ui.filter == "hot" then
			ui.emptyLabel.Text = "No hot remotes. Try REMOTES for the full list."
		elseif scan then
			ui.emptyLabel.Text = "No remotes found in this game."
		else
			ui.emptyLabel.Text = "Press RESCAN to scan the game."
		end
	end
	ui.listView.CanvasPosition = Vector2.new(0, 0)
	if ui.updateListCanvas then task.defer(ui.updateListCanvas) end
end

local function refreshAll()
	updateStats()
	updateChips()
	rebuildList()
end

-- ---- copy report ----------------------------------------------------------
local function copyReport()
	if not ui.scan then return end
	local text = buildReport(ui.scan)
	if copyText(text) then
		log(("report copied · %s chars — paste it back"):format(fmt(#text)), "green")
	else
		log("clipboard failed — report printed to console", "red")
		print(text)
	end
	if ui.copyBtn then
		ui.copyBtn.Text = "COPIED"
		task.delay(1.4, function()
			if ui.copyBtn then ui.copyBtn.Text = "COPY" end
		end)
	end
end

-- ---- scan runner ----------------------------------------------------------
local function startScan()
	if scanning then return end
	scanning = true
	local scan = newScan()
	ui.scan = scan
	ui.filter = "remotes"
	styleChips()
	setStatus("SCANNING", "amber")
	setLive(true)
	log("scan start · place " .. tostring(game.PlaceId) .. " · job " .. shortJob(), "accent")
	refreshAll()

	task.spawn(function()
		local ok, err = pcall(function()
			scanGame(scan, log, refreshAll)
		end)
		scan.endedAt = os.clock()
		scan.elapsed = math.max(0, scan.endedAt - scan.startedAt)
		scanning = false
		if ok then
			setStatus("COMPLETE", "green")
			log(("scan done · %s · %d remotes · %d bypass"):format(fmtSec(scan.elapsed), #scan.remotes, countGood(scan)), "green")
		else
			setStatus("ERROR", "red")
			log("scan error · " .. tostring(err), "red")
		end
		setLive(false)
		refreshAll()
	end)
end

-- ---- window ---------------------------------------------------------------
local function fitWindow()
	if not ui.root then return end
	local vw, vh = 1280, 720
	local camera = workspace.CurrentCamera
	if camera then
		local ok, size = pcall(function() return camera.ViewportSize end)
		if ok and size then
			vw = math.max(size.X, 1)
			vh = math.max(size.Y, 1)
		end
	end
	local scale = math.min((vw * 0.94) / BASE_W, (vh * 0.92) / BASE_H)
	if scale > 1.25 then scale = 1.25 end
	if scale < 0.55 then scale = 0.55 end
	if ui.scale then ui.scale.Scale = scale end
end

local function setWindowVisible(v)
	if not ui.root then return end
	ui.root.Visible = v == true
	if ui.bubble then ui.bubble.Visible = not (v == true) end
end

local function buildUI()
	local gui = new("ScreenGui")
	gui.Name = "VPZHub"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true
	gui.DisplayOrder = 1000000

	pcall(function() if syn and syn.protect_gui then syn.protect_gui(gui) end end)
	pcall(function() if protect_gui then protect_gui(gui) end end)

	local parented = false
	if type(gethui) == "function" then
		local ok, hui = pcall(gethui)
		if ok and hui then
			gui.Parent = hui
			parented = true
		end
	end
	if not parented then
		local ok = pcall(function() gui.Parent = service("CoreGui") end)
		if not ok or gui.Parent == nil then
			gui.Parent = LP:WaitForChild("PlayerGui")
		end
	end
	ui.gui = gui

	-- bubble (shown while the window is minimized; tap to bring it back) ----
	local bubble = new("TextButton", {
		Parent = gui, Name = "VPZBubble",
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, 8, 0.5, 0),
		Size = UDim2.fromOffset(52, 52),
		BackgroundTransparency = 0, BorderSizePixel = 0, AutoButtonColor = false,
		BackgroundColor3 = COLOR.panel,
		Font = Enum.Font.Code, TextSize = 14, Text = "VPZ",
		TextColor3 = COLOR.accent,
		Visible = false,
	})
	corner(bubble, 14)
	stroke(bubble, COLOR.accent, 1)
	bubble.Activated:Connect(function() setWindowVisible(true) end)
	ui.bubble = bubble

	-- window ------------------------------------------------------------------
	local root = new("Frame", {
		Parent = gui, Name = "Window",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(0.5, 0, 0.5, 0),
		Size = UDim2.fromOffset(BASE_W, BASE_H),
		BackgroundColor3 = COLOR.bg,
		BorderSizePixel = 0,
		ClipsDescendants = true,
	})
	corner(root, 12)
	stroke(root, COLOR.line, 1)
	ui.root = root

	local scale = new("UIScale", { Parent = root, Scale = 1 })
	ui.scale = scale

	-- top bar -----------------------------------------------------------------
	local topbar = new("Frame", {
		Parent = root, BackgroundTransparency = 1,
		Position = UDim2.new(0, 0, 0, 0),
		Size = UDim2.new(1, 0, 0, TOP_H),
	})
	ui.topbar = topbar

	topbar.InputBegan:Connect(function(input)
		if input.UserInputType ~= Enum.UserInputType.MouseButton1 and input.UserInputType ~= Enum.UserInputType.Touch then return end
		dragging = true
		dragStart = input.Position
		dragOrigin = root.Position
	end)

	local brand = new("TextLabel", {
		Parent = topbar, BackgroundTransparency = 1,
		Position = UDim2.fromOffset(12, 7),
		Size = UDim2.fromOffset(52, 24),
		Font = Enum.Font.Code, TextSize = 17, Text = "VPZ",
		TextXAlignment = Enum.TextXAlignment.Left,
		TextColor3 = COLOR.accent,
	})
	local brandTag = new("TextLabel", {
		Parent = topbar, BackgroundTransparency = 1,
		Position = UDim2.fromOffset(56, 13),
		Size = UDim2.fromOffset(44, 16),
		Font = Enum.Font.Code, TextSize = 10, Text = "HUB",
		TextXAlignment = Enum.TextXAlignment.Left,
		TextColor3 = COLOR.dim,
	})

	local statusPill = new("TextLabel", {
		Parent = topbar,
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -88, 0.5, 0),
		Size = UDim2.fromOffset(66, 20),
		BackgroundTransparency = 0, BorderSizePixel = 0,
		BackgroundColor3 = COLOR.surface,
		Font = Enum.Font.Code, TextSize = 9, Text = "IDLE",
		TextColor3 = COLOR.muted,
	})
	corner(statusPill, 5)
	stroke(statusPill, COLOR.line, 1)
	ui.statusPill = statusPill

	local function topButton(glyph, offsetX, onClick)
		local btn = new("TextButton", {
			Parent = topbar,
			AnchorPoint = Vector2.new(1, 0.5),
			Position = UDim2.new(1, offsetX, 0.5, 0),
			Size = UDim2.fromOffset(34, 34),
			BackgroundTransparency = 1, BorderSizePixel = 0, AutoButtonColor = false,
			Font = Enum.Font.Gotham, TextSize = 18, Text = glyph,
			TextColor3 = COLOR.muted,
		})
		corner(btn, 8)
		btn.MouseEnter:Connect(function()
			btn.BackgroundTransparency = 0
			btn.BackgroundColor3 = COLOR.raised
		end)
		btn.MouseLeave:Connect(function()
			btn.BackgroundTransparency = 1
		end)
		btn.Activated:Connect(onClick)
		return btn
	end

	topButton("–", -42, function() setWindowVisible(false) end)
	topButton("×", -6, function() destroyHub() end)

	local topLine = new("Frame", {
		Parent = root, BackgroundTransparency = 0, BorderSizePixel = 0,
		Position = UDim2.new(0, 0, 0, TOP_H),
		Size = UDim2.new(1, 0, 0, 1),
		BackgroundColor3 = COLOR.line,
	})

	-- tabs (one tab: the scanner) ---------------------------------------------
	local chipRow = new("Frame", {
		Parent = root, BackgroundTransparency = 1,
		Position = UDim2.fromOffset(10, TOP_H + 4),
		Size = UDim2.fromOffset(292, TABS_H - 6),
	})
	local chipLayout = new("UIListLayout", { Parent = chipRow })
	chipLayout.FillDirection = Enum.FillDirection.Horizontal
	chipLayout.SortOrder = Enum.SortOrder.LayoutOrder
	chipLayout.Padding = UDim.new(0, 6)
	chipLayout.VerticalAlignment = Enum.VerticalAlignment.Center

	local rescanBtn = new("TextButton", {
		Parent = root,
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -10, 0, TOP_H + 4 + (TABS_H - 6) / 2),
		Size = UDim2.fromOffset(76, 26),
		BackgroundTransparency = 0, BorderSizePixel = 0, AutoButtonColor = false,
		BackgroundColor3 = COLOR.raised,
		Font = Enum.Font.GothamSemibold, TextSize = 10, Text = "RESCAN",
		TextColor3 = COLOR.cyan,
	})
	corner(rescanBtn, 6)
	stroke(rescanBtn, COLOR.line, 1)
	rescanBtn.Activated:Connect(function() startScan() end)
	rescanBtn.MouseEnter:Connect(function() rescanBtn.BackgroundColor3 = COLOR.surface end)
	rescanBtn.MouseLeave:Connect(function() rescanBtn.BackgroundColor3 = COLOR.raised end)
	ui.rescanBtn = rescanBtn

	ui.chips = {}
	local chipDefs = {
		{ key = "remotes", label = "REMOTES" },
		{ key = "hot", label = "HOT" },
		{ key = "bypass", label = "BYPASS" },
	}
	for index, def in ipairs(chipDefs) do
		local btn = new("TextButton", {
			Parent = chipRow, LayoutOrder = index,
			Size = UDim2.fromOffset(70, 26),
			BackgroundTransparency = 1, BorderSizePixel = 0, AutoButtonColor = false,
			Font = Enum.Font.GothamSemibold, TextSize = 10,
			Text = def.label, TextColor3 = COLOR.muted,
		})
		corner(btn, 6)
		btn.Activated:Connect(function()
			ui.filter = def.key
			styleChips()
			rebuildList()
		end)
		ui.chips[def.key] = { btn = btn, label = def.label }
	end

	-- stats panel -------------------------------------------------------------
	local stats = new("Frame", {
		Parent = root, BackgroundTransparency = 0, BorderSizePixel = 0,
		Position = UDim2.fromOffset(10, TOP_H + TABS_H + 2),
		Size = UDim2.fromOffset(BASE_W - 20, STATS_H - 6),
		BackgroundColor3 = COLOR.panel,
	})
	corner(stats, 8)
	stroke(stats, COLOR.line, 1)

	local function statBlock(index, label, value)
		local x = 12 + (index - 1) * 100
		local valueLabel = new("TextLabel", {
			Parent = stats, BackgroundTransparency = 1,
			Position = UDim2.fromOffset(x, 2),
			Size = UDim2.fromOffset(94, 20),
			Font = Enum.Font.GothamBold, TextSize = 15, Text = value,
			TextXAlignment = Enum.TextXAlignment.Left,
			TextColor3 = COLOR.text,
		})
		local nameLabel = new("TextLabel", {
			Parent = stats, BackgroundTransparency = 1,
			Position = UDim2.fromOffset(x, 21),
			Size = UDim2.fromOffset(94, 12),
			Font = Enum.Font.Code, TextSize = 9, Text = label,
			TextXAlignment = Enum.TextXAlignment.Left,
			TextColor3 = COLOR.dim,
		})
		return valueLabel
	end

	ui.statRemotes = statBlock(1, "REMOTES", "0")
	ui.statNodes = statBlock(2, "INSTANCES", "0")
	ui.statBypass = statBlock(3, "BYPASS", "0")
	ui.statTime = statBlock(4, "TIME", "—")

	-- results list --------------------------------------------------------------
	local listView = new("ScrollingFrame", {
		Parent = root, Name = "List",
		BackgroundTransparency = 1, BorderSizePixel = 0,
		Position = UDim2.fromOffset(0, LIST_Y),
		Size = UDim2.fromOffset(BASE_W, LIST_H),
		CanvasSize = UDim2.new(0, 0, 0, 0),
		ScrollingDirection = Enum.ScrollingDirection.Y,
		ScrollBarThickness = 4, ScrollBarImageTransparency = 0.4,
		ScrollBarImageColor3 = COLOR.muted,
		ClipsDescendants = true,
	})
	local listLayout = new("UIListLayout", { Parent = listView })
	listLayout.SortOrder = Enum.SortOrder.LayoutOrder
	listLayout.FillDirection = Enum.FillDirection.Vertical
	listLayout.Padding = UDim.new(0, 6)
	listLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	ui.listView = listView
	ui.listLayout = listLayout
	ui.updateListCanvas = autoCanvas(listView, listLayout)

	local emptyLabel = new("TextLabel", {
		Parent = root, BackgroundTransparency = 1,
		Position = UDim2.fromOffset(20, LIST_Y + 30),
		Size = UDim2.fromOffset(BASE_W - 40, 60),
		Font = Enum.Font.Gotham, TextSize = 13, TextWrapped = true,
		Text = "Press RESCAN to scan the game.", Visible = true,
		TextXAlignment = Enum.TextXAlignment.Center,
		TextColor3 = COLOR.muted,
	})
	ui.emptyLabel = emptyLabel

	-- live console --------------------------------------------------------------
	local console = new("Frame", {
		Parent = root, Name = "Console",
		Position = UDim2.fromOffset(10, CONSOLE_Y),
		Size = UDim2.fromOffset(BASE_W - 20, CONSOLE_H),
		BackgroundTransparency = 0, BorderSizePixel = 0,
		BackgroundColor3 = COLOR.panel,
		ClipsDescendants = true,
	})
	corner(console, 10)
	stroke(console, COLOR.line, 1)

	local liveDot = new("Frame", {
		Parent = console, BackgroundTransparency = 0, BorderSizePixel = 0,
		Position = UDim2.fromOffset(10, 9),
		Size = UDim2.fromOffset(6, 6),
		BackgroundColor3 = COLOR.dim,
	})
	corner(liveDot, 3)
	ui.liveDot = liveDot

	local liveLabel = new("TextLabel", {
		Parent = console, BackgroundTransparency = 1,
		Position = UDim2.fromOffset(20, 4),
		Size = UDim2.fromOffset(40, 16),
		Font = Enum.Font.Code, TextSize = 10, Text = "IDLE",
		TextXAlignment = Enum.TextXAlignment.Left,
		TextColor3 = COLOR.dim,
	})
	ui.liveLabel = liveLabel

	local clock = new("TextLabel", {
		Parent = console, BackgroundTransparency = 1,
		Position = UDim2.fromOffset(64, 4),
		Size = UDim2.fromOffset(70, 16),
		Font = Enum.Font.Code, TextSize = 10, Text = os.date("%H:%M:%S"),
		TextXAlignment = Enum.TextXAlignment.Left,
		TextColor3 = COLOR.muted,
	})
	ui.clock = clock

	local copyBtn = new("TextButton", {
		Parent = console,
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -8, 0, 12),
		Size = UDim2.fromOffset(66, 22),
		BackgroundTransparency = 0, BorderSizePixel = 0, AutoButtonColor = false,
		BackgroundColor3 = COLOR.raised,
		Font = Enum.Font.GothamSemibold, TextSize = 10, Text = "COPY",
		TextColor3 = COLOR.cyan,
	})
	corner(copyBtn, 6)
	stroke(copyBtn, COLOR.line, 1)
	copyBtn.Activated:Connect(function() copyReport() end)
	copyBtn.MouseEnter:Connect(function() copyBtn.BackgroundColor3 = COLOR.surface end)
	copyBtn.MouseLeave:Connect(function() copyBtn.BackgroundColor3 = COLOR.raised end)
	ui.copyBtn = copyBtn

	local consoleScroll = new("ScrollingFrame", {
		Parent = console, Name = "Lines",
		BackgroundTransparency = 1, BorderSizePixel = 0,
		Position = UDim2.fromOffset(0, 26),
		Size = UDim2.fromOffset(BASE_W - 20, CONSOLE_H - 28),
		CanvasSize = UDim2.new(0, 0, 0, 0),
		ScrollingDirection = Enum.ScrollingDirection.Y,
		ScrollBarThickness = 3, ScrollBarImageTransparency = 0.5,
		ScrollBarImageColor3 = COLOR.muted,
		ClipsDescendants = true,
	})
	local consoleLayout = new("UIListLayout", { Parent = consoleScroll })
	consoleLayout.SortOrder = Enum.SortOrder.LayoutOrder
	consoleLayout.FillDirection = Enum.FillDirection.Vertical
	consoleLayout.Padding = UDim.new(0, 1)
	consoleLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	ui.console = consoleScroll
	ui.consoleLayout = consoleLayout
	ui.consoleList = consoleScroll
	ui.logLines = {}
	ui.logOrder = 0
	autoCanvas(consoleScroll, consoleLayout)

	setLive(false)
	setWindowVisible(true)
end

-- ---- input ------------------------------------------------------------------
local function moveTo(offsetX, offsetY)
	if not ui.root then return end
	local vw, vh = 1280, 720
	local camera = workspace.CurrentCamera
	if camera then
		local ok, size = pcall(function() return camera.ViewportSize end)
		if ok and size then
			vw = math.max(size.X, 1)
			vh = math.max(size.Y, 1)
		end
	end
	local cx = math.clamp(vw / 2 + offsetX, 0, vw)
	local cy = math.clamp(vh / 2 + offsetY, 0, vh)
	ui.root.Position = UDim2.new(0.5, cx - vw / 2, 0.5, cy - vh / 2)
end

local function startInput()
	track(UserInputService.InputBegan:Connect(function(input, processed)
		if processed then return end
		if keyCode and input.KeyCode == keyCode and ui.root then
			setWindowVisible(not (ui.root.Visible == true))
		end
	end))

	track(UserInputService.InputChanged:Connect(function(input)
		if not dragging or not dragOrigin then return end
		if input.UserInputType ~= Enum.UserInputType.MouseMovement and input.UserInputType ~= Enum.UserInputType.Touch then return end
		local delta = input.Position - dragStart
		moveTo(dragOrigin.X.Offset + delta.X, dragOrigin.Y.Offset + delta.Y)
	end))

	track(UserInputService.InputEnded:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			dragging = false
		end
	end))

	local camera = workspace.CurrentCamera
	if camera then
		track(camera:GetPropertyChangedSignal("ViewportSize"):Connect(function() fitWindow() end))
	end
end

local function boot()
	local previous = GENV.VPZ
	if type(previous) == "table" and type(previous.destroy) == "function" then
		pcall(previous.destroy)
	end

	if not game:IsLoaded() then game.Loaded:Wait() end

	buildUI()
	fitWindow()
	startInput()

	api = {
		show = function() setWindowVisible(true) end,
		hide = function() setWindowVisible(false) end,
		toggle = function() if ui.root then setWindowVisible(not (ui.root.Visible == true)) end end,
		rescan = function() startScan() end,
		copy = function() copyReport() end,
		report = function()
			if ui.scan then return buildReport(ui.scan) end
			return ""
		end,
		destroy = function() destroyHub() end,
	}
	GENV.VPZ = api

	task.spawn(function()
		while ui.gui ~= nil do
			if ui.clock then ui.clock.Text = os.date("%H:%M:%S") end
			local scan = ui.scan
			if scan and scan.endedAt == nil and ui.statTime then
				ui.statTime.Text = fmtSec(os.clock() - scan.startedAt)
			end
			task.wait(0.2)
		end
	end)

	print("[VPZ] hub ready — scanner tab")
	startScan()
end

boot()
