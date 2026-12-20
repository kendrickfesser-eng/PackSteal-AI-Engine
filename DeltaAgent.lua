--[[
    DeltaAgent.lua — in-game Agent console (Delta) for the delta-agent relay

    Run in Delta:
      getgenv().DELTA_AGENT_URL = "https://packsteal-ai-engine.kendrickfesser.workers.dev"
      loadstring(game:HttpGet("https://raw.githubusercontent.com/kendrickfesser-eng/PackSteal-AI-Engine/main/DeltaAgent.lua"))()

    It works like a chat:
      - "Agent" (default): messages go to the FreeMilk chat through the worker.
      - Any other model in the picker (Claude, GPT, Gemini, DeepSeek, Qwen...,
        listed live from WaveSpeedAI): the worker asks that model through
        WaveSpeedAI (needs the worker var/secret WAVESPEED_API_KEY); replies
        stream into the bubble as they arrive.
      - Tap the model button in the title to switch models, or type a command:
          /model    open the model picker
          /new      start a new chat (clears history)
          /scan     scan the game (place, job, player, players, executor)
          /look     what is around you: raycast, nearby parts, GUI text, items
          /remotes  list RemoteEvents / RemoteFunctions in the game
          /test <lua code>  run Lua in the game and show the output

    Optional: getgenv().DELTA_AGENT_KEY — if the worker has AGENT_KEY set, the
    same value is sent as ?k=<key>. The chosen model is kept in
    getgenv().DELTA_AGENT_MODEL.
    Toggle the window with RightControl / RightShift or the round "A" button.
]]

local G = (type(getgenv) == "function" and getgenv()) or _G
local BASE = tostring(G.DELTA_AGENT_URL or "")
local KEY = tostring(G.DELTA_AGENT_KEY or "")

local Players = game:GetService("Players")
local HttpService = game:GetService("HttpService")
local UserInputService = game:GetService("UserInputService")

local FALLBACK_MODELS = {
	{ id = "agent", label = "Agent", note = "FreeMilk chat (this one)" },
	{ id = "anthropic/claude-opus-5.5", label = "claude-opus-5.5", note = "anthropic · 1M ctx · $4/M in · $20/M out" },
	{ id = "anthropic/claude-sonnet-5.5", label = "claude-sonnet-5.5", note = "anthropic · 1M ctx · $2/M in · $10/M out" },
	{ id = "anthropic/claude-haiku-5.5", label = "claude-haiku-5.5", note = "anthropic · 1M ctx · $0.10/M in · $0.50/M out" },
	{ id = "openai/gpt-5.6-sol", label = "gpt-5.6-sol", note = "openai · 1.1M ctx · $5/M in · $30/M out" },
	{ id = "google/gemini-3.1-pro-preview", label = "gemini-3.1-pro-preview", note = "google · 1M ctx · $2/M in · $12/M out" },
	{ id = "deepseek/deepseek-v4-flash", label = "deepseek-v4-flash", note = "deepseek · 1M ctx · $0.14/M in · $0.28/M out" },
	{ id = "qwen/qwen3.7-max", label = "qwen3.7-max", note = "qwen · 1M ctx · $1.5/M in · $4.4/M out" },
}

local models = FALLBACK_MODELS
local currentModel = tostring(G.DELTA_AGENT_MODEL or "agent")
local llmReady = true

-- ------------------------------------------------------------------ helpers

local function apiUrl(path)
	if KEY ~= "" then
		local sep = path:find("?", 1, true) and "&" or "?"
		return BASE .. path .. sep .. "k=" .. KEY
	end
	return BASE .. path
end

local function jsonEncode(value)
	local ok, out = pcall(function() return HttpService:JSONEncode(value) end)
	if ok and type(out) == "string" then return out end
	return nil
end

local function jsonDecode(text)
	local ok, out = pcall(function() return HttpService:JSONDecode(text) end)
	if ok and type(out) == "table" then return out end
	return nil
end

local function responseBody(res)
	if type(res) == "table" then
		local body = res.Body or res.body
		if type(body) == "string" then return body end
	elseif type(res) == "string" then
		return res
	end
	return nil
end

local function httpGet(url)
	if type(request) == "function" then
		local ok, res = pcall(request, { Url = url, Method = "GET" })
		local body = ok and responseBody(res)
		if body then return body end
	end
	if type(http_request) == "function" then
		local ok, res = pcall(http_request, { Url = url, Method = "GET" })
		local body = ok and responseBody(res)
		if body then return body end
	end
	if type(httpRequest) == "function" then
		local ok, res = pcall(httpRequest, { Url = url, Method = "GET" })
		local body = ok and responseBody(res)
		if body then return body end
	end
	if syn and syn.request then
		local ok, res = pcall(syn.request, { Url = url, Method = "GET" })
		local body = ok and responseBody(res)
		if body then return body end
	end
	if http and http.request then
		local ok, res = pcall(http.request, { Url = url, Method = "GET" })
		local body = ok and responseBody(res)
		if body then return body end
	end
	if game and game.HttpGet then
		local ok, body = pcall(function() return game:HttpGet(url, true) end)
		if ok and type(body) == "string" then return body end
	end
	return nil
