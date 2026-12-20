-- PackAI/HubUI.lua — Rayfield control window (executor only).
-- The AI stays idle until you press one of these buttons:
--   Steal tab        scan packs, pick a target, steal best/selected, stop
--   Return & Deliver return home, deliver at base, drop carried pack
--   Learning         performance report, reset / save / load memory
--   Diagnostics      capabilities, observation, traversal, status, auto-brain
-- Uses _G.PackAI (set by Hub.lua after the modules are loaded).

local HubUI = {}

-- ============================================================
-- HTTP
-- ============================================================
local function httpGet(url)
	if type(request) == "function" then
		local ok, res = pcall(request, { Url = url, Method = "GET" })
		if ok and type(res) == "table" and res.Body and #res.Body > 50 then return res.Body end
	end
	if syn and syn.request then
		local ok, res = pcall(syn.request, { Url = url, Method = "GET" })
		if ok and type(res) == "table" and res.Body and #res.Body > 50 then return res.Body end
	end
	if http and http.request then
		local ok, res = pcall(http.request, { Url = url, Method = "GET" })
		if ok and type(res) == "table" and res.Body and #res.Body > 50 then return res.Body end
	end
	if game and game.HttpGet then
		local ok, body = pcall(function() return game:HttpGet(url, true) end)
		if ok and type(body) == "string" and #body > 50 then return body end
	end
	return nil
end

local RAYFIELD_URLS = {
	"https://sirius.menu/rayfield",
	"https://raw.githubusercontent.com/SiriusSoftwareLtd/Rayfield/main/source.lua",
	"https://cdn.jsdelivr.net/gh/SiriusSoftwareLtd/Rayfield@main/source.lua",
}

-- ============================================================
-- State
-- ============================================================
local Rayfield = nil
local window = nil
local targetDropdown = nil
local targetOptionToId = {}
local selectedTargetLabel = "Best (auto)"
local busy = false
local autoOn = false

local function engine()
	return _G.PackAI
end

local function out(msg)
	print("[PackAI] " .. tostring(msg))
end

local function loadRayfield()
	for _, url in ipairs(RAYFIELD_URLS) do
		local src = httpGet(url)
		if src then
			local fn = loadstring(src)
			if fn then
				local ok, res = pcall(fn)
				if ok then
					if type(res) == "table" and res.CreateWindow then return res end
					if type(_G.Rayfield) == "table" and _G.Rayfield.CreateWindow then return _G.Rayfield end
				end
			end
		end
	end
	return nil
end

-- ============================================================
-- Pack helpers
-- ============================================================
local function describePack(e)
	if type(e) ~= "table" then return "?" end
	return ("%s | id=%s | rarity=%s | weight=%s | type=%s"):format(
		tostring(e.name), tostring(e.id), tostring(e.rarity or e.rarityRank or "?"),
		tostring(e.weight or 0), tostring(e.packType or "?"))
end

