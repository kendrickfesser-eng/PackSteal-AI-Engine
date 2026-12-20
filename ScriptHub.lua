--[[
	SLATE — a minimal, clean script hub GUI (Roblox executor script)
	===============================================================
	One file, no external UI library. Runs in Delta, Solara, Wave,
	Xeno and any executor with loadstring + HttpGet.

	Run (in your executor):
	  loadstring(game:HttpGet("https://raw.githubusercontent.com/kendrickfesser-eng/PackSteal-AI-Engine/main/ScriptHub.lua"))()

	Inside the hub:
	  • Search box + category sidebar over the script catalog
	  • One-click Run buttons with live status (running / done / failed)
	  • Key gate — default key SLATE, change CONFIG.Key.Keys to your own
	  • Favorites (star) and Recent views, saved between sessions
	  • Auto toggle per script + Settings > Auto-load on inject
	  • Settings: theme (dark / light), window size, toggle keybind
	    (default RightControl)

	Add your own scripts in the CATALOG section:
	  { id = "...", name = "...", desc = "...", category = "Visual",
	    tags = { "word" }, run = function() ... end }   -- your code
	  { id = "...", name = "...", desc = "...", category = "Utility",
	    url = "https://..." }                          -- remote script

	Console access:
	  _G.ScriptHub.show() / hide() / toggle() / destroy() / run("id")
]]

-- ============================================================
-- 1. CONFIG — everything you may want to change lives here
-- ============================================================
local CONFIG = {
	Name = "Slate",
	Version = "1.0",
	SaveFile = "slate_hub.lua", -- written with writefile when the executor allows
	Key = {
		Enabled = true,        -- false = no key gate
		Keys = { "SLATE" },    -- accepted keys — change this before sharing
		Remember = true,       -- stay unlocked after the first unlock
		-- Validate = function(key) return key == "..." end, -- optional own check
	},
	DefaultTheme = "dark",     -- "dark" or "light"
	DefaultSize = "medium",    -- "small", "medium" or "large"
	DefaultKeybind = "RightControl",
	AutoLoad = true,           -- run scripts marked Auto when the hub loads
	BaseWidth = 600,
	BaseHeight = 420,
}

-- Layout of the fixed 600x420 window (UIScale zooms the whole thing)
local TOP_BAR = 48
local STATUS_BAR = 28
local SIDEBAR_W = 148
local ROW_W = 422
local ROW_H = 68
local LEFT_W = 270
local RIGHT_COL = 118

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

local function httpGet(url)
	if type(request) == "function" then
		local ok, res = pcall(request, { Url = url, Method = "GET" })
		if ok and type(res) == "table" and type(res.Body) == "string" and #res.Body > 0 then return res.Body end
	end
	if syn and syn.request then
		local ok, res = pcall(syn.request, { Url = url, Method = "GET" })
		if ok and type(res) == "table" and type(res.Body) == "string" and #res.Body > 0 then return res.Body end
	end
	if http and http.request then
		local ok, res = pcall(http.request, { Url = url, Method = "GET" })
		if ok and type(res) == "table" and type(res.Body) == "string" and #res.Body > 0 then return res.Body end
	end
	if game and game.HttpGet then
		local ok, body = pcall(function() return game:HttpGet(url, true) end)
		if ok and type(body) == "string" and #body > 0 then return body end
	end
	return nil
end

local function copyText(txt)
	if type(txt) ~= "string" or #txt == 0 then return false end
	if type(setclipboard) == "function" and pcall(setclipboard, txt) then return true end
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
local Lighting = service("Lighting")
local TweenService = service("TweenService")
local UserInputService = service("UserInputService")
local LP = Players.LocalPlayer

-- ============================================================
-- 3. CATALOG — every script the hub lists
-- ============================================================
-- Add your own entries:
--   run = function() ... end      built-in code, return a status text
--   url = "https://..."           remote script (downloaded + loadstring)
--   source = "print('hi')"        raw Lua source, compiled directly
-- Each entry needs: id (unique), name, desc, category. tags are for search.
-- Categories appear in the sidebar in the order they first appear here.
-- ------------------------------------------------------------
local function localHumanoid()
	local char = LP and LP.Character
	if not char then return nil end
	return char:FindFirstChildOfClass("Humanoid")
end

-- Visual ------------------------------------------------------
local fullbrightSaved = nil
local function runFullbright()
	local L = Lighting
	if fullbrightSaved then
		L.Brightness = fullbrightSaved.brightness
		L.Ambient = fullbrightSaved.ambient
		L.OutdoorAmbient = fullbrightSaved.outdoor
		L.GlobalShadows = fullbrightSaved.shadows
		fullbrightSaved = nil
		return "Off"
	end
	fullbrightSaved = {
		brightness = L.Brightness,
		ambient = L.Ambient,
		outdoor = L.OutdoorAmbient,
		shadows = L.GlobalShadows,
	}
	L.Brightness = 2
	L.Ambient = Color3.fromRGB(170, 170, 170)
	L.OutdoorAmbient = Color3.fromRGB(170, 170, 170)
	L.GlobalShadows = false
	return "On"
end

local fogSaved = nil
local function runClearFog()
	local L = Lighting
	if fogSaved then
		L.FogEnd = fogSaved
		fogSaved = nil
		return "Off"
	end
	fogSaved = L.FogEnd
	L.FogEnd = 100000
	return "On"
end

local function runDayNight()
	if Lighting.ClockTime >= 6 and Lighting.ClockTime < 18 then
		Lighting.ClockTime = 0
		return "Night"
	end
	Lighting.ClockTime = 14
	return "Day"
end

-- Movement ----------------------------------------------------
local jumpConn = nil
local function runInfiniteJump()
	if jumpConn then
		jumpConn:Disconnect()
		jumpConn = nil
		return "Off"
	end
	jumpConn = UserInputService.JumpRequest:Connect(function()
		local h = localHumanoid()
		if h then h:ChangeState(Enum.HumanoidStateType.Jumping) end
	end)
	return "On"
end

local speedSaved = nil
local function runSpeedBoost()
	local h = localHumanoid()
	if not h then error("No character") end
	if speedSaved then
		h.WalkSpeed = speedSaved
		speedSaved = nil
		return "Off"
	end
	speedSaved = h.WalkSpeed
	h.WalkSpeed = 50
	return "On — 50"
end

-- Utility -----------------------------------------------------
local afkConn = nil
local function runAntiAfk()
	if afkConn then
		afkConn:Disconnect()
		afkConn = nil
		return "Off"
	end
	local vu = service("VirtualUser")
	afkConn = LP.Idled:Connect(function()
		pcall(function()
			vu:CaptureController()
			vu:ClickButton1(Vector2.new(0, 0))
		end)
	end)
	return "On"
end

local function runResetCharacter()
	local h = localHumanoid()
	if not h then error("No character") end
	h.Health = 0
	return "Resetting"
end

local function runRejoin()
	local ts = service("TeleportService")
	local ok = pcall(function() ts:Teleport(game.PlaceId, LP) end)
	if ok then return "Rejoining…" end
	ok = pcall(function() ts:TeleportAsync(game.PlaceId, { LP }) end)
	if ok then return "Rejoining…" end
	error("Teleport failed — try again")
end

local function runServerHop()
	local url = ("https://games.roblox.com/v1/games/%d/servers/Public?limit=100&excludeFullGames=true"):format(game.PlaceId)
	local body = httpGet(url)
	if not body then error("No HTTP access") end
	local httpService = service("HttpService")
	local ok, data = pcall(function() return httpService:JSONDecode(body) end)
	if not ok or type(data) ~= "table" or type(data.data) ~= "table" then error("Bad server list") end
	local pick = nil
	for _, server in ipairs(data.data) do
		if type(server) == "table" and type(server.id) == "string" and server.id ~= game.JobId then
			pick = server.id
			break
		end
	end
	if not pick then error("No other server found") end
	local ts = service("TeleportService")
	local okTp = pcall(function() ts:TeleportToPlaceInstance(game.PlaceId, pick, LP) end)
	if not okTp then
		okTp = pcall(function() ts:TeleportToPlaceInstance(game.PlaceId, pick) end)
	end
	if not okTp then error("Hop failed — try again") end
	return "Hopping…"