end

local function httpPost(url, body)
	local headers = { ["Content-Type"] = "application/json" }
	if type(request) == "function" then
		local ok, res = pcall(request, { Url = url, Method = "POST", Body = body, Headers = headers })
		local out = ok and responseBody(res)
		if out then return out end
	end
	if type(http_request) == "function" then
		local ok, res = pcall(http_request, { Url = url, Method = "POST", Body = body, Headers = headers })
		local out = ok and responseBody(res)
		if out then return out end
	end
	if type(httpRequest) == "function" then
		local ok, res = pcall(httpRequest, { Url = url, Method = "POST", Body = body, Headers = headers })
		local out = ok and responseBody(res)
		if out then return out end
	end
	if syn and syn.request then
		local ok, res = pcall(syn.request, { Url = url, Method = "POST", Body = body, Headers = headers })
		local out = ok and responseBody(res)
		if out then return out end
	end
	if http and http.request then
		local ok, res = pcall(http.request, { Url = url, Method = "POST", Body = body, Headers = headers })
		local out = ok and responseBody(res)
		if out then return out end
	end
	if game and game.HttpPost then
		local ok, out = pcall(function() return game:HttpPost(url, body, "Application/Json", true) end)
		if ok and type(out) == "string" then return out end
	end
	return nil
end

local function trim(s)
	return (tostring(s or ""):gsub("^%s+", ""):gsub("%s+$", ""))
end

-- ------------------------------------------------------------------ tasks

local function fail(reason)
	return false, tostring(reason)
end