local function scanAndReport()
	local P = engine()
	if not P then out("engine not ready") return {} end
	local packs = P.PackDetector.scan(true)
	out(("scan: %d pack(s) found"):format(#packs))
	for i = 1, math.min(#packs, 12) do
		out(("  [%d] %s"):format(i, describePack(packs[i])))
	end
	return packs
end

local function refreshDropdown(packs)
	if not targetDropdown then return end
	local options = { "Best (auto)" }
	targetOptionToId = { ["Best (auto)"] = nil }
	for i = 1, math.min(#packs, 25) do
		local e = packs[i]
		local label = ("%d. %s (%s)"):format(i, tostring(e.name), tostring(e.rarity or e.packType or "?"))
		options[#options + 1] = label
		targetOptionToId[label] = e.id
	end
	pcall(function() targetDropdown:Refresh(options, true) end)
end

local function pickTarget(packs)
	if type(packs) ~= "table" or #packs == 0 then return nil end
	local P = engine()
	local id = targetOptionToId[selectedTargetLabel]
	if id ~= nil then
		for _, e in ipairs(packs) do
			if tostring(e.id) == tostring(id) then return e end
		end
	end
	for _, e in ipairs(packs) do
		if P and P.PackDetector.isAvailable(e) then return e end
	end
	return nil
end

-- ============================================================
-- Actions
-- ============================================================
local function runJourney(pack)
	local P = engine()
	if not P then out("engine not ready") return end
	if busy then out("a journey is already running — wait or press Stop") return end
	if not pack then out("no pack to steal — press Scan Packs first") return end
	busy = true
	out(("stealing %s (%s) ..."):format(tostring(pack.name), tostring(pack.id)))
	task.spawn(function()
		local ok, err = pcall(function() P.AI.runJourney(pack) end)
		busy = false
		if ok then
			out(("journey finished: state=%s cycles=%s"):format(
				tostring(P.AI.state), tostring(P.AI.cycleCount)))
		else
			out("journey error: " .. tostring(err))
		end
	end)
end

local function stopAll()
	local P = engine()
	if P then pcall(function() P.AI.stop() end) end
	busy = false
	autoOn = false
	out("stopped (navigation cancelled, carry listeners off)")
end

local function returnHome()
	local P = engine()
	if not P then return end
	local obs = P.Observation.latest(1)
	local base = obs and obs.base
	local basePos = base and base.position
	if not basePos then out("return: base not found in observation") return end
	out("returning home ...")
	local arrived = P.Navigation.navigate(basePos, obs, function()
		return not P.Carrying.confirm() -- stop if the carry ends unexpectedly
	end)
	out(("return: arrived=%s abort=%s recalcs=%s"):format(
		tostring(arrived), tostring(P.Navigation.abortReason), tostring(P.Navigation.recalcsUsed)))
end

local function deliverAtBase()
	local P = engine()
	if not P then return end
	local obs = P.Observation.latest(0.5)
	local basePlot = obs and obs.base and obs.base.plot
	local entry = P.Carrying.packRef
	local ok, note = P.Delivery.deliver(entry, basePlot)
	if ok then
		out("delivered: " .. tostring(note))
	else
		local dropped, dnote = P.Delivery.dropAtBase(basePlot)
		out(("deliver failed (%s); drop=%s (%s)"):format(tostring(note), tostring(dropped), tostring(dnote)))
	end
end

local function dropAtBase()
	local P = engine()
	if not P then return end
	local obs = P.Observation.latest(0.5)
	local ok, note = P.Delivery.dropAtBase(obs and obs.base and obs.base.plot)
	out(("drop: ok=%s note=%s"):format(tostring(ok), tostring(note)))
end

local function printStatus()
	local P = engine()
	if not P then return end
	out(P.AI.status())
	out(("carry now: %s | lastRejected: %s | rejections: %s"):format(
		tostring(P.Carrying.confirm()), tostring(P.Acquisition.lastRejected),
		tostring(P.Acquisition.rejectionCount)))
end

local function printObservation()
	local P = engine()
	if not P then return end
	local obs = P.Observation.build()
	local char = obs.character or {}
	local base = obs.base or {}
	local zone = obs.safeZone or {}
	local pursuit = obs.pursuit or {}
	local closest = pursuit.closest
	out(("obs: char=%s | packs=%d | carrying=%s | base=%s | safeZone=%s inside=%s | threat=%s closest=%s"):format(
		tostring(char.position), #(obs.packs or {}), tostring(obs.carrying),
		tostring(base.position), tostring(zone.position), tostring(zone.inside),
		tostring(pursuit.threat), closest and tostring(closest.distance) or "none"))
end

local function printCapabilities()
	local P = engine()
	if not P then return end
	local caps = P.Config.Capabilities
	out(("tags=%s stream=%s writefile=%s readfile=%s http=%s moveto=%s stealingAttr=%s graceAttr=%s"):format(
		tostring(caps.HasTags), tostring(caps.HasStreamReq), tostring(caps.HasWriteFile),
		tostring(caps.HasReadFile), tostring(caps.HasHttp), tostring(caps.HasMoveTo),
		tostring(caps.StealingAttr), tostring(caps.GraceAttr)))
	local names = {}
	for path in pairs(caps.Remotes or {}) do names[#names + 1] = path end
	table.sort(names)
	out(("remotes (%d): %s"):format(#names, table.concat(names, ", ")))
end

local function printTraversal()
	local P = engine()
	if not P then return end
	local methods = P.Traversal.Methods or {}
	for name, info in pairs(methods) do
		out(("  method %s: available=%s score=%s %s"):format(
			tostring(name), tostring(info.available), tostring(info.score), tostring(info.describe or "")))
	end
	out(("walk speed: %s"):format(tostring(P.Traversal.MaxWalkSpeed)))
end

local function printPerformance()
	local P = engine()
	if not P then return end
	out(P.Performance.formatted())
	local name, val = P.Performance.topMethod()
	out(("best method: %s (%s)"):format(tostring(name), tostring(val)))
end

-- ============================================================
-- Window
-- ============================================================
function HubUI.show()
	if window then return end
	Rayfield = Rayfield or loadRayfield()
	if not Rayfield then
		warn("[PackAI] Rayfield could not be loaded — no control window")
		return
	end

	window = Rayfield:CreateWindow({
		Name = "Anime Pack Hub",
		LoadingTitle = "Anime Pack Hub",
		LoadingSubtitle = "AI engine control",
		ConfigurationSaving = { Enabled = false },
		KeySystem = false,
	})

	-- ---------------------------------------------------------- Steal
	local stealTab = window:CreateTab("Steal", 4483362458)
	stealTab:CreateSection("Packs")
	stealTab:CreateParagraph({
		Title = "Press a button to act",
		Content = "The AI does nothing on its own. Scan lists packs; Steal runs the full cycle: travel → grab → carry → return → safe zone → deliver.",
	})
	stealTab:CreateButton({
		Name = "🔍 Scan Packs (print list)",
		Callback = function()
			local packs = scanAndReport()
			refreshDropdown(packs)
		end,
	})
	targetDropdown = stealTab:CreateDropdown({
		Name = "Target Pack",
		Options = { "Best (auto)" },
		CurrentOption = { "Best (auto)" },
		Flag = "TargetPack",
		Callback = function(option)
			local v = type(option) == "table" and option[1] or option
			selectedTargetLabel = tostring(v or "Best (auto)")
			out("target: " .. selectedTargetLabel)
		end,
	})
	stealTab:CreateButton({
		Name = "⚡ Steal Best Pack — full cycle",
		Callback = function()
			selectedTargetLabel = "Best (auto)"
			local packs = scanAndReport()
			refreshDropdown(packs)
			runJourney(pickTarget(packs))
		end,
	})
	stealTab:CreateButton({
		Name = "🎯 Steal Selected Pack — full cycle",
		Callback = function()
			if selectedTargetLabel == "Best (auto)" then
				out("pick a pack in Target Pack first (or use Steal Best Pack)")
				return
			end
			local packs = scanAndReport()
			runJourney(pickTarget(packs))
		end,
	})
	stealTab:CreateButton({
		Name = "🛑 Stop / Cancel",
		Callback = function()
			stopAll()
		end,
	})

	-- ---------------------------------------------- Return & Deliver
	local returnTab = window:CreateTab("Return & Deliver", 4483362458)
	returnTab:CreateSection("Getting the pack home")
	returnTab:CreateButton({
		Name = "🏠 Return Home (navigate to base)",
		Callback = function() returnHome() end,
	})
	returnTab:CreateButton({
		Name = "📦 Deliver at Base (verify placement)",
		Callback = function() deliverAtBase() end,
	})
	returnTab:CreateButton({
		Name = "💨 Drop Carried Pack",
		Callback = function() dropAtBase() end,
	})
	returnTab:CreateButton({
		Name = "🖨 Print Status",
		Callback = function() printStatus() end,
	})

	-- ------------------------------------------------------- Learning
	local learnTab = window:CreateTab("Learning", 4483362458)
	learnTab:CreateSection("Learned routes & outcomes")
	learnTab:CreateButton({
		Name = "📊 Print Performance Report",
		Callback = function() printPerformance() end,
	})
	learnTab:CreateButton({
		Name = "🧹 Reset Learning",
		Callback = function()
			local P = engine()
			if P then P.AI.resetLearning() end
			out("learning reset")
		end,
	})
	learnTab:CreateButton({
		Name = "💾 Save Memory",
		Callback = function()
			local P = engine()
			if P then out("memory saved: " .. tostring(P.LearningMemory.save())) end
		end,
	})
	learnTab:CreateButton({
		Name = "📂 Load Memory",
		Callback = function()
			local P = engine()
			if P then out("memory loaded: " .. tostring(P.LearningMemory.load())) end
		end,
	})
	learnTab:CreateToggle({
		Name = "Persist Learning (auto save/load)",
		CurrentValue = false,
		Flag = "PersistLearning",
		Callback = function(v)
			local P = engine()
			if P then
				P.Config.TUNABLES.PersistLearning = v == true
				out("persist learning: " .. tostring(v))
				if v then pcall(function() P.LearningMemory.load() end) end
			end
		end,
	})

	-- ---------------------------------------------------- Diagnostics
	local diagTab = window:CreateTab("Diagnostics", 4483362458)
	diagTab:CreateSection("Engine")
	diagTab:CreateToggle({
		Name = "Auto Brain (AI decides by itself)",
		CurrentValue = false,
		Flag = "AutoBrain",
		Callback = function(v)
			local P = engine()
			if not P then return end
			autoOn = v == true
			if autoOn then
				P.AI.start()
				out("auto brain ON")
			else
				P.AI.stop()
				out("auto brain OFF")
			end
		end,
	})
	diagTab:CreateButton({
		Name = "🖨 Print Capabilities & Remotes",
		Callback = function() printCapabilities() end,
	})
	diagTab:CreateButton({
		Name = "👁 Print Observation",
		Callback = function() printObservation() end,
	})
	diagTab:CreateButton({
		Name = "🚶 Print Traversal Methods",
		Callback = function() printTraversal() end,
	})
	diagTab:CreateButton({
		Name = "🧠 Print AI Status",
		Callback = function() printStatus() end,
	})

	out("Rayfield control window ready — press a button to command the AI")
end

function HubUI.hide()
	if Rayfield and Rayfield.Destroy then pcall(function() Rayfield:Destroy() end) end
	window = nil
end

function HubUI.toggle()
	if not Rayfield then return end
	pcall(function() Rayfield:Toggle() end)
end

return HubUI
