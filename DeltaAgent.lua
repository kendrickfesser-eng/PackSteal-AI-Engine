--[[
    DeltaAgent.lua — in-game Agent console (Delta) for the delta-agent relay

    Run in Delta:
      getgenv().DELTA_AGENT_URL = "https://delta-agent.<your-subdomain>.workers.dev"
      loadstring(game:HttpGet("https://raw.githubusercontent.com/kendrickfesser-eng/PackSteal-AI-Engine/main/DeltaAgent.lua"))()

    What it does
      - On-screen console: type a message, it goes to the agent (worker /game/say).
      - Polls <url>/game/poll?since=<seq> every ~2.5 s for replies and tasks.
      - Tasks from the agent (MCP tools): scan, look, test -> posted back to /game/result.

    Optional: getgenv().DELTA_AGENT_KEY — if the worker has AGENT_KEY set, the same
    value is sent as ?k=<key>.
    Toggle the window with RightControl / RightShift or the round "A" button.
]]

local G = (type(getgenv) == "function" and getgenv()) or _G
local BASE = tostring(G.DELTA_AGENT_URL or "")
local KEY = tostring(G.DELTA_AGENT_KEY or "")

local Players = game:GetService("Players")
local HttpService = game:GetService("HttpService")
local UserInputService = game:GetService("UserInputService")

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
	Size = UDim2.new(0, 332, 0, 262),
	Position = UDim2.new(0, 14, 0, 84),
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
	Size = UDim2.new(1, -48, 1, 0),
	Font = Enum.Font.GothamBold,
	TextSize = 14,
	TextColor3 = Color3.fromRGB(232, 234, 242),
	TextXAlignment = Enum.TextXAlignment.Left,
	Text = "Agent · starting",
}, titleBar)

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
	BackgroundColor3 = Color3.fromRGB(26, 28, 36),
	BorderSizePixel = 0,
	ScrollBarThickness = 4,
	CanvasSize = UDim2.new(0, 0, 0, 0),
	AutomaticCanvasSize = Enum.AutomaticSize.Y,
	ScrollingDirection = Enum.ScrollingDirection.Y,
}, panel)
make("UICorner", { CornerRadius = UDim.new(0, 8) }, log)
local layout = make("UIListLayout", {
	Padding = UDim.new(0, 4),
	SortOrder = Enum.SortOrder.LayoutOrder,
	HorizontalAlignment = Enum.HorizontalAlignment.Left,
}, log)
make("UIPadding", {
	PaddingLeft = UDim.new(0, 6),
	PaddingRight = UDim.new(0, 6),
	PaddingTop = UDim.new(0, 4),
	PaddingBottom = UDim.new(0, 4),
}, log)

local inputBox = make("TextBox", {
	Size = UDim2.new(1, -86, 0, 34),
	Position = UDim2.new(0, 6, 1, -42),
	BackgroundColor3 = Color3.fromRGB(32, 34, 44),
	BorderSizePixel = 0,
	ClearTextOnFocus = false,
	Font = Enum.Font.Gotham,
	PlaceholderColor3 = Color3.fromRGB(110, 116, 134),
	PlaceholderText = "Message the agent...",
	Text = "",
	TextColor3 = Color3.fromRGB(232, 234, 242),
	TextSize = 15,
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

local logNodes = {}
local logOrder = 0
local function addLog(prefix, text, color)
	local node = make("TextLabel", {
		BackgroundTransparency = 1,
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		Font = Enum.Font.Gotham,
		Text = prefix .. ": " .. tostring(text),
		TextColor3 = color or Color3.fromRGB(222, 224, 232),
		TextSize = 14,
		TextWrapped = true,
		TextXAlignment = Enum.TextXAlignment.Left,
	}, log)
	logOrder = logOrder + 1
	pcall(function() node.LayoutOrder = logOrder end)
	logNodes[#logNodes + 1] = node
	while #logNodes > 80 do
		local old = table.remove(logNodes, 1)
		pcall(function() old:Destroy() end)
	end
	task.defer(function()
		pcall(function() log.CanvasPosition = Vector2.new(0, math.max(0, layout.AbsoluteContentSize.Y)) end)
	end)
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

-- ------------------------------------------------------------------ sending text

local function sendText(text)
	text = trim(text)
	if text == "" then return end
	addLog("You", text, Color3.fromRGB(150, 200, 255))
	if BASE == "" then
		addLog("Agent", "(set getgenv().DELTA_AGENT_URL to your worker URL first)", Color3.fromRGB(255, 170, 110))
		return
	end
	local payload = jsonEncode({ text = text })
	if not payload or not httpPost(apiUrl("/game/say"), payload) then
		addLog("!", "send failed - check the worker URL and connection", Color3.fromRGB(255, 130, 130))
	end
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
	UserInputService.InputBegan:Connect(function(inputObject, processed)
		if processed then return end
		if inputObject.KeyCode == Enum.KeyCode.RightControl or inputObject.KeyCode == Enum.KeyCode.RightShift then
			setVisible(not panel.Visible)
		end
	end)
end)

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

local function finishTask(item, ok, output)
	if BASE == "" then return end
	local payload = jsonEncode({ id = item.id, ok = ok and true or false, output = tostring(output or "") })
	if payload then httpPost(apiUrl("/game/result"), payload) end
end

local function handleTask(item)
	local ok, a, b = pcall(function()
		if item.kind == "scan" then return doScan() end
		if item.kind == "look" then return doLook(item.what) end
		if item.kind == "test" then return doTest(item.code) end
		return fail("unknown task " .. tostring(item.kind))
	end)
	if not ok then
		finishTask(item, false, "handler error: " .. tostring(a))
		return
	end
	finishTask(item, a, b)
	addLog("·", tostring(item.kind) .. (a and " ok" or " failed"), Color3.fromRGB(160, 170, 190))
end

-- ------------------------------------------------------------------ poll loop

local cursor = tonumber(G.DELTA_AGENT_CURSOR) or 0

local function handleItem(item)
	if type(item) ~= "table" then return end
	if item.type == "chat" then
		addLog("Agent", tostring(item.text or ""), Color3.fromRGB(190, 230, 190))
	elseif item.type == "task" then
		task.spawn(function() handleTask(item) end)
	end
end

if BASE == "" then
	addLog("Agent", "Set getgenv().DELTA_AGENT_URL to your worker URL, then run this script again.", Color3.fromRGB(255, 170, 110))
else
	addLog("Agent", "Console ready. Type a message for the agent.", Color3.fromRGB(190, 230, 190))
end

task.spawn(function()
	while true do
		if BASE == "" then
			setTitle("Agent · set DELTA_AGENT_URL")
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
		end
		task.wait(2.5)
	end
end)