local function doScan()
	local out = {}
	out.placeId = tostring(game.PlaceId)
	out.gameId = tostring(game.GameId)
	out.jobId = tostring(game.JobId)
	local infoOk, info = pcall(function()
		return game:GetService("MarketplaceService"):GetProductInfo(game.PlaceId)
	end)
	if infoOk and type(info) == "table" then
		out.placeName = info.Name
		if type(info.Creator) == "table" then out.creator = info.Creator.Name end
	else
		out.placeName = "?"
	end
	local lp = Players.LocalPlayer
	if lp then
		out.player = lp.Name
		out.displayName = lp.DisplayName
		out.userId = tostring(lp.UserId)
		if lp.Team then out.team = lp.Team.Name end
		local character = lp.Character
		if character then
			out.character = character.Name
			local humanoid = character:FindFirstChildOfClass("Humanoid")
			if humanoid then
				out.health = math.floor(humanoid.Health + 0.5)
				out.maxHealth = math.floor(humanoid.MaxHealth + 0.5)
			end
		end
	end
	local names = {}
	for _, player in ipairs(Players:GetPlayers()) do names[#names + 1] = player.Name end
	out.players = names
	out.playerCount = #names
	if type(identifyexecutor) == "function" then
		local ok, name = pcall(identifyexecutor)
		out.executor = ok and tostring(name) or "?"
	end
	out.time = os.date("%Y-%m-%d %H:%M:%S")
	local encoded = jsonEncode(out)
	if not encoded then return fail("could not encode the scan") end
	return true, encoded
end

local function nearbyParts(origin, radius, skip)
	local found = {}
	local queue = {}
	for _, child in ipairs(workspace:GetChildren()) do
		if child ~= skip then queue[#queue + 1] = child end
	end
	local visited = 0
	while #queue > 0 and visited < 8000 do
		local node = table.remove(queue, 1)
		visited = visited + 1
		if visited % 300 == 0 then task.wait() end
		local ok, isPart = pcall(function() return node:IsA("BasePart") end)
		if ok and isPart then
			local posOk, pos = pcall(function() return node.Position end)
			if posOk and pos then
				local dist = (pos - origin).Magnitude
				if dist <= radius then
					found[#found + 1] = {
						d = dist,
						text = node.Name .. " [" .. node.ClassName .. "] " .. string.format("%.0f", dist) .. " studs",
					}
				end
			end
		end
		local childrenOk, children = pcall(function() return node:GetChildren() end)
		if childrenOk and children then
			for i = 1, #children do queue[#queue + 1] = children[i] end
		end
	end
	table.sort(found, function(a, b) return a.d < b.d end)
	return found
end

local function doLook(what)
	local out = {}
	out.focus = tostring(what or "all")
	local lp = Players.LocalPlayer
	local character = lp and lp.Character
	local root = character and (character:FindFirstChild("HumanoidRootPart") or character:FindFirstChildWhichIsA("BasePart"))
	if root then
		local pos = root.Position
		out.position = string.format("%.1f, %.1f, %.1f", pos.X, pos.Y, pos.Z)

		local rayOk, rayHit = pcall(function()
			local params = RaycastParams.new()
			params.FilterType = Enum.RaycastFilterType.Exclude
			params.FilterDescendantsInstances = { character }
			return workspace:Raycast(pos, root.CFrame.LookVector * 120, params)
		end)
		if rayOk and rayHit and rayHit.Instance then
			out.lookingAt = rayHit.Instance.Name .. " [" .. rayHit.Instance.ClassName .. "]"
			out.lookDistance = string.format("%.1f studs", (rayHit.Position - pos).Magnitude)
		else
			out.lookingAt = "nothing within 120 studs"
		end

		local near = nearbyParts(pos, 45, character)
		local nearText = {}
		for i = 1, math.min(#near, 15) do nearText[i] = near[i].text end
		out.nearby = nearText
		out.nearbyCount = #near
	end

	local guiText = {}
	local playerGui = lp and lp:FindFirstChild("PlayerGui")
	if playerGui then
		for _, node in ipairs(playerGui:GetDescendants()) do
			if #guiText >= 20 then break end
			pcall(function()
				if (node:IsA("TextLabel") or node:IsA("TextButton")) and node.Visible ~= false then
					local text = node.Text
					if type(text) == "string" and #trim(text) > 0 and not node:IsDescendantOf(gui) then
						guiText[#guiText + 1] = trim(text):gsub("%s+", " "):sub(1, 80)
					end
				end
			end)
		end
	end
	out.guiText = guiText

	local tools = {}
	local backpack = lp and lp:FindFirstChildOfClass("Backpack")
	if backpack then
		for _, tool in ipairs(backpack:GetChildren()) do
			if tool:IsA("Tool") then tools[#tools + 1] = tool.Name end
		end
	end
	if character then
		for _, tool in ipairs(character:GetChildren()) do
			if tool:IsA("Tool") then tools[#tools + 1] = tool.Name end
		end
	end
	out.inventory = tools

	local nearPlayers = {}
	if lp and root then
		for _, player in ipairs(Players:GetPlayers()) do
			if player ~= lp and player.Character then
				local other = player.Character:FindFirstChild("HumanoidRootPart")
				if other then
					local dist = (other.Position - root.Position).Magnitude
					if dist <= 150 then
						nearPlayers[#nearPlayers + 1] = player.Name .. " (" .. string.format("%.0f", dist) .. " studs)"
					end
				end
			end
		end
	end
	out.playersNear = nearPlayers

	local camera = workspace.CurrentCamera
	if camera then
		local cpos = camera.CFrame.Position
		out.camera = string.format("%.0f, %.0f, %.0f", cpos.X, cpos.Y, cpos.Z)
	end

	local encoded = jsonEncode(out)
	if not encoded then return fail("could not encode the look") end
	return true, encoded
end

local function doRemotes()
	local found = {}
	local roots = {}
	local ok, rs = pcall(function() return game:GetService("ReplicatedStorage") end)
	if ok and rs then roots[#roots + 1] = rs end
	roots[#roots + 1] = workspace
	roots[#roots + 1] = game
	local count = 0
	for _, root in ipairs(roots) do
		local ok2, desc = pcall(function() return root:GetDescendants() end)
		if ok2 and desc then
			for _, d in ipairs(desc) do
				count = count + 1
				if count % 400 == 0 then task.wait() end
				local okType, kind = pcall(function()
					if d:IsA("RemoteEvent") then return "RemoteEvent" end
					if d:IsA("RemoteFunction") then return "RemoteFunction" end
					if d:IsA("UnreliableRemoteEvent") then return "UnreliableRemoteEvent" end
					if d:IsA("BindableEvent") then return "BindableEvent" end
					if d:IsA("BindableFunction") then return "BindableFunction" end
					return nil
				end)
				if okType and kind then
					local okName, full = pcall(function() return d:GetFullName() end)
					found[#found + 1] = (okName and full or d.Name) .. " [" .. kind .. "]"
				end
			end
		end
	end
	table.sort(found, function(a, b) return a < b end)
	if #found == 0 then return true, "no RemoteEvents / RemoteFunctions found" end
	local lines = {}
	for i = 1, math.min(#found, 40) do lines[i] = found[i] end
	local text = #found .. " remotes:\n" .. table.concat(lines, "\n")
	if #found > 40 then text = text .. "\n… " .. (#found - 40) .. " more" end
	return true, text
end

local function doTest(code)
	if type(code) ~= "string" or code == "" then return fail("no code") end
	local fn, compileError = loadstring(code, "DeltaAgentTest")
	if not fn then return fail("compile error: " .. tostring(compileError)) end

	local captured = {}
	local function capture(...)
		local parts = {}
		for i = 1, select("#", ...) do
			parts[#parts + 1] = tostring(select(i, ...))
		end
		captured[#captured + 1] = table.concat(parts, " ")
	end

	local oldPrint = print
	local swapped = pcall(function() print = capture end)
	local ok, result = pcall(fn)
	if swapped then pcall(function() print = oldPrint end) end

	local output = table.concat(captured, "\n")
	if not ok then
		local text = "error: " .. tostring(result)
		if output ~= "" then text = output .. "\n" .. text end
		return false, text
	end
	if result ~= nil then
		output = (output ~= "" and (output .. "\n") or "") .. "return: " .. tostring(result)
	end
	if output == "" then output = "(no output)" end
	return true, output
end

local function handleTask(item)
	local ok, a, b = pcall(function()
		if item.kind == "scan" then return doScan() end
		if item.kind == "look" then return doLook(item.what) end
		if item.kind == "test" then return doTest(item.code) end
		return fail("unknown task " .. tostring(item.kind))
	end)
	local taskOk, output
	if ok then
		taskOk, output = a, b
	else
		taskOk, output = false, "handler error: " .. tostring(a)
	end

	if BASE == "" then return end
	local payload = jsonEncode({
		id = item.id,
		ok = taskOk and true or false,
		output = tostring(output or ""):sub(1, 20000),
	})
	if payload then httpPost(apiUrl("/game/result"), payload) end
end

-- ------------------------------------------------------------------ console UI

local gui = Instance.new("ScreenGui")
gui.Name = "DeltaAgent"
gui.ResetOnSpawn = false
gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
gui.DisplayOrder = 2147483000
pcall(function() gui.IgnoreGuiInset = true end)

local function parentGui()
	local target = nil
	if type(gethui) == "function" then
		local ok, hui = pcall(gethui)
		if ok and hui then target = hui end
	end
	if not target then
		local ok, core = pcall(function() return game:GetService("CoreGui") end)
		if ok and core then target = core end
	end
	if target then
		local ok = pcall(function() gui.Parent = target end)
		if ok and gui.Parent == target then return end
	end
	pcall(function() gui.Parent = Players.LocalPlayer:WaitForChild("PlayerGui") end)
end
parentGui()

local function make(class, props, parent)
	local inst = Instance.new(class)
	for k, v in pairs(props) do
		pcall(function() inst[k] = v end)
	end
	if parent then inst.Parent = parent end
	return inst
end

local panel = make("Frame", {
	Name = "Panel",
	Size = UDim2.new(0, 332, 0, 300),
	Position = UDim2.new(0, 14, 0, 70),
	BackgroundColor3 = Color3.fromRGB(18, 19, 24),
	BackgroundTransparency = 0.04,
	BorderSizePixel = 0,
	Active = true,
	Draggable = true,
	Visible = true,
}, gui)
make("UICorner", { CornerRadius = UDim.new(0, 12) }, panel)

local titleBar = make("Frame", {
	Name = "Title",
	Size = UDim2.new(1, 0, 0, 32),
	BackgroundColor3 = Color3.fromRGB(28, 30, 40),
	BorderSizePixel = 0,
}, panel)
make("UICorner", { CornerRadius = UDim.new(0, 12) }, titleBar)

local titleLabel = make("TextLabel", {
	BackgroundTransparency = 1,
	Position = UDim2.new(0, 10, 0, 0),
	Size = UDim2.new(1, -162, 1, 0),
	Font = Enum.Font.GothamBold,
	TextSize = 13,
	TextColor3 = Color3.fromRGB(232, 234, 242),
	TextXAlignment = Enum.TextXAlignment.Left,
	Text = "Agent · starting",
}, titleBar)

local modelBtn = make("TextButton", {
	Size = UDim2.new(0, 118, 0, 24),
	Position = UDim2.new(1, -154, 0, 4),
	BackgroundColor3 = Color3.fromRGB(48, 52, 68),
	BorderSizePixel = 0,
	Font = Enum.Font.GothamBold,
	TextSize = 12,
	TextColor3 = Color3.fromRGB(232, 234, 242),
	Text = "Agent  ▼",
}, titleBar)
make("UICorner", { CornerRadius = UDim.new(0, 6) }, modelBtn)

local hideBtn = make("TextButton", {
	Size = UDim2.new(0, 30, 0, 24),
	Position = UDim2.new(1, -34, 0, 4),
	BackgroundColor3 = Color3.fromRGB(48, 52, 68),
	BorderSizePixel = 0,
	Font = Enum.Font.GothamBold,
	TextSize = 16,
	TextColor3 = Color3.fromRGB(232, 234, 242),
	Text = "-",
}, titleBar)
make("UICorner", { CornerRadius = UDim.new(0, 6) }, hideBtn)

local log = make("ScrollingFrame", {
	Size = UDim2.new(1, -12, 1, -84),
	Position = UDim2.new(0, 6, 0, 36),
	BackgroundColor3 = Color3.fromRGB(24, 26, 34),
	BorderSizePixel = 0,
	ScrollBarThickness = 4,
	CanvasSize = UDim2.new(0, 0, 0, 0),
	AutomaticCanvasSize = Enum.AutomaticSize.Y,
	ScrollingDirection = Enum.ScrollingDirection.Y,
}, panel)
make("UICorner", { CornerRadius = UDim.new(0, 8) }, log)
local layout = make("UIListLayout", {
	Padding = UDim.new(0, 5),
	SortOrder = Enum.SortOrder.LayoutOrder,
	HorizontalAlignment = Enum.HorizontalAlignment.Left,
}, log)
make("UIPadding", {
	PaddingLeft = UDim.new(0, 5),
	PaddingRight = UDim.new(0, 5),
	PaddingTop = UDim.new(0, 5),
	PaddingBottom = UDim.new(0, 5),
}, log)

local picker = make("Frame", {
	Size = UDim2.new(1, -12, 1, -88),
	Position = UDim2.new(0, 6, 0, 36),
	BackgroundColor3 = Color3.fromRGB(20, 22, 30),
	BorderSizePixel = 0,
	Visible = false,
	ZIndex = 5,
	ClipsDescendants = true,
}, panel)
make("UICorner", { CornerRadius = UDim.new(0, 8) }, picker)

local pickerFilter = make("TextBox", {
	Size = UDim2.new(1, -12, 0, 30),
	Position = UDim2.new(0, 6, 0, 6),
	BackgroundColor3 = Color3.fromRGB(30, 33, 44),
	BorderSizePixel = 0,
	ClearTextOnFocus = false,
	Font = Enum.Font.Gotham,
	PlaceholderColor3 = Color3.fromRGB(110, 116, 134),
	PlaceholderText = "Filter models...",
	Text = "",
	TextColor3 = Color3.fromRGB(232, 234, 242),
	TextSize = 14,
	TextXAlignment = Enum.TextXAlignment.Left,
}, picker)
make("UICorner", { CornerRadius = UDim.new(0, 8) }, pickerFilter)
make("UIPadding", { PaddingLeft = UDim.new(0, 8), PaddingRight = UDim.new(0, 8) }, pickerFilter)

local pickerList = make("ScrollingFrame", {
	Size = UDim2.new(1, -12, 1, -48),
	Position = UDim2.new(0, 6, 0, 42),
	BackgroundTransparency = 1,
	BorderSizePixel = 0,
	ScrollBarThickness = 4,
	CanvasSize = UDim2.new(0, 0, 0, 0),
	AutomaticCanvasSize = Enum.AutomaticSize.Y,
	ScrollingDirection = Enum.ScrollingDirection.Y,
}, picker)
local pickerLayout = make("UIListLayout", {
	Padding = UDim.new(0, 4),
	SortOrder = Enum.SortOrder.LayoutOrder,
}, pickerList)
make("UIPadding", {
	PaddingLeft = UDim.new(0, 2),
	PaddingRight = UDim.new(0, 2),
	PaddingTop = UDim.new(0, 2),
	PaddingBottom = UDim.new(0, 2),
}, pickerList)

local inputBox = make("TextBox", {
	Size = UDim2.new(1, -86, 0, 34),
	Position = UDim2.new(0, 6, 1, -42),
	BackgroundColor3 = Color3.fromRGB(32, 34, 44),
	BorderSizePixel = 0,
	ClearTextOnFocus = false,
	Font = Enum.Font.Gotham,
	PlaceholderColor3 = Color3.fromRGB(110, 116, 134),
	PlaceholderText = "Message, or /model /new /scan /look /remotes /test",
	Text = "",
	TextColor3 = Color3.fromRGB(232, 234, 242),
	TextSize = 14,
	TextXAlignment = Enum.TextXAlignment.Left,
	TextWrapped = false,
}, panel)
make("UICorner", { CornerRadius = UDim.new(0, 8) }, inputBox)
make("UIPadding", { PaddingLeft = UDim.new(0, 8), PaddingRight = UDim.new(0, 8) }, inputBox)

local sendBtn = make("TextButton", {
	Size = UDim2.new(0, 70, 0, 34),
	Position = UDim2.new(1, -76, 1, -42),
	BackgroundColor3 = Color3.fromRGB(86, 110, 255),
	BorderSizePixel = 0,
	Font = Enum.Font.GothamBold,
	Text = "Send",
	TextColor3 = Color3.fromRGB(255, 255, 255),
	TextSize = 15,
}, panel)
make("UICorner", { CornerRadius = UDim.new(0, 8) }, sendBtn)

local toggleBtn = make("TextButton", {
	Size = UDim2.new(0, 42, 0, 42),
	Position = UDim2.new(0, 14, 0, 30),
	BackgroundColor3 = Color3.fromRGB(86, 110, 255),
	BorderSizePixel = 0,
	Font = Enum.Font.GothamBold,
	Text = "A",
	TextColor3 = Color3.fromRGB(255, 255, 255),
	TextSize = 18,
	Visible = false,
}, gui)
make("UICorner", { CornerRadius = UDim.new(1, 0) }, toggleBtn)

-- ------------------------------------------------------------------ chat log

local logNodes = {}
local logOrder = 0

local function scrollToBottom()
	task.defer(function()
		pcall(function() log.CanvasPosition = Vector2.new(0, math.max(0, layout.AbsoluteContentSize.Y)) end)
	end)
end

local function pushNode(node)
	logNodes[#logNodes + 1] = node
	while #logNodes > 80 do
		local old = table.remove(logNodes, 1)
		pcall(function() old:Destroy() end)
	end
end

local function addSystemLine(text, color)
	local label = make("TextLabel", {
		BackgroundTransparency = 1,
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		Font = Enum.Font.Gotham,
		LayoutOrder = logOrder,
		Text = tostring(text or ""),
		TextColor3 = color or Color3.fromRGB(140, 148, 166),
		TextSize = 12,
		TextWrapped = true,
		TextXAlignment = Enum.TextXAlignment.Center,
	}, log)
	logOrder = logOrder + 1
	pushNode(label)
	scrollToBottom()
	return label
end

local function addBubble(prefix, text, color, alignRight)
	local row = make("Frame", {
		BackgroundTransparency = 1,
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		LayoutOrder = logOrder,
	}, log)
	logOrder = logOrder + 1
	local label = make("TextLabel", {
		BackgroundColor3 = color,
		BackgroundTransparency = 0.1,
		AutomaticSize = Enum.AutomaticSize.Y,
		BorderSizePixel = 0,
		Font = Enum.Font.Gotham,
		Position = alignRight and UDim2.new(0, 24, 0, 0) or UDim2.new(0, 2, 0, 0),
		Size = UDim2.new(1, -26, 0, 0),
		Text = tostring(prefix or "") .. tostring(text or ""),
		TextColor3 = Color3.fromRGB(234, 236, 244),
		TextSize = 14,
		TextWrapped = true,
		TextXAlignment = alignRight and Enum.TextXAlignment.Right or Enum.TextXAlignment.Left,
	}, row)
	make("UICorner", { CornerRadius = UDim.new(0, 10) }, label)
	pushNode(row)
	scrollToBottom()
	return label
end

local function addUserBubble(text)
	return addBubble("You: ", text, Color3.fromRGB(52, 84, 190), true)
end

local function addAgentBubble(text, label2)
	return addBubble((label2 or "Agent") .. ": ", text, Color3.fromRGB(34, 37, 48), false)
end

local streamBubbles = {}
local streamingCount = 0

local function streamBegin(id, label2)
	local name = label2 or "Agent"
	local row = make("Frame", {
		BackgroundTransparency = 1,
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		LayoutOrder = logOrder,
	}, log)
	logOrder = logOrder + 1
	local label = make("TextLabel", {
		BackgroundColor3 = Color3.fromRGB(34, 37, 48),
		BackgroundTransparency = 0.1,
		AutomaticSize = Enum.AutomaticSize.Y,
		BorderSizePixel = 0,
		Font = Enum.Font.Gotham,
		Position = UDim2.new(0, 2, 0, 0),
		Size = UDim2.new(1, -26, 0, 0),
		Text = name .. ": ",
		TextColor3 = Color3.fromRGB(234, 236, 244),
		TextSize = 14,
		TextWrapped = true,
		TextXAlignment = Enum.TextXAlignment.Left,
	}, row)
	make("UICorner", { CornerRadius = UDim.new(0, 10) }, label)
	pushNode(row)
	streamBubbles[id] = { label = label, prefix = name .. ": ", text = "" }
	streamingCount = streamingCount + 1
	scrollToBottom()
end

local function streamAppend(id, text)
	local entry = streamBubbles[id]
	if not entry then
		streamBegin(id, "Agent")
		entry = streamBubbles[id]
	end
	entry.text = entry.text .. tostring(text or "")
	pcall(function() entry.label.Text = entry.prefix .. entry.text end)
	scrollToBottom()
end

local function streamEnd(id, note)
	local entry = streamBubbles[id]
	if entry then
		if note and note ~= "" then
			entry.text = entry.text .. (entry.text ~= "" and "\n" or "") .. "(" .. tostring(note) .. ")"
			pcall(function() entry.label.Text = entry.prefix .. entry.text end)
		end
		streamBubbles[id] = nil
		streamingCount = math.max(0, streamingCount - 1)
		scrollToBottom()
	elseif note and note ~= "" then
		addSystemLine("(" .. tostring(note) .. ")")
	end
end

local shownTitle = ""
local function setTitle(text)
	if text ~= shownTitle then
		shownTitle = text
		pcall(function() titleLabel.Text = text end)
	end
end

local function setVisible(visible)
	pcall(function() panel.Visible = visible end)
	pcall(function() toggleBtn.Visible = not visible end)
end

-- ------------------------------------------------------------------ models

local function currentInfo()
	for _, m in ipairs(models) do
		if m.id == currentModel then return m end
	end
	return { id = currentModel, label = "Agent", note = "" }
end

local function refreshModelButton()
	local info = currentInfo()
	local label = tostring(info.label or "Agent")
	if #label > 16 then label = label:sub(1, 15) .. "…" end
	pcall(function() modelBtn.Text = label .. "  ▼" end)
end

local setModel, openPicker, closePicker, startNewChat

function closePicker()
	pcall(function() picker.Visible = false end)
end

function setModel(id)
	currentModel = id
	G.DELTA_AGENT_MODEL = id
	local info = currentInfo()
	refreshModelButton()
	closePicker()
	addSystemLine("Model: " .. info.label .. (info.note ~= "" and (" - " .. info.note) or ""))
	if info.id ~= "agent" and not llmReady then
		addSystemLine("needs WAVESPEED_API_KEY on the worker secret; replies will say so until it is added")
	end
end

local pickerButtons = {}

local function refreshPickerFilter()
	local needle = trim(pickerFilter.Text):lower()
	for _, entry in ipairs(pickerButtons) do
		local match = needle == "" or entry.text:lower():find(needle, 1, true) ~= nil
		pcall(function() entry.button.Visible = match end)
	end
	pcall(function() pickerList.CanvasPosition = Vector2.new(0, 0) end)
end

local function rebuildPicker()
	pickerButtons = {}
	for _, child in ipairs(pickerList:GetChildren()) do
		if child ~= pickerLayout then pcall(function() child:Destroy() end) end
	end
	local order = 0
	for _, m in ipairs(models) do
		order = order + 1
		local info = m
		local isCurrent = m.id == currentModel
		local text = "  " .. tostring(m.label) .. "   -   " .. tostring(m.note or "") .. (isCurrent and "  ✓" or "")
		local btn = make("TextButton", {
			BackgroundColor3 = isCurrent and Color3.fromRGB(60, 84, 190) or Color3.fromRGB(30, 33, 44),
			BorderSizePixel = 0,
			Font = Enum.Font.Gotham,
			LayoutOrder = order,
			Size = UDim2.new(1, 0, 0, 34),
			Text = text,
			TextColor3 = Color3.fromRGB(230, 233, 240),
			TextSize = 14,
			TextXAlignment = Enum.TextXAlignment.Left,
		}, pickerList)
		make("UICorner", { CornerRadius = UDim.new(0, 8) }, btn)
		pcall(function()
			btn.MouseButton1Click:Connect(function() setModel(info.id) end)
		end)
		pickerButtons[#pickerButtons + 1] = { button = btn, text = tostring(m.id) .. " " .. text }
	end
	order = order + 1
	local newBtn = make("TextButton", {
		BackgroundColor3 = Color3.fromRGB(44, 48, 62),
		BorderSizePixel = 0,
		Font = Enum.Font.GothamBold,
		LayoutOrder = order,
		Size = UDim2.new(1, 0, 0, 34),
		Text = "  + New chat",
		TextColor3 = Color3.fromRGB(160, 220, 255),
		TextSize = 14,
		TextXAlignment = Enum.TextXAlignment.Left,
	}, pickerList)
	make("UICorner", { CornerRadius = UDim.new(0, 8) }, newBtn)
	pcall(function()
		newBtn.MouseButton1Click:Connect(function() startNewChat() end)
	end)
	pickerButtons[#pickerButtons + 1] = { button = newBtn, text = "new chat" }
	refreshPickerFilter()
end

function openPicker()
	pcall(function() pickerFilter.Text = "" end)
	rebuildPicker()
	pcall(function() picker.Visible = true end)
end

function startNewChat()
	local info = currentInfo()
	if info.id ~= "agent" and BASE ~= "" then
		local payload = jsonEncode({ model = info.id })
		if payload then httpPost(apiUrl("/game/llm/reset"), payload) end
	end
	streamBubbles = {}
	streamingCount = 0
	for _, node in ipairs(logNodes) do pcall(function() node:Destroy() end) end
	logNodes = {}
	closePicker()
	addSystemLine("New chat (" .. info.label .. ")")
	scrollToBottom()
end

refreshModelButton()

-- ------------------------------------------------------------------ sending

local function sendTextRaw(text)
	text = trim(text)
	if text == "" then return end
	addUserBubble(text)
	if BASE == "" then
		addSystemLine("set getgenv().DELTA_AGENT_URL to your worker URL first")
		return
	end
	local info = currentInfo()
	local payload
	if info.id == "agent" then
		payload = jsonEncode({ text = text })
		if not payload or not httpPost(apiUrl("/game/say"), payload) then
			addSystemLine("send failed - check the worker URL and connection")
		end
	else
		payload = jsonEncode({ model = info.id, text = text })
		if not payload or not httpPost(apiUrl("/game/llm"), payload) then
			addSystemLine("send failed - check the worker URL and connection")
		end
	end
end

local function sendText(text)
	text = trim(text)
	if text == "" then return end
	local lower = text:lower()

	if lower == "/model" then
		openPicker()
		return
	end
	if lower == "/new" then
		startNewChat()
		return
	end
	if lower == "/scan" or lower == "/look" or lower == "/remotes" then
		addUserBubble(text)
		local kind = lower:sub(2)
		task.spawn(function()
			local ok, out
			if kind == "scan" then
				ok, out = doScan()
			elseif kind == "look" then
				ok, out = doLook("all")
			else
				ok, out = doRemotes()
			end
			addSystemLine(kind .. ": " .. (ok and tostring(out) or ("failed: " .. tostring(out))))
		end)
		return
	end
	if lower == "/test" or lower:sub(1, 6) == "/test " then
		local code = trim(text:sub(6))
		addUserBubble(text)
		if code == "" then
			addSystemLine("usage: /test <lua code>")
			return
		end
		task.spawn(function()
			local ok, output = doTest(code)
			addSystemLine("test " .. (ok and "ok: " or "failed: ") .. tostring(output))
		end)
		return
	end

	sendTextRaw(text)
end

pcall(function()
	sendBtn.MouseButton1Click:Connect(function()
		local text = inputBox.Text
		inputBox.Text = ""
		sendText(text)
	end)
	inputBox.FocusLost:Connect(function(enterPressed)
		if enterPressed then
			local text = inputBox.Text
			inputBox.Text = ""
			sendText(text)
		end
	end)
	hideBtn.MouseButton1Click:Connect(function() setVisible(false) end)
	toggleBtn.MouseButton1Click:Connect(function() setVisible(true) end)
	modelBtn.MouseButton1Click:Connect(function()
		if picker.Visible then closePicker() else openPicker() end
	end)
	pcall(function()
		pickerFilter:GetPropertyChangedSignal("Text"):Connect(refreshPickerFilter)
	end)
	UserInputService.InputBegan:Connect(function(inputObject, processed)
		if processed then return end
		if inputObject.KeyCode == Enum.KeyCode.RightControl or inputObject.KeyCode == Enum.KeyCode.RightShift then
			setVisible(not panel.Visible)
		end
	end)
end)

-- ------------------------------------------------------------------ poll loop

local cursor = tonumber(G.DELTA_AGENT_CURSOR) or 0

local function handleItem(item)
	if type(item) ~= "table" then return end
	if item.type == "chat" then
		addAgentBubble(tostring(item.text or ""))
	elseif item.type == "chat_start" then
		streamBegin(tostring(item.id or ""), tostring(item.label or "Agent"))
	elseif item.type == "chat_delta" then
		streamAppend(tostring(item.id or ""), tostring(item.text or ""))
	elseif item.type == "chat_end" then
		streamEnd(tostring(item.id or ""), tostring(item.note or ""))
	elseif item.type == "task" then
		task.spawn(function() handleTask(item) end)
	end
end

if BASE == "" then
	addSystemLine("set getgenv().DELTA_AGENT_URL to your worker URL, then run this script again", Color3.fromRGB(255, 170, 110))
else
	addSystemLine("Console ready. Type to chat, or /model to switch models.", Color3.fromRGB(150, 220, 170))
end

task.spawn(function()
	if BASE ~= "" then
		local body = httpGet(apiUrl("/game/config"))
		local data = body and jsonDecode(body)
		if data then
			if type(data.models) == "table" and #data.models > 0 then models = data.models end
			llmReady = data.llm ~= false
			local known = false
			for _, m in ipairs(models) do
				if m.id == currentModel then known = true end
			end
			if not known then
				currentModel = "agent"
				G.DELTA_AGENT_MODEL = "agent"
			end
			refreshModelButton()
			if not llmReady then
				addSystemLine("direct models need WAVESPEED_API_KEY on the worker (Agent mode still works)")
			end
		end
	end
end)

task.spawn(function()
	while true do
		if BASE == "" then
			setTitle("Agent · set DELTA_AGENT_URL")
			task.wait(2.5)
		else
			local body = httpGet(apiUrl("/game/poll?since=" .. tostring(cursor)))
			if body then
				local data = jsonDecode(body)
				if data then
					if type(data.seq) == "number" then
						cursor = data.seq
						G.DELTA_AGENT_CURSOR = cursor
					end
					setTitle("Agent · online")
					if type(data.items) == "table" then
						for _, item in ipairs(data.items) do handleItem(item) end
					end
				end
			else
				setTitle("Agent · offline - retrying")
			end
			task.wait(streamingCount > 0 and 0.5 or 2.5)
		end
	end
end)
