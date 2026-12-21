--[[
	TFS HUB — automation + remote / UI / data tools (Roblox executor script)
	=====================================================================
	One file, built from the VPZ BYPASS scan of the TFS game:
	  • ReplicatedStorage.TFS.Remotes — Trade, TradeEvent, Shop, Purchase,
	    Gift, ThrowGift, CommunityGift, Admin, Cook, CookEvent, CookMove
	    (unreliable), CarryPlace, Climb, Debug, Feedback, GetData …
	  • PlayerGui.TFSHud / TFSOverlay — Shop, Store, Index, Goals, Strength,
	    Zoo, Toss, Auto, Trade, Options, Stats, Hotbar, claims, banners

	Run:
	  loadstring(game:HttpGet("https://raw.githubusercontent.com/kendrickfesser-eng/PackSteal-AI-Engine/main/TFSHub.lua"))()

	Tabs:
	  AUTO    — toggles: auto pick (pick / huge / large / big prompts),
	            auto claim (claim buttons), auto trade (accept buttons),
	            auto cook (Cook / CookEvent), CookMove spam (unreliable),
	            auto HUD buttons, auto tools. Each has an interval (− / +).
	  REMOTES — every TFS remote with class tag, spam / fire-only / hot
	            badges. Tap to fire or invoke with Lua arguments; ×10 for
	            a fast burst; args survive a rejoin.
	  UI      — every local TextButton / ImageButton, searchable. Tap to
	            press it (firesignal → getconnections), hold to mark it
	            AUTO so the HUD auto toggles press it.
	  DATA    — live ping, streaming, camera, day cycle, hook probe,
	            fire-only count, leaderstats, player attributes, values,
	            plus GET DATA (invokes the GetData remote).

	Mobile: the window scales to the viewport, touch-drag on the top bar,
	34px buttons, a TFS bubble brings the window back after minimize.
	RightControl toggles the window.

	Console: _G.TFS.show() / hide() / toggle() / rescan() / report() / destroy()
]]

-- ============================================================
-- 1. LOOK — one dark terminal palette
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

local BASE_W = 420
local BASE_H = 440
local TOP_H = 40
local FOOT = 8
local LOG_H = 24
local HEAD_H = 28
local CARD_W = 400
local ARGS_FILE = "tfs_hub_args.txt"
local GENV_KEY = "TFS"

