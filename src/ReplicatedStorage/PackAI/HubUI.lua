-- PackAI/HubUI.lua — Rayfield window with ONE dropdown and ONE button.
--   Dropdown "Pack":   ★ Best pack (all zones)  |  or a specific zone
--   Button   "Steal":  scan all zones → walk to the best luck pack →
--                      steal it → walk home → place it (StealRun does it all)
-- Uses _G.PackAI (set by Hub.lua after the modules load).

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

local BEST_LABEL = "★ Best pack (all zones)"

local Rayfield = nil
local window = nil
local selected = BEST_LABEL
local selectedId = nil

local function engine()
	return _G.PackAI
end

local function out(msg)
	print("[PackHub] " .. tostring(msg))
end

local function notify(title, content, duration)
	if Rayfield and Rayfield.Notify then
		pcall(function()
			Rayfield:Notify({ Title = tostring(title), Content = tostring(content), Duration = duration or 4 })
		end)
	end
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

local onRefresh = nil

local function onSteal()
	local P = engine()
	if not P or not P.StealRun then out("engine not ready") return end
	if P.StealRun.running then out("already stealing — wait") return end
	local choice = nil
	if selected ~= BEST_LABEL then
		choice = selectedId or selected
	end
	task.spawn(function()
		out("Steal: " .. (choice and ("pack " .. tostring(selected)) or "best luck pack (auto)"))
		notify("Steal", choice and ("Stealing " .. tostring(selected)) or "Scanning all zones ...", 3)
		local t0 = os.clock()
		local ok, why = P.StealRun.start(choice, function(msg) out(msg) end)
		out(("%s in %.1fs: %s"):format(ok and "done" or "failed", os.clock() - t0, tostring(why)))
		notify(ok and "Steal done" or "Steal failed", tostring(why), 5)
		-- refresh the pack list after the run (packs change constantly)
		if onRefresh then pcall(onRefresh) end
	end)
end

