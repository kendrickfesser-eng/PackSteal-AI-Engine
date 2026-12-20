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

local function engine()
	return _G.PackAI
end

local function out(msg)
	print("[PackHub] " .. tostring(msg))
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

local function onSteal()
	local P = engine()
	if not P or not P.StealRun then out("engine not ready") return end
	if P.StealRun.running then out("already stealing — wait") return end
	local choice = nil
	if selected ~= BEST_LABEL then choice = selected end
	task.spawn(function()
		out("Steal: " .. (choice and ("best pack in " .. choice) or "best pack (all zones)"))
		local ok, why = P.StealRun.start(choice, function(msg) out(msg) end)
		out((ok and "done: " or "failed: ") .. tostring(why))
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

	local options = { BEST_LABEL }
	local P = engine()
	if P and P.StealRun and P.StealRun.zoneNames then
		for _, name in ipairs(P.StealRun.zoneNames()) do
			if name ~= BEST_LABEL then options[#options + 1] = name end
		end
	end

	tab:CreateDropdown({
		Name = "Pack",
		Options = options,
		CurrentOption = { BEST_LABEL },
		Flag = "PackChoice",
		Callback = function(option)
			local v = type(option) == "table" and option[1] or option
			selected = tostring(v or BEST_LABEL)
			out("selected: " .. selected)
		end,
	})

	tab:CreateButton({
		Name = "⚡ Steal",
		Callback = function()
			onSteal()
		end,
	})

	out("ready — pick a pack and press Steal")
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
