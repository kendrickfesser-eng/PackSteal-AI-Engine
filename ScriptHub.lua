--[[
	VPZ HUB — mobile-friendly game scanner (Roblox executor script)
	================================================================
	One file. Runs in Delta, Solara, Wave, Xeno and any executor.

	Run:
	  loadstring(game:HttpGet("https://raw.githubusercontent.com/kendrickfesser-eng/PackSteal-AI-Engine/main/ScriptHub.lua"))()

	Inside — SCANNER tab:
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

	SEND tab:
	  • Priority list to send the AI, best first — 1 FIRST summary, 2 OP top
	    targets, 3 BEST bypass detectors, 4-5 HIGH bypass / remotes,
	    6 GOOD checks, 7-8 OK interactions / diff — tickable, each COPY,
	    COPY SELECTED packs them, plus a webhook SEND box.
	BYPASS tab:
	  • 45 plain-word detectors with an intro — the 15 bypass checks (source,
	    templates, fire-only, stats, score, admin UIs, tools, attributes,
	    values, nil, hooks, cold, unreliable, zones, keys) plus 30 mechanic
	    finders (leaderstats, shop, gamepasses, trade, rebirth, pets, gacha,
	    quests, collectibles, portals, stages, doors, NPCs, enemies, combat,
	    effects, healing, movement, vehicles, time, events, daily, UI buttons,
	    upgrades, loot, crafting, auto, level, network, verbs) — every card
	    COPY, COPY ALL for the report.
	Watch + spy: WATCH re-checks every 4s for new remotes / prompts / checks;
	SPY streams FireServer / InvokeServer calls into the console.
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
local SEND_Y = TOP_H + 2
local SEND_H = CONSOLE_Y - SEND_Y - 4
local SEND_BAR_H = 44
local SEND_HOOK_H = 42
local SEND_LIST_H = SEND_H - SEND_BAR_H - SEND_HOOK_H - 8
local BYP_BAR_H = 44
local BYP_LIST_H = SEND_H - BYP_BAR_H - 8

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
		remoteSeen = {},
		prompts = {},
		promptSeen = {},
		clickers = {},
		clickerSeen = {},
		checkScripts = {},
		checkSeen = {},
		bypass = {},
		bp = {},
		tree = nil,
		scriptList = {},
		valueList = {},
		guiList = {},
		nameList = {},
		touchList = {},
		seatList = {},
		humList = {},
		spawnList = {},
		coldDone = false,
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

local function isFireOnly(r)
	if r.class ~= "RemoteEvent" and r.class ~= "RemoteFunction" and r.class ~= "UnreliableRemoteEvent" then return false end
	return (r.listeners or 0) == 0
end

-- argument templates learned from the spy and from the fire sheet
local templates = {}

local function tmplKey(k)
	if type(k) == "string" and k:match("^[%a_][%w_]*$") then return k end
	return "[" .. string.format("%q", tostring(k)) .. "]"
end

local function templateFromPack(pack)
	local n = pack.n or #pack
	if n == 0 then return "" end
	local parts = {}
	for i = 1, math.min(n, 6) do
		local v = pack[i]
		local t = type(v)
		if t == "string" then
			local s = tostring(v)
			if #s > 24 then s = s:sub(1, 24) .. "…" end
			parts[i] = string.format("%q", s)
		elseif t == "number" or t == "boolean" then
			parts[i] = tostring(v)
		elseif t == "table" then
			local keys = {}
			local count = 0
			for k, val in pairs(v) do
				count = count + 1
				if count <= 8 then
					local vt = type(val)
					if vt == "number" or vt == "boolean" then
						keys[#keys + 1] = tmplKey(k) .. " = " .. tostring(val)
					elseif vt == "string" then
						local s = tostring(val)
						if #s > 12 then s = s:sub(1, 12) .. "…" end
						keys[#keys + 1] = tmplKey(k) .. " = " .. string.format("%q", s)
					else
						keys[#keys + 1] = tmplKey(k) .. " = nil"
					end
				end
			end
			parts[i] = "{" .. table.concat(keys, ", ") .. "}"
		else
			parts[i] = "nil"
		end
	end
	if n > 6 then parts[#parts + 1] = "…" end
	return table.concat(parts, ", ")
end

local function templateFromArgs(args)
	local pack = { n = #args }
	for i = 1, #args do pack[i] = args[i] end
	return templateFromPack(pack)
end

local function scoreRemote(scan, r)
	local s = 0
	if r.hot then s = s + 3 end
	if r.outside then s = s + 4 end
	if isFireOnly(r) then s = s + 2 end
	if r.class == "UnreliableRemoteEvent" then s = s + 2 end
	if r.template and tostring(r.template):find("{", 1, true) then s = s + 2 end
	if (r.listeners or 0) > 0 then s = s + 1 end
	if #(scan.checkScripts or {}) > 0 then s = s + 1 end
	if hasFn("hookmetamethod") then s = s + 1 end
	if hasFn("fireproximityprompt") then s = s + 1 end
	return s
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
	if scan.remoteSeen and scan.remoteSeen[inst] then return scan.remoteSeen[inst] end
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
	local rec = {
		inst = inst,
		class = class,
		name = name,
		path = path,
		parentClass = parentClass,
		listeners = listenersFor(inst, class),
		outside = outside == true,
		hot = hotWord ~= nil,
		hotWord = hotWord,
		calls = 0,
		new = false,
		saved = false,
	}
	scan.remotes[#scan.remotes + 1] = rec
	if scan.remoteSeen then scan.remoteSeen[inst] = rec end
	return rec
end

-- Revives a saved-scan record (no live instance) by path; adds a new record otherwise.
local function adoptRemote(scan, inst, class)
	if scan.remoteSeen and scan.remoteSeen[inst] then return nil end
	local path = fullPath(inst)
	for _, r in ipairs(scan.remotes) do
		if r.inst == nil and r.path == path then
			r.inst = inst
			if scan.remoteSeen then scan.remoteSeen[inst] = r end
			return nil
		end
	end
	return addRemote(scan, inst, false, class)
end

local function addPrompt(scan, inst)
	if scan.promptSeen and scan.promptSeen[inst] then return nil end
	local p = { path = fullPath(inst), action = "", object = "", hold = 0, dist = 0, enabled = false, inst = inst }
	pcall(function()
		p.action = tostring(inst.ActionText)
		p.object = tostring(inst.ObjectText)
		p.hold = tonumber(inst.HoldDuration) or 0
		p.dist = tonumber(inst.MaxActivationDistance) or 0
		p.enabled = inst.Enabled == true
	end)
	scan.prompts[#scan.prompts + 1] = p
	if scan.promptSeen then scan.promptSeen[inst] = true end
	return p
end

local function addClicker(scan, inst)
	if scan.clickerSeen and scan.clickerSeen[inst] then return nil end
	local c = { path = fullPath(inst), dist = 0, inst = inst }
	pcall(function() c.dist = tonumber(inst.MaxActivationDistance) or 0 end)
	scan.clickers[#scan.clickers + 1] = c
	if scan.clickerSeen then scan.clickerSeen[inst] = true end
	return c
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
	scan.tree = descendants
	for i = 1, #descendants do
		local inst = descendants[i]
		local okC, class = pcall(function() return inst.ClassName end)
		if okC and type(class) == "string" then
			local okN, nm = pcall(function() return tostring(inst.Name) end)
			if okN and scan.nameList and #scan.nameList < 60000 then
				scan.nameList[#scan.nameList + 1] = { inst = inst, lower = nm:lower(), class = class }
			end
			if REMOTE_TAG[class] then
				addRemote(scan, inst, false, class)
			elseif class == "ProximityPrompt" then
				addPrompt(scan, inst)
			elseif class == "ClickDetector" then
				addClicker(scan, inst)
			elseif class == "TouchTransmitter" then
				scan.touches = scan.touches + 1
				if scan.touchList and #scan.touchList < 200 then
					scan.touchList[#scan.touchList + 1] = inst
				end
			elseif class == "VehicleSeat" then
				if scan.seatList and #scan.seatList < 80 then
					scan.seatList[#scan.seatList + 1] = inst
				end
			elseif class == "Humanoid" then
				if scan.humList and #scan.humList < 200 then
					scan.humList[#scan.humList + 1] = inst
				end
			elseif class == "SpawnLocation" then
				if scan.spawnList and #scan.spawnList < 60 then
					scan.spawnList[#scan.spawnList + 1] = inst
				end
			elseif class == "Script" or class == "LocalScript" or class == "ModuleScript" then
				if okN and isCheckName(nm) then
					addCheckScript(scan, fullPath(inst), nm)
				end
				if scan.scriptList and #scan.scriptList < 300 then
					scan.scriptList[#scan.scriptList + 1] = inst
				end
			elseif class == "ScreenGui" then
				if scan.guiList and #scan.guiList < 120 then
					scan.guiList[#scan.guiList + 1] = inst
				end
			elseif class == "IntValue" or class == "NumberValue" or class == "StringValue" or class == "BoolValue" then
				if scan.valueList and #scan.valueList < 500 then
					scan.valueList[#scan.valueList + 1] = inst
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

-- ---- bypass detectors (15 plain-word checks for the BYPASS tab) -------------
local function pushDetector(scan, key, title, how, state, summary, lines)
	scan.bp[#scan.bp + 1] = {
		key = key,
		title = title,
		how = how,
		state = state or "info",
		summary = summary or "",
		lines = lines or {},
	}
end

local SOURCE_WORDS = {
	"position", "magnitude", "distance", "speed", "walkspeed", "jumppower",
	"cframe", "teleport", "kick", "ban", "detect", "exploit", "raycast",
	"heartbeat", "renderstepped", "anti", "admin",
}

local function runSourceScan(scan, log)
	local how = "Reads the code of scripts that look like checks and anti-cheat and looks for lines about speed, teleport, position, kick and similar. A hit means that script is probably watching you."
	local decomp = getFn("decompile")
	if not decomp then
		pushDetector(scan, "source", "CHECK SCRIPT SOURCE", how, "off",
			"decompile() is missing — script source cannot be read", {})
		return
	end
	local tree = scan.tree or {}
	local gui = scan.guiList or {}
	local lines, hits, unread, scanned = {}, 0, 0, 0
	for _, g in ipairs(gui) do
		local okP, gn = pcall(function() return tostring(g.Name) end)
		if okP and isCheckName(gn) then
			local okG, gd = pcall(function() return g:GetDescendants() end)
			if okG and type(gd) == "table" then
				for i = 1, math.min(#gd, 80) do
					local okD, cls = pcall(function() return gd[i].ClassName end)
					if okD and (cls == "LocalScript" or cls == "ModuleScript" or cls == "Script") then
						scan.scriptList[#scan.scriptList + 1] = gd[i]
					end
				end
			end
		end
	end
	local list = scan.scriptList or {}
	local total = math.min(#list, 120)
	for i = 1, total do
		local inst = list[i]
		local okS, src = pcall(decomp, inst)
		if not okS or type(src) ~= "string" or #src == 0 then
			unread = unread + 1
		elseif #src <= 80000 then
			scanned = scanned + 1
			local lower = src:lower()
			local any = false
			for _, w in ipairs(SOURCE_WORDS) do
				if lower:find(w, 1, true) then any = true break end
			end
			if any then
				local path = fullPath(inst)
				local n = 0
				for line in (src .. "\n"):gmatch("([^\n]*)\n") do
					n = n + 1
					if hits < 40 then
						local ll = line:lower()
						for _, w in ipairs(SOURCE_WORDS) do
							if ll:find(w, 1, true) then
								hits = hits + 1
								local shown = tostring(line):gsub("^%s+", "")
								if #shown > 110 then shown = shown:sub(1, 110) .. "…" end
								lines[#lines + 1] = ("%s:%d — %s"):format(path, n, shown)
								break
							end
						end
					end
				end
			end
		end
		if i % 10 == 0 then task.wait() end
	end
	if unread > 0 then
		lines[#lines + 1] = ("unreadable scripts: %d"):format(unread)
	end
	pushDetector(scan, "source", "CHECK SCRIPT SOURCE", how, hits > 0 and "on" or "info",
		("%d keyword hits in %d scripts · %d unreadable"):format(hits, scanned, unread), lines)
	if log then log(("source scan · %d hits in %d scripts"):format(hits, scanned), hits > 0 and "amber" or "muted") end
end

local function runTemplateScan(scan, log)
	local how = "Watches the arguments the game really sends (from SPY and your own fires) and keeps the shape: numbers, strings, tables and table keys. Edit that template and fire again to test the server."
	local lines, withTpl, withTable = {}, 0, 0
	for _, r in ipairs(scan.remotes) do
		local tpl = r.template or templates[r.path]
		if tpl and tpl ~= "" then
			r.template = tpl
			withTpl = withTpl + 1
			if tostring(tpl):find("{", 1, true) then
				withTable = withTable + 1
				if #lines < 12 then
					lines[#lines + 1] = ("%s  →  %s"):format(tostring(r.path), tpl)
				end
			end
		end
	end
	pushDetector(scan, "templates", "REMOTE ARG TEMPLATES", how, withTable > 0 and "on" or "info",
		("%d templates learned · %d with table args"):format(withTpl, withTable), lines)
end

local function runFireOnlyScan(scan, log)
	local how = "Remotes the client never listens to (no OnClientEvent handler). You can fire them and nothing on your screen reacts, so they are the safest to test."
	local lines, count = {}, 0
	for _, r in ipairs(scan.remotes) do
		if isFireOnly(r) then
			count = count + 1
			r.fireOnly = true
			if #lines < 15 then
				lines[#lines + 1] = ("[%s] %s"):format(r.class, r.path)
			end
		end
	end
	scan.fireOnlyCount = count
	pushDetector(scan, "fireonly", "FIRE-ONLY REMOTES", how, count > 0 and "on" or "info",
		count > 0 and ("%d remotes with zero client listeners"):format(count) or "every remote has a client listener", lines)
	if log then log(("fire-only · %d remotes with no client listener"):format(count), count > 0 and "amber" or "muted") end
end

local function runStatsAudit(scan, log)
	local how = "Shows the numbers a hidden-property trick can change without the server noticing: speed, jump, health, gravity and camera field of view."
	local lines = {}
	local hasSet = hasFn("sethiddenproperty")
	local function addLine(name, value, def)
		local extra = ""
		if def ~= nil and value ~= nil and tostring(value) ~= tostring(def) then
			extra = " (default " .. tostring(def) .. ")"
		end
		lines[#lines + 1] = ("%s = %s%s"):format(name, tostring(value), extra)
	end
	local h = localHumanoid()
	if h then
		addLine("WalkSpeed", h.WalkSpeed, 16)
		addLine("JumpPower", h.JumpPower, 50)
		addLine("JumpHeight", h.JumpHeight, 7.2)
		addLine("Health", h.Health, h.MaxHealth)
		addLine("MaxHealth", h.MaxHealth, 100)
		addLine("HipHeight", h.HipHeight, 2)
	else
		lines[#lines + 1] = "no character — humanoid values skipped"
	end
	pcall(function() lines[#lines + 1] = ("Gravity = %s (default 196.2)"):format(tostring(workspace.Gravity)) end)
	pcall(function()
		local cam = workspace.CurrentCamera
		if cam then lines[#lines + 1] = ("FieldOfView = %s (default 70)"):format(tostring(cam.FieldOfView)) end
	end)
	lines[#lines + 1] = "sethiddenproperty: " .. (hasSet and "ready — values can be written hidden" or "missing — plain writes only")
	pushDetector(scan, "stats", "CLIENT STATS", how, hasSet and "on" or "info",
		("8 values · sethiddenproperty %s"):format(hasSet and "ready" or "missing"), lines)
end

local function runAdminUiScan(scan, log)
	local how = "Looks in PlayerGui for screens named admin, panel, debug, tools or command. An admin panel that is already on your client can often be opened and used."
	local lines, count = {}, 0
	local seen = {}
	local words = { "admin", "panel", "debug", "dev", "tools", "command", "staff" }
	local function match(name)
		local lower = tostring(name or ""):lower()
		for _, w in ipairs(words) do
			if lower:find(w, 1, true) then return w end
		end
		return nil
	end
	for _, gui in ipairs(scan.guiList or {}) do
		local okN, gname = pcall(function() return tostring(gui.Name) end)
		if okN then
			local hit = match(gname)
			local childHits = {}
			local okK, kids = pcall(function() return gui:GetDescendants() end)
			if okK and type(kids) == "table" then
				for j = 1, #kids do
					if #childHits < 4 then
						local okK2, kname = pcall(function() return tostring(kids[j].Name) end)
						if okK2 and match(kname) then
							childHits[#childHits + 1] = kname
						end
					end
				end
			end
			if hit or #childHits > 0 then
				local path = fullPath(gui)
				if not seen[path] then
					seen[path] = true
					count = count + 1
					if count <= 10 then
						lines[#lines + 1] = ("%s%s"):format(path, #childHits > 0 and (" · " .. table.concat(childHits, ", ")) or "")
					end
				end
			end
		end
	end
	pushDetector(scan, "adminui", "ADMIN UIs", how, count > 0 and "on" or "info",
		count > 0 and ("%d admin-looking screens found"):format(count) or "no admin-looking screens in PlayerGui", lines)
	if count > 0 and log then log(("admin UI · %s"):format(tostring(lines[1] or "?")), "amber") end
end

local function runAdminToolScan(scan, log)
	local how = "Looks for tools in your Backpack or on your character named admin, ban hammer, god, owner or vip — a local equip can often use them."
	local words = { "admin", "ban", "kick", "hammer", "god", "owner", "vip" }
	local lines, count = {}, 0
	local seen = {}
	local boxes = {}
	pcall(function() if LP and LP.Backpack then boxes[#boxes + 1] = LP.Backpack end end)
	pcall(function() if LP and LP.StarterGear then boxes[#boxes + 1] = LP.StarterGear end end)
	pcall(function() if LP and LP.Character then boxes[#boxes + 1] = LP.Character end end)
	for _, box in ipairs(boxes) do
		local okK, kids = pcall(function() return box:GetDescendants() end)
		if okK and type(kids) == "table" then
			for i = 1, #kids do
				local t = kids[i]
				local okC, cls = pcall(function() return t.ClassName end)
				if okC and cls == "Tool" then
					local okN, name = pcall(function() return tostring(t.Name) end)
					if okN then
						local lower = name:lower()
						local hit = nil
						for _, w in ipairs(words) do
							if lower:find(w, 1, true) then hit = w break end
						end
						if hit then
							local path = fullPath(t)
							if not seen[path] then
								seen[path] = true
								count = count + 1
								if count <= 10 then
									lines[#lines + 1] = ("%s · %s"):format(path, hit)
								end
							end
						end
					end
				end
			end
		end
	end
	if count > 0 then
		lines[#lines + 1] = "equip locally: Humanoid:EquipTool(tool)"
	end
	pushDetector(scan, "admintools", "ADMIN TOOLS", how, count > 0 and "on" or "info",
		count > 0 and ("%d admin-looking tools found"):format(count) or "no admin-looking tools in the backpack", lines)
end

local function runAttributeScan(scan, log)
	local how = "Lists Admin / Owner / Rank / VIP and similar attributes on you, your character and your UI — values the game may trust from the client."
	local words = { "admin", "owner", "rank", "level", "cash", "coins", "vip", "donator", "staff" }
	local lines, count = {}, 0
	local targets = {}
	pcall(function() targets[#targets + 1] = LP end)
	pcall(function() if LP.Character then targets[#targets + 1] = LP.Character end end)
	local h = localHumanoid()
	if h then targets[#targets + 1] = h end
	pcall(function()
		local char = LP.Character
		if char then
			local root = char:FindFirstChild("HumanoidRootPart")
			if root then targets[#targets + 1] = root end
		end
	end)
	pcall(function()
		local pg = LP:FindFirstChild("PlayerGui")
		if pg then targets[#targets + 1] = pg end
	end)
	for _, inst in ipairs(targets) do
		local okA, attrs = pcall(function() return inst:GetAttributes() end)
		if okA and type(attrs) == "table" then
			for key, value in pairs(attrs) do
				local lower = tostring(key):lower()
				for _, w in ipairs(words) do
					if lower:find(w, 1, true) then
						count = count + 1
						if count <= 8 then
							local instName = "?"
							pcall(function() instName = tostring(inst.Name) end)
							lines[#lines + 1] = ("%s.%s = %s"):format(instName, tostring(key), tostring(value))
						end
						break
					end
				end
			end
		end
	end
	pushDetector(scan, "attributes", "PLAYER ATTRIBUTES", how, count > 0 and "on" or "info",
		count > 0 and ("%d trusted-looking attributes"):format(count) or "no admin-looking attributes", lines)
end

local function runValueScan(scan, log)
	local how = "Lists numbers and strings named Cash, Coins, Money, Gems, Wins or Level — values the client can see and often change locally."
	local words = { "cash", "coins", "money", "gems", "wins", "level", "streak", "rebirt", "tokens" }
	local lines, count = {}, 0
	for _, v in ipairs(scan.valueList or {}) do
		local okN, name = pcall(function() return tostring(v.Name) end)
		if okN then
			local lower = name:lower()
			local hit = nil
			for _, w in ipairs(words) do
				if lower:find(w, 1, true) then hit = w break end
			end
			if hit then
				count = count + 1
				if count <= 12 then
					local okV, val = pcall(function() return tostring(v.Value) end)
					lines[#lines + 1] = ("%s = %s · %s"):format(name, okV and val or "?", fullPath(v))
				end
			end
		end
	end
	pushDetector(scan, "values", "CASH / COIN VALUES", how, count > 0 and "on" or "info",
		count > 0 and ("%d cash-like value objects"):format(count) or "no cash-like value objects", lines)
end

local function runNilScan(scan, log)
	local how = "Uses getnilinstances() to find prompts, click detectors and remotes that exist in memory but were removed from the game tree — leftovers that may still work."
	local fetch = getFn("getnilinstances")
	if not fetch then
		pushDetector(scan, "nilscan", "HIDDEN (NIL) OBJECTS", how, "off",
			"getnilinstances() is missing in this executor", {})
		return
	end
	local ok, list = pcall(fetch)
	if not ok or type(list) ~= "table" then
		pushDetector(scan, "nilscan", "HIDDEN (NIL) OBJECTS", how, "off", "getnilinstances() failed", {})
		return
	end
	local classes = {
		ProximityPrompt = true, ClickDetector = true, RemoteEvent = true,
		RemoteFunction = true, UnreliableRemoteEvent = true, ModuleScript = true,
	}
	local lines, count = {}, 0
	for i = 1, #list do
		local inst = list[i]
		local okC, cls = pcall(function() return inst.ClassName end)
		if okC and classes[cls] then
			local inside = false
			pcall(function() inside = inst:IsDescendantOf(game) == true end)
			if not inside then
				count = count + 1
				if count <= 20 then
					local name = "?"
					pcall(function() name = tostring(inst.Name) end)
					local lower = name:lower()
					local flag = ""
					if lower:find("dev", 1, true) or lower:find("test", 1, true) or lower:find("admin", 1, true) then
						flag = " · suspicious name"
					end
					lines[#lines + 1] = ("[%s] %s%s"):format(cls, name, flag)
				end
			end
		end
		if i % 4000 == 0 then task.wait() end
	end
	scan.nilCount = count
	pushDetector(scan, "nilscan", "HIDDEN (NIL) OBJECTS", how, count > 0 and "on" or "info",
		count > 0 and ("%d objects outside the game tree"):format(count) or "nothing hidden outside the tree", lines)
end

local function runHookProbe(scan, log)
	local how = "Briefly wraps __namecall and makes three harmless calls. If a call slips past the wrapper, the game (or another script) already hooked namecall."
	local hookMM = getFn("hookmetamethod")
	local getNCM = getFn("getnamecallmethod")
	if not hookMM or not getNCM then
		pushDetector(scan, "hooks", "NAMECALL HOOKS", how, "off", "hookmetamethod is missing — cannot probe", {})
		return
	end
	local calls = { 0 }
	local old
	local wrapper = function(self, ...)
		local okM = pcall(getNCM)
		if okM then calls[1] = calls[1] + 1 end
		return old(self, ...)
	end
	local newc = getFn("newcclosure")
	if newc then
		local okW, w = pcall(newc, wrapper)
		if okW and type(w) == "function" then wrapper = w end
	end
	local okH, original = pcall(hookMM, game, "__namecall", wrapper)
	if not okH or type(original) ~= "function" then
		pushDetector(scan, "hooks", "NAMECALL HOOKS", how, "off", "hookmetamethod failed", {})
		return
	end
	old = original
	local missed = {}
	local function probe(label, fn)
		local before = calls[1]
		local okP = pcall(fn)
		if okP and calls[1] == before then missed[#missed + 1] = label end
	end
	probe("game:IsA", function() return game:IsA("DataModel") end)
	probe("game:GetService", function() return game:GetService("Players") end)
	probe("Player.Name", function() return LP.Name end)
	pcall(hookMM, game, "__namecall", old)
	local lines = { ("hooked calls seen: %d of 3"):format(calls[1]) }
	if #missed > 0 then
		lines[#lines + 1] = "missed by the hook: " .. table.concat(missed, ", ")
	end
	pushDetector(scan, "hooks", "NAMECALL HOOKS", how, #missed == 0 and "on" or "off",
		#missed == 0 and "no game hooks — all 3 calls passed through" or ("game hook on " .. table.concat(missed, ", ")), lines)
end

local function runUnreliableScan(scan, log)
	local how = "UnreliableRemoteEvent remotes can drop or reorder calls, so firing them in a fast loop is the easiest flood / spam bypass."
	local lines, count = {}, 0
	for _, r in ipairs(scan.remotes) do
		if r.class == "UnreliableRemoteEvent" then
			count = count + 1
			r.unreliable = true
			if count <= 10 then lines[#lines + 1] = tostring(r.path) end
		end
	end
	scan.unreliableCount = count
	pushDetector(scan, "unreliable", "UNRELIABLE REMOTES", how, count > 0 and "on" or "info",
		count > 0 and ("%d UnreliableRemoteEvent remotes"):format(count) or "no UnreliableRemoteEvent in this game", lines)
end

local function runSafeZoneScan(scan, log)
	local how = "Finds parts and folders named safe, zone, lobby, spawn, protect or barrier — where the game says you are safe or where you appear."
	local words = { "safe", "zone", "lobby", "spawn", "protect", "barrier" }
	local lines, count = {}, 0
	local tree = scan.tree or {}
	for i = 1, #tree do
		local inst = tree[i]
		local okN, name = pcall(function() return tostring(inst.Name) end)
		if okN and #name >= 4 then
			local lower = name:lower()
			local hit = nil
			for _, w in ipairs(words) do
				if lower:find(w, 1, true) then hit = w break end
			end
			if hit then
				local okC, cls = pcall(function() return inst.ClassName end)
				if okC and (cls == "Part" or cls == "MeshPart" or cls == "Folder" or cls == "Model" or cls == "SpawnLocation") then
					count = count + 1
					if count <= 10 then
						lines[#lines + 1] = ("[%s] %s (%s)"):format(cls, fullPath(inst), hit)
					end
				end
			end
		end
		if i % 4000 == 0 then task.wait() end
	end
	pushDetector(scan, "safezone", "SAFE ZONES", how, count > 0 and "on" or "info",
		count > 0 and ("%d safe / spawn looking objects"):format(count) or "no safe or spawn names found", lines)
	if log then log(("safe zones · %d matching objects"):format(count), count > 0 and "amber" or "muted") end
end

local function runKeyStringScan(scan, log)
	local how = "Searches StringValue objects named key, code, password, secret, token or promo for the text they hold — sometimes the key or code the game expects."
	local words = { "key", "code", "password", "secret", "token", "promo", "pass" }
	local lines, count = {}, 0
	for _, inst in ipairs(scan.valueList or {}) do
		local okC, cls = pcall(function() return inst.ClassName end)
		if okC and cls == "StringValue" then
			local okN, name = pcall(function() return tostring(inst.Name) end)
			if okN then
				local lower = name:lower()
				local hit = nil
				for _, w in ipairs(words) do
					if lower:find(w, 1, true) then hit = w break end
				end
				if hit then
					local okV, val = pcall(function() return tostring(inst.Value) end)
					val = okV and val or ""
					if #val <= 200 then
						count = count + 1
						if count <= 10 then
							local shown = #val > 60 and (val:sub(1, 60) .. "…") or val
							lines[#lines + 1] = ("%s = %s · %s"):format(name, string.format("%q", shown), fullPath(inst))
						end
					end
				end
			end
		end
	end
	pushDetector(scan, "keys", "KEY / CODE STRINGS", how, count > 0 and "on" or "info",
		count > 0 and ("%d key-looking strings"):format(count) or "no key-looking strings", lines)
end

local function runScoreScan(scan, log)
	local how = "Gives every remote a score out of 15 from the clues found: hot name, outside the game tree, no client listener, unreliable, table args and the bypass tools you have. Higher score = better target."
	local scored = {}
	for _, r in ipairs(scan.remotes) do
		if r.template == nil then r.template = templates[r.path] end
		r.score = scoreRemote(scan, r)
		scored[#scored + 1] = r
	end
	table.sort(scored, function(a, b)
		if a.score ~= b.score then return a.score > b.score end
		return tostring(a.path) < tostring(b.path)
	end)
	scan.scored = scored
	local lines = {}
	for i = 1, math.min(#scored, 15) do
		local r = scored[i]
		if (r.score or 0) > 0 then
			lines[#lines + 1] = ("S%d  [%s] %s"):format(r.score, r.class, r.path)
		end
	end
	local top = scored[1]
	pushDetector(scan, "score", "BYPASS SCORE", how, (top and top.score or 0) >= 6 and "on" or "info",
		top and top.score and ("top target S%d · %s"):format(top.score, tostring(top.path)) or "no remotes to score", lines)
	if log and top then
		log(("scores · top target S%d"):format(top.score or 0), "cyan")
	end
end

-- ---- 30 mechanic finders (each adds a plain-word card to the BYPASS tab) ----
local PARTS = { Part = true, MeshPart = true, Model = true, Folder = true, SpawnLocation = true, UnionOperation = true }
local VALUES = { IntValue = true, NumberValue = true, StringValue = true, BoolValue = true }

local function readValueOf(inst)
	local ok, v = pcall(function() return tostring(inst.Value) end)
	if ok then return v end
	return nil
end

local function attrLine(inst, words)
	local ok, attrs = pcall(function() return inst:GetAttributes() end)
	if not ok or type(attrs) ~= "table" then return "" end
	for k, v in pairs(attrs) do
		local lower = tostring(k):lower()
		for _, w in ipairs(words) do
			if lower:find(w, 1, true) then
				return " · " .. tostring(k) .. "=" .. tostring(v)
			end
		end
	end
	return ""
end

local function valueLine(e, hit)
	local extra = ""
	if VALUES[e.class] then
		local v = readValueOf(e.inst)
		if v then extra = " = " .. v end
	end
	return ("[%s] %s%s (%s)%s"):format(e.class, fullPath(e.inst), extra, hit,
		attrLine(e.inst, { "speed", "jump", "level", "xp", "value", "auto", "active" }))
end

local function scanWords(scan, words, limit, classes, lineFn)
	local lines = {}
	local count = 0
	local list = scan.nameList or {}
	for i = 1, #list do
		local e = list[i]
		if (not classes) or classes[e.class] then
			local hit = nil
			for _, w in ipairs(words) do
				if e.lower:find(w, 1, true) then hit = w break end
			end
			if hit then
				count = count + 1
				if count <= (limit or 10) then
					if lineFn then
						local line = lineFn(e, hit)
						if line then lines[#lines + 1] = line end
					else
						lines[#lines + 1] = ("[%s] %s (%s)"):format(tostring(e.class), fullPath(e.inst), hit)
					end
				end
			end
		end
		if i % 8000 == 0 then task.wait() end
	end
	return count, lines
end

local function runWordMechanic(scan, log, key, title, how, words, opts)
	opts = opts or {}
	local lines = {}
	local count = 0
	for _, r in ipairs(scan.remotes) do
		local lower = tostring(r.name or ""):lower()
		local hit = nil
		for _, w in ipairs(words) do
			if lower:find(w, 1, true) then hit = w break end
		end
		if hit then
			count = count + 1
			if count <= (opts.limit or 10) then
				lines[#lines + 1] = ("remote [%s] %s (%s)"):format(tostring(r.class), tostring(r.path), hit)
			end
		end
	end
	local count2, lines2 = scanWords(scan, words, opts.limit or 10, opts.classes, opts.lineFn)
	count = count + count2
	for _, l in ipairs(lines2) do
		if #lines < 16 then lines[#lines + 1] = l end
	end
	if opts.extra then
		local okE, extra = pcall(opts.extra, scan)
		if okE and type(extra) == "table" then
			count = count + (extra.count or 0)
			for _, l in ipairs(extra.lines or {}) do
				if #lines < 20 then lines[#lines + 1] = l end
			end
		end
	end
	pushDetector(scan, key, title, how, count > 0 and "on" or "info",
		count > 0 and ((opts.summary or ("%d matches")):format(count)) or (opts.none or "nothing matched"), lines)
	return count
end

local function runCombatTools(scan)
	local out = { count = 0, lines = {} }
	local seen = {}
	local boxes = {}
	pcall(function() if LP and LP.Backpack then boxes[#boxes + 1] = LP.Backpack end end)
	pcall(function() if LP and LP.Character then boxes[#boxes + 1] = LP.Character end end)
	local words = { "damage", "hit", "attack", "sword", "gun", "blade", "weapon" }
	for _, box in ipairs(boxes) do
		local okK, kids = pcall(function() return box:GetDescendants() end)
		if okK and type(kids) == "table" then
			for i = 1, #kids do
				local t = kids[i]
				local okC, cls = pcall(function() return t.ClassName end)
				if okC and cls == "Tool" then
					local okN, nm = pcall(function() return tostring(t.Name) end)
					if okN then
						local lower = nm:lower()
						local hit = nil
						for _, w in ipairs(words) do
							if lower:find(w, 1, true) then hit = w break end
						end
						if hit then
							local path = fullPath(t)
							if not seen[path] then
								seen[path] = true
								out.count = out.count + 1
								if out.count <= 8 then
									out.lines[#out.lines + 1] = ("tool %s (%s)%s"):format(path, hit, attrLine(t, { "damage", "attack" }))
								end
							end
						end
					end
				end
			end
		end
	end
	return out
end

local function runLeaderstatsScan(scan, log)
	local how = "Reads your leaderstats folder and lists every stat the game tracks with its name, class and current value — the exact stat names a script must use."
	local lines = {}
	local count = 0
	local okF, folder = pcall(function() return LP:FindFirstChild("leaderstats") end)
	if okF and folder then
		local okK, kids = pcall(function() return folder:GetChildren() end)
		if okK and type(kids) == "table" then
			for i = 1, #kids do
				local k = kids[i]
				count = count + 1
				if count <= 12 then
					local okN, nm = pcall(function() return tostring(k.Name) end)
					local okC, cls = pcall(function() return tostring(k.ClassName) end)
					local v = readValueOf(k)
					lines[#lines + 1] = ("%s = %s [%s]"):format(okN and nm or "?", v or "?", okC and cls or "?")
				end
			end
		end
	end
	pushDetector(scan, "leaderstats", "LEADERSTATS", how, count > 0 and "on" or "info",
		count > 0 and ("%d stats in leaderstats"):format(count) or "no leaderstats folder found", lines)
	if log then log(("leaderstats · %d stats"):format(count), count > 0 and "amber" or "muted") end
end

local function runShopScan(scan, log)
	local how = "Looks for shop and store screens and frames and lists the buttons under them — the exact local click targets a script can press."
	local words = { "shop", "store", "buy", "offers", "market" }
	local lines, count = {}, 0
	for _, e in ipairs(scan.nameList or {}) do
		if e.class == "ScreenGui" or e.class == "Frame" or e.class == "ScrollingFrame" then
			local hit = nil
			for _, w in ipairs(words) do
				if e.lower:find(w, 1, true) then hit = w break end
			end
			if hit then
				count = count + 1
				if count <= 10 then
					local buttons = {}
					local okK, kids = pcall(function() return e.inst:GetDescendants() end)
					if okK and type(kids) == "table" then
						for j = 1, #kids do
							if #buttons >= 4 then break end
							local okB, cls = pcall(function() return kids[j].ClassName end)
							if okB and cls == "TextButton" then
								local okN, nm = pcall(function() return tostring(kids[j].Name) end)
								if okN then buttons[#buttons + 1] = nm end
							end
						end
					end
					lines[#lines + 1] = ("%s (%s)%s"):format(fullPath(e.inst), hit,
						#buttons > 0 and (" · buttons: " .. table.concat(buttons, ", ")) or "")
				end
			end
		end
	end
	pushDetector(scan, "shop", "SHOP UI", how, count > 0 and "on" or "info",
		count > 0 and ("%d shop-looking screens or frames"):format(count) or "no shop UI found", lines)
end

local function runCollectibleScan(scan, log)
	local how = "Finds parts that are touched to collect (coins, orbs, gems) and lists them with their class — firetouchinterest can touch them from anywhere."
	local words = { "coin", "orb", "collect", "gem", "star" }
	local lines, count = {}, 0
	for _, tr in ipairs(scan.touchList or {}) do
		local okP, par = pcall(function() return tr.Parent end)
		if okP and par then
			local okN, nm = pcall(function() return tostring(par.Name) end)
			if okN then
				local lower = nm:lower()
				local hit = nil
				for _, w in ipairs(words) do
					if lower:find(w, 1, true) then hit = w break end
				end
				if hit then
					count = count + 1
					if count <= 15 then
						local okC, cls = pcall(function() return tostring(par.ClassName) end)
						lines[#lines + 1] = ("[%s] %s (%s)"):format(okC and cls or "?", fullPath(par), hit)
					end
				end
			end
		end
	end
	lines[#lines + 1] = "firetouchinterest: " .. (hasFn("firetouchinterest") and "ready" or "missing")
	pushDetector(scan, "collectibles", "COLLECTIBLES", how, count > 0 and "on" or "info",
		count > 0 and ("%d collectible touch parts"):format(count) or "no coin or orb touch parts", lines)
end

local function runPortalScan(scan, log)
	local how = "Finds teleport pads and portals (parts or models named teleport, portal, warp) with their prompts, touches and destination hints."
	local words = { "teleport", "portal", "warp" }
	local lines, count = {}, 0
	local list = scan.nameList or {}
	for i = 1, #list do
		local e = list[i]
		if PARTS[e.class] then
			local hit = nil
			for _, w in ipairs(words) do
				if e.lower:find(w, 1, true) then hit = w break end
			end
			if hit then
				count = count + 1
				if count <= 10 then
					local path = fullPath(e.inst)
					local prompts = 0
					for _, p in ipairs(scan.prompts) do
						if tostring(p.path):sub(1, #path + 1) == path .. "." then prompts = prompts + 1 end
					end
					local hints = {}
					local okK, kids = pcall(function() return e.inst:GetChildren() end)
					if okK and type(kids) == "table" then
						for j = 1, #kids do
							local okC, cls = pcall(function() return kids[j].ClassName end)
							if okC and (cls == "StringValue" or cls == "IntValue" or cls == "NumberValue") then
								local okN, nm = pcall(function() return tostring(kids[j].Name) end)
								local v = readValueOf(kids[j])
								if okN and v then hints[#hints + 1] = nm .. "=" .. v end
							end
						end
					end
					lines[#lines + 1] = ("[%s] %s (%s)%s%s"):format(tostring(e.class), path, hit,
						prompts > 0 and (" · prompts: " .. tostring(prompts)) or "",
						#hints > 0 and (" · " .. table.concat(hints, ", ")) or "")
				end
			end
		end
		if i % 8000 == 0 then task.wait() end
	end
	pushDetector(scan, "portals", "PORTALS", how, count > 0 and "on" or "info",
		count > 0 and ("%d teleport or portal objects"):format(count) or "no teleport or portal names", lines)
end

local function runStageScan(scan, log)
	local how = "Lists spawn points and parts or folders named checkpoint, stage, level or wave, with the nearest one to you — the map's progress markers."
	local words = { "checkpoint", "stage", "wave", "level" }
	local lines, count = {}, 0
	local nearest, nearestD = nil, nil
	local root = nil
	pcall(function()
		local char = LP.Character
		if char then root = char:FindFirstChild("HumanoidRootPart") end
	end)
	local pos = nil
	if root then pcall(function() pos = root.Position end) end
	local list = scan.nameList or {}
	for i = 1, #list do
		local e = list[i]
		local isSpawn = e.class == "SpawnLocation"
		local hit = nil
		if not isSpawn and PARTS[e.class] then
			for _, w in ipairs(words) do
				if e.lower:find(w, 1, true) then hit = w break end
			end
		end
		if isSpawn or hit then
			count = count + 1
			local p = nil
			pcall(function() p = e.inst.Position end)
			local dist = nil
			if pos and p then
				local okD, d = pcall(function() return (p - pos).Magnitude end)
				if okD and type(d) == "number" then dist = d end
			end
			if dist and (not nearestD or dist < nearestD) then
				nearestD = dist
				nearest = e
			end
			if count <= 10 then
				lines[#lines + 1] = ("[%s] %s (%s)%s"):format(tostring(e.class), fullPath(e.inst),
					isSpawn and "spawn" or hit, dist and (" · " .. tostring(math.floor(dist)) .. " studs") or "")
			end
		end
		if i % 8000 == 0 then task.wait() end
	end
	if nearest then
		lines[#lines + 1] = ("nearest: %s"):format(fullPath(nearest.inst))
	end
	pushDetector(scan, "stages", "STAGES / CHECKPOINTS", how, count > 0 and "on" or "info",
		count > 0 and ("%d spawn or stage markers"):format(count) or "no spawns or stage names found", lines)
end

local function runNpcScan(scan, log)
	local how = "Lists humanoid models in the map that are not players (NPCs), with their names and prompt text — the world characters a script can talk to."
	local myChar = LP and LP.Character
	local lines, count = {}, 0
	for _, h in ipairs(scan.humList or {}) do
		local parent = nil
		pcall(function() parent = h.Parent end)
		if parent and parent ~= myChar then
			local inWs = false
			pcall(function() inWs = parent:IsDescendantOf(workspace) == true end)
			if inWs then
				count = count + 1
				if count <= 10 then
					local path = fullPath(parent)
					local promptText = ""
					for _, p in ipairs(scan.prompts) do
						if tostring(p.path):sub(1, #path + 1) == path .. "." then
							promptText = " · " .. tostring(p.action or "?") .. " / " .. tostring(p.object or "?")
							break
						end
					end
					lines[#lines + 1] = path .. promptText
				end
			end
		end
	end
	pushDetector(scan, "npcs", "NPCs", how, count > 0 and "on" or "info",
		count > 0 and ("%d humanoid NPCs in the map"):format(count) or "no NPC humanoids found", lines)
end

local function runEnemyScan(scan, log)
	local how = "Lists humanoid models named enemy, boss, monster, mob or guard (or with a health attribute) with MaxHealth — the combat targets."
	local words = { "enemy", "boss", "monster", "mob", "guard" }
	local myChar = LP and LP.Character
	local lines, count = {}, 0
	local seen = {}
	for _, h in ipairs(scan.humList or {}) do
		local parent = nil
		pcall(function() parent = h.Parent end)
		if parent and parent ~= myChar then
			local path = fullPath(parent)
			if not seen[path] then
				local lower = tostring(path):lower()
				local hit = nil
				for _, w in ipairs(words) do
					if lower:find(w, 1, true) then hit = w break end
				end
				local hasHp = attrLine(parent, { "health", "hp" }) ~= "" or attrLine(h, { "health", "hp" }) ~= ""
				if hit or hasHp then
					seen[path] = true
					count = count + 1
					if count <= 10 then
						local mh = nil
						pcall(function() mh = h.MaxHealth end)
						lines[#lines + 1] = ("%s (%s)%s"):format(path, hit or "health",
							mh and (" · MaxHealth " .. tostring(math.floor(mh))) or "")
					end
				end
			end
		end
	end
	pushDetector(scan, "enemies", "ENEMIES / BOSSES", how, count > 0 and "on" or "info",
		count > 0 and ("%d enemy-like humanoids"):format(count) or "no enemy-looking humanoids", lines)
end

local function runVehicleScan(scan, log)
	local how = "Lists models with a VehicleSeat (or named car, bike, vehicle, boat, plane) with seat count — sit locally with Seat:Sit."
	local lines, count = {}, 0
	local seen = {}
	local words = { "car", "bike", "vehicle", "boat", "plane", "truck" }
	local function addModel(inst, why)
		if not inst then return end
		local path = fullPath(inst)
		if seen[path] then return end
		seen[path] = true
		count = count + 1
		if count <= 10 then
			local seats = 0
			local okK, kids = pcall(function() return inst:GetDescendants() end)
			if okK and type(kids) == "table" then
				for j = 1, #kids do
					local okC, cls = pcall(function() return kids[j].ClassName end)
					if okC and cls == "VehicleSeat" then seats = seats + 1 end
				end
			end
			lines[#lines + 1] = ("%s (%s) · seats %d"):format(path, why, seats)
		end
	end
	for _, seat in ipairs(scan.seatList or {}) do
		local parent = nil
		pcall(function() parent = seat.Parent end)
		if parent then
			local model = parent
			pcall(function()
				while model and model ~= workspace and model.Parent ~= workspace and model.Parent ~= nil do
					model = model.Parent
				end
			end)
			addModel(model or parent, "seat")
		end
	end
	local list = scan.nameList or {}
	for i = 1, #list do
		local e = list[i]
		if e.class == "Model" or e.class == "VehicleSeat" then
			for _, w in ipairs(words) do
				if e.lower:find(w, 1, true) then
					addModel(e.inst, w)
					break
				end
			end
		end
		if i % 8000 == 0 then task.wait() end
	end
	pushDetector(scan, "vehicles", "VEHICLES", how, count > 0 and "on" or "info",
		count > 0 and ("%d vehicles or seats found"):format(count) or "no vehicles or seats found", lines)
end

local function runTimeCycleScan(scan, log)
	local how = "Reads Lighting clock time, brightness and shadows twice 2 seconds apart to say if the day changes on its own or is fixed."
	local lines = {}
	local t1, t2, bright, shadows = nil, nil, nil, nil
	pcall(function()
		local L = service("Lighting")
		t1 = tonumber(L.ClockTime) or 0
		bright = L.Brightness
		shadows = L.GlobalShadows
	end)
	task.wait(2)
	pcall(function()
		local L = service("Lighting")
		t2 = tonumber(L.ClockTime) or 0
	end)
	local moving = (t1 and t2 and math.abs(t2 - t1) > 0.01) == true
	lines[#lines + 1] = ("ClockTime %s → %s"):format(tostring(t1), tostring(t2))
	lines[#lines + 1] = ("Brightness = %s · GlobalShadows = %s"):format(tostring(bright), tostring(shadows))
	pushDetector(scan, "timecycle", "TIME CYCLE", how, moving and "on" or "info",
		moving and "the day moves on its own" or "the day is fixed (stopped clock)", lines)
end

local function runUiButtonScan(scan, log)
	local how = "Collects every TextButton in your PlayerGui, grouped by screen, with its name, text and path — the exact local click targets a script can press."
	local lines, count = {}, 0
	for i = 1, #(scan.guiList or {}) do
		local gui = scan.guiList[i]
		local inPlayerGui = false
		pcall(function()
			local pg = LP:FindFirstChild("PlayerGui")
			inPlayerGui = (pg ~= nil and gui:IsDescendantOf(pg) == true)
		end)
		if inPlayerGui then
			local okK, kids = pcall(function() return gui:GetDescendants() end)
			if okK and type(kids) == "table" then
				for j = 1, #kids do
					local okB, cls = pcall(function() return kids[j].ClassName end)
					if okB and cls == "TextButton" then
						count = count + 1
						if count <= 40 then
							local okN, nm = pcall(function() return tostring(kids[j].Name) end)
							local okT, tx = pcall(function() return tostring(kids[j].Text) end)
							lines[#lines + 1] = ("[%s] %s = %s · %s"):format(tostring(gui.Name),
								okN and nm or "?", okT and tx or "", fullPath(kids[j]))
						end
					end
				end
			end
		end
	end
	pushDetector(scan, "uibuttons", "UI BUTTONS", how, count > 0 and "on" or "info",
		count > 0 and ("%d TextButtons in PlayerGui"):format(count) or "no TextButtons in PlayerGui", lines)
end

local function runNetworkScan(scan, log)
	local how = "Shows ping, streaming and the camera type so scripts know the network baseline before trusting positions or speeds."
	local lines = {}
	local ping = nil
	pcall(function() ping = LP:GetNetworkPing() end)
	if ping then
		lines[#lines + 1] = ("ping ≈ %d ms"):format(math.floor((tonumber(ping) or 0) * 1000 + 0.5))
	else
		lines[#lines + 1] = "ping = ?"
	end
	local streaming = nil
	pcall(function() streaming = workspace.StreamingEnabled == true end)
	lines[#lines + 1] = "StreamingEnabled = " .. tostring(streaming)
	local camType, camSubject = "?", "?"
	pcall(function()
		local cam = workspace.CurrentCamera
		if cam then
			camType = tostring(cam.CameraType)
			if cam.CameraSubject then camSubject = tostring(cam.CameraSubject.ClassName) end
		end
	end)
	lines[#lines + 1] = ("CameraType = %s · CameraSubject = %s"):format(camType, camSubject)
	local parts = 0
	for _, e in ipairs(scan.nameList or {}) do
		if e.class == "Part" or e.class == "MeshPart" then parts = parts + 1 end
	end
	lines[#lines + 1] = ("parts in the tree: %d%s"):format(parts, streaming and " (more may stream in later)" or "")
	pushDetector(scan, "network", "NETWORK BASELINE", how, "info",
		("ping %s ms · streaming %s"):format(ping and tostring(math.floor((tonumber(ping) or 0) * 1000)) or "?", tostring(streaming)), lines)
end

local function runVerbScan(scan, log)
	local how = "Reads the action and object text of every prompt and lists the unique words with counts (Steal ×12, Open ×4) — the game's interaction vocabulary."
	local counts = {}
	for _, p in ipairs(scan.prompts) do
		for _, text in ipairs({ tostring(p.action or ""), tostring(p.object or "") }) do
			local first = text:match("([%a]+)")
			if first then
				local lower = first:lower()
				counts[lower] = (counts[lower] or 0) + 1
			end
		end
	end
	local sorted = {}
	for word, n in pairs(counts) do sorted[#sorted + 1] = { word = word, n = n } end
	table.sort(sorted, function(a, b) return a.n > b.n end)
	local lines = {}
	for i = 1, math.min(#sorted, 15) do
		lines[#lines + 1] = ("%s ×%d"):format(sorted[i].word, sorted[i].n)
	end
	pushDetector(scan, "verbs", "VERBS", how, #sorted > 0 and "on" or "info",
		#sorted > 0 and ("%d unique words from %d prompts"):format(#sorted, #scan.prompts) or "no prompt text to read", lines)
end

local MECH_SPECS = {
	{ key = "trade", title = "TRADE", how = "Scans remotes, UIs and values for trade, offer, accept or decline — the exact trade flow names a script needs.", words = { "trade", "offer", "accept", "decline" }, summary = "%d trade-looking matches", none = "no trade names found" },
	{ key = "rebirth", title = "REBIRTH", how = "Scans values, labels and remotes for rebirth, prestige or reborn, with the value when it is a value object.", words = { "rebirth", "prestige", "reborn" }, summary = "%d rebirth-looking matches", none = "no rebirth names found", lineFn = valueLine },
	{ key = "pets", title = "PETS", how = "Scans folders, values and UIs for pet, pets, inventory or equip — the pet system names.", words = { "pet", "pets", "inventory", "equip" }, summary = "%d pet or inventory matches", none = "no pet names found" },
	{ key = "gacha", title = "GACHA", how = "Scans remotes and buttons for egg, hatch, roll, spin or crate — the roll / gacha names.", words = { "egg", "hatch", "roll", "spin", "crate" }, summary = "%d gacha-looking matches", none = "no gacha names found" },
	{ key = "quests", title = "QUESTS", how = "Scans remotes, folders and labels for quest, mission, task, challenge or order.", words = { "quest", "mission", "task", "challenge", "order" }, summary = "%d quest or mission matches", none = "no quest names found" },
	{ key = "doors", title = "DOORS", how = "Finds doors, gates and keycards with their lock state attribute so scripts know the unlock condition name.", words = { "door", "gate", "keycard", "locked" }, classes = PARTS, summary = "%d door or lock matches", none = "no door names found", lineFn = function(e, hit) return ("[%s] %s (%s)%s"):format(e.class, fullPath(e.inst), hit, attrLine(e.inst, { "lock", "open", "key", "state" })) end },
	{ key = "combat", title = "COMBAT", how = "Scans remotes and tools for damage, hit, attack, slash, swing or stun with their Damage or Attack values.", words = { "damage", "hit", "attack", "slash", "swing", "stun" }, summary = "%d combat-looking matches", none = "no combat names found", extra = runCombatTools },
	{ key = "effects", title = "STATUS EFFECTS", how = "Scans remotes, values and labels for stun, slow, freeze, burn, poison, bleed or effect.", words = { "stun", "slow", "freeze", "burn", "poison", "bleed", "effect" }, summary = "%d effect-looking matches", none = "no effect names found" },
	{ key = "healing", title = "HEALING", how = "Scans values, buttons and remotes for heal, potion, med, healthpack or revive.", words = { "heal", "potion", "med", "healthpack", "revive" }, summary = "%d healing-looking matches", none = "no healing names found", lineFn = valueLine },
	{ key = "movement", title = "MOVEMENT MODIFIERS", how = "Finds attributes, values and remotes named speed, walkspeed, jump, jumppower, jumpheight or boost.", words = { "speed", "walkspeed", "jumppower", "jumpheight", "boost", "jump" }, summary = "%d movement modifier names", none = "no movement modifier names", lineFn = valueLine },
	{ key = "events", title = "EVENTS", how = "Scans names, labels and attributes for event, season, halloween, xmas, winter or limited.", words = { "event", "season", "halloween", "xmas", "christmas", "winter", "limited" }, summary = "%d event-looking matches", none = "no event names found" },
	{ key = "daily", title = "DAILY / COOLDOWNS", how = "Scans buttons, values and remotes for daily, reward, claim, cooldown or timer.", words = { "daily", "reward", "claim", "cooldown", "timer" }, summary = "%d daily or cooldown matches", none = "no daily or cooldown names", lineFn = valueLine },
	{ key = "upgrades", title = "UPGRADES", how = "Scans remotes, labels and values for upgrade, boost, x2, multiplier or buff.", words = { "upgrade", "boost", "x2", "multiplier", "buff" }, summary = "%d upgrade or boost matches", none = "no upgrade names found" },
	{ key = "loot", title = "LOOT / CHESTS", how = "Scans remotes, parts and folders for drop, loot, chest, crate or reward.", words = { "drop", "loot", "chest", "crate", "reward" }, summary = "%d loot-looking matches", none = "no loot names found" },
	{ key = "crafting", title = "CRAFTING", how = "Scans remotes and buttons for craft, fuse, combine or merge.", words = { "craft", "fuse", "combine", "merge" }, summary = "%d crafting-looking matches", none = "no crafting names found" },
	{ key = "auto", title = "AUTO / IDLE", how = "Scans remotes, values and buttons for auto, afk, idle or farm with their on/off value.", words = { "auto", "afk", "idle", "farm" }, summary = "%d auto or idle matches", none = "no auto names found", lineFn = valueLine },
	{ key = "level", title = "LEVEL / XP", how = "Scans values and labels for level, xp, exp, progress or mastery with their values.", words = { "level", "xp", "exp", "progress", "mastery" }, summary = "%d level or XP matches", none = "no level names found", lineFn = valueLine },
	{ key = "gamepasses", title = "GAMEPASSES", how = "Scans labels, buttons and attributes for gamepass, product, pass, robux or x2 with any product id attribute.", words = { "gamepass", "product", "pass", "robux", "x2" }, classes = { TextLabel = true, TextButton = true, ImageButton = true, StringValue = true, IntValue = true }, summary = "%d gamepass-looking matches", none = "no gamepass names found", lineFn = function(e, hit) return ("[%s] %s (%s)%s"):format(e.class, fullPath(e.inst), hit, attrLine(e.inst, { "id", "product", "pass" })) end },
}

local function runMechanicFinders(scan, log)
	if log then log("running 30 mechanic finders …", "cyan") end
	local specials = {
		runLeaderstatsScan, runShopScan, runCollectibleScan, runPortalScan, runStageScan,
		runNpcScan, runEnemyScan, runVehicleScan, runTimeCycleScan, runUiButtonScan,
		runNetworkScan, runVerbScan,
	}
	for _, fn in ipairs(specials) do
		local ok, err = pcall(fn, scan, log)
		if not ok and log then log("mechanic error · " .. tostring(err), "red") end
		task.wait()
	end
	for _, spec in ipairs(MECH_SPECS) do
		local ok, err = pcall(runWordMechanic, scan, log, spec.key, spec.title, spec.how, spec.words, spec)
		if not ok and log then log("mechanic error · " .. tostring(err), "red") end
		task.wait()
	end
end

local COLD_HOW = "Remotes that were never fired and have no client listener for 20 seconds while SPY or WATCH is on — old, dev or unused remotes are often the easiest targets."

local function runAllDetectors(scan, log)
	local order = {
		runSourceScan, runTemplateScan, runFireOnlyScan, runStatsAudit, runAdminUiScan,
		runAdminToolScan, runAttributeScan, runValueScan, runNilScan, runHookProbe,
		runUnreliableScan, runSafeZoneScan, runKeyStringScan, runScoreScan,
	}
	if log then log("running bypass detectors …", "cyan") end
	for _, fn in ipairs(order) do
		local ok, err = pcall(fn, scan, log)
		if not ok and log then
			log("detector error · " .. tostring(err), "red")
		end
		task.wait()
	end
	runMechanicFinders(scan, log)
	pushDetector(scan, "cold", "COLD REMOTES", COLD_HOW, "info", "waiting — turn SPY or WATCH on for 20s", {})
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
	runAllDetectors(scan, log)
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

-- ---- last scan on disk ---------------------------------------------------
local SAVE_FILE = "vpz_last_scan.txt"

local function splitTabs(line)
	local parts = {}
	local text = line .. "\t"
	local pos = 1
	while true do
		local s, e = text:find("\t", pos, true)
		if not s then break end
		parts[#parts + 1] = text:sub(pos, s - 1)
		pos = e + 1
	end
	return parts
end

local function saveScanToDisk(scan)
	if type(writefile) ~= "function" or not scan then return false end
	local out = {}
	local add = function(line) out[#out + 1] = line end
	add("VPZSAVE 1")
	add("place\t" .. tostring(game.PlaceId))
	add("time\t" .. os.date("%Y-%m-%d %H:%M:%S"))
	add("executor\t" .. tostring(scan.executor or "?"))
	add("nodes\t" .. tostring((scan.nodes or 0) + (scan.extraNodes or 0)))
	local count = 0
	for _, r in ipairs(scan.remotes) do
		local flags = {}
		if r.outside then flags[#flags + 1] = "OUTSIDE" end
		if r.hot then flags[#flags + 1] = "HOT" end
		if r.listeners then flags[#flags + 1] = "listeners=" .. tostring(r.listeners) end
		add("R\t" .. tostring(r.class) .. "\t" .. tostring(r.path) .. "\t" .. tostring(r.parentClass or "nil") .. "\t" .. table.concat(flags, ","))
		count = count + 1
		if count >= 500 then break end
	end
	for _, f in ipairs(scan.bypass) do
		add("B\t" .. tostring(f.state) .. "\t" .. tostring(f.title) .. "\t" .. tostring(f.detail))
	end
	return pcall(writefile, SAVE_FILE, table.concat(out, "\n"))
end

local function loadScanFromDisk()
	if type(readfile) ~= "function" then return nil end
	local ok, content = pcall(readfile, SAVE_FILE)
	if not ok or type(content) ~= "string" or #content == 0 then return nil end
	local lines = {}
	for line in (content .. "\n"):gmatch("([^\n]*)\n") do lines[#lines + 1] = line end
	if lines[1] ~= "VPZSAVE 1" then return nil end
	local scan = newScan()
	scan.saved = true
	scan.endedAt = os.clock()
	scan.elapsed = nil
	scan.savedPlace = "?"
	scan.savedTime = "?"
	for i = 2, #lines do
		local parts = splitTabs(lines[i])
		local tag = parts[1]
		if tag == "place" then
			scan.savedPlace = tostring(parts[2] or "?")
		elseif tag == "time" then
			scan.savedTime = tostring(parts[2] or "?")
		elseif tag == "executor" then
			scan.executor = tostring(parts[2] or "?")
		elseif tag == "nodes" then
			scan.nodes = tonumber(parts[2]) or 0
		elseif tag == "R" then
			local class = tostring(parts[2] or "RemoteEvent")
			local path = tostring(parts[3] or "?")
			local rec = {
				inst = nil,
				class = class,
				name = tostring(path:match("([^%.]+)$") or path),
				path = path,
				parentClass = tostring(parts[4] or "nil"),
				listeners = nil,
				outside = false,
				hot = false,
				hotWord = nil,
				calls = 0,
				new = false,
				saved = true,
			}
			for flag in ((parts[5] or "") .. ","):gmatch("([^,]*),") do
				if flag == "OUTSIDE" then
					rec.outside = true
				elseif flag == "HOT" then
					rec.hot = true
				elseif flag:sub(1, 10) == "listeners=" then
					rec.listeners = tonumber(flag:sub(11))
				end
			end
			scan.remotes[#scan.remotes + 1] = rec
		elseif tag == "B" then
			pushFinding(scan, parts[3] or "?", parts[4] or "", parts[2] or "info")
		end
	end
	local hotCount = 0
	for _, r in ipairs(scan.remotes) do
		if r.hot then hotCount = hotCount + 1 end
	end
	scan.hotCount = hotCount
	return scan
end

local function computeDiff(prev, cur)
	if not prev or not cur then return nil end
	if tostring(prev.savedPlace or "") ~= tostring(game.PlaceId) then return nil end
	local before, after = {}, {}
	for _, r in ipairs(prev.remotes) do before[r.path] = r end
	for _, r in ipairs(cur.remotes) do after[r.path] = r end
	local added, removed, changes = {}, {}, {}
	for path, r in pairs(after) do
		local old = before[path]
		if not old then
			added[#added + 1] = r
		else
			local from = old.listeners or 0
			local to = r.listeners or 0
			if from ~= to then
				changes[#changes + 1] = { path = path, from = from, to = to }
			end
		end
	end
	for path, r in pairs(before) do
		if not after[path] then removed[#removed + 1] = r end
	end
	table.sort(added, function(a, b) return tostring(a.path) < tostring(b.path) end)
	table.sort(removed, function(a, b) return tostring(a.path) < tostring(b.path) end)
	table.sort(changes, function(a, b) return tostring(a.path) < tostring(b.path) end)
	return {
		added = added,
		removed = removed,
		changes = changes,
		prevTime = tostring(prev.savedTime or "?"),
	}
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
local ui = {
	tab = "scanner",
	sendPick = { summary = true, targets = true, bypassdet = true, bypass = true, remotes = true, interactions = true, checks = true, diff = true },
}
local connections = {}
local scanning = false
local api = nil
local keyCode = Enum.KeyCode.RightControl
local dragging = false
local dragStart = nil
local dragOrigin = nil
local spy = { active = false, calls = 0, index = nil, restore = nil }
local watch = { active = false, running = false, found = 0 }
local queueRefresh
local openSheet
local closeSheet
local toggleSpy
local loadOffer
local setTab
local renderSend
local renderBypass
local refreshSendBar

local function track(conn)
	connections[#connections + 1] = conn
	return conn
end

local function destroyHub()
	if watch.active then watch.active = false end
	if spy.active then
		if spy.restore then pcall(spy.restore) end
		spy.restore = nil
		spy.active = false
	end
	if ui.gameState then
		for key, st in pairs(ui.gameState) do
			if st.host then
				if type(st.host.stop) == "function" then pcall(st.host.stop) end
				local def = ui.gameTabs and ui.gameTabs[key]
				if def and GENV[def.hostKey] == st.host then GENV[def.hostKey] = nil end
			end
		end
	end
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
	local counts = { remotes = 0, hot = 0, fire = 0, bypass = 0 }
	local scan = ui.scan
	if scan then
		counts.remotes = #scan.remotes
		counts.bypass = #scan.bypass
		local hotCount, fireCount = 0, 0
		for _, r in ipairs(scan.remotes) do
			if isInteresting(r) then hotCount = hotCount + 1 end
			if isFireOnly(r) or r.fireOnly then fireCount = fireCount + 1 end
		end
		counts.hot = hotCount
		counts.fire = fireCount
	end
	for key, chip in pairs(ui.chips) do
		local text = chip.label .. " " .. fmt(counts[key] or 0)
		chip.btn.Text = text
		chip.btn.Size = UDim2.fromOffset(math.max(52, 18 + #text * 7), 26)
	end
end

local function recordTemplate(path, text)
	if type(path) ~= "string" or type(text) ~= "string" or text == "" then return end
	if #text > 160 then text = text:sub(1, 160) end
	templates[path] = text
	local scan = ui.scan
	if not scan then return end
	for _, r in ipairs(scan.remotes) do
		if r.path == path then
			r.template = text
			local label = r._path
			if label and label.Parent ~= nil then
				label.Text = tostring(r.path) .. "  →  " .. text
			end
			break
		end
	end
end

-- ---- badges + spy ---------------------------------------------------------
local function badgeTextFor(r)
	local badges = {}
	if (r.score or 0) > 0 then badges[#badges + 1] = "S" .. tostring(r.score) end
	if r.new then badges[#badges + 1] = "NEW" end
	if r.saved then badges[#badges + 1] = "SAVED" end
	if r.outside then badges[#badges + 1] = "OUT" end
	if r.unreliable then badges[#badges + 1] = "UNREL" end
	if r.hot then badges[#badges + 1] = "HOT" end
	if isFireOnly(r) then badges[#badges + 1] = "FIRE" end
	if r.listeners then badges[#badges + 1] = "×" .. tostring(r.listeners) end
	if (r.calls or 0) > 0 then badges[#badges + 1] = "call" .. tostring(r.calls) end
	return #badges > 0 and table.concat(badges, " ") or ""
end

local function badgeColorFor(r)
	if r.outside then return COLOR.cyan end
	if r.new then return COLOR.green end
	if r.hot or r.unreliable or isFireOnly(r) or (r.listeners or 0) > 0 or (r.calls or 0) > 0 or (r.score or 0) >= 6 then return COLOR.amber end
	return COLOR.muted
end

local function updateCardBadge(r)
	local label = r._badge
	if label and label.Parent ~= nil then
		label.Text = badgeTextFor(r)
		label.TextColor3 = badgeColorFor(r)
	end
end

local function briefArgs(pack)
	local n = pack.n or #pack
	if n == 0 then return "()" end
	local parts = {}
	for i = 1, math.min(n, 4) do
		local v = pack[i]
		local t = type(v)
		if t == "string" then
			local s = v
			if #s > 32 then s = s:sub(1, 32) .. "…" end
			parts[i] = string.format("%q", s)
		elseif t == "table" then
			parts[i] = "{table}"
		else
			parts[i] = tostring(v)
		end
	end
	if n > 4 then parts[#parts + 1] = "+" .. tostring(n - 4) end
	return "(" .. table.concat(parts, ", ") .. ")"
end

local function spyRecord(inst, method, pack)
	local scan = ui.scan
	if not scan then return end
	local record = spy.index and spy.index[inst]
	if not record then
		local okP, path = pcall(function() return inst:GetFullName() end)
		if okP and type(path) == "string" then
			for _, r in ipairs(scan.remotes) do
				if r.path == path then
					record = r
					break
				end
			end
			if record and spy.index then spy.index[inst] = record end
		end
	end
	local name = "?"
	if record then
		name = record.name
		record.calls = (record.calls or 0) + 1
		local tpl = templateFromPack(pack)
		if tpl ~= "" then recordTemplate(record.path, tpl) end
		updateCardBadge(record)
	else
		local okN, n = pcall(function() return tostring(inst.Name) end)
		if okN then name = n end
	end
	spy.calls = spy.calls + 1
	log(("spy · %s:%s %s"):format(tostring(name), tostring(method), briefArgs(pack)), "green")
end

local function refreshSpyButton()
	if not ui.spyBtn then return end
	if spy.active then
		ui.spyBtn.BackgroundColor3 = COLOR.green
		ui.spyBtn.TextColor3 = COLOR.bg
		ui.spyBtn.Text = "SPY ON"
	else
		ui.spyBtn.BackgroundColor3 = COLOR.raised
		ui.spyBtn.TextColor3 = COLOR.muted
		ui.spyBtn.Text = "SPY"
	end
end

local function startSpy()
	if spy.active then return end
	local hookMM = getFn("hookmetamethod")
	local getNCM = getFn("getnamecallmethod")
	if not hookMM or not getNCM then
		log("spy · hookmetamethod / getnamecallmethod missing in this executor", "red")
		return
	end
	spy.index = {}
	if ui.scan then
		for _, r in ipairs(ui.scan.remotes) do
			if r.inst then spy.index[r.inst] = r end
		end
	end
	local old
	local wrapper = function(self, ...)
		local okM, method = pcall(getNCM)
		if okM and (method == "FireServer" or method == "InvokeServer" or method == "Fire" or method == "Invoke") then
			local pack = nil
			local okPack = pcall(function(...)
				pack = { n = select("#", ...), ... }
			end, ...)
			if okPack and pack then
				pcall(spyRecord, self, method, pack)
			end
		end
		return old(self, ...)
	end
	local newc = getFn("newcclosure")
	if newc then
		local okW, wrapped = pcall(newc, wrapper)
		if okW and type(wrapped) == "function" then wrapper = wrapped end
	end
	local okH, original = pcall(hookMM, game, "__namecall", wrapper)
	if not okH or type(original) ~= "function" then
		log("spy · hookmetamethod failed · " .. tostring(original), "red")
		return
	end
	old = original
	spy.restore = function()
		pcall(hookMM, game, "__namecall", old)
	end
	spy.active = true
	spy.calls = 0
	log("spy on · watching FireServer / InvokeServer / Fire / Invoke", "green")
end

local function stopSpy()
	if not spy.active then return end
	if spy.restore then pcall(spy.restore) end
	spy.restore = nil
	spy.active = false
	log(("spy off · %d call%s seen"):format(spy.calls, spy.calls == 1 and "" or "s"), "muted")
end

toggleSpy = function()
	if spy.active then
		stopSpy()
	else
		startSpy()
	end
	refreshSpyButton()
end

-- ---- watch mode -----------------------------------------------------------
local toggleWatch

local function refreshWatchButton()
	if not ui.watchBtn then return end
	if watch.active then
		ui.watchBtn.BackgroundColor3 = COLOR.green
		ui.watchBtn.TextColor3 = COLOR.bg
		ui.watchBtn.Text = "WATCH ON"
	else
		ui.watchBtn.BackgroundColor3 = COLOR.raised
		ui.watchBtn.TextColor3 = COLOR.muted
		ui.watchBtn.Text = "WATCH"
	end
end

local function watchTick()
	local scan = ui.scan
	if not scan then return end
	local ok, descendants = pcall(function() return game:GetDescendants() end)
	if not ok or type(descendants) ~= "table" then return end
	local added = 0
	for i = 1, #descendants do
		local inst = descendants[i]
		local okC, class = pcall(function() return inst.ClassName end)
		if okC and type(class) == "string" then
			if REMOTE_TAG[class] then
				if not (scan.remoteSeen and scan.remoteSeen[inst]) then
					local rec = adoptRemote(scan, inst, class)
					if rec then
						rec.new = true
						added = added + 1
						log(("watch · new remote · [%s] %s"):format(class, rec.path), "amber")
					end
				end
			elseif class == "ProximityPrompt" then
				if not (scan.promptSeen and scan.promptSeen[inst]) then
					local p = addPrompt(scan, inst)
					if p then
						added = added + 1
						log(("watch · new prompt · %s"):format(tostring(p.path)), "amber")
					end
				end
			elseif class == "ClickDetector" then
				if not (scan.clickerSeen and scan.clickerSeen[inst]) then
					local c = addClicker(scan, inst)
					if c then
						added = added + 1
						log(("watch · new click detector · %s"):format(tostring(c.path)), "amber")
					end
				end
			elseif class == "Script" or class == "LocalScript" or class == "ModuleScript" then
				local okN, name = pcall(function() return tostring(inst.Name) end)
				if okN and isCheckName(name) then
					local path = fullPath(inst)
					if not (scan.checkSeen and scan.checkSeen[path]) then
						addCheckScript(scan, path, name)
						added = added + 1
						log(("watch · new check script · %s"):format(path), "amber")
					end
				end
			end
		end
		if i % 4000 == 0 then task.wait() end
	end
	if added > 0 then
		watch.found = watch.found + added
		updateChips()
		updateStats()
		queueRefresh()
		if ui.tab == "send" then renderSend() end
	end
end

local function startWatch()
	if watch.active then return end
	if not ui.scan then
		log("watch · no scan yet — press RESCAN first", "amber")
		return
	end
	watch.active = true
	watch.found = 0
	log("watch on · checking every 4s for new remotes / prompts / checks", "green")
	refreshWatchButton()
	if watch.running then return end
	watch.running = true
	task.spawn(function()
		while watch.active do
			task.wait(4)
			if watch.active then
				local ok, err = pcall(watchTick)
				if not ok then
					log("watch error · " .. tostring(err), "red")
				end
			end
		end
		watch.running = false
	end)
end

local function stopWatch()
	if not watch.active then return end
	watch.active = false
	log(("watch off · %d new found"):format(watch.found), "muted")
	refreshWatchButton()
end

toggleWatch = function()
	if watch.active then
		stopWatch()
	else
		startWatch()
	end
end

-- ---- list rows ------------------------------------------------------------
local function addRemoteRow(r, order)
	local card = new("TextButton", {
		Parent = ui.listView, Name = "Card", LayoutOrder = order,
		Size = UDim2.fromOffset(CARD_W, 44),
		BackgroundTransparency = 0, BorderSizePixel = 0,
		BackgroundColor3 = COLOR.surface,
		AutoButtonColor = false, Text = "",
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

	local badgeLabel = new("TextLabel", {
		Parent = card,
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -8, 0, 7),
		Size = UDim2.fromOffset(120, 15),
		BackgroundTransparency = 1,
		Font = Enum.Font.Code, TextSize = 9,
		Text = badgeTextFor(r),
		TextXAlignment = Enum.TextXAlignment.Right,
		TextTruncate = Enum.TextTruncate.AtEnd,
		TextColor3 = badgeColorFor(r),
	})
	r._badge = badgeLabel

	local nameLabel = new("TextLabel", {
		Parent = card,
		Position = UDim2.fromOffset(60, 6),
		Size = UDim2.fromOffset(CARD_W - 60 - 126, 17),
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
		Text = r.template and (tostring(r.path) .. "  →  " .. tostring(r.template)) or tostring(r.path),
		TextXAlignment = Enum.TextXAlignment.Left,
		TextTruncate = Enum.TextTruncate.AtEnd,
		TextColor3 = COLOR.muted,
	})
	r._path = pathLabel

	local pressStart = nil
	card.InputBegan:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			pressStart = os.clock()
		end
	end)
	card.Activated:Connect(function()
		local held = pressStart and (os.clock() - pressStart) or 0
		pressStart = nil
		if held >= 0.45 then
			if copyText(r.path) then
				badgeLabel.Text = "COPIED"
				badgeLabel.TextColor3 = COLOR.green
				task.delay(1.2, function()
					if badgeLabel.Parent ~= nil then
						updateCardBadge(r)
					end
				end)
				log("copied path · " .. tostring(r.path), "green")
			else
				log("clipboard failed", "red")
			end
		else
			openSheet(r)
		end
	end)
	card.MouseEnter:Connect(function()
		card.BackgroundColor3 = COLOR.raised
	end)
	card.MouseLeave:Connect(function()
		card.BackgroundColor3 = COLOR.surface
	end)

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

local function addOfferRow(offer, order)
	local card = new("TextButton", {
		Parent = ui.listView, Name = "Card", LayoutOrder = order,
		Size = UDim2.fromOffset(CARD_W, 46),
		BackgroundTransparency = 0, BorderSizePixel = 0,
		BackgroundColor3 = COLOR.surface,
		AutoButtonColor = false, Text = "",
	})
	corner(card, 8)
	stroke(card, COLOR.amber, 1)

	local dot = new("Frame", {
		Parent = card,
		Position = UDim2.fromOffset(10, 20),
		Size = UDim2.fromOffset(6, 6),
		BackgroundTransparency = 0, BorderSizePixel = 0,
		BackgroundColor3 = COLOR.amber,
	})
	corner(dot, 3)

	local title = new("TextLabel", {
		Parent = card,
		Position = UDim2.fromOffset(24, 6),
		Size = UDim2.fromOffset(CARD_W - 34, 17),
		BackgroundTransparency = 1,
		Font = Enum.Font.GothamSemibold, TextSize = 12,
		Text = "SAVED SCAN · place " .. tostring(offer.savedPlace or "?"),
		TextXAlignment = Enum.TextXAlignment.Left,
		TextTruncate = Enum.TextTruncate.AtEnd,
		TextColor3 = COLOR.text,
	})

	local sub = new("TextLabel", {
		Parent = card,
		Position = UDim2.fromOffset(24, 25),
		Size = UDim2.fromOffset(CARD_W - 34, 13),
		BackgroundTransparency = 1,
		Font = Enum.Font.Code, TextSize = 10,
		Text = ("tap to load · %s · %d remotes"):format(tostring(offer.savedTime or "?"), #offer.remotes),
		TextXAlignment = Enum.TextXAlignment.Left,
		TextTruncate = Enum.TextTruncate.AtEnd,
		TextColor3 = COLOR.amber,
	})

	card.Activated:Connect(function() loadOffer() end)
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

	if ui.offer and ui.filter == "remotes" then
		order = order + 1
		addOfferRow(ui.offer, order)
		count = count + 1
	end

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
					local sa, sb = a.score or 0, b.score or 0
					if sa ~= sb then return sa > sb end
					local la, lb = a.listeners or -1, b.listeners or -1
					if la ~= lb then return la > lb end
					return tostring(a.name) < tostring(b.name)
				end)
			elseif ui.filter == "fire" then
				list = {}
				for _, r in ipairs(scan.remotes) do
					if isFireOnly(r) or r.fireOnly then list[#list + 1] = r end
				end
				table.sort(list, function(a, b)
					local sa, sb = a.score or 0, b.score or 0
					if sa ~= sb then return sa > sb end
					return tostring(a.path) < tostring(b.path)
				end)
			end
			for _, r in ipairs(list) do
				order = order + 1
				addRemoteRow(r, order)
				count = count + 1
			end
		end
	end

	ui.emptyLabel.Visible = count == 0 and ui.tab == "scanner"
	if count == 0 then
		if scanning then
			ui.emptyLabel.Text = "Scanning…"
		elseif scan and ui.filter == "bypass" then
			ui.emptyLabel.Text = "No bypass findings yet — press RESCAN."
		elseif scan and ui.filter == "hot" then
			ui.emptyLabel.Text = "No hot remotes. Try REMOTES for the full list."
		elseif scan and ui.filter == "fire" then
			ui.emptyLabel.Text = "No fire-only remotes — every remote has a client listener."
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
	if ui.tab == "send" then
		renderSend()
		refreshSendBar()
	elseif ui.tab == "bypass" then
		renderBypass()
	end
end

local refreshQueued = false
queueRefresh = function()
	if refreshQueued then return end
	refreshQueued = true
	task.delay(0.35, function()
		refreshQueued = false
		if ui.listView then refreshAll() end
	end)
end

local function onRemoteAdded(inst)
	local scan = ui.scan
	if not scan then return end
	local okC, class = pcall(function() return inst.ClassName end)
	if not okC or type(class) ~= "string" or not REMOTE_TAG[class] then return end
	if scan.remoteSeen and scan.remoteSeen[inst] then return end
	local rec = adoptRemote(scan, inst, class)
	if not rec then return end
	rec.new = true
	log(("new remote · [%s] %s"):format(class, rec.path), "amber")
	updateChips()
	updateStats()
	queueRefresh()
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

-- ---- fire sheet -----------------------------------------------------------
local fireMemory = {}

local function parseArgs(text)
	local raw = tostring(text or "")
	if raw:match("^%s*$") then return {} end
	local chunk, err = loadstring("return {" .. raw .. "}", "VPZArgs")
	if not chunk then
		error("arguments: " .. tostring(err))
	end
	local ok, args = pcall(chunk)
	if not ok then
		error("arguments: " .. tostring(args))
	end
	if type(args) ~= "table" then
		error("arguments must be Lua values, comma separated")
	end
	return args
end

local function describeValue(v)
	local t = type(v)
	if t == "string" then
		local s = v
		if #s > 160 then s = s:sub(1, 160) .. "…" end
		return string.format("%q", s)
	end
	if t == "table" then
		local ok, count = pcall(function() return #v end)
		if ok and type(count) == "number" then return "table(" .. tostring(count) .. ")" end
		return "table"
	end
	local ok, text = pcall(tostring, v)
	if ok then return tostring(text) end
	return t
end

local function remoteCall(r, args)
	local inst = r.inst
	if not inst then error("remote not in memory — press RESCAN first") end
	local unpacker = table.unpack or unpack
	local n = #args
	if r.class == "RemoteEvent" or r.class == "UnreliableRemoteEvent" then
		inst:FireServer(unpacker(args, 1, n))
		return "fired"
	elseif r.class == "RemoteFunction" then
		return inst:InvokeServer(unpacker(args, 1, n))
	elseif r.class == "BindableEvent" then
		inst:Fire(unpacker(args, 1, n))
		return "fired"
	elseif r.class == "BindableFunction" then
		return inst:Invoke(unpacker(args, 1, n))
	end
	error("unknown remote class " .. tostring(r.class))
end

local function setSheetResult(ok, text)
	if not ui.resultLabel then return end
	ui.resultLabel.Text = tostring(text or "")
	ui.resultLabel.TextColor3 = ok and COLOR.green or COLOR.red
end

local function doFire()
	local r = ui.sheetRemote
	if not r then return end
	local text = ""
	if ui.argsBox then text = tostring(ui.argsBox.Text or "") end
	fireMemory[r.path] = text
	if not r.inst then
		setSheetResult(false, "remote not in memory (saved scan) — press RESCAN first")
		return
	end
	local okParse, args = pcall(parseArgs, text)
	if not okParse then
		setSheetResult(false, tostring(args))
		return
	end
	local tpl = templateFromArgs(args)
	if tpl ~= "" then recordTemplate(r.path, tpl) end
	local isFn = r.class == "RemoteFunction" or r.class == "BindableFunction"
	if ui.resultLabel then
		ui.resultLabel.Text = isFn and "invoking…" or "firing…"
		ui.resultLabel.TextColor3 = COLOR.muted
	end
	log(("%s · %s · args %s"):format(isFn and "invoke" or "fire", tostring(r.name), text ~= "" and ("(" .. text .. ")") or "(none)"), "cyan")
	task.spawn(function()
		local packed = { pcall(remoteCall, r, args) }
		if packed[1] ~= true then
			local errText = tostring(packed[2] or "unknown error")
			setSheetResult(false, errText)
			log(("error · %s · %s"):format(tostring(r.name), errText), "red")
			return
		end
		if isFn then
			if #packed <= 1 then
				setSheetResult(true, "returned nothing")
			else
				local parts = {}
				for i = 2, #packed do
					parts[#parts + 1] = describeValue(packed[i])
				end
				setSheetResult(true, "returned: " .. table.concat(parts, ", "))
			end
		else
			setSheetResult(true, "fired · " .. os.date("%H:%M:%S"))
		end
	end)
end

openSheet = function(r)
	if not ui.sheet or not r then return end
	ui.sheetRemote = r
	if ui.sheetTag then ui.sheetTag.Text = REMOTE_TAG[r.class] or "REMOTE" end
	if ui.sheetName then ui.sheetName.Text = tostring(r.name) end
	if ui.sheetPath then ui.sheetPath.Text = tostring(r.path) end
	if ui.argsBox then ui.argsBox.Text = fireMemory[r.path] or r.template or templates[r.path] or "" end
	local isFn = r.class == "RemoteFunction" or r.class == "BindableFunction"
	if ui.actionBtn then ui.actionBtn.Text = isFn and "INVOKE" or "FIRE" end
	if ui.resultLabel then
		if r.inst then
			ui.resultLabel.Text = isFn and "InvokeServer · returns the server reply" or "FireServer · sends the arguments to the server"
			ui.resultLabel.TextColor3 = COLOR.muted
		else
			ui.resultLabel.Text = "saved scan · no live instance — press RESCAN to fire this remote"
			ui.resultLabel.TextColor3 = COLOR.amber
		end
	end
	ui.sheet.Visible = true
end

closeSheet = function()
	if ui.sheetRemote and ui.argsBox then
		fireMemory[ui.sheetRemote.path] = tostring(ui.argsBox.Text or "")
	end
	if ui.sheet then ui.sheet.Visible = false end
	ui.sheetRemote = nil
end

loadOffer = function()
	if not ui.offer then return end
	local saved = ui.offer
	ui.offer = nil
	ui.scan = saved
	ui.filter = "remotes"
	styleChips()
	setStatus("SAVED", "amber")
	log(("saved scan loaded · %d remotes · place %s"):format(#saved.remotes, tostring(saved.savedPlace or "?")), "amber")
	refreshAll()
	if ui.statTime then ui.statTime.Text = "saved" end
end

-- ---- send tab: what to send back -------------------------------------------
local SEND_KEYS = { "summary", "targets", "bypassdet", "bypass", "remotes", "checks", "interactions", "diff" }

local function getSendSection(key)
	local scan = ui.scan
	if not scan then return nil end

	if key == "summary" then
		return {
			key = key,
			tier = "1 FIRST",
			title = "SUMMARY",
			why = "Place, job, executor, identity and scan counts — the header for the whole pack.",
			preview = ("place %s · %d remotes · %d bypass · %d prompts"):format(
				tostring(scan.savedPlace or game.PlaceId), #scan.remotes, countGood(scan), #scan.prompts),
			lines = {
				"=== VPZ HUB SEND · SUMMARY ===",
				("place=%s  job=%s  time=%s"):format(tostring(game.PlaceId), tostring(game.JobId), os.date("%Y-%m-%d %H:%M:%S")),
				("executor=%s  identity=%s"):format(tostring(scan.executor or "?"), tostring(scan.identity ~= nil and scan.identity or "?")),
				("instances=%d  remotes=%d  prompts=%d  clickers=%d  touches=%d  bypass_on=%d  scan=%s"):format(
					(scan.nodes or 0) + (scan.extraNodes or 0), #scan.remotes, #scan.prompts, #scan.clickers,
					scan.touches or 0, countGood(scan), fmtSec(scan.elapsed or 0)),
			},
		}
	end

	if key == "bypass" then
		local lines = {}
		lines[#lines + 1] = ("=== VPZ HUB SEND · BYPASS (%d) ==="):format(#scan.bypass)
		local names = {}
		for _, f in ipairs(scan.bypass) do
			local mark = "+"
			if f.state == "off" then
				mark = "-"
			elseif f.state == "info" then
				mark = "~"
			end
			lines[#lines + 1] = ("%s %s | %s"):format(mark, f.title, f.detail)
			if f.state == "on" and #names < 6 then names[#names + 1] = f.title end
		end
		return {
			key = key,
			tier = "4 HIGH",
			title = "BYPASS",
			why = "Bypass methods found: executor API, game metatable, listeners, prompts, hot names.",
			preview = #names > 0 and ("on: " .. table.concat(names, ", ")) or "nothing flagged as on",
			lines = lines,
		}
	end

	if key == "remotes" then
		local lines = {}
		lines[#lines + 1] = ("=== VPZ HUB SEND · REMOTES (%d) ==="):format(#scan.remotes)
		local hotCount, listenerCount, outsideCount = 0, 0, 0
		for i, r in ipairs(scan.remotes) do
			if r.hot then hotCount = hotCount + 1 end
			if (r.listeners or 0) > 0 then listenerCount = listenerCount + 1 end
			if r.outside then outsideCount = outsideCount + 1 end
			if i <= 400 then
				local flags = {}
				if r.new then flags[#flags + 1] = "NEW" end
				if r.saved then flags[#flags + 1] = "SAVED" end
				if r.outside then flags[#flags + 1] = "OUTSIDE" end
				if r.hot then flags[#flags + 1] = "HOT:" .. tostring(r.hotWord or "?") end
				if r.listeners then flags[#flags + 1] = "listeners=" .. tostring(r.listeners) end
				lines[#lines + 1] = ("[%s] %s | parent=%s | %s"):format(
					r.class, r.path, tostring(r.parentClass or "nil"), #flags > 0 and table.concat(flags, " ") or "-")
			end
		end
		if #scan.remotes > 400 then
			lines[#lines + 1] = ("... +%d more"):format(#scan.remotes - 400)
		end
		return {
			key = key,
			tier = "5 HIGH",
			title = "REMOTES",
			why = "Every RemoteEvent / RemoteFunction / Unreliable / Bindable with path, parent, listeners and flags.",
			preview = ("%d hot · %d with listeners · %d outside the tree"):format(hotCount, listenerCount, outsideCount),
			lines = lines,
		}
	end

	if key == "interactions" then
		local lines = {}
		lines[#lines + 1] = ("=== VPZ HUB SEND · INTERACTIONS · prompts=%d clickers=%d touches=%d ==="):format(
			#scan.prompts, #scan.clickers, scan.touches or 0)
		for i, p in ipairs(scan.prompts) do
			if i > 60 then
				lines[#lines + 1] = ("... +%d more prompts"):format(#scan.prompts - 60)
				break
			end
			lines[#lines + 1] = ("[prompt] %s | %s / %s | hold=%s dist=%s enabled=%s"):format(
				p.path, p.action, p.object, tostring(p.hold), tostring(p.dist), tostring(p.enabled))
		end
		for i, c in ipairs(scan.clickers) do
			if i > 30 then
				lines[#lines + 1] = ("... +%d more clickers"):format(#scan.clickers - 30)
				break
			end
			lines[#lines + 1] = ("[click] %s | dist=%s"):format(c.path, tostring(c.dist))
		end
		return {
			key = key,
			tier = "7 OK",
			title = "INTERACTIONS",
			why = "Proximity prompts, click detectors and touch transmitters — the interaction bypass surface.",
			preview = ("%d prompts · %d clickers · %s touches"):format(#scan.prompts, #scan.clickers, fmt(scan.touches or 0)),
			lines = lines,
		}
	end

	if key == "checks" then
		local lines = {}
		lines[#lines + 1] = ("=== VPZ HUB SEND · CHECK SCRIPTS (%d) ==="):format(#scan.checkScripts)
		for i, s in ipairs(scan.checkScripts) do
			if i > 40 then
				lines[#lines + 1] = ("... +%d more"):format(#scan.checkScripts - 40)
				break
			end
			lines[#lines + 1] = ("[check] %s"):format(s.path)
		end
		lines[#lines + 1] = ""
		lines[#lines + 1] = ("=== VPZ HUB SEND · HOT REMOTES (%d) ==="):format(scan.hotCount or 0)
		local listed = 0
		for _, r in ipairs(scan.remotes) do
			if r.hot then
				listed = listed + 1
				if listed > 60 then break end
				lines[#lines + 1] = ("[hot] %s | %s | %s"):format(r.class, r.path, tostring(r.hotWord or "?"))
			end
		end
		return {
			key = key,
			tier = "6 GOOD",
			title = "CHECKS + HOT",
			why = "Scripts named like anti-cheat checks, plus every remote named give / kick / admin / key …",
			preview = ("%d check scripts · %d hot remotes"):format(#scan.checkScripts, scan.hotCount or 0),
			lines = lines,
		}
	end

	if key == "diff" then
		local diff = scan.diff
		if not diff then return nil end
		local lines = {}
		lines[#lines + 1] = ("=== VPZ HUB SEND · DIFF · vs saved scan (%s) ==="):format(tostring(diff.prevTime))
		lines[#lines + 1] = ("new=%d  gone=%d  listeners_changed=%d"):format(#diff.added, #diff.removed, #diff.changes)
		for i, r in ipairs(diff.added) do
			if i > 80 then
				lines[#lines + 1] = ("... +%d more new"):format(#diff.added - 80)
				break
			end
			lines[#lines + 1] = ("[+ new] [%s] %s"):format(tostring(r.class), tostring(r.path))
		end
		for i, r in ipairs(diff.removed) do
			if i > 80 then
				lines[#lines + 1] = ("... +%d more gone"):format(#diff.removed - 80)
				break
			end
			lines[#lines + 1] = ("[- gone] [%s] %s"):format(tostring(r.class), tostring(r.path))
		end
		for i, c in ipairs(diff.changes) do
			if i > 80 then
				lines[#lines + 1] = ("... +%d more changes"):format(#diff.changes - 80)
				break
			end
			lines[#lines + 1] = ("[~ listeners] %s | %d -> %d"):format(tostring(c.path), c.from, c.to)
		end
		return {
			key = key,
			tier = "8 OK",
			title = "DIFF",
			why = "What changed since the saved scan: remotes that appeared, vanished or changed listener count.",
			preview = ("+%d new · -%d gone · ~%d listener changes"):format(#diff.added, #diff.removed, #diff.changes),
			lines = lines,
		}
	end

	if key == "targets" then
		local scored = scan.scored or {}
		local lines = {}
		local count = 0
		for i = 1, math.min(#scored, 60) do
			local r = scored[i]
			if (r.score or 0) > 0 then
				count = count + 1
				lines[#lines + 1] = ("S%d  [%s] %s"):format(r.score, r.class, r.path)
			end
		end
		if count == 0 then return nil end
		local pack = { ("=== VPZ HUB SEND · TOP TARGETS (%d) ==="):format(count) }
		for _, line in ipairs(lines) do pack[#pack + 1] = line end
		return {
			key = key,
			tier = "2 OP",
			title = "TOP TARGETS",
			why = "Remotes scored by bypass odds — the best target first (hot name, outside, fire-only, unreliable, table args).",
			preview = ("top: S%d %s"):format(scored[1].score or 0, tostring(scored[1].path)),
			lines = pack,
		}
	end

	if key == "bypassdet" then
		local bp = scan.bp or {}
		if #bp == 0 then return nil end
		local lines = { "=== VPZ HUB SEND · BYPASS DETECTORS ===" }
		local found = 0
		for _, d in ipairs(bp) do
			if d.state == "on" then found = found + 1 end
			lines[#lines + 1] = ""
			local mark = d.state == "on" and "+" or (d.state == "off" and "-" or "~")
			lines[#lines + 1] = ("[%s] %s — %s"):format(mark, tostring(d.title), tostring(d.summary))
			lines[#lines + 1] = "  " .. tostring(d.how or "")
			for _, l in ipairs(d.lines or {}) do
				lines[#lines + 1] = "  " .. tostring(l)
			end
		end
		return {
			key = key,
			tier = "3 BEST",
			title = "BYPASS DETECTORS",
			why = "The 45 plain-language checks: 15 bypass detectors plus 30 mechanic finders (leaderstats, shop, gamepasses, trade, rebirth, pets, gacha, quests, collectibles, portals, stages, doors, NPCs, enemies, combat, effects, healing, movement, vehicles, time, events, daily, UI buttons, upgrades, loot, crafting, auto, level, network, verbs).",
			preview = ("%d of %d detectors found something"):format(found, #bp),
			lines = lines,
		}
	end

	return nil
end

local function sectionAvailable(key)
	local scan = ui.scan
	if not scan then return false end
	if key == "diff" then return scan.diff ~= nil end
	if key == "bypassdet" then return scan.bp ~= nil and #scan.bp > 0 end
	if key == "targets" then return scan.scored ~= nil and #scan.scored > 0 end
	return true
end

local function copySendSection(key)
	local section = getSendSection(key)
	if not section then return end
	local text = table.concat(section.lines, "\n")
	if copyText(text) then
		log(("section copied · %s · %s chars"):format(section.title, fmt(#text)), "green")
	else
		log("clipboard failed", "red")
		print(text)
	end
end

local function buildSendPack()
	local scan = ui.scan
	if not scan then return nil, 0 end
	local out = {}
	local picked = 0
	for _, key in ipairs(SEND_KEYS) do
		if ui.sendPick[key] ~= false then
			local section = getSendSection(key)
			if section then
				picked = picked + 1
				for _, line in ipairs(section.lines) do
					out[#out + 1] = line
				end
				out[#out + 1] = ""
			end
		end
	end
	if picked == 0 then return nil, 0 end
	out[#out + 1] = "=== END VPZ SEND PACK ==="
	return table.concat(out, "\n"), picked
end

local function copySendSelected()
	if not ui.scan then
		log("send pack · no scan yet", "amber")
		return
	end
	local text, picked = buildSendPack()
	if not text then
		log("send pack · nothing ticked — tap a section first", "amber")
		return
	end
	if copyText(text) then
		log(("send pack copied · %d section%s · %s chars"):format(picked, picked == 1 and "" or "s", fmt(#text)), "green")
	else
		log("clipboard failed", "red")
		print(text)
	end
	if ui.sendCopyAll then
		ui.sendCopyAll.Text = "COPIED"
		task.delay(1.4, function()
			if ui.sendCopyAll then ui.sendCopyAll.Text = "COPY SELECTED" end
		end)
	end
end

-- ---- webhook ---------------------------------------------------------------
local HOOK_FILE = "vpz_webhook.txt"

local function setHookStatus(text, color)
	if not ui.hookStatus then return end
	ui.hookStatus.Text = tostring(text or "")
	ui.hookStatus.TextColor3 = color or COLOR.muted
end

local function jsonEscape(s)
	local out = tostring(s or "")
	out = out:gsub("\\", "\\\\")
	out = out:gsub('"', '\\"')
	out = out:gsub("\n", "\\n")
	out = out:gsub("\r", "")
	out = out:gsub("\t", "\\t")
	return out
end

local function httpPost(url, body, contentType)
	local payload = {
		Url = url,
		Method = "POST",
		Body = body,
		Headers = { ["Content-Type"] = contentType or "text/plain" },
	}
	local requestFn = getFn("request") or getFn("http_request")
	if requestFn then
		local ok, res = pcall(requestFn, payload)
		if ok and type(res) == "table" then return res end
	end
	local synLib = GENV.syn or _G.syn
	if type(synLib) == "table" and type(synLib.request) == "function" then
		local ok, res = pcall(synLib.request, payload)
		if ok and type(res) == "table" then return res end
	end
	local httpLib = GENV.http or _G.http
	if type(httpLib) == "table" and type(httpLib.request) == "function" then
		local ok, res = pcall(httpLib.request, payload)
		if ok and type(res) == "table" then return res end
	end
	return nil
end

local function webhookSend()
	local url = ""
	if ui.hookBox then url = tostring(ui.hookBox.Text or "") end
	url = url:gsub("^%s+", ""):gsub("%s+$", "")
	if url == "" then
		setHookStatus("no url", COLOR.amber)
		log("webhook · paste a webhook url first", "amber")
		return
	end
	if url:sub(1, 8) ~= "https://" and url:sub(1, 7) ~= "http://" then
		setHookStatus("bad url", COLOR.red)
		log("webhook · url must start with https://", "red")
		return
	end
	local text, picked = buildSendPack()
	if not text then
		setHookStatus("nothing ticked", COLOR.amber)
		log("webhook · nothing ticked", "amber")
		return
	end
	if type(writefile) == "function" then
		pcall(writefile, HOOK_FILE, url)
	end
	local body = text
	local ctype = "text/plain"
	if url:lower():find("discord", 1, true) then
		local content = text
		if #content > 1900 then
			content = content:sub(1, 1900) .. "\n… (truncated)"
		end
		body = '{"content": "```\\n' .. jsonEscape(content) .. '\\n```"}'
		ctype = "application/json"
	end
	setHookStatus("sending…", COLOR.muted)
	log(("webhook · posting %d section%s · %s chars"):format(picked, picked == 1 and "" or "s", fmt(#body)), "cyan")
	task.spawn(function()
		local res = httpPost(url, body, ctype)
		if not res then
			setHookStatus("request missing", COLOR.red)
			log("webhook · request() is not available in this executor", "red")
			return
		end
		local code = tonumber(res.StatusCode or res.Status or 0) or 0
		local msg = tostring(res.StatusMessage or res.Status or "")
		local ok = code >= 200 and code < 300
		setHookStatus((ok and "HTTP " or "fail ") .. tostring(code), ok and COLOR.green or COLOR.red)
		log(("webhook · %s %s · %s"):format(tostring(code), msg, ok and "ok" or "failed"), ok and "green" or "red")
		if ui.hookSend then
			ui.hookSend.Text = ok and "SENT" or "FAIL"
			task.delay(1.4, function()
				if ui.hookSend then ui.hookSend.Text = "SEND" end
			end)
		end
	end)
end

refreshSendBar = function()
	if not ui.sendLabel then return end
	local total, picked = 0, 0
	for _, key in ipairs(SEND_KEYS) do
		if sectionAvailable(key) then
			total = total + 1
			if ui.sendPick[key] ~= false then picked = picked + 1 end
		end
	end
	ui.sendLabel.Text = ("%d of %d sections ticked"):format(picked, total)
end

local function addSendCard(section, order)
	local key = section.key
	local card = new("TextButton", {
		Parent = ui.sendList, Name = "SendCard", LayoutOrder = order,
		Size = UDim2.fromOffset(CARD_W, 68),
		BackgroundTransparency = 0, BorderSizePixel = 0,
		BackgroundColor3 = COLOR.surface,
		AutoButtonColor = false, Text = "",
	})
	corner(card, 8)
	stroke(card, COLOR.line, 1)

	local box = new("TextLabel", {
		Parent = card,
		Position = UDim2.fromOffset(10, 10),
		Size = UDim2.fromOffset(18, 18),
		BackgroundTransparency = 0, BorderSizePixel = 0,
		BackgroundColor3 = COLOR.surface,
		Font = Enum.Font.GothamBold, TextSize = 12, Text = "",
		TextColor3 = COLOR.bg,
	})
	corner(box, 5)
	local boxStroke = stroke(box, COLOR.line, 1)

	local title = new("TextLabel", {
		Parent = card, BackgroundTransparency = 1,
		Position = UDim2.fromOffset(36, 6),
		Size = UDim2.fromOffset(CARD_W - 36 - 84, 17),
		Font = Enum.Font.GothamSemibold, TextSize = 13,
		Text = (section.tier and (tostring(section.tier) .. " · ") or "") .. tostring(section.title),
		TextXAlignment = Enum.TextXAlignment.Left,
		TextTruncate = Enum.TextTruncate.AtEnd,
		TextColor3 = COLOR.text,
	})

	local copyBtn = new("TextButton", {
		Parent = card,
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -8, 0, 6),
		Size = UDim2.fromOffset(64, 24),
		BackgroundTransparency = 0, BorderSizePixel = 0, AutoButtonColor = false,
		BackgroundColor3 = COLOR.raised,
		Font = Enum.Font.GothamSemibold, TextSize = 9, Text = "COPY",
		TextColor3 = COLOR.cyan,
	})
	corner(copyBtn, 6)
	stroke(copyBtn, COLOR.line, 1)

	local why = new("TextLabel", {
		Parent = card, BackgroundTransparency = 1,
		Position = UDim2.fromOffset(36, 27),
		Size = UDim2.fromOffset(CARD_W - 36 - 12, 14),
		Font = Enum.Font.Gotham, TextSize = 11,
		Text = section.why, TextXAlignment = Enum.TextXAlignment.Left,
		TextTruncate = Enum.TextTruncate.AtEnd,
		TextColor3 = COLOR.muted,
	})

	local preview = new("TextLabel", {
		Parent = card, BackgroundTransparency = 1,
		Position = UDim2.fromOffset(36, 45),
		Size = UDim2.fromOffset(CARD_W - 36 - 12, 13),
		Font = Enum.Font.Code, TextSize = 9,
		Text = tostring(section.preview or ""), TextXAlignment = Enum.TextXAlignment.Left,
		TextTruncate = Enum.TextTruncate.AtEnd,
		TextColor3 = COLOR.dim,
	})

	local function refreshCard()
		local on = ui.sendPick[key] ~= false
		if on then
			box.BackgroundColor3 = COLOR.cyan
			box.Text = "✓"
			boxStroke.Color = COLOR.cyan
		else
			box.BackgroundColor3 = COLOR.surface
			box.Text = ""
			boxStroke.Color = COLOR.line
		end
	end

	copyBtn.Activated:Connect(function()
		copySendSection(key)
		copyBtn.Text = "COPIED"
		task.delay(1.2, function()
			if copyBtn.Parent ~= nil then copyBtn.Text = "COPY" end
		end)
	end)
	card.Activated:Connect(function()
		local wasOn = ui.sendPick[key] ~= false
		ui.sendPick[key] = not wasOn
		refreshCard()
		refreshSendBar()
	end)
	card.MouseEnter:Connect(function() card.BackgroundColor3 = COLOR.raised end)
	card.MouseLeave:Connect(function() card.BackgroundColor3 = COLOR.surface end)

	refreshCard()
	return card
end

renderSend = function()
	if not ui.sendList then return end
	for _, child in ipairs(ui.sendList:GetChildren()) do
		if child.Name == "SendCard" then child:Destroy() end
	end
	local order = 0
	local function header(text, size, height, color, mono)
		order = order + 1
		return new("TextLabel", {
			Parent = ui.sendList, Name = "SendCard", LayoutOrder = order,
			Size = UDim2.fromOffset(CARD_W, height),
			BackgroundTransparency = 1,
			Font = mono and Enum.Font.Code or Enum.Font.GothamSemibold,
			TextSize = size, Text = text,
			TextXAlignment = Enum.TextXAlignment.Left,
			TextTruncate = Enum.TextTruncate.AtEnd,
			TextColor3 = color,
		})
	end
	header("WHAT TO SEND TO THE AI — BEST FIRST", 15, 20, COLOR.text, false)
	header("1 FIRST → 2 OP → 3 BEST → 4-5 HIGH → 6 GOOD → 7-8 OK · tick a section · COPY copies it · COPY SELECTED packs the ticked ones", 10, 14, COLOR.muted, true)

	local scan = ui.scan
	if not scan then
		if ui.offer then
			header("Saved scan is offered on SCANNER — load it or press RESCAN first.", 12, 18, COLOR.amber, false)
		else
			header("No scan yet — open SCANNER and press RESCAN.", 12, 18, COLOR.amber, false)
		end
	else
		for _, key in ipairs(SEND_KEYS) do
			if sectionAvailable(key) then
				local section = getSendSection(key)
				if section then
					order = order + 1
					addSendCard(section, order)
				end
			end
		end
	end

	ui.sendList.CanvasPosition = Vector2.new(0, 0)
	if ui.updateSendCanvas then task.defer(ui.updateSendCanvas) end
	refreshSendBar()
end

-- ---- bypass tab: the 15 checks in plain words ------------------------------
local BYPASS_INTRO = "These 45 checks look at the game from your side and show where a bypass is likely. The first 15 are bypass checks, the next 30 find the game's mechanics (leaderstats, shop, pets, quests, stages, NPCs, combat, UI buttons …). Green dot = something found, amber = a clue to look at, red = the check could not run. Every card says in plain words what it checks, and its COPY button copies the result for the AI."

local function detectorTone(state)
	if state == "on" then return COLOR.green end
	if state == "off" then return COLOR.red end
	return COLOR.amber
end

local function detectorLinesText(d)
	local out = {}
	out[#out + 1] = ("=== VPZ BYPASS · %s ==="):format(tostring(d.title))
	out[#out + 1] = tostring(d.how or "")
	out[#out + 1] = "result: " .. tostring(d.summary or "")
	for _, line in ipairs(d.lines or {}) do
		out[#out + 1] = "  " .. tostring(line)
	end
	return table.concat(out, "\n")
end

local function copyDetector(d)
	local text = detectorLinesText(d)
	if copyText(text) then
		log(("copied · %s · %s chars"):format(tostring(d.title), fmt(#text)), "green")
	else
		log("clipboard failed", "red")
		print(text)
	end
end

local function copyBypassAll()
	local scan = ui.scan
	local out = {}
	out[#out + 1] = "=== VPZ HUB BYPASS REPORT ==="
	out[#out + 1] = BYPASS_INTRO
	if scan and scan.bp and #scan.bp > 0 then
		for _, d in ipairs(scan.bp) do
			out[#out + 1] = ""
			out[#out + 1] = detectorLinesText(d)
		end
	else
		out[#out + 1] = "no scan yet — press RESCAN on the SCANNER tab"
	end
	out[#out + 1] = ""
	out[#out + 1] = "=== END VPZ BYPASS REPORT ==="
	local text = table.concat(out, "\n")
	if copyText(text) then
		log(("bypass report copied · %s chars"):format(fmt(#text)), "green")
	else
		log("clipboard failed", "red")
		print(text)
	end
	if ui.bypassCopyAll then
		ui.bypassCopyAll.Text = "COPIED"
		task.delay(1.4, function()
			if ui.bypassCopyAll then ui.bypassCopyAll.Text = "COPY ALL" end
		end)
	end
end

local function addDetectorCard(d, order)
	local card = new("Frame", {
		Parent = ui.bypassList, Name = "BypassCard", LayoutOrder = order,
		Size = UDim2.fromOffset(CARD_W, 78),
		BackgroundTransparency = 0, BorderSizePixel = 0,
		BackgroundColor3 = COLOR.surface,
	})
	corner(card, 8)
	local tone = detectorTone(d.state)
	stroke(card, COLOR.line, 1)

	local dot = new("Frame", {
		Parent = card, BackgroundTransparency = 0, BorderSizePixel = 0,
		Position = UDim2.fromOffset(10, 13),
		Size = UDim2.fromOffset(6, 6),
		BackgroundColor3 = tone,
	})
	corner(dot, 3)

	local title = new("TextLabel", {
		Parent = card, BackgroundTransparency = 1,
		Position = UDim2.fromOffset(24, 6),
		Size = UDim2.fromOffset(CARD_W - 24 - 80, 17),
		Font = Enum.Font.GothamSemibold, TextSize = 12,
		Text = tostring(d.title), TextXAlignment = Enum.TextXAlignment.Left,
		TextTruncate = Enum.TextTruncate.AtEnd,
		TextColor3 = COLOR.text,
	})

	local copyBtn = new("TextButton", {
		Parent = card,
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -8, 0, 6),
		Size = UDim2.fromOffset(64, 24),
		BackgroundTransparency = 0, BorderSizePixel = 0, AutoButtonColor = false,
		BackgroundColor3 = COLOR.raised,
		Font = Enum.Font.GothamSemibold, TextSize = 9, Text = "COPY",
		TextColor3 = COLOR.cyan,
	})
	corner(copyBtn, 6)
	stroke(copyBtn, COLOR.line, 1)
	copyBtn.Activated:Connect(function()
		copyDetector(d)
		copyBtn.Text = "COPIED"
		task.delay(1.2, function()
			if copyBtn.Parent ~= nil then copyBtn.Text = "COPY" end
		end)
	end)

	local howLabel = new("TextLabel", {
		Parent = card, BackgroundTransparency = 1,
		Position = UDim2.fromOffset(24, 26),
		Size = UDim2.fromOffset(CARD_W - 24 - 12, 28),
		Font = Enum.Font.Gotham, TextSize = 10,
		Text = tostring(d.how or ""), TextWrapped = true,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextYAlignment = Enum.TextYAlignment.Top,
		TextColor3 = COLOR.muted,
		ClipsDescendants = true,
	})

	local summary = new("TextLabel", {
		Parent = card, BackgroundTransparency = 1,
		Position = UDim2.fromOffset(24, 58),
		Size = UDim2.fromOffset(CARD_W - 24 - 12, 14),
		Font = Enum.Font.Code, TextSize = 10,
		Text = tostring(d.summary or ""), TextXAlignment = Enum.TextXAlignment.Left,
		TextTruncate = Enum.TextTruncate.AtEnd,
		TextColor3 = tone,
	})

	return card
end

renderBypass = function()
	if not ui.bypassList then return end
	for _, child in ipairs(ui.bypassList:GetChildren()) do
		if child.Name == "BypassCard" then child:Destroy() end
	end
	local order = 0
	local function header(text, size, height, color, mono, wrapped)
		order = order + 1
		return new("TextLabel", {
			Parent = ui.bypassList, Name = "BypassCard", LayoutOrder = order,
			Size = UDim2.fromOffset(CARD_W, height),
			BackgroundTransparency = 1,
			Font = mono and Enum.Font.Code or Enum.Font.GothamSemibold,
			TextSize = size, Text = text,
			TextXAlignment = Enum.TextXAlignment.Left,
			TextYAlignment = Enum.TextYAlignment.Top,
			TextWrapped = wrapped == true,
			TextTruncate = wrapped and Enum.TextTruncate.None or Enum.TextTruncate.AtEnd,
			TextColor3 = color,
			ClipsDescendants = wrapped == true,
		})
	end
	header("BYPASS DETECTION", 15, 20, COLOR.text, false, false)
	header(BYPASS_INTRO, 10, 62, COLOR.muted, false, true)

	local scan = ui.scan
	local bp = scan and scan.bp or {}
	if #bp == 0 then
		header(scan and "No bypass checks yet — press RESCAN on SCANNER." or "No scan yet — open SCANNER and press RESCAN.", 12, 18, COLOR.amber, false, false)
	else
		for _, d in ipairs(bp) do
			order = order + 1
			addDetectorCard(d, order)
		end
		header("COLD REMOTES fills in after 20s with SPY or WATCH on.", 9, 14, COLOR.dim, true, false)
	end

	ui.bypassList.CanvasPosition = Vector2.new(0, 0)
	if ui.updateBypassCanvas then task.defer(ui.updateBypassCanvas) end
	if ui.bypassLabel then
		local found = 0
		for _, d in ipairs(bp) do
			if d.state == "on" then found = found + 1 end
		end
		ui.bypassLabel.Text = ("%d checks · %d found"):format(#bp, found)
	end
end

local function runColdScan(scan, log)
	if not scan or scan.coldDone then return end
	scan.coldDone = true
	local list = {}
	for _, r in ipairs(scan.remotes) do
		if (r.calls or 0) == 0 and (r.listeners or 0) == 0 and (r.class == "RemoteEvent" or r.class == "RemoteFunction" or r.class == "UnreliableRemoteEvent") then
			list[#list + 1] = r
		end
	end
	table.sort(list, function(a, b)
		if a.hot ~= b.hot then return a.hot == true end
		return tostring(a.path) < tostring(b.path)
	end)
	local lines = {}
	for i = 1, math.min(#list, 20) do
		lines[#lines + 1] = ("[%s] %s"):format(list[i].class, list[i].path)
	end
	local entry = nil
	for _, d in ipairs(scan.bp) do
		if d.key == "cold" then
			entry = d
			break
		end
	end
	if entry then
		entry.state = #list > 0 and "on" or "info"
		entry.summary = ("%d remotes unused this session"):format(#list)
		entry.lines = lines
	else
		pushDetector(scan, "cold", "COLD REMOTES", COLD_HOW, #list > 0 and "on" or "info",
			("%d remotes unused this session"):format(#list), lines)
	end
	scan.coldCount = #list
	if log then
		log(("cold remotes · %d never used this session"):format(#list), #list > 0 and "amber" or "muted")
	end
	if ui.tab == "bypass" then renderBypass() end
	if ui.tab == "send" then renderSend() end
end

-- ---- game tabs (TFSHub.lua / PackHub.lua mount into their slot on first open) ----
local GAME_TAB_BASE = "https://raw.githubusercontent.com/kendrickfesser-eng/PackSteal-AI-Engine/main/"

ui.gameTabDefs = {
	{
		key = "tfs", label = "TFS", file = "TFSHub.lua", hostKey = "TFS_HOST",
		detect = function()
			local ok, found = pcall(function()
				local rs = service("ReplicatedStorage")
				if rs and rs:FindFirstChild("TFS") then return true end
				local ws = workspace
				if ws and (ws:FindFirstChild("TFSLocal") or ws:FindFirstChild("TFSPets")) then return true end
				local pg = LP and LP:FindFirstChild("PlayerGui")
				if pg and pg:FindFirstChild("TFSHud") then return true end
				return false
			end)
			return ok and found == true
		end,
	},
	{
		key = "pack", label = "PACK", file = "PackHub.lua", hostKey = "PACK_HOST",
		detect = function()
			local ok, found = pcall(function()
				local ws = workspace
				local g = ws and ws:FindFirstChild("Game")
				if g and g:FindFirstChild("Packs") then return true end
				local rs = service("ReplicatedStorage")
				local rem = rs and rs:FindFirstChild("Remotes")
				local packs = rem and rem:FindFirstChild("Packs")
				if packs and ws and ws:FindFirstChild("Plots") then return true end
				return false
			end)
			return ok and found == true
		end,
	},
}
ui.gameTabs = {}
for _, def in ipairs(ui.gameTabDefs) do ui.gameTabs[def.key] = def end

ui.fetchGameSrc = function(file)
	local url = GAME_TAB_BASE .. tostring(file)
	local ok, body = pcall(function() return game:HttpGet(url, true) end)
	if ok and type(body) == "string" and #body > 0 then return body end
	if type(request) == "function" then
		local okR, res = pcall(request, { Url = url, Method = "GET" })
		if okR and type(res) == "table" and type(res.Body) == "string" and #res.Body > 0 then return res.Body end
	end
	if syn and syn.request then
		local okS, res = pcall(syn.request, { Url = url, Method = "GET" })
		if okS and type(res) == "table" and type(res.Body) == "string" and #res.Body > 0 then return res.Body end
	end
	return nil
end

ui.openGameTab = function(key)
	local def = ui.gameTabs[key]
	local st = ui.gameState and ui.gameState[key]
	if not def or not st then return end
	if st.loaded or st.loading then return end
	st.loading = true
	if st.note then
		st.note.Visible = true
		st.note.Text = "loading " .. def.label .. " hub…"
		st.note.TextColor3 = COLOR.muted
	end
	GENV[def.hostKey] = st.host
	local ok, err = pcall(function()
		local src = ui.fetchGameSrc(def.file)
		if type(src) ~= "string" or #src == 0 then error("download failed") end
		local fn, compileErr = loadstring(src, def.file)
		if not fn then error("compile error: " .. tostring(compileErr)) end
		fn()
	end)
	st.loading = false
	if not ok then
		if GENV[def.hostKey] == st.host then GENV[def.hostKey] = nil end
		if st.note then
			st.note.Visible = true
			st.note.Text = def.label .. " hub could not load — " .. tostring(err) .. " — tap " .. def.label .. " to retry"
			st.note.TextColor3 = COLOR.amber
		end
		log("[" .. def.label .. "] tab failed · " .. tostring(err), "red")
		return
	end
	if st.note and not st.loaded then
		st.note.Visible = true
		st.note.Text = def.label .. " hub loaded no view — tap " .. def.label .. " to retry"
		st.note.TextColor3 = COLOR.amber
	end
end

setTab = function(tab)
	ui.tab = tab
	local isSend = tab == "send"
	local isBypass = tab == "bypass"
	local gameState = ui.gameState and ui.gameState[tab]
	local isGame = gameState ~= nil
	local isScanner = (not isSend) and (not isBypass) and (not isGame)
	for key, wrap in pairs(ui.tabs or {}) do
		local on = key == tab
		wrap.btn.BackgroundTransparency = on and 0 or 1
		wrap.btn.BackgroundColor3 = COLOR.raised
		wrap.btn.TextColor3 = on and COLOR.cyan or COLOR.muted
	end
	if ui.sheet and ui.sheet.Visible then closeSheet() end
	if ui.chipRow then ui.chipRow.Visible = isScanner end
	if ui.rescanBtn then ui.rescanBtn.Visible = isScanner end
	if ui.stats then ui.stats.Visible = isScanner end
	if ui.listView then ui.listView.Visible = isScanner end
	if ui.emptyLabel and not isScanner then ui.emptyLabel.Visible = false end
	if ui.consoleFrame then ui.consoleFrame.Visible = not isGame end
	if ui.sendView then ui.sendView.Visible = isSend end
	if ui.bypassView then ui.bypassView.Visible = isBypass end
	if ui.gameState then
		for key, st in pairs(ui.gameState) do
			if st.slot then st.slot.Visible = (key == tab) end
		end
	end
	if isGame then
		local def = ui.gameTabs[tab]
		local st = gameState
		if st.view and st.view.Parent ~= nil then
			if st.slot then st.slot.Visible = true end
			if st.note then st.note.Visible = false end
		else
			st.view = nil
			st.loaded = false
			ui.openGameTab(tab)
		end
		if def then setStatus(tostring(def.label), "accent") end
		return
	end
	if isSend then
		renderSend()
	elseif isBypass then
		renderBypass()
	else
		rebuildList()
	end
end

-- ---- scan runner ----------------------------------------------------------
local function startScan()
	if scanning then return end
	scanning = true
	local previous = loadScanFromDisk()
	local scan = newScan()
	ui.scan = scan
	ui.offer = nil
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
			scan.diff = computeDiff(previous, scan)
			if scan.diff then
				log(("diff · %d new · %d gone · %d listener changes"):format(#scan.diff.added, #scan.diff.removed, #scan.diff.changes), "amber")
			end
			if saveScanToDisk(scan) then
				log("scan saved · " .. SAVE_FILE, "dim")
			end
		else
			setStatus("ERROR", "red")
			log("scan error · " .. tostring(err), "red")
		end
		setLive(false)
		refreshAll()
		if ok then
			task.spawn(function()
				local activeTime = 0
				local started = os.clock()
				while ui.scan == scan and not scan.coldDone and os.clock() - started < 300 do
					task.wait(2)
					if ui.scan ~= scan then return end
					if spy.active or watch.active then
						activeTime = activeTime + 2
						if activeTime >= 20 then
							local okCold, errCold = pcall(runColdScan, scan, log)
							if not okCold then log("cold scan error · " .. tostring(errCold), "red") end
							return
						end
					end
				end
			end)
		end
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
		Position = UDim2.new(0, 10, 0.5, 0),
		Size = UDim2.fromOffset(106, 38),
		BackgroundTransparency = 0, BorderSizePixel = 0, AutoButtonColor = false,
		BackgroundColor3 = COLOR.panel,
		Text = "", Visible = false,
	})
	corner(bubble, 19)
	stroke(bubble, COLOR.accent, 1)
	local bDot = new("Frame", {
		Parent = bubble, BackgroundTransparency = 0, BorderSizePixel = 0,
		Position = UDim2.fromOffset(12, 15), Size = UDim2.fromOffset(8, 8),
		BackgroundColor3 = COLOR.cyan,
	})
	corner(bDot, 4)
	new("TextLabel", {
		Parent = bubble, BackgroundTransparency = 1,
		Position = UDim2.fromOffset(26, 11), Size = UDim2.fromOffset(72, 16),
		Font = Enum.Font.GothamBold, TextSize = 11, Text = "VPZ HUB",
		TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = COLOR.text,
	})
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

	-- logo tile + tab row (tabs laid out automatically) ---------------------
	local tile = new("Frame", {
		Parent = topbar, Position = UDim2.fromOffset(10, 7),
		Size = UDim2.fromOffset(26, 26), BackgroundTransparency = 0, BorderSizePixel = 0,
		BackgroundColor3 = COLOR.cyan,
	})
	corner(tile, 8)
	local tileGrad = new("UIGradient")
	tileGrad.Color = ColorSequence.new(COLOR.cyan, COLOR.accent)
	tileGrad.Parent = tile
	new("TextLabel", {
		Parent = tile, BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(22, 22),
		Font = Enum.Font.GothamBold, TextSize = 13, Text = "V",
		TextColor3 = COLOR.bg, TextXAlignment = Enum.TextXAlignment.Center,
	})

	ui.tabs = {}
	local tabRow = new("Frame", {
		Parent = topbar, BackgroundTransparency = 1,
		Position = UDim2.fromOffset(40, 7),
		Size = UDim2.fromOffset(240, 26),
	})
	local tabLayout = new("UIListLayout", { Parent = tabRow })
	tabLayout.FillDirection = Enum.FillDirection.Horizontal
	tabLayout.SortOrder = Enum.SortOrder.LayoutOrder
	tabLayout.Padding = UDim.new(0, 4)
	tabLayout.VerticalAlignment = Enum.VerticalAlignment.Center
	local tabDefs = {
		{ key = "scanner", label = "SCANNER", w = 56 },
		{ key = "bypass", label = "BYPASS", w = 50 },
		{ key = "send", label = "SEND", w = 34 },
	}
	for i, def in ipairs(tabDefs) do
		local key = def.key
		local btn = new("TextButton", {
			Parent = tabRow, LayoutOrder = i,
			Size = UDim2.fromOffset(def.w, 24),
			BackgroundTransparency = 1, BorderSizePixel = 0, AutoButtonColor = false,
			BackgroundColor3 = COLOR.raised,
			Font = Enum.Font.GothamSemibold, TextSize = 9,
			Text = def.label, TextColor3 = COLOR.muted,
		})
		corner(btn, 7)
		btn.Activated:Connect(function() setTab(key) end)
		ui.tabs[key] = { btn = btn }
	end

	-- game tabs: shown only in the game they are built for ---------------------
	ui.gameTabWanted = {}
	local gameOrder = 10
	for _, def in ipairs(ui.gameTabDefs) do
		local wanted = false
		pcall(function() wanted = def.detect and def.detect() == true end)
		if wanted then
			gameOrder = gameOrder + 1
			local key = def.key
			local btn = new("TextButton", {
				Parent = tabRow, LayoutOrder = gameOrder,
				Size = UDim2.fromOffset(#def.label <= 3 and 26 or 34, 24),
				BackgroundTransparency = 1, BorderSizePixel = 0, AutoButtonColor = false,
				BackgroundColor3 = COLOR.raised,
				Font = Enum.Font.GothamBold, TextSize = 9,
				Text = def.label, TextColor3 = COLOR.accent,
			})
			corner(btn, 7)
			btn.Activated:Connect(function() setTab(key) end)
			ui.tabs[key] = { btn = btn }
			ui.gameTabWanted[#ui.gameTabWanted + 1] = key
		end
	end

	local statusPill = new("TextLabel", {
		Parent = topbar,
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -70, 0.5, 0),
		Size = UDim2.fromOffset(58, 20),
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
			Size = UDim2.fromOffset(30, 30),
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

	topButton("–", -36, function() setWindowVisible(false) end)
	topButton("×", -4, function() destroyHub() end)

	local topLine = new("Frame", {
		Parent = root, BackgroundTransparency = 0, BorderSizePixel = 0,
		Position = UDim2.new(0, 10, 0, TOP_H),
		Size = UDim2.new(1, -20, 0, 1),
		BackgroundColor3 = COLOR.line,
	})
	local lineGrad = new("UIGradient")
	lineGrad.Color = ColorSequence.new(COLOR.cyan, COLOR.accent)
	lineGrad.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.2),
		NumberSequenceKeypoint.new(0.5, 1),
		NumberSequenceKeypoint.new(1, 0.2),
	})
	lineGrad.Parent = topLine

	-- tabs (one tab: the scanner) ---------------------------------------------
	local chipRow = new("Frame", {
		Parent = root, BackgroundTransparency = 1,
		Position = UDim2.fromOffset(10, TOP_H + 4),
		Size = UDim2.fromOffset(292, TABS_H - 6),
	})
	ui.chipRow = chipRow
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
		{ key = "fire", label = "FIRE" },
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
	ui.stats = stats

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

	-- send tab (curated sections to copy back) ----------------------------------
	local sendView = new("Frame", {
		Parent = root, Visible = false, BackgroundTransparency = 1,
		Position = UDim2.fromOffset(0, SEND_Y),
		Size = UDim2.fromOffset(BASE_W, SEND_H),
	})
	ui.sendView = sendView

	local sendList = new("ScrollingFrame", {
		Parent = sendView, Name = "SendList",
		BackgroundTransparency = 1, BorderSizePixel = 0,
		Position = UDim2.fromOffset(0, 0),
		Size = UDim2.fromOffset(BASE_W, SEND_LIST_H),
		CanvasSize = UDim2.new(0, 0, 0, 0),
		ScrollingDirection = Enum.ScrollingDirection.Y,
		ScrollBarThickness = 4, ScrollBarImageTransparency = 0.4,
		ScrollBarImageColor3 = COLOR.muted,
		ClipsDescendants = true,
	})
	local sendLayout = new("UIListLayout", { Parent = sendList })
	sendLayout.SortOrder = Enum.SortOrder.LayoutOrder
	sendLayout.FillDirection = Enum.FillDirection.Vertical
	sendLayout.Padding = UDim.new(0, 6)
	sendLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	ui.sendList = sendList
	ui.updateSendCanvas = autoCanvas(sendList, sendLayout)

	local hookRow = new("Frame", {
		Parent = sendView, BackgroundTransparency = 1,
		Position = UDim2.fromOffset(0, SEND_LIST_H + 4),
		Size = UDim2.fromOffset(BASE_W, SEND_HOOK_H),
	})

	local hookBox = new("TextBox", {
		Parent = hookRow,
		Position = UDim2.fromOffset(10, 4),
		Size = UDim2.fromOffset(198, 34),
		BackgroundTransparency = 0, BorderSizePixel = 0,
		BackgroundColor3 = COLOR.surface,
		Font = Enum.Font.Code, TextSize = 10,
		PlaceholderText = "webhook url",
		PlaceholderColor3 = COLOR.dim,
		ClearTextOnFocus = false,
		Text = "", TextColor3 = COLOR.text,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextTruncate = Enum.TextTruncate.AtEnd,
	})
	corner(hookBox, 8)
	stroke(hookBox, COLOR.line, 1)
	ui.hookBox = hookBox

	local hookSend = new("TextButton", {
		Parent = hookRow,
		Position = UDim2.fromOffset(214, 4),
		Size = UDim2.fromOffset(76, 34),
		BackgroundTransparency = 0, BorderSizePixel = 0, AutoButtonColor = false,
		BackgroundColor3 = COLOR.accent,
		Font = Enum.Font.GothamBold, TextSize = 11, Text = "SEND",
		TextColor3 = COLOR.bg,
	})
	corner(hookSend, 8)
	hookSend.Activated:Connect(function() webhookSend() end)
	ui.hookSend = hookSend

	local hookStatus = new("TextLabel", {
		Parent = hookRow, BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -10, 0.5, 0),
		Size = UDim2.fromOffset(104, 16),
		Font = Enum.Font.Code, TextSize = 9, Text = "",
		TextXAlignment = Enum.TextXAlignment.Right,
		TextTruncate = Enum.TextTruncate.AtEnd,
		TextColor3 = COLOR.muted,
	})
	ui.hookStatus = hookStatus

	local sendBar = new("Frame", {
		Parent = sendView, BackgroundTransparency = 1,
		Position = UDim2.fromOffset(0, SEND_LIST_H + SEND_HOOK_H + 8),
		Size = UDim2.fromOffset(BASE_W, SEND_BAR_H),
	})

	local sendCopyAll = new("TextButton", {
		Parent = sendBar,
		Position = UDim2.fromOffset(10, 5),
		Size = UDim2.fromOffset(170, 34),
		BackgroundTransparency = 0, BorderSizePixel = 0, AutoButtonColor = false,
		BackgroundColor3 = COLOR.cyan,
		Font = Enum.Font.GothamBold, TextSize = 12, Text = "COPY SELECTED",
		TextColor3 = COLOR.bg,
	})
	corner(sendCopyAll, 8)
	sendCopyAll.Activated:Connect(function() copySendSelected() end)
	ui.sendCopyAll = sendCopyAll

	local sendLabel = new("TextLabel", {
		Parent = sendBar, BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -12, 0.5, 0),
		Size = UDim2.fromOffset(210, 16),
		Font = Enum.Font.Code, TextSize = 10, Text = "",
		TextXAlignment = Enum.TextXAlignment.Right,
		TextColor3 = COLOR.muted,
	})
	ui.sendLabel = sendLabel

	-- bypass tab (the 15 checks) -------------------------------------------------
	local bypassView = new("Frame", {
		Parent = root, Visible = false, BackgroundTransparency = 1,
		Position = UDim2.fromOffset(0, SEND_Y),
		Size = UDim2.fromOffset(BASE_W, SEND_H),
	})
	ui.bypassView = bypassView

	local bypassList = new("ScrollingFrame", {
		Parent = bypassView, Name = "BypassList",
		BackgroundTransparency = 1, BorderSizePixel = 0,
		Position = UDim2.fromOffset(0, 0),
		Size = UDim2.fromOffset(BASE_W, BYP_LIST_H),
		CanvasSize = UDim2.new(0, 0, 0, 0),
		ScrollingDirection = Enum.ScrollingDirection.Y,
		ScrollBarThickness = 4, ScrollBarImageTransparency = 0.4,
		ScrollBarImageColor3 = COLOR.muted,
		ClipsDescendants = true,
	})
	local bypassLayout = new("UIListLayout", { Parent = bypassList })
	bypassLayout.SortOrder = Enum.SortOrder.LayoutOrder
	bypassLayout.FillDirection = Enum.FillDirection.Vertical
	bypassLayout.Padding = UDim.new(0, 6)
	bypassLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	ui.bypassList = bypassList
	ui.updateBypassCanvas = autoCanvas(bypassList, bypassLayout)

	local bypassBar = new("Frame", {
		Parent = bypassView, BackgroundTransparency = 1,
		Position = UDim2.fromOffset(0, BYP_LIST_H + 4),
		Size = UDim2.fromOffset(BASE_W, BYP_BAR_H),
	})

	local bypassCopyAll = new("TextButton", {
		Parent = bypassBar,
		Position = UDim2.fromOffset(10, 5),
		Size = UDim2.fromOffset(160, 34),
		BackgroundTransparency = 0, BorderSizePixel = 0, AutoButtonColor = false,
		BackgroundColor3 = COLOR.cyan,
		Font = Enum.Font.GothamBold, TextSize = 12, Text = "COPY ALL",
		TextColor3 = COLOR.bg,
	})
	corner(bypassCopyAll, 8)
	bypassCopyAll.Activated:Connect(function() copyBypassAll() end)
	ui.bypassCopyAll = bypassCopyAll

	local bypassLabel = new("TextLabel", {
		Parent = bypassBar, BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -12, 0.5, 0),
		Size = UDim2.fromOffset(220, 16),
		Font = Enum.Font.Code, TextSize = 10, Text = "",
		TextXAlignment = Enum.TextXAlignment.Right,
		TextColor3 = COLOR.muted,
	})
	ui.bypassLabel = bypassLabel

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
	ui.consoleFrame = console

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

	local spyBtn = new("TextButton", {
		Parent = console,
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -78, 0, 12),
		Size = UDim2.fromOffset(54, 22),
		BackgroundTransparency = 0, BorderSizePixel = 0, AutoButtonColor = false,
		BackgroundColor3 = COLOR.raised,
		Font = Enum.Font.GothamSemibold, TextSize = 9, Text = "SPY",
		TextColor3 = COLOR.muted,
	})
	corner(spyBtn, 6)
	stroke(spyBtn, COLOR.line, 1)
	spyBtn.Activated:Connect(function() toggleSpy() end)
	ui.spyBtn = spyBtn

	local watchBtn = new("TextButton", {
		Parent = console,
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -136, 0, 12),
		Size = UDim2.fromOffset(58, 22),
		BackgroundTransparency = 0, BorderSizePixel = 0, AutoButtonColor = false,
		BackgroundColor3 = COLOR.raised,
		Font = Enum.Font.GothamSemibold, TextSize = 9, Text = "WATCH",
		TextColor3 = COLOR.muted,
	})
	corner(watchBtn, 6)
	stroke(watchBtn, COLOR.line, 1)
	watchBtn.Activated:Connect(function() toggleWatch() end)
	ui.watchBtn = watchBtn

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

	-- fire sheet (covers everything below the top bar) -------------------------
	local sheet = new("Frame", {
		Parent = root, Name = "Sheet", Visible = false,
		Position = UDim2.fromOffset(0, TOP_H + 1),
		Size = UDim2.new(1, 0, 1, -(TOP_H + 1)),
		BackgroundTransparency = 0, BorderSizePixel = 0,
		BackgroundColor3 = COLOR.bg,
		ClipsDescendants = true,
	})
	ui.sheet = sheet

	local sheetTag = new("TextLabel", {
		Parent = sheet,
		Position = UDim2.fromOffset(12, 12),
		Size = UDim2.fromOffset(46, 16),
		BackgroundTransparency = 0, BorderSizePixel = 0,
		BackgroundColor3 = COLOR.raised,
		Font = Enum.Font.Code, TextSize = 9, Text = "REMOTE",
		TextColor3 = COLOR.cyan,
	})
	corner(sheetTag, 4)
	ui.sheetTag = sheetTag

	local sheetName = new("TextLabel", {
		Parent = sheet, BackgroundTransparency = 1,
		Position = UDim2.fromOffset(64, 6),
		Size = UDim2.fromOffset(260, 22),
		Font = Enum.Font.GothamSemibold, TextSize = 14, Text = "",
		TextXAlignment = Enum.TextXAlignment.Left,
		TextTruncate = Enum.TextTruncate.AtEnd,
		TextColor3 = COLOR.text,
	})
	ui.sheetName = sheetName

	local sheetClosed = new("TextButton", {
		Parent = sheet,
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -8, 0, 6),
		Size = UDim2.fromOffset(34, 34),
		BackgroundTransparency = 1, BorderSizePixel = 0, AutoButtonColor = false,
		Font = Enum.Font.Gotham, TextSize = 18, Text = "×",
		TextColor3 = COLOR.muted,
	})
	corner(sheetClosed, 8)
	sheetClosed.Activated:Connect(function() closeSheet() end)

	local sheetPath = new("TextLabel", {
		Parent = sheet, BackgroundTransparency = 1,
		Position = UDim2.fromOffset(12, 30),
		Size = UDim2.fromOffset(340, 14),
		Font = Enum.Font.Code, TextSize = 10, Text = "",
		TextXAlignment = Enum.TextXAlignment.Left,
		TextTruncate = Enum.TextTruncate.AtEnd,
		TextColor3 = COLOR.muted,
	})
	ui.sheetPath = sheetPath

	local argsTitle = new("TextLabel", {
		Parent = sheet, BackgroundTransparency = 1,
		Position = UDim2.fromOffset(12, 58),
		Size = UDim2.fromOffset(396, 14),
		Font = Enum.Font.Code, TextSize = 9,
		Text = "ARGS · COMMA SEPARATED LUA VALUES",
		TextXAlignment = Enum.TextXAlignment.Left,
		TextColor3 = COLOR.dim,
	})

	local argsBox = new("TextBox", {
		Parent = sheet,
		Position = UDim2.fromOffset(12, 76),
		Size = UDim2.fromOffset(396, 104),
		BackgroundTransparency = 0, BorderSizePixel = 0,
		BackgroundColor3 = COLOR.surface,
		Font = Enum.Font.Code, TextSize = 12,
		PlaceholderText = "1, \"text\", {a = 2}",
		PlaceholderColor3 = COLOR.dim,
		ClearTextOnFocus = false,
		MultiLine = true, TextWrapped = true,
		Text = "", TextColor3 = COLOR.text,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextYAlignment = Enum.TextYAlignment.Top,
	})
	corner(argsBox, 8)
	stroke(argsBox, COLOR.line, 1)
	ui.argsBox = argsBox

	local actionBtn = new("TextButton", {
		Parent = sheet,
		Position = UDim2.fromOffset(12, 192),
		Size = UDim2.fromOffset(170, 40),
		BackgroundTransparency = 0, BorderSizePixel = 0, AutoButtonColor = false,
		BackgroundColor3 = COLOR.cyan,
		Font = Enum.Font.GothamBold, TextSize = 12, Text = "FIRE",
		TextColor3 = COLOR.bg,
	})
	corner(actionBtn, 8)
	actionBtn.Activated:Connect(function() doFire() end)
	ui.actionBtn = actionBtn

	local clearBtn = new("TextButton", {
		Parent = sheet,
		Position = UDim2.fromOffset(192, 192),
		Size = UDim2.fromOffset(84, 40),
		BackgroundTransparency = 0, BorderSizePixel = 0, AutoButtonColor = false,
		BackgroundColor3 = COLOR.raised,
		Font = Enum.Font.GothamSemibold, TextSize = 10, Text = "CLEAR",
		TextColor3 = COLOR.muted,
	})
	corner(clearBtn, 8)
	stroke(clearBtn, COLOR.line, 1)
	clearBtn.Activated:Connect(function()
		if ui.argsBox then
			ui.argsBox.Text = ""
			if ui.sheetRemote then fireMemory[ui.sheetRemote.path] = "" end
			pcall(function() ui.argsBox:CaptureFocus() end)
		end
	end)

	local resultLabel = new("TextLabel", {
		Parent = sheet, BackgroundTransparency = 1,
		Position = UDim2.fromOffset(12, 244),
		Size = UDim2.fromOffset(396, 122),
		Font = Enum.Font.Code, TextSize = 11, Text = "",
		TextWrapped = true,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextYAlignment = Enum.TextYAlignment.Top,
		TextColor3 = COLOR.muted,
		ClipsDescendants = true,
	})
	ui.resultLabel = resultLabel

	local sheetHint = new("TextLabel", {
		Parent = sheet, BackgroundTransparency = 1,
		Position = UDim2.fromOffset(12, 372),
		Size = UDim2.fromOffset(396, 14),
		Font = Enum.Font.Code, TextSize = 9,
		Text = "FIRE = FireServer · INVOKE = InvokeServer · hold a card to copy its path",
		TextXAlignment = Enum.TextXAlignment.Left,
		TextTruncate = Enum.TextTruncate.AtEnd,
		TextColor3 = COLOR.dim,
	})

	-- game tab slots: TFS / PACK hubs mount here on first open -------------------
	ui.gameState = {}
	for _, key in ipairs(ui.gameTabWanted or {}) do
		local def = ui.gameTabs[key]
		local slot = new("Frame", {
			Parent = root, Name = def.label .. "Slot", Visible = false,
			Position = UDim2.fromOffset(0, TOP_H + 1),
			Size = UDim2.fromOffset(BASE_W, BASE_H - TOP_H - 1),
			BackgroundTransparency = 1, BorderSizePixel = 0,
			ClipsDescendants = true,
		})
		local note = new("TextLabel", {
			Parent = slot, BackgroundTransparency = 1, Visible = false,
			Position = UDim2.fromOffset(20, 140),
			Size = UDim2.fromOffset(BASE_W - 40, 70),
			Font = Enum.Font.Gotham, TextSize = 13, TextWrapped = true,
			Text = "", TextXAlignment = Enum.TextXAlignment.Center,
			TextColor3 = COLOR.muted,
		})
		local st = { loaded = false, loading = false, view = nil, slot = slot, note = note }
		st.host = {
			slot = slot,
			root = root,
			mounted = function(container)
				st.view = container
				st.loaded = true
				st.loading = false
				if st.note then st.note.Visible = false end
				slot.Visible = ui.tab == key
			end,
		}
		ui.gameState[key] = st
	end

	setTab("scanner")
	refreshSpyButton()
	refreshWatchButton()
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

	local okAdded, addedConn = pcall(function() return game.DescendantAdded:Connect(onRemoteAdded) end)
	if okAdded and addedConn then track(addedConn) end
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

	if type(readfile) == "function" and ui.hookBox then
		local okHook, savedHook = pcall(readfile, HOOK_FILE)
		if okHook and type(savedHook) == "string" then
			ui.hookBox.Text = tostring(savedHook):gsub("%s+$", "")
		end
	end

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
	local saved = loadScanFromDisk()
	if saved and #saved.remotes > 0 then
		ui.offer = saved
		log(("saved scan found · place %s · %s — tap the SAVED card or press RESCAN"):format(
			tostring(saved.savedPlace or "?"), tostring(saved.savedTime or "?")), "amber")
		setStatus("SAVED", "amber")
		updateChips()
		rebuildList()
	else
		startScan()
	end

	-- auto load: open the game tab for this game as soon as the hub is up ----
	if ui.gameTabWanted and #ui.gameTabWanted > 0 then
		local firstTab = ui.gameTabWanted[1]
		task.delay(0.7, function()
			if ui.tab == "scanner" and ui.tabs and ui.tabs[firstTab] then
				setTab(firstTab)
			end
		end)
	end
end

boot()