function HubUI.show()
	if window then return end
	Rayfield = Rayfield or loadRayfield()
	if not Rayfield then
		warn("[PackHub] Rayfield could not be loaded — no window")
		return
	end

	window = Rayfield:CreateWindow({
		Name = "Anime Pack Hub",
		LoadingTitle = "Anime Pack Hub",
		LoadingSubtitle = "Steal",
		ConfigurationSaving = { Enabled = false },
		KeySystem = false,
	})

	local tab = window:CreateTab("Steal", 4483362458)

	local labelToId = {}
	local function buildPackOptions()
		local options = { BEST_LABEL }
		labelToId = {}
		local P = engine()
		if P and P.PackDetector and P.PackDetector.scan then
			local okScan, packs = pcall(P.PackDetector.scan, true, false)
			if okScan and type(packs) == "table" then
				for i = 1, math.min(#packs, 30) do
					local e = packs[i]
					local label = ("%d. %s — luck %s (%s)"):format(
						i, tostring(e.name), tostring(e.luck or 0), tostring(e.rarity or "?"))
					options[#options + 1] = label
					labelToId[label] = e.id
				end
			end
		end
		return options
	end

	local options = buildPackOptions()

	local packDropdown = tab:CreateDropdown({
		Name = "Pack (by luck)",
		Options = options,
		CurrentOption = { BEST_LABEL },
		Flag = "PackChoice",
		Callback = function(option)
			local v = type(option) == "table" and option[1] or option
			selected = tostring(v or BEST_LABEL)
			selectedId = labelToId[selected]
			out("selected: " .. selected)
		end,
	})

	onRefresh = function()
		local newOptions = buildPackOptions()
		if packDropdown then pcall(function() packDropdown:Refresh(newOptions, true) end) end
	end

	tab:CreateButton({
		Name = "⚡ Steal",
		Callback = function()
			onSteal()
		end,
	})

	-- ------------------------------------------------------ Movement
	local moveTab = window:CreateTab("Movement", 4483362458)
	moveTab:CreateSection("Movement method")

	local MODE_LABELS = { "hop (fast, default)", "drag", "instant", "walk (safe)" }
	local LABEL_TO_MODE = {
		["hop (fast, default)"] = "hop",
		["drag"] = "drag",
		["instant"] = "instant",
		["walk (safe)"] = "walk",
	}

	moveTab:CreateParagraph({
		Title = "Steal movement = v35 hop engine",
		Content = "hop (default) and drag use the v35 budget: max 200 studs per hop, 480/s, 780 per 2s — moving starts at once (no pathfinding wait). drag interpolates each hop; instant sets CFrame; walk uses the game's own MoveTo. A snap-back lowers the pace and after 5 fails the leg walks.",
	})

	moveTab:CreateDropdown({
		Name = "Method",
		Options = MODE_LABELS,
		CurrentOption = { "hop (fast, default)" },
		Flag = "MoveMode",
		Callback = function(option)
			local v = type(option) == "table" and option[1] or option
			local m = LABEL_TO_MODE[tostring(v)] or "hop"
			local P2 = engine()
			if P2 and P2.MoveMode then
				P2.MoveMode.setMode(m)
				local extra = ""
				if m ~= "walk" then
					extra = P2.MoveMode.maxStuds and (" (max " .. tostring(P2.MoveMode.maxStuds) .. " studs)")
						or " (default 32 until calibrated)"
				end
				out("movement mode: " .. m .. extra)
				notify("Movement method", m .. extra, 3)
			end
		end,
	})

	moveTab:CreateButton({
		Name = "📏 Find Max Studs (auto-calibrate)",
		Callback = function()
			local P2 = engine()
			if not P2 or not P2.MoveMode then return end
			if P2.MoveMode.calibrating then out("already calibrating") return end
			if P2.StealRun and P2.StealRun.running then out("busy stealing — stop first") return end
			task.spawn(function()
				out("calibrating max safe step ...")
				notify("Calibration", "Testing steps 16 → 2048 ...", 3)
				local ok, maxStuds = pcall(P2.MoveMode.calibrate, function(msg) out(msg) end)
				if ok then
					out("max safe step: " .. tostring(maxStuds) .. " studs")
					notify("Max studs", tostring(maxStuds) .. " studs — staying on that limit", 5)
				else
					out("calibrate error: " .. tostring(maxStuds))
					notify("Calibration failed", tostring(maxStuds), 5)
				end
			end)
		end,
	})

	moveTab:CreateSection("Test a method (one visible move)")
	local function testMode(modeName)
		local P2 = engine()
		if not P2 or not P2.MoveMode then return end
		if P2.StealRun and P2.StealRun.running then out("busy stealing — stop first") return end
		task.spawn(function()
			out("test " .. modeName .. " ...")
			notify("Testing " .. modeName, "one move in the free direction", 2)
			local called, ok, why = pcall(P2.MoveMode.test, modeName)
			if not called then
				out("test " .. modeName .. " error: " .. tostring(ok))
				notify("Test " .. modeName, "error: " .. tostring(ok), 4)
				return
			end
			if ok then
				out("test " .. modeName .. ": moved (" .. tostring(why) .. ")")
				notify("Test " .. modeName, "moved OK", 3)
			else
				out("test " .. modeName .. ": " .. tostring(why))
				notify("Test " .. modeName, "did not move: " .. tostring(why), 4)
			end
		end)
	end

	moveTab:CreateButton({ Name = "▶ Test drag", Callback = function() testMode("drag") end })
	moveTab:CreateButton({ Name = "▶ Test hop", Callback = function() testMode("hop") end })
	moveTab:CreateButton({ Name = "▶ Test instant", Callback = function() testMode("instant") end })
	moveTab:CreateButton({ Name = "▶ Test walk", Callback = function() testMode("walk") end })

	moveTab:CreateButton({
		Name = "🔁 Reset Calibration",
		Callback = function()
			local P2 = engine()
			if P2 and P2.MoveMode then
				P2.MoveMode.resetCalibration()
				out("movement calibration reset")
			end
		end,
	})

	moveTab:CreateButton({
		Name = "🖨 Print Movement State",
		Callback = function()
			local P2 = engine()
			if P2 and P2.MoveMode then
				out(("mode=%s maxStuds=%s snapBacks=%s"):format(
					tostring(P2.MoveMode.mode), tostring(P2.MoveMode.maxStuds), tostring(P2.MoveMode.snapBacks)))
			end
		end,
	})

	out("ready — pick a pack and press Steal (Movement tab: methods + max studs)")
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