-- Embedded mode: VPZ HUB (ScriptHub.lua) hosts this hub as its TFS tab.
-- It hands over getgenv().TFS_HOST = { slot = <frame>, root = <vpz window>, mounted = fn }.
-- Then this file mounts inside that slot (420x399 under the scanner's top bar)
-- with a sub-tab row (AUTO · REMOTES · UI · DATA · LOAD) instead of opening a
-- second window. Standalone it stays its own 420x440 window.
local HOST = nil
do
	local env = nil
	if type(getgenv) == "function" then
		local ok, got = pcall(getgenv)
		if ok and type(got) == "table" then env = got end
	end
	if env == nil then env = _G end
	if type(env.TFS_HOST) == "table" then HOST = env.TFS_HOST end
end
local EMBED = HOST ~= nil

local BODY_Y = EMBED and 33 or (TOP_H + 6)             -- 33 embedded · 46 standalone
local LOG_Y = EMBED and 367 or (BASE_H - FOOT - LOG_H) -- 367 embedded · 408 standalone
local BODY_H = LOG_Y - BODY_Y - 4                      -- 330 embedded · 358 standalone
local LIST_Y = BODY_Y + HEAD_H
local LIST_H = BODY_H - HEAD_H                         -- 302 embedded · 330 standalone
local SHEET_Y = EMBED and 0 or (TOP_H + 1)
local SHEET_H_OFF = EMBED and 0 or -(TOP_H + 1)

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

local function fmtInterval(v)
	local s = string.format("%.2f", tonumber(v) or 0)
	s = s:gsub("0+$", ""):gsub("%.$", "")
	if s == "" then s = "0" end
	return s .. "s"
end

local function fullPath(inst)
	local ok, name = pcall(function() return inst:GetFullName() end)
	if ok and type(name) == "string" and #name > 0 then return name end
	local okN, plain = pcall(function() return tostring(inst.Name) end)
	if okN and type(plain) == "string" then return plain end
	return "?"
end

local function matchesAny(text, words)
	for _, w in ipairs(words) do
		if text:find(w, 1, true) then return w end
	end
	return nil
end

-- ============================================================
-- 3. GAME DATA — remotes, buttons, prompts, players
-- ============================================================
local REMOTE_TAG = {
	RemoteEvent = "REMOTE",
	RemoteFunction = "FUNC",
	UnreliableRemoteEvent = "SPAM",
}

local HOT_WORDS = {
	"admin", "trade", "shop", "purchase", "gift", "cook", "claim", "reward",
	"data", "daily", "boost", "carry", "climb", "feedback", "debug",
}

local PICK_WORDS = { "pick", "huge", "colossal", "large", "big", "free", "open", "grab" }
local CLAIM_WORDS = { "claim", "collect" }
local ACCEPT_WORDS = { "accept", "confirm", "agree", "yes", "ready" }
local VALUE_WORDS = {
	"cash", "coin", "coins", "money", "gem", "gems", "win", "wins", "level",
	"token", "tokens", "streak", "rebirth",
}

local function listenersFor(inst, class)
	local fn = getFn("getconnections")
	if not fn then return nil end
	local count = nil
	pcall(function()
		local signal = nil
		if class == "RemoteEvent" or class == "UnreliableRemoteEvent" then
			signal = inst.OnClientEvent
		elseif class == "RemoteFunction" then
			signal = inst.OnClientInvoke
		end
		if signal then
			local conns = fn(signal)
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

local function collectRemoteInstances()
	local found, seen = {}, {}
	local function add(inst)
		if seen[inst] then return end
		local ok, class = pcall(function() return inst.ClassName end)
		if not ok or not REMOTE_TAG[class] then return end
		seen[inst] = true
		found[#found + 1] = inst
	end
	local rs = service("ReplicatedStorage")
	if not rs then return found end
	local okAll, all = pcall(function() return rs:GetDescendants() end)
	if not okAll or not all then return found end
	for _, inst in ipairs(all) do
		local ok, class = pcall(function() return inst.ClassName end)
		if ok and REMOTE_TAG[class] then
			local okP, path = pcall(fullPath, inst)
			if okP and type(path) == "string" and path:find("TFS", 1, true) then
				add(inst)
			end
		end
	end
	if #found == 0 then
		for _, inst in ipairs(all) do add(inst) end
	end
	return found
end

local function scanRemotes()
	local list = {}
	for _, inst in ipairs(collectRemoteInstances()) do
		local ok, class = pcall(function() return inst.ClassName end)
		if ok and REMOTE_TAG[class] then
			local name = "?"
			pcall(function() name = tostring(inst.Name) end)
			local path = fullPath(inst)
			local listeners = listenersFor(inst, class)
			list[#list + 1] = {
				inst = inst,
				class = class,
				name = name,
				path = path,
				listeners = listeners,
				fireOnly = listeners == 0,
				unreliable = class == "UnreliableRemoteEvent",
				hot = hotWordFor(name) ~= nil,
			}
		end
	end
	table.sort(list, function(a, b)
		local ra = a.unreliable and 0 or (a.class == "RemoteEvent" and 1 or 2)
		local rb = b.unreliable and 0 or (b.class == "RemoteEvent" and 1 or 2)
		if ra ~= rb then return ra < rb end
		return tostring(a.name) < tostring(b.name)
	end)
	return list
end

local function guiRoot()
	if not LP then return nil end
	local ok, pg = pcall(function() return LP:FindFirstChild("PlayerGui") end)
	if ok and pg then return pg end
	return nil
end

local function readValue(inst)
	local ok, v = pcall(function()
		if inst:IsA("IntValue") or inst:IsA("NumberValue") or inst:IsA("StringValue") or inst:IsA("BoolValue") then
			return inst.Value
		end
		return nil
	end)
	if ok and v ~= nil then
		local s = tostring(v)
		if #s > 60 then s = s:sub(1, 60) .. "…" end
		return s
	end
	return "?"
end

local function buttonText(btn)
	local parts = {}
	local ok, own = pcall(function() return btn.Text end)
	if ok and type(own) == "string" and own ~= "" then parts[#parts + 1] = own end
	local okD, descs = pcall(function() return btn:GetDescendants() end)
	if okD and descs then
		local added = 0
		for _, d in ipairs(descs) do
			if added >= 4 then break end
			pcall(function()
				if d:IsA("TextLabel") or d:IsA("TextButton") or d:IsA("TextBox") then
					if type(d.Text) == "string" and d.Text ~= "" then
						parts[#parts + 1] = d.Text
						added = added + 1
					end
				end
			end)
		end
	end
	return table.concat(parts, " ")
end

local function isShown(obj)
	local p = obj
	local depth = 0
	while p and depth < 8 do
		local ok, v = pcall(function() return p.Visible end)
		if ok and v == false then return false end
		local okE, enabled = pcall(function()
			if p:IsA("ScreenGui") then return p.Enabled end
			return nil
		end)
		if okE and enabled == false then return false end
		p = p.Parent
		depth = depth + 1
	end
	return true
end

local function isClickable(btn)
	if not btn or not btn.Parent then return false end
	local okV, v = pcall(function() return btn.Visible end)
	if okV and v == false then return false end
	local okA, act = pcall(function() return btn.Active end)
	if okA and act == false then return false end
	return isShown(btn.Parent)
end

local function signalConnections(signal)
	local fn = getFn("getconnections")
	if not fn or not signal then return nil end
	local ok, conns = pcall(fn, signal)
	if ok and type(conns) == "table" then return conns end
	return nil
end

-- Presses a GuiButton the way a click would: firesignal on the signal that has
-- listeners, else calls each connection function directly.
local function pressButton(btn)
	if not btn or not btn.Parent then return false, "button gone" end
	local signals = {}
	for _, sigName in ipairs({ "Activated", "MouseButton1Click", "MouseButton1Down", "MouseButton1Up" }) do
		local ok, sig = pcall(function() return btn[sigName] end)
		if ok and sig then signals[#signals + 1] = { name = sigName, sig = sig } end
	end
	local chosen, best = nil, 0
	for _, s in ipairs(signals) do
		local conns = signalConnections(s.sig)
		if conns and #conns > best then
			best = #conns
			chosen = s
		end
	end
	local firesignal = getFn("firesignal")
	if chosen then
		if firesignal and pcall(firesignal, chosen.sig) then return true end
		local conns = signalConnections(chosen.sig) or {}
		local any = false
		for _, conn in ipairs(conns) do
			local fn = conn.Function
			if type(fn) == "function" and pcall(fn) then any = true end
		end
		if any then return true end
	end
	if firesignal then
		for _, s in ipairs(signals) do
			if pcall(firesignal, s.sig) then return true end
		end
	end
	return false, "no click handler found"
end

local function collectButtons()
	local out = {}
	local pg = guiRoot()
	if not pg then return out end
	local ok, descs = pcall(function() return pg:GetDescendants() end)
	if not ok or not descs then return out end
	for _, inst in ipairs(descs) do
		local okB, isButton = pcall(function() return inst:IsA("TextButton") or inst:IsA("ImageButton") end)
		if okB and isButton then
			local name = "?"
			pcall(function() name = tostring(inst.Name) end)
			local screen = "PlayerGui"
			local p = inst.Parent
			local depth = 0
			while p and p ~= pg and depth < 12 do
				local okS, isScreen = pcall(function() return p:IsA("ScreenGui") end)
				if okS and isScreen then
					pcall(function() screen = tostring(p.Name) end)
					break
				end
				p = p.Parent
				depth = depth + 1
			end
			out[#out + 1] = {
				inst = inst,
				name = name,
				path = fullPath(inst),
				screen = screen,
				text = buttonText(inst),
			}
		end
	end
	table.sort(out, function(a, b)
		if a.screen ~= b.screen then return tostring(a.screen) < tostring(b.screen) end
		return tostring(a.path) < tostring(b.path)
	end)
	return out
end

local function getChar()
	if not LP then return nil, nil, nil end
	local ok, char = pcall(function() return LP.Character end)
	if not ok or not char then return nil, nil, nil end
	local hrp = nil
	local hum = nil
	pcall(function() hrp = char:FindFirstChild("HumanoidRootPart") end)
	pcall(function() hum = char:FindFirstChildOfClass("Humanoid") end)
	return char, hrp, hum
end

local function promptPosition(prompt)
	local parent = prompt.Parent
	if not parent then return nil end
	local ok, pos = pcall(function()
		if parent:IsA("BasePart") then
			return parent.Position
		elseif parent:IsA("Attachment") then
			return parent.WorldPosition
		elseif parent:IsA("Model") then
			if parent.PrimaryPart then return parent.PrimaryPart.Position end
			local okP, cf = pcall(function() return parent:GetPivot() end)
			if okP and cf then return cf.Position end
		end
		return nil
	end)
	if ok and pos then return pos end
	return nil
end

local function collectPickPrompts()
	local out = {}
	local ok, descs = pcall(function() return workspace:GetDescendants() end)
	if not ok or not descs then return out end
	local seen = 0
	for _, inst in ipairs(descs) do
		if seen >= 400 then break end
		local okP = pcall(function()
			if inst:IsA("ProximityPrompt") then
				local action, object = "", ""
				pcall(function() action = tostring(inst.ActionText or "") end)
				pcall(function() object = tostring(inst.ObjectText or "") end)
				if matchesAny((action .. " " .. object):lower(), PICK_WORDS) then
					seen = seen + 1
					out[#out + 1] = inst
				end
			end
		end)
	end
	return out
end

local function triggerPrompt(prompt)
	local fire = getFn("fireproximityprompt")
	if fire then
		local ok = pcall(fire, prompt)
		if ok then return true end
	end
	local hold = 0
	pcall(function() hold = tonumber(prompt.HoldDuration) or 0 end)
	local okBegin = pcall(function() prompt:InputHoldBegin() end)
	if not okBegin then return false end
	task.wait(math.max(hold, 0.1) + 0.15)
	pcall(function() prompt:InputHoldEnd() end)
	return true
end

local function collectClaimButtons()
	local out, seen = {}, {}
	local pg = guiRoot()
	if not pg then return out end
	local ok, descs = pcall(function() return pg:GetDescendants() end)
	if not ok or not descs then return out end
	for _, inst in ipairs(descs) do
		local okB, isButton = pcall(function() return inst:IsA("GuiButton") end)
		if okB and isButton and not seen[inst] then
			local name = ""
			pcall(function() name = tostring(inst.Name) end)
			local hay = (name .. " " .. buttonText(inst)):lower()
			if matchesAny(hay, CLAIM_WORDS) then
				seen[inst] = true
				out[#out + 1] = inst
			end
		end
	end
	return out
end

local function pathContains(obj, word)
	local p = obj
	local depth = 0
	while p and depth < 6 do
		local ok, name = pcall(function() return p.Name end)
		if ok and type(name) == "string" and name:lower():find(word, 1, true) then return true end
		p = p.Parent
		depth = depth + 1
	end
	return false
end

local function collectTradeAcceptButtons()
	local out, seen = {}, {}
	local pg = guiRoot()
	if not pg then return out end
	local ok, descs = pcall(function() return pg:GetDescendants() end)
	if not ok or not descs then return out end
	for _, inst in ipairs(descs) do
		local okB, isButton = pcall(function() return inst:IsA("GuiButton") end)
		if okB and isButton and not seen[inst] and pathContains(inst, "trade") then
			local name = ""
			pcall(function() name = tostring(inst.Name) end)
			if matchesAny((name .. " " .. buttonText(inst)):lower(), ACCEPT_WORDS) then
				seen[inst] = true
				out[#out + 1] = inst
			end
		end
	end
	return out
end

local function collectTools()
	local out = {}
	local char = getChar()
	local backpack = nil
	pcall(function() backpack = LP:FindFirstChild("Backpack") end)
	local function addTool(tool)
		if tool then out[#out + 1] = tool end
	end
	if backpack then
		local ok, kids = pcall(function() return backpack:GetChildren() end)
		if ok and kids then
			for _, child in ipairs(kids) do
				local okT, isTool = pcall(function() return child:IsA("Tool") end)
				if okT and isTool then addTool(child) end
			end
		end
	end
	if char then
		local ok, kids = pcall(function() return char:GetChildren() end)
		if ok and kids then
			for _, child in ipairs(kids) do
				local okT, isTool = pcall(function() return child:IsA("Tool") end)
				if okT and isTool then addTool(child) end
			end
		end
	end
	return out
end

local function scanValueObjects()
	local out = {}
	if not LP then return out end
	local ok, descs = pcall(function() return LP:GetDescendants() end)
	if not ok or not descs then return out end
	local seen = 0
	for _, inst in ipairs(descs) do
		if seen >= 200 then break end
		pcall(function()
			if inst:IsA("IntValue") or inst:IsA("NumberValue") or inst:IsA("StringValue") or inst:IsA("BoolValue") then
				if matchesAny(tostring(inst.Name):lower(), VALUE_WORDS) then
					seen = seen + 1
					out[#out + 1] = { name = tostring(inst.Name), path = fullPath(inst), value = readValue(inst) }
				end
			end
		end)
	end
	return out
end

local function leaderstatsLine()
	local LS = nil
	pcall(function() LS = LP:FindFirstChild("leaderstats") end)
	if not LS then return "leaderstats · none found" end
	local parts = {}
	local ok, kids = pcall(function() return LS:GetChildren() end)
	if ok and kids then
		for i, child in ipairs(kids) do
			if i > 8 then break end
			parts[#parts + 1] = tostring(child.Name) .. "=" .. readValue(child)
		end
	end
	if #parts == 0 then return "leaderstats · empty" end
	return "leaderstats · " .. table.concat(parts, " · ")
end

local function attributesLine()
	local parts = {}
	local function add(inst)
		if not inst then return end
		local ok, atts = pcall(function() return inst:GetAttributes() end)
		if ok and type(atts) == "table" then
			for k, v in pairs(atts) do
				local key = tostring(k)
				if key:sub(1, 3) ~= "RBX" then
					parts[#parts + 1] = key .. "=" .. tostring(v)
				end
			end
		end
	end
	local char, hrp, hum = getChar()
	add(LP)
	add(char)
	add(hum)
	add(hrp)
	if #parts == 0 then return "attributes · none" end
	if #parts > 4 then
		local extra = #parts - 4
		return "attributes · " .. table.concat({ parts[1], parts[2], parts[3], parts[4] }, " · ") .. (" (+%d more)"):format(extra)
	end
	return "attributes · " .. table.concat(parts, " · ")
end

local function probeHook()
	local hookMM = getFn("hookmetamethod")
	local getNCM = getFn("getnamecallmethod")
	if not hookMM or not getNCM then
		return "hookmetamethod missing — cannot probe", "muted"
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
		return "hookmetamethod failed", "amber"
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
	if #missed == 0 then
		return "no namecall hook — 3 of 3 calls passed through", "green"
	end
	return "game hook on " .. table.concat(missed, ", ") .. (" (%d of 3 reached the wrapper)"):format(calls[1]), "amber"
end


-- ============================================================
-- 4. REMOTE CALLS — arguments, invoke / fire, saved args
-- ============================================================
local fireMemory = {}

local function parseArgs(text)
	local raw = tostring(text or "")
	if raw:match("^%s*$") then return {} end
	local chunk, err = loadstring("return {" .. raw .. "}", "TFSArgs")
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
		if #s > 400 then s = s:sub(1, 400) .. "…" end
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
	end
	error("unknown remote class " .. tostring(r.class))
end

local function fireRemote(r, argsText)
	if not r or not r.inst then error("remote not in memory") end
	local okParse, args = pcall(parseArgs, argsText or "")
	if not okParse then error(args) end
	local isFn = r.class == "RemoteFunction"
	local packed = { pcall(remoteCall, r, args) }
	if packed[1] ~= true then error(packed[2] or "unknown error") end
	if isFn then
		if #packed <= 1 then return true, "returned nothing" end
		local parts = {}
		for i = 2, #packed do parts[#parts + 1] = describeValue(packed[i]) end
		return true, "returned: " .. table.concat(parts, ", ")
	end
	return true, "fired"
end

local function saveArgs()
	if type(writefile) ~= "function" then return end
	local ok, encoded = pcall(function()
		local hs = service("HttpService")
		return hs:JSONEncode(fireMemory)
	end)
	if ok and type(encoded) == "string" then
		pcall(writefile, ARGS_FILE, encoded)
	end
end

local function loadArgs()
	if type(readfile) ~= "function" then return end
	local okR, raw = pcall(readfile, ARGS_FILE)
	if not okR or type(raw) ~= "string" or raw == "" then return end
	local ok, decoded = pcall(function()
		local hs = service("HttpService")
		return hs:JSONDecode(raw)
	end)
	if ok and type(decoded) == "table" then
		for k, v in pairs(decoded) do
			if type(k) == "string" and type(v) == "string" then
				fireMemory[k] = v
			end
		end
	end
end

-- ============================================================
-- 5. AUTOMATION — toggles driven by one scheduler
-- ============================================================
local ui
local autoPicks = {}
local remoteCache = { at = 0, list = {} }

local function clip(text, n)
	local s = tostring(text or "")
	n = n or 60
	if #s > n then s = s:sub(1, n) .. "…" end
	return s
end

local function liveRemotesFresh()
	local now = os.clock()
	if now - remoteCache.at > 4 then
		remoteCache.at = now
		remoteCache.list = scanRemotes()
	end
	return remoteCache.list
end

local function findRemoteByName(wantClass, wantedName)
	local list = liveRemotesFresh()
	local wanted = tostring(wantedName):lower()
	for _, r in ipairs(list) do
		if (not wantClass or r.class == wantClass) and tostring(r.name):lower() == wanted then
			return r
		end
	end
	return nil
end

local function pickTick(a)
	local char, hrp = getChar()
	if not char or not hrp then
		a.note = "no character yet"
		return
	end
	local now = os.clock()
	if now - (a.cacheAt or 0) > 2 then
		a.prompts = collectPickPrompts()
		a.cacheAt = now
		a.cursor = 0
	end
	local list = a.prompts or {}
	local n = #list
	if n == 0 then
		a.note = "0 pick prompts found"
		return
	end
	local fired = false
	local lastErr = nil
	for _ = 1, math.min(n, 20) do
		a.cursor = (a.cursor % n) + 1
		local prompt = list[a.cursor]
		if prompt and prompt.Parent and prompt.Enabled ~= false then
			local pos = promptPosition(prompt)
			local inReach = false
			if pos then
				local maxDist = 10
				pcall(function() maxDist = tonumber(prompt.MaxActivationDistance) or 10 end)
				local okD, dist = pcall(function() return (pos - hrp.Position).Magnitude end)
				if okD and dist then inReach = dist <= maxDist + 3 end
			end
			if inReach then
				local ok, res = pcall(triggerPrompt, prompt)
				if ok and res then
					a.count = a.count + 1
					fired = true
					break
				elseif not ok then
					lastErr = res
				end
			end
		end
	end
	if fired then
		a.note = ("%d prompts · %s picked"):format(n, fmt(a.count))
	elseif lastErr then
		a.note = "error: " .. clip(lastErr, 70)
	else
		a.note = ("%d prompts · none in reach"):format(n)
	end
end

local function claimTick(a)
	local now = os.clock()
	if now - (a.cacheAt or 0) > 2 then
		a.buttons = collectClaimButtons()
		a.cacheAt = now
	end
	local list = a.buttons or {}
	local n = #list
	if n == 0 then
		a.note = "no claim buttons found"
		return
	end
	local pressed = 0
	local lastErr = nil
	for i = 1, n do
		local btn = list[i]
		if btn and btn.Parent and isClickable(btn) then
			local ok, res, why = pcall(pressButton, btn)
			if ok and res then
				pressed = pressed + 1
				a.count = a.count + 1
			else
				lastErr = why or res
			end
		end
	end
	if pressed > 0 then
		a.note = ("%d claim buttons · %s pressed"):format(n, fmt(a.count))
	elseif lastErr then
		a.note = "error: " .. clip(lastErr, 70)
	else
		a.note = ("%d claim buttons · hidden right now"):format(n)
	end
end

local function tradeTick(a)
	local list = collectTradeAcceptButtons()
	local pressed = 0
	for i = 1, #list do
		local btn = list[i]
		if btn and btn.Parent and isClickable(btn) then
			local ok, res = pcall(pressButton, btn)
			if ok and res then
				pressed = pressed + 1
				a.count = a.count + 1
			end
		end
	end
	if pressed > 0 then
		a.note = ("accepted · %s presses"):format(fmt(a.count))
	else
		a.note = "no accept buttons showing"
	end
end

local function cookTick(a)
	local cook = findRemoteByName("RemoteFunction", "Cook")
	local event = findRemoteByName("RemoteEvent", "CookEvent")
	local target = cook or event
	if not target then
		a.note = "Cook / CookEvent not found"
		return
	end
	local ok, res = pcall(fireRemote, target, fireMemory[target.path] or "")
	if not ok then
		a.note = "error: " .. clip(res, 70)
		return
	end
	a.count = a.count + 1
	a.note = ("%s · %s · %s"):format(tostring(target.name), clip(res, 34), fmt(a.count))
end

local function spamTick(a)
	local move = findRemoteByName("UnreliableRemoteEvent", "CookMove")
	if not move then
		a.note = "CookMove not found"
		return
	end
	local ok, res = pcall(fireRemote, move, fireMemory[move.path] or "")
	if not ok then
		a.note = "error: " .. clip(res, 70)
		return
	end
	a.count = a.count + 1
	a.note = ("CookMove · %s fired"):format(fmt(a.count))
end

local function collectMarkedButtons()
	local out = {}
	local pg = guiRoot()
	if not pg then return out end
	local ok, descs = pcall(function() return pg:GetDescendants() end)
	if not ok or not descs then return out end
	for _, inst in ipairs(descs) do
		local isButton = false
		pcall(function() isButton = inst:IsA("GuiButton") end)
		if isButton and autoPicks[fullPath(inst)] then
			out[#out + 1] = inst
		end
	end
	return out
end

local function findHudAutoButton()
	local pg = guiRoot()
	if not pg then return nil end
	local ok, descs = pcall(function() return pg:GetDescendants() end)
	if not ok or not descs then return nil end
	for _, inst in ipairs(descs) do
		local isButton = false
		pcall(function() isButton = inst:IsA("GuiButton") end)
		if isButton then
			local lower = fullPath(inst):lower()
			if lower:find(".hud.auto.", 1, true) or lower:find(".autochunk", 1, true) then
				return inst
			end
		end
	end
	return nil
end

local function hudTick(a)
	local marked = collectMarkedButtons()
	local target = nil
	if #marked > 0 then
		a.cursor = (a.cursor % #marked) + 1
		target = marked[a.cursor]
	else
		target = findHudAutoButton()
	end
	if not target then
		a.note = #marked > 0 and "marked buttons hidden" or "no HUD Auto button"
		return
	end
	if not isClickable(target) then
		a.note = "button hidden right now"
		return
	end
	local ok, res, why = pcall(pressButton, target)
	if ok and res then
		a.count = a.count + 1
		a.note = ("pressed · %s · %s"):format(clip(target.Name, 14), fmt(a.count))
	else
		a.note = "error: " .. clip(why or res, 60)
	end
end

local function toolsTick(a)
	local char, _, hum = getChar()
	if not char or not hum then
		a.note = "no character yet"
		return
	end
	local tools = collectTools()
	if #tools == 0 then
		a.note = "no tools in backpack"
		return
	end
	a.cursor = (a.cursor % #tools) + 1
	local tool = tools[a.cursor]
	if not tool or not tool.Parent then
		a.note = "tool gone"
		return
	end
	if tool.Parent ~= char then
		pcall(function() hum:EquipTool(tool) end)
		task.wait(0.05)
	end
	local ok = pcall(function() tool:Activate() end)
	if ok then
		a.count = a.count + 1
		a.note = ("%d tools · %s activated"):format(#tools, fmt(a.count))
	else
		a.note = ("%d tools · Activate failed"):format(#tools)
	end
end

local auto = {}
local autoOrder = {}

local function defineAuto(key, title, sub, interval, minI, maxI, step, tickFn)
	local a = {
		key = key,
		title = title,
		sub = sub,
		on = false,
		busy = false,
		interval = interval,
		minI = minI,
		maxI = maxI,
		step = step,
		tick = tickFn,
		due = 0,
		count = 0,
		cursor = 0,
		cacheAt = 0,
		note = "",
	}
	auto[key] = a
	autoOrder[#autoOrder + 1] = a
	return a
end

defineAuto("pick", "Auto pick prompts",
	"Huge / colossal / large / big / free / open pick prompts in reach",
	0.35, 0.1, 3, 0.05, pickTick)
defineAuto("claim", "Auto claim",
	"Presses claim / collect buttons (daily, welcome back, gifts, invite)",
	1, 0.5, 10, 0.5, claimTick)
defineAuto("trade", "Auto accept trades",
	"Presses accept / confirm buttons in the trade windows",
	0.8, 0.2, 6, 0.2, tradeTick)
defineAuto("cook", "Auto cook",
	"Invokes Cook (or fires CookEvent) with the saved arguments",
	1, 0.2, 10, 0.2, cookTick)
defineAuto("spam", "CookMove spam",
	"Fast-fires the unreliable CookMove remote (saved arguments)",
	0.1, 0.02, 1, 0.05, spamTick)
defineAuto("hud", "Auto HUD buttons",
	"Presses the buttons you mark AUTO in the UI tab (or the HUD Auto)",
	1.5, 0.5, 10, 0.5, hudTick)
defineAuto("tools", "Auto tools",
	"Equips and activates the tools in your backpack",
	0.6, 0.1, 5, 0.1, toolsTick)

local function stopAllAuto()
	for _, a in ipairs(autoOrder) do
		a.on = false
		a.busy = false
		if a.refresh then a.refresh() end
	end
end

local function startAutoScheduler()
	task.spawn(function()
		while ui.gui ~= nil and ui.gui.Parent ~= nil do
			local now = os.clock()
			for _, a in ipairs(autoOrder) do
				if a.on and not a.busy and now >= (a.due or 0) then
					local item = a
					item.due = now + item.interval
					item.busy = true
					task.spawn(function()
						local ok, err = pcall(item.tick, item)
						if not ok then
							item.note = "error: " .. clip(err, 80)
						end
						item.busy = false
						if item.refresh then item.refresh() end
					end)
				end
			end
			task.wait(0.05)
		end
	end)
end


-- ============================================================
-- 6. UI KIT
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
-- 7. HUB STATE — log line, status, tab switch
-- ============================================================
local connections = {}
local keyCode = Enum.KeyCode.RightControl
local dragging = false
local dragStart = nil
local dragOrigin = nil
local api = nil
local hookInfo = { text = "hook probe runs when the DATA tab opens", tone = "muted" }
local hookDone = false
local timeWatch = { value = nil, at = nil, changed = false, fixed = false }

local function blankUi()
	return {
		tab = "auto",
		remotes = {},
		remotesAt = 0,
		buttons = {},
		buttonsAt = 0,
		buttonSearch = "",
		autoPicks = autoPicks,
	}
end
ui = blankUi()

local function track(conn)
	connections[#connections + 1] = conn
	return conn
end

local function destroyHub()
	for _, a in ipairs(autoOrder) do
		a.on = false
		a.busy = false
	end
	if api and GENV[GENV_KEY] == api then GENV[GENV_KEY] = nil end
	for _, conn in ipairs(connections) do
		pcall(function() conn:Disconnect() end)
	end
	connections = {}
	if ui.gui then pcall(function() ui.gui:Destroy() end) end
	ui = blankUi()
end

local function log(text, tone)
	local stamp = os.date("%H:%M:%S")
	local message = tostring(text or "")
	print(("[TFS] %s %s"):format(stamp, message))
	if ui.logLabel then
		ui.logLabel.Text = stamp .. "  " .. message
		ui.logLabel.TextColor3 = COLOR[tone or "muted"] or COLOR.muted
	end
	if ui.logDot then
		ui.logDot.BackgroundColor3 = COLOR[tone or "dim"] or COLOR.dim
	end
end

local function setStatus(text, tone)
	if not ui.statusPill then return end
	ui.statusPill.Text = tostring(text or "")
	ui.statusPill.TextColor3 = COLOR[tone or "muted"] or COLOR.muted
end

local setTab
local openSheet
local closeSheet
local doFire
local copyReport
local refreshData
local ensureData
local renderAuto
local renderRemotes
local renderButtons
local renderLoad
local runScriptFromUrl
local refreshAutoRow
local refreshRemotesHead
local refreshButtonsHead
local addAutoRow
local addRemoteCard
local addButtonCard

-- ---- auto tab rows ---------------------------------------------------------
refreshAutoRow = function(a)
	if not a._ui then return end
	local row = a._ui
	row.toggle.Text = a.on and "ON" or "OFF"
	row.toggle.BackgroundColor3 = a.on and COLOR.green or COLOR.raised
	row.toggle.TextColor3 = a.on and COLOR.bg or COLOR.muted
	row.interval.Text = fmtInterval(a.interval)
	local text
	if a.on then
		text = a.note ~= "" and tostring(a.note) or "running…"
	else
		text = "off · " .. a.sub
	end
	row.state.Text = text
	local tone = COLOR.muted
	if a.on then
		tone = tostring(text):find("error", 1, true) and COLOR.red or COLOR.green
	end
	row.state.TextColor3 = tone
end

addAutoRow = function(a, order)
	local card = new("Frame", {
		Parent = ui.autoList, Name = "Card", LayoutOrder = order,
		Size = UDim2.fromOffset(CARD_W, 60),
		BackgroundTransparency = 0, BorderSizePixel = 0,
		BackgroundColor3 = COLOR.surface,
	})
	corner(card, 8)
	stroke(card, COLOR.line, 1)

	new("TextLabel", {
		Parent = card, BackgroundTransparency = 1,
		Position = UDim2.fromOffset(12, 6),
		Size = UDim2.fromOffset(294, 18),
		Font = Enum.Font.GothamSemibold, TextSize = 13,
		Text = a.title, TextXAlignment = Enum.TextXAlignment.Left,
		TextTruncate = Enum.TextTruncate.AtEnd,
		TextColor3 = COLOR.text,
	})

	local toggle = new("TextButton", {
		Parent = card,
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -12, 0, 6),
		Size = UDim2.fromOffset(64, 26),
		BackgroundTransparency = 0, BorderSizePixel = 0, AutoButtonColor = false,
		BackgroundColor3 = COLOR.raised,
		Font = Enum.Font.GothamBold, TextSize = 10, Text = "OFF",
		TextColor3 = COLOR.muted,
	})
	corner(toggle, 6)
	toggle.Activated:Connect(function()
		a.on = not a.on
		a.busy = false
		a.due = 0
		if a.on then
			a.note = "starting…"
			log(("auto on · %s · every %s"):format(a.title, fmtInterval(a.interval)), "cyan")
		else
			log(("auto off · %s · %s runs"):format(a.title, fmt(a.count)), "muted")
		end
		refreshAutoRow(a)
	end)

	local state = new("TextLabel", {
		Parent = card, BackgroundTransparency = 1,
		Position = UDim2.fromOffset(12, 27),
		Size = UDim2.fromOffset(262, 14),
		Font = Enum.Font.Code, TextSize = 10,
		Text = "off · " .. a.sub, TextXAlignment = Enum.TextXAlignment.Left,
		TextTruncate = Enum.TextTruncate.AtEnd,
		TextColor3 = COLOR.muted,
	})

	local function stepBtn(label, offsetX, delta)
		local b = new("TextButton", {
			Parent = card,
			Position = UDim2.fromOffset(offsetX, 38),
			Size = UDim2.fromOffset(22, 18),
			BackgroundTransparency = 0, BorderSizePixel = 0, AutoButtonColor = false,
			BackgroundColor3 = COLOR.raised,
			Font = Enum.Font.GothamBold, TextSize = 12, Text = label,
			TextColor3 = COLOR.muted,
		})
		corner(b, 5)
		b.Activated:Connect(function()
			local nextI = a.interval + delta
			if nextI < a.minI then nextI = a.minI end
			if nextI > a.maxI then nextI = a.maxI end
			a.interval = math.floor(nextI * 1000 + 0.5) / 1000
			if a.on then a.due = 0 end
			refreshAutoRow(a)
		end)
		return b
	end

	stepBtn("-", 280, -a.step)
	local intLabel = new("TextLabel", {
		Parent = card, BackgroundTransparency = 1,
		Position = UDim2.fromOffset(304, 38),
		Size = UDim2.fromOffset(50, 18),
		Font = Enum.Font.Code, TextSize = 10,
		Text = fmtInterval(a.interval), TextColor3 = COLOR.muted,
	})
	stepBtn("+", 356, a.step)

	a._ui = { card = card, toggle = toggle, state = state, interval = intLabel }
	a.refresh = function() refreshAutoRow(a) end
	refreshAutoRow(a)
	return card
end

renderAuto = function()
	if not ui.autoList then return end
	if ui.autoBuilt then
		for _, a in ipairs(autoOrder) do refreshAutoRow(a) end
		return
	end
	ui.autoBuilt = true
	for _, child in ipairs(ui.autoList:GetChildren()) do
		if child.Name == "Card" then child:Destroy() end
	end
	for index, a in ipairs(autoOrder) do addAutoRow(a, index) end
	if ui.updateAutoCanvas then task.defer(ui.updateAutoCanvas) end
end

-- ---- remotes tab -----------------------------------------------------------
local function remoteBadge(r)
	local parts = {}
	if r.unreliable then parts[#parts + 1] = "SPAM" end
	if r.fireOnly then parts[#parts + 1] = "FIRE-ONLY" end
	if r.hot then parts[#parts + 1] = "HOT" end
	if #parts == 0 then return "" end
	return table.concat(parts, " · ")
end

local function remoteBadgeTone(r)
	if r.unreliable then return COLOR.accent end
	if r.fireOnly then return COLOR.amber end
	if r.hot then return COLOR.amber end
	return COLOR.muted
end

refreshRemotesHead = function()
	if not ui.remotesHead then return end
	local list = ui.remotes or {}
	local fn, ev, sp, fireOnly = 0, 0, 0, 0
	for _, r in ipairs(list) do
		if r.class == "RemoteFunction" then fn = fn + 1
		elseif r.class == "RemoteEvent" then ev = ev + 1
		else sp = sp + 1 end
		if r.fireOnly then fireOnly = fireOnly + 1 end
	end
	ui.remotesHead.Text = ("TFS remotes · %d  (FUNC %d · REMOTE %d · SPAM %d)"):format(#list, fn, ev, sp)
	if ui.remotesNote then
		ui.remotesNote.Text = ("%d fire-only · tap = fire · hold = copy path"):format(fireOnly)
	end
end

addRemoteCard = function(r, order)
	local card = new("TextButton", {
		Parent = ui.remotesList, Name = "Card", LayoutOrder = order,
		Size = UDim2.fromOffset(CARD_W, 46),
		BackgroundTransparency = 0, BorderSizePixel = 0,
		BackgroundColor3 = COLOR.surface, AutoButtonColor = false, Text = "",
	})
	corner(card, 8)
	local edge = COLOR.line
	if r.unreliable then edge = COLOR.accent
	elseif r.fireOnly then edge = COLOR.amber end
	stroke(card, edge, 1)

	local tagColor = COLOR.muted
	if r.class == "RemoteFunction" then tagColor = COLOR.amber
	elseif r.class == "RemoteEvent" then tagColor = COLOR.cyan
	elseif r.class == "UnreliableRemoteEvent" then tagColor = COLOR.accent end

	local tag = new("TextLabel", {
		Parent = card,
		Position = UDim2.fromOffset(8, 7),
		Size = UDim2.fromOffset(56, 15),
		BackgroundTransparency = 0, BorderSizePixel = 0,
		BackgroundColor3 = COLOR.raised,
		Font = Enum.Font.Code, TextSize = 9,
		Text = REMOTE_TAG[r.class] or "REMOTE",
		TextColor3 = tagColor,
	})
	corner(tag, 4)

	local badge = new("TextLabel", {
		Parent = card,
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -8, 0, 7),
		Size = UDim2.fromOffset(188, 15),
		BackgroundTransparency = 1,
		Font = Enum.Font.Code, TextSize = 9,
		Text = remoteBadge(r),
		TextXAlignment = Enum.TextXAlignment.Right,
		TextTruncate = Enum.TextTruncate.AtEnd,
		TextColor3 = remoteBadgeTone(r),
	})

	new("TextLabel", {
		Parent = card,
		Position = UDim2.fromOffset(72, 6),
		Size = UDim2.fromOffset(CARD_W - 72 - 196, 17),
		BackgroundTransparency = 1,
		Font = Enum.Font.GothamSemibold, TextSize = 13,
		Text = tostring(r.name), TextXAlignment = Enum.TextXAlignment.Left,
		TextTruncate = Enum.TextTruncate.AtEnd,
		TextColor3 = COLOR.text,
	})

	new("TextLabel", {
		Parent = card,
		Position = UDim2.fromOffset(8, 26),
		Size = UDim2.fromOffset(CARD_W - 16, 13),
		BackgroundTransparency = 1,
		Font = Enum.Font.Code, TextSize = 10,
		Text = tostring(r.path), TextXAlignment = Enum.TextXAlignment.Left,
		TextTruncate = Enum.TextTruncate.AtEnd,
		TextColor3 = COLOR.muted,
	})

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
				badge.Text = "COPIED"
				badge.TextColor3 = COLOR.green
				task.delay(1.2, function()
					if badge.Parent ~= nil then
						badge.Text = remoteBadge(r)
						badge.TextColor3 = remoteBadgeTone(r)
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
	card.MouseEnter:Connect(function() card.BackgroundColor3 = COLOR.raised end)
	card.MouseLeave:Connect(function() card.BackgroundColor3 = COLOR.surface end)
	return card
end

renderRemotes = function()
	if not ui.remotesList then return end
	ui.remotes = scanRemotes()
	ui.remotesAt = os.clock()
	for _, child in ipairs(ui.remotesList:GetChildren()) do
		if child.Name == "Card" then child:Destroy() end
	end
	for index, r in ipairs(ui.remotes) do addRemoteCard(r, index) end
	if ui.remotesEmpty then
		ui.remotesEmpty.Visible = #ui.remotes == 0
		ui.remotesEmpty.Text = "No TFS remotes found in ReplicatedStorage."
	end
	refreshRemotesHead()
	if ui.updateRemotesCanvas then task.defer(ui.updateRemotesCanvas) end
end

-- ---- UI buttons tab --------------------------------------------------------
refreshButtonsHead = function()
	if not ui.guiCount then return end
	local shown = 0
	if ui.guiList then
		for _, child in ipairs(ui.guiList:GetChildren()) do
			if child.Name == "Card" then shown = shown + 1 end
		end
	end
	ui.guiCount.Text = ("%d/%d"):format(shown, #(ui.buttons or {}))
end

addButtonCard = function(rec, order)
	local card = new("TextButton", {
		Parent = ui.guiList, Name = "Card", LayoutOrder = order,
		Size = UDim2.fromOffset(CARD_W, 46),
		BackgroundTransparency = 0, BorderSizePixel = 0,
		BackgroundColor3 = COLOR.surface, AutoButtonColor = false, Text = "",
	})
	corner(card, 8)
	local marked = autoPicks[rec.path] == true
	local edge = stroke(card, marked and COLOR.green or COLOR.line, 1)

	local screenTag = new("TextLabel", {
		Parent = card,
		Position = UDim2.fromOffset(8, 7),
		Size = UDim2.fromOffset(74, 15),
		BackgroundTransparency = 0, BorderSizePixel = 0,
		BackgroundColor3 = COLOR.raised,
		Font = Enum.Font.Code, TextSize = 9,
		Text = clip(rec.screen, 11),
		TextTruncate = Enum.TextTruncate.AtEnd,
		TextColor3 = COLOR.muted,
	})
	corner(screenTag, 4)

	local badge = new("TextLabel", {
		Parent = card,
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -8, 0, 7),
		Size = UDim2.fromOffset(96, 15),
		BackgroundTransparency = 1,
		Font = Enum.Font.Code, TextSize = 9,
		Text = marked and "AUTO" or "",
		TextXAlignment = Enum.TextXAlignment.Right,
		TextColor3 = marked and COLOR.green or COLOR.dim,
	})

	local title = tostring(rec.name)
	if rec.text ~= nil and rec.text ~= "" then
		title = tostring(rec.name) .. "  ·  " .. clip(rec.text, 28)
	end
	new("TextLabel", {
		Parent = card,
		Position = UDim2.fromOffset(90, 6),
		Size = UDim2.fromOffset(CARD_W - 90 - 112, 17),
		BackgroundTransparency = 1,
		Font = Enum.Font.GothamSemibold, TextSize = 13,
		Text = title, TextXAlignment = Enum.TextXAlignment.Left,
		TextTruncate = Enum.TextTruncate.AtEnd,
		TextColor3 = COLOR.text,
	})

	new("TextLabel", {
		Parent = card,
		Position = UDim2.fromOffset(8, 26),
		Size = UDim2.fromOffset(CARD_W - 16, 13),
		BackgroundTransparency = 1,
		Font = Enum.Font.Code, TextSize = 10,
		Text = tostring(rec.path), TextXAlignment = Enum.TextXAlignment.Left,
		TextTruncate = Enum.TextTruncate.AtEnd,
		TextColor3 = COLOR.muted,
	})

	local function paint()
		local on = autoPicks[rec.path] == true
		badge.Text = on and "AUTO" or ""
		badge.TextColor3 = on and COLOR.green or COLOR.dim
		edge.Color = on and COLOR.green or COLOR.line
		edge.Transparency = 0
	end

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
			if autoPicks[rec.path] then
				autoPicks[rec.path] = nil
			else
				autoPicks[rec.path] = true
			end
			paint()
			local n = 0
			for _ in pairs(autoPicks) do n = n + 1 end
			log(("auto buttons marked · %d"):format(n), "cyan")
			if auto.hud and auto.hud.refresh then auto.hud.refresh() end
		else
			local ok, res, why = pcall(pressButton, rec.inst)
			if ok and res then
				log("pressed · " .. tostring(rec.name), "green")
				badge.Text = "PRESSED"
				badge.TextColor3 = COLOR.green
				task.delay(0.9, function()
					if badge.Parent ~= nil then paint() end
				end)
			else
				log("press failed · " .. tostring(rec.name) .. " · " .. clip(why or res, 40), "red")
			end
		end
	end)
	card.MouseEnter:Connect(function() card.BackgroundColor3 = COLOR.raised end)
	card.MouseLeave:Connect(function() card.BackgroundColor3 = COLOR.surface end)
	return card
end

renderButtons = function()
	if not ui.guiList then return end
	ui.buttons = collectButtons()
	ui.buttonsAt = os.clock()
	local needle = tostring(ui.buttonSearch or ""):lower()
	local list = {}
	for _, rec in ipairs(ui.buttons) do
		if needle == "" then
			list[#list + 1] = rec
		else
			local hay = (tostring(rec.name) .. " " .. tostring(rec.text) .. " " .. tostring(rec.path) .. " " .. tostring(rec.screen)):lower()
			if hay:find(needle, 1, true) then list[#list + 1] = rec end
		end
	end
	for _, child in ipairs(ui.guiList:GetChildren()) do
		if child.Name == "Card" then child:Destroy() end
	end
	local shown = 0
	for index, rec in ipairs(list) do
		if index > 80 then break end
		shown = shown + 1
		addButtonCard(rec, index)
	end
	if ui.guiEmpty then
		ui.guiEmpty.Visible = shown == 0
		if #ui.buttons == 0 then
			ui.guiEmpty.Text = "No buttons in PlayerGui."
		else
			ui.guiEmpty.Text = "No button matches the search."
		end
	end
	refreshButtonsHead()
	if ui.updateGuiCanvas then task.defer(ui.updateGuiCanvas) end
end


-- ---- data tab --------------------------------------------------------------
local function pingMs()
	local ping = nil
	pcall(function() ping = LP:GetNetworkPing() end)
	if ping ~= nil then return math.floor((tonumber(ping) or 0) * 1000 + 0.5) end
	return nil
end

local function dataCard(title, height, order)
	local card = new("Frame", {
		Parent = ui.dataList, Name = "Card", LayoutOrder = order,
		Size = UDim2.fromOffset(CARD_W, height),
		BackgroundTransparency = 0, BorderSizePixel = 0,
		BackgroundColor3 = COLOR.surface,
	})
	corner(card, 8)
	stroke(card, COLOR.line, 1)
	new("TextLabel", {
		Parent = card, BackgroundTransparency = 1,
		Position = UDim2.fromOffset(12, 6),
		Size = UDim2.fromOffset(CARD_W - 24, 16),
		Font = Enum.Font.GothamSemibold, TextSize = 12,
		Text = title, TextXAlignment = Enum.TextXAlignment.Left,
		TextColor3 = COLOR.text,
	})
	return card
end

local function dataLine(card, y, width, text, tone)
	return new("TextLabel", {
		Parent = card, BackgroundTransparency = 1,
		Position = UDim2.fromOffset(12, y),
		Size = UDim2.fromOffset(width or (CARD_W - 24), 13),
		Font = Enum.Font.Code, TextSize = 10,
		Text = text or "", TextXAlignment = Enum.TextXAlignment.Left,
		TextTruncate = Enum.TextTruncate.AtEnd,
		TextColor3 = COLOR[tone or "muted"] or COLOR.muted,
	})
end

local function readGetData()
	if not ui.data or not ui.data.getResult then return end
	local result = ui.data.getResult
	local remote = findRemoteByName("RemoteFunction", "GetData")
	if not remote then
		result.Text = "GetData RemoteFunction not found in ReplicatedStorage.TFS.Remotes"
		result.TextColor3 = COLOR.amber
		return
	end
	result.Text = "invoking GetData…"
	result.TextColor3 = COLOR.muted
	task.spawn(function()
		local ok, res = pcall(fireRemote, remote, fireMemory[remote.path] or "")
		if not ui.data or ui.data.getResult ~= result then return end
		if ok then
			result.Text = tostring(res)
			result.TextColor3 = COLOR.green
			ui.getDataText = tostring(res)
			log("GetData · " .. clip(res, 60), "green")
		else
			result.Text = tostring(res)
			result.TextColor3 = COLOR.red
			log("GetData error · " .. clip(res, 60), "red")
		end
	end)
end

ensureData = function()
	if ui.dataBuilt or not ui.dataList then return end
	ui.dataBuilt = true
	local d = {}
	ui.data = d

	local net = dataCard("NETWORK", 66, 1)
	d.net1 = dataLine(net, 26)
	d.net2 = dataLine(net, 42)

	local time = dataCard("TIME CYCLE", 54, 2)
	d.time1 = dataLine(time, 26)
	d.time2 = dataLine(time, 40)

	local clues = dataCard("BYPASS CLUES", 104, 3)
	d.clue1 = dataLine(clues, 26)
	d.clue2 = dataLine(clues, 42)
	d.clue3 = dataLine(clues, 58)
	d.clue4 = dataLine(clues, 74)
	d.clue5 = dataLine(clues, 90)

	local playerCard = dataCard("PLAYER", 78, 4)
	d.player1 = dataLine(playerCard, 26)
	d.player2 = dataLine(playerCard, 42)
	d.player3 = dataLine(playerCard, 58)

	local getCard = dataCard("GET DATA", 132, 5)
	dataLine(getCard, 25, 252, "GetData RemoteFunction · returns your save", "dim")

	local readBtn = new("TextButton", {
		Parent = getCard,
		Position = UDim2.fromOffset(270, 22),
		Size = UDim2.fromOffset(52, 22),
		BackgroundTransparency = 0, BorderSizePixel = 0, AutoButtonColor = false,
		BackgroundColor3 = COLOR.cyan,
		Font = Enum.Font.GothamBold, TextSize = 9, Text = "READ",
		TextColor3 = COLOR.bg,
	})
	corner(readBtn, 6)
	readBtn.Activated:Connect(function() readGetData() end)

	local copyBtn = new("TextButton", {
		Parent = getCard,
		Position = UDim2.fromOffset(328, 22),
		Size = UDim2.fromOffset(56, 22),
		BackgroundTransparency = 0, BorderSizePixel = 0, AutoButtonColor = false,
		BackgroundColor3 = COLOR.raised,
		Font = Enum.Font.GothamSemibold, TextSize = 9, Text = "COPY",
		TextColor3 = COLOR.cyan,
	})
	corner(copyBtn, 6)
	stroke(copyBtn, COLOR.line, 1)
	copyBtn.Activated:Connect(function()
		if copyText(tostring(ui.getDataText or "")) then
			log("GetData result copied", "green")
		else
			log("nothing to copy yet", "muted")
		end
	end)

	d.getResult = new("TextLabel", {
		Parent = getCard, BackgroundTransparency = 1,
		Position = UDim2.fromOffset(12, 50),
		Size = UDim2.fromOffset(CARD_W - 24, 74),
		Font = Enum.Font.Code, TextSize = 10, Text = "",
		TextWrapped = true,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextYAlignment = Enum.TextYAlignment.Top,
		TextColor3 = COLOR.muted,
		ClipsDescendants = true,
	})
end

refreshData = function()
	if not ui.data then return end
	local d = ui.data
	local now = os.clock()

	-- network
	if d.net1 then
		local ping = pingMs()
		local streaming = nil
		pcall(function() streaming = workspace.StreamingEnabled == true end)
		local pingText = ping and ("ping ≈ %d ms"):format(ping) or "ping ?"
		local streamText = streaming == nil and "streaming ?" or (streaming and "streaming on" or "streaming off")
		d.net1.Text = pingText .. " · " .. streamText
		d.net1.TextColor3 = (ping and ping > 200) and COLOR.amber or COLOR.text
	end
	if d.net2 then
		if ui.partsCount == nil or (now - (ui.partsAt or 0)) > 5 then
			ui.partsAt = now
			local count = 0
			local ok, descs = pcall(function() return workspace:GetDescendants() end)
			if ok and descs then
				pcall(function()
					for _, part in ipairs(descs) do
						if part:IsA("BasePart") then count = count + 1 end
					end
				end)
			end
			ui.partsCount = count
		end
		local camType = "?"
		pcall(function()
			local cam = workspace.CurrentCamera
			if cam then camType = tostring(cam.CameraType):gsub("Enum.CameraType.", "") end
		end)
		d.net2.Text = ("camera %s · parts %s"):format(tostring(camType), fmt(ui.partsCount or 0))
		d.net2.TextColor3 = COLOR.muted
	end

	-- time cycle
	if d.time1 then
		local clockTime, brightness = nil, nil
		local lighting = service("Lighting")
		pcall(function() clockTime = tonumber(lighting.ClockTime) end)
		pcall(function() brightness = tonumber(lighting.Brightness) end)
		d.time1.Text = ("ClockTime %s · Brightness %s"):format(
			clockTime and tostring(math.floor(clockTime * 100 + 0.5) / 100) or "?",
			brightness and tostring(math.floor(brightness * 100 + 0.5) / 100) or "?")
		d.time1.TextColor3 = COLOR.muted
		if d.time2 then
			if clockTime ~= nil then
				if timeWatch.value == nil then
					timeWatch.value = clockTime
					timeWatch.at = now
				elseif math.abs(clockTime - timeWatch.value) > 0.05 then
					timeWatch.changed = true
					timeWatch.fixed = false
				elseif not timeWatch.changed and (now - (timeWatch.at or now)) > 3 then
					timeWatch.fixed = true
				end
			end
			if timeWatch.changed then
				d.time2.Text = "day changes (clock is moving)"
				d.time2.TextColor3 = COLOR.green
			elseif timeWatch.fixed then
				d.time2.Text = "day fixed (clock did not change)"
				d.time2.TextColor3 = COLOR.amber
			else
				d.time2.Text = "watching the clock for a change…"
				d.time2.TextColor3 = COLOR.muted
			end
		end
	end

	-- bypass clues
	if d.clue1 then
		if not hookDone then
			hookDone = true
			local text, tone = probeHook()
			hookInfo.text = text
			hookInfo.tone = tone
		end
		d.clue1.Text = "hook · " .. tostring(hookInfo.text)
		d.clue1.TextColor3 = COLOR[hookInfo.tone] or COLOR.muted
	end
	if not ui.remotes or #ui.remotes == 0 or (now - (ui.remotesAt or 0)) > 5 then
		ui.remotes = scanRemotes()
		ui.remotesAt = now
	end
	if d.clue2 then
		local fireOnly, total = 0, #ui.remotes
		for _, r in ipairs(ui.remotes) do
			if r.fireOnly then fireOnly = fireOnly + 1 end
		end
		d.clue2.Text = ("fire-only remotes · %d of %d"):format(fireOnly, total)
		d.clue2.TextColor3 = fireOnly > 0 and COLOR.amber or COLOR.muted
	end
	if d.clue3 then
		local names = {}
		for _, r in ipairs(ui.remotes) do
			if r.unreliable then names[#names + 1] = tostring(r.name) end
		end
		if #names > 0 then
			d.clue3.Text = "unreliable · " .. table.concat(names, ", ")
			d.clue3.TextColor3 = COLOR.accent
		else
			d.clue3.Text = "unreliable · none"
			d.clue3.TextColor3 = COLOR.muted
		end
	end
	if d.clue4 then
		d.clue4.Text = leaderstatsLine()
		d.clue4.TextColor3 = COLOR.muted
	end
	if d.clue5 then
		if ui.valueRes == nil or (now - (ui.valueAt or 0)) > 5 then
			ui.valueAt = now
			ui.valueRes = scanValueObjects()
		end
		local vals = ui.valueRes or {}
		if #vals == 0 then
			d.clue5.Text = "cash values · none found"
			d.clue5.TextColor3 = COLOR.muted
		else
			local parts = {}
			for i, v in ipairs(vals) do
				if i > 3 then break end
				parts[#parts + 1] = tostring(v.name) .. "=" .. tostring(v.value)
			end
			d.clue5.Text = ("cash values · %d · %s"):format(#vals, table.concat(parts, " · "))
			d.clue5.TextColor3 = COLOR.amber
		end
	end

	-- player
	if d.player1 then
		local char, _, hum = getChar()
		if hum then
			local health, maxHealth = 0, 0
			pcall(function() health = tonumber(hum.Health) or 0 end)
			pcall(function() maxHealth = tonumber(hum.MaxHealth) or 0 end)
			d.player1.Text = ("Health %s / %s · %s"):format(fmt(health), fmt(maxHealth), char and "in world" or "?")
			d.player1.TextColor3 = COLOR.text
		else
			d.player1.Text = "Health — no character"
			d.player1.TextColor3 = COLOR.muted
		end
	end
	if d.player2 then
		local _, _, hum = getChar()
		if hum then
			local walkSpeed, jumpPower = nil, nil
			pcall(function() walkSpeed = tonumber(hum.WalkSpeed) end)
			pcall(function() jumpPower = tonumber(hum.JumpPower) end)
			if jumpPower == nil then
				pcall(function() jumpPower = tonumber(hum.JumpHeight) end)
			end
			d.player2.Text = ("WalkSpeed %s · Jump %s"):format(
				walkSpeed and tostring(math.floor(walkSpeed * 100 + 0.5) / 100) or "?",
				jumpPower and tostring(math.floor(jumpPower * 100 + 0.5) / 100) or "?")
			d.player2.TextColor3 = COLOR.muted
		else
			d.player2.Text = "WalkSpeed ? · Jump ?"
			d.player2.TextColor3 = COLOR.muted
		end
	end
	if d.player3 then
		d.player3.Text = attributesLine()
		d.player3.TextColor3 = COLOR.muted
	end
end

-- ============================================================
-- 8. FIRE SHEET — fire / invoke a remote with Lua arguments
-- ============================================================
local function setSheetResult(ok, text)
	if not ui.resultLabel then return end
	ui.resultLabel.Text = tostring(text or "")
	ui.resultLabel.TextColor3 = ok and COLOR.green or COLOR.red
end

local function doBurst(r, times)
	if not r or not r.inst then
		setSheetResult(false, "remote not in memory — press RESCAN first")
		return
	end
	times = tonumber(times) or 1
	if times < 1 then times = 1 end
	local text = ui.argsBox and tostring(ui.argsBox.Text or "") or ""
	fireMemory[r.path] = text
	saveArgs()
	local isFn = r.class == "RemoteFunction"
	if isFn then times = 1 end
	if ui.resultLabel then
		ui.resultLabel.Text = isFn and "invoking…" or ("firing ×" .. tostring(times) .. "…")
		ui.resultLabel.TextColor3 = COLOR.muted
	end
	log(("%s · %s · ×%d · args %s"):format(
		isFn and "invoke" or "fire", tostring(r.name), times,
		text ~= "" and ("(" .. clip(text, 40) .. ")") or "(none)"), "cyan")
	task.spawn(function()
		local lastOk, lastMsg = true, ""
		for i = 1, times do
			local ok, res = pcall(fireRemote, r, text)
			if ok then
				lastMsg = res
			else
				lastOk = false
				lastMsg = res
				break
			end
			if i < times then task.wait() end
		end
		if ui.resultLabel then
			if lastOk then
				if isFn then
					setSheetResult(true, tostring(lastMsg))
				elseif times > 1 then
					setSheetResult(true, ("fired ×%d · %s"):format(times, os.date("%H:%M:%S")))
				else
					setSheetResult(true, "fired · " .. os.date("%H:%M:%S"))
				end
			else
				setSheetResult(false, tostring(lastMsg))
			end
		end
		if not lastOk then
			log(("error · %s · %s"):format(tostring(r.name), clip(lastMsg, 80)), "red")
		end
	end)
end

doFire = function(r, times)
	doBurst(r, times or 1)
end

openSheet = function(r)
	if not ui.sheet or not r then return end
	ui.sheetRemote = r
	if ui.sheetTag then ui.sheetTag.Text = REMOTE_TAG[r.class] or "REMOTE" end
	if ui.sheetName then ui.sheetName.Text = tostring(r.name) end
	if ui.sheetPath then ui.sheetPath.Text = tostring(r.path) end
	if ui.argsBox then ui.argsBox.Text = fireMemory[r.path] or "" end
	local isFn = r.class == "RemoteFunction"
	if ui.actionBtn then ui.actionBtn.Text = isFn and "INVOKE" or "FIRE" end
	if ui.burstBtn then ui.burstBtn.Visible = not isFn end
	if ui.resultLabel then
		if r.inst then
			ui.resultLabel.Text = isFn and "InvokeServer · returns the server reply" or "FireServer · sends the arguments to the server"
			ui.resultLabel.TextColor3 = COLOR.muted
		else
			ui.resultLabel.Text = "remote not in memory — press RESCAN"
			ui.resultLabel.TextColor3 = COLOR.amber
		end
	end
	ui.sheet.Visible = true
end

closeSheet = function()
	if ui.sheetRemote and ui.argsBox then
		fireMemory[ui.sheetRemote.path] = tostring(ui.argsBox.Text or "")
		saveArgs()
	end
	if ui.sheet then ui.sheet.Visible = false end
	ui.sheetRemote = nil
end

-- ---- session summary (api.report / copy) ------------------------------------
local function buildSummary()
	local parts = {}
	parts[#parts + 1] = "== TFS HUB SUMMARY =="
	if not ui.remotes or #ui.remotes == 0 then
		ui.remotes = scanRemotes()
		ui.remotesAt = os.clock()
	end
	local placeId = "?"
	pcall(function() placeId = tostring(game.PlaceId) end)
	parts[#parts + 1] = ("remotes · %d · place %s"):format(#ui.remotes, placeId)
	for _, r in ipairs(ui.remotes) do
		local badges = remoteBadge(r)
		parts[#parts + 1] = ("  [%s] %s%s"):format(
			REMOTE_TAG[r.class] or "REMOTE", tostring(r.path),
			badges ~= "" and ("  [" .. badges .. "]") or "")
	end
	parts[#parts + 1] = ("buttons · %d in PlayerGui"):format(#(ui.buttons or {}))
	local marked = 0
	for _ in pairs(autoPicks) do marked = marked + 1 end
	parts[#parts + 1] = ("auto marks · %d"):format(marked)
	for _, a in ipairs(autoOrder) do
		parts[#parts + 1] = ("  %s · %s · every %s · %s runs"):format(a.title, a.on and "ON" or "off", fmtInterval(a.interval), fmt(a.count))
	end
	parts[#parts + 1] = "hook · " .. tostring(hookInfo.text)
	if ui.getDataText then
		parts[#parts + 1] = "getdata · " .. clip(ui.getDataText, 300)
	end
	return table.concat(parts, "\n")
end

copyReport = function()
	local text = buildSummary()
	if copyText(text) then
		log("summary copied · " .. fmt(#text) .. " chars", "green")
	else
		log("clipboard failed — summary printed to console", "red")
		print(text)
	end
end


-- ============================================================
-- 9. HUB WINDOW — tabs, fire sheet, input, boot
-- ============================================================
setTab = function(key)
	ui.tab = key
	for k, t in pairs(ui.tabs or {}) do
		if k == key then
			t.btn.BackgroundTransparency = 0
			t.btn.BackgroundColor3 = COLOR.raised
			t.btn.TextColor3 = COLOR.cyan
		else
			t.btn.BackgroundTransparency = 1
			t.btn.TextColor3 = COLOR.muted
		end
	end
	if ui.autoView then ui.autoView.Visible = key == "auto" end
	if ui.remotesView then ui.remotesView.Visible = key == "remotes" end
	if ui.guiView then ui.guiView.Visible = key == "ui" end
	if ui.dataView then ui.dataView.Visible = key == "data" end
	if ui.loadView then ui.loadView.Visible = key == "load" end
	if ui.sheet and ui.sheet.Visible then closeSheet() end
	if key == "auto" then renderAuto() end
	if key == "remotes" then renderRemotes() end
	if key == "ui" then renderButtons() end
	if key == "data" then
		ensureData()
		refreshData()
	end
	if key == "load" then renderLoad() end
end

-- ---- LOAD tab — run the scripts we built (or any URL) ------------------------
local RAW_BASE = "https://raw.githubusercontent.com/kendrickfesser-eng/PackSteal-AI-Engine/main/"
local BUILT_SCRIPTS = {
	{ file = "TFSHub.lua", name = "TFS HUB", note = "TFS automation + remote / UI / data hub (own window)" },
	{ file = "ScriptHub.lua", name = "VPZ HUB", note = "this scanner hub — reload it from the repo" },
	{ file = "Hub.lua", name = "ANIME PACK HUB", note = "PackAI loader + Rayfield Steal window" },
	{ file = "MovementScanner.lua", name = "MOVEMENT SCANNER", note = "tests ~34 movement methods for anti-cheat snaps" },
	{ file = "OverflowCrack.lua", name = "OVERFLOW.CX", note = "flowauth loader wrapper (patched)" },
}

local loadState = { busy = false, count = 0 }

local function httpGetText(url)
	local ok, body = pcall(function() return game:HttpGet(url, true) end)
	if ok and type(body) == "string" and #body > 0 then return body end
	local req = getFn("request")
	if req then
		local okR, res = pcall(req, { Url = url, Method = "GET" })
		if okR and type(res) == "table" and type(res.Body) == "string" and #res.Body > 0 then return res.Body end
	end
	if type(http) == "table" and type(http.request) == "function" then
		local okH, res = pcall(http.request, { Url = url, Method = "GET" })
		if okH and type(res) == "table" and type(res.Body) == "string" and #res.Body > 0 then return res.Body end
	end
	return nil
end

local function setLoadStatus(text, tone)
	if not ui.loadStatus then return end
	ui.loadStatus.Text = tostring(text or "")
	ui.loadStatus.TextColor3 = COLOR[tone or "muted"] or COLOR.muted
end

runScriptFromUrl = function(url, label)
	url = tostring(url or ""):gsub("%s+$", "")
	label = tostring(label or url)
	if url == "" then
		setLoadStatus("paste a script URL first", "amber")
		return
	end
	if loadState.busy then
		setLoadStatus("already loading — wait a moment", "amber")
		return
	end
	if not (url:sub(1, 8) == "https://" or url:sub(1, 7) == "http://") then
		setLoadStatus("URL must start with https://", "amber")
		return
	end
	loadState.busy = true
	setLoadStatus("loading " .. clip(label, 40) .. "…", "amber")
	log("load · " .. clip(label, 48) .. " · " .. clip(url, 52), "cyan")
	task.spawn(function()
		local src = httpGetText(url)
		if type(src) ~= "string" or #src == 0 then
			loadState.busy = false
			setLoadStatus("download failed · " .. clip(label, 36), "red")
			log("load failed · " .. clip(label, 48), "red")
			return
		end
		local fn, err = loadstring(src, label)
		if not fn then
			loadState.busy = false
			setLoadStatus("compile error · " .. clip(err, 48), "red")
			log("compile error · " .. clip(label, 30) .. " · " .. clip(err, 50), "red")
			return
		end
		loadState.busy = false
		loadState.count = loadState.count + 1
		setLoadStatus("running " .. clip(label, 40) .. "…", "green")
		if type(GENV) == "table" then GENV.TFS_HOST = nil end
		local ok, runErr = pcall(fn)
		if ok then
			setLoadStatus("loaded · " .. clip(label, 42), "green")
			log("loaded · " .. clip(label, 48), "green")
		else
			setLoadStatus("runtime error · " .. clip(runErr, 44), "red")
			log("runtime error · " .. clip(label, 30) .. " · " .. clip(runErr, 50), "red")
		end
	end)
end

local function loadBuilt(entry)
	if not entry then return end
	runScriptFromUrl(RAW_BASE .. tostring(entry.file), tostring(entry.name))
end

renderLoad = function()
	if not ui.loadList then return end
	if ui.loadBuiltDone then return end
	ui.loadBuiltDone = true
	for index, entry in ipairs(BUILT_SCRIPTS) do
		local card = new("TextButton", {
			Parent = ui.loadList, Name = "Card", LayoutOrder = index,
			Size = UDim2.fromOffset(CARD_W, 50),
			BackgroundTransparency = 0, BorderSizePixel = 0,
			BackgroundColor3 = COLOR.surface, AutoButtonColor = false, Text = "",
		})
		corner(card, 8)
		stroke(card, COLOR.line, 1)

		new("TextLabel", {
			Parent = card, BackgroundTransparency = 1,
			Position = UDim2.fromOffset(12, 6),
			Size = UDim2.fromOffset(300, 17),
			Font = Enum.Font.GothamSemibold, TextSize = 13,
			Text = tostring(entry.name), TextXAlignment = Enum.TextXAlignment.Left,
			TextTruncate = Enum.TextTruncate.AtEnd,
			TextColor3 = COLOR.text,
		})
		new("TextLabel", {
			Parent = card, BackgroundTransparency = 1,
			Position = UDim2.fromOffset(12, 26),
			Size = UDim2.fromOffset(CARD_W - 84, 13),
			Font = Enum.Font.Code, TextSize = 10,
			Text = tostring(entry.file) .. " · " .. tostring(entry.note),
			TextXAlignment = Enum.TextXAlignment.Left,
			TextTruncate = Enum.TextTruncate.AtEnd,
			TextColor3 = COLOR.muted,
		})
		local badge = new("TextLabel", {
			Parent = card,
			AnchorPoint = Vector2.new(1, 0.5),
			Position = UDim2.new(1, -10, 0.5, 0),
			Size = UDim2.fromOffset(52, 22),
			BackgroundTransparency = 0, BorderSizePixel = 0,
			BackgroundColor3 = COLOR.raised,
			Font = Enum.Font.GothamBold, TextSize = 9, Text = "LOAD",
			TextColor3 = COLOR.cyan,
		})
		corner(badge, 6)
		stroke(badge, COLOR.line, 1)

		card.Activated:Connect(function()
			loadBuilt(entry)
		end)
		card.MouseEnter:Connect(function() card.BackgroundColor3 = COLOR.raised end)
		card.MouseLeave:Connect(function() card.BackgroundColor3 = COLOR.surface end)
	end
	if ui.updateLoadCanvas then task.defer(ui.updateLoadCanvas) end
end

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
	local root, gui, topbar
	if EMBED then
		-- hosted as the TFS tab of VPZ HUB: fill the slot under its top bar -------
		root = new("Frame", {
			Parent = HOST.slot or HOST.root, Name = "TfsView",
			Position = UDim2.fromOffset(0, 0),
			Size = UDim2.fromOffset(BASE_W, BASE_H - TOP_H - 1),
			BackgroundTransparency = 1, BorderSizePixel = 0,
			ClipsDescendants = true,
		})
		ui.root = root
		ui.gui = root

		topbar = new("Frame", {
			Parent = root, BackgroundTransparency = 1,
			Position = UDim2.fromOffset(0, 0),
			Size = UDim2.fromOffset(BASE_W, 33),
		})
		ui.topbar = topbar

		new("Frame", {
			Parent = root, BackgroundTransparency = 0, BorderSizePixel = 0,
			Position = UDim2.fromOffset(0, 32),
			Size = UDim2.new(1, 0, 0, 1),
			BackgroundColor3 = COLOR.line,
		})
	else
		gui = new("ScreenGui")
		gui.Name = "TFSHub"
		gui.ResetOnSpawn = false
		gui.IgnoreGuiInset = true
		gui.DisplayOrder = 1000001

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

		-- bubble (shown while minimized; tap to bring the window back) ----------
		local bubble = new("TextButton", {
			Parent = gui, Name = "TFSBubble",
			AnchorPoint = Vector2.new(0, 0.5),
			Position = UDim2.new(0, 8, 0.5, 0),
			Size = UDim2.fromOffset(52, 52),
			BackgroundTransparency = 0, BorderSizePixel = 0, AutoButtonColor = false,
			BackgroundColor3 = COLOR.panel,
			Font = Enum.Font.Code, TextSize = 14, Text = "TFS",
			TextColor3 = COLOR.accent,
			Visible = false,
		})
		corner(bubble, 14)
		stroke(bubble, COLOR.accent, 1)
		bubble.Activated:Connect(function() setWindowVisible(true) end)
		ui.bubble = bubble

		-- window ----------------------------------------------------------------
		root = new("Frame", {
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

		-- top bar ----------------------------------------------------------------
		topbar = new("Frame", {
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

		new("TextLabel", {
			Parent = topbar, BackgroundTransparency = 1,
			Position = UDim2.fromOffset(10, 7),
			Size = UDim2.fromOffset(42, 24),
			Font = Enum.Font.Code, TextSize = 16, Text = "TFS",
			TextXAlignment = Enum.TextXAlignment.Left,
			TextColor3 = COLOR.accent,
		})
		new("TextLabel", {
			Parent = topbar, BackgroundTransparency = 1,
			Position = UDim2.fromOffset(46, 13),
			Size = UDim2.fromOffset(24, 16),
			Font = Enum.Font.Code, TextSize = 9, Text = "HUB",
			TextXAlignment = Enum.TextXAlignment.Left,
			TextColor3 = COLOR.dim,
		})
	end

	ui.tabs = {}
	local tabDefs
	local tabY = EMBED and 3 or 7
	if EMBED then
		tabDefs = {
			{ key = "auto", label = "AUTO", x = 8, w = 42 },
			{ key = "remotes", label = "REMOTES", x = 54, w = 64 },
			{ key = "ui", label = "UI", x = 122, w = 30 },
			{ key = "data", label = "DATA", x = 156, w = 38 },
			{ key = "load", label = "LOAD", x = 198, w = 38 },
		}
	else
		tabDefs = {
			{ key = "auto", label = "AUTO", x = 68, w = 38 },
			{ key = "remotes", label = "REMOTES", x = 108, w = 60 },
			{ key = "ui", label = "UI", x = 170, w = 30 },
			{ key = "data", label = "DATA", x = 202, w = 38 },
			{ key = "load", label = "LOAD", x = 242, w = 36 },
		}
	end
	for _, def in ipairs(tabDefs) do
		local key = def.key
		local btn = new("TextButton", {
			Parent = topbar,
			Position = UDim2.fromOffset(def.x, tabY),
			Size = UDim2.fromOffset(def.w, 26),
			BackgroundTransparency = 1, BorderSizePixel = 0, AutoButtonColor = false,
			BackgroundColor3 = COLOR.raised,
			Font = Enum.Font.GothamSemibold, TextSize = 9,
			Text = def.label, TextColor3 = COLOR.muted,
		})
		corner(btn, 6)
		btn.Activated:Connect(function() setTab(key) end)
		ui.tabs[key] = { btn = btn }
	end

	local statusPill = new("TextLabel", {
		Parent = topbar,
		AnchorPoint = Vector2.new(1, 0.5),
		Position = EMBED and UDim2.new(1, -10, 0.5, 0) or UDim2.new(1, -82, 0.5, 0),
		Size = UDim2.fromOffset(54, 20),
		BackgroundTransparency = 0, BorderSizePixel = 0,
		BackgroundColor3 = COLOR.surface,
		Font = Enum.Font.Code, TextSize = 9, Text = "IDLE",
		TextColor3 = COLOR.muted,
	})
	corner(statusPill, 5)
	stroke(statusPill, COLOR.line, 1)
	ui.statusPill = statusPill

	if not EMBED then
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

		new("Frame", {
			Parent = root, BackgroundTransparency = 0, BorderSizePixel = 0,
			Position = UDim2.new(0, 0, 0, TOP_H),
			Size = UDim2.new(1, 0, 0, 1),
			BackgroundColor3 = COLOR.line,
		})
	end

	-- view helpers ---------------------------------------------------------------
	local function scrollList(parent, name, height)
		local view = new("ScrollingFrame", {
			Parent = parent, Name = name,
			BackgroundTransparency = 1, BorderSizePixel = 0,
			Position = UDim2.fromOffset(0, HEAD_H),
			Size = UDim2.fromOffset(BASE_W, height or LIST_H),
			CanvasSize = UDim2.new(0, 0, 0, 0),
			ScrollingDirection = Enum.ScrollingDirection.Y,
			ScrollBarThickness = 4, ScrollBarImageTransparency = 0.4,
			ScrollBarImageColor3 = COLOR.muted,
			ClipsDescendants = true,
		})
		local layout = new("UIListLayout", { Parent = view })
		layout.SortOrder = Enum.SortOrder.LayoutOrder
		layout.FillDirection = Enum.FillDirection.Vertical
		layout.Padding = UDim.new(0, 6)
		layout.HorizontalAlignment = Enum.HorizontalAlignment.Center
		return view, layout, autoCanvas(view, layout)
	end

	local function emptyLabel(view, text)
		return new("TextLabel", {
			Parent = view, BackgroundTransparency = 1,
			Position = UDim2.fromOffset(20, HEAD_H + 30),
			Size = UDim2.fromOffset(BASE_W - 40, 60),
			Font = Enum.Font.Gotham, TextSize = 13, TextWrapped = true,
			Text = text, TextXAlignment = Enum.TextXAlignment.Center,
			TextColor3 = COLOR.muted,
		})
	end

	-- ---- AUTO view --------------------------------------------------------------
	local autoView = new("Frame", {
		Parent = root, Visible = false, BackgroundTransparency = 1,
		Position = UDim2.fromOffset(0, BODY_Y),
		Size = UDim2.fromOffset(BASE_W, BODY_H),
	})
	ui.autoView = autoView

	new("TextLabel", {
		Parent = autoView, BackgroundTransparency = 1,
		Position = UDim2.fromOffset(12, 7),
		Size = UDim2.fromOffset(306, 14),
		Font = Enum.Font.Code, TextSize = 10, Text = "AUTO actions · toggle to run",
		TextXAlignment = Enum.TextXAlignment.Left,
		TextColor3 = COLOR.muted,
	})
	local stopAll = new("TextButton", {
		Parent = autoView,
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -10, 0, HEAD_H / 2),
		Size = UDim2.fromOffset(70, 24),
		BackgroundTransparency = 0, BorderSizePixel = 0, AutoButtonColor = false,
		BackgroundColor3 = COLOR.raised,
		Font = Enum.Font.GothamSemibold, TextSize = 9, Text = "STOP ALL",
		TextColor3 = COLOR.amber,
	})
	corner(stopAll, 6)
	stroke(stopAll, COLOR.line, 1)
	stopAll.Activated:Connect(function()
		stopAllAuto()
		log("all auto toggles off", "amber")
	end)

	local autoList, _, autoCanvasUpdate = scrollList(autoView, "AutoList")
	ui.autoList = autoList
	ui.updateAutoCanvas = autoCanvasUpdate

	-- ---- REMOTES view -----------------------------------------------------------
	local remotesView = new("Frame", {
		Parent = root, Visible = false, BackgroundTransparency = 1,
		Position = UDim2.fromOffset(0, BODY_Y),
		Size = UDim2.fromOffset(BASE_W, BODY_H),
	})
	ui.remotesView = remotesView

	ui.remotesHead = new("TextLabel", {
		Parent = remotesView, BackgroundTransparency = 1,
		Position = UDim2.fromOffset(12, 2),
		Size = UDim2.fromOffset(316, 14),
		Font = Enum.Font.Code, TextSize = 10,
		Text = "TFS remotes · 0",
		TextXAlignment = Enum.TextXAlignment.Left,
		TextTruncate = Enum.TextTruncate.AtEnd,
		TextColor3 = COLOR.text,
	})
	ui.remotesNote = new("TextLabel", {
		Parent = remotesView, BackgroundTransparency = 1,
		Position = UDim2.fromOffset(12, 15),
		Size = UDim2.fromOffset(316, 12),
		Font = Enum.Font.Code, TextSize = 9,
		Text = "tap = fire · hold = copy path",
		TextXAlignment = Enum.TextXAlignment.Left,
		TextTruncate = Enum.TextTruncate.AtEnd,
		TextColor3 = COLOR.muted,
	})

	local remotesRescan = new("TextButton", {
		Parent = remotesView,
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -10, 0, HEAD_H / 2),
		Size = UDim2.fromOffset(70, 24),
		BackgroundTransparency = 0, BorderSizePixel = 0, AutoButtonColor = false,
		BackgroundColor3 = COLOR.raised,
		Font = Enum.Font.GothamSemibold, TextSize = 9, Text = "RESCAN",
		TextColor3 = COLOR.cyan,
	})
	corner(remotesRescan, 6)
	stroke(remotesRescan, COLOR.line, 1)
	remotesRescan.Activated:Connect(function()
		remoteCache.at = 0
		renderRemotes()
		log(("remotes rescanned · %d"):format(#(ui.remotes or {})), "green")
	end)

	local remotesList, _, remotesCanvasUpdate = scrollList(remotesView, "RemotesList")
	ui.remotesList = remotesList
	ui.updateRemotesCanvas = remotesCanvasUpdate
	ui.remotesEmpty = emptyLabel(remotesView, "No TFS remotes found in ReplicatedStorage.")

	-- ---- UI view ------------------------------------------------------------------
	local guiView = new("Frame", {
		Parent = root, Visible = false, BackgroundTransparency = 1,
		Position = UDim2.fromOffset(0, BODY_Y),
		Size = UDim2.fromOffset(BASE_W, BODY_H),
	})
	ui.guiView = guiView

	local searchBox = new("TextBox", {
		Parent = guiView,
		Position = UDim2.fromOffset(10, 2),
		Size = UDim2.fromOffset(270, 24),
		BackgroundTransparency = 0, BorderSizePixel = 0,
		BackgroundColor3 = COLOR.surface,
		Font = Enum.Font.Code, TextSize = 11,
		PlaceholderText = "search buttons / paths",
		PlaceholderColor3 = COLOR.dim,
		ClearTextOnFocus = false,
		Text = "", TextColor3 = COLOR.text,
		TextXAlignment = Enum.TextXAlignment.Left,
	})
	corner(searchBox, 7)
	stroke(searchBox, COLOR.line, 1)
	searchBox:GetPropertyChangedSignal("Text"):Connect(function()
		ui.buttonSearch = tostring(searchBox.Text or "")
		if ui.tab == "ui" then renderButtons() end
	end)
	ui.searchBox = searchBox

	ui.guiCount = new("TextLabel", {
		Parent = guiView, BackgroundTransparency = 1,
		Position = UDim2.fromOffset(284, 6),
		Size = UDim2.fromOffset(54, 16),
		Font = Enum.Font.Code, TextSize = 9, Text = "0/0",
		TextXAlignment = Enum.TextXAlignment.Right,
		TextColor3 = COLOR.muted,
	})

	local guiRescan = new("TextButton", {
		Parent = guiView,
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -10, 0, HEAD_H / 2),
		Size = UDim2.fromOffset(70, 24),
		BackgroundTransparency = 0, BorderSizePixel = 0, AutoButtonColor = false,
		BackgroundColor3 = COLOR.raised,
		Font = Enum.Font.GothamSemibold, TextSize = 9, Text = "RESCAN",
		TextColor3 = COLOR.cyan,
	})
	corner(guiRescan, 6)
	stroke(guiRescan, COLOR.line, 1)
	guiRescan.Activated:Connect(function()
		ui.buttonsAt = 0
		renderButtons()
		log(("buttons rescanned · %d"):format(#(ui.buttons or {})), "green")
	end)

	local guiList, _, guiCanvasUpdate = scrollList(guiView, "GuiList")
	ui.guiList = guiList
	ui.updateGuiCanvas = guiCanvasUpdate
	ui.guiEmpty = emptyLabel(guiView, "Tap a button to press it · hold to mark AUTO.")

	-- ---- DATA view ------------------------------------------------------------------
	local dataView = new("Frame", {
		Parent = root, Visible = false, BackgroundTransparency = 1,
		Position = UDim2.fromOffset(0, BODY_Y),
		Size = UDim2.fromOffset(BASE_W, BODY_H),
	})
	ui.dataView = dataView

	new("TextLabel", {
		Parent = dataView, BackgroundTransparency = 1,
		Position = UDim2.fromOffset(12, 7),
		Size = UDim2.fromOffset(306, 14),
		Font = Enum.Font.Code, TextSize = 10, Text = "LIVE DATA · read only",
		TextXAlignment = Enum.TextXAlignment.Left,
		TextColor3 = COLOR.muted,
	})
	local dataRefresh = new("TextButton", {
		Parent = dataView,
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -10, 0, HEAD_H / 2),
		Size = UDim2.fromOffset(70, 24),
		BackgroundTransparency = 0, BorderSizePixel = 0, AutoButtonColor = false,
		BackgroundColor3 = COLOR.raised,
		Font = Enum.Font.GothamSemibold, TextSize = 9, Text = "REFRESH",
		TextColor3 = COLOR.cyan,
	})
	corner(dataRefresh, 6)
	stroke(dataRefresh, COLOR.line, 1)
	dataRefresh.Activated:Connect(function()
		ui.partsAt = 0
		ui.valueAt = 0
		refreshData()
		log("data refreshed", "cyan")
	end)

	local dataList, _, dataCanvasUpdate = scrollList(dataView, "DataList")
	ui.dataList = dataList
	ui.updateDataCanvas = dataCanvasUpdate

	-- ---- LOAD view ---------------------------------------------------------------------
	local loadView = new("Frame", {
		Parent = root, Visible = false, BackgroundTransparency = 1,
		Position = UDim2.fromOffset(0, BODY_Y),
		Size = UDim2.fromOffset(BASE_W, BODY_H),
	})
	ui.loadView = loadView

	local urlBox = new("TextBox", {
		Parent = loadView,
		Position = UDim2.fromOffset(10, 2),
		Size = UDim2.fromOffset(296, 24),
		BackgroundTransparency = 0, BorderSizePixel = 0,
		BackgroundColor3 = COLOR.surface,
		Font = Enum.Font.Code, TextSize = 11,
		PlaceholderText = "any script URL (https://…)",
		PlaceholderColor3 = COLOR.dim,
		ClearTextOnFocus = false,
		Text = "", TextColor3 = COLOR.text,
		TextXAlignment = Enum.TextXAlignment.Left,
	})
	corner(urlBox, 7)
	stroke(urlBox, COLOR.line, 1)
	ui.urlBox = urlBox

	local urlLoad = new("TextButton", {
		Parent = loadView,
		Position = UDim2.fromOffset(310, 2),
		Size = UDim2.fromOffset(100, 24),
		BackgroundTransparency = 0, BorderSizePixel = 0, AutoButtonColor = false,
		BackgroundColor3 = COLOR.cyan,
		Font = Enum.Font.GothamBold, TextSize = 10, Text = "LOAD URL",
		TextColor3 = COLOR.bg,
	})
	corner(urlLoad, 7)
	urlLoad.Activated:Connect(function()
		local url = ui.urlBox and tostring(ui.urlBox.Text or "") or ""
		runScriptFromUrl(url, "URL script")
	end)

	local loadListH = LIST_H - 22
	local loadList, _, loadCanvasUpdate = scrollList(loadView, "LoadList", loadListH)
	ui.loadList = loadList
	ui.updateLoadCanvas = loadCanvasUpdate

	ui.loadStatus = new("TextLabel", {
		Parent = loadView, BackgroundTransparency = 1,
		Position = UDim2.fromOffset(12, HEAD_H + loadListH + 4),
		Size = UDim2.fromOffset(CARD_W - 24, 16),
		Font = Enum.Font.Code, TextSize = 9,
		Text = "Built scripts from the repo · LOAD URL runs any raw script",
		TextXAlignment = Enum.TextXAlignment.Left,
		TextTruncate = Enum.TextTruncate.AtEnd,
		TextColor3 = COLOR.muted,
	})

	-- ---- log line ---------------------------------------------------------------------
	local logBar = new("Frame", {
		Parent = root, Name = "Log",
		Position = UDim2.fromOffset(10, LOG_Y),
		Size = UDim2.fromOffset(BASE_W - 20, LOG_H),
		BackgroundTransparency = 0, BorderSizePixel = 0,
		BackgroundColor3 = COLOR.panel,
		ClipsDescendants = true,
	})
	corner(logBar, 8)
	stroke(logBar, COLOR.line, 1)
	local logDot = new("Frame", {
		Parent = logBar,
		Position = UDim2.fromOffset(10, 9),
		Size = UDim2.fromOffset(6, 6),
		BackgroundTransparency = 0, BorderSizePixel = 0,
		BackgroundColor3 = COLOR.dim,
	})
	corner(logDot, 3)
	ui.logDot = logDot
	ui.logLabel = new("TextLabel", {
		Parent = logBar, BackgroundTransparency = 1,
		Position = UDim2.fromOffset(22, 4),
		Size = UDim2.fromOffset(BASE_W - 20 - 32, 16),
		Font = Enum.Font.Code, TextSize = 10, Text = "TFS HUB",
		TextXAlignment = Enum.TextXAlignment.Left,
		TextTruncate = Enum.TextTruncate.AtEnd,
		TextColor3 = COLOR.muted,
	})

	-- ---- fire sheet (covers everything below the top bar) --------------------------------
	local sheet = new("Frame", {
		Parent = root, Name = "Sheet", Visible = false,
		Position = UDim2.fromOffset(0, SHEET_Y),
		Size = UDim2.new(1, 0, 1, SHEET_H_OFF),
		BackgroundTransparency = 0, BorderSizePixel = 0,
		BackgroundColor3 = COLOR.bg,
		ClipsDescendants = true,
	})
	ui.sheet = sheet

	local sheetTag = new("TextLabel", {
		Parent = sheet,
		Position = UDim2.fromOffset(12, 12),
		Size = UDim2.fromOffset(56, 16),
		BackgroundTransparency = 0, BorderSizePixel = 0,
		BackgroundColor3 = COLOR.raised,
		Font = Enum.Font.Code, TextSize = 9, Text = "REMOTE",
		TextColor3 = COLOR.cyan,
	})
	corner(sheetTag, 4)
	ui.sheetTag = sheetTag

	ui.sheetName = new("TextLabel", {
		Parent = sheet, BackgroundTransparency = 1,
		Position = UDim2.fromOffset(76, 6),
		Size = UDim2.fromOffset(268, 22),
		Font = Enum.Font.GothamSemibold, TextSize = 14, Text = "",
		TextXAlignment = Enum.TextXAlignment.Left,
		TextTruncate = Enum.TextTruncate.AtEnd,
		TextColor3 = COLOR.text,
	})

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

	ui.sheetPath = new("TextLabel", {
		Parent = sheet, BackgroundTransparency = 1,
		Position = UDim2.fromOffset(12, 30),
		Size = UDim2.fromOffset(340, 14),
		Font = Enum.Font.Code, TextSize = 10, Text = "",
		TextXAlignment = Enum.TextXAlignment.Left,
		TextTruncate = Enum.TextTruncate.AtEnd,
		TextColor3 = COLOR.muted,
	})

	new("TextLabel", {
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
		Size = UDim2.fromOffset(160, 40),
		BackgroundTransparency = 0, BorderSizePixel = 0, AutoButtonColor = false,
		BackgroundColor3 = COLOR.cyan,
		Font = Enum.Font.GothamBold, TextSize = 12, Text = "FIRE",
		TextColor3 = COLOR.bg,
	})
	corner(actionBtn, 8)
	actionBtn.Activated:Connect(function()
		doFire(ui.sheetRemote, 1)
	end)
	ui.actionBtn = actionBtn

	local burstBtn = new("TextButton", {
		Parent = sheet,
		Position = UDim2.fromOffset(182, 192),
		Size = UDim2.fromOffset(70, 40),
		BackgroundTransparency = 0, BorderSizePixel = 0, AutoButtonColor = false,
		BackgroundColor3 = COLOR.accent,
		Font = Enum.Font.GothamBold, TextSize = 12, Text = "×10",
		TextColor3 = COLOR.bg,
	})
	corner(burstBtn, 8)
	burstBtn.Activated:Connect(function()
		doFire(ui.sheetRemote, 10)
	end)
	ui.burstBtn = burstBtn

	local clearBtn = new("TextButton", {
		Parent = sheet,
		Position = UDim2.fromOffset(262, 192),
		Size = UDim2.fromOffset(146, 40),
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
			saveArgs()
			pcall(function() ui.argsBox:CaptureFocus() end)
		end
	end)

	ui.resultLabel = new("TextLabel", {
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

	new("TextLabel", {
		Parent = sheet, BackgroundTransparency = 1,
		Position = UDim2.fromOffset(12, 372),
		Size = UDim2.fromOffset(396, 14),
		Font = Enum.Font.Code, TextSize = 9,
		Text = "FIRE = FireServer · ×10 = burst · hold a card to copy its path",
		TextXAlignment = Enum.TextXAlignment.Left,
		TextTruncate = Enum.TextTruncate.AtEnd,
		TextColor3 = COLOR.dim,
	})

	setTab("auto")
	if EMBED then
		if type(HOST.mounted) == "function" then pcall(HOST.mounted, root) end
	else
		setWindowVisible(true)
	end
end

-- ---- input ---------------------------------------------------------------------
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
	if not game:IsLoaded() then game.Loaded:Wait() end

	if EMBED then
		-- hosted inside VPZ HUB's TFS tab: build into the slot it handed over ------
		loadArgs()
		buildUI()
		startAutoScheduler()

		ui.remotes = scanRemotes()
		ui.remotesAt = os.clock()
		refreshRemotesHead()

		task.spawn(function()
			while ui.gui ~= nil and ui.gui.Parent ~= nil do
				local now = os.clock()
				if ui.tab == "data" and ui.data and now >= (ui.dataNext or 0) then
					ui.dataNext = now + 1
					refreshData()
				end
				task.wait(0.2)
			end
		end)

		setStatus("READY", "green")
		log(("TFS tab ready · %d remotes found"):format(#(ui.remotes or {})), "green")
		if type(HOST) == "table" then
			HOST.stop = function()
				for _, a in ipairs(autoOrder) do
					a.on = false
					a.busy = false
				end
				ui.gui = nil
			end
		end
		return
	end

	local previous = GENV[GENV_KEY]
	if type(previous) == "table" and type(previous.destroy) == "function" then
		pcall(previous.destroy)
	end

	loadArgs()
	buildUI()
	fitWindow()
	startInput()
	startAutoScheduler()

	ui.remotes = scanRemotes()
	ui.remotesAt = os.clock()
	refreshRemotesHead()

	task.spawn(function()
		while ui.gui ~= nil and ui.gui.Parent ~= nil do
			local now = os.clock()
			if ui.tab == "data" and ui.data and now >= (ui.dataNext or 0) then
				ui.dataNext = now + 1
				refreshData()
			end
			task.wait(0.2)
		end
	end)

	api = {
		show = function() setWindowVisible(true) end,
		hide = function() setWindowVisible(false) end,
		toggle = function()
			if ui.root then setWindowVisible(not (ui.root.Visible == true)) end
		end,
		rescan = function()
			remoteCache.at = 0
			ui.remotes = scanRemotes()
			ui.remotesAt = os.clock()
			refreshRemotesHead()
			if ui.tab == "remotes" then renderRemotes() end
			if ui.tab == "ui" then renderButtons() end
			log(("rescanned · %d remotes"):format(#(ui.remotes or {})), "green")
		end,
		report = function() return buildSummary() end,
		destroy = function() destroyHub() end,
	}
	GENV[GENV_KEY] = api

	setStatus("READY", "green")
	log(("TFS HUB ready · %d remotes found"):format(#(ui.remotes or {})), "green")
end

boot()