end

local function runCopyServerInfo()
	local text = ("PlaceId=%d  JobId=%s  UserId=%d"):format(game.PlaceId, tostring(game.JobId), LP.UserId)
	if not copyText(text) then error("No clipboard access") end
	return "Copied"
end

-- The catalog -------------------------------------------------
local CATALOG = {
	{
		id = "fullbright",
		name = "Fullbright",
		desc = "Lights up the whole map so you can see in the dark.",
		category = "Visual",
		tags = { "light", "bright", "dark", "night", "vision" },
		run = runFullbright,
	},
	{
		id = "clearfog",
		name = "Clear Fog",
		desc = "Removes distance fog for a clean view.",
		category = "Visual",
		tags = { "fog", "clear", "weather", "view" },
		run = runClearFog,
	},
	{
		id = "daynight",
		name = "Day / Night",
		desc = "Flips the sky between day and night.",
		category = "Visual",
		tags = { "time", "sky", "day", "night", "clock" },
		run = runDayNight,
	},
	{
		id = "infinitejump",
		name = "Infinite Jump",
		desc = "Jump again in mid-air while it is on.",
		category = "Movement",
		tags = { "jump", "air", "climb" },
		run = runInfiniteJump,
	},
	{
		id = "speedboost",
		name = "Speed Boost",
		desc = "Raises your walk speed to 50, and back to normal.",
		category = "Movement",
		tags = { "speed", "walk", "fast", "run" },
		run = runSpeedBoost,
	},
	{
		id = "antiafk",
		name = "Anti-AFK",
		desc = "Stops the game from kicking you for being idle.",
		category = "Utility",
		tags = { "afk", "idle", "kick", "stay" },
		run = runAntiAfk,
	},
	{
		id = "reset",
		name = "Reset Character",
		desc = "Respawns your character right away.",
		category = "Utility",
		tags = { "respawn", "reset", "die" },
		run = runResetCharacter,
	},
	{
		id = "rejoin",
		name = "Rejoin Server",
		desc = "Rejoins this same server.",
		category = "Utility",
		tags = { "teleport", "rejoin", "restart" },
		run = runRejoin,
	},
	{
		id = "serverhop",
		name = "Server Hop",
		desc = "Moves you to a different public server of this game.",
		category = "Utility",
		tags = { "hop", "server", "teleport", "swap" },
		run = runServerHop,
	},
	{
		id = "copyserver",
		name = "Copy Server Info",
		desc = "Copies the place id, job id and your user id.",
		category = "Utility",
		tags = { "copy", "jobid", "placeid", "clipboard" },
		run = runCopyServerInfo,
	},
	-- Example remote script (uncomment and edit):
	-- {
	-- 	id = "myscript",
	-- 	name = "My Script",
	-- 	desc = "What it does, in one line.",
	-- 	category = "Utility",
	-- 	tags = { "mine" },
	-- 	url = "https://raw.githubusercontent.com/you/repo/main/script.lua",
	-- },
}

local function catalogById(id)
	for _, entry in ipairs(CATALOG) do
		if entry.id == id then return entry end
	end
	return nil
end

-- ============================================================
-- 4. STATE — settings, favorites, recent, saved to disk
-- ============================================================
local SCALES = { small = 0.85, medium = 1, large = 1.15 }

local state = {
	view = "all",
	query = "",
	settings = {
		theme = CONFIG.DefaultTheme,
		size = CONFIG.DefaultSize,
		keybind = CONFIG.DefaultKeybind,
		autoLoad = CONFIG.AutoLoad == true,
	},
	favorites = {},
	autos = {},
	recent = {},
	unlocked = not CONFIG.Key.Enabled,
}

local function serialize(value, level)
	local kind = type(value)
	if kind == "string" then
		return string.format("%q", value)
	elseif kind == "number" then
		if value ~= value then return "0" end
		return tostring(value)
	elseif kind == "boolean" then
		return value and "true" or "false"
	elseif kind == "table" then
		local parts = {}
		local depth = level or 0
		local pad = string.rep("\t", depth + 1)
		for k, v in pairs(value) do
			local key
			if type(k) == "number" then
				key = "[" .. tostring(k) .. "]"
			elseif type(k) == "string" and k:match("^[%a_][%w_]*$") then
				key = k
			else
				key = "[" .. serialize(k, 0) .. "]"
			end
			parts[#parts + 1] = pad .. key .. " = " .. serialize(v, depth + 1)
		end
		return "{\n" .. table.concat(parts, ",\n") .. "\n" .. string.rep("\t", depth) .. "}"
	end
	return "nil"
end

local function load()
	if type(readfile) ~= "function" then return end
	local ok, content = pcall(readfile, CONFIG.SaveFile)
	if not ok or type(content) ~= "string" or #content == 0 then return end
	local chunk = loadstring(content, "SlateConfig")
	if not chunk then return end
	local okRun, data = pcall(chunk)
	if not okRun or type(data) ~= "table" then return end

	local saved = type(data.settings) == "table" and data.settings or {}
	if saved.theme == "dark" or saved.theme == "light" then state.settings.theme = saved.theme end
	if type(saved.size) == "string" and SCALES[saved.size] then state.settings.size = saved.size end
	if type(saved.keybind) == "string" then
		local okKey, kc = pcall(function() return Enum.KeyCode[saved.keybind] end)
		if okKey and kc then state.settings.keybind = kc.Name end
	end
	if type(saved.autoLoad) == "boolean" then state.settings.autoLoad = saved.autoLoad end

	if type(data.favorites) == "table" then
		for id, flag in pairs(data.favorites) do
			if type(id) == "string" and flag == true and catalogById(id) then state.favorites[id] = true end
		end
	end
	if type(data.autos) == "table" then
		for id, flag in pairs(data.autos) do
			if type(id) == "string" and flag == true and catalogById(id) then state.autos[id] = true end
		end
	end
	if type(data.recent) == "table" then
		local list = {}
		for _, id in ipairs(data.recent) do
			if type(id) == "string" and catalogById(id) and #list < 12 then list[#list + 1] = id end
		end
		state.recent = list
	end
	if data.unlocked == true and CONFIG.Key.Remember then state.unlocked = true end
end

local function save()
	if type(writefile) ~= "function" then return end
	local data = {
		settings = state.settings,
		favorites = state.favorites,
		autos = state.autos,
		recent = state.recent,
		unlocked = CONFIG.Key.Remember == true and state.unlocked == true,
	}
	pcall(writefile, CONFIG.SaveFile, "-- Slate hub config — safe to delete\nreturn " .. serialize(data, 0) .. "\n")
end

-- ============================================================
-- 5. THEME + UI KIT — bindings let the theme switch live
-- ============================================================
local PALETTES = {
	dark = {
		bg = Color3.fromRGB(15, 16, 19),
		surface = Color3.fromRGB(21, 22, 26),
		raised = Color3.fromRGB(28, 30, 35),
		hover = Color3.fromRGB(35, 37, 43),
		border = Color3.fromRGB(40, 42, 49),
		text = Color3.fromRGB(238, 240, 243),
		muted = Color3.fromRGB(140, 144, 153),
		faint = Color3.fromRGB(96, 100, 109),
		accent = Color3.fromRGB(238, 240, 243),
		accentHover = Color3.fromRGB(214, 217, 224),
		accentText = Color3.fromRGB(15, 16, 19),
		ok = Color3.fromRGB(74, 222, 128),
		err = Color3.fromRGB(248, 113, 113),
		warn = Color3.fromRGB(250, 204, 21),
	},
	light = {
		bg = Color3.fromRGB(250, 250, 251),
		surface = Color3.fromRGB(255, 255, 255),
		raised = Color3.fromRGB(243, 244, 246),
		hover = Color3.fromRGB(236, 237, 241),
		border = Color3.fromRGB(227, 229, 234),
		text = Color3.fromRGB(15, 16, 19),
		muted = Color3.fromRGB(105, 110, 120),
		faint = Color3.fromRGB(150, 154, 163),
		accent = Color3.fromRGB(15, 16, 19),
		accentHover = Color3.fromRGB(48, 50, 56),
		accentText = Color3.fromRGB(255, 255, 255),
		ok = Color3.fromRGB(22, 163, 74),
		err = Color3.fromRGB(220, 38, 38),
		warn = Color3.fromRGB(202, 138, 4),
	},
}

local Theme = PALETTES.dark
local bindings = {}

local function bind(obj, prop, role)
	local entry = { obj = obj, prop = prop, role = role }
	bindings[#bindings + 1] = entry
	obj[prop] = Theme[role]
	return entry
end

local function setRole(entry, role)
	entry.role = role
	entry.obj[entry.prop] = Theme[role]
end

local function pruneBindings()
	for i = #bindings, 1, -1 do
		local entry = bindings[i]
		if not entry.obj or entry.obj.Parent == nil then
			table.remove(bindings, i)
		end
	end
end

local function applyTheme(name)
	Theme = PALETTES[name] or PALETTES.dark
	pruneBindings()
	for _, entry in ipairs(bindings) do
		pcall(function() entry.obj[entry.prop] = Theme[entry.role] end)
	end
end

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

local function stroke(obj, role, thickness)
	local s = Instance.new("UIStroke")
	s.Thickness = thickness or 1
	s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	bind(s, "Color", role or "border")
	s.Parent = obj
	return s
end

local function vlist(parent, gap)
	local l = Instance.new("UIListLayout")
	l.SortOrder = Enum.SortOrder.LayoutOrder
	l.FillDirection = Enum.FillDirection.Vertical
	l.Padding = UDim.new(0, gap or 0)
	l.Parent = parent
	return l
end

local function pad(obj, top, right, bottom, left)
	local p = Instance.new("UIPadding")
	right = right or top
	bottom = bottom or top
	left = left or right
	p.PaddingTop = UDim.new(0, top or 0)
	p.PaddingRight = UDim.new(0, right or 0)
	p.PaddingBottom = UDim.new(0, bottom or 0)
	p.PaddingLeft = UDim.new(0, left or 0)
	p.Parent = obj
	return p
end

local function tween(obj, props, duration)
	local info = TweenInfo.new(duration or 0.14, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
	local tw = TweenService:Create(obj, info, props)
	tw:Play()
	return tw
end

local function formatKey(name)
	local s = tostring(name or "None")
	s = s:gsub("(%l)(%u)", "%1 %2")
	s = s:gsub("(%u)(%u%l)", "%1 %2")
	return s
end

local function formatDuration(dt)
	if dt < 1 then return string.format("%.2fs", dt) end
	return string.format("%.1fs", dt)
end

local function keyCodeFor(name)
	local ok, kc = pcall(function() return Enum.KeyCode[tostring(name or "")] end)
	if ok and kc then return kc end
	return Enum.KeyCode.RightControl
end

-- ============================================================
-- 6. HUB — state wiring, runner, views, input, boot
-- ============================================================
local ui = {}
local widgets = {}
local statuses = {}
local running = {}
local connections = {}
local api = nil

local runEntry
local rebuildList

local listening = false
local keyCode = nil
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
	widgets = {}
	running = {}
	if api and GENV.ScriptHub == api then
		GENV.ScriptHub = nil
	end
end

local function setStatusBar(text, kind)
	if not ui.statusText then return end
	ui.statusText.Text = tostring(text or "")
	setRole(ui.statusFg, kind == "err" and "err" or (kind == "ok" and "ok" or "muted"))
end

local function toast(title, message, kind)
	if not ui.toastLayer then return end
	local card = new("Frame", {
		Parent = ui.toastLayer,
		Size = UDim2.fromOffset(250, 62),
		BackgroundTransparency = 0, BorderSizePixel = 0,
	})
	bind(card, "BackgroundColor3", "surface")
	corner(card, 9)
	stroke(card, "border", 1)

	local head = new("TextLabel", {
		Parent = card, BackgroundTransparency = 1,
		Position = UDim2.fromOffset(11, 9),
		Size = UDim2.fromOffset(228, 16),
		Font = Enum.Font.GothamSemibold, TextSize = 12,
		Text = tostring(title or ""), TextXAlignment = Enum.TextXAlignment.Left,
		TextTruncate = Enum.TextTruncate.AtEnd,
	})
	bind(head, "TextColor3", kind == "err" and "err" or "ok")

	local body = new("TextLabel", {
		Parent = card, BackgroundTransparency = 1,
		Position = UDim2.fromOffset(11, 27),
		Size = UDim2.fromOffset(228, 28),
		Font = Enum.Font.Gotham, TextSize = 11,
		TextWrapped = true, Text = tostring(message or ""),
		TextXAlignment = Enum.TextXAlignment.Left,
		TextYAlignment = Enum.TextYAlignment.Top,
		TextTruncate = Enum.TextTruncate.AtEnd,
	})
	bind(body, "TextColor3", "muted")

	task.delay(4, function()
		if card and card.Parent then card:Destroy() end
	end)
end

local function refreshRow(id)
	local w = widgets[id]
	if not w then return end

	if state.favorites[id] then
		w.star.Text = "★"
		setRole(w.starFg, "accent")
	else
		w.star.Text = "☆"
		setRole(w.starFg, "muted")
	end

	if state.autos[id] then
		setRole(w.autoBg, "accent")
		setRole(w.autoFg, "accentText")
	else
		setRole(w.autoBg, "raised")
		setRole(w.autoFg, "muted")
	end

	if running[id] then
		w.runBtn.Text = "…"
		setRole(w.runBg, "raised")
		setRole(w.runFg, "muted")
	else
		w.runBtn.Text = "Run"
		setRole(w.runBg, "accent")
		setRole(w.runFg, "accentText")
	end

	local st = statuses[id]
	if st then
		w.status.Visible = true
		w.status.Text = tostring(st.text or "")
		local role = "warn"
		if st.kind == "done" then
			role = "ok"
		elseif st.kind == "error" then
			role = "err"
		end
		setRole(w.statusFg, role)
	else
		w.status.Visible = false
	end
end

local function toggleFavorite(id)
	state.favorites[id] = (not state.favorites[id]) and true or nil
	save()
	refreshRow(id)
	if state.view == "fav" then rebuildList() end
end

local function toggleAuto(id)
	state.autos[id] = (not state.autos[id]) and true or nil
	save()
	refreshRow(id)
end

local function createRow(parent, entry, order)
	local id = tostring(entry.id)
	local category = tostring(entry.category or "Other")
	local pillW = math.max(40, 16 + #category * 6)

	local row = new("Frame", {
		Parent = parent, Name = "Row", LayoutOrder = order,
		Size = UDim2.fromOffset(ROW_W, ROW_H),
		BackgroundTransparency = 0, BorderSizePixel = 0,
	})
	bind(row, "BackgroundColor3", "surface")
	corner(row, 10)
	stroke(row, "border", 1)

	local left = new("Frame", {
		Parent = row, BackgroundTransparency = 1,
		Position = UDim2.fromOffset(12, 0),
		Size = UDim2.fromOffset(LEFT_W, ROW_H),
	})

	local title = new("TextLabel", {
		Parent = left, BackgroundTransparency = 1,
		Position = UDim2.fromOffset(0, 10),
		Size = UDim2.fromOffset(LEFT_W - pillW - 8, 18),
		Font = Enum.Font.GothamSemibold, TextSize = 14,
		Text = tostring(entry.name or id), TextXAlignment = Enum.TextXAlignment.Left,
		TextTruncate = Enum.TextTruncate.AtEnd,
	})
	bind(title, "TextColor3", "text")

	local pill = new("TextLabel", {
		Parent = left,
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, 0, 0, 11),
		Size = UDim2.fromOffset(pillW, 16),
		BackgroundTransparency = 0, BorderSizePixel = 0,
		Font = Enum.Font.GothamSemibold, TextSize = 10,
		Text = category,
	})
	bind(pill, "BackgroundColor3", "raised")
	bind(pill, "TextColor3", "muted")
	corner(pill, 5)

	local desc = new("TextLabel", {
		Parent = left, BackgroundTransparency = 1,
		Position = UDim2.fromOffset(0, 30),
		Size = UDim2.fromOffset(LEFT_W, 14),
		Font = Enum.Font.Gotham, TextSize = 12,
		Text = tostring(entry.desc or ""), TextXAlignment = Enum.TextXAlignment.Left,
		TextTruncate = Enum.TextTruncate.AtEnd,
	})
	bind(desc, "TextColor3", "muted")

	local status = new("TextLabel", {
		Parent = left, BackgroundTransparency = 1,
		Position = UDim2.fromOffset(0, 47),
		Size = UDim2.fromOffset(LEFT_W, 14),
		Font = Enum.Font.Gotham, TextSize = 11,
		Text = "", Visible = false, TextXAlignment = Enum.TextXAlignment.Left,
		TextTruncate = Enum.TextTruncate.AtEnd,
	})
	local statusFg = bind(status, "TextColor3", "warn")

	local right = new("Frame", {
		Parent = row, BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -10, 0.5, 0),
		Size = UDim2.fromOffset(RIGHT_COL, 24),
	})

	local star = new("TextButton", {
		Parent = right, Position = UDim2.fromOffset(0, 0),
		Size = UDim2.fromOffset(24, 24),
		BackgroundTransparency = 1, BorderSizePixel = 0, AutoButtonColor = false,
		Font = Enum.Font.Gotham, TextSize = 15, Text = "☆",
	})
	corner(star, 7)
	local starFg = bind(star, "TextColor3", "muted")
	star.MouseEnter:Connect(function()
		star.BackgroundTransparency = 0
		star.BackgroundColor3 = Theme.hover
	end)
	star.MouseLeave:Connect(function()
		star.BackgroundTransparency = 1
	end)

	local autoBtn = new("TextButton", {
		Parent = right, Position = UDim2.fromOffset(29, 0),
		Size = UDim2.fromOffset(38, 24),
		BackgroundTransparency = 0, BorderSizePixel = 0, AutoButtonColor = false,
		Font = Enum.Font.GothamSemibold, TextSize = 10, Text = "Auto",
	})
	corner(autoBtn, 7)
	local autoBg = bind(autoBtn, "BackgroundColor3", "raised")
	local autoFg = bind(autoBtn, "TextColor3", "muted")

	local runBtn = new("TextButton", {
		Parent = right, Position = UDim2.fromOffset(72, 0),
		Size = UDim2.fromOffset(46, 24),
		BackgroundTransparency = 0, BorderSizePixel = 0, AutoButtonColor = false,
		Font = Enum.Font.GothamSemibold, TextSize = 11, Text = "Run",
	})
	corner(runBtn, 7)
	local runBg = bind(runBtn, "BackgroundColor3", "accent")
	local runFg = bind(runBtn, "TextColor3", "accentText")
	runBtn.MouseEnter:Connect(function()
		if not running[id] then runBtn.BackgroundColor3 = Theme.accentHover end
	end)
	runBtn.MouseLeave:Connect(function()
		runBtn.BackgroundColor3 = Theme[runBg.role]
	end)

	star.Activated:Connect(function() toggleFavorite(id) end)
	autoBtn.Activated:Connect(function() toggleAuto(id) end)
	runBtn.Activated:Connect(function() runEntry(entry) end)

	widgets[id] = {
		star = star, starFg = starFg,
		autoBtn = autoBtn, autoBg = autoBg, autoFg = autoFg,
		runBtn = runBtn, runBg = runBg, runFg = runFg,
		status = status, statusFg = statusFg,
	}
	refreshRow(id)
end

local function visibleEntries()
	local query = state.query:lower():gsub("^%s+", ""):gsub("%s+$", "")
	local function matches(entry)
		if query == "" then return true end
		local hay = ((entry.id or "") .. " " .. (entry.name or "") .. " " .. (entry.desc or "") .. " "
			.. (entry.category or "") .. " " .. table.concat(entry.tags or {}, " ")):lower()
		return hay:find(query, 1, true) ~= nil
	end
	local results = {}
	if state.view == "recent" then
		for _, id in ipairs(state.recent) do
			local entry = catalogById(id)
			if entry and matches(entry) then results[#results + 1] = entry end
		end
	elseif state.view == "fav" then
		for _, entry in ipairs(CATALOG) do
			if state.favorites[entry.id] and matches(entry) then results[#results + 1] = entry end
		end
	elseif state.view == "all" then
		for _, entry in ipairs(CATALOG) do
			if matches(entry) then results[#results + 1] = entry end
		end
	else
		for _, entry in ipairs(CATALOG) do
			if entry.category == state.view and matches(entry) then results[#results + 1] = entry end
		end
	end
	return results
end

local function emptyMessage()
	if state.query ~= "" then
		return "No scripts match \"" .. state.query .. "\"."
	end
	if state.view == "fav" then
		return "No favorites yet. Tap the star on a script to keep it here."
	end
	if state.view == "recent" then
		return "Nothing recent yet. Scripts you run show up here."
	end
	return "No scripts in this category yet."
end

rebuildList = function()
	if not ui.listView then return end
	for _, child in ipairs(ui.listView:GetChildren()) do
		if child.Name == "Row" then child:Destroy() end
	end
	pruneBindings()
	widgets = {}
	local entries = visibleEntries()
	for index, entry in ipairs(entries) do
		createRow(ui.listView, entry, index)
	end
	ui.listView.CanvasPosition = Vector2.new(0, 0)
	ui.emptyLabel.Text = emptyMessage()
	ui.emptyLabel.Visible = (#entries == 0)
	if ui.updateListCanvas then task.defer(ui.updateListCanvas) end
end

local function styleSideItem(item, active)
	item.active = active
	if active then
		item.bg.role = "raised"
		item.fg.role = "text"
		item.btn.BackgroundTransparency = 0
	else
		item.bg.role = "hover"
		item.fg.role = "muted"
		item.btn.BackgroundTransparency = 1
	end
	item.btn.BackgroundColor3 = Theme[item.bg.role]
	item.btn.TextColor3 = Theme[item.fg.role]
end

local function setView(view)
	state.view = view
	for key, item in pairs(ui.sideItems) do
		styleSideItem(item, key == view)
	end
	local isSettings = view == "settings"
	ui.settingsView.Visible = isSettings
	ui.listView.Visible = not isSettings
	ui.search.Visible = (not isSettings) and ui.gate == nil
	if isSettings then
		ui.emptyLabel.Visible = false
	else
		rebuildList()
	end
end

local function recordRecent(id)
	local list = { id }
	for _, rid in ipairs(state.recent) do
		if rid ~= id and #list < 12 then list[#list + 1] = rid end
	end
	state.recent = list
	save()
end

runEntry = function(entry)
	if not entry then return end
	local id = tostring(entry.id)
	if running[id] then return end

	running[id] = true
	statuses[id] = { kind = "running", text = "Running…" }
	recordRecent(id)
	if state.view == "recent" then
		rebuildList()
	else
		refreshRow(id)
	end
	setStatusBar("Running " .. tostring(entry.name or id) .. "…")

	task.spawn(function()
		local t0 = os.clock()
		local ok, result
		if type(entry.run) == "function" then
			ok, result = pcall(entry.run)
		elseif type(entry.url) == "string" then
			ok, result = pcall(function()
				local src = httpGet(entry.url)
				if not src then error("could not download the script") end
				local fn, err = loadstring(src, entry.name or id)
				if not fn then error(err) end
				return fn()
			end)
		elseif type(entry.source) == "string" then
			ok, result = pcall(function()
				local fn, err = loadstring(entry.source, entry.name or id)
				if not fn then error(err) end
				return fn()
			end)
		else
			ok, result = false, "no script source set"
		end

		local dt = os.clock() - t0
		running[id] = nil

		if ok then
			local msg = "Done"
			if type(result) == "string" and result ~= "" then msg = result end
			statuses[id] = { kind = "done", text = msg .. " · " .. formatDuration(dt) }
			refreshRow(id)
			setStatusBar(tostring(entry.name or id) .. " — " .. msg, "ok")
			toast("Done", tostring(entry.name or id) .. " — " .. msg)
			print(("[Slate] %s done in %s (%s)"):format(tostring(entry.name or id), formatDuration(dt), msg))
		else
			local err = tostring(result or "unknown error")
			statuses[id] = { kind = "error", text = "Failed — " .. err }
			refreshRow(id)
			setStatusBar(tostring(entry.name or id) .. " — failed", "err")
			toast("Failed", tostring(entry.name or id) .. " — " .. err, "err")
			warn(("[Slate] %s failed: %s"):format(tostring(entry.name or id), err))
		end
	end)
end

local function runAutoScripts()
	if state.settings.autoLoad ~= true then return end
	local list = {}
	for _, entry in ipairs(CATALOG) do
		if state.autos[entry.id] then list[#list + 1] = entry end
	end
	if #list == 0 then return end
	setStatusBar("Auto-loading " .. #list .. " script" .. (#list == 1 and "" or "s") .. "…")
	for index, entry in ipairs(list) do
		task.delay((index - 1) * 0.25, function()
			runEntry(entry)
		end)
	end
end

local function afterUnlock()
	if ui.search then ui.search.Visible = true end
	setStatusBar("Ready")
	rebuildList()
	runAutoScripts()
end

-- ---- Settings controls --------------------------------------------------
local function makeSegmented(parent, options, getValue, onPick)
	local width = 40
	for _, opt in ipairs(options) do
		opt._w = math.max(40, 12 + #opt.label * 7)
		if opt._w > width then width = opt._w end
	end
	local total = #options * width + (#options - 1) * 2 + 4

	local wrap = new("Frame", {
		Parent = parent,
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -12, 0.5, 0),
		Size = UDim2.fromOffset(total, 28),
		BackgroundTransparency = 0, BorderSizePixel = 0,
	})
	bind(wrap, "BackgroundColor3", "raised")
	corner(wrap, 8)

	local lay = new("UIListLayout", { Parent = wrap })
	lay.FillDirection = Enum.FillDirection.Horizontal
	lay.SortOrder = Enum.SortOrder.LayoutOrder
	lay.Padding = UDim.new(0, 2)
	lay.HorizontalAlignment = Enum.HorizontalAlignment.Center
	lay.VerticalAlignment = Enum.VerticalAlignment.Center

	local items = {}
	local function refresh()
		local current = getValue()
		for _, item in ipairs(items) do
			if item.opt.value == current then
				setRole(item.bg, "accent")
				setRole(item.fg, "accentText")
				item.btn.BackgroundTransparency = 0
			else
				setRole(item.bg, "hover")
				setRole(item.fg, "muted")
				item.btn.BackgroundTransparency = 1
			end
		end
	end

	for index, opt in ipairs(options) do
		local btn = new("TextButton", {
			Parent = wrap, LayoutOrder = index,
			Size = UDim2.fromOffset(width, 24),
			BackgroundTransparency = 1, BorderSizePixel = 0, AutoButtonColor = false,
			Font = Enum.Font.GothamSemibold, TextSize = 11,
			Text = opt.label,
		})
		corner(btn, 6)
		local item = { opt = opt, btn = btn, bg = bind(btn, "BackgroundColor3", "hover"), fg = bind(btn, "TextColor3", "muted") }
		items[#items + 1] = item
		btn.MouseEnter:Connect(function()
			if getValue() ~= opt.value then btn.BackgroundTransparency = 0 end
		end)
		btn.MouseLeave:Connect(function()
			if getValue() ~= opt.value then btn.BackgroundTransparency = 1 end
		end)
		btn.Activated:Connect(function()
			if getValue() == opt.value then return end
			onPick(opt.value)
			refresh()
		end)
	end

	refresh()
	return wrap
end

local function makeSwitch(parent, getValue, onPick)
	local trackBtn = new("TextButton", {
		Parent = parent,
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -12, 0.5, 0),
		Size = UDim2.fromOffset(38, 22),
		BackgroundTransparency = 0, BorderSizePixel = 0, AutoButtonColor = false, Text = "",
	})
	corner(trackBtn, 11)
	local trackBg = bind(trackBtn, "BackgroundColor3", "raised")

	local knob = new("Frame", {
		Parent = trackBtn,
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, 3, 0.5, 0),
		Size = UDim2.fromOffset(16, 16),
		BackgroundTransparency = 0, BorderSizePixel = 0,
	})
	corner(knob, 8)
	local knobBg = bind(knob, "BackgroundColor3", "muted")

	local function refresh(animate)
		local on = getValue() == true
		setRole(trackBg, on and "accent" or "raised")
		setRole(knobBg, on and "accentText" or "muted")
		local goal = UDim2.new(0, on and 19 or 3, 0.5, 0)
		if animate then
			pcall(tween, knob, { Position = goal }, 0.14)
		else
			knob.Position = goal
		end
	end

	trackBtn.Activated:Connect(function()
		onPick(not (getValue() == true))
		refresh(true)
	end)
	refresh(false)
	return trackBtn
end

local function makeKeybindControl(parent)
	local btn = new("TextButton", {
		Parent = parent,
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -12, 0.5, 0),
		Size = UDim2.fromOffset(120, 28),
		BackgroundTransparency = 0, BorderSizePixel = 0, AutoButtonColor = false,
		Font = Enum.Font.GothamSemibold, TextSize = 11, Text = "",
	})
	corner(btn, 8)
	local bg = bind(btn, "BackgroundColor3", "raised")
	local fg = bind(btn, "TextColor3", "text")

	local function refresh()
		if listening then
			setRole(bg, "accent")
			setRole(fg, "accentText")
			btn.Text = "Press a key…"
		else
			setRole(bg, "raised")
			setRole(fg, "text")
			btn.Text = formatKey(state.settings.keybind)
		end
	end

	btn.MouseEnter:Connect(function()
		if not listening then setRole(bg, "hover") end
	end)
	btn.MouseLeave:Connect(function()
		if not listening then setRole(bg, "raised") end
	end)
	btn.Activated:Connect(function()
		if listening then return end
		listening = true
		if ui.search then pcall(function() ui.search:ReleaseFocus() end) end
		refresh()
	end)

	ui.refreshKeybind = refresh
	refresh()
	return btn
end

-- ---- Key gate -----------------------------------------------------------
local function keyMatches(entered)
	local key = tostring(entered or ""):gsub("^%s+", ""):gsub("%s+$", "")
	if key == "" then return false end
	if type(CONFIG.Key.Validate) == "function" then
		local ok, res = pcall(CONFIG.Key.Validate, key)
		return ok and res == true
	end
	for _, allowed in ipairs(CONFIG.Key.Keys or {}) do
		local text = tostring(allowed)
		if key == text or key:lower() == text:lower() then return true end
	end
	return false
end

local function buildGate()
	local gate = new("Frame", {
		Parent = ui.root,
		Position = UDim2.new(0, 0, 0, TOP_BAR + 1),
		Size = UDim2.new(1, 0, 1, -(TOP_BAR + 1)),
		BackgroundTransparency = 0, BorderSizePixel = 0,
	})
	bind(gate, "BackgroundColor3", "bg")

	local box = new("Frame", {
		Parent = gate, BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(0.5, 0, 0.5, -6),
		Size = UDim2.fromOffset(300, 184),
	})

	local mark = new("Frame", {
		Parent = box, BackgroundTransparency = 0, BorderSizePixel = 0,
		Position = UDim2.fromOffset(145, 0), Size = UDim2.fromOffset(10, 10),
	})
	bind(mark, "BackgroundColor3", "accent")
	corner(mark, 3)

	local title = new("TextLabel", {
		Parent = box, BackgroundTransparency = 1,
		Position = UDim2.fromOffset(0, 18), Size = UDim2.fromOffset(300, 24),
		Font = Enum.Font.GothamBold, TextSize = 18, Text = "Locked",
		TextXAlignment = Enum.TextXAlignment.Center,
	})
	bind(title, "TextColor3", "text")

	local note = new("TextLabel", {
		Parent = box, BackgroundTransparency = 1,
		Position = UDim2.fromOffset(0, 46), Size = UDim2.fromOffset(300, 32),
		Font = Enum.Font.Gotham, TextSize = 12, TextWrapped = true,
		Text = "This hub is key protected. Enter your key to unlock it.",
		TextXAlignment = Enum.TextXAlignment.Center,
	})
	bind(note, "TextColor3", "muted")

	local keyBox = new("TextBox", {
		Parent = box,
		Position = UDim2.fromOffset(30, 86), Size = UDim2.fromOffset(240, 36),
		BackgroundTransparency = 0, BorderSizePixel = 0,
		Font = Enum.Font.Gotham, TextSize = 13,
		PlaceholderText = "Key", PlaceholderColor3 = Theme.faint,
		ClearTextOnFocus = false, Text = "",
		TextXAlignment = Enum.TextXAlignment.Center,
	})
	bind(keyBox, "BackgroundColor3", "surface")
	bind(keyBox, "TextColor3", "text")
	bind(keyBox, "PlaceholderColor3", "faint")
	corner(keyBox, 9)
	stroke(keyBox, "border", 1)

	local errLabel = new("TextLabel", {
		Parent = box, BackgroundTransparency = 1,
		Position = UDim2.fromOffset(0, 126), Size = UDim2.fromOffset(300, 16),
		Font = Enum.Font.Gotham, TextSize = 11, Text = "", Visible = false,
		TextXAlignment = Enum.TextXAlignment.Center,
	})
	bind(errLabel, "TextColor3", "err")

	local unlockBtn = new("TextButton", {
		Parent = box,
		Position = UDim2.fromOffset(30, 148), Size = UDim2.fromOffset(240, 36),
		BackgroundTransparency = 0, BorderSizePixel = 0, AutoButtonColor = false,
		Font = Enum.Font.GothamSemibold, TextSize = 13, Text = "Unlock",
	})
	bind(unlockBtn, "BackgroundColor3", "accent")
	bind(unlockBtn, "TextColor3", "accentText")
	corner(unlockBtn, 9)
	unlockBtn.MouseEnter:Connect(function() unlockBtn.BackgroundColor3 = Theme.accentHover end)
	unlockBtn.MouseLeave:Connect(function() unlockBtn.BackgroundColor3 = Theme.accent end)

	local function tryUnlock()
		if keyMatches(keyBox.Text) then
			state.unlocked = true
			save()
			gate:Destroy()
			ui.gate = nil
			afterUnlock()
			return
		end
		errLabel.Visible = true
		errLabel.Text = "That key is not right — try again"
		keyBox.Text = ""
		pcall(function() keyBox:CaptureFocus() end)
	end

	unlockBtn.Activated:Connect(tryUnlock)
	keyBox.FocusLost:Connect(function(enterPressed)
		if enterPressed then tryUnlock() end
	end)

	ui.gate = gate
	if ui.search then ui.search.Visible = false end
end

-- ---- Build the window ---------------------------------------------------
local function buildRoot()
	local gui = new("ScreenGui")
	gui.Name = "SlateHub"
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

	local root = new("Frame", {
		Name = "Window",
		Parent = gui,
		BackgroundColor3 = Theme.bg,
		BorderSizePixel = 0,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(0.5, 0, 0.5, 0),
		Size = UDim2.fromOffset(CONFIG.BaseWidth, CONFIG.BaseHeight),
		ClipsDescendants = true,
	})
	bind(root, "BackgroundColor3", "bg")
	corner(root, 14)
	stroke(root, "border", 1)
	ui.root = root

	local scale = new("UIScale", { Parent = root, Scale = SCALES[state.settings.size] or 1 })
	ui.scale = scale

	-- top bar --------------------------------------------------------------
	local topbar = new("Frame", {
		Parent = root, BackgroundTransparency = 1,
		Position = UDim2.new(0, 0, 0, 0),
		Size = UDim2.new(1, 0, 0, TOP_BAR),
	})
	ui.topbar = topbar

	topbar.InputBegan:Connect(function(input)
		if input.UserInputType ~= Enum.UserInputType.MouseButton1 and input.UserInputType ~= Enum.UserInputType.Touch then return end
		dragging = true
		dragStart = input.Position
		dragOrigin = root.Position
	end)

	local mark = new("Frame", {
		Parent = topbar, BorderSizePixel = 0,
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, 16, 0.5, 0),
		Size = UDim2.fromOffset(8, 8),
	})
	bind(mark, "BackgroundColor3", "accent")
	corner(mark, 3)

	local brand = new("TextLabel", {
		Parent = topbar, BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, 32, 0.5, 0),
		Size = UDim2.fromOffset(120, 20),
		Font = Enum.Font.GothamBold, TextSize = 15,
		Text = CONFIG.Name, TextXAlignment = Enum.TextXAlignment.Left,
	})
	bind(brand, "TextColor3", "text")

	local search = new("TextBox", {
		Parent = topbar,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(0.5, 0, 0.5, 0),
		Size = UDim2.fromOffset(250, 30),
		BackgroundTransparency = 0, BorderSizePixel = 0,
		Font = Enum.Font.Gotham, TextSize = 13,
		PlaceholderText = "Search scripts",
		ClearTextOnFocus = false, Text = "",
		TextXAlignment = Enum.TextXAlignment.Left,
		TextTruncate = Enum.TextTruncate.AtEnd,
	})
	bind(search, "BackgroundColor3", "surface")
	bind(search, "TextColor3", "text")
	bind(search, "PlaceholderColor3", "faint")
	corner(search, 8)
	stroke(search, "border", 1)
	pad(search, 0, 10, 0, 10)
	ui.search = search

	search:GetPropertyChangedSignal("Text"):Connect(function()
		state.query = tostring(search.Text or "")
		if state.view ~= "settings" then rebuildList() end
	end)

	local function topButton(glyph, offsetX, onClick)
		local btn = new("TextButton", {
			Parent = topbar,
			AnchorPoint = Vector2.new(1, 0.5),
			Position = UDim2.new(1, offsetX, 0.5, 0),
			Size = UDim2.fromOffset(28, 28),
			BackgroundTransparency = 1, BorderSizePixel = 0, AutoButtonColor = false,
			Font = Enum.Font.Gotham, TextSize = 16, Text = glyph,
		})
		bind(btn, "TextColor3", "muted")
		corner(btn, 8)
		btn.MouseEnter:Connect(function()
			btn.BackgroundTransparency = 0
			btn.BackgroundColor3 = Theme.hover
		end)
		btn.MouseLeave:Connect(function()
			btn.BackgroundTransparency = 1
		end)
		btn.Activated:Connect(onClick)
		return btn
	end

	topButton("–", -46, function()
		root.Visible = false
	end)
	topButton("×", -14, function()
		destroyHub()
	end)

	local line = new("Frame", {
		Parent = root, BorderSizePixel = 0, BackgroundTransparency = 0,
		Position = UDim2.new(0, 0, 0, TOP_BAR),
		Size = UDim2.new(1, 0, 0, 1),
	})
	bind(line, "BackgroundColor3", "border")

	-- sidebar --------------------------------------------------------------
	local sidebar = new("Frame", {
		Parent = root, BackgroundTransparency = 1,
		Position = UDim2.new(0, 0, 0, TOP_BAR + 1),
		Size = UDim2.new(0, SIDEBAR_W, 1, -(TOP_BAR + 1 + STATUS_BAR)),
	})
	ui.sidebar = sidebar

	local sideList = new("Frame", {
		Parent = sidebar, BackgroundTransparency = 1,
		Position = UDim2.fromOffset(10, 10),
		Size = UDim2.new(0, 128, 1, -54),
	})
	vlist(sideList, 2)

	ui.sideItems = {}

	local function addSideItem(key, text, order)
		local btn = new("TextButton", {
			Parent = sideList, Name = "Side_" .. key, LayoutOrder = order,
			Size = UDim2.fromOffset(128, 30),
			BackgroundTransparency = 1, BorderSizePixel = 0, AutoButtonColor = false,
			Font = Enum.Font.Gotham, TextSize = 13,
			Text = text, TextXAlignment = Enum.TextXAlignment.Left,
		})
		corner(btn, 8)
		pad(btn, 0, 0, 0, 10)
		local item = {
			btn = btn,
			bg = bind(btn, "BackgroundColor3", "hover"),
			fg = bind(btn, "TextColor3", "muted"),
			active = false,
		}
		ui.sideItems[key] = item
		btn.MouseEnter:Connect(function()
			if not item.active then
				btn.BackgroundTransparency = 0
				btn.BackgroundColor3 = Theme.hover
			end
		end)
		btn.MouseLeave:Connect(function()
			if not item.active then btn.BackgroundTransparency = 1 end
		end)
		btn.Activated:Connect(function() setView(key) end)
		styleSideItem(item, state.view == key)
		return item
	end

	addSideItem("all", "All scripts", 1)
	addSideItem("fav", "Favorites", 2)
	addSideItem("recent", "Recent", 3)

	local divider = new("Frame", {
		Parent = sideList, LayoutOrder = 4, BorderSizePixel = 0,
		Size = UDim2.new(1, 0, 0, 1),
	})
	bind(divider, "BackgroundColor3", "border")

	local catLabel = new("TextLabel", {
		Parent = sideList, BackgroundTransparency = 1, LayoutOrder = 5,
		Size = UDim2.fromOffset(128, 20),
		Font = Enum.Font.GothamSemibold, TextSize = 10,
		Text = "CATEGORIES", TextXAlignment = Enum.TextXAlignment.Left,
	})
	bind(catLabel, "TextColor3", "faint")
	pad(catLabel, 0, 0, 0, 10)

	local knownCat = {}
	local order = 5
	for _, entry in ipairs(CATALOG) do
		local cat = tostring(entry.category or "Other")
		if not knownCat[cat] then
			knownCat[cat] = true
			order = order + 1
			addSideItem(cat, cat, order)
		end
	end

	local settingsItem = addSideItem("settings", "Settings", 900)
	settingsItem.btn.Parent = sidebar
	settingsItem.btn.Position = UDim2.new(0, 10, 1, -10)
	settingsItem.btn.AnchorPoint = Vector2.new(0, 1)
	settingsItem.btn.Size = UDim2.fromOffset(128, 30)

	-- main area ------------------------------------------------------------
	local main = new("Frame", {
		Parent = root, BackgroundTransparency = 1,
		Position = UDim2.new(0, SIDEBAR_W, 0, TOP_BAR + 1),
		Size = UDim2.new(1, -SIDEBAR_W, 1, -(TOP_BAR + 1 + STATUS_BAR)),
	})

	local listView = new("ScrollingFrame", {
		Parent = main, BackgroundTransparency = 1, BorderSizePixel = 0,
		Position = UDim2.fromOffset(0, 14),
		Size = UDim2.new(1, 0, 1, -28),
		CanvasSize = UDim2.new(0, 0, 0, 0),
		ScrollingDirection = Enum.ScrollingDirection.Y,
		ScrollBarThickness = 4, ScrollBarImageTransparency = 0.4,
		ClipsDescendants = true,
	})
	bind(listView, "ScrollBarImageColor3", "muted")
	local listLayout = new("UIListLayout", { Parent = listView })
	listLayout.SortOrder = Enum.SortOrder.LayoutOrder
	listLayout.FillDirection = Enum.FillDirection.Vertical
	listLayout.Padding = UDim.new(0, 8)
	listLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	ui.listView = listView
	ui.listLayout = listLayout

	local emptyLabel = new("TextLabel", {
		Parent = main, BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(0.5, 0, 0.5, 0),
		Size = UDim2.fromOffset(380, 40),
		Font = Enum.Font.Gotham, TextSize = 13, TextWrapped = true,
		Text = "", Visible = false, TextXAlignment = Enum.TextXAlignment.Center,
	})
	bind(emptyLabel, "TextColor3", "muted")
	ui.emptyLabel = emptyLabel

	local settingsView = new("ScrollingFrame", {
		Parent = main, Visible = false,
		BackgroundTransparency = 1, BorderSizePixel = 0,
		Position = UDim2.fromOffset(0, 14),
		Size = UDim2.new(1, 0, 1, -28),
		CanvasSize = UDim2.new(0, 0, 0, 0),
		ScrollingDirection = Enum.ScrollingDirection.Y,
		ScrollBarThickness = 4, ScrollBarImageTransparency = 0.4,
		ClipsDescendants = true,
	})
	bind(settingsView, "ScrollBarImageColor3", "muted")
	local settingsLayout = new("UIListLayout", { Parent = settingsView })
	settingsLayout.SortOrder = Enum.SortOrder.LayoutOrder
	settingsLayout.FillDirection = Enum.FillDirection.Vertical
	settingsLayout.Padding = UDim.new(0, 8)
	settingsLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	ui.settingsView = settingsView

	local function autoCanvas(scroll, layout)
		local function update()
			scroll.CanvasSize = UDim2.new(0, scroll.AbsoluteSize.X, 0, layout.AbsoluteContentSize.Y)
		end
		layout:GetPropertyChangedSignal("AbsoluteContentSize"):Connect(update)
		scroll:GetPropertyChangedSignal("AbsoluteSize"):Connect(update)
		update()
		return update
	end
	ui.updateListCanvas = autoCanvas(listView, listLayout)
	autoCanvas(settingsView, settingsLayout)

	-- settings content -----------------------------------------------------
	local function settingsRow(order, titleText, descText)
		local row = new("Frame", {
			Parent = settingsView, LayoutOrder = order, BorderSizePixel = 0,
			Size = UDim2.fromOffset(ROW_W, 56),
		})
		bind(row, "BackgroundColor3", "surface")
		corner(row, 10)
		stroke(row, "border", 1)

		local t = new("TextLabel", {
			Parent = row, BackgroundTransparency = 1,
			Position = UDim2.fromOffset(14, 10), Size = UDim2.fromOffset(200, 18),
			Font = Enum.Font.GothamSemibold, TextSize = 13,
			Text = titleText, TextXAlignment = Enum.TextXAlignment.Left,
			TextTruncate = Enum.TextTruncate.AtEnd,
		})
		bind(t, "TextColor3", "text")

		local d = new("TextLabel", {
			Parent = row, BackgroundTransparency = 1,
			Position = UDim2.fromOffset(14, 29), Size = UDim2.fromOffset(210, 16),
			Font = Enum.Font.Gotham, TextSize = 11,
			Text = descText, TextXAlignment = Enum.TextXAlignment.Left,
			TextTruncate = Enum.TextTruncate.AtEnd,
		})
		bind(d, "TextColor3", "muted")
		return row
	end

	local head = new("TextLabel", {
		Parent = settingsView, BackgroundTransparency = 1, LayoutOrder = 1,
		Size = UDim2.fromOffset(ROW_W, 24),
		Font = Enum.Font.GothamBold, TextSize = 18, Text = "Settings",
		TextXAlignment = Enum.TextXAlignment.Left,
	})
	bind(head, "TextColor3", "text")

	local sub = new("TextLabel", {
		Parent = settingsView, BackgroundTransparency = 1, LayoutOrder = 2,
		Size = UDim2.fromOffset(ROW_W, 16),
		Font = Enum.Font.Gotham, TextSize = 12, Text = "Changes save automatically.",
		TextXAlignment = Enum.TextXAlignment.Left,
	})
	bind(sub, "TextColor3", "muted")

	local themeRow = settingsRow(3, "Theme", "Switch between dark and light.")
	makeSegmented(themeRow, {
		{ value = "dark", label = "Dark" },
		{ value = "light", label = "Light" },
	}, function()
		return state.settings.theme
	end, function(value)
		state.settings.theme = value
		applyTheme(value)
		save()
	end)

	local sizeRow = settingsRow(4, "Window size", "Scale the whole hub window.")
	makeSegmented(sizeRow, {
		{ value = "small", label = "Small" },
		{ value = "medium", label = "Medium" },
		{ value = "large", label = "Large" },
	}, function()
		return state.settings.size
	end, function(value)
		state.settings.size = value
		ui.scale.Scale = SCALES[value] or 1
		save()
	end)

	local keyRow = settingsRow(5, "Toggle keybind", "Press a key to show or hide the hub.")
	makeKeybindControl(keyRow)

	local autoRow = settingsRow(6, "Auto-load on inject", "Run scripts marked Auto when the hub loads.")
	makeSwitch(autoRow, function()
		return state.settings.autoLoad
	end, function(value)
		state.settings.autoLoad = value
		save()
	end)

	local savedNote = "settings save to " .. CONFIG.SaveFile
	if type(writefile) ~= "function" then
		savedNote = "settings are session-only in this executor"
	end
	local foot = new("TextLabel", {
		Parent = settingsView, BackgroundTransparency = 1, LayoutOrder = 7,
		Size = UDim2.fromOffset(ROW_W, 32),
		Font = Enum.Font.Gotham, TextSize = 11, TextWrapped = true,
		Text = CONFIG.Name .. " " .. CONFIG.Version .. " · " .. savedNote,
		TextXAlignment = Enum.TextXAlignment.Left,
	})
	bind(foot, "TextColor3", "faint")

	-- toasts ---------------------------------------------------------------
	local toastLayer = new("Frame", {
		Parent = root, BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(1, 1),
		Position = UDim2.new(1, -15, 1, -36),
		Size = UDim2.fromOffset(250, 220),
	})
	local toastLayout = new("UIListLayout", { Parent = toastLayer })
	toastLayout.SortOrder = Enum.SortOrder.LayoutOrder
	toastLayout.FillDirection = Enum.FillDirection.Vertical
	toastLayout.Padding = UDim.new(0, 6)
	toastLayout.HorizontalAlignment = Enum.HorizontalAlignment.Right
	toastLayout.VerticalAlignment = Enum.VerticalAlignment.Bottom
	ui.toastLayer = toastLayer

	-- status bar -----------------------------------------------------------
	local statusbar = new("Frame", {
		Parent = root, BackgroundTransparency = 1,
		Position = UDim2.new(0, 0, 1, -STATUS_BAR),
		Size = UDim2.new(1, 0, 0, STATUS_BAR),
	})
	local statusLine = new("Frame", {
		Parent = statusbar, BorderSizePixel = 0,
		Position = UDim2.new(0, 0, 0, 0),
		Size = UDim2.new(1, 0, 0, 1),
	})
	bind(statusLine, "BackgroundColor3", "border")

	local statusText = new("TextLabel", {
		Parent = statusbar, BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, 16, 0.5, 0),
		Size = UDim2.fromOffset(360, 16),
		Font = Enum.Font.Gotham, TextSize = 11, Text = "Ready",
		TextXAlignment = Enum.TextXAlignment.Left,
		TextTruncate = Enum.TextTruncate.AtEnd,
	})
	ui.statusFg = bind(statusText, "TextColor3", "muted")
	ui.statusText = statusText

	local hintText = new("TextLabel", {
		Parent = statusbar, BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -16, 0.5, 0),
		Size = UDim2.fromOffset(190, 16),
		Font = Enum.Font.Gotham, TextSize = 11,
		Text = formatKey(keyCode and keyCode.Name or state.settings.keybind) .. " toggles",
		TextXAlignment = Enum.TextXAlignment.Right,
	})
	bind(hintText, "TextColor3", "faint")
	ui.hintText = hintText

	-- gate (drawn last so it covers the hub until unlocked) ---------------
	if CONFIG.Key.Enabled and not state.unlocked then
		buildGate()
	end

	-- open animation ------------------------------------------------------
	local target = SCALES[state.settings.size] or 1
	scale.Scale = target * 0.94
	pcall(tween, scale, { Scale = target }, 0.18)
end

local function applyKeybind(name)
	local kc = keyCodeFor(name)
	keyCode = kc
	state.settings.keybind = kc.Name
	if ui.hintText then
		ui.hintText.Text = formatKey(kc.Name) .. " toggles"
	end
	if ui.refreshKeybind then ui.refreshKeybind() end
	save()
end

local function moveTo(offsetX, offsetY)
	if not ui.root then return end
	local vw, vh = 1280, 720
	local camera = workspace.CurrentCamera
	if camera then
		local size = camera.ViewportSize
		vw = math.max(size.X, 1)
		vh = math.max(size.Y, 1)
	end
	local cx = math.clamp(vw / 2 + offsetX, 0, vw)
	local cy = math.clamp(vh / 2 + offsetY, 0, vh)
	ui.root.Position = UDim2.new(0.5, cx - vw / 2, 0.5, cy - vh / 2)
end

local function startInput()
	track(UserInputService.InputBegan:Connect(function(input, processed)
		if listening then
			if input.UserInputType ~= Enum.UserInputType.Keyboard then return end
			if input.KeyCode == Enum.KeyCode.Escape then
				listening = false
				if ui.refreshKeybind then ui.refreshKeybind() end
				return
			end
			listening = false
			applyKeybind(input.KeyCode.Name)
			return
		end
		if processed then return end
		if keyCode and input.KeyCode == keyCode and ui.root then
			ui.root.Visible = not ui.root.Visible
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
end

local function boot()
	local previous = GENV.ScriptHub
	if type(previous) == "table" and type(previous.destroy) == "function" then
		pcall(previous.destroy)
	end

	load()
	if not PALETTES[state.settings.theme] then state.settings.theme = CONFIG.DefaultTheme end
	applyTheme(state.settings.theme)
	keyCode = keyCodeFor(state.settings.keybind)

	buildRoot()
	if ui.gate then
		setStatusBar("Locked")
	else
		afterUnlock()
	end

	api = {
		version = CONFIG.Version,
		show = function() if ui.root then ui.root.Visible = true end end,
		hide = function() if ui.root then ui.root.Visible = false end end,
		toggle = function() if ui.root then ui.root.Visible = not ui.root.Visible end end,
		destroy = function() destroyHub() end,
		run = function(id)
			local entry = catalogById(id)
			if entry then runEntry(entry) end
		end,
	}
	GENV.ScriptHub = api

	startInput()

	print(("[Slate] hub ready — %d scripts · %s toggles"):format(#CATALOG, formatKey(keyCode.Name)))
	if ui.gate then
		print("[Slate] locked — enter your key in the window")
	end
end

if not game:IsLoaded() then game.Loaded:Wait() end
boot()
