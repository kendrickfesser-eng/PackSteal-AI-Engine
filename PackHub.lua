--[[
	PACK HUB — game tab for the anime pack game (Roblox executor script)
	===================================================================
	Built from the VPZ BYPASS scan + the PackAI engine knowledge of the game:
	  • Workspace.Plots.<n>.PlotModel — SpawnPoint, PlacedPacks, Treadmil,
	    UpgradeFence, LuckBoostMachine, Chest, Giftbox, HatcheryModel
	  • Workspace.Game.Packs.Stage1..10 — SpawnedPacks, Enemy, Hitbox
	  • ReplicatedStorage.Remotes.* — Packs (PlaceOwned, Merge, EquipBest …),
	    Trade (Offer/Accept), Daily.Claim, FreeGift.Claim, Offline.Claim,
	    Index.ClaimReward, Economy.SellHeld, Treadmill.AutoTap/Upgrade/Boost,
	    Rebirth.Request, Summon.Roll, Tools, Auras, Dogs, Coaches, FX.* …
	  • leaderstats: Cash · Speed · Money/s (StringValue)

	Hosted by ScriptHub.lua (SCANNER · BYPASS · SEND · PACK) as the PACK tab —
	it reads getgenv().PACK_HOST = { slot, root, mounted } and mounts into
	that slot. Standalone it opens its own 420x440 window.

	Sub-tabs inside PACK:
	  STEAL  — toggle switches (green ON / gray OFF): auto steal (best luck
	           pack → speed check → treadmill + 2x train if too slow for the
	           pack's NPC → steal prompt → carry → home → place), auto sell,
	           auto claim, treadmill autotap, equip best, auto rebirth,
	           anti-AFK, auto load, auto equip best, auto scan, auto snap
	           test, auto train, buy best trail + best coach.
	  PACKS  — scans every zone (stream request), lists packs by luck score,
	           marks the best luck pack, tap a row to steal it once.
	  INV    — opens the game inventory by itself, reads every unit / gear /
	           item / aura / pack tile, selects the top ones to read their
	           real stats (size · damage · health · money/s · mutated) and
	           shows one card per item going down the list.
	  RANK   — ranks the best things across every category with a smart
	           score (rarity + mutated + damage + money/s + health + size +
	           boost); tap a card to equip it, hold to copy.
	  MOVE   — pure walking with the game's own Humanoid:MoveTo and your real
	           speed (no CFrame / no WalkSpeed writes) · too slow for the
	           NPC → treadmill until fast enough · snap test stays.
	  REMOTES— game remotes, searchable, fire sheet with saved arguments.
	  UI     — PlayerGui buttons: tap to press, hold to copy path.
	  DASH   — live dashboard of everything it is doing + issues + COPY report.

	Anti-cheat safe: verified CFrame hops within the measured safe step and
	rate budget, snap-back detection lowers the pace, blocked hops sidestep
	then walk with the game's own WalkSpeed. Nothing writes WalkSpeed.
]]

-- ============================================================
-- 1. LOOK
-- ============================================================
local COLOR = {
	bg = Color3.fromRGB(10, 12, 16),
	panel = Color3.fromRGB(14, 17, 22),
	surface = Color3.fromRGB(18, 22, 28),
	raised = Color3.fromRGB(26, 31, 40),
	line = Color3.fromRGB(34, 40, 50),
	text = Color3.fromRGB(232, 238, 246),
	muted = Color3.fromRGB(128, 142, 156),
	dim = Color3.fromRGB(84, 96, 110),
	green = Color3.fromRGB(96, 240, 156),
	cyan = Color3.fromRGB(86, 142, 255),
	amber = Color3.fromRGB(255, 206, 100),
	red = Color3.fromRGB(255, 110, 120),
	violet = Color3.fromRGB(160, 118, 255),
	accent = Color3.fromRGB(138, 122, 255),
	off = Color3.fromRGB(64, 72, 84),
}

local BASE_W = 420
local BASE_H = 440
local TOP_H = 40
local FOOT = 8
local LOG_H = 24
local HEAD_H = 28
local CARD_W = 400
local ARGS_FILE = "pack_hub_args.txt"
local FLAGS_FILE = "pack_hub_flags.txt"
local LOADER_URL = "https://raw.githubusercontent.com/kendrickfesser-eng/PackSteal-AI-Engine/main/ScriptHub.lua"
local GENV_KEY = "PACK"

local HOST = nil
do
	local shared = nil
	if type(getgenv) == "function" then
		local ok, got = pcall(getgenv)
		if ok and type(got) == "table" then shared = got end
	end
	if shared == nil then shared = _G end
	if type(shared.PACK_HOST) == "table" then HOST = shared.PACK_HOST end
end
local EMBED = HOST ~= nil

local BODY_Y = EMBED and 33 or 74
local LOG_Y = EMBED and 367 or (BASE_H - FOOT - LOG_H)
local BODY_H = LOG_Y - BODY_Y - 4
local LIST_H = BODY_H - HEAD_H
local SHEET_Y = EMBED and 0 or (TOP_H + 1)
local SHEET_H_OFF = EMBED and 0 or -(TOP_H + 1)

-- ============================================================
-- 2. ENVIRONMENT
-- ============================================================
local function getEnv()
	if type(getgenv) == "function" then
		local ok, shared = pcall(getgenv)
		if ok and type(shared) == "table" then return shared end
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
local RunService = service("RunService")
local LP = Players.LocalPlayer

local function fmt(n)
	local s = tostring(math.floor(tonumber(n) or 0))
	local out = s:reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "")
	return out
end

local function clip(text, n)
	local s = tostring(text or "")
	n = n or 60
	if #s > n then s = s:sub(1, n) .. "…" end
	return s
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

local function getHRP()
	local ok, char = pcall(function() return LP and LP.Character end)
	if not ok or not char then return nil end
	local hrp = nil
	pcall(function() hrp = char:FindFirstChild("HumanoidRootPart") end)
	return hrp
end

local function getHum()
	local ok, char = pcall(function() return LP and LP.Character end)
	if not ok or not char then return nil end
	local hum = nil
	pcall(function() hum = char:FindFirstChildOfClass("Humanoid") end)
	return hum
end

local function getChar()
	local ok, char = pcall(function() return LP and LP.Character end)
	if not ok then char = nil end
	return char, getHRP(), getHum()
end

-- ============================================================
-- 3. GAME KNOWLEDGE — remotes, packs, luck, base, carry
-- ============================================================
local REMOTE_TAG = {
	RemoteEvent = "EVENT",
	RemoteFunction = "FUNC",
	UnreliableRemoteEvent = "UNREL",
}

local CORE_REMOTES = {
	"Packs.PlaceOwned", "Packs.OpenOwned", "Packs.Merge", "Packs.CarryAction",
	"Packs.Equip", "Packs.EquipBest",
	"Tools.EquipWeapon", "Tools.RequestEquip",
	"Christmas.DropGift", "Christmas.OpenGift", "Christmas.Delivered",
	"FX.PackGrab", "Economy.SellHeld", "Rebirth.Request",
	"FreeGift.Claim", "Daily.Claim", "Index.ClaimReward", "Offline.Claim",
	"Treadmill.AutoTap", "Treadmill.Upgrade", "Treadmill.Boost",
	"Trade.Offer", "Trade.Accept", "Trade.Request", "Trade.RequestUpdate",
	"Summon.Roll", "Perks.Roll", "Perks.Decline", "Grades.Roll", "Traits.Roll",
	"Economy.SellInventory", "Economy.SellItems", "Economy.SetLocked",
	"Auras.Purchase", "Auras.Equip", "Dogs.Equip", "Coaches.Equip",
	"Craft.Spin", "Craft.SpinAll", "Monetization.GiftMultiplierCandidates",
	"Monetization.GiftCandidates", "Codes.Redeem",
}
local CORE_SET = {}
for _, p in ipairs(CORE_REMOTES) do CORE_SET[p:lower()] = true end

local RARITY_RANK = {
	Common = 1, Uncommon = 2, Rare = 3, Epic = 4, Legendary = 5, Exclusive = 6,
	Supreme = 7, Mythical = 8, Immortal = 9, Godlike = 10, Divinity = 11,
	Absolute = 12, Primordial = 13, Eternal = 14, Omniversal = 15,
	["Above All"] = 16, ["???"] = 17,
}
local MUTATION_SCORE = {
	Gold = 20, Diamond = 30, Emerald = 35, Glitched = 45, Cursed = 50,
	Demonic = 60, Permafrost = 70, Transcendent = 90,
}
local LUCK_ATTRS = {
	"Luck", "LuckValue", "LuckMultiplier", "Multiplier", "LuckScore",
	"Power", "Value", "BaseLuck", "Chance", "DropChance",
}
local OWNER_ATTRS = {
	"HatcheryOwner", "OwnerId", "OwnerUserId", "PlacementIntroOwnerUserId",
	"Owner", "PlayerId", "UserId", "OwnerName", "PlayerName", "ClaimedBy",
}
local CARRY_ATTRS = { "Stealing", "Carrying", "CarryingPack", "HoldingPack", "IsCarrying", "Holding" }

local function resolvePath(root, path)
	if not root then return nil end
	local cur = root
	for seg in string.gmatch(tostring(path or ""), "[^%.]+") do
		if not cur then return nil end
		local ok, child = pcall(function() return cur:FindFirstChild(seg) end)
		cur = ok and child or nil
	end
	return cur
end

local function isRemoteClass(inst)
	local ok, class = pcall(function() return inst.ClassName end)
	return ok and class ~= nil and REMOTE_TAG[class] ~= nil
end

local function coreRemote(path)
	local inst = resolvePath(service("ReplicatedStorage"), "Remotes." .. tostring(path))
	if inst and isRemoteClass(inst) then return inst end
	return nil
end

local remoteCache = { at = 0, list = {}, byName = {} }

local function allRemotes()
	local now = os.clock()
	if now - remoteCache.at < 4 and #remoteCache.list > 0 then return remoteCache.list end
	remoteCache.at = now
	remoteCache.list = {}
	remoteCache.byName = {}
	local rs = service("ReplicatedStorage")
	local folder = nil
	pcall(function() folder = rs:FindFirstChild("Remotes") end)
	local root = folder or rs
	local ok, descs = pcall(function() return root:GetDescendants() end)
	if not ok or not descs then return remoteCache.list end
	local prefix = folder and (tostring(folder.Name) .. ".") or ""
	for _, inst in ipairs(descs) do
		local okC, class = pcall(function() return inst.ClassName end)
		if okC and class and REMOTE_TAG[class] then
			local name = "?"
			pcall(function() name = tostring(inst.Name) end)
			local fp = fullPath(inst)
			local short = fp
			if folder then
				local i = fp:find("Remotes.", 1, true)
				if i then short = fp:sub(i + 8) end
			end
			local listeners = nil
			local getConn = getFn("getconnections")
			if getConn then
				pcall(function()
					local sig = nil
					if class == "RemoteEvent" or class == "UnreliableRemoteEvent" then sig = inst.OnClientEvent
					elseif class == "RemoteFunction" then sig = inst.OnClientInvoke end
					if sig then
						local conns = getConn(sig)
						if type(conns) == "table" then listeners = #conns end
					end
				end)
			end
			local rec = {
				inst = inst, class = class, name = name, path = fp, short = short,
				folder = folder ~= nil, core = CORE_SET[tostring(short):lower()] == true,
				listeners = listeners, unreliable = class == "UnreliableRemoteEvent",
				fireOnly = listeners == 0,
			}
			remoteCache.list[#remoteCache.list + 1] = rec
			remoteCache.byName[tostring(name):lower()] = rec
		end
	end
	table.sort(remoteCache.list, function(a, b)
		if a.core ~= b.core then return a.core == true end
		if a.unreliable ~= b.unreliable then return a.unreliable == true end
		if a.class ~= b.class then return tostring(a.class) < tostring(b.class) end
		return tostring(a.short) < tostring(b.short)
	end)
	return remoteCache.list
end

local function findRemote(path)
	local direct = coreRemote(path)
	if direct then
		local name, short = "?", tostring(path)
		pcall(function() name = tostring(direct.Name) end)
		return direct, short, name
	end
	local last = tostring(path):match("([^%.]+)$") or tostring(path)
	for _, r in ipairs(allRemotes()) do
		if tostring(r.name):lower() == last:lower() then
			return r.inst, r.short, r.name
		end
	end
	return nil, nil, nil
end

-- ---- pack config + luck ------------------------------------------------------
local packConfig = nil
local packConfigTried = false

local function getPacksConfig()
	if packConfigTried then return packConfig end
	packConfigTried = true
	local ok, mod = pcall(function()
		local shared = service("ReplicatedStorage"):FindFirstChild("Shared")
		local cfgs = shared and shared:FindFirstChild("Configs")
		local module = cfgs and cfgs:FindFirstChild("PacksConfig")
		return module and require(module) or nil
	end)
	if ok and type(mod) == "table" then packConfig = mod end
	return packConfig
end

local function configLuck(packName)
	local cfg = getPacksConfig()
	if type(cfg) ~= "table" or type(packName) ~= "string" then return nil end
	local lowerName = packName:lower()
	local function numberFrom(tbl)
		if type(tbl) ~= "table" then return nil end
		for _, key in ipairs({ "Luck", "LuckValue", "LuckMultiplier", "BaseLuck", "Multiplier", "LuckScore", "Value", "DropChance" }) do
			local v = tbl[key]
			if type(v) == "number" and v > 0 then return v end
		end
		return nil
	end
	for _, tableName in ipairs({ "Luck", "LuckStats", "PackLuck", "PackStats", "Packs" }) do
		local t = cfg[tableName]
		if type(t) == "table" then
			local direct = numberFrom(t[packName]) or numberFrom(t[lowerName])
			if direct then return direct, tableName end
			for k, v in pairs(t) do
				if type(k) == "string" and k:lower() == lowerName then
					local found = numberFrom(v)
					if found then return found, tableName end
				end
			end
		end
	end
	local flat = numberFrom(cfg)
	if flat then return flat, "root" end
	return nil
end

local function packLuckOf(model, packName)
	for _, attr in ipairs(LUCK_ATTRS) do
		local ok, v = pcall(function() return model:GetAttribute(attr) end)
		if ok and type(v) == "number" and v > 0 then return v, "attr:" .. attr end
	end
	local fromCfg, tableName = configLuck(packName or "?")
	if fromCfg then return fromCfg, "config:" .. tostring(tableName) end
	local rarity, mutation = nil, nil
	pcall(function() rarity = model:GetAttribute("Rarity") or model:GetAttribute("HatcheryRarity") end)
	pcall(function() mutation = model:GetAttribute("Mutation") end)
	local rank = RARITY_RANK[tostring(rarity or "")] or 0
	local mutScore = MUTATION_SCORE[tostring(mutation or "")] or 0
	if rank > 0 or mutScore > 0 then return rank + mutScore / 20, "derived" end
	return nil, "none"
end

local function stageNumber(name)
	local n = tostring(name or ""):match("%d+")
	return tonumber(n) or 0
end

local function packScore(entry)
	if not entry then return 0 end
	local luck = entry.luck or 0
	local stage = stageNumber(entry.stage)
	local score = luck * 1e6 * (1 + stage * 0.02)
		+ (entry.rarityRank or 0) * 1e4
		+ (entry.mutationScore or 0) * 1e3
		+ (entry.weight or 0) * 10
	if entry.placed then score = score - 2e5 end
	-- zone packs (Workspace.Game.Packs) are the real steal targets; plot units come after
	if entry.inZone then score = score + 1e9 end
	if entry.inPlot and not entry.inZone then score = score - 1e8 end
	return score
end

-- ---- pack model helpers ------------------------------------------------------
local function positionOf(inst)
	local ok, pos = pcall(function()
		if inst:IsA("BasePart") then return inst.Position end
		if inst:IsA("Model") then
			if inst.PrimaryPart then return inst.PrimaryPart.Position end
			local okP, cf = pcall(function() return inst:GetPivot() end)
			if okP and cf then return cf.Position end
		end
		local part = inst:FindFirstChildWhichIsA("BasePart", true)
		return part and part.Position or nil
	end)
	if ok and pos then return pos end
	return nil
end

local function promptText(d)
	local action, object = "", ""
	pcall(function() action = tostring(d.ActionText or "") end)
	pcall(function() object = tostring(d.ObjectText or "") end)
	return (action .. " " .. object .. " " .. tostring(d.Name)):lower()
end

local function stealPromptOf(model, nearPos)
	local found = nil
	if not model then return nil end
	pcall(function()
		for _, d in ipairs(model:GetDescendants()) do
			if d:IsA("ProximityPrompt") then
				local text = promptText(d)
				if text:find("steal", 1, true) or text:find("grab", 1, true)
					or text:find("take", 1, true) or text:find("pick", 1, true) then
					found = d
					return
				end
			end
		end
	end)
	if found or not nearPos then return found end
	-- zone packs keep their prompt on the stage hitbox, not under the pack: look around the pack
	local best, bestDist = nil, 26
	local scopes = {}
	pcall(function()
		local cur = model
		for _ = 1, 3 do
			if cur and cur.Parent then
				cur = cur.Parent
				scopes[#scopes + 1] = cur
			end
		end
	end)
	for _, scope in ipairs(scopes) do
		pcall(function()
			for _, d in ipairs(scope:GetDescendants()) do
				if d:IsA("ProximityPrompt") and d.Parent then
					local text = promptText(d)
					if text:find("steal", 1, true) or text:find("grab", 1, true)
						or text:find("take", 1, true) or text:find("pick", 1, true) then
						local p = d.Parent
						local ppos = nil
						local depth = 0
						while p and depth < 3 do
							if p:IsA("BasePart") then ppos = p.Position; break end
							if p:IsA("Attachment") then ppos = p.WorldPosition; break end
							p = p.Parent
							depth = depth + 1
						end
						if ppos then
							local dist = (ppos - nearPos).Magnitude
							if dist < bestDist then best, bestDist = d, dist end
						end
					end
				end
			end
		end)
		if best then break end
	end
	return best or found
end

-- where the prompt actually sits (the part you have to stand next to)
local function promptAnchor(prompt)
	if not prompt then return nil end
	local pos = nil
	pcall(function()
		local p = prompt.Parent
		local depth = 0
		while p and depth < 3 do
			if p:IsA("BasePart") then pos = p.Position; break end
			if p:IsA("Attachment") then pos = p.WorldPosition; break end
			p = p.Parent
			depth = depth + 1
		end
	end)
	return pos
end

local function stageOf(model)
	local cur = model
	local depth = 0
	while cur and cur ~= workspace and depth < 8 do
		local ok, n = pcall(function() return tostring(cur.Name):lower() end)
		if ok and (n:find("stage", 1, true) or n:find("zone", 1, true)) then
			return tostring(cur.Name)
		end
		cur = cur.Parent
		depth = depth + 1
	end
	local attr = nil
	pcall(function() attr = model:GetAttribute("Pack") or model:GetAttribute("Stage") end)
	if attr ~= nil then return tostring(attr) end
	return nil
end

local function isPlacedAncestor(model)
	local cur = model
	local depth = 0
	while cur and cur ~= workspace and depth < 6 do
		local ok, n = pcall(function() return tostring(cur.Name):lower() end)
		if ok and n:find("placedpacks", 1, true) then return true end
		cur = cur.Parent
		depth = depth + 1
	end
	return false
end

local function isCarrying()
	for _, name in ipairs(CARRY_ATTRS) do
		local ok, v = pcall(function() return LP:GetAttribute(name) end)
		if ok and v == true then return true, name end
	end
	local found, foundName = false, nil
	pcall(function()
		for k, v in pairs(LP:GetAttributes()) do
			local key = tostring(k):lower()
			if type(v) == "boolean" and (key:find("steal", 1, true) or key:find("carry", 1, true) or key:find("hold", 1, true)) then
				if v == true then found = true; foundName = tostring(k); break end
			end
		end
	end)
	if found then return true, "attr:" .. tostring(foundName) end
	return false, "none"
end

-- ---- own base (positive ownership evidence only) ----------------------------
local baseCache = { at = 0, base = nil }

local function plotSpot(plot)
	local best, bestScore = nil, -math.huge
	pcall(function()
		for _, d in ipairs(plot:GetDescendants()) do
			if d:IsA("BasePart") and d.Parent then
				local n = tostring(d.Name):lower()
				local score = 0
				if n:find("spawn", 1, true) then score = score + 50 end
				if n:find("base", 1, true) then score = score + 40 end
				if n:find("plot", 1, true) then score = score + 30 end
				if n:find("center", 1, true) or n:find("centre", 1, true) then score = score + 25 end
				if n:find("pad", 1, true) or n:find("slot", 1, true) then score = score + 10 end
				score = score + math.clamp(d.Size.X * d.Size.Z / 400, 0, 20)
				if score > bestScore then bestScore = score; best = d end
			end
		end
	end)
	local pos = best and best.Position or positionOf(plot)
	local slots = {}
	pcall(function()
		for _, d in ipairs(plot:GetDescendants()) do
			if d:IsA("BasePart") and d.Parent then
				local n = tostring(d.Name):lower()
				local isSlot = false
				pcall(function()
					isSlot = d:GetAttribute("SlotIndex") ~= nil or d:GetAttribute("PlacementSlot") ~= nil
				end)
				if isSlot or n:find("slot", 1, true) or n:find("pad", 1, true) or n:find("plinth", 1, true) then
					local occupied = false
					for _, c in ipairs(d:GetChildren()) do
						local okP, attr = pcall(function() return c:GetAttribute("PackId") end)
						if okP and attr ~= nil then occupied = true; break end
					end
					slots[#slots + 1] = { position = d.Position, index = d:GetAttribute("SlotIndex"), occupied = occupied }
				end
			end
		end
	end)
	table.sort(slots, function(a, b) return (tonumber(a.index) or 999) < (tonumber(b.index) or 999) end)
	return pos, slots
end

local function spawnPointPos()
	local sp = nil
	pcall(function()
		local j = workspace:FindFirstChild("JoinSpawn")
		if j then sp = j end
	end)
	if not sp then
		pcall(function()
			for _, c in ipairs(workspace:GetChildren()) do
				if c:IsA("SpawnLocation") then sp = c; break end
			end
		end)
	end
	if sp then
		local ok, pos = pcall(function() return sp.Position end)
		if ok and pos then return pos, sp end
	end
	return nil, nil
end

local function findOwnBase()
	local myId = LP and tostring(LP.UserId) or ""
	local myName = LP and tostring(LP.Name or ""):lower() or ""
	local myDisplay = LP and tostring(LP.DisplayName or ""):lower() or ""
	local best, bestConf, bestWhy = nil, 0, nil
	local plots = workspace:FindFirstChild("Plots")
	if plots then
		pcall(function()
			for _, plot in ipairs(plots:GetChildren()) do
				local conf, why = 0, nil
				local function bump(c, w)
					if c > conf then conf, why = c, w end
				end
				local checked = 0
				for _, d in ipairs(plot:GetDescendants()) do
					checked = checked + 1
					if checked % 400 == 0 then task.wait() end
					if d.Parent then
						for _, attr in ipairs(OWNER_ATTRS) do
							local okA, v = pcall(function() return d:GetAttribute(attr) end)
							if okA and v ~= nil then
								local s = tostring(v)
								local ls = s:lower()
								if s == myId then bump(1.0, "attr:" .. attr)
								elseif ls == myName or ls == myDisplay then bump(0.9, "attr:" .. attr .. "@name")
								elseif myId ~= "" and s:find(myId, 1, true) then bump(0.8, "attr:" .. attr .. "@id") end
							end
						end
						pcall(function()
							if d:IsA("StringValue") or d:IsA("IntValue") or d:IsA("NumberValue") then
								local s = tostring(d.Value)
								if s == myId then bump(0.85, "value:" .. d.Name)
								elseif s:lower() == myName or s:lower() == myDisplay then bump(0.8, "value:" .. d.Name) end
							elseif d:IsA("ObjectValue") then
								if d.Value == LP then bump(1.0, "objectvalue:" .. d.Name) end
							elseif d:IsA("TextLabel") then
								local t = tostring(d.Text or ""):lower()
								if (myName ~= "" and t:find(myName, 1, true)) or (myDisplay ~= "" and t:find(myDisplay, 1, true)) then
									bump(0.8, "text:" .. d.Name)
								end
							end
							if d:IsA("Model") and d:GetAttribute("PackId") ~= nil then
								for _, attr in ipairs(OWNER_ATTRS) do
									local okA, v = pcall(function() return d:GetAttribute(attr) end)
									if okA and v ~= nil and tostring(v) == myId then bump(0.95, "ownPack") end
								end
							end
						end)
						if myName ~= "" and tostring(d.Name):lower() == myName then bump(0.9, "name:" .. d.Name) end
					end
				end
				if conf >= 0.7 and conf > bestConf then
					bestConf, best, bestWhy = conf, plot, why
				end
			end
		end)
	end
	if best then
		local pos, slots = plotSpot(best)
		local pname = "?"
		pcall(function() pname = tostring(best.Name) end)
		return { plot = best, name = pname, position = pos, strategy = "owner:" .. tostring(bestWhy), confidence = bestConf, slots = slots or {} }
	end
	local spPos, spInst = spawnPointPos()
	if spPos then
		return { plot = nil, name = "spawn", position = spPos, strategy = "spawn_fallback", confidence = 0.5, slots = {}, spawn = spInst }
	end
	return nil
end

local function ownBase(force)
	local now = os.clock()
	if not force and baseCache.base and now - baseCache.at < 4 then return baseCache.base end
	local b = findOwnBase()
	baseCache.base = b
	baseCache.at = now
	return b
end

-- ---- pack scan ----------------------------------------------------------------
local function validatePack(model, ownPlot)
	if not model or not model.Parent then return nil end
	if ownPlot then
		local okD, isDesc = pcall(function() return model:IsDescendantOf(ownPlot) end)
		if okD and isDesc then return nil end
	end
	local pos = positionOf(model)
	if not pos then return nil end
	local id = nil
	pcall(function() id = model:GetAttribute("PackId") or model:GetAttribute("PackUID") end)
	local prompt = stealPromptOf(model, pos)
	local tagged = false
	pcall(function()
		local cs = service("CollectionService")
		for _, tag in ipairs({ "SpawnedPack", "PlacedPack", "Pack", "Stealable" }) do
			if cs:HasTag(model, tag) then tagged = true; break end
		end
	end)
	if id == nil and not tagged and not prompt then return nil end
	local name = "?"
	pcall(function() name = tostring(model.Name) end)
	local rarity, mutation, weight = nil, nil, 0
	pcall(function() rarity = model:GetAttribute("Rarity") or model:GetAttribute("HatcheryRarity") end)
	pcall(function() mutation = model:GetAttribute("Mutation") end)
	pcall(function() weight = tonumber(model:GetAttribute("Weight")) or 0 end)
	local luck, luckSrc = packLuckOf(model, name)
	local ppos = promptAnchor(prompt)
	local inZone, inPlot = false, false
	pcall(function()
		local gameF = workspace:FindFirstChild("Game")
		local packs = gameF and gameF:FindFirstChild("Packs")
		if packs and model:IsDescendantOf(packs) then inZone = true end
	end)
	pcall(function()
		local plots = workspace:FindFirstChild("Plots")
		if plots and model:IsDescendantOf(plots) then inPlot = true end
	end)
	local entry = {
		model = model,
		id = id ~= nil and tostring(id) or name,
		name = name,
		position = ppos or pos,
		modelPos = pos,
		promptPos = ppos,
		inZone = inZone,
		inPlot = inPlot,
		rarity = rarity,
		rarityRank = RARITY_RANK[tostring(rarity or "")] or 0,
		mutation = mutation,
		mutationScore = MUTATION_SCORE[tostring(mutation or "")] or 0,
		weight = weight,
		stage = stageOf(model),
		luck = luck or 0,
		luckSource = luckSrc,
		stealPrompt = prompt,
		placed = isPlacedAncestor(model),
	}
	entry.score = packScore(entry)
	return entry
end

local function scanPacks(deep)
	local found, seen = {}, {}
	local base = ownBase()
	local ownPlot = base and base.plot or nil
	local function consider(inst)
		if not inst or seen[inst] then return end
		seen[inst] = true
		local ok, entry = pcall(validatePack, inst, ownPlot)
		if ok and entry then found[#found + 1] = entry end
	end
	pcall(function()
		local cs = service("CollectionService")
		for _, tag in ipairs({ "SpawnedPack", "PlacedPack", "Pack", "Stealable" }) do
			for _, m in ipairs(cs:GetTagged(tag)) do consider(m) end
		end
	end)
	-- plots: every unit placed on a plot carries a steal prompt — that prompt is the real target
	pcall(function()
		local plots = workspace:FindFirstChild("Plots")
		if not plots then return end
		local n = 0
		for _, plot in ipairs(plots:GetChildren()) do
			if not (ownPlot and plot == ownPlot) then
				local okD, descs = pcall(function() return plot:GetDescendants() end)
				if okD and descs then
					for _, d in ipairs(descs) do
						n = n + 1
						if n > 40000 then break end
						if n % 800 == 0 then task.wait() end
						if d:IsA("ProximityPrompt") then
							local text = promptText(d)
							if text:find("steal", 1, true) or text:find("grab", 1, true) or text:find("take", 1, true) then
								local root = d.Parent
								local depth = 0
								while root and depth < 5 do
									if root:IsA("Model") then break end
									root = root.Parent
									depth = depth + 1
								end
								if root and root:IsA("Model") then consider(root) end
							end
						end
					end
				end
			end
		end
	end)
	local gameF = workspace:FindFirstChild("Game")
	local packsRoot = gameF and gameF:FindFirstChild("Packs")
	if packsRoot then
		pcall(function()
			local n = 0
			for _, st in ipairs(packsRoot:GetChildren()) do
				local okD, descs = pcall(function() return st:GetDescendants() end)
				if okD and descs then
					for _, d in ipairs(descs) do
						n = n + 1
						if n % 400 == 0 then task.wait() end
						local okC, isM = pcall(function() return d:IsA("Model") or d:IsA("BasePart") end)
						if okC and isM then
							local hasId = false
							pcall(function() hasId = d:GetAttribute("PackId") ~= nil end)
							if hasId then
								consider(d)
							elseif d:IsA("Model") and stealPromptOf(d) then
								consider(d)
							end
						end
					end
				end
			end
		end)
	end
	if deep and #found == 0 then
		pcall(function()
			local n = 0
			for _, d in ipairs(workspace:GetDescendants()) do
				n = n + 1
				if n > 60000 then break end
				if n % 1500 == 0 then task.wait() end
				if d:IsA("ProximityPrompt") then
					local text = promptText(d)
					if text:find("steal", 1, true) or text:find("grab", 1, true) then
						local parent = d.Parent
						local root = parent
						if root and (root:IsA("BasePart") or root:IsA("Attachment")) then root = root.Parent or root end
						if root then consider(root) end
					end
				end
			end
		end)
	end
	local hrp = getHRP()
	local me = hrp and hrp.Position
	for _, e in ipairs(found) do
		e.distance = 99999
		if me then
			pcall(function()
				e.distance = Vector3.new(e.position.X - me.X, 0, e.position.Z - me.Z).Magnitude
			end)
		end
	end
	table.sort(found, function(a, b)
		if a.score ~= b.score then return a.score > b.score end
		return (a.distance or 99999) < (b.distance or 99999)
	end)
	return found
end

local function streamAllZones()
	local positions = {}
	pcall(function()
		local gameF = workspace:FindFirstChild("Game")
		local packs = gameF and gameF:FindFirstChild("Packs")
		if packs then
			for _, st in ipairs(packs:GetChildren()) do
				local p = st:FindFirstChildWhichIsA("BasePart", true)
				if p then positions[#positions + 1] = p.Position end
			end
		end
		local plots = workspace:FindFirstChild("Plots")
		if plots then
			for _, plot in ipairs(plots:GetChildren()) do
				local p = plot:FindFirstChildWhichIsA("BasePart", true)
				if p then positions[#positions + 1] = p.Position end
			end
		end
	end)
	local hasStream = false
	pcall(function() hasStream = workspace.RequestStreamAroundAsync ~= nil end)
	if hasStream then
		for _, pos in ipairs(positions) do
			task.spawn(function()
				pcall(function() workspace:RequestStreamAroundAsync(pos, 0.5) end)
			end)
		end
		if #positions > 0 then task.wait(0.45) end
	end
	return #positions
end

local function zoneNames()
	local names = {}
	pcall(function()
		local gameF = workspace:FindFirstChild("Game")
		local packs = gameF and gameF:FindFirstChild("Packs")
		if packs then
			for _, st in ipairs(packs:GetChildren()) do names[#names + 1] = tostring(st.Name) end
		end
	end)
	table.sort(names, function(a, b)
		local na, nb = stageNumber(a), stageNumber(b)
		if na ~= nb then return na < nb end
		return a < b
	end)
	return names
end


-- ============================================================
-- 4. STATE + LOG
-- ============================================================
local state = {
	phase = "idle",
	task = "idle",
	target = nil,
	targetText = "-",
	lastError = nil,
	lastResult = "-",
	packs = {},
	scannedAt = 0,
	zones = 0,
	baseText = "-",
	carry = false,
	busy = false,
	issues = {},
	counts = { steals = 0, placed = 0, fails = 0, claims = 0, sells = 0, taps = 0, rebirths = 0 },
	logLines = {},
	lastSnapAt = 0,
	lastSnapText = "-",
	testText = "not run",
	stealOn = false,
	stealAbort = false,
	sellOn = false,
	claimOn = false,
	tapOn = false,
	equipOn = false,
	rebirthOn = false,
	nextTapAt = 0,
	nextClaimAt = 0,
	nextRebirthAt = 0,
	antiAfk = true,
	autoLoad = false,
	autoEquip = false,
	antiAfkAt = 0,
	antiAfkTicks = 0,
	history = {},
	wave = nil,
	waveMax = 0,
	waveText = "-",
	wavesDone = 0,
	dungeonsDone = 0,
	pity = nil,
	hits = 0,
	lastHitText = nil,
	drops = {},
	dropSeen = {},
	dropCount = 0,
	rarestDrop = nil,
	units = 0,
	enemies = 0,
	zone = "-",
	rewardVisible = false,
	equipText = "-",
	equipAt = 0,
	lastEquipKey = nil,
	flagsLoaded = false,
	blacklist = {},
	autoScan = true,
	autoTune = true,
	aiFixes = 0,
	invAll = {},
	invAllAt = 0,
	invText = "not scanned yet",
	autoTrain = true,
	trainCooldownUntil = 0,
	glideSpeed = 240,
	glidePause = 0.08,
	snapBacks = 0,
	slowModeOff = false,
	turboOn = false,
	turboSpeed = 320,
	turboWalk = 60,
	turboStep = 0,
	turboSaved = nil,
	turboMode = nil,
	turboLive = false,
	trainText = "-",
	speedText = "-",
	buyOn = false,
	buyAt = 0,
	buyText = "-",
}

local ui = { tab = "steal" }

local function log(text, tone)
	local stamp = os.date("%H:%M:%S")
	local message = tostring(text or "")
	print(("[PACK] %s %s"):format(stamp, message))
	state.logLines[#state.logLines + 1] = stamp .. "  " .. message
	while #state.logLines > 40 do table.remove(state.logLines, 1) end
	if ui.logLabel then
		ui.logLabel.Text = stamp .. "  " .. message
		ui.logLabel.TextColor3 = COLOR[tone or "muted"] or COLOR.muted
	end
	if ui.logDot then
		ui.logDot.BackgroundColor3 = COLOR[tone or "dim"] or COLOR.dim
	end
end

local function setStatus(text, tone)
	if ui.statusPill then
		ui.statusPill.Text = tostring(text or "")
		ui.statusPill.TextColor3 = COLOR[tone or "muted"] or COLOR.muted
	end
end

local function setPhase(text, tone)
	state.phase = tostring(text or "idle")
	setStatus(state.phase, tone or "green")
end

local refreshDash, refreshStealRows, refreshPackList, refreshMoveRows
local refreshRoute, refreshAmbient
local pressButton
local guiRoot
local recordHistory
local refreshInv
local stripTags

local function putError(text)
	state.lastError = tostring(text or "")
	state.lastErrorAt = os.clock()
	state.counts.fails = state.counts.fails + 1
	log("error · " .. clip(state.lastError, 90), "red")
	if refreshDash then refreshDash() end
end

-- ============================================================
-- 5. MOVEMENT — verified hops, adaptive pace, snap-back guard
-- ============================================================
local move = {
	pace = 0.55,
	minPace = 0.15,
	step = 150,
	frameStep = 15,
	singleMax = 200,
	rate = 900,
	rampHops = 12,
	rampGain = 1.12,
	snapFactor = 0.55,
	snapWindow = 1.0,
	snaps = 0,
	hops = 0,
	blocked = 0,
	clean = 0,
	lastHop = nil,
	lastStatus = "idle",
	adaptive = true,
	testing = false,
	testResults = {},
	lastTest = 0,
}

local rayParams = nil
do
	local ok, rp = pcall(function() return RaycastParams.new() end)
	if ok and rp then
		rayParams = rp
		local okF = pcall(function() rp.FilterType = Enum.RaycastFilterType.Exclude end)
		if not okF then pcall(function() rp.FilterType = Enum.RaycastFilterType.Blacklist end) end
	end
end

local function setRayFilter()
	if not rayParams then return end
	local char = getChar()
	pcall(function() rayParams.FilterDescendantsInstances = char and { char } or {} end)
end

local function ground(pos)
	if not rayParams then return pos end
	setRayFilter()
	local hit = nil
	pcall(function()
		hit = workspace:Raycast(Vector3.new(pos.X, pos.Y + 80, pos.Z), Vector3.new(0, -800, 0), rayParams)
	end)
	if hit then
		local ok, p = pcall(function() return hit.Position end)
		if ok and p then return Vector3.new(p.X, p.Y + 3.4, p.Z) end
	end
	return pos
end

local budget = {}

local function charge(distance)
	local now = os.clock()
	local keep = {}
	for _, h in ipairs(budget) do
		if now - h.t <= 1.0 then keep[#keep + 1] = h end
	end
	budget = keep
	local used = 0
	for _, h in ipairs(budget) do used = used + h.d end
	if used + distance > move.rate * move.pace then return false end
	budget[#budget + 1] = { t = now, d = distance }
	return true
end

local function flatDist(a, b)
	return Vector3.new(b.X - a.X, 0, b.Z - a.Z).Magnitude
end

local function snapCheck()
	if not move.adaptive then return end
	local r = getHRP()
	local lh = move.lastHop
	if not (r and lh) then return end
	if os.clock() - lh.t > move.snapWindow then return end
	local toD = (r.Position - lh.to).Magnitude
	local fromD = (r.Position - lh.from).Magnitude
	if toD > lh.step * 0.6 and fromD < lh.step * 0.5 then
		move.snaps = move.snaps + 1
		move.clean = 0
		move.pace = math.max(move.minPace, move.pace * move.snapFactor)
		move.lastHop = nil
		move.lastStatus = ("snap-back %d · pace %.2f"):format(move.snaps, move.pace)
		state.lastSnapAt = os.clock()
		state.lastSnapText = ("snap-back #%d · pace lowered to %.2f"):format(move.snaps, move.pace)
		log(state.lastSnapText, "amber")
		task.wait(0.06)
	end
end

local function doHop(target, step, sidestep)
	local r = getHRP()
	if not r then return "lost" end
	local flat = Vector3.new(target.X - r.Position.X, 0, target.Z - r.Position.Z)
	if flat.Magnitude < 0.01 then return "ok" end
	local dir = flat.Unit
	local destFlat = Vector3.new(r.Position.X + dir.X * step, r.Position.Y + 4, r.Position.Z + dir.Z * step)
	if sidestep then
		destFlat = destFlat + Vector3.new(-dir.Z, 0, dir.X) * 40
	end
	local dest = ground(destFlat)
	local before = r.Position
	pcall(function()
		r.AssemblyLinearVelocity = Vector3.zero
		r.CFrame = CFrame.lookAt(dest, dest + Vector3.new(dir.X, 0, dir.Z))
	end)
	pcall(function() RunService.Heartbeat:Wait() end)
	local after = getHRP()
	if not after then return "lost" end
	local moved = (after.Position - before).Magnitude
	if moved < step * 0.35 then return "blocked" end
	move.hops = move.hops + 1
	move.clean = move.clean + 1
	move.lastHop = { from = before, to = after.Position, step = step, t = os.clock() }
	if move.adaptive and move.clean >= move.rampHops and move.pace < 1 then
		move.pace = math.min(1, move.pace * move.rampGain)
		move.clean = 0
	end
	return "ok"
end

local function walkTo(target, opts)
	opts = opts or {}
	local arrive = opts.arrive or 6
	local maxTime = opts.maxTime or 30
	local stopWhen = opts.stopWhen
	local t0 = os.clock()
	local stuckAt = os.clock()
	local lastPos = nil
	while os.clock() - t0 < maxTime do
		local r, h = getHRP(), getHum()
		if not (r and h) then return false, "no_character" end
		if stopWhen and stopWhen() then return true, "stopped" end
		if flatDist(r.Position, target) <= arrive then
			move.lastStatus = "walked"
			return true, "walked"
		end
		pcall(function() h:MoveTo(target) end)
		task.wait(0.1)
		local r2 = getHRP()
		if r2 then
			if not lastPos or (r2.Position - lastPos).Magnitude > 0.5 then
				lastPos = r2.Position
				stuckAt = os.clock()
			elseif os.clock() - stuckAt > 1.2 then
				pcall(function()
					h.Jump = true
					h:ChangeState(Enum.HumanoidStateType.Jumping)
				end)
				stuckAt = os.clock()
			end
		end
	end
	move.lastStatus = "walk timeout"
	return false, "timeout"
end

local function travelTo(target, opts)
	opts = opts or {}
	local arrive = opts.arrive or 7
	local maxTime = opts.maxTime or 25
	local stopWhen = opts.stopWhen
	-- anchored floor glide: the character is anchored (Anchored = true) so the server cannot push or pull it,
	-- and the CFrame tween slides it along the floor. RAY HUB: a CFrame glide is clean to 240, 320 gets pulled.
	local glideSpeed = tonumber(state.glideSpeed) or 240
	local microStep = 0
	if state.turboOn then
		glideSpeed = tonumber(state.turboSpeed) or 320
		microStep = tonumber(state.turboStep) or 0
	end
	local t0 = os.clock()
	local function stopMove()
		local r, h = getHRP(), getHum()
		if r and h then
			pcall(function() h:MoveTo(r.Position) end)
			pcall(function() h:Move(Vector3.zero, false) end)
		end
	end
	local anchorSaved = nil
	local function setAnchored(on)
		local r = getHRP()
		if not r then return end
		if on then
			if anchorSaved ~= nil then return end
			local was = false
			local okA, val = pcall(function() return r.Anchored end)
			if okA then was = val == true end
			if pcall(function() r.Anchored = true end) then anchorSaved = was end
		else
			if anchorSaved == nil then return end
			local was = anchorSaved
			anchorSaved = nil
			pcall(function() r.Anchored = was end)
		end
	end
	local function finish()
		setAnchored(false)
		stopMove()
	end
	local function aborted()
		return ui.halt or state.stealAbort
	end
	local r0, h0 = getHRP(), getHum()
	if not (r0 and h0) then move.lastStatus = "no character"; return false, "no_character" end
	local lift = 3 -- the character stays on the floor: only its standing height above the waypoint
	pcall(function() lift = math.clamp((tonumber(h0.HipHeight) or 2), 0, 6) + 1 end)
	-- route: pathfinding waypoints when the map allows it, otherwise a straight glide
	local route = {}
	local PS = nil
	pcall(function() PS = service("PathfindingService") end)
	if PS then
		pcall(function()
			local path = PS:CreatePath({
				AgentRadius = 2, AgentHeight = 5, AgentCanJump = true,
				AgentMaxSlope = 50, WaypointSpacing = 10,
			})
			path:ComputeAsync(r0.Position, target)
			if path.Status == Enum.PathStatus.Success then
				for _, wp in ipairs(path:GetWaypoints()) do
					route[#route + 1] = wp.Position
				end
			end
		end)
	end
	if #route < 2 then
		route = { r0.Position, target }
	end
	route[#route] = target
	move.lastStatus = "glide · " .. tostring(#route - 1) .. " points"
	setAnchored(true)
	for i = 2, #route do
		local point = route[i]
		local isLast = i == #route
		-- on the floor: waypoints sit at the floor, so lift only by the standing height; the last point is the target
		local goal = point
		if not isLast then goal = point + Vector3.new(0, lift, 0) end
		local hrp, hum = getHRP(), getHum()
		if not (hrp and hum) then finish(); move.lastStatus = "no character"; return false, "no_character" end
		if aborted() then finish(); move.lastStatus = "halted"; return false, "halted" end
		if stopWhen and stopWhen() then finish(); move.lastStatus = "stopped"; return true, "stopped" end
		if (tonumber(hum.Health) or 0) <= 0 then finish(); move.lastStatus = "dead"; return false, "dead" end
		local from = hrp.Position
		local delta = goal - from
		local dist = delta.Magnitude
		if dist > 1.5 then
			local unit = delta
			if unit.Magnitude > 0.05 then unit = unit.Unit else unit = Vector3.new(0, 0, 0) end
			local curFrom = from
			local remaining = dist
			while remaining > 0.5 do
				local seg = remaining
				if microStep > 0 and seg > microStep then seg = microStep end
				local segGoal = curFrom + unit * seg
				if seg >= remaining then segGoal = goal end
				local flatDir = Vector3.new(segGoal.X - curFrom.X, 0, segGoal.Z - curFrom.Z)
				local look = segGoal + (flatDir.Magnitude > 0.05 and flatDir.Unit or Vector3.new(0, 0, 1))
				local cf = nil
				pcall(function() cf = CFrame.lookAt(segGoal, look) end)
				if not cf then cf = CFrame.new(segGoal) end
				local dur = math.clamp(seg / glideSpeed, 0.02, 1.2)
				local tw = nil
				pcall(function()
					tw = TweenService:Create(hrp, TweenInfo.new(dur, Enum.EasingStyle.Linear, Enum.EasingDirection.Out), { CFrame = cf })
				end)
				local snapped = false
				if tw then
					local okStart = pcall(function() tw:Play() end)
					if okStart then
						local segStart = os.clock()
						local lastCheck = segStart
						local checkPos = hrp.Position
						while true do
							if aborted() then
								pcall(function() tw:Cancel() end)
								finish()
								move.lastStatus = "halted"
								return false, "halted"
							end
							if stopWhen and stopWhen() then
								pcall(function() tw:Cancel() end)
								finish()
								move.lastStatus = "stopped"
								return true, "stopped"
							end
							if os.clock() - t0 > maxTime then break end
							-- mid-glide snap-back watch: if the server pulls us back, learn and restart from there
							if os.clock() - lastCheck >= 0.12 then
								lastCheck = os.clock()
								local cur = getHRP()
								if cur then
									local moved = cur.Position - checkPos
									if unit.Magnitude > 0.05 and moved.Magnitude > 4 and moved:Dot(unit) < -3 then
										pcall(function() tw:Cancel() end)
										state.snapBacks = (state.snapBacks or 0) + 1
										state.turboSpeed = math.max(60, math.floor((tonumber(state.turboSpeed) or 320) * 0.9))
										state.glideSpeed = math.max(30, math.floor((tonumber(state.glideSpeed) or 240) * 0.92))
										state.glidePause = math.min(0.25, (tonumber(state.glidePause) or 0.08) + 0.02)
										move.lastStatus = "snap-back mid-glide → slower"
										log(("anti-cheat · snapped back mid-glide → glide %d"):format(
											state.turboSpeed), "amber")
										curFrom = cur.Position
										remaining = (goal - curFrom).Magnitude
										snapped = true
										break
									end
									checkPos = cur.Position
								end
							end
							local playing = false
							pcall(function() playing = tw.PlaybackState == Enum.PlaybackState.Playing end)
							if not playing then break end
							local left = dur - (os.clock() - segStart)
							if left <= 0 then break end
							task.wait(math.min(0.03, left))
						end
						if not snapped then
							move.hops = move.hops + 1
							move.clean = move.clean + 1
						end
						if not snapped and microStep > 0 and remaining > 0.5 then
							-- stop-go (only with micro-steps on): hold still so per-window distance checks reset
							local pause = tonumber(state.glidePause) or 0.06
							if pause > 0 then task.wait(pause) end
						end
					end
				else
					pcall(function() hrp.CFrame = cf end)
				end
				if not snapped then
					curFrom = segGoal
					remaining = (goal - curFrom).Magnitude
					if os.clock() - t0 > maxTime then remaining = 0 end
				end
				if aborted() then
					finish()
					move.lastStatus = "halted"
					return false, "halted"
				end
				if stopWhen and stopWhen() then
					finish()
					move.lastStatus = "stopped"
					return true, "stopped"
				end
			end
		end
		if os.clock() - t0 > maxTime then
			finish()
			move.lastStatus = "timeout"
			return false, "timeout"
		end
	end
	finish()
	-- snap-back check: if the server pulled us back, learn the sweet-spot speed and slow down
	if not aborted() and not (stopWhen and stopWhen()) then
		local pBefore = getHRP() and getHRP().Position or nil
		task.wait(0.35)
		local pAfter = getHRP() and getHRP().Position or nil
		if pBefore and pAfter then
			local pulled = (pAfter - pBefore).Magnitude
			if pulled > 6 and (pAfter - target).Magnitude > 5 then
				state.snapBacks = (state.snapBacks or 0) + 1
				state.glideSpeed = math.max(30, math.floor((tonumber(state.glideSpeed) or 240) * 0.85))
				state.turboSpeed = math.max(60, math.floor((tonumber(state.turboSpeed) or 320) * 0.85))
				state.glidePause = math.min(0.25, (tonumber(state.glidePause) or 0.06) + 0.03)
				log(("anti-cheat · snap-back %s studs → glide %d · pause %.2fs"):format(
					fmt(pulled), state.turboSpeed, state.glidePause), "amber")
			elseif state.turboOn then
				-- no snap-back: edge the sweet spot up a little (a CFrame glide got pulled back at 320 unanchored)
				state.turboSpeed = math.min(360, (tonumber(state.turboSpeed) or 320) + 6)
			end
		end
	end
	move.lastStatus = "glided"
	return true, "glided"
end

-- ---- snap-back speed test (MovementScanner logic) --------------------------
local SNAP_TEST_STEPS = { 200, 150, 120, 100, 75, 50, 30, 15, 8 }

local function restorePos(pos)
	local r = getHRP()
	if r then
		pcall(function()
			r.AssemblyLinearVelocity = Vector3.zero
			r.AssemblyAngularVelocity = Vector3.zero
			r.CFrame = CFrame.new(ground(pos))
		end)
	end
	task.wait(0.1)
end

local function pickTestDir()
	local r = getHRP()
	if not r then return Vector3.new(1, 0, 0) end
	local dirs = {
		Vector3.new(1, 0, 0), Vector3.new(-1, 0, 0), Vector3.new(0, 0, 1), Vector3.new(0, 0, -1),
		Vector3.new(0.707, 0, 0.707), Vector3.new(-0.707, 0, 0.707),
		Vector3.new(0.707, 0, -0.707), Vector3.new(-0.707, 0, -0.707),
	}
	local best, bestFree = dirs[1], -1
	if rayParams then
		setRayFilter()
		for _, d in ipairs(dirs) do
			local hit = nil
			pcall(function() hit = workspace:Raycast(r.Position, d * 650, rayParams) end)
			local free = 650
			if hit then
				pcall(function() free = (hit.Position - r.Position).Magnitude end)
			end
			if free > bestFree then best, bestFree = d, free end
		end
	end
	return best.Unit
end

local function verdictFor(dist, maxD, finalD)
	if maxD < dist * 0.25 then return "FAIL" end
	if finalD >= dist * 0.6 then return "OK" end
	if maxD >= dist * 0.5 and finalD < maxD * 0.6 then return "SNAP" end
	return "PARTIAL"
end

local function runSnapTest()
	if move.testing or state.busy then
		log("snap test busy — try again when idle", "amber")
		return
	end
	local r0 = getHRP()
	if not r0 then
		log("no character for the snap test", "red")
		return
	end
	move.testing = true
	state.testText = "testing snap-back speed…"
	if refreshMoveRows then refreshMoveRows() end
	task.spawn(function()
		local startPos = r0.Position
		local dir = pickTestDir()
		local results = {}
		local bestStep = nil
		log("snap test · hop sizes " .. tostring(#SNAP_TEST_STEPS), "cyan")
		for _, dist in ipairs(SNAP_TEST_STEPS) do
			restorePos(startPos)
			local r = getHRP()
			if r then
				local before = r.Position
				local okCall = pcall(function()
					local dest = ground(Vector3.new(before.X + dir.X * dist, before.Y + 4, before.Z + dir.Z * dist))
					r.AssemblyLinearVelocity = Vector3.zero
					r.CFrame = CFrame.lookAt(dest, dest + Vector3.new(dir.X, 0, dir.Z))
				end)
				local maxD, finalD = 0, 0
				for _, dt in ipairs({ 0.12, 0.18, 0.25, 0.3 }) do
					task.wait(dt)
					local cur = getHRP()
					if not cur then break end
					local d = (cur.Position - before).Magnitude
					if d > maxD then maxD = d end
					finalD = d
				end
				local verdict = okCall and verdictFor(dist, maxD, finalD) or "ERROR"
				results[#results + 1] = { dist = dist, maxD = maxD, finalD = finalD, verdict = verdict }
				log(("step %-4d max %-5.0f final %-5.0f %s"):format(dist, maxD, finalD, verdict),
					verdict == "OK" and "green" or (verdict == "SNAP" and "amber" or "muted"))
				if verdict == "OK" and not bestStep then bestStep = dist end
			end
		end
		restorePos(startPos)
		move.testResults = results
		move.lastTest = os.clock()
		move.testing = false
		if bestStep then
			move.step = bestStep
			move.frameStep = math.min(15, bestStep)
			move.pace = 0.55
			move.clean = 0
			ui.walkOnly = false
			state.testText = ("safe step %d studs"):format(bestStep)
			log("snap test done · safe hop step = " .. tostring(bestStep) .. " studs", "green")
		else
			move.step = 15
			state.testText = "no OK step — using 15"
			log("snap test done · no clean step, lowering to 15", "amber")
		end
		if refreshMoveRows then refreshMoveRows() end
	end)
end

-- ============================================================
-- 6. STEAL CYCLE + FARM ACTIONS
-- ============================================================
local function callRemoteInst(inst, ...)
	if not inst then return false, "missing remote" end
	local up = table.unpack or unpack
	local n = select("#", ...)
	local args = { ... }
	local isFn = false
	pcall(function() isFn = inst:IsA("RemoteFunction") end)
	local packed = { pcall(function()
		if isFn then
			return inst:InvokeServer(up(args, 1, n))
		end
		inst:FireServer(up(args, 1, n))
	end) }
	if packed[1] ~= true then return false, tostring(packed[2] or "error") end
	if isFn then
		local r = packed[2]
		if r == nil then return true, "ok" end
		if type(r) == "string" then return true, clip(r, 60) end
		return true, tostring(r)
	end
	return true, "fired"
end

local function callPath(path, ...)
	local inst = findRemote(path)
	if not inst then return false, "missing " .. tostring(path) end
	return callRemoteInst(inst, ...)
end

local function sellHeldNow()
	local ok, res = callPath("Economy.SellHeld")
	if ok then return true, res end
	local ok2, res2 = callPath("Economy.SellInventory")
	if ok2 then return true, res2 end
	return false, tostring(res or res2)
end

local function claimAllNow()
	local got, okCount = {}, 0
	for _, path in ipairs({ "Daily.Claim", "FreeGift.Claim", "Offline.Claim", "Index.ClaimReward" }) do
		local inst = findRemote(path)
		if inst then
			local ok, res = callRemoteInst(inst)
			if ok then
				okCount = okCount + 1
				got[#got + 1] = tostring(path) .. "=" .. tostring(res)
			else
				got[#got + 1] = tostring(path) .. "!" .. clip(res, 30)
			end
		end
	end
	if okCount > 0 then state.counts.claims = state.counts.claims + 1 end
	if #got == 0 then return false, "no claim remotes" end
	return okCount > 0, table.concat(got, " · ")
end

local function tapNow()
	local ok, res = callPath("Treadmill.AutoTap")
	if ok then state.counts.taps = state.counts.taps + 1 end
	return ok, res
end

local function rebirthNow()
	local ok, res = callPath("Rebirth.Request")
	if ok then state.counts.rebirths = state.counts.rebirths + 1 end
	return ok, res
end

local function firePrompt(prompt)
	if not prompt or not prompt.Parent then return false end
	pcall(function()
		prompt.Enabled = true
		prompt.MaxActivationDistance = math.max(tonumber(prompt.MaxActivationDistance) or 10, 12)
		prompt.RequiresLineOfSight = false
	end)
	local fire = getFn("fireproximityprompt")
	if fire then
		local ok = pcall(fire, prompt)
		if ok then return true end
	end
	local hold = 0
	pcall(function() hold = tonumber(prompt.HoldDuration) or 0 end)
	local okB = pcall(function() prompt:InputHoldBegin() end)
	if not okB then return false end
	task.wait(math.max(hold, 0.1) + 0.1)
	pcall(function() prompt:InputHoldEnd() end)
	return true
end

local function carryEvidence(model)
	local c, why = isCarrying()
	if c then return true, why end
	local ok, char = pcall(function() return LP and LP.Character end)
	if ok and char then
		if model and model.Parent then
			local okD, under = pcall(function() return model:IsDescendantOf(char) end)
			if okD and under then return true, "model:under_char" end
		end
		local okC, kids = pcall(function() return char:GetDescendants() end)
		if okC and kids then
			for _, ch in ipairs(kids) do
				if ch ~= char then
					local okA, id = pcall(function() return ch:GetAttribute("PackId") end)
					if okA and id ~= nil then return true, "char:" .. tostring(ch.Name) end
					if ch:IsA("BasePart") or ch:IsA("Model") then
						local ln = ""
						pcall(function() ln = tostring(ch.Name):lower() end)
						if ln:find("pack", 1, true) or ln:find("unit", 1, true) then
							return true, "char:" .. tostring(ch.Name)
						end
					end
				end
			end
		end
	end
	-- any player attribute that names the pack being carried (boolean, text or id)
	local found = nil
	pcall(function()
		for k, v in pairs(LP:GetAttributes()) do
			local key = tostring(k):lower()
			if key:find("pack", 1, true) or key:find("steal", 1, true) or key:find("carry", 1, true) or key:find("hold", 1, true) then
				if v == true then
					found = tostring(k) .. "=true"
				elseif type(v) == "string" and v ~= "" and v:lower() ~= "none" and v:lower() ~= "false" and v ~= "0" then
					found = tostring(k) .. "=" .. tostring(v)
				end
				if found then break end
			end
		end
	end)
	if found then return true, "attr:" .. found end
	return false, "none"
end

local function holdPrompt(prompt)
	if not prompt or not prompt.Parent then return false end
	local hold = 0
	pcall(function() hold = tonumber(prompt.HoldDuration) or 0 end)
	local okB = pcall(function() prompt:InputHoldBegin() end)
	if not okB then return false end
	task.wait(math.max(hold, 0.15) + 0.12)
	pcall(function() prompt:InputHoldEnd() end)
	return true
end

local function grabPack(entry)
	local model = entry and entry.model
	if not model or not model.Parent then return false, "gone" end
	local prompt = entry.stealPrompt
	if not (prompt and prompt.Parent) then
		prompt = stealPromptOf(model, entry.position or entry.promptPos)
		entry.stealPrompt = prompt
	end
	if not prompt or not prompt.Parent then return false, "no prompt" end
	pcall(function()
		prompt.Enabled = true
		prompt.MaxActivationDistance = math.max(tonumber(prompt.MaxActivationDistance) or 10, 16)
		prompt.RequiresLineOfSight = false
		prompt.HoldDuration = math.min(tonumber(prompt.HoldDuration) or 0, 0.2)
	end)
	entry.promptPos = promptAnchor(prompt) or entry.promptPos
	-- let the server copy of the character catch up to where we landed before the prompt is fired:
	-- while the game's movement grace target is still behind, hold still and wait for it to arrive
	local anchor0 = promptAnchor(prompt) or entry.promptPos or entry.position
	local syncStart = os.clock()
	local reglided = false
	while os.clock() - syncStart < 1.5 do
		if ui.halt or state.stealAbort then return false, "off" end
		local rNow = getHRP()
		local gt = nil
		pcall(function() gt = LP:GetAttribute("MovementGraceTarget") end)
		local farGrace = false
		local farAnchor = false
		if rNow then
			if type(gt) == "Vector3" then farGrace = (gt - rNow.Position).Magnitude > 10 end
			if anchor0 then farAnchor = flatDist(rNow.Position, anchor0) > 8 end
		end
		if not farGrace and not farAnchor then break end
		if farAnchor and not reglided and anchor0 then
			reglided = true
			pcall(function() travelTo(anchor0, { arrive = 2, maxTime = 8 }) end)
		end
		task.wait(0.12)
	end
	local t0 = os.clock()
	local attempts = 0
	local lastWalk = 0
	while os.clock() - t0 < 3.2 do
		if ui.halt or state.stealAbort then return false, "off" end
		local ev, why = carryEvidence(model)
		state.carry = ev
		if ev then
			pcall(function() local hum = getHum(); if hum then hum:Move(Vector3.zero, false) end end)
			return true, why
		end
		if model.Parent == nil then
			task.wait(0.04)
			local ev2, why2 = carryEvidence(model)
			if ev2 then return true, why2 end
			return true, "pack_removed"
		end
		-- stay right next to the prompt part (the server checks the distance)
		local now = os.clock()
		local anchor = promptAnchor(prompt) or entry.promptPos
		local hrp = getHRP()
		local hum = getHum()
		if anchor and hrp and hum and now >= lastWalk then
			local dist = Vector3.new(anchor.X - hrp.Position.X, 0, anchor.Z - hrp.Position.Z).Magnitude
			if dist > 7 then
				lastWalk = now + 0.35
				pcall(function() hum:MoveTo(anchor) end)
			end
		end
		if now >= (entry.nextPromptAt or 0) then
			attempts = attempts + 1
			entry.nextPromptAt = now + 0.24
			if attempts % 2 == 1 then
				firePrompt(prompt)
			else
				holdPrompt(prompt)
			end
		end
		task.wait(0.08)
	end
	pcall(function() local hum = getHum(); if hum then hum:Move(Vector3.zero, false) end end)
	return false, "not_confirmed"
end

local function placePromptNear(pos)
	if not pos then return nil end
	local best, bestDist = nil, 30
	pcall(function()
		local root = workspace:FindFirstChild("Plots")
		if not root then return end
		for _, d in ipairs(root:GetDescendants()) do
			if d:IsA("ProximityPrompt") then
				local text = promptText(d)
				if text:find("place", 1, true) or text:find("drop", 1, true)
					or text:find("deposit", 1, true) or text:find("store", 1, true) then
					local part = d.Parent
					if part and part:IsA("BasePart") then
						local dist = (part.Position - pos).Magnitude
						if dist < bestDist then best, bestDist = d, dist end
					end
				end
			end
		end
	end)
	return best
end

local function deliverPack(entry, base)
	if not base or not base.position then return false, "no_base" end
	local slotPos = base.position
	if type(base.slots) == "table" then
		for _, s in ipairs(base.slots) do
			if not s.occupied then slotPos = s.position; break end
		end
	end
	local remote = findRemote("Packs.PlaceOwned")
	if not remote then remote = findRemote("Packs.PlacePack") end
	if not remote then remote = findRemote("Packs.Place") end
	if not remote then remote = findRemote("Packs.PlaceUnit") end
	if not remote then remote = findRemote("Packs.Deliver") end
	local remoteErr = nil
	if remote then
		local payload = { Position = slotPos, PackId = entry and entry.id }
		local ok = pcall(function()
			if remote:IsA("RemoteFunction") then
				remote:InvokeServer(payload)
			else
				remote:FireServer(payload)
			end
		end)
		if ok then
			local t0 = os.clock()
			while os.clock() - t0 < 2.0 do
				local carrying = carryEvidence()
				state.carry = carrying
				if not carrying then return true, "placed_remote" end
				task.wait(0.12)
			end
			remoteErr = "remote_not_confirmed"
		else
			remoteErr = "remote_error"
		end
	end
	local prompt = placePromptNear(slotPos)
	if prompt then
		firePrompt(prompt)
		local t0 = os.clock()
		while os.clock() - t0 < 2.0 do
			local carrying = carryEvidence()
			state.carry = carrying
			if not carrying then return true, "placed_prompt" end
			task.wait(0.12)
		end
		return false, "prompt_not_confirmed"
	end
	return false, remoteErr or "no_place_path"
end

local function pickBest(entries)
	for _, e in ipairs(entries or {}) do
		if e.model and e.model.Parent and e.stealPrompt then return e end
	end
	for _, e in ipairs(entries or {}) do
		if e.model and e.model.Parent then return e end
	end
	return nil
end

-- ---- walk speed, treadmill, 2x train, best trail / best coach -------------------
local PACKX = {}

PACKX.parseNum = function(raw)
	local s = tostring(raw or ""):lower()
	s = s:gsub("%s+", "")
	s = s:gsub("%([^%)]*%)", "") -- "(x78)" / "(+18)" suffixes are not part of the number
	while true do
		local fixed = s:gsub("(%d),(%d%d%d)", "%1%2")
		if fixed == s then break end
		s = fixed
	end
	s = s:gsub("(%d),(%d)", "%1.%2")
	local digits, suffix = s:match("([%d]+%.?%d*)([kmbt]?)")
	local v = tonumber(digits or "") or 0
	if suffix == "k" then v = v * 1e3
	elseif suffix == "m" then v = v * 1e6
	elseif suffix == "b" then v = v * 1e9
	elseif suffix == "t" then v = v * 1e12 end
	return v
end

PACKX.statOf = function(name)
	local v = nil
	pcall(function()
		local ls = LP and LP:FindFirstChild("leaderstats")
		local node = ls and ls:FindFirstChild(name)
		if node then v = node.Value end
	end)
	return v
end

PACKX.speedNow = function()
	local n = PACKX.parseNum(PACKX.statOf("Speed"))
	if n > 0 then return n, "leaderstats" end
	local h = getHum()
	local ws = 0
	pcall(function() ws = tonumber(h and h.WalkSpeed) or 0 end)
	if ws > 0 then return ws, "walkspeed" end
	return 0, "none"
end

PACKX.needSpeedFor = function(entry)
	local need, src = 0, nil
	if not entry then return 0, nil end
	local model = entry.model
	if model then
		pcall(function()
			for _, attr in ipairs({ "Speed", "RequiredSpeed", "EnemySpeed", "WalkSpeed" }) do
				local v = model:GetAttribute(attr)
				if v ~= nil then
					local n = PACKX.parseNum(v)
					if n > need then need, src = n, "pack:" .. attr end
				end
			end
		end)
		local enemy = nil
		pcall(function() enemy = model:FindFirstChild("Enemy") end)
		if not enemy then
			pcall(function()
				local gameF = workspace:FindFirstChild("Game")
				local packs = gameF and gameF:FindFirstChild("Packs")
				local st = packs and entry.stage and packs:FindFirstChild(tostring(entry.stage))
				if st then enemy = st:FindFirstChild("Enemy") end
			end)
		end
		if enemy then
			pcall(function()
				for _, attr in ipairs({ "Speed", "WalkSpeed", "RequiredSpeed" }) do
					local v = enemy:GetAttribute(attr)
					if v ~= nil then
						local n = PACKX.parseNum(v)
						if n > need then need, src = n, "enemy:" .. attr end
					end
				end
				for _, d in ipairs(enemy:GetDescendants()) do
					local okH, isH = pcall(function() return d:IsA("Humanoid") end)
					if okH and isH then
						local ws = tonumber(d.WalkSpeed) or 0
						if ws > need then need, src = ws, "enemy:walkspeed" end
					end
					for _, attr in ipairs({ "Speed", "WalkSpeed", "RequiredSpeed" }) do
						local okA, v = pcall(function() return d:GetAttribute(attr) end)
						if okA and v ~= nil then
							local n = PACKX.parseNum(v)
							if n > need then need, src = n, "enemy:" .. attr end
						end
					end
				end
			end)
		end
	end
	return need, src
end

PACKX.findTreadmill = function(base)
	local tm = nil
	local plot = base and base.plot or nil
	if plot then
		pcall(function()
			for _, d in ipairs(plot:GetDescendants()) do
				local n = tostring(d.Name):lower()
				if n:find("treadmil", 1, true) or n:find("treadmill", 1, true) then
					if d:IsA("BasePart") then tm = d; break end
					local part = d:FindFirstChildWhichIsA("BasePart", true)
					if part then tm = part; break end
				end
			end
		end)
	end
	if not tm then
		local r = getHRP()
		local bestD = math.huge
		pcall(function()
			local plots = workspace:FindFirstChild("Plots")
			if not plots or not r then return end
			for _, d in ipairs(plots:GetDescendants()) do
				if d:IsA("BasePart") then
					local n = tostring(d.Name):lower()
					if n:find("treadmil", 1, true) or n:find("treadmill", 1, true) then
						local dist = (d.Position - r.Position).Magnitude
						if dist < bestD then bestD, tm = dist, d end
					end
				end
			end
		end)
	end
	return tm
end

PACKX.trainPromptNear = function(tm)
	local found = nil
	if not tm then return nil end
	local roots = { tm }
	pcall(function() if tm.Parent then roots[#roots + 1] = tm.Parent end end)
	pcall(function() if tm.Parent and tm.Parent.Parent then roots[#roots + 1] = tm.Parent.Parent end end)
	for _, root in ipairs(roots) do
		pcall(function()
			for _, d in ipairs(root:GetDescendants()) do
				if d:IsA("ProximityPrompt") then
					local text = promptText(d)
					if text:find("train", 1, true) or text:find("tread", 1, true)
						or text:find("run", 1, true) or text:find("sprint", 1, true) or text:find("speed", 1, true) then
						local p = d.Parent
						local pos = nil
						if p and p:IsA("BasePart") then pos = p.Position end
						if not pos or (pos - tm.Position).Magnitude < 28 then
							found = d
							return
						end
					end
				end
			end
		end)
		if found then break end
	end
	return found
end

PACKX.ownScreen = function()
	if ui.gui then return ui.gui end
	if ui.root then
		local scr = nil
		pcall(function() scr = ui.root:FindFirstAncestorWhichIsA("ScreenGui") end)
		return scr
	end
	return nil
end

PACKX.train2x = function()
	local best, fallback = nil, nil
	pcall(function()
		local pg = guiRoot()
		if not pg then return end
		local own = PACKX.ownScreen()
		for _, d in ipairs(pg:GetDescendants()) do
			local okB, isB = pcall(function() return d:IsA("GuiButton") end)
			if okB and isB then
				local skip = false
				if own then pcall(function() skip = d:IsDescendantOf(own) end) end
				if not skip then
					local okV, vis = pcall(function() return d.Visible end)
					if okV and vis ~= false then
						local hay = ""
						pcall(function() hay = tostring(d.Name):lower() end)
						pcall(function() if type(d.Text) == "string" then hay = hay .. " " .. d.Text:lower() end end)
						if (hay:find("2x", 1, true) or hay:find("double", 1, true) or hay:find("x2", 1, true))
							and (hay:find("train", 1, true) or hay:find("tread", 1, true) or hay:find("speed", 1, true) or hay:find("walk", 1, true)) then
							if not fallback then fallback = d end
							if not hay:find("robux", 1, true) and not hay:find("pass", 1, true) then
								best = d
								return
							end
						end
					end
				end
			end
		end
	end)
	local btn = best or fallback
	if btn then
		local okP, whyP = pressButton(btn)
		if okP then return true, "2x train button pressed" end
		local okR = callPath("Treadmill.Boost")
		if okR then return true, "Treadmill.Boost" end
		return false, "2x train press failed · " .. tostring(whyP)
	end
	local okR = callPath("Treadmill.Boost")
	if okR then return true, "Treadmill.Boost" end
	return false, "no 2x train button"
end

-- turbo bypass: raise the local WalkSpeed silently (sethiddenproperty) and restore it when off
PACKX.turbo = function(on)
	local h = getHum()
	if on then
		if state.turboSaved == nil then
			local ws = 16
			pcall(function() ws = tonumber(h and h.WalkSpeed) or 16 end)
			state.turboSaved = ws
		end
		local want = tonumber(state.turboWalk) or 60
		local done = false
		local shp = getFn("sethiddenproperty")
		if shp and h then
			local okS, res = pcall(shp, h, "WalkSpeed", want)
			done = okS and res ~= false
			if done then state.turboMode = "hidden" end
		end
		if not done and h then
			local okD = pcall(function() h.WalkSpeed = want end)
			if okD then
				done = true
				state.turboMode = "direct"
			end
		end
		if not done then return false, "no humanoid" end
		state.turboLive = true
		-- game-specific: the HUD "Slow Mode" switch slows everyone; click it off once so speed is legit
		if not state.slowModeOff then
			local pg = guiRoot()
			if pg then
				local own = ui.gui
				if not own and ui.root then pcall(function() own = ui.root:FindFirstAncestorWhichIsA("ScreenGui") end) end
				pcall(function()
					for _, d in ipairs(pg:GetDescendants()) do
						if d:IsA("GuiButton") then
							local skip = false
							if own then pcall(function() skip = d:IsDescendantOf(own) end) end
							if not skip then
								local vis = true
								pcall(function() vis = d.Visible ~= false end)
								if vis then
									local hay = ""
									pcall(function() hay = tostring(d.Name):lower() end)
									pcall(function() if type(d.Text) == "string" then hay = hay .. " " .. d.Text:lower() end end)
									if hay:find("slow", 1, true) and hay:find("mode", 1, true) then
										if pressButton(d) then
											state.slowModeOff = true
											log("slow mode off · game speed unlocked", "green")
										end
										break
									end
								end
							end
						end
					end
				end)
			end
		end
		return true, ("WalkSpeed %s (%s)"):format(tostring(want), tostring(state.turboMode))
	end
	local ws = state.turboSaved or 16
	if h then pcall(function() h.WalkSpeed = ws end) end
	state.turboLive = false
	state.turboMode = nil
	state.turboSaved = nil
	return true, "WalkSpeed restored " .. tostring(ws)
end

PACKX.train = function(need)
	need = tonumber(need) or 0
	local base = ownBase(true)
	local tm = PACKX.findTreadmill(base)
	if not tm then return false, "no treadmill in your plot" end
	local okT, whyT = travelTo(tm.Position, {
		arrive = 4, maxTime = 25,
		stopWhen = function() return ui.halt == true end,
	})
	if ui.halt or state.stealAbort then return false, "halted" end
	if not okT then return false, "travel_" .. tostring(whyT) end
	local ok2, how2 = PACKX.train2x()
	log("2x train · " .. tostring(how2), ok2 and "green" or "amber")
	local prompt = PACKX.trainPromptNear(tm)
	local t0 = os.clock()
	local nextTap, nextHold, nextBoost = 0, 0, os.clock() + 6
	local onPad = false
	while os.clock() - t0 < 45 do
		if ui.halt or state.stealAbort then return false, "halted" end
		local speed = PACKX.speedNow()
		if need > 0 and speed >= need then
			return true, ("speed %s ≥ %s"):format(fmt(speed), fmt(need))
		end
		local r = getHRP()
		local dist = (r and tm.Parent) and flatDist(r.Position, tm.Position) or 0
		if dist < 10 then
			onPad = true
		elseif onPad and dist > 16 then
			-- the player walked off the treadmill themselves: stop training, do not pull them back
			return false, "left the treadmill"
		end
		if r and not onPad and dist > 9 then
			local h = getHum()
			if h then pcall(function() h:MoveTo(tm.Position) end) end
		end
		local now = os.clock()
		if now >= nextTap then
			nextTap = now + 0.4
			tapNow()
		end
		if now >= nextHold then
			nextHold = now + 1.2
			if not (prompt and prompt.Parent) then prompt = PACKX.trainPromptNear(tm) end
			if prompt and prompt.Parent then
				pcall(function()
					prompt.Enabled = true
					prompt.MaxActivationDistance = math.max(tonumber(prompt.MaxActivationDistance) or 10, 14)
					prompt.RequiresLineOfSight = false
				end)
				holdPrompt(prompt)
			end
		end
		if now >= nextBoost then
			nextBoost = now + 6
			PACKX.train2x()
		end
		task.wait(0.12)
	end
	local speed = PACKX.speedNow()
	if need > 0 and speed >= need then
		return true, ("speed %s ≥ %s"):format(fmt(speed), fmt(need))
	end
	return false, ("timeout · speed %s < %s"):format(fmt(speed), fmt(need))
end

PACKX.cardTexts = function(btn)
	local out = {}
	pcall(function() if type(btn.Text) == "string" and btn.Text ~= "" then out[#out + 1] = btn.Text end end)
	local p = btn
	for _ = 1, 3 do
		p = p and p.Parent
		if not p then break end
		pcall(function()
			for _, c in ipairs(p:GetChildren()) do
				local okT, isT = pcall(function() return c:IsA("TextLabel") end)
				if okT and isT and type(c.Text) == "string" and c.Text ~= "" then
					out[#out + 1] = c.Text
				end
			end
		end)
	end
	return out
end

PACKX.buyBest = function(kind)
	local cash = PACKX.parseNum(PACKX.statOf("Cash"))
	local pg = guiRoot()
	if not pg then return false, "no PlayerGui" end
	local own = PACKX.ownScreen()
	local best, bestPrice = nil, -1
	pcall(function()
		for _, d in ipairs(pg:GetDescendants()) do
			local okB, isB = pcall(function() return d:IsA("GuiButton") end)
			if okB and isB then
				local skip = false
				if own then pcall(function() skip = d:IsDescendantOf(own) end) end
				if not skip then
					local okV, vis = pcall(function() return d.Visible end)
					if okV and vis ~= false then
						local hay = ""
						pcall(function() hay = tostring(d.Name):lower() end)
						pcall(function() if type(d.Text) == "string" then hay = hay .. " " .. d.Text:lower() end end)
						local hitKind = hay:find(kind, 1, true) or (kind == "coach" and hay:find("trainer", 1, true))
						if hitKind and (hay:find("buy", 1, true) or hay:find("purchase", 1, true)
							or hay:find("hire", 1, true) or hay:find("unlock", 1, true)) then
							local price = 0
							for _, t in ipairs(PACKX.cardTexts(d)) do
								local s = tostring(t)
								if s:find("%d") then
									local n = PACKX.parseNum(s)
									if n > price then price = n end
								end
							end
							if price > bestPrice and (cash <= 0 or price <= cash) then
								bestPrice, best = price, d
							end
						end
					end
				end
			end
		end
	end)
	if best then
		local okP, whyP = pressButton(best)
		if okP then
			return true, ("best %s bought · %s"):format(tostring(kind), bestPrice > 0 and fmt(bestPrice) or "ok")
		end
		log("buy press failed · " .. tostring(whyP), "amber")
	end
	if kind == "coach" then
		for _, p in ipairs({ "Coaches.Purchase", "Coaches.Buy", "Coaches.Hire", "Coaches.Upgrade", "Coaches.Equip" }) do
			local okR = callPath(p)
			if okR then return true, tostring(p) end
		end
	else
		for _, p in ipairs({ "Trails.Purchase", "Trails.Buy", "Trail.Purchase", "Trail.Buy", "Trails.Equip" }) do
			local okR = callPath(p)
			if okR then return true, tostring(p) end
		end
	end
	return false, "no " .. tostring(kind) .. " buy button found"
end

local function stealEntry(entry)
	if not entry or not entry.model or not entry.model.Parent then return false, "no_pack" end
	state.stealAbort = false
	ui.halt = false
	local tStart = os.clock()
	state.target = entry
	state.targetText = ("%s · luck %s · %s"):format(
		tostring(entry.name), tostring(entry.luck), entry.stage and tostring(entry.stage) or "?")
	if not (entry.stealPrompt and entry.stealPrompt.Parent) then
		entry.stealPrompt = stealPromptOf(entry.model, entry.position or entry.promptPos)
	end
	if not entry.stealPrompt then
		recordHistory(entry, false, "no steal prompt", 0)
		return false, "no_prompt"
	end
	entry.promptPos = promptAnchor(entry.stealPrompt) or entry.promptPos
	if entry.promptPos then entry.position = entry.promptPos end
	setPhase("stealing", "cyan")
	if state.autoTrain ~= false then
		local need, needSrc = PACKX.needSpeedFor(entry)
		local mine, mineSrc = PACKX.speedNow()
		state.speedText = ("%s speed (%s) · need %s (%s)"):format(
			fmt(mine), tostring(mineSrc), need > 0 and fmt(need) or "-", tostring(needSrc or "-"))
		if need > 0 and mine > 0 and mine < need and os.clock() >= (state.trainCooldownUntil or 0) then
			state.task = "train for speed"
			state.trainText = ("speed %s < %s (%s) → treadmill"):format(fmt(mine), fmt(need), tostring(needSrc))
			log("slow for " .. tostring(entry.name) .. " · " .. state.trainText, "amber")
			local okTr, whyTr = PACKX.train(need)
			state.trainCooldownUntil = os.clock() + 25
			state.trainText = "treadmill · " .. tostring(whyTr)
			log("treadmill · " .. tostring(whyTr), okTr and "green" or "amber")
			if ui.halt or state.stealAbort then
				recordHistory(entry, false, "halted", (os.clock() - tStart) * 1000)
				return false, "halted"
			end
			if refreshMoveRows then refreshMoveRows() end
		end
	end
	state.task = "travel to pack"
	local function promptDist()
		local hp = promptAnchor(entry.stealPrompt) or entry.promptPos or entry.position
		local hrp = getHRP()
		if not (hp and hrp) then return 0 end
		return Vector3.new(hp.X - hrp.Position.X, 0, hp.Z - hrp.Position.Z).Magnitude
	end
	local okT, whyT = travelTo(entry.position, {
		arrive = 4,
		maxTime = 35,
		stopWhen = function() return entry.model == nil or entry.model.Parent == nil end,
	})
	log(("travel to %s: %s (%.0f studs from prompt)"):format(
		tostring(entry.name), tostring(whyT), promptDist()), okT and "green" or "amber")
	if ui.halt or state.stealAbort then
		recordHistory(entry, false, "halted", (os.clock() - tStart) * 1000)
		return false, "halted"
	end
	if not (entry.model and entry.model.Parent) then
		recordHistory(entry, false, "pack gone", (os.clock() - tStart) * 1000)
		return false, "pack_gone"
	end
	-- walk right up to the prompt: fireproximityprompt only works inside the activation distance
	if promptDist() > 9 then
		state.task = "walk to prompt"
		local hp = promptAnchor(entry.stealPrompt) or entry.position
		local okC, whyC = travelTo(hp, { arrive = 2, maxTime = 15 })
		log(("walk to prompt: %s (%.0f studs)"):format(tostring(whyC), promptDist()), okC and "green" or "amber")
		if ui.halt or state.stealAbort then
			recordHistory(entry, false, "halted", (os.clock() - tStart) * 1000)
			return false, "halted"
		end
	end
	if not okT and promptDist() > 12 then
		recordHistory(entry, false, "travel_" .. tostring(whyT), (os.clock() - tStart) * 1000)
		return false, "travel_" .. tostring(whyT)
	end
	state.task = "steal prompt"
	local okG, whyG = grabPack(entry)
	log(("grab %s: %s"):format(tostring(entry.name), tostring(whyG)), okG and "green" or "amber")
	if not okG then
		recordHistory(entry, false, "grab_" .. tostring(whyG), (os.clock() - tStart) * 1000)
		return false, "grab_" .. tostring(whyG)
	end
	state.counts.steals = state.counts.steals + 1
	setPhase("carrying", "cyan")
	state.task = "travel home"
	if ui.halt or state.stealAbort then
		recordHistory(entry, true, "stolen · halted", (os.clock() - tStart) * 1000)
		setPhase("idle", "green")
		return true, "stolen"
	end
	local base = ownBase(true)
	if not base or not base.position then
		recordHistory(entry, true, "stolen · no base", (os.clock() - tStart) * 1000)
		log("stolen · no base / spawn found — placed skipped", "amber")
		setPhase("idle", "green")
		return true, "stolen"
	end
	state.baseText = ("%s · %s"):format(tostring(base.name), tostring(base.strategy))
	local okH, whyH = travelTo(base.position, {
		arrive = 8,
		stopWhen = function() return not carryEvidence() end,
	})
	log(("travel home: %s"):format(tostring(whyH)), okH and "green" or "amber")
	if ui.halt or state.stealAbort then
		recordHistory(entry, true, "halted home", (os.clock() - tStart) * 1000)
		setPhase("idle", "green")
		return true, "halted"
	end
	if not carryEvidence() then
		if okH then
			state.counts.placed = state.counts.placed + 1
			recordHistory(entry, true, "placed_early", (os.clock() - tStart) * 1000)
			return true, "placed_early"
		end
		recordHistory(entry, false, "carry_lost", (os.clock() - tStart) * 1000)
		return false, "carry_lost"
	end
	if not okH then
		recordHistory(entry, false, "return_" .. tostring(whyH), (os.clock() - tStart) * 1000)
		return false, "return_" .. tostring(whyH)
	end
	state.task = "place at base"
	setPhase("placing", "cyan")
	local okP, whyP = deliverPack(entry, base)
	log(("place: %s"):format(tostring(whyP)), okP and "green" or "amber")
	if not okP then
		recordHistory(entry, false, tostring(whyP), (os.clock() - tStart) * 1000)
		return false, whyP
	end
	state.counts.placed = state.counts.placed + 1
	recordHistory(entry, true, tostring(whyP), (os.clock() - tStart) * 1000)
	if state.sellOn then
		local okS, whyS = sellHeldNow()
		if okS then
			state.counts.sells = state.counts.sells + 1
			log("sell · " .. tostring(whyS), "green")
		end
	end
	if state.equipOn then
		local inst = findRemote("Packs.EquipBest")
		if inst then pcall(function() inst:InvokeServer() end) end
	end
	return true, whyP
end

local function runStealCycle()
	if state.busy then return false, "busy" end
	state.busy = true
	ui.halt = false
	state.stealAbort = false
	local ok, err = pcall(function()
		setPhase("scanning", "cyan")
		state.task = "stream zones + scan packs"
		local streamed = streamAllZones()
		local entries = scanPacks(false)
		local anyPrompt = false
		for _, e in ipairs(entries) do
			if e.stealPrompt then anyPrompt = true; break end
		end
		if #entries == 0 or not anyPrompt then
			local extra = scanPacks(true)
			local seen = {}
			for _, e in ipairs(entries) do seen[e.model] = true end
			for _, e in ipairs(extra) do
				if not seen[e.model] then
					entries[#entries + 1] = e
					seen[e.model] = true
				end
			end
			table.sort(entries, function(a, b)
				if a.score ~= b.score then return a.score > b.score end
				return (a.distance or 99999) < (b.distance or 99999)
			end)
		end
		state.packs = entries
		state.scannedAt = os.clock()
		state.zones = streamed
		if refreshPackList then refreshPackList() end
		if #entries == 0 then
			state.lastResult = "no packs found"
			log("self-fix · no packs found → next scan streams again", "amber")
			return
		end
		local tries = 0
		local lastWhy = "no target"
		local tried = {}
		while tries < 5 do
			if state.stealAbort or ui.halt then
				lastWhy = "halted"
				break
			end
			tries = tries + 1
			local target = nil
			local now = os.clock()
			local function okPick(e, pass)
				if not (e.model and e.model.Parent) then return false end
				if tried[e.model] then return false end
				if state.blacklist[e.model] and state.blacklist[e.model] >= now then return false end
				if pass == 0 then return e.inZone == true and e.stealPrompt ~= nil and e.stage ~= state.lastStage end
				if pass == 1 then return e.inZone == true and e.stealPrompt ~= nil end
				if pass == 2 then return e.stealPrompt ~= nil end
				return true
			end
			for pass = 0, 3 do
				for _, e in ipairs(entries) do
					if okPick(e, pass) then
						target = e
						break
					end
				end
				if target then break end
			end
			if not target then
				lastWhy = "no target"
				break
			end
			tried[target.model] = true
			state.task = "steal " .. tostring(target.name)
			local t0 = os.clock()
			local okS, whyS = stealEntry(target)
			state.lastResult = tostring(whyS or "?")
			if okS then
				-- stolen: do not loop on the same pack again, remember the zone so the next one differs
				state.blacklist[target.model] = os.clock() + 120
				state.lastStage = target.stage
				log("cycle done · " .. tostring(whyS), "green")
				setPhase("idle", "green")
				return
			end
			lastWhy = tostring(whyS or "?")
			state.blacklist[target.model] = os.clock() + 90
			state.lastStage = target.stage
			state.aiFixes = (state.aiFixes or 0) + 1
			log(("self-fix · try %d failed (%s · %.1fs) → next target"):format(tries, lastWhy, os.clock() - t0), "amber")
		end
		putError("cycle failed · " .. lastWhy)
		setPhase("idle", "amber")
	end)
	state.busy = false
	if not ok then
		putError("cycle crashed · " .. tostring(err))
		setPhase("idle", "red")
	end
	if refreshDash then refreshDash() end
	return ok, err
end

-- ============================================================
-- 6b. FLAGS · HISTORY · ANTI-AFK · INVENTORY · DUNGEON DASH
-- ============================================================
local function saveFlags()
	if type(writefile) ~= "function" then return end
	local flags = {
		steal = state.stealOn, sell = state.sellOn, claim = state.claimOn, tap = state.tapOn,
		equip = state.equipOn, rebirth = state.rebirthOn, antiAfk = state.antiAfk,
		autoLoad = state.autoLoad, autoEquip = state.autoEquip,
		autoScan = state.autoScan ~= false, autoTune = state.autoTune ~= false,
	}
	local ok, enc = pcall(function() return service("HttpService"):JSONEncode(flags) end)
	if ok and type(enc) == "string" then pcall(writefile, FLAGS_FILE, enc) end
end

local function queueAutoLoad()
	local code = "loadstring(game:HttpGet(\"" .. LOADER_URL .. "\"))()"
	local tried = false
	local q = getFn("queue_on_teleport")
	if q then
		tried = true
		local ok = pcall(q, code)
		if ok then return true end
	end
	if syn and type(syn.queue_on_teleport) == "function" then
		tried = true
		local ok = pcall(syn.queue_on_teleport, code)
		if ok then return true end
	end
	local q2 = getFn("queueonteleport") or getFn("setqueueonteleport")
	if q2 then
		tried = true
		local ok = pcall(q2, code)
		if ok then return true end
	end
	return false, tried and "queue failed" or "queue_on_teleport missing"
end

local function loadFlags()
	if state.flagsLoaded then return end
	state.flagsLoaded = true
	if type(readfile) ~= "function" then return end
	local okR, raw = pcall(readfile, FLAGS_FILE)
	if not okR or type(raw) ~= "string" or raw == "" then return end
	local ok, dec = pcall(function() return service("HttpService"):JSONDecode(raw) end)
	if not ok or type(dec) ~= "table" then return end
	state.autoLoad = dec.autoLoad == true
	if dec.antiAfk == false then state.antiAfk = false end
	if dec.autoScan == false then state.autoScan = false end
	if dec.autoTune == false then state.autoTune = false end
	if state.autoLoad then
		state.stealOn = dec.steal == true
		state.sellOn = dec.sell == true
		state.claimOn = dec.claim == true
		state.tapOn = dec.tap == true
		state.equipOn = dec.equip == true
		state.rebirthOn = dec.rebirth == true
		state.autoEquip = dec.autoEquip == true
	end
end

recordHistory = function(entry, ok, why, ms)
	local h = state.history
	h[#h + 1] = {
		t = os.date("%H:%M:%S"),
		name = entry and tostring(entry.name) or "-",
		luck = entry and tostring(entry.luck) or "-",
		stage = entry and (entry.stage and tostring(entry.stage) or "?") or "-",
		ok = ok == true,
		why = tostring(why or "?"),
		ms = ms or 0,
	}
	while #h > 60 do table.remove(h, 1) end
	if refreshDash then refreshDash() end
end

local function historyText()
	local h = state.history
	if #h == 0 then return "no steals yet" end
	local okN = 0
	for _, e in ipairs(h) do
		if e.ok then okN = okN + 1 end
	end
	local last = h[#h]
	return ("%d ok / %d · %s %s %s"):format(okN, #h, last.t, last.ok and "OK" or "FAIL", clip(last.name, 16))
end

local function historyReport()
	local lines = {}
	local h = state.history
	if #h == 0 then return { "  (empty)" } end
	for i = math.max(1, #h - 14), #h do
		local e = h[i]
		lines[#lines + 1] = ("  %s %s %-24s luck %-6s stage %-6s %s"):format(
			e.t, e.ok and "OK  " or "FAIL", clip(e.name, 24), tostring(e.luck), tostring(e.stage), clip(e.why, 24))
	end
	return lines
end

local function antiAfkTick(now)
	if not state.antiAfk or now < state.antiAfkAt then return end
	state.antiAfkAt = now + 45
	state.antiAfkTicks = state.antiAfkTicks + 1
	local sent = false
	local vim = nil
	pcall(function() vim = service("VirtualInputManager") end)
	if vim then
		pcall(function() vim:SendKeyEvent(true, Enum.KeyCode.RightShift, false, game) end)
		pcall(function() vim:SendKeyEvent(false, Enum.KeyCode.RightShift, false, game) end)
		sent = true
	end
	if not sent then
		local vu = nil
		pcall(function() vu = service("VirtualUser") end)
		if vu then
			pcall(function()
				vu:CaptureController()
				vu:ClickButton1(Vector2.new(0, 0), Enum.UserInputType.MouseButton1)
			end)
			sent = true
		end
	end
	if not sent then
		local kp = getFn("keypress") or getFn("keytap")
		if kp then
			pcall(kp, Enum.KeyCode.Space)
			sent = true
		end
	end
	if state.antiAfkTicks == 1 then
		log(sent and "anti-AFK armed · every 45s" or "anti-AFK · no input API found", sent and "cyan" or "amber")
	end
end

local RARITY_WORDS = {
	"absolute", "divinity", "divine", "godlike", "immortal", "mythical",
	"supreme", "exclusive", "legendary", "epic", "rare", "uncommon", "common",
}

local function rarityRankOf(text)
	local lower = tostring(text or ""):lower()
	for i, word in ipairs(RARITY_WORDS) do
		if lower:find(word, 1, true) then return #RARITY_WORDS - i + 1, word end
	end
	return 0, nil
end

local function recordDrop(name, source)
	local clean = tostring(name or "drop")
	if clean == "" then clean = "drop" end
	local key = clean:lower()
	for _, d in ipairs(state.drops) do
		if d.key == key then
			d.count = d.count + 1
			return
		end
	end
	local rank, word = rarityRankOf(clean)
	local d = {
		key = key, name = clip(clean, 42), count = 1,
		t = os.date("%H:%M:%S"), rank = rank, rarity = word or "", source = source or "drop",
	}
	state.drops[#state.drops + 1] = d
	while #state.drops > 60 do table.remove(state.drops, 1) end
	state.dropCount = state.dropCount + 1
	if not state.rarestDrop or rank > (state.rarestDrop.rank or 0) then
		state.rarestDrop = d
	end
	log(("drop · %s%s"):format(clip(clean, 36), word and (" · " .. word) or ""), "cyan")
end

local function refreshDungeonRefs()
	local refs = { waves = {}, pity = {}, reward = nil, rewardsList = nil, damage = nil }
	ui.dungeonRefs = refs
	local pg = guiRoot()
	if not pg then return refs end
	pcall(function()
		for _, d in ipairs(pg:GetDescendants()) do
			local okT, isT = pcall(function() return d:IsA("TextLabel") or d:IsA("TextButton") end)
			if okT and isT then
				local okV, rawT = pcall(function() return tostring(d.Text or "") end)
				local t = okV and stripTags(rawT) or ""
				if t ~= "" then
					local lower = t:lower()
					if lower:find("wave", 1, true) or lower:find("boss incoming", 1, true) or lower:find("skipped", 1, true) then
						local okVis, vis = pcall(function() return d.Visible end)
						if okVis and vis ~= false then refs.waves[#refs.waves + 1] = d end
					end
					if lower:find("pity", 1, true) or lower:find("absolute", 1, true) then
						refs.pity[#refs.pity + 1] = d
					end
				end
			end
		end
	end)
	pcall(function()
		local stack = { workspace }
		local n = 0
		while #stack > 0 and n < 5000 do
			local node = table.remove(stack)
			if node then
				for _, ch in ipairs(node:GetChildren()) do
					n = n + 1
					if n > 5000 then break end
					if ch:IsA("BillboardGui") or ch:IsA("SurfaceGui") then
						for _, d in ipairs(ch:GetDescendants()) do
							if d:IsA("TextLabel") or d:IsA("TextButton") then
								local okV, rawT = pcall(function() return tostring(d.Text or "") end)
								local t = okV and stripTags(rawT) or ""
								if t ~= "" then
									local lower = t:lower()
									if lower:find("wave", 1, true) then refs.waves[#refs.waves + 1] = d end
									if lower:find("pity", 1, true) or lower:find("absolute", 1, true) then
										refs.pity[#refs.pity + 1] = d
									end
								end
							end
						end
					elseif ch:IsA("Folder") or ch:IsA("Model") then
						stack[#stack + 1] = ch
					end
				end
			end
		end
	end)
	pcall(function()
		local hud = pg:FindFirstChild("DungeonHud")
		if hud then
			local defeat = hud:FindFirstChild("Defeat")
			if defeat then
				local panel = defeat:FindFirstChild("RewardsPanel")
				if panel then
					refs.reward = panel
					local list = panel:FindFirstChild("Rewards")
					if list then refs.rewardsList = list end
				end
			end
		end
		local notes = pg:FindFirstChild("Notifications")
		if notes then
			local combo = notes:FindFirstChild("Combo")
			if combo then refs.damage = combo:FindFirstChild("Damage") end
		end
	end)
	return refs
end

local function scanDropsUI()
	local refs = ui.dungeonRefs or refreshDungeonRefs()
	local list = refs and refs.rewardsList
	if not list then
		state.rewardVisible = false
		return
	end
	local visible = false
	pcall(function()
		visible = refs.reward ~= nil and refs.reward.Visible ~= false
	end)
	if not visible then
		state.rewardVisible = false
		return
	end
	if not state.rewardVisible then
		state.rewardVisible = true
		state.dungeonsDone = state.dungeonsDone + 1
		log(("dungeon rewards · #%d"):format(state.dungeonsDone), "green")
	end
	pcall(function()
		for _, child in ipairs(list:GetChildren()) do
			local okG, isGui = pcall(function() return child:IsA("GuiObject") end)
			if okG and isGui then
				local parts = {}
				pcall(function()
					if child:IsA("TextButton") or child:IsA("ImageButton") then
						if type(child.Text) == "string" and child.Text ~= "" then parts[#parts + 1] = child.Text end
					end
				end)
				pcall(function()
					for _, d in ipairs(child:GetDescendants()) do
						if d:IsA("TextLabel") and type(d.Text) == "string" and d.Text ~= "" then
							parts[#parts + 1] = d.Text
						end
					end
				end)
				local nm = "?"
				pcall(function() nm = tostring(child.Name) end)
				local text = table.concat(parts, " ")
				if text == "" then text = nm end
				local key = text:lower()
				if not state.dropSeen[key] then
					state.dropSeen[key] = true
					recordDrop(clip(text, 42), "rewards ui")
				end
			end
		end
	end)
end

local function readDungeonState(now)
	local refs = ui.dungeonRefs
	if not refs or now >= (ui.dungeonRefsAt or 0) then
		ui.dungeonRefsAt = now + 2.5
		refs = refreshDungeonRefs()
	end
	local waveNum, waveText = nil, nil
	for _, lab in ipairs(refs.waves or {}) do
		local ok, rawT = pcall(function() return tostring(lab.Text or "") end)
		local t = ok and stripTags(rawT) or ""
		if t ~= "" then
			local low = t:lower()
			if not low:find("counts from", 1, true) then
				local n = t:match("[Ww][Aa][Vv][Ee]%s*[:#]?%s*(%d+)")
				if n then
					local num = tonumber(n)
					if num and (not waveNum or num > waveNum) then
						waveNum = num
						waveText = t
					end
				elseif low:find("wave", 1, true) then
					pcall(function()
						local p = lab.Parent
						if p then
							for _, sib in ipairs(p:GetDescendants()) do
								if sib:IsA("TextLabel") or sib:IsA("TextButton") then
									local st = stripTags(tostring(sib.Text or ""))
									local num = tonumber(st:match("^%s*(%d+)%s*$"))
									if num and num > 0 and (not waveNum or num > waveNum) then
										waveNum = num
										waveText = t .. " " .. st
									end
								end
							end
						end
					end)
				end
			end
			local up = t:upper()
			if up:find("BOSS", 1, true) or up:find("SKIP", 1, true) then
				if waveText == nil or (not waveNum and #t > #waveText) then
					waveText = t
				end
			end
		end
	end
	if waveNum then
		if state.wave and waveNum ~= state.wave and waveNum > state.wave then
			state.wavesDone = state.wavesDone + 1
		end
		if waveNum > (state.waveMax or 0) then state.waveMax = waveNum end
		state.wave = waveNum
	end
	if waveText then state.waveText = clip(waveText, 44) end
	for _, lab in ipairs(refs.pity or {}) do
		local ok, rawT = pcall(function() return tostring(lab.Text or "") end)
		local t = ok and stripTags(rawT) or ""
		if t ~= "" then
			local a, b = t:match("[Pp][Ii][Tt][Yy]%s*[^%d]*(%d+)%s*/%s*(%d+)")
			if not a then a, b = t:match("(%d+)%s*/%s*(%d+)") end
			if a and b then
				state.pity = { cur = tonumber(a), max = tonumber(b), text = clip(t, 34) }
				break
			end
			if t:lower():find("pity", 1, true) then
				local got = false
				pcall(function()
					local p = lab.Parent
					if p then
						for _, sib in ipairs(p:GetDescendants()) do
							if not got and (sib:IsA("TextLabel") or sib:IsA("TextButton")) then
								local st = stripTags(tostring(sib.Text or ""))
								local x, y = st:match("(%d+)%s*/%s*(%d+)")
								if x and y then
									state.pity = { cur = tonumber(x), max = tonumber(y), text = clip(t .. " " .. st, 34) }
									got = true
								end
							end
						end
					end
				end)
				if got then break end
			end
		end
	end
	if refs.damage then
		local ok, t = pcall(function() return tostring(refs.damage.Text or "") end)
		if ok and t ~= "" and t ~= state.lastHitText then
			state.lastHitText = t
			state.hits = state.hits + 1
		end
	end
	local zone = "overworld"
	pcall(function()
		if (workspace:FindFirstChild("DungeonFighters") ~= nil) or (workspace:FindFirstChild("DungeonRoom") ~= nil) then
			zone = "dungeon"
		elseif workspace:FindFirstChild("DungeonLobby") ~= nil then
			zone = "lobby"
		end
	end)
	state.zone = zone
	local units = 0
	pcall(function()
		local f = workspace:FindFirstChild("DungeonFighters")
		local u = f and f:FindFirstChild("Units")
		if u then units = #u:GetChildren() end
	end)
	state.units = units
	if now >= (ui.enemiesAt or 0) then
		ui.enemiesAt = now + 1.5
		local enemies = 0
		pcall(function()
			local room = workspace:FindFirstChild("DungeonRoom")
			if room then
				for _, d in ipairs(room:GetDescendants()) do
					if d:IsA("Humanoid") then enemies = enemies + 1 end
				end
			end
		end)
		state.enemies = enemies
	end
	scanDropsUI()
end

local function guiTextsOf(obj)
	local parts = {}
	pcall(function()
		if obj:IsA("TextButton") or obj:IsA("ImageButton") or obj:IsA("TextLabel") then
			if type(obj.Text) == "string" and obj.Text ~= "" then parts[#parts + 1] = obj.Text end
		end
	end)
	pcall(function()
		for i, d in ipairs(obj:GetDescendants()) do
			if i > 40 then break end
			local okT, isT = pcall(function() return d:IsA("TextLabel") or d:IsA("TextButton") end)
			if okT and isT then
				local okV, t = pcall(function() return d.Text end)
				if okV and type(t) == "string" and t ~= "" then parts[#parts + 1] = t end
			end
		end
	end)
	return parts
end

local function itemScoreOf(parts, name)
	local rank = 0
	local boost = 0
	for _, raw in ipairs(parts) do
		local t = tostring(raw)
		local r = rarityRankOf(t)
		if r > rank then rank = r end
		local plus = t:match("%+(%d+%.?%d*)%%")
		if plus then boost = math.max(boost, tonumber(plus) or 0) end
		local mult = t:match("[xX](%d+%.?%d*)")
		if mult then
			local m = tonumber(mult) or 0
			if m < 100 then boost = math.max(boost, m * 100) end
		end
	end
	local nr = rarityRankOf(name)
	if nr > rank then rank = nr end
	return rank * 10000 + math.floor(boost), rank
end

local function findInventoryRoot()
	local pg = guiRoot()
	if not pg then return nil end
	local root = nil
	pcall(function()
		local bpg = pg:FindFirstChild("BackpackGui")
		local bp = bpg and bpg:FindFirstChild("Backpack")
		local inv = bp and bp:FindFirstChild("Inventory")
		if inv then root = inv end
	end)
	if root then return root end
	pcall(function()
		for _, d in ipairs(pg:GetChildren()) do
			local okN, n = pcall(function() return tostring(d.Name):lower() end)
			if okN and n:find("inventory", 1, true) and d:FindFirstChild("ScrollingFrame", true) then
				root = d
				break
			end
		end
	end)
	return root
end

local function inventoryVisible(inv)
	if not inv then return false end
	local vis = true
	pcall(function() vis = inv.Visible ~= false end)
	if not vis then return false end
	local p = inv.Parent
	local depth = 0
	while p and depth < 6 do
		local okV, v = pcall(function() return p.Visible end)
		if okV and v == false then return false end
		p = p.Parent
		depth = depth + 1
	end
	return true
end

local function scanInventory()
	local inv = findInventoryRoot()
	if not inv then return nil end
	local grid = nil
	pcall(function()
		local sf = inv:FindFirstChild("ScrollingFrame", true)
		if sf then grid = sf:FindFirstChild("UIGridFrame", true) or sf end
	end)
	if not grid then
		pcall(function()
			local best, bestN = nil, 0
			for _, d in ipairs(inv:GetDescendants()) do
				local okL, isL = pcall(function() return d:IsA("UIGridLayout") or d:IsA("UIListLayout") end)
				if okL and isL and d.Parent then
					local n = 0
					for _, c in ipairs(d.Parent:GetChildren()) do
						local okB, isB = pcall(function() return c:IsA("GuiButton") end)
						if okB and isB then n = n + 1 end
					end
					if n > bestN then best, bestN = d.Parent, n end
				end
			end
			if best and bestN > 0 then grid = best end
		end)
	end
	if not grid then grid = inv end
	local items = {}
	pcall(function()
		local list = {}
		if grid == inv then
			for _, d in ipairs(inv:GetDescendants()) do list[#list + 1] = d end
		else
			for _, d in ipairs(grid:GetChildren()) do list[#list + 1] = d end
		end
		for _, child in ipairs(list) do
			local okB, isB = pcall(function() return child:IsA("GuiButton") end)
			if okB and isB then
				local nm = "?"
				pcall(function() nm = tostring(child.Name) end)
				local texts = guiTextsOf(child)
				local first = texts[1] and tostring(texts[1]) or ""
				local hay = (nm .. " " .. first):lower()
				local skip = hay:find("close", 1, true) or hay:find("search", 1, true)
					or hay:find("equip", 1, true) or hay:find("unequip", 1, true)
					or hay:find("sort", 1, true) or hay:find("sell", 1, true)
				if not skip and (#texts > 0 or nm ~= "?") then
					local score, rank = itemScoreOf(texts, nm)
					items[#items + 1] = {
						btn = child, name = nm, texts = texts, score = score, rank = rank,
						key = (nm .. "|" .. table.concat(texts, "|")):lower(),
					}
				end
			end
		end
	end)
	table.sort(items, function(a, b)
		if a.score ~= b.score then return a.score > b.score end
		return a.key < b.key
	end)
	state.invCount = #items
	state.invItems = items
	return items, inventoryVisible(inv)
end

local function equipBestNow()
	local inv = findInventoryRoot()
	if not inv or not inventoryVisible(inv) then
		state.equipText = "open your inventory first"
		return false, state.equipText
	end
	local items = scanInventory()
	if not items or #items == 0 then
		state.equipText = "inventory grid empty"
		return false, state.equipText
	end
	local best = items[1]
	pcall(function() pressButton(best.btn) end)
	task.wait(0.16)
	local equipBtn = nil
	pcall(function()
		for _, d in ipairs(inv:GetDescendants()) do
			local okB, isB = pcall(function() return d:IsA("TextButton") or d:IsA("ImageButton") end)
			if okB and isB then
				local okV, vis = pcall(function() return d.Visible end)
				if okV and vis ~= false then
					local first = ""
					local texts = guiTextsOf(d)
					if texts[1] then first = tostring(texts[1]) end
					local nm = (tostring(d.Name) .. " " .. first):lower()
					if nm:find("equip", 1, true) and not nm:find("unequip", 1, true) then
						equipBtn = d
						break
					end
				end
			end
		end
	end)
	if equipBtn then
		pcall(function() pressButton(equipBtn) end)
	end
	state.lastEquipKey = best.key
	state.equipText = ("best %s · score %d%s"):format(
		clip(best.name, 16), best.score, equipBtn and " · equipped" or " · pressed")
	log("equip best · " .. clip(best.name, 24) .. (equipBtn and " · equip button" or ""), "green")
	return true, state.equipText
end

local function autoEquipTick(now)
	if not state.autoEquip or now < state.equipAt then return end
	state.equipAt = now + 6
	local inv = findInventoryRoot()
	if inv and inventoryVisible(inv) then
		local items = scanInventory()
		if items and items[1] and items[1].key ~= state.lastEquipKey then
			if now - (ui.lastEquipAt or 0) > 2 then
				ui.lastEquipAt = now
				equipBestNow()
			end
		end
	else
		state.equipText = "inventory closed"
	end
end

stripTags = function(text)
	local s = tostring(text or "")
	if s:find("<", 1, true) then
		pcall(function() s = s:gsub("<[^>]->", "") end)
	end
	return s
end

local INVX = {}

INVX.findCategoryTabs = function()
	local tabs = {}
	local words = { "items", "gears", "mounts", "units", "packs", "auras" }
	local pg = guiRoot()
	if not pg then return tabs end
	local inv = findInventoryRoot()
	local grid = nil
	if inv then
		pcall(function()
			local sf = inv:FindFirstChild("ScrollingFrame", true)
			if sf then grid = sf:FindFirstChild("UIGridFrame", true) or sf end
		end)
	end
	pcall(function()
		local bpg = pg:FindFirstChild("BackpackGui")
		if not bpg then return end
		local seen = {}
		for _, d in ipairs(bpg:GetDescendants()) do
			local okB, isB = pcall(function() return d:IsA("GuiButton") end)
			if okB and isB then
				local okV, vis = pcall(function() return d.Visible end)
				local inGrid = false
				if grid then pcall(function() inGrid = d:IsDescendantOf(grid) end) end
				if okV and vis ~= false and not inGrid then
					local hay = ""
					pcall(function() hay = tostring(d.Name):lower() end)
					pcall(function()
						local own = d.Text
						if type(own) == "string" then hay = hay .. " " .. own:lower() end
					end)
					for _, word in ipairs(words) do
						if not seen[word] and hay:find(word, 1, true) then
							seen[word] = true
							tabs[#tabs + 1] = { word = word:upper(), btn = d }
							break
						end
					end
				end
			end
		end
	end)
	return tabs
end

INVX.itemImageOf = function(btn)
	local img = nil
	local function readImg(d)
		if img then return end
		pcall(function()
			if d:IsA("ImageLabel") or d:IsA("ImageButton") then
				local im = d.Image
				if type(im) == "string" and im ~= "" then
					img = { image = im, color = d.ImageColor3 }
					pcall(function()
						img.offX = d.ImageRectOffset.X
						img.offY = d.ImageRectOffset.Y
						img.szX = d.ImageRectSize.X
						img.szY = d.ImageRectSize.Y
					end)
				end
			end
		end)
	end
	pcall(function()
		if btn:IsA("ImageLabel") or btn:IsA("ImageButton") then
			local im = btn.Image
			if type(im) == "string" and im ~= "" then
				img = { image = im, color = btn.ImageColor3 }
				pcall(function()
					img.offX = btn.ImageRectOffset.X
					img.offY = btn.ImageRectOffset.Y
					img.szX = btn.ImageRectSize.X
					img.szY = btn.ImageRectSize.Y
				end)
			end
		end
	end)
	if not img then
		pcall(function()
			for _, d in ipairs(btn:GetDescendants()) do
				if not img and d ~= btn and (d:IsA("ImageLabel") or d:IsA("ImageButton")) then
					readImg(d)
				end
				if img then break end
			end
		end)
	end
	return img
end

INVX.countTextOf = function(texts)
	local count = ""
	for _, raw in ipairs(texts or {}) do
		local t = tostring(raw)
		local c = t:match("^%s*[xX](%d+)%s*$")
		if c then count = "x" .. c; break end
	end
	return count
end

INVX.STAT_LABEL = {
	size = "SIZE", damage = "DMG", health = "HP", money = "MONEY",
	luck = "LUCK", boost = "BOOST", speed = "SPEED", value = "VALUE",
	income = "INCOME", level = "LEVEL", grade = "GRADE",
}
INVX.STAT_ORDER = { "income", "level", "size", "damage", "health", "money", "luck", "boost", "speed", "value", "grade" }
INVX.STAT_DEFS = {
	{ key = "size", words = { "size", "scale" } },
	{ key = "damage", words = { "damage", "dmg", "dps", "attack", "power", "strength" } },
	{ key = "health", words = { "health", "hp", "life" } },
	{ key = "money", words = { "money", "income", "cash", "coins", "earn", "profit" } },
	{ key = "luck", words = { "luck" } },
	{ key = "boost", words = { "boost", "multiplier" } },
	{ key = "speed", words = { "speed", "walkspeed" } },
	{ key = "value", words = { "value", "cost", "price", "sell", "worth" } },
}

INVX.hasWord = function(lower, word)
	local i = 1
	while true do
		local s, e = lower:find(word, i, true)
		if not s then return nil end
		local before = s > 1 and lower:sub(s - 1, s - 1) or " "
		if not before:match("%a") then return s, e end
		i = e + 1
	end
end

INVX.numberOf = function(str)
	local s = tostring(str or ""):lower()
	while true do
		local fixed = s:gsub("(%d),(%d%d%d)", "%1%2")
		if fixed == s then break end
		s = fixed
	end
	s = s:gsub("(%d),(%d)", "%1.%2")
	local digits, suffix = s:match("([%d]+%.?%d*)([kmbt]?)")
	local v = tonumber(digits or "") or 0
	if suffix == "k" then v = v * 1e3
	elseif suffix == "m" then v = v * 1e6
	elseif suffix == "b" then v = v * 1e9
	elseif suffix == "t" then v = v * 1e12 end
	local pct = s:find("%%", 1, true) ~= nil
	return v, pct
end

INVX.parseStats = function(texts)
	local stats = { rarityRank = 0 }
	local function cleanText(raw)
		local s = stripTags(raw)
		s = s:gsub("%s+", " ")
		s = s:gsub("^%s+", "")
		s = s:gsub("%s+$", "")
		return s
	end
	local function valueOf(clean, word)
		local wl = tostring(word)
		local at = clean:lower():find(wl, 1, true)
		local colon = clean:find(":", 1, true) or clean:find("=", 1, true)
		local value = ""
		if colon then
			value = clean:sub(colon + 1)
		elseif at then
			local after = clean:sub(at + #wl)
			local before = clean:sub(1, at - 1)
			if after:match("%d") then
				value = after
			elseif before:match("%d") then
				value = before
			end
		end
		value = value:gsub("^[%s%-–—·•|]+", ""):gsub("%s+$", "")
		if #value > 20 then value = value:sub(1, 20) end
		return value
	end
	for _, raw in ipairs(texts or {}) do
		local clean = cleanText(raw)
		if clean ~= "" then
			local lower = clean:lower()
			local rank, word = rarityRankOf(clean)
			if rank > (stats.rarityRank or 0) then
				stats.rarityRank = rank
				stats.rarity = word or ""
			end
			if stats.mutated == nil then
				local mut = nil
				if INVX.hasWord(lower, "mutat") then
					mut = clean
					local colon = clean:find(":", 1, true)
					if colon then mut = clean:sub(colon + 1) end
				else
					local colon = clean:find(":", 1, true)
					if colon then
						local tail = clean:sub(colon + 1)
						local tl = tail:lower()
						if INVX.hasWord(tl, "shiny") or INVX.hasWord(tl, "golden") or INVX.hasWord(tl, "rainbow")
							or INVX.hasWord(tl, "gilded") or INVX.hasWord(tl, "divine") then
							mut = tail
						end
					end
				end
				if mut == nil and #clean <= 16 then
					for _, word in ipairs({ "shiny", "hybrid", "secret", "divine", "awakened", "easter",
						"golden", "emerald", "diamond", "cursed", "transcendent", "rainbow", "ghostly",
						"metallic", "neon", "galaxy", "frost", "solar", "candy", "lunar" }) do
						if INVX.hasWord(lower, word) then
							mut = clean
							break
						end
					end
				end
				if mut then
					mut = mut:gsub("^[%s%-–—·•|]+", ""):gsub("%s+$", "")
					local ml = mut:lower()
					if mut ~= "" and #mut <= 24 and ml ~= "none" and ml ~= "no" and ml ~= "-" then
						stats.mutated = mut
					end
				end
			end
			if stats.level == nil then
				local lvl = clean:match("[Ll][Vv][Ll]?%.?%s*(%d+)") or clean:match("[Ll]evel%s*(%d+)")
				if lvl then
					stats.level = { text = "Lvl " .. lvl, num = tonumber(lvl) or 0 }
				end
			end
			if stats.income == nil then
				local yen = clean:match("([%d%,%.]+)%s*¥") or clean:match("¥%s*([%d%,%.]+)")
				if yen then
					local n = INVX.numberOf(yen)
					if n > 0 then stats.income = { text = yen .. "¥/s", num = n } end
				end
			end
			for _, def in ipairs(INVX.STAT_DEFS) do
				if stats[def.key] == nil then
					for _, word in ipairs(def.words) do
						if INVX.hasWord(lower, word) then
							local value = valueOf(clean, word)
							if value ~= "" then
								local num, pct = INVX.numberOf(value)
								stats[def.key] = { text = value, num = num, pct = pct }
								if def.key == "boost" then
									stats.boostNum = pct and num or (num * 100)
								end
							end
							break
						end
					end
				end
			end
			if stats.boost == nil then
				local plus = clean:match("(%+%d+%.?%d*)%%")
				if plus then
					local num = tonumber(plus:match("%d+%.?%d*")) or 0
					stats.boost = { text = plus .. "%", num = num, pct = true }
					stats.boostNum = num
				end
			end
		end
	end
	return stats
end

INVX.ownScreen = function()
	if ui.gui then return ui.gui end
	if ui.root then
		local scr = nil
		pcall(function() scr = ui.root:FindFirstAncestorWhichIsA("ScreenGui") end)
		return scr
	end
	return nil
end

INVX.findInventoryButton = function()
	local pg = guiRoot()
	if not pg then return nil end
	local own = INVX.ownScreen()
	local inv = findInventoryRoot()
	local best, bestScore = nil, 0
	pcall(function()
		for _, d in ipairs(pg:GetDescendants()) do
			local okB, isB = pcall(function() return d:IsA("GuiButton") end)
			if okB and isB then
				local okV, vis = pcall(function() return d.Visible end)
				if okV and vis ~= false then
					local skip = false
					if own then pcall(function() skip = d:IsDescendantOf(own) end) end
					if not skip and inv then pcall(function() skip = d:IsDescendantOf(inv) end) end
					if not skip then
						local name, text = "", ""
						pcall(function() name = tostring(d.Name) end)
						pcall(function() if type(d.Text) == "string" then text = d.Text end end)
						local hay = (name .. " " .. stripTags(text)):lower()
						local score = 0
						if hay:find("inventory", 1, true) then
							score = 6
						elseif hay:find("backpack", 1, true) then
							score = 5
						elseif hay:find("bag", 1, true) then
							score = 4
						elseif hay:find("units", 1, true) or hay:find("packs", 1, true)
							or hay:find("gears", 1, true) or hay:find("auras", 1, true) then
							score = 2
						end
						if score > 0 then
							if hay:find("close", 1, true) or hay:find("equip", 1, true) or hay:find("search", 1, true)
								or hay:find("sort", 1, true) or hay:find("sell", 1, true) or hay:find("delete", 1, true)
								or hay:find("unequip", 1, true) then
								score = 0
							end
							if name:lower() == "x" then score = 0 end
						end
						if score > bestScore then
							bestScore = score
							best = d
						end
					end
				end
			end
		end
	end)
	return best
end

INVX.ensureOpen = function()
	local inv = findInventoryRoot()
	if inv and inventoryVisible(inv) then return true, inv, "open" end
	if ui.invOpening then return false, inv, "opening inventory…" end
	local btn = INVX.findInventoryButton()
	if not btn then
		return false, inv, inv and "inventory closed" or "inventory not found"
	end
	ui.invOpening = true
	pcall(function() pressButton(btn) end)
	for _ = 1, 20 do
		task.wait(0.05)
		local now = findInventoryRoot()
		if now and inventoryVisible(now) then
			task.wait(0.14)
			ui.invOpening = false
			return true, findInventoryRoot() or now, "opened"
		end
	end
	ui.invOpening = false
	return false, inv, "open button did not open the inventory"
end

INVX.panelTexts = function(inv, grid)
	local out = {}
	local pg = guiRoot()
	if not pg then return out end
	local top = nil
	pcall(function()
		local p = inv
		while p and p.Parent and p.Parent ~= pg do p = p.Parent end
		top = p
	end)
	if not top then return out end
	local own = INVX.ownScreen()
	local n = 0
	pcall(function()
		for _, d in ipairs(top:GetDescendants()) do
			n = n + 1
			if n > 800 then break end
			local okT, isT = pcall(function() return d:IsA("TextLabel") or d:IsA("TextButton") end)
			if okT and isT then
				local skip = false
				if grid then pcall(function() skip = d:IsDescendantOf(grid) end) end
				if not skip and own then pcall(function() skip = d:IsDescendantOf(own) end) end
				if not skip then
					local okV, vis = pcall(function() return d.Visible end)
					if okV and vis ~= false then
						local okX, txt = pcall(function() return d.Text end)
						if okX and type(txt) == "string" and txt ~= "" then
							out[#out + 1] = txt
						end
					end
				end
			end
		end
	end)
	return out
end

INVX.smartScore = function(it)
	local stats = (type(it) == "table" and it.stats) or {}
	local score = 0
	local rr = tonumber(stats.rarityRank) or tonumber(it and it.rank) or 0
	score = score + rr * 1000000
	local function numOf(key)
		local s = stats[key]
		if type(s) == "table" then return tonumber(s.num) or 0 end
		return 0
	end
	local function decade(v)
		if v <= 0 then return 0 end
		return math.log(v + 1) / 2.302585
	end
	score = score + math.min(900000, decade(numOf("damage")) * 45000)
	score = score + math.min(400000, decade(numOf("health")) * 15000)
	score = score + math.min(900000, decade(numOf("money")) * 40000)
	score = score + math.min(900000, decade(numOf("income")) * 50000)
	score = score + math.min(200000, decade(numOf("level")) * 20000)
	score = score + math.min(500000, decade(numOf("luck")) * 30000)
	score = score + math.min(200000, decade(numOf("speed")) * 8000)
	score = score + math.min(150000, decade(numOf("value")) * 8000)
	local boost = tonumber(stats.boostNum) or 0
	if boost > 0 then score = score + math.min(600000, boost * 1000) end
	if type(stats.mutated) == "string" and stats.mutated ~= "" then
		score = score + 500000
		local ml = stats.mutated:lower()
		if ml:find("rainbow", 1, true) or ml:find("secret", 1, true) or ml:find("divine", 1, true)
			or ml:find("godly", 1, true) or ml:find("shiny", 1, true) then
			score = score + 300000
		end
	end
	local count = tonumber(tostring(it and it.count or ""):match("%d+")) or 0
	score = score + math.min(count, 99) * 10
	local cat = tostring(it and it.cat or ""):upper()
	local catMul = 1
	if cat:find("UNIT", 1, true) then
		catMul = 1
	elseif cat:find("GEAR", 1, true) or cat:find("AURA", 1, true) then
		catMul = 0.9
	elseif cat:find("PACK", 1, true) then
		catMul = 0.85
	elseif cat:find("MOUNT", 1, true) then
		catMul = 0.7
	elseif cat:find("ITEM", 1, true) then
		catMul = 0.6
	end
	return math.floor(score * catMul)
end

INVX.bestLine = function(it)
	if type(it) ~= "table" then return "-" end
	local stats = it.stats or {}
	local bits = {}
	for _, k in ipairs(INVX.STAT_ORDER) do
		local s = stats[k]
		if type(s) == "table" and type(s.text) == "string" and s.text ~= "" then
			bits[#bits + 1] = (INVX.STAT_LABEL[k] or string.upper(k)) .. " " .. tostring(s.text)
		end
	end
	if type(stats.mutated) == "string" and stats.mutated ~= "" then
		bits[#bits + 1] = "MUT " .. tostring(stats.mutated)
	end
	if #bits == 0 then return "-" end
	return clip(table.concat(bits, " · "), 36)
end

INVX.invHead = function()
	local scanning = ui.invScanning == true or ui.invOpening == true
	if ui.invScanPill then
		if scanning then
			ui.invScanPill.Text = "SCANNING…"
			ui.invScanPill.BackgroundColor3 = COLOR.amber
			ui.invScanPill.TextColor3 = COLOR.bg
		elseif state.autoScan ~= false then
			ui.invScanPill.Text = "AUTO SCAN · 2s"
			ui.invScanPill.BackgroundColor3 = COLOR.cyan
			ui.invScanPill.TextColor3 = COLOR.bg
		else
			ui.invScanPill.Text = "AI OFF"
			ui.invScanPill.BackgroundColor3 = COLOR.raised
			ui.invScanPill.TextColor3 = COLOR.muted
		end
	end
	if ui.invDesc then
		local list = state.invAll or {}
		if scanning then
			ui.invDesc.Text = ("auto scanning… %s"):format(clip(tostring(state.invText or ""), 34))
		elseif #list > 0 then
			ui.invDesc.Text = ("%s · best %s"):format(clip(tostring(state.invText or "-"), 16), clip(tostring(list[1] and list[1].name or "-"), 18))
		else
			ui.invDesc.Text = ("%s · reads the game UI without opening it"):format(clip(tostring(state.invText or "-"), 18))
		end
	end
end

INVX.catOf = function(inst)
	local p = inst
	for _ = 1, 8 do
		p = p and p.Parent
		if not p then break end
		local n = ""
		pcall(function() n = tostring(p.Name):lower() end)
		if n:find("unit", 1, true) then return "UNITS" end
		if n:find("gear", 1, true) then return "GEARS" end
		if n:find("aura", 1, true) then return "AURAS" end
		if n:find("pack", 1, true) then return "PACKS" end
		if n:find("item", 1, true) then return "ITEMS" end
		if n:find("mount", 1, true) then return "MOUNTS" end
	end
	return "UNITS"
end

-- workaround scan: read the game's unit cards straight out of PlayerGui, open or hidden.
-- it finds the "Lvl N" / "N ¥" labels, then walks up to the first ancestor that also
-- holds the artwork — the card root can be a button, a frame or an image.
INVX.collectCards = function()
	local pg = guiRoot()
	if not pg then return {} end
	local own = INVX.ownScreen()
	local cards, seen, labels = {}, {}, {}
	local n = 0
	pcall(function()
		for _, d in ipairs(pg:GetDescendants()) do
			n = n + 1
			if n > 14000 then break end
			local okT, isT = pcall(function() return d:IsA("TextLabel") or d:IsA("TextButton") end)
			if okT and isT then
				local okX, text = pcall(function() return d.Text end)
				if okX and type(text) == "string" and text ~= "" then
					if text:match("[Ll][Vv][Ll]?%.?%s*%d+") or text:find("¥", 1, true) then
						labels[#labels + 1] = d
					end
				end
			end
		end
	end)
	local function isOwn(inst)
		local skip = false
		if own then pcall(function() skip = inst:IsDescendantOf(own) end) end
		return skip
	end
	for _, label in ipairs(labels) do
		if not isOwn(label) then
			local card = nil
			local cur = label
			for _ = 1, 5 do
				cur = cur and cur.Parent
				if not cur or cur == pg then break end
				local hasImage, textCount = false, 0
				pcall(function()
					for _, c in ipairs(cur:GetDescendants()) do
						if c:IsA("TextLabel") or c:IsA("TextButton") then textCount = textCount + 1 end
						if not hasImage and (c:IsA("ImageLabel") or c:IsA("ImageButton")) then
							local okI, img = pcall(function() return c.Image end)
							if okI and type(img) == "string" and img ~= "" then hasImage = true end
						end
					end
				end)
				if hasImage and textCount >= 2 then
					card = cur
					break
				end
			end
			if card and not seen[card] then
				seen[card] = true
				local texts, image = {}, nil
				pcall(function()
					for _, c in ipairs(card:GetDescendants()) do
						if #texts < 20 and (c:IsA("TextLabel") or c:IsA("TextButton")) then
							local okX, t = pcall(function() return c.Text end)
							if okX and type(t) == "string" and t ~= "" then texts[#texts + 1] = t end
						end
						if image == nil and (c:IsA("ImageLabel") or c:IsA("ImageButton")) then
							local okI, img = pcall(function() return c.Image end)
							if okI and type(img) == "string" and img ~= "" then image = img end
						end
					end
				end)
				if #texts > 0 then
					cards[#cards + 1] = { btn = card, texts = texts, image = image, cat = INVX.catOf(card) }
				end
			end
		end
	end
	return cards
end

-- mount the InventoryDashboard package inside the INV tab (falls back to the built-in list)
INVX.mountDashboard = function()
	if ui.collectionApp then return true end
	if ui.collectionLoading then return false end
	if not ui.invView then return false end
	ui.collectionLoading = true
	local host = new("Frame", {
		Parent = ui.invView, Name = "CollectionHost",
		Position = UDim2.fromOffset(0, 0),
		Size = UDim2.new(1, 0, 1, 0),
		BackgroundTransparency = 1, BorderSizePixel = 0,
		ClipsDescendants = true,
	})
	host.ZIndex = 5
	for _, child in ipairs(ui.invView:GetChildren()) do
		if child ~= host and child:IsA("GuiObject") then child.Visible = false end
	end
	local base = string.match(LOADER_URL, "^(.*/)") or ""
	local ok, err = pcall(function()
		local src = nil
		local okG, body = pcall(function() return game:HttpGet(base .. "InventoryDashboard/embed.luau") end)
		if okG and type(body) == "string" and #body > 0 then src = body end
		if not src then error("embed.luau download failed") end
		local chunk, cerr = loadstring(src, "InventoryDashboard/embed.luau")
		if chunk == nil then error("compile error: " .. tostring(cerr)) end
		local mount = chunk()
		if type(mount) ~= "function" then error("embed did not return a mount function") end
		local app = mount(host)
		if type(app) ~= "table" then error("dashboard did not start") end
		ui.collectionApp = app
	end)
	ui.collectionLoading = false
	if not ok then
		ui.collectionApp = nil
		pcall(function() host:Destroy() end)
		for _, child in ipairs(ui.invView:GetChildren()) do
			if child:IsA("GuiObject") and child.Name ~= "InvEmpty" then child.Visible = true end
		end
		log("collection dashboard · " .. tostring(err) .. " · built-in list shown", "amber")
		return false
	end
	log("collection dashboard mounted in the INV tab", "green")
	return true
end

INVX.findUnitsButton = function()
	local pg = guiRoot()
	if not pg then return nil end
	local own = INVX.ownScreen()
	local found = nil
	pcall(function()
		for _, d in ipairs(pg:GetDescendants()) do
			if not found and d:IsA("GuiButton") then
				local skip = false
				if own then pcall(function() skip = d:IsDescendantOf(own) end) end
				if not skip then
					local vis = true
					pcall(function() vis = d.Visible ~= false end)
					if vis then
						local hay = ""
						pcall(function() hay = tostring(d.Name):lower() end)
						pcall(function() if type(d.Text) == "string" then hay = hay .. " " .. d.Text:lower() end end)
						if hay:find("units", 1, true) then
							if not hay:find("search", 1, true) and not hay:find("equip", 1, true) then
								found = d
								break
							end
						end
					end
				end
			end
		end
	end)
	return found
end

INVX.scanInventoryAll = function(maxDetail)
	state.invText = "scanning…"
	if INVX.invHead then INVX.invHead() end
	local cards = INVX.collectCards()
	if #cards == 0 and os.clock() >= (ui.invNudgeAt or 0) then
		-- the game builds its Units cards when the screen is first shown: tap UNITS, read, tap again
		ui.invNudgeAt = os.clock() + 15
		local btn = INVX.findUnitsButton()
		if btn then
			pcall(function() pressButton(btn) end)
			task.wait(0.35)
			cards = INVX.collectCards()
			pcall(function() pressButton(btn) end)
			task.wait(0.12)
		end
	end
	local all = {}
	local selected = 0
	for _, card in ipairs(cards) do
		local parts = card.texts
		local stats = INVX.parseStats(parts)
		local label, bestLen = "", 0
		for _, p in ipairs(parts) do
			local pl = stripTags(p)
			if pl ~= "" and not pl:match("^%s*[xX]?%d+%s*$") and not pl:match("^[Ll][Vv][Ll]?%.") and not pl:find("¥", 1, true) then
				local lower = pl:lower()
				if not lower:find("equipped", 1, true) and not lower:find("locked", 1, true) then
					if #pl > bestLen then bestLen = #pl; label = pl end
				end
			end
		end
		if label == "" then
			pcall(function() label = tostring(card.btn.Name) end)
		end
		local inc = (stats.income and tonumber(stats.income.num)) or 0
		local rr = tonumber(stats.rarityRank) or 0
		local equipped = false
		for _, raw in ipairs(parts) do
			local lo = tostring(raw):lower()
			if raw == "✓" or raw == "✔" or (lo:find("equipped", 1, true) and not lo:find("unequipped", 1, true)) then
				equipped = true
				break
			end
		end
		local img = nil
		if card.image then img = { image = card.image } end
		if not img then img = INVX.itemImageOf(card.btn) end
		all[#all + 1] = {
			cat = card.cat, name = clip(label, 26), rawName = tostring(card.btn.Name or label),
			count = INVX.countTextOf(parts), texts = parts,
			score = inc + rr * 100, rank = rr, stats = stats,
			equipped = equipped, img = img, btn = card.btn,
			key = (tostring(card.btn.Name) .. "|" .. tostring(label) .. "|" .. table.concat(parts, "|")):lower(),
		}
	end
	if #all > 0 then
		local inv = findInventoryRoot()
		if inv then
			local deep = INVX.parseStats(INVX.panelTexts(inv, nil))
			for i = 1, #all do
				if i > 6 then break end
				for k, v in pairs(deep) do
					if type(k) == "string" and all[i].stats[k] == nil and k ~= "rarityRank" and k ~= "rarity" then
						all[i].stats[k] = v
					end
				end
			end
		end
	end
	for _, it in ipairs(all) do
		it.smart = INVX.smartScore(it)
	end
	local catOrder = { UNITS = 1, ITEMS = 2, GEARS = 3, AURAS = 4, PACKS = 5, MOUNTS = 6, INV = 9 }
	local function catRank(cat)
		local c = tostring(cat or ""):upper()
		local n = catOrder[c]
		if n then return n end
		if c:find("UNIT", 1, true) then return 1 end
		if c:find("ITEM", 1, true) then return 2 end
		if c:find("GEAR", 1, true) then return 3 end
		if c:find("AURA", 1, true) then return 4 end
		if c:find("PACK", 1, true) then return 5 end
		if c:find("MOUNT", 1, true) then return 6 end
		return 8
	end
	table.sort(all, function(a, b)
		if a.smart ~= b.smart then return a.smart > b.smart end
		if a.score ~= b.score then return a.score > b.score end
		return tostring(a.key) < tostring(b.key)
	end)
	for i, it in ipairs(all) do it.order = i end
	table.sort(all, function(a, b)
		local ca, cb = catRank(a.cat), catRank(b.cat)
		if ca ~= cb then return ca < cb end
		if a.smart ~= b.smart then return a.smart > b.smart end
		if a.score ~= b.score then return a.score > b.score end
		return tostring(a.key) < tostring(b.key)
	end)
	local prevCount = state.invCount or 0
	state.invAll = all
	state.invAllAt = os.clock()
	state.invCount = #all
	if #all == 0 then
		state.invText = "no unit cards in the game UI yet"
	else
		state.invText = ("%d cards · %d stats read"):format(#all, selected)
		if #all ~= prevCount then log(("auto scan · %d cards · best %s"):format(#all, tostring(all[1] and all[1].name or "-")), "cyan") end
	end
	if INVX.invHead then INVX.invHead() end
	if refreshInv then refreshInv() end
	if INVX.refreshRank then INVX.refreshRank() end
	return #all > 0, state.invText
end

INVX.equipItem = function(item)
	if not item or not item.btn or not item.btn.Parent then
		state.equipText = "item gone — scan again"
		return false, state.equipText
	end
	pcall(function() pressButton(item.btn) end)
	task.wait(0.16)
	local equipBtn = nil
	local inv = findInventoryRoot()
	if inv then
		pcall(function()
			for _, d in ipairs(inv:GetDescendants()) do
				local okB, isB = pcall(function() return d:IsA("TextButton") or d:IsA("ImageButton") end)
				if okB and isB then
					local okV, vis = pcall(function() return d.Visible end)
					if okV and vis ~= false then
						local first = ""
						local texts = guiTextsOf(d)
						if texts[1] then first = tostring(texts[1]) end
						local nm = (tostring(d.Name) .. " " .. first):lower()
						if nm:find("equip", 1, true) and not nm:find("unequip", 1, true) then
							equipBtn = d
							break
						end
					end
				end
			end
		end)
	end
	if equipBtn then pcall(function() pressButton(equipBtn) end) end
	state.equipText = ("equipped %s%s"):format(clip(item.name, 20), equipBtn and "" or " (pressed)")
	log("equip · " .. clip(item.name, 26) .. (equipBtn and " · equip button" or ""), "green")
	return true, state.equipText
end

-- ============================================================
-- 7. UI KIT + WIDGETS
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

local function gradient(obj, from, to)
	local ok, g = pcall(function() return Instance.new("UIGradient") end)
	if ok and g then
		local okC = pcall(function()
			g.Color = ColorSequence.new(from or COLOR.cyan, to or COLOR.violet)
		end)
		if okC then
			g.Parent = obj
			return g
		end
	end
	return nil
end

local function autoCanvas(scroll, layout)
	local function update()
		-- + 44 px of extra room at the bottom so the last button scrolls clear of the log bar
		scroll.CanvasSize = UDim2.new(0, scroll.AbsoluteSize.X, 0, layout.AbsoluteContentSize.Y + 44)
	end
	layout:GetPropertyChangedSignal("AbsoluteContentSize"):Connect(update)
	scroll:GetPropertyChangedSignal("AbsoluteSize"):Connect(update)
	update()
	return update
end

local function buildSwitch(parent, yCenter)
	local track = new("TextButton", {
		Parent = parent,
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -12, 0, yCenter or 23),
		Size = UDim2.fromOffset(46, 24),
		BackgroundTransparency = 0, BorderSizePixel = 0, AutoButtonColor = false,
		BackgroundColor3 = COLOR.off,
		Text = "",
	})
	corner(track, 12)
	stroke(track, COLOR.line, 1)
	local knob = new("Frame", {
		Parent = track,
		Position = UDim2.fromOffset(3, 3),
		Size = UDim2.fromOffset(18, 18),
		BackgroundTransparency = 0, BorderSizePixel = 0,
		BackgroundColor3 = COLOR.text,
	})
	corner(knob, 9)
	local sw = { track = track, knob = knob, on = false }
	function sw.set(on)
		sw.on = on == true
		track.BackgroundColor3 = sw.on and COLOR.green or COLOR.off
		knob.BackgroundColor3 = sw.on and COLOR.bg or COLOR.text
		knob.Position = UDim2.fromOffset(sw.on and 25 or 3, 3)
	end
	sw.set(false)
	return sw
end

local function addToggleRow(parent, order, def)
	local card = new("Frame", {
		Parent = parent, Name = "Card", LayoutOrder = order,
		Size = UDim2.fromOffset(CARD_W, 46),
		BackgroundTransparency = 0, BorderSizePixel = 0,
		BackgroundColor3 = COLOR.surface,
	})
	corner(card, 8)
	stroke(card, COLOR.line, 1)
	new("TextLabel", {
		Parent = card, BackgroundTransparency = 1,
		Position = UDim2.fromOffset(12, 5),
		Size = UDim2.fromOffset(320, 17),
		Font = Enum.Font.GothamSemibold, TextSize = 13,
		Text = def.title, TextXAlignment = Enum.TextXAlignment.Left,
		TextTruncate = Enum.TextTruncate.AtEnd,
		TextColor3 = COLOR.text,
	})
	def.subLabel = new("TextLabel", {
		Parent = card, BackgroundTransparency = 1,
		Position = UDim2.fromOffset(12, 25),
		Size = UDim2.fromOffset(326, 13),
		Font = Enum.Font.Code, TextSize = 9,
		Text = def.sub, TextXAlignment = Enum.TextXAlignment.Left,
		TextTruncate = Enum.TextTruncate.AtEnd,
		TextColor3 = COLOR.muted,
	})
	def.sw = buildSwitch(card, 23)
	def.sw.track.Activated:Connect(function()
		local nextVal = not def.get()
		def.set(nextVal)
		def.sw.set(nextVal)
		if saveFlags then saveFlags() end
		if def.after then pcall(def.after, nextVal) end
		if refreshStealRows then refreshStealRows() end
		if refreshMoveRows then refreshMoveRows() end
	end)
	def.sw.set(def.get())
	return card
end

local function addStatRow(parent, order, label)
	local card = new("Frame", {
		Parent = parent, Name = "Card", LayoutOrder = order,
		Size = UDim2.fromOffset(CARD_W, 28),
		BackgroundTransparency = 0, BorderSizePixel = 0,
		BackgroundColor3 = COLOR.surface,
	})
	corner(card, 7)
	new("TextLabel", {
		Parent = card, BackgroundTransparency = 1,
		Position = UDim2.fromOffset(12, 7),
		Size = UDim2.fromOffset(110, 14),
		Font = Enum.Font.Code, TextSize = 9,
		Text = label, TextXAlignment = Enum.TextXAlignment.Left,
		TextColor3 = COLOR.dim,
	})
	return new("TextLabel", {
		Parent = card, BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -12, 0, 6),
		Size = UDim2.fromOffset(266, 16),
		Font = Enum.Font.Code, TextSize = 10,
		Text = "-", TextXAlignment = Enum.TextXAlignment.Right,
		TextTruncate = Enum.TextTruncate.AtEnd,
		TextColor3 = COLOR.text,
	})
end

-- ---- button press helpers (PlayerGui buttons) -------------------------------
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

guiRoot = function()
	if not LP then return nil end
	local ok, pg = pcall(function() return LP:FindFirstChild("PlayerGui") end)
	if ok and pg then return pg end
	return nil
end

local function signalConnections(signal)
	local fn = getFn("getconnections")
	if not fn or not signal then return nil end
	local ok, conns = pcall(fn, signal)
	if ok and type(conns) == "table" then return conns end
	return nil
end

pressButton = function(btn)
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
	return false, "no click handler"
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

-- ============================================================
-- 8. SUB-TAB VIEWS
-- ============================================================
local openSheet, closeSheet, doFire, copyReport
local refreshRemotes, refreshUiList, copyDashReport, parseArgs, describeValue

local function scrollList(parent, name, height)
	local view = new("ScrollingFrame", {
		Parent = parent, Name = name,
		BackgroundTransparency = 1, BorderSizePixel = 0,
		Position = UDim2.fromOffset(0, HEAD_H),
		Size = UDim2.fromOffset(BASE_W, height or LIST_H),
		CanvasSize = UDim2.new(0, 0, 0, 0),
		ScrollingDirection = Enum.ScrollingDirection.Y,
		ScrollBarThickness = 7, ScrollBarImageTransparency = 0.15,
		ScrollBarImageColor3 = COLOR.cyan,
		ClipsDescendants = true,
	})
	local layout = new("UIListLayout", { Parent = view })
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.FillDirection = Enum.FillDirection.Vertical
	layout.Padding = UDim.new(0, 8)
	layout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	return view, autoCanvas(view, layout)
end

local function addDesc(list, text)
	return new("TextLabel", {
		Parent = list, LayoutOrder = 0,
		Size = UDim2.fromOffset(CARD_W, 28),
		BackgroundTransparency = 1,
		Font = Enum.Font.Code, TextSize = 9,
		Text = tostring(text or ""), TextWrapped = true,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextYAlignment = Enum.TextYAlignment.Top,
		TextColor3 = COLOR.muted,
	})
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

-- ---- STEAL view ---------------------------------------------------------------
local stealDefs = {
	{
		key = "steal", title = "Auto steal · best luck",
		sub = "Scan zones → best luck pack → steal → carry → place at your base",
		get = function() return state.stealOn end,
		set = function(v)
			state.stealOn = v
			if not v then state.stealAbort = true end
			if v then state.stealAbort = false; ui.halt = false end
			log(v and "auto steal ON" or "auto steal OFF", v and "green" or "muted")
		end,
	},
	{
		key = "sell", title = "Auto sell",
		sub = "Economy.SellHeld after each placement (SellInventory fallback)",
		get = function() return state.sellOn end,
		set = function(v)
			state.sellOn = v
			log(v and "auto sell ON" or "auto sell OFF", v and "green" or "muted")
		end,
	},
	{
		key = "claim", title = "Auto claim",
		sub = "Daily · Free gift · Offline · Index reward — one pass, 30s cooldown",
		get = function() return state.claimOn end,
		set = function(v)
			state.claimOn = v
			state.nextClaimAt = 0
			log(v and "auto claim ON" or "auto claim OFF", v and "green" or "muted")
		end,
	},
	{
		key = "tap", title = "Treadmill autotap",
		sub = "Fires Treadmill.AutoTap every 0.4s",
		get = function() return state.tapOn end,
		set = function(v)
			state.tapOn = v
			state.nextTapAt = 0
			log(v and "treadmill autotap ON" or "treadmill autotap OFF", v and "green" or "muted")
		end,
	},
	{
		key = "equip", title = "Equip best pack",
		sub = "Invokes Packs.EquipBest after placing the pack",
		get = function() return state.equipOn end,
		set = function(v)
			state.equipOn = v
			log(v and "equip best ON" or "equip best OFF", v and "green" or "muted")
		end,
	},
	{
		key = "rebirth", title = "Auto rebirth",
		sub = "Invokes Rebirth.Request every 60s",
		get = function() return state.rebirthOn end,
		set = function(v)
			state.rebirthOn = v
			state.nextRebirthAt = 0
			log(v and "auto rebirth ON" or "auto rebirth OFF", v and "green" or "muted")
		end,
	},
	{
		key = "antiAfk", title = "Anti-AFK (built in)",
		sub = "Sends a RightShift key every 45s so Roblox never idles you out",
		get = function() return state.antiAfk ~= false end,
		set = function(v)
			state.antiAfk = v
			state.antiAfkAt = 0
			log(v and "anti-AFK ON" or "anti-AFK OFF", v and "green" or "muted")
		end,
	},
	{
		key = "autoLoad", title = "Auto load",
		sub = "On join the PACK tab opens and saved toggles start · queue after teleport",
		get = function() return state.autoLoad == true end,
		set = function(v)
			state.autoLoad = v
			if v then
				local okQ, whyQ = queueAutoLoad()
				if okQ then
					log("auto load ON · scanner queued after teleport", "green")
				else
					log("auto load ON · " .. tostring(whyQ), "amber")
				end
			else
				log("auto load OFF", "muted")
			end
		end,
	},
	{
		key = "autoEquip", title = "Auto equip best (inventory)",
		sub = "Smart-scans the open inventory grid and equips the best item",
		get = function() return state.autoEquip == true end,
		set = function(v)
			state.autoEquip = v
			state.equipAt = 0
			log(v and "auto equip ON" or "auto equip OFF", v and "green" or "muted")
		end,
	},
	{
		key = "autoScan", title = "Auto scan",
		sub = "Ambient loop scans inventory, packs and remotes on its own timers",
		get = function() return state.autoScan ~= false end,
		set = function(v)
			state.autoScan = v
			if v then ui.invAutoAt = 0; ui.packAutoAt = 0; ui.remAutoAt = 0 end
			if INVX.invHead then INVX.invHead() end
			log(v and "auto scan ON · ambient timers live" or "auto scan OFF · manual scan only", v and "green" or "muted")
		end,
	},
	{
		key = "autoTune", title = "Auto snap test",
		sub = "A snap-back starts the speed ladder by itself (max 1 per 15s)",
		get = function() return state.autoTune ~= false end,
		set = function(v)
			state.autoTune = v
			ui.autoTunePending = false
			log(v and "auto snap test ON" or "auto snap test OFF", v and "green" or "muted")
		end,
	},
	{
		key = "autoTrain", title = "Auto train · 2x train",
		sub = "Walks with your own speed · too slow for the pack's NPC → treadmill + 2x train until fast enough",
		get = function() return state.autoTrain ~= false end,
		set = function(v)
			state.autoTrain = v
			log(v and "auto train ON · treadmill when too slow + 2x train" or "auto train OFF", v and "green" or "muted")
		end,
	},
	{
		key = "turbo", title = "Turbo speed bypass",
		sub = "Anchored floor glide at 240/320 studs/s (no physics, no snap-back) + sethiddenproperty WalkSpeed 60 · learns from snap-backs",
		get = function() return state.turboOn == true end,
		set = function(v)
			state.turboOn = v
			local okB, whyB = PACKX.turbo(v)
			log(v and ("turbo bypass ON · " .. tostring(whyB)) or ("turbo bypass OFF · " .. tostring(whyB)), v and "green" or "muted")
		end,
	},
	{
		key = "buyBest", title = "Buy best trail + best coach",
		sub = "Presses the best affordable trail and coach in the shop (or the buy remotes) every 60s",
		get = function() return state.buyOn == true end,
		set = function(v)
			state.buyOn = v
			state.buyAt = 0
			log(v and "best trail + coach buying ON" or "best trail + coach buying OFF", v and "green" or "muted")
		end,
	},
}

refreshStealRows = function()
	for _, def in ipairs(stealDefs) do
		if def.sw then def.sw.set(def.get()) end
		if def.subLabel then
			def.subLabel.TextColor3 = def.get() and COLOR.green or COLOR.muted
		end
	end
end

local function buildStealView(parent, order)
	local actions = new("Frame", {
		Parent = parent, BackgroundTransparency = 1, LayoutOrder = order or 1,
		Size = UDim2.fromOffset(CARD_W, 80),
	})
	local stealBtn = new("TextButton", {
		Parent = actions,
		Position = UDim2.fromOffset(0, 3),
		Size = UDim2.fromOffset(236, 34),
		BackgroundTransparency = 0, BorderSizePixel = 0, AutoButtonColor = false,
		BackgroundColor3 = COLOR.cyan,
		Font = Enum.Font.GothamBold, TextSize = 11, Text = "STEAL BEST NOW",
		TextColor3 = COLOR.bg,
	})
	corner(stealBtn, 9)
	stealBtn.Activated:Connect(function()
		if state.busy then
			log("steal run already busy", "amber")
			return
		end
		runStealCycle()
	end)
	local stopBtn = new("TextButton", {
		Parent = actions,
		Position = UDim2.fromOffset(246, 3),
		Size = UDim2.fromOffset(154, 34),
		BackgroundTransparency = 0, BorderSizePixel = 0, AutoButtonColor = false,
		BackgroundColor3 = COLOR.raised,
		Font = Enum.Font.GothamSemibold, TextSize = 10, Text = "STOP",
		TextColor3 = COLOR.amber,
	})
	corner(stopBtn, 9)
	stroke(stopBtn, COLOR.line, 1)
	stopBtn.Activated:Connect(function()
		ui.halt = true
		state.stealAbort = true
		for _, def in ipairs(stealDefs) do
			if def.get() then def.set(false) end
		end
		refreshStealRows()
		log("all toggles off — movement released", "amber")
	end)
	local equipBtn = new("TextButton", {
		Parent = actions,
		Position = UDim2.fromOffset(0, 42),
		Size = UDim2.fromOffset(196, 34),
		BackgroundTransparency = 0, BorderSizePixel = 0, AutoButtonColor = false,
		BackgroundColor3 = COLOR.violet,
		Font = Enum.Font.GothamBold, TextSize = 10, Text = "EQUIP BEST INV",
		TextColor3 = COLOR.bg,
	})
	corner(equipBtn, 9)
	equipBtn.Activated:Connect(function()
		local ok, msg = equipBestNow()
		log("equip best · " .. tostring(msg), ok and "green" or "amber")
	end)
	local claimBtn = new("TextButton", {
		Parent = actions,
		Position = UDim2.fromOffset(204, 42),
		Size = UDim2.fromOffset(196, 34),
		BackgroundTransparency = 0, BorderSizePixel = 0, AutoButtonColor = false,
		BackgroundColor3 = COLOR.raised,
		Font = Enum.Font.GothamSemibold, TextSize = 10, Text = "CLAIM NOW",
		TextColor3 = COLOR.cyan,
	})
	corner(claimBtn, 9)
	stroke(claimBtn, COLOR.line, 1)
	claimBtn.Activated:Connect(function()
		local ok, res = claimAllNow()
		log("claims · " .. tostring(res), ok and "green" or "amber")
	end)
	return actions
end

-- ---- PACKS view ---------------------------------------------------------------
local packListOrder = 0

local function packSubText(entry)
	local parts = {}
	parts[#parts + 1] = ("luck %s (%s)"):format(tostring(entry.luck), tostring(entry.luckSource))
	if entry.rarity ~= nil then parts[#parts + 1] = tostring(entry.rarity) end
	if entry.mutation ~= nil then parts[#parts + 1] = tostring(entry.mutation) end
	parts[#parts + 1] = entry.stage and tostring(entry.stage) or "?"
	if entry.placed then parts[#parts + 1] = "placed" end
	parts[#parts + 1] = ("%dm"):format(math.floor(entry.distance or 0))
	return table.concat(parts, " · ")
end

local function addPackRow(entry, order, rank)
	local card = new("TextButton", {
		Parent = ui.packList, Name = "Card", LayoutOrder = order,
		Size = UDim2.fromOffset(CARD_W, 46),
		BackgroundTransparency = 0, BorderSizePixel = 0,
		BackgroundColor3 = COLOR.surface, AutoButtonColor = false, Text = "",
	})
	corner(card, 8)
	stroke(card, rank == 1 and COLOR.green or COLOR.line, 1)
	local luckBadge = new("TextLabel", {
		Parent = card,
		Position = UDim2.fromOffset(8, 7),
		Size = UDim2.fromOffset(56, 15),
		BackgroundTransparency = 0, BorderSizePixel = 0,
		BackgroundColor3 = COLOR.raised,
		Font = Enum.Font.Code, TextSize = 9,
		Text = rank == 1 and "BEST" or ("#" .. tostring(rank)),
		TextColor3 = rank == 1 and COLOR.green or COLOR.muted,
	})
	corner(luckBadge, 4)
	new("TextLabel", {
		Parent = card, BackgroundTransparency = 1,
		Position = UDim2.fromOffset(70, 6),
		Size = UDim2.fromOffset(CARD_W - 160, 17),
		Font = Enum.Font.GothamSemibold, TextSize = 13,
		Text = tostring(entry.name), TextXAlignment = Enum.TextXAlignment.Left,
		TextTruncate = Enum.TextTruncate.AtEnd,
		TextColor3 = COLOR.text,
	})
	new("TextLabel", {
		Parent = card, BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -10, 0, 8),
		Size = UDim2.fromOffset(72, 14),
		Font = Enum.Font.Code, TextSize = 9,
		Text = "STEAL", TextXAlignment = Enum.TextXAlignment.Right,
		TextColor3 = COLOR.cyan,
	})
	new("TextLabel", {
		Parent = card, BackgroundTransparency = 1,
		Position = UDim2.fromOffset(8, 26),
		Size = UDim2.fromOffset(CARD_W - 16, 13),
		Font = Enum.Font.Code, TextSize = 9,
		Text = packSubText(entry), TextXAlignment = Enum.TextXAlignment.Left,
		TextTruncate = Enum.TextTruncate.AtEnd,
		TextColor3 = COLOR.muted,
	})
	card.Activated:Connect(function()
		if state.busy then
			log("steal run already busy", "amber")
			return
		end
		state.busy = true
		task.spawn(function()
			local ok, why = stealEntry(entry)
			state.busy = false
			state.lastResult = tostring(why or "?")
			if ok then
				log("steal " .. tostring(entry.name) .. " · " .. tostring(why), "green")
				setPhase("idle", "green")
			else
				putError("steal " .. tostring(entry.name) .. " · " .. tostring(why))
				setPhase("idle", "amber")
			end
			if refreshDash then refreshDash() end
		end)
	end)
	return card
end

refreshPackList = function()
	if not ui.packList or not ui.packsHead then return end
	ui.packsHead.Text = ("%d packs · best %s"):format(#(state.packs or {}), state.packs[1] and tostring(state.packs[1].luck) or "-")
	for _, child in ipairs(ui.packList:GetChildren()) do
		if child.Name == "Card" then child:Destroy() end
	end
	local shown = 0
	for index, entry in ipairs(state.packs or {}) do
		if index > 60 then break end
		shown = shown + 1
		addPackRow(entry, index, index)
	end
	if ui.packsEmpty then
		ui.packsEmpty.Visible = shown == 0
		if shown == 0 then
			ui.packsEmpty.Text = "Press SCAN to stream every zone and rank packs by luck."
		end
	end
	if ui.updatePackCanvas then task.defer(ui.updatePackCanvas) end
end

-- ---- MOVE view -----------------------------------------------------------------
refreshMoveRows = function()
	if not ui.moveRows then return end
	local rows = ui.moveRows
	local speed, speedSrc = 0, "none"
	if PACKX and PACKX.speedNow then speed, speedSrc = PACKX.speedNow() end
	rows.mode.Text = "walk · your own speed"
	rows.pace.Text = ("%s speed (%s)"):format(fmt(speed), tostring(speedSrc))
	rows.rate.Text = clip(tostring(state.trainText ~= "-" and state.trainText or "treadmill idle"), 34)
	rows.hops.Text = ("%d walked · %d clean"):format(move.hops, move.clean)
	rows.snaps.Text = ("%d snap-backs · %d blocked"):format(move.snaps, move.blocked)
	rows.step.Text = clip(tostring(state.speedText ~= "-" and state.speedText or "need speed unknown"), 34)
	rows.test.Text = tostring(state.testText)
	if rows.adaptiveSw then rows.adaptiveSw.set(move.adaptive) end
end

-- ============================================================
-- 9. BUILD — window, sub-tab bar, views, log, sheet
-- ============================================================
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
	local s = math.min((vw * 0.94) / BASE_W, (vh * 0.92) / BASE_H)
	if s > 1.25 then s = 1.25 end
	if s < 0.55 then s = 0.55 end
	if ui.scale then ui.scale.Scale = s end
end

local function setWindowVisible(v)
	if not ui.root then return end
	ui.root.Visible = v == true
	if ui.bubble then ui.bubble.Visible = not (v == true) end
end

local tabRenderers = {}
local function setTab(key)
	ui.tab = key
	for k, t in pairs(ui.tabs or {}) do
		local on = k == key
		t.btn.BackgroundTransparency = on and 0 or 1
		t.btn.BackgroundColor3 = COLOR.raised
		t.btn.TextColor3 = on and COLOR.cyan or COLOR.muted
		if t.dot then
			t.dot.BackgroundColor3 = on and COLOR.cyan or COLOR.dim
			t.dot.Visible = on
		end
	end
	if ui.stealView then ui.stealView.Visible = key == "steal" end
	if ui.packsView then ui.packsView.Visible = key == "packs" end
	if ui.moveView then ui.moveView.Visible = key == "move" end
	if ui.remotesView then ui.remotesView.Visible = key == "remotes" end
	if ui.uiView then ui.uiView.Visible = key == "ui" end
	if ui.dashView then ui.dashView.Visible = key == "dash" end
	if ui.waveView then ui.waveView.Visible = key == "wave" end
	if ui.invView then ui.invView.Visible = key == "inv" end
	if ui.rankView then ui.rankView.Visible = key == "rank" end
	if ui.sheet and ui.sheet.Visible then closeSheet() end
	local render = tabRenderers[key]
	if render then pcall(render) end
end

local function buildUI()
	local root, gui, topbar, tabRow
	if EMBED then
		root = new("Frame", {
			Parent = HOST.slot or HOST.root, Name = "PackView",
			Position = UDim2.fromOffset(0, 0),
			Size = UDim2.fromOffset(BASE_W, BASE_H - TOP_H - 1),
			BackgroundTransparency = 1, BorderSizePixel = 0,
			ClipsDescendants = true,
		})
		ui.root = root
		ui.gui = root
		tabRow = new("Frame", {
			Parent = root, BackgroundTransparency = 1,
			Position = UDim2.fromOffset(0, 0),
			Size = UDim2.fromOffset(BASE_W, 33),
		})
		ui.topbar = tabRow
	else
		gui = new("ScreenGui")
		gui.Name = "PackHub"
		gui.ResetOnSpawn = false
		gui.IgnoreGuiInset = true
		gui.DisplayOrder = 1000002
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

		local bubble = new("TextButton", {
			Parent = gui, Name = "PackBubble",
			AnchorPoint = Vector2.new(0, 0.5),
			Position = UDim2.new(0, 8, 0.5, 0),
			Size = UDim2.fromOffset(98, 36),
			BackgroundTransparency = 0, BorderSizePixel = 0, AutoButtonColor = false,
			BackgroundColor3 = COLOR.panel,
			Text = "", Visible = false,
		})
		corner(bubble, 18)
		stroke(bubble, COLOR.violet, 1)
		local bdot = new("Frame", {
			Parent = bubble, BackgroundTransparency = 0, BorderSizePixel = 0,
			Position = UDim2.fromOffset(12, 14), Size = UDim2.fromOffset(8, 8),
			BackgroundColor3 = COLOR.green,
		})
		corner(bdot, 4)
		new("TextLabel", {
			Parent = bubble, BackgroundTransparency = 1,
			Position = UDim2.fromOffset(26, 10), Size = UDim2.fromOffset(66, 16),
			Font = Enum.Font.GothamBold, TextSize = 11, Text = "PACK HUB",
			TextColor3 = COLOR.text, TextXAlignment = Enum.TextXAlignment.Left,
		})
		bubble.Activated:Connect(function() setWindowVisible(true) end)
		ui.bubble = bubble

		root = new("Frame", {
			Parent = gui, Name = "Window",
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.new(0.5, 0, 0.5, 0),
			Size = UDim2.fromOffset(BASE_W, BASE_H),
			BackgroundColor3 = COLOR.bg,
			BorderSizePixel = 0, ClipsDescendants = true,
		})
		corner(root, 14)
		stroke(root, COLOR.line, 1)
		ui.root = root
		ui.scale = new("UIScale", { Parent = root, Scale = 1 })

		topbar = new("Frame", {
			Parent = root, BackgroundTransparency = 1,
			Position = UDim2.new(0, 0, 0, 0),
			Size = UDim2.new(1, 0, 0, TOP_H),
		})
		ui.topbar = topbar
		topbar.InputBegan:Connect(function(input)
			if input.UserInputType ~= Enum.UserInputType.MouseButton1 and input.UserInputType ~= Enum.UserInputType.Touch then return end
			ui.dragging = true
			ui.dragStart = input.Position
			ui.dragOrigin = root.Position
		end)
		local tile = new("Frame", {
			Parent = topbar, Position = UDim2.fromOffset(10, 7),
			Size = UDim2.fromOffset(26, 26), BackgroundTransparency = 0, BorderSizePixel = 0,
			BackgroundColor3 = COLOR.cyan,
		})
		corner(tile, 8)
		gradient(tile, COLOR.cyan, COLOR.violet)
		new("TextLabel", {
			Parent = tile, BackgroundTransparency = 1,
			AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.fromOffset(20, 20),
			Font = Enum.Font.GothamBold, TextSize = 13, Text = "P",
			TextColor3 = COLOR.bg, TextXAlignment = Enum.TextXAlignment.Center,
		})
		new("TextLabel", {
			Parent = topbar, BackgroundTransparency = 1,
			Position = UDim2.fromOffset(42, 12), Size = UDim2.fromOffset(110, 16),
			Font = Enum.Font.GothamBold, TextSize = 12, Text = "PACK HUB",
			TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = COLOR.text,
		})
		local function winButton(glyph, offsetX, fn)
			local b = new("TextButton", {
				Parent = topbar, AnchorPoint = Vector2.new(1, 0.5),
				Position = UDim2.new(1, offsetX, 0.5, 0), Size = UDim2.fromOffset(30, 30),
				BackgroundTransparency = 1, BorderSizePixel = 0, AutoButtonColor = false,
				Font = Enum.Font.Gotham, TextSize = 18, Text = glyph, TextColor3 = COLOR.muted,
			})
			corner(b, 8)
			b.Activated:Connect(fn)
			return b
		end
		winButton("–", -36, function() setWindowVisible(false) end)
		winButton("×", -4, function() if ui.destroy then ui.destroy() end end)

		tabRow = new("Frame", {
			Parent = root, BackgroundTransparency = 1,
			Position = UDim2.fromOffset(0, TOP_H + 2),
			Size = UDim2.fromOffset(BASE_W, 28),
		})
		new("Frame", {
			Parent = root, BackgroundTransparency = 0, BorderSizePixel = 0,
			Position = UDim2.fromOffset(10, TOP_H), Size = UDim2.new(1, -20, 0, 1),
			BackgroundColor3 = COLOR.line,
		})
	end

	-- sub-tab row -----------------------------------------------------------------
	ui.tabs = {}
	local tabDefs = {
		{ key = "steal", label = "STEAL", x = 8, w = 44 },
		{ key = "packs", label = "PACKS", x = 54, w = 44 },
		{ key = "inv", label = "INV", x = 100, w = 32 },
		{ key = "move", label = "MOVE", x = 134, w = 44 },
		{ key = "dash", label = "DASH", x = 180, w = 40 },
		{ key = "wave", label = "WAVE", x = 222, w = 40 },
		{ key = "rank", label = "RANK", x = 264, w = 40 },
	}
	local tabY = EMBED and 3 or 0
	for _, def in ipairs(tabDefs) do
		local key = def.key
		local btn = new("TextButton", {
			Parent = tabRow,
			Position = UDim2.fromOffset(def.x, tabY),
			Size = UDim2.fromOffset(def.w, 26),
			BackgroundTransparency = 1, BorderSizePixel = 0, AutoButtonColor = false,
			BackgroundColor3 = COLOR.raised,
			Font = Enum.Font.GothamSemibold, TextSize = 8,
			Text = def.label, TextColor3 = COLOR.muted,
		})
		corner(btn, 7)
		btn.Activated:Connect(function() setTab(key) end)
		ui.tabs[key] = { btn = btn }
	end

	local pillY = EMBED and 16.5 or 14
	ui.statusPill = new("TextLabel", {
		Parent = tabRow,
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -10, 0, pillY),
		Size = UDim2.fromOffset(54, 20),
		BackgroundTransparency = 0, BorderSizePixel = 0,
		BackgroundColor3 = COLOR.surface,
		Font = Enum.Font.Code, TextSize = 9, Text = "IDLE",
		TextColor3 = COLOR.muted,
	})
	corner(ui.statusPill, 6)
	stroke(ui.statusPill, COLOR.line, 1)

	local function makeView(key, name)
		local v = new("Frame", {
			Parent = root, Name = name, Visible = false, BackgroundTransparency = 1,
			Position = UDim2.fromOffset(0, BODY_Y),
			Size = UDim2.fromOffset(BASE_W, BODY_H),
		})
		ui[key] = v
	end

	-- STEAL view -------------------------------------------------------------------
	makeView("stealView", "StealView")
	new("TextLabel", {
		Parent = ui.stealView, BackgroundTransparency = 1,
		Position = UDim2.fromOffset(12, 7), Size = UDim2.fromOffset(300, 14),
		Font = Enum.Font.Code, TextSize = 10, Text = "STEAL · switches green ON · gray OFF",
		TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = COLOR.muted,
	})
	local stealList, stealCanvas = scrollList(ui.stealView, "StealList")
	ui.stealList = stealList
	ui.updateStealCanvas = stealCanvas
	addDesc(stealList, "GREEN = on · GRAY = off. Auto steal picks the best luck pack that has a steal prompt, carries it home and places it — a failed target is skipped for 8s.")
	buildStealView(stealList, 1)
	for i, def in ipairs(stealDefs) do
		addToggleRow(stealList, i + 1, def)
	end

	-- PACKS view -------------------------------------------------------------------
	makeView("packsView", "PacksView")
	ui.packsHead = new("TextLabel", {
		Parent = ui.packsView, BackgroundTransparency = 1,
		Position = UDim2.fromOffset(12, 7), Size = UDim2.fromOffset(300, 14),
		Font = Enum.Font.Code, TextSize = 10, Text = "0 packs",
		TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = COLOR.text,
	})
	local scanAllBtn = new("TextButton", {
		Parent = ui.packsView,
		AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -10, 0, HEAD_H / 2),
		Size = UDim2.fromOffset(70, 24),
		BackgroundTransparency = 0, BorderSizePixel = 0, AutoButtonColor = false,
		BackgroundColor3 = COLOR.raised,
		Font = Enum.Font.GothamSemibold, TextSize = 9, Text = "SCAN",
		TextColor3 = COLOR.cyan,
	})
	corner(scanAllBtn, 7)
	stroke(scanAllBtn, COLOR.line, 1)
	scanAllBtn.Activated:Connect(function()
		if ui.scanning then return end
		ui.scanning = true
		ui.packsHead.Text = "scanning all zones…"
		task.spawn(function()
			local n = streamAllZones()
			local entries = scanPacks(false)
			if #entries == 0 then entries = scanPacks(true) end
			state.packs = entries
			state.scannedAt = os.clock()
			state.zones = n
			ui.scanning = false
			log(("scan · %d packs · %d zones streamed"):format(#entries, n), "cyan")
			refreshPackList()
			if refreshDash then refreshDash() end
		end)
	end)
	local packList, packCanvas = scrollList(ui.packsView, "PackList")
	ui.packList = packList
	ui.updatePackCanvas = packCanvas
	addDesc(packList, "Scans every zone (stream request) and ranks packs by luck score — tap a row to steal that pack once.")
	ui.packsEmpty = emptyLabel(ui.packsView, "Press SCAN to stream every zone and rank packs by luck.")

	-- MOVE view --------------------------------------------------------------------
	makeView("moveView", "MoveView")
	new("TextLabel", {
		Parent = ui.moveView, BackgroundTransparency = 1,
		Position = UDim2.fromOffset(12, 7), Size = UDim2.fromOffset(300, 14),
		Font = Enum.Font.Code, TextSize = 10, Text = "MOVE · walking · your own speed",
		TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = COLOR.muted,
	})
	local testBtn = new("TextButton", {
		Parent = ui.moveView,
		AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -10, 0, HEAD_H / 2),
		Size = UDim2.fromOffset(70, 24),
		BackgroundTransparency = 0, BorderSizePixel = 0, AutoButtonColor = false,
		BackgroundColor3 = COLOR.raised,
		Font = Enum.Font.GothamSemibold, TextSize = 9, Text = "TEST",
		TextColor3 = COLOR.cyan,
	})
	corner(testBtn, 7)
	stroke(testBtn, COLOR.line, 1)
	testBtn.Activated:Connect(function() runSnapTest() end)

	local moveList, moveCanvas = scrollList(ui.moveView, "MoveList")
	ui.moveList = moveList
	ui.updateMoveCanvas = moveCanvas
	addDesc(moveList, "Pure walking with the game's own Humanoid:MoveTo and your real speed — no CFrame, no WalkSpeed writes. Too slow for the pack's NPC → treadmill + 2x train until fast enough.")
	ui.moveRows = {
		mode = addStatRow(moveList, 1, "MODE"),
		pace = addStatRow(moveList, 2, "SPEED"),
		rate = addStatRow(moveList, 3, "TREADMILL"),
		hops = addStatRow(moveList, 4, "WALKED"),
		snaps = addStatRow(moveList, 5, "SNAPS"),
		step = addStatRow(moveList, 6, "NEED SPEED"),
		test = addStatRow(moveList, 7, "TEST"),
	}
	local adaptDef = {
		key = "adaptive", title = "Adaptive pace",
		sub = "A snap-back lowers the pace · clean hops raise it again",
		get = function() return move.adaptive end,
		set = function(v)
			move.adaptive = v
			log(v and "adaptive pace ON" or "adaptive pace OFF", v and "green" or "muted")
		end,
	}
	addToggleRow(moveList, 8, adaptDef)
	ui.moveRows.adaptiveSw = adaptDef.sw

	-- REMOTES view -----------------------------------------------------------------
	makeView("remotesView", "RemotesView")
	local remSearch = new("TextBox", {
		Parent = ui.remotesView,
		Position = UDim2.fromOffset(10, 2), Size = UDim2.fromOffset(268, 24),
		BackgroundTransparency = 0, BorderSizePixel = 0,
		BackgroundColor3 = COLOR.surface,
		Font = Enum.Font.Code, TextSize = 11, PlaceholderText = "search remotes",
		PlaceholderColor3 = COLOR.dim, ClearTextOnFocus = false,
		Text = "", TextColor3 = COLOR.text, TextXAlignment = Enum.TextXAlignment.Left,
	})
	corner(remSearch, 7)
	stroke(remSearch, COLOR.line, 1)
	ui.remSearch = remSearch
	ui.remCount = new("TextLabel", {
		Parent = ui.remotesView, BackgroundTransparency = 1,
		Position = UDim2.fromOffset(282, 6), Size = UDim2.fromOffset(56, 16),
		Font = Enum.Font.Code, TextSize = 9, Text = "0/0",
		TextXAlignment = Enum.TextXAlignment.Right, TextColor3 = COLOR.muted,
	})
	local remRescan = new("TextButton", {
		Parent = ui.remotesView,
		AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -10, 0, HEAD_H / 2),
		Size = UDim2.fromOffset(70, 24),
		BackgroundTransparency = 0, BorderSizePixel = 0, AutoButtonColor = false,
		BackgroundColor3 = COLOR.raised,
		Font = Enum.Font.GothamSemibold, TextSize = 9, Text = "RESCAN",
		TextColor3 = COLOR.cyan,
	})
	corner(remRescan, 7)
	stroke(remRescan, COLOR.line, 1)
	remRescan.Activated:Connect(function()
		remoteCache.at = 0
		refreshRemotes()
	end)
	local remList, remCanvas = scrollList(ui.remotesView, "RemList")
	ui.remList = remList
	ui.updateRemCanvas = remCanvas
	addDesc(remList, "Every remote under ReplicatedStorage.Remotes — tap to fire or invoke with args, hold to copy its path.")
	ui.remEmpty = emptyLabel(ui.remotesView, "No remotes found under ReplicatedStorage.Remotes.")
	remSearch:GetPropertyChangedSignal("Text"):Connect(function()
		ui.remSearchText = tostring(remSearch.Text or "")
		if ui.tab == "remotes" then refreshRemotes() end
	end)

	-- UI view ----------------------------------------------------------------------
	makeView("uiView", "UiView")
	local uiSearch = new("TextBox", {
		Parent = ui.uiView,
		Position = UDim2.fromOffset(10, 2), Size = UDim2.fromOffset(268, 24),
		BackgroundTransparency = 0, BorderSizePixel = 0,
		BackgroundColor3 = COLOR.surface,
		Font = Enum.Font.Code, TextSize = 11, PlaceholderText = "search buttons",
		PlaceholderColor3 = COLOR.dim, ClearTextOnFocus = false,
		Text = "", TextColor3 = COLOR.text, TextXAlignment = Enum.TextXAlignment.Left,
	})
	corner(uiSearch, 7)
	stroke(uiSearch, COLOR.line, 1)
	ui.uiSearch = uiSearch
	ui.uiCount = new("TextLabel", {
		Parent = ui.uiView, BackgroundTransparency = 1,
		Position = UDim2.fromOffset(282, 6), Size = UDim2.fromOffset(56, 16),
		Font = Enum.Font.Code, TextSize = 9, Text = "0/0",
		TextXAlignment = Enum.TextXAlignment.Right, TextColor3 = COLOR.muted,
	})
	local uiRescan = new("TextButton", {
		Parent = ui.uiView,
		AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -10, 0, HEAD_H / 2),
		Size = UDim2.fromOffset(70, 24),
		BackgroundTransparency = 0, BorderSizePixel = 0, AutoButtonColor = false,
		BackgroundColor3 = COLOR.raised,
		Font = Enum.Font.GothamSemibold, TextSize = 9, Text = "RESCAN",
		TextColor3 = COLOR.cyan,
	})
	corner(uiRescan, 7)
	stroke(uiRescan, COLOR.line, 1)
	uiRescan.Activated:Connect(function() refreshUiList() end)
	local uiList, uiCanvas = scrollList(ui.uiView, "UiList")
	ui.uiList = uiList
	ui.updateUiCanvas = uiCanvas
	addDesc(uiList, "Every button in PlayerGui — tap to press it, hold to copy its path.")
	ui.uiEmpty = emptyLabel(ui.uiView, "Tap a button to press it · hold to copy its path.")
	uiSearch:GetPropertyChangedSignal("Text"):Connect(function()
		ui.uiSearchText = tostring(uiSearch.Text or "")
		if ui.tab == "ui" then refreshUiList() end
	end)

	-- DASH view --------------------------------------------------------------------
	makeView("dashView", "DashView")
	ui.dashHead = new("TextLabel", {
		Parent = ui.dashView, BackgroundTransparency = 1,
		Position = UDim2.fromOffset(12, 7), Size = UDim2.fromOffset(280, 14),
		Font = Enum.Font.Code, TextSize = 10, Text = "DASHBOARD · live",
		TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = COLOR.muted,
	})
	local copyBtn = new("TextButton", {
		Parent = ui.dashView,
		AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -10, 0, HEAD_H / 2),
		Size = UDim2.fromOffset(70, 24),
		BackgroundTransparency = 0, BorderSizePixel = 0, AutoButtonColor = false,
		BackgroundColor3 = COLOR.cyan,
		Font = Enum.Font.GothamBold, TextSize = 9, Text = "COPY",
		TextColor3 = COLOR.bg,
	})
	corner(copyBtn, 7)
	copyBtn.Activated:Connect(function() copyDashReport() end)
	local dashList, dashCanvas = scrollList(ui.dashView, "DashList")
	ui.dashList = dashList
	ui.updateDashCanvas = dashCanvas
	addDesc(dashList, "Live state of everything the hub is doing, and an issues block that says what is wrong — COPY sends this report back.")
	ui.dashRows = {}
	local dashLabels = {
		{ "state", "STATE" }, { "task", "TASK" }, { "target", "TARGET" },
		{ "packs", "PACKS" }, { "base", "BASE" }, { "carry", "CARRY" },
		{ "move", "MOVE" }, { "snaps", "SNAPS" }, { "test", "SNAP TEST" },
		{ "net", "NETWORK" }, { "claims", "CLAIMS" }, { "history", "HISTORY" },
		{ "wave", "DUNGEON" }, { "drops", "DROPS" }, { "antiAfk", "ANTI-AFK" },
		{ "train", "TRAIN · 2X" }, { "buy", "TRAIL · COACH" },
		{ "error", "LAST ERROR" },
	}
	for i, d in ipairs(dashLabels) do
		ui.dashRows[d[1]] = addStatRow(dashList, i, d[2])
	end
	local issueCard = new("Frame", {
		Parent = dashList, Name = "Card", LayoutOrder = 20,
		Size = UDim2.fromOffset(CARD_W, 86),
		BackgroundTransparency = 0, BorderSizePixel = 0,
		BackgroundColor3 = COLOR.surface,
	})
	corner(issueCard, 8)
	stroke(issueCard, COLOR.line, 1)
	new("TextLabel", {
		Parent = issueCard, BackgroundTransparency = 1,
		Position = UDim2.fromOffset(12, 6), Size = UDim2.fromOffset(200, 13),
		Font = Enum.Font.Code, TextSize = 9, Text = "ISSUES · what is wrong",
		TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = COLOR.dim,
	})
	ui.dashIssues = new("TextLabel", {
		Parent = issueCard, BackgroundTransparency = 1,
		Position = UDim2.fromOffset(12, 22), Size = UDim2.fromOffset(CARD_W - 24, 58),
		Font = Enum.Font.Code, TextSize = 9, TextWrapped = true,
		Text = "", TextXAlignment = Enum.TextXAlignment.Left,
		TextYAlignment = Enum.TextYAlignment.Top, TextColor3 = COLOR.muted,
		ClipsDescendants = true,
	})
	local copyCard = new("TextButton", {
		Parent = dashList, Name = "Card", LayoutOrder = 21,
		Size = UDim2.fromOffset(CARD_W, 34),
		BackgroundTransparency = 0, BorderSizePixel = 0, AutoButtonColor = false,
		BackgroundColor3 = COLOR.raised, Text = "",
	})
	corner(copyCard, 8)
	stroke(copyCard, COLOR.violet, 1)
	new("TextLabel", {
		Parent = copyCard, BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(300, 16),
		Font = Enum.Font.GothamBold, TextSize = 10,
		Text = "COPY DASHBOARD REPORT", TextColor3 = COLOR.violet,
		TextXAlignment = Enum.TextXAlignment.Center,
	})
	copyCard.Activated:Connect(function() copyDashReport() end)

	-- WAVE (dungeon) view -----------------------------------------------------------
	makeView("waveView", "WaveView")
	ui.waveHead = new("TextLabel", {
		Parent = ui.waveView, BackgroundTransparency = 1,
		Position = UDim2.fromOffset(12, 7), Size = UDim2.fromOffset(280, 14),
		Font = Enum.Font.Code, TextSize = 10, Text = "DUNGEON · live",
		TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = COLOR.muted,
	})
	local waveCopyBtn = new("TextButton", {
		Parent = ui.waveView,
		AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -10, 0, HEAD_H / 2),
		Size = UDim2.fromOffset(70, 24),
		BackgroundTransparency = 0, BorderSizePixel = 0, AutoButtonColor = false,
		BackgroundColor3 = COLOR.cyan,
		Font = Enum.Font.GothamBold, TextSize = 9, Text = "COPY",
		TextColor3 = COLOR.bg,
	})
	corner(waveCopyBtn, 7)
	waveCopyBtn.Activated:Connect(function() copyDashReport() end)
	local waveList, waveCanvas = scrollList(ui.waveView, "WaveList")
	ui.waveList = waveList
	ui.updateWaveCanvas = waveCanvas
	addDesc(waveList, "Live dungeon dashboard read from the HUD every 0.4s: wave, waves done, dungeon rewards, pity, hits and drops.")
	ui.waveRows = {}
	local waveLabels = {
		{ "wave", "WAVE" }, { "waveText", "WAVE TEXT" }, { "wavesDone", "WAVES DONE" },
		{ "dungeons", "DUNGEONS DONE" }, { "pity", "PITY" }, { "hits", "HITS" },
		{ "drops", "DROPS" }, { "rarest", "RAREST DROP" }, { "units", "UNITS" },
		{ "enemies", "ENEMIES" }, { "zone", "ZONE" }, { "antiAfk", "ANTI-AFK" },
		{ "equip", "EQUIP BEST" },
	}
	for i, d in ipairs(waveLabels) do
		ui.waveRows[d[1]] = addStatRow(waveList, i, d[2])
	end

	-- INV view: live inventory list, one card per unit / gear / item / aura / pack ----
	makeView("invView", "InvView")
	new("TextLabel", {
		Parent = ui.invView, BackgroundTransparency = 1,
		Position = UDim2.fromOffset(12, 4), Size = UDim2.fromOffset(220, 14),
		Font = Enum.Font.GothamBold, TextSize = 10, Text = "INV · your inventory",
		TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = COLOR.text,
	})
	ui.invDesc = new("TextLabel", {
		Parent = ui.invView, BackgroundTransparency = 1,
		Position = UDim2.fromOffset(12, 16), Size = UDim2.fromOffset(300, 11),
		Font = Enum.Font.Code, TextSize = 8,
		Text = "opens by itself · reads units, gears, items, auras, packs · ranks",
		TextTruncate = Enum.TextTruncate.AtEnd,
		TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = COLOR.muted,
	})
	ui.invScanPill = new("TextLabel", {
		Parent = ui.invView,
		AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -10, 0, HEAD_H / 2),
		Size = UDim2.fromOffset(96, 22),
		BackgroundTransparency = 0, BorderSizePixel = 0, BackgroundColor3 = COLOR.cyan,
		Font = Enum.Font.GothamBold, TextSize = 8, Text = "AUTO SCAN · 2s",
		TextXAlignment = Enum.TextXAlignment.Center, TextColor3 = COLOR.bg,
	})
	corner(ui.invScanPill, 6)
	ui.invOverview = new("TextLabel", {
		Parent = ui.invView, BackgroundTransparency = 1,
		Position = UDim2.fromOffset(12, 28), Size = UDim2.fromOffset(BASE_W - 24, 26),
		Font = Enum.Font.Code, TextSize = 8, TextWrapped = true,
		Text = "player - · lvl - · speed -\ncash - · income -/s · units -",
		TextXAlignment = Enum.TextXAlignment.Left, TextYAlignment = Enum.TextYAlignment.Top,
		TextColor3 = COLOR.text,
	})
	ui.invChips = {}
	local invChips = {
		{ key = "all", label = "ALL", x = 8, w = 28 },
		{ key = "best", label = "BEST", x = 38, w = 32 },
		{ key = "worst", label = "WORST", x = 72, w = 38 },
		{ key = "income", label = "INCOME", x = 112, w = 42 },
		{ key = "rarity", label = "RARITY", x = 156, w = 42 },
		{ key = "mutation", label = "MUT", x = 200, w = 28 },
		{ key = "grade", label = "GRADE", x = 230, w = 38 },
		{ key = "equipped", label = "EQ", x = 270, w = 22 },
		{ key = "unequipped", label = "UNEQUIP", x = 294, w = 48 },
		{ key = "recent", label = "RECENT", x = 344, w = 42 },
	}
	ui.invFilter = "all"
	local chipRow = new("Frame", {
		Parent = ui.invView, BackgroundTransparency = 1,
		Position = UDim2.fromOffset(0, 54), Size = UDim2.fromOffset(BASE_W, 20),
	})
	for _, c in ipairs(invChips) do
		local b = new("TextButton", {
			Parent = chipRow,
			Position = UDim2.fromOffset(c.x, 1), Size = UDim2.fromOffset(c.w, 18),
			BackgroundTransparency = 0, BorderSizePixel = 0, AutoButtonColor = false,
			BackgroundColor3 = COLOR.surface,
			Font = Enum.Font.GothamSemibold, TextSize = 7, Text = c.label,
			TextColor3 = COLOR.muted,
		})
		corner(b, 5)
		stroke(b, COLOR.line, 1)
		b.Activated:Connect(function()
			ui.invFilter = c.key
			if refreshInv then refreshInv() end
		end)
		ui.invChips[c.key] = b
	end
	local invGrid = new("ScrollingFrame", {
		Parent = ui.invView, Name = "InvList",
		BackgroundTransparency = 1, BorderSizePixel = 0,
		Position = UDim2.fromOffset(0, HEAD_H + 50),
		Size = UDim2.fromOffset(BASE_W, LIST_H - 50),
		CanvasSize = UDim2.new(0, 0, 0, 0),
		ScrollingDirection = Enum.ScrollingDirection.Y,
		ScrollBarThickness = 7, ScrollBarImageTransparency = 0.15,
		ScrollBarImageColor3 = COLOR.cyan,
		ClipsDescendants = true,
	})
	ui.invGrid = invGrid
	local invLayout = new("UIListLayout", { Parent = invGrid })
	invLayout.SortOrder = Enum.SortOrder.LayoutOrder
	invLayout.FillDirection = Enum.FillDirection.Vertical
	invLayout.Padding = UDim.new(0, 8)
	invLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	ui.updateInvCanvas = autoCanvas(invGrid, invLayout)
	addDesc(invGrid, "Reads the game's unit cards straight from the game UI every 2 seconds — the inventory does not need to be open. Cards show the character art, name, level, income per second, rarity and mutation. Tap a card to equip it · hold to copy.")
	ui.invEmpty = new("TextLabel", {
		Parent = ui.invView, BackgroundTransparency = 1,
		Position = UDim2.fromOffset(20, HEAD_H + 44),
		Size = UDim2.fromOffset(BASE_W - 40, 80),
		Font = Enum.Font.Gotham, TextSize = 12, TextWrapped = true,
		Text = "Opening the game inventory by itself…",
		TextXAlignment = Enum.TextXAlignment.Center, TextColor3 = COLOR.muted,
	})

	-- RANK view: best things across every category (smart score) --------------------
	makeView("rankView", "RankView")
	new("TextLabel", {
		Parent = ui.rankView, BackgroundTransparency = 1,
		Position = UDim2.fromOffset(12, 4), Size = UDim2.fromOffset(220, 14),
		Font = Enum.Font.GothamBold, TextSize = 10, Text = "BEST · smart ranking",
		TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = COLOR.text,
	})
	ui.rankDesc = new("TextLabel", {
		Parent = ui.rankView, BackgroundTransparency = 1,
		Position = UDim2.fromOffset(12, 16), Size = UDim2.fromOffset(280, 11),
		Font = Enum.Font.Code, TextSize = 8, Text = "rarity + mutated + damage + money/s + health + size",
		TextTruncate = Enum.TextTruncate.AtEnd,
		TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = COLOR.muted,
	})
	ui.rankScanPill = new("TextLabel", {
		Parent = ui.rankView,
		AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -10, 0, HEAD_H / 2),
		Size = UDim2.fromOffset(96, 22),
		BackgroundTransparency = 0, BorderSizePixel = 0, BackgroundColor3 = COLOR.raised,
		Font = Enum.Font.GothamBold, TextSize = 8, Text = "AUTO RANK · 2s",
		TextXAlignment = Enum.TextXAlignment.Center, TextColor3 = COLOR.cyan,
	})
	corner(ui.rankScanPill, 6)
	stroke(ui.rankScanPill, COLOR.line, 1)
	local rankList, rankCanvas = scrollList(ui.rankView, "RankList")
	ui.rankList = rankList
	ui.updateRankCanvas = rankCanvas
	addDesc(rankList, "Smart score = income + rarity + mutated + damage + health + size + level + boost. Every category is ranked best first — tap a card to equip it · hold to copy.")
	ui.rankRows = {
		all = addStatRow(rankList, 1, "BEST OVERALL"),
		unit = addStatRow(rankList, 2, "BEST UNIT"),
		gear = addStatRow(rankList, 3, "BEST GEAR"),
		aura = addStatRow(rankList, 4, "BEST AURA"),
		pack = addStatRow(rankList, 5, "BEST PACK"),
		item = addStatRow(rankList, 6, "BEST ITEM"),
	}
	ui.rankEmpty = emptyLabel(ui.rankView, "Nothing ranked yet — the 2s auto scan fills this by itself.")

	-- log bar ----------------------------------------------------------------------
	local logBar = new("Frame", {
		Parent = root, Name = "Log",
		Position = UDim2.fromOffset(10, LOG_Y),
		Size = UDim2.fromOffset(BASE_W - 20, LOG_H),
		BackgroundTransparency = 0, BorderSizePixel = 0,
		BackgroundColor3 = COLOR.panel, ClipsDescendants = true,
	})
	corner(logBar, 8)
	stroke(logBar, COLOR.line, 1)
	ui.logDot = new("Frame", {
		Parent = logBar, Position = UDim2.fromOffset(10, 9),
		Size = UDim2.fromOffset(6, 6),
		BackgroundTransparency = 0, BorderSizePixel = 0, BackgroundColor3 = COLOR.dim,
	})
	corner(ui.logDot, 3)
	ui.logLabel = new("TextLabel", {
		Parent = logBar, BackgroundTransparency = 1,
		Position = UDim2.fromOffset(22, 4), Size = UDim2.fromOffset(BASE_W - 52, 16),
		Font = Enum.Font.Code, TextSize = 10, Text = "PACK HUB",
		TextXAlignment = Enum.TextXAlignment.Left,
		TextTruncate = Enum.TextTruncate.AtEnd, TextColor3 = COLOR.muted,
	})
end


-- ============================================================
-- 10. FIRE SHEET — arguments, fire / invoke, saved args
-- ============================================================
local fireMemory = {}

local function saveArgs()
	if type(writefile) ~= "function" then return end
	local ok, encoded = pcall(function()
		return service("HttpService"):JSONEncode(fireMemory)
	end)
	if ok and type(encoded) == "string" then pcall(writefile, ARGS_FILE, encoded) end
end

local function loadArgs()
	if type(readfile) ~= "function" then return end
	local okR, raw = pcall(readfile, ARGS_FILE)
	if not okR or type(raw) ~= "string" or raw == "" then return end
	local ok, decoded = pcall(function()
		return service("HttpService"):JSONDecode(raw)
	end)
	if ok and type(decoded) == "table" then
		for k, v in pairs(decoded) do
			if type(k) == "string" and type(v) == "string" then fireMemory[k] = v end
		end
	end
end

parseArgs = function(text)
	local raw = tostring(text or "")
	if raw:match("^%s*$") then return {} end
	local chunk, err = loadstring("return {" .. raw .. "}", "PackArgs")
	if not chunk then error("arguments: " .. tostring(err)) end
	local ok, args = pcall(chunk)
	if not ok then error("arguments: " .. tostring(args)) end
	if type(args) ~= "table" then error("arguments must be Lua values, comma separated") end
	return args
end

describeValue = function(v)
	local t = type(v)
	if t == "string" then
		local s = v
		if #s > 300 then s = s:sub(1, 300) .. "…" end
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

local function callInstance(inst, args)
	if not inst then return "fired" end
	local up = table.unpack or unpack
	local n = #args
	local okF, isFn = pcall(function() return inst:IsA("RemoteFunction") end)
	if okF and isFn then
		return inst:InvokeServer(up(args, 1, n))
	end
	inst:FireServer(up(args, 1, n))
	return "fired"
end

local function fireRemoteRec(r, times)
	if not r or not r.inst then error("remote not in memory") end
	times = tonumber(times) or 1
	if times < 1 then times = 1 end
	local text = ui.argsBox and tostring(ui.argsBox.Text or "") or ""
	fireMemory[r.path] = text
	saveArgs()
	local okP, args = pcall(parseArgs, text)
	if not okP then error(args) end
	local okF, isFn = pcall(function() return r.inst:IsA("RemoteFunction") end)
	isFn = okF and isFn == true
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
			local packed = { pcall(callInstance, r.inst, args) }
			if packed[1] ~= true then
				lastOk = false
				lastMsg = tostring(packed[2] or "error")
				break
			end
			if isFn then
				if #packed <= 1 or packed[2] == nil then
					lastMsg = "returned nothing"
				else
					local parts = {}
					for k = 2, #packed do parts[#parts + 1] = describeValue(packed[k]) end
					lastMsg = "returned: " .. table.concat(parts, ", ")
				end
			else
				lastMsg = "fired"
			end
			if i < times then task.wait() end
		end
		if ui.resultLabel then
			if lastOk then
				if isFn then
					ui.resultLabel.Text = tostring(lastMsg)
					ui.resultLabel.TextColor3 = COLOR.green
				elseif times > 1 then
					ui.resultLabel.Text = ("fired ×%d · %s"):format(times, os.date("%H:%M:%S"))
					ui.resultLabel.TextColor3 = COLOR.green
				else
					ui.resultLabel.Text = "fired · " .. os.date("%H:%M:%S")
					ui.resultLabel.TextColor3 = COLOR.green
				end
			else
				ui.resultLabel.Text = tostring(lastMsg)
				ui.resultLabel.TextColor3 = COLOR.red
				log(("error · %s · %s"):format(tostring(r.name), clip(lastMsg, 80)), "red")
			end
		end
	end)
end

doFire = function(r, times)
	if not r or not r.inst then
		if ui.resultLabel then
			ui.resultLabel.Text = "remote not in memory — press RESCAN"
			ui.resultLabel.TextColor3 = COLOR.amber
		end
		return
	end
	local okP, err = pcall(fireRemoteRec, r, times or 1)
	if not okP and ui.resultLabel then
		ui.resultLabel.Text = tostring(err)
		ui.resultLabel.TextColor3 = COLOR.red
	end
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
		ui.resultLabel.Text = isFn and "InvokeServer · returns the server reply" or "FireServer · sends the arguments to the server"
		ui.resultLabel.TextColor3 = COLOR.muted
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

-- ============================================================
-- 11. REMOTES + UI LISTS
-- ============================================================
local function remoteBadges(r)
	local parts = {}
	if r.core then parts[#parts + 1] = "CORE" end
	if r.unreliable then parts[#parts + 1] = "SPAM" end
	if r.fireOnly then parts[#parts + 1] = "NO LISTENER" end
	return table.concat(parts, " · ")
end

local function addRemoteCard(r, order)
	local card = new("TextButton", {
		Parent = ui.remList, Name = "Card", LayoutOrder = order,
		Size = UDim2.fromOffset(CARD_W, 46),
		BackgroundTransparency = 0, BorderSizePixel = 0,
		BackgroundColor3 = COLOR.surface, AutoButtonColor = false, Text = "",
	})
	corner(card, 8)
	stroke(card, r.core and COLOR.violet or (r.unreliable and COLOR.accent or COLOR.line), 1)
	local tagColor = COLOR.muted
	if r.class == "RemoteFunction" then tagColor = COLOR.amber
	elseif r.class == "RemoteEvent" then tagColor = COLOR.cyan
	elseif r.class == "UnreliableRemoteEvent" then tagColor = COLOR.violet end
	local tag = new("TextLabel", {
		Parent = card, Position = UDim2.fromOffset(8, 7), Size = UDim2.fromOffset(46, 15),
		BackgroundTransparency = 0, BorderSizePixel = 0, BackgroundColor3 = COLOR.raised,
		Font = Enum.Font.Code, TextSize = 9, Text = REMOTE_TAG[r.class] or "REM",
		TextColor3 = tagColor,
	})
	corner(tag, 4)
	local badge = new("TextLabel", {
		Parent = card, AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -8, 0, 7),
		Size = UDim2.fromOffset(180, 15), BackgroundTransparency = 1,
		Font = Enum.Font.Code, TextSize = 9, Text = remoteBadges(r),
		TextXAlignment = Enum.TextXAlignment.Right, TextTruncate = Enum.TextTruncate.AtEnd,
		TextColor3 = r.core and COLOR.violet or (r.fireOnly and COLOR.amber or COLOR.muted),
	})
	new("TextLabel", {
		Parent = card, BackgroundTransparency = 1,
		Position = UDim2.fromOffset(60, 6), Size = UDim2.fromOffset(CARD_W - 60 - 190, 17),
		Font = Enum.Font.GothamSemibold, TextSize = 12, Text = tostring(r.name),
		TextXAlignment = Enum.TextXAlignment.Left, TextTruncate = Enum.TextTruncate.AtEnd,
		TextColor3 = COLOR.text,
	})
	new("TextLabel", {
		Parent = card, BackgroundTransparency = 1,
		Position = UDim2.fromOffset(8, 26), Size = UDim2.fromOffset(CARD_W - 16, 13),
		Font = Enum.Font.Code, TextSize = 9, Text = "Remotes." .. tostring(r.short),
		TextXAlignment = Enum.TextXAlignment.Left, TextTruncate = Enum.TextTruncate.AtEnd,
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
				task.delay(1.1, function()
					if badge.Parent ~= nil then
						badge.Text = remoteBadges(r)
						badge.TextColor3 = r.core and COLOR.violet or (r.fireOnly and COLOR.amber or COLOR.muted)
					end
				end)
				log("copied · " .. tostring(r.path), "green")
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

refreshRemotes = function()
	if not ui.remList then return end
	local list = allRemotes()
	local needle = tostring(ui.remSearchText or ""):lower()
	local filtered = {}
	for _, r in ipairs(list) do
		if needle == "" or tostring(r.short):lower():find(needle, 1, true) then
			filtered[#filtered + 1] = r
		end
	end
	for _, child in ipairs(ui.remList:GetChildren()) do
		if child.Name == "Card" then child:Destroy() end
	end
	local shown = 0
	for index, r in ipairs(filtered) do
		if index > 60 then break end
		shown = shown + 1
		addRemoteCard(r, index)
	end
	if ui.remCount then ui.remCount.Text = ("%d/%d"):format(shown, #list) end
	if ui.remEmpty then
		ui.remEmpty.Visible = shown == 0
		ui.remEmpty.Text = #list == 0 and "No remotes under ReplicatedStorage.Remotes." or "No remote matches the search."
	end
	if ui.updateRemCanvas then task.defer(ui.updateRemCanvas) end
end

local function addUiCard(rec, order)
	local card = new("TextButton", {
		Parent = ui.uiList, Name = "Card", LayoutOrder = order,
		Size = UDim2.fromOffset(CARD_W, 46),
		BackgroundTransparency = 0, BorderSizePixel = 0,
		BackgroundColor3 = COLOR.surface, AutoButtonColor = false, Text = "",
	})
	corner(card, 8)
	stroke(card, COLOR.line, 1)
	local tag = new("TextLabel", {
		Parent = card, Position = UDim2.fromOffset(8, 7), Size = UDim2.fromOffset(76, 15),
		BackgroundTransparency = 0, BorderSizePixel = 0, BackgroundColor3 = COLOR.raised,
		Font = Enum.Font.Code, TextSize = 9, Text = clip(rec.screen, 11),
		TextTruncate = Enum.TextTruncate.AtEnd, TextColor3 = COLOR.muted,
	})
	corner(tag, 4)
	local title = tostring(rec.name)
	if rec.text ~= nil and rec.text ~= "" then title = title .. " · " .. clip(rec.text, 28) end
	new("TextLabel", {
		Parent = card, BackgroundTransparency = 1,
		Position = UDim2.fromOffset(90, 6), Size = UDim2.fromOffset(CARD_W - 100, 17),
		Font = Enum.Font.GothamSemibold, TextSize = 12, Text = title,
		TextXAlignment = Enum.TextXAlignment.Left, TextTruncate = Enum.TextTruncate.AtEnd,
		TextColor3 = COLOR.text,
	})
	new("TextLabel", {
		Parent = card, BackgroundTransparency = 1,
		Position = UDim2.fromOffset(8, 26), Size = UDim2.fromOffset(CARD_W - 16, 13),
		Font = Enum.Font.Code, TextSize = 9, Text = tostring(rec.path),
		TextXAlignment = Enum.TextXAlignment.Left, TextTruncate = Enum.TextTruncate.AtEnd,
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
			if copyText(rec.path) then log("copied · " .. tostring(rec.path), "green") else log("clipboard failed", "red") end
		else
			local ok, res, why = pcall(pressButton, rec.inst)
			if ok and res then
				log("pressed · " .. tostring(rec.name), "green")
			else
				log("press failed · " .. tostring(rec.name) .. " · " .. clip(why or res, 40), "red")
			end
		end
	end)
	card.MouseEnter:Connect(function() card.BackgroundColor3 = COLOR.raised end)
	card.MouseLeave:Connect(function() card.BackgroundColor3 = COLOR.surface end)
	return card
end

refreshUiList = function()
	if not ui.uiList then return end
	local list = collectButtons()
	local needle = tostring(ui.uiSearchText or ""):lower()
	local filtered = {}
	for _, rec in ipairs(list) do
		if needle == "" then
			filtered[#filtered + 1] = rec
		else
			local hay = (tostring(rec.name) .. " " .. tostring(rec.text) .. " " .. tostring(rec.path) .. " " .. tostring(rec.screen)):lower()
			if hay:find(needle, 1, true) then filtered[#filtered + 1] = rec end
		end
	end
	for _, child in ipairs(ui.uiList:GetChildren()) do
		if child.Name == "Card" then child:Destroy() end
	end
	local shown = 0
	for index, rec in ipairs(filtered) do
		if index > 70 then break end
		shown = shown + 1
		addUiCard(rec, index)
	end
	if ui.uiCount then ui.uiCount.Text = ("%d/%d"):format(shown, #list) end
	if ui.uiEmpty then
		ui.uiEmpty.Visible = shown == 0
		ui.uiEmpty.Text = #list == 0 and "No buttons in PlayerGui." or "No button matches the search."
	end
	if ui.updateUiCanvas then task.defer(ui.updateUiCanvas) end
end

-- ============================================================
-- 12. DASHBOARD — live, diagnoses, copyable report
-- ============================================================
local function pingMs()
	local ping = nil
	pcall(function() ping = LP:GetNetworkPing() end)
	if ping ~= nil then return math.floor((tonumber(ping) or 0) * 1000 + 0.5) end
	return nil
end

local function diagnose()
	local out = {}
	local now = os.clock()
	local char, hrp, hum = getChar()
	if not (hum and hrp) then
		out[#out + 1] = "no character — wait for your avatar to spawn"
	end
	if state.lastError and state.lastError ~= "" and now - (state.lastErrorAt or 0) < 20 then
		out[#out + 1] = "last error: " .. clip(state.lastError, 72)
	end
	if move.snaps > 0 and now - (state.lastSnapAt or 0) < 12 then
		out[#out + 1] = ("snap-backs %d — pace lowered to %.2f; keep adaptive on and the safe step from TEST"):format(move.snaps, move.pace)
	end
	if move.pace <= move.minPace + 0.001 and move.snaps > 0 then
		out[#out + 1] = "pace at minimum — movement is slow; run TEST to re-measure the safe step"
	end
	local packs = #(state.packs or {})
	if packs == 0 then
		if state.scannedAt == 0 then
			out[#out + 1] = "no scan yet — press SCAN in PACKS or STEAL BEST NOW"
		else
			out[#out + 1] = "no packs in the scan — streaming may hide them; press SCAN again"
		end
	end
	local placeOwned = findRemote("Packs.PlaceOwned")
	if not placeOwned then
		out[#out + 1] = "Packs.PlaceOwned remote not found — placing falls back to place prompts"
	end
	local base = ownBase()
	if base and base.plot == nil then
		out[#out + 1] = "own plot not proven by owner evidence — using the spawn point as base"
	end
	if move.blocked >= 6 then
		out[#out + 1] = "blocked hops counted — the walk fallback is in use"
	end
	local ping = pingMs()
	if ping and ping > 150 then
		out[#out + 1] = ("ping %d ms — high ping can cause snap-backs"):format(ping)
	end
	if state.busy then
		out[#out + 1] = "cycle running — " .. tostring(state.task)
	end
	if #out == 0 then
		out[1] = "no problems detected — everything looks healthy"
	end
	return out
end

local function coreRemoteStatus()
	local found, missing = {}, {}
	for _, path in ipairs(CORE_REMOTES) do
		local inst = findRemote(path)
		if inst then found[#found + 1] = path else missing[#missing + 1] = path end
	end
	return found, missing
end

local function buildReport()
	local lines = {}
	lines[#lines + 1] = "===== PACK HUB REPORT ====="
	local placeId = "?"
	pcall(function() placeId = tostring(game.PlaceId) end)
	lines[#lines + 1] = ("place=%s time=%s"):format(placeId, os.date("%Y-%m-%d %H:%M:%S"))
	lines[#lines + 1] = ("state=%s task=%s busy=%s"):format(tostring(state.phase), tostring(state.task), tostring(state.busy))
	lines[#lines + 1] = ("target=%s"):format(tostring(state.targetText))
	lines[#lines + 1] = ("packs=%d zones=%d scanned=%s"):format(#(state.packs or {}), state.zones or 0,
		state.scannedAt > 0 and ("%.0fs ago"):format(os.clock() - state.scannedAt) or "never")
	local carrying = isCarrying()
	lines[#lines + 1] = ("carry=%s base=%s"):format(tostring(carrying), tostring(state.baseText))
	lines[#lines + 1] = ("move: pace=%.2f step=%d hops=%d snaps=%d blocked=%d status=%s"):format(
		move.pace, math.floor(move.step), move.hops, move.snaps, move.blocked, tostring(move.lastStatus))
	lines[#lines + 1] = ("snap test: %s"):format(tostring(state.testText))
	lines[#lines + 1] = ("counts: steals=%d placed=%d fails=%d claims=%d sells=%d taps=%d rebirths=%d"):format(
		state.counts.steals, state.counts.placed, state.counts.fails, state.counts.claims,
		state.counts.sells, state.counts.taps, state.counts.rebirths)
	lines[#lines + 1] = ("toggles: steal=%s sell=%s claim=%s tap=%s equip=%s rebirth=%s"):format(
		tostring(state.stealOn), tostring(state.sellOn), tostring(state.claimOn), tostring(state.tapOn),
		tostring(state.equipOn), tostring(state.rebirthOn))
	lines[#lines + 1] = ("anti-afk=%s ticks=%d autoLoad=%s autoEquip=%s"):format(
		tostring(state.antiAfk), state.antiAfkTicks, tostring(state.autoLoad), tostring(state.autoEquip))
	lines[#lines + 1] = ("dungeon: zone=%s wave=%s max=%s done=%d dungeons=%d pity=%s hits=%d units=%d enemies=%d"):format(
		tostring(state.zone), state.wave and tostring(state.wave) or "-", tostring(state.waveMax or 0),
		state.wavesDone, state.dungeonsDone,
		state.pity and ("%d/%d"):format(state.pity.cur, state.pity.max) or "-",
		state.hits, state.units, state.enemies)
	lines[#lines + 1] = ("wave text: %s"):format(tostring(state.waveText))
	lines[#lines + 1] = ("drops=%d rarest=%s"):format(state.dropCount,
		state.rarestDrop and state.rarestDrop.name or "-")
	for i = math.max(1, #state.drops - 8), #state.drops do
		local d = state.drops[i]
		lines[#lines + 1] = ("  drop %s %s x%d%s"):format(d.t, d.name, d.count,
			d.rarity ~= "" and (" · " .. d.rarity) or "")
	end
	lines[#lines + 1] = ("equip: %s"):format(tostring(state.equipText))
	lines[#lines + 1] = "--- steal history ---"
	for _, hline in ipairs(historyReport()) do
		lines[#lines + 1] = hline
	end
	local found, missing = coreRemoteStatus()
	lines[#lines + 1] = ("core remotes: %d/%d found"):format(#found, #CORE_REMOTES)
	if #missing > 0 then
		lines[#lines + 1] = "missing: " .. table.concat(missing, ", ")
	end
	lines[#lines + 1] = "--- issues ---"
	for _, issue in ipairs(diagnose()) do
		lines[#lines + 1] = "  " .. tostring(issue)
	end
	lines[#lines + 1] = "--- log ---"
	for i = math.max(1, #state.logLines - 14), #state.logLines do
		lines[#lines + 1] = "  " .. tostring(state.logLines[i])
	end
	lines[#lines + 1] = "===== END ====="
	return table.concat(lines, "\n")
end

copyReport = function()
	local text = buildReport()
	if copyText(text) then
		log("report copied · " .. fmt(#text) .. " chars", "green")
	else
		log("clipboard failed — report printed to console", "red")
		print(text)
	end
end

copyDashReport = function()
	copyReport()
	if ui.dashHead then
		ui.dashHead.Text = "copied · paste it back"
		task.delay(1.4, function()
			if ui.dashHead then ui.dashHead.Text = "DASHBOARD · live" end
		end)
	end
end

refreshDash = function()
	if not ui.dashRows then return end
	local rows = ui.dashRows
	rows.state.Text = ("%s · auto steal %s"):format(tostring(state.phase), state.stealOn and "ON" or "off")
	rows.state.TextColor3 = state.stealOn and COLOR.green or COLOR.text
	rows.task.Text = tostring(state.task)
	rows.target.Text = tostring(state.targetText)
	local best = state.packs and state.packs[1]
	rows.packs.Text = ("%d packs · best %s"):format(#(state.packs or {}), best and tostring(best.luck) or "-")
	rows.base.Text = tostring(state.baseText)
	local carrying = isCarrying()
	state.carry = carrying
	rows.carry.Text = carrying and "carrying" or "none"
	rows.carry.TextColor3 = carrying and COLOR.cyan or COLOR.muted
	rows.move.Text = ("pace %.2f · step %d · %d st/s"):format(move.pace, math.floor(move.step * move.pace + 0.5), math.floor(move.rate * move.pace + 0.5))
	rows.snaps.Text = ("%d snaps · %d hops · %d blocked"):format(move.snaps, move.hops, move.blocked)
	rows.snaps.TextColor3 = move.snaps > 0 and COLOR.amber or COLOR.muted
	rows.test.Text = tostring(state.testText)
	local ping = pingMs()
	local streaming = nil
	pcall(function() streaming = workspace.StreamingEnabled == true end)
	rows.net.Text = ("%s · streaming %s"):format(ping and (tostring(ping) .. " ms") or "ping ?", streaming and "on" or "off")
	rows.claims.Text = ("%d claims · %d sells · %d taps · %d rebirths"):format(
		state.counts.claims, state.counts.sells, state.counts.taps, state.counts.rebirths)
	rows.history.Text = historyText()
	local lastH = state.history[#state.history]
	rows.history.TextColor3 = lastH and (lastH.ok and COLOR.green or COLOR.amber) or COLOR.muted
	rows.wave.Text = ("wave %s · done %d · %s"):format(
		state.wave and tostring(state.wave) or "-", state.wavesDone, tostring(state.zone))
	rows.drops.Text = ("%d drops · rarest %s"):format(
		state.dropCount, state.rarestDrop and clip(state.rarestDrop.name, 22) or "-")
	rows.antiAfk.Text = ("%s · %d ticks · equip %s"):format(
		state.antiAfk and "ON" or "off", state.antiAfkTicks, clip(state.equipText, 20))
	rows.train.Text = ("%s · %s"):format(
		clip(tostring(state.trainText or "-"), 24), clip(tostring(state.speedText or "-"), 28))
	rows.train.TextColor3 = (state.trainText and state.trainText ~= "-" and state.trainText:find("treadmill", 1, true)) and COLOR.amber or COLOR.muted
	rows.buy.Text = tostring(state.buyText or "-")
	rows.buy.TextColor3 = (state.buyOn and state.buyText and state.buyText ~= "-") and COLOR.cyan or COLOR.muted
	if state.lastError and state.lastError ~= "" then
		rows.error.Text = clip(state.lastError, 50)
		rows.error.TextColor3 = COLOR.red
	else
		rows.error.Text = "none"
		rows.error.TextColor3 = COLOR.muted
	end
	if ui.dashIssues then
		local issues = diagnose()
		local parts = {}
		for i, issue in ipairs(issues) do
			if i > 3 then break end
			parts[#parts + 1] = "• " .. tostring(issue)
		end
		ui.dashIssues.Text = table.concat(parts, "\n")
		ui.dashIssues.TextColor3 = (#issues == 1 and string.find(issues[1], "no problems", 1, true)) and COLOR.green or COLOR.amber
	end
end

local function refreshWaveRows()
	if not ui.waveRows then return end
	local rows = ui.waveRows
	rows.wave.Text = ("%s · max %s"):format(state.wave and tostring(state.wave) or "-", tostring(state.waveMax or 0))
	rows.wave.TextColor3 = state.wave and COLOR.cyan or COLOR.text
	rows.waveText.Text = tostring(state.waveText)
	rows.wavesDone.Text = tostring(state.wavesDone)
	rows.dungeons.Text = tostring(state.dungeonsDone)
	if state.pity then
		rows.pity.Text = ("%d / %d"):format(state.pity.cur, state.pity.max)
		rows.pity.TextColor3 = (state.pity.max > 0 and state.pity.cur >= state.pity.max) and COLOR.amber or COLOR.text
	else
		rows.pity.Text = "-"
		rows.pity.TextColor3 = COLOR.muted
	end
	rows.hits.Text = tostring(state.hits)
	rows.drops.Text = ("%d · %d kinds"):format(state.dropCount, #state.drops)
	if state.rarestDrop then
		rows.rarest.Text = clip(state.rarestDrop.name .. (state.rarestDrop.rarity ~= "" and (" · " .. state.rarestDrop.rarity) or ""), 40)
		rows.rarest.TextColor3 = COLOR.amber
	else
		rows.rarest.Text = "-"
		rows.rarest.TextColor3 = COLOR.muted
	end
	rows.units.Text = tostring(state.units)
	rows.enemies.Text = tostring(state.enemies)
	rows.zone.Text = tostring(state.zone)
	rows.antiAfk.Text = ("%s · %d ticks"):format(state.antiAfk and "ON" or "off", state.antiAfkTicks)
	rows.equip.Text = tostring(state.equipText)
end

local function addInvTile(it, order, list, rankNo)
	local parentList = list or ui.invGrid
	if not parentList then return nil end
	local stats = it.stats or {}
	local mutated = type(stats.mutated) == "string" and stats.mutated ~= ""
	local rarityRank = tonumber(stats.rarityRank) or tonumber(it.rank) or 0
	local card = new("TextButton", {
		Parent = parentList, Name = "InvCard", LayoutOrder = order,
		Size = UDim2.fromOffset(CARD_W, 82),
		BackgroundTransparency = 0, BorderSizePixel = 0, AutoButtonColor = false,
		BackgroundColor3 = COLOR.surface, Text = "",
	})
	corner(card, 10)
	stroke(card, mutated and COLOR.amber or (rarityRank >= 9 and COLOR.violet or COLOR.line), 1)

	new("TextLabel", {
		Parent = card, BackgroundTransparency = 1,
		Position = UDim2.fromOffset(10, 6), Size = UDim2.fromOffset(160, 12),
		Font = Enum.Font.Code, TextSize = 8,
		Text = ("#%s · %s"):format(tostring(rankNo or order), string.upper(tostring(it.cat or "?"))),
		TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = COLOR.cyan,
	})
	local icon = new("ImageLabel", {
		Parent = card, Position = UDim2.fromOffset(10, 24), Size = UDim2.fromOffset(42, 42),
		BackgroundTransparency = 1, Image = "", ScaleType = Enum.ScaleType.Fit,
	})
	corner(icon, 6)
	local hasImage = false
	if it.img and type(it.img.image) == "string" and it.img.image ~= "" then
		hasImage = true
		pcall(function() icon.Image = it.img.image end)
		pcall(function() if it.img.color then icon.ImageColor3 = it.img.color end end)
		pcall(function()
			if it.img.szX and it.img.szX > 0 then
				icon.ImageRectOffset = Vector2.new(it.img.offX or 0, it.img.offY or 0)
				icon.ImageRectSize = Vector2.new(it.img.szX, it.img.szY)
			end
		end)
	end
	if not hasImage then
		icon.BackgroundTransparency = 0
		icon.BackgroundColor3 = COLOR.raised
		new("TextLabel", {
			Parent = icon, BackgroundTransparency = 1,
			AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.fromOffset(36, 36),
			Font = Enum.Font.GothamBold, TextSize = 16,
			Text = string.sub(tostring(it.name), 1, 1):upper(),
			TextXAlignment = Enum.TextXAlignment.Center, TextColor3 = COLOR.muted,
		})
	end
	if mutated then
		local pill = new("TextLabel", {
			Parent = card, Position = UDim2.fromOffset(CARD_W - 92, 8), Size = UDim2.fromOffset(82, 14),
			BackgroundTransparency = 0, BorderSizePixel = 0, BackgroundColor3 = COLOR.amber,
			Font = Enum.Font.GothamBold, TextSize = 8, Text = clip(string.upper(tostring(stats.mutated)), 12),
			TextXAlignment = Enum.TextXAlignment.Center, TextColor3 = COLOR.bg,
		})
		corner(pill, 4)
	end
	new("TextLabel", {
		Parent = card, BackgroundTransparency = 1,
		Position = UDim2.fromOffset(62, 7), Size = UDim2.fromOffset(mutated and 236 or 324, 16),
		Font = Enum.Font.GothamSemibold, TextSize = 12,
		Text = tostring(it.name), TextXAlignment = Enum.TextXAlignment.Left,
		TextTruncate = Enum.TextTruncate.AtEnd, TextColor3 = COLOR.text,
	})
	local sub = tostring(it.cat or "")
	if it.count and it.count ~= "" then sub = sub .. " · " .. it.count end
	if type(stats.rarity) == "string" and stats.rarity ~= "" then
		sub = sub .. " · " .. string.upper(tostring(stats.rarity))
	end
	new("TextLabel", {
		Parent = card, BackgroundTransparency = 1,
		Position = UDim2.fromOffset(62, 24), Size = UDim2.fromOffset(CARD_W - 76, 11),
		Font = Enum.Font.Code, TextSize = 8, Text = sub,
		TextXAlignment = Enum.TextXAlignment.Left, TextTruncate = Enum.TextTruncate.AtEnd,
		TextColor3 = COLOR.muted,
	})
	local boxes = {}
	for _, k in ipairs(INVX.STAT_ORDER) do
		local s = stats[k]
		if type(s) == "table" and type(s.text) == "string" and s.text ~= "" and #boxes < 4 then
			boxes[#boxes + 1] = { label = INVX.STAT_LABEL[k] or string.upper(k), value = clip(s.text, 10) }
		end
	end
	if #boxes == 0 then
		local info = "-"
		for _, raw in ipairs(it.texts or {}) do
			local clean = stripTags(raw)
			if clean ~= "" and not clean:match("^%s*[xX]?%d+%s*$") then
				info = clip(clean, 12)
				break
			end
		end
		boxes[1] = { label = "INFO", value = info }
	end
	if type(stats.rarity) == "string" and stats.rarity ~= "" then
		boxes[#boxes + 1] = { label = "RARITY", value = string.upper(clip(tostring(stats.rarity), 9)) }
		if #boxes > 4 then table.remove(boxes, 5) end
	end
	local bx = 58
	for _, b in ipairs(boxes) do
		local box = new("Frame", {
			Parent = card, Position = UDim2.fromOffset(bx, 40), Size = UDim2.fromOffset(80, 18),
			BackgroundTransparency = 0, BorderSizePixel = 0, BackgroundColor3 = COLOR.panel,
		})
		corner(box, 4)
		stroke(box, COLOR.line, 1)
		new("TextLabel", {
			Parent = box, BackgroundTransparency = 1,
			Position = UDim2.fromOffset(5, 3), Size = UDim2.fromOffset(30, 12),
			Font = Enum.Font.Code, TextSize = 8, Text = tostring(b.label),
			TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = COLOR.dim,
		})
		new("TextLabel", {
			Parent = box, BackgroundTransparency = 1,
			AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -5, 0.5, 0),
			Size = UDim2.fromOffset(44, 12),
			Font = Enum.Font.Code, TextSize = 8, Text = tostring(b.value),
			TextXAlignment = Enum.TextXAlignment.Right, TextTruncate = Enum.TextTruncate.AtEnd,
			TextColor3 = COLOR.cyan,
		})
		bx = bx + 84
	end
	new("TextLabel", {
		Parent = card, BackgroundTransparency = 1,
		Position = UDim2.fromOffset(58, 63), Size = UDim2.fromOffset(CARD_W - 70, 10),
		Font = Enum.Font.Code, TextSize = 8, Text = "tap = equip · hold = copy",
		TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = COLOR.dim,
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
			if copyText(tostring(it.name)) then
				log("copied · " .. tostring(it.name), "green")
			else
				log("clipboard failed", "red")
			end
		else
			local ok, msg = INVX.equipItem(it)
			log("equip · " .. tostring(msg), ok and "green" or "amber")
		end
	end)
	card.MouseEnter:Connect(function() card.BackgroundColor3 = COLOR.raised end)
	card.MouseLeave:Connect(function() card.BackgroundColor3 = COLOR.surface end)
	return card
end

refreshInv = function()
	if not ui.invGrid or not ui.invEmpty then return end
	local list = state.invAll or {}
	if INVX.invHead then INVX.invHead() end
	local function incOf(it)
		local st = (it and it.stats) or {}
		return (st.income and tonumber(st.income.num)) or 0
	end
	local function lvlOf(it)
		local st = (it and it.stats) or {}
		return (st.level and tonumber(st.level.num)) or 0
	end
	local function rarOf(it)
		local st = (it and it.stats) or {}
		return tonumber(st.rarityRank) or tonumber(it and it.rank) or 0
	end
	local owned, equipped, incomeSum = #list, 0, 0
	local best, worst, uniq, dupes = nil, nil, 0, 0
	local seenDup = {}
	for _, it in ipairs(list) do
		local st = it.stats or {}
		local inc = incOf(it)
		if it.equipped then equipped = equipped + 1 end
		incomeSum = incomeSum + inc
		if not best or inc > incOf(best) then best = it end
		if not worst or inc < incOf(worst) then worst = it end
		local dupKey = tostring(it.rawName or it.name):lower() .. "|" .. tostring(st.mutated or "")
		if seenDup[dupKey] then dupes = dupes + 1 else seenDup[dupKey] = true; uniq = uniq + 1 end
	end
	local filterKey = tostring(ui.invFilter or "all")
	local view = {}
	for _, it in ipairs(list) do
		local keep = true
		if filterKey == "best" then
			keep = best ~= nil and it.key == best.key
		elseif filterKey == "worst" then
			keep = worst ~= nil and it.key == worst.key
		elseif filterKey == "equipped" then
			keep = it.equipped == true
		elseif filterKey == "unequipped" then
			keep = it.equipped ~= true
		elseif filterKey == "recent" then
			keep = false
		end
		if keep then view[#view + 1] = it end
	end
	if filterKey == "recent" then
		for i = #list, 1, -1 do
			view[#view + 1] = list[i]
			if #view >= 30 then break end
		end
	elseif filterKey == "income" then
		table.sort(view, function(a, b)
			local ia, ib = incOf(a), incOf(b)
			if ia ~= ib then return ia > ib end
			return (tonumber(a.smart) or 0) > (tonumber(b.smart) or 0)
		end)
	elseif filterKey == "rarity" then
		table.sort(view, function(a, b)
			local ra, rb = rarOf(a), rarOf(b)
			if ra ~= rb then return ra > rb end
			return incOf(a) > incOf(b)
		end)
	elseif filterKey == "grade" then
		table.sort(view, function(a, b)
			local ga = tostring(((a.stats or {}).grade or {}).text or "")
			local gb = tostring(((b.stats or {}).grade or {}).text or "")
			if ga ~= gb then return ga > gb end
			return rarOf(a) > rarOf(b)
		end)
	elseif filterKey == "mutation" then
		table.sort(view, function(a, b)
			local ma = tostring(((a.stats or {}).mutated) or "")
			local mb = tostring(((b.stats or {}).mutated) or "")
			if ma ~= mb then return ma > mb end
			return incOf(a) > incOf(b)
		end)
	end
	if ui.invChips then
		for k, b in pairs(ui.invChips) do
			local on = k == filterKey
			b.BackgroundColor3 = on and COLOR.cyan or COLOR.surface
			b.TextColor3 = on and COLOR.bg or COLOR.muted
		end
	end
	if ui.invOverview then
		local speed = 0
		pcall(function() speed = PACKX and PACKX.speedNow() or 0 end)
		local cashRaw = PACKX and PACKX.statOf("Cash") or "-"
		local function line(it)
			if not it then return "-" end
			local st = it.stats or {}
			local bits = {}
			if st.rarity then bits[#bits + 1] = string.upper(tostring(st.rarity)) end
			if st.mutated then bits[#bits + 1] = string.upper(tostring(st.mutated)) end
			bits[#bits + 1] = fmt(incOf(it)) .. "¥/s"
			return clip(tostring(it.name) .. " · " .. table.concat(bits, " · "), 34)
		end
		local lvl = 0
		for _, it in ipairs(list) do lvl = math.max(lvl, lvlOf(it)) end
		ui.invOverview.Text = ("%s · lvl %s · speed %s · cash %s\nincome %s/s · %s/m · equipped %d/%d · owned %d · unique %d · dupes %d\nbest %s\nworst %s"):format(
			tostring(LP and LP.Name or "-"), tostring(lvl > 0 and lvl or "-"), fmt(speed), tostring(cashRaw or "-"),
			fmt(incomeSum), fmt(incomeSum * 60), equipped, math.max(equipped, 6), owned, uniq, dupes,
			line(best), line(worst))
	end
	for _, child in ipairs(ui.invGrid:GetChildren()) do
		if child.Name == "InvCard" then child:Destroy() end
	end
	local shown = 0
	for i, it in ipairs(view) do
		if i > 96 then break end
		local rankNo = filterKey == "all" or filterKey == "unequipped" or filterKey == "equipped" and (tonumber(it.order) or i) or i
		if addInvTile(it, i, ui.invGrid, rankNo) then shown = shown + 1 end
	end
	ui.invEmpty.Visible = false
	if shown == 0 then
		local order = { "UNITS", "ITEMS", "GEARS", "AURAS", "PACKS", "MOUNTS" }
		for i, name in ipairs(order) do
			local card = new("Frame", {
				Parent = ui.invGrid, Name = "InvCard", LayoutOrder = i,
				Size = UDim2.fromOffset(CARD_W, 42),
				BackgroundTransparency = 0, BorderSizePixel = 0,
				BackgroundColor3 = COLOR.surface,
			})
			corner(card, 10)
			stroke(card, COLOR.line, 1)
			new("TextLabel", {
				Parent = card, BackgroundTransparency = 1,
				Position = UDim2.fromOffset(12, 6), Size = UDim2.fromOffset(140, 14),
				Font = Enum.Font.GothamBold, TextSize = 10, Text = name,
				TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = COLOR.text,
			})
			new("TextLabel", {
				Parent = card, BackgroundTransparency = 1,
				Position = UDim2.fromOffset(12, 22), Size = UDim2.fromOffset(CARD_W - 24, 11),
				Font = Enum.Font.Code, TextSize = 8,
				Text = "waiting · the hub opens the game inventory by itself and fills this list",
				TextXAlignment = Enum.TextXAlignment.Left, TextTruncate = Enum.TextTruncate.AtEnd,
				TextColor3 = COLOR.muted,
			})
		end
	end
	if ui.updateInvCanvas then task.defer(ui.updateInvCanvas) end
end

INVX.refreshRank = function()
	if not ui.rankList or not ui.rankRows then return end
	local list = {}
	for _, it in ipairs(state.invAll or {}) do list[#list + 1] = it end
	table.sort(list, function(a, b)
		local sa, sb = tonumber(a.smart) or 0, tonumber(b.smart) or 0
		if sa ~= sb then return sa > sb end
		return tostring(a.key) < tostring(b.key)
	end)
	local rows = ui.rankRows
	local bestBy = {}
	local top = nil
	for _, it in ipairs(list) do
		if not top then top = it end
		local cat = tostring(it.cat or ""):upper()
		local slot = nil
		if cat:find("UNIT", 1, true) then
			slot = "unit"
		elseif cat:find("GEAR", 1, true) then
			slot = "gear"
		elseif cat:find("AURA", 1, true) then
			slot = "aura"
		elseif cat:find("PACK", 1, true) then
			slot = "pack"
		elseif cat:find("ITEM", 1, true) then
			slot = "item"
		end
		if slot and not bestBy[slot] then bestBy[slot] = it end
	end
	local function put(label, it)
		if not label then return end
		if it then
			label.Text = ("#%d %s · %s"):format(tonumber(it.order) or 0, clip(tostring(it.name), 14), INVX.bestLine(it))
			label.TextColor3 = COLOR.cyan
		else
			label.Text = "-"
			label.TextColor3 = COLOR.muted
		end
	end
	put(rows.all, top)
	put(rows.unit, bestBy.unit)
	put(rows.gear, bestBy.gear)
	put(rows.aura, bestBy.aura)
	put(rows.pack, bestBy.pack)
	put(rows.item, bestBy.item)
	if ui.rankDesc then
		ui.rankDesc.Text = ("%d scanned · smart = rarity + mutated + stats"):format(#list)
	end
	for _, child in ipairs(ui.rankList:GetChildren()) do
		if child.Name == "InvCard" then child:Destroy() end
	end
	local shown = 0
	for index, it in ipairs(list) do
		if index > 40 then break end
		if addInvTile(it, 20 + index, ui.rankList, index) then shown = shown + 1 end
	end
	if ui.rankEmpty then ui.rankEmpty.Visible = shown == 0 end
	if ui.updateRankCanvas then task.defer(ui.updateRankCanvas) end
end

tabRenderers.steal = function()
	refreshStealRows()
	if not state.stealOn and #(state.packs or {}) == 0 and not ui.sceneAuto and not state.busy then
		ui.sceneAuto = true
		task.spawn(function()
			state.packs = scanPacks(false)
			state.scannedAt = os.clock()
			refreshPackList()
			if refreshDash then refreshDash() end
			ui.sceneAuto = false
		end)
	end
end
tabRenderers.packs = function() refreshPackList() end
tabRenderers.inv = function()
	ui.invAutoAt = 0
	refreshInv()
end
tabRenderers.rank = function()
	ui.invAutoAt = 0
	INVX.refreshRank()
end
tabRenderers.move = function() refreshMoveRows() end
tabRenderers.remotes = function() refreshRemotes() end
tabRenderers.ui = function() refreshUiList() end
tabRenderers.dash = function() refreshDash() end
tabRenderers.wave = function() refreshWaveRows() end

-- ============================================================
-- 13. BOOT — standalone window or hosted PACK tab
-- ============================================================
local function buildSheet(root)
	local sheet = new("Frame", {
		Parent = root, Name = "Sheet", Visible = false,
		Position = UDim2.fromOffset(0, SHEET_Y),
		Size = UDim2.new(1, 0, 1, SHEET_H_OFF),
		BackgroundTransparency = 0, BorderSizePixel = 0,
		BackgroundColor3 = COLOR.bg, ClipsDescendants = true,
	})
	ui.sheet = sheet
	ui.sheetTag = new("TextLabel", {
		Parent = sheet, Position = UDim2.fromOffset(12, 12), Size = UDim2.fromOffset(52, 16),
		BackgroundTransparency = 0, BorderSizePixel = 0, BackgroundColor3 = COLOR.raised,
		Font = Enum.Font.Code, TextSize = 9, Text = "REMOTE", TextColor3 = COLOR.cyan,
	})
	corner(ui.sheetTag, 4)
	ui.sheetName = new("TextLabel", {
		Parent = sheet, BackgroundTransparency = 1,
		Position = UDim2.fromOffset(72, 6), Size = UDim2.fromOffset(280, 22),
		Font = Enum.Font.GothamSemibold, TextSize = 14, Text = "",
		TextXAlignment = Enum.TextXAlignment.Left, TextTruncate = Enum.TextTruncate.AtEnd,
		TextColor3 = COLOR.text,
	})
	local closed = new("TextButton", {
		Parent = sheet, AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -8, 0, 6),
		Size = UDim2.fromOffset(34, 34), BackgroundTransparency = 1, BorderSizePixel = 0,
		AutoButtonColor = false, Font = Enum.Font.Gotham, TextSize = 18, Text = "×",
		TextColor3 = COLOR.muted,
	})
	corner(closed, 8)
	closed.Activated:Connect(function() closeSheet() end)
	ui.sheetPath = new("TextLabel", {
		Parent = sheet, BackgroundTransparency = 1,
		Position = UDim2.fromOffset(12, 30), Size = UDim2.fromOffset(380, 14),
		Font = Enum.Font.Code, TextSize = 9, Text = "",
		TextXAlignment = Enum.TextXAlignment.Left, TextTruncate = Enum.TextTruncate.AtEnd,
		TextColor3 = COLOR.muted,
	})
	new("TextLabel", {
		Parent = sheet, BackgroundTransparency = 1,
		Position = UDim2.fromOffset(12, 58), Size = UDim2.fromOffset(396, 14),
		Font = Enum.Font.Code, TextSize = 9, Text = "ARGS · COMMA SEPARATED LUA VALUES",
		TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = COLOR.dim,
	})
	ui.argsBox = new("TextBox", {
		Parent = sheet, Position = UDim2.fromOffset(12, 76), Size = UDim2.fromOffset(396, 104),
		BackgroundTransparency = 0, BorderSizePixel = 0, BackgroundColor3 = COLOR.surface,
		Font = Enum.Font.Code, TextSize = 12, PlaceholderText = "1, \"text\", {a = 2}",
		PlaceholderColor3 = COLOR.dim, ClearTextOnFocus = false, MultiLine = true,
		TextWrapped = true, Text = "", TextColor3 = COLOR.text,
		TextXAlignment = Enum.TextXAlignment.Left, TextYAlignment = Enum.TextYAlignment.Top,
	})
	corner(ui.argsBox, 8)
	stroke(ui.argsBox, COLOR.line, 1)
	ui.actionBtn = new("TextButton", {
		Parent = sheet, Position = UDim2.fromOffset(12, 192), Size = UDim2.fromOffset(160, 40),
		BackgroundTransparency = 0, BorderSizePixel = 0, AutoButtonColor = false,
		BackgroundColor3 = COLOR.cyan, Font = Enum.Font.GothamBold, TextSize = 12,
		Text = "FIRE", TextColor3 = COLOR.bg,
	})
	corner(ui.actionBtn, 8)
	ui.actionBtn.Activated:Connect(function() doFire(ui.sheetRemote, 1) end)
	ui.burstBtn = new("TextButton", {
		Parent = sheet, Position = UDim2.fromOffset(182, 192), Size = UDim2.fromOffset(70, 40),
		BackgroundTransparency = 0, BorderSizePixel = 0, AutoButtonColor = false,
		BackgroundColor3 = COLOR.violet, Font = Enum.Font.GothamBold, TextSize = 12,
		Text = "×10", TextColor3 = COLOR.bg,
	})
	corner(ui.burstBtn, 8)
	ui.burstBtn.Activated:Connect(function() doFire(ui.sheetRemote, 10) end)
	local clearBtn = new("TextButton", {
		Parent = sheet, Position = UDim2.fromOffset(262, 192), Size = UDim2.fromOffset(146, 40),
		BackgroundTransparency = 0, BorderSizePixel = 0, AutoButtonColor = false,
		BackgroundColor3 = COLOR.raised, Font = Enum.Font.GothamSemibold, TextSize = 10,
		Text = "CLEAR", TextColor3 = COLOR.muted,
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
		Position = UDim2.fromOffset(12, 244), Size = UDim2.fromOffset(396, 122),
		Font = Enum.Font.Code, TextSize = 11, Text = "", TextWrapped = true,
		TextXAlignment = Enum.TextXAlignment.Left, TextYAlignment = Enum.TextYAlignment.Top,
		TextColor3 = COLOR.muted, ClipsDescendants = true,
	})
	new("TextLabel", {
		Parent = sheet, BackgroundTransparency = 1,
		Position = UDim2.fromOffset(12, 372), Size = UDim2.fromOffset(396, 14),
		Font = Enum.Font.Code, TextSize = 9,
		Text = "FIRE = FireServer · ×10 = burst · hold a card to copy its path",
		TextXAlignment = Enum.TextXAlignment.Left, TextTruncate = Enum.TextTruncate.AtEnd,
		TextColor3 = COLOR.dim,
	})
end

local function startAmbient()
	if ui.ambientOn then return end -- one ambient loop only: no script fights another
	ui.ambientOn = true
	ui.tickAt = os.clock()
	task.spawn(function()
		while ui.gui ~= nil and ui.gui.Parent ~= nil do
			local now = os.clock()
			if state.tapOn and now >= state.nextTapAt then
				state.nextTapAt = now + 0.4
				local okT, whyT = tapNow()
				if not okT then
					state.tapOn = false
					log("treadmill autotap off · " .. tostring(whyT), "amber")
					refreshStealRows()
				end
			end
			if state.claimOn and now >= state.nextClaimAt then
				state.nextClaimAt = now + 30
				task.spawn(function()
					local okC, whyC = claimAllNow()
					log(("claims: %s"):format(tostring(whyC)), okC and "green" or "amber")
					if refreshDash then refreshDash() end
				end)
			end
			if state.rebirthOn and now >= state.nextRebirthAt then
				state.nextRebirthAt = now + 60
				task.spawn(function()
					local okR, whyR = rebirthNow()
					log(("rebirth: %s"):format(tostring(whyR)), okR and "green" or "amber")
				end)
			end
			if state.stealOn and not state.busy then
				task.spawn(runStealCycle)
			end
			antiAfkTick(now)
			autoEquipTick(now)
			if state.turboOn and now >= (state.turboAt or 0) then
				state.turboAt = now + 2
				local h = getHum()
				if h then
					local cur = nil
					pcall(function() cur = tonumber(h.WalkSpeed) end)
					local want = tonumber(state.turboWalk) or 60
					if cur and math.abs(cur - want) > 0.5 then
						local shp = getFn("sethiddenproperty")
						local done = false
						if shp then
							local okS, res = pcall(shp, h, "WalkSpeed", want)
							done = okS and res ~= false
						end
						if not done then pcall(function() h.WalkSpeed = want end) end
					end
				end
			end
			if state.buyOn and now >= (state.buyAt or 0) then
				state.buyAt = now + 60
				task.spawn(function()
					local okC, whyC = PACKX.buyBest("coach")
					log("best coach · " .. tostring(whyC), okC and "green" or "amber")
					task.wait(0.3)
					local okT, whyT = PACKX.buyBest("trail")
					log("best trail · " .. tostring(whyT), okT and "green" or "amber")
					state.buyText = clip("coach " .. tostring(whyC) .. " · trail " .. tostring(whyT), 60)
					if refreshDash then refreshDash() end
				end)
			end
			if not ui.collectionApp and state.autoScan ~= false then
				if now >= (ui.invAutoAt or 0) then
					ui.invAutoAt = now + 2
					if not ui.invScanning then
						ui.invScanning = true
						if INVX.invHead then INVX.invHead() end
						task.spawn(function()
							local ok, res = INVX.scanInventoryAll()
							ui.invScanning = false
							-- self-check AI: if the scan came back empty twice, note it instead of pretending it worked
							if not ok then
								state.aiMisses = (state.aiMisses or 0) + 1
								if state.aiMisses == 3 then log("self-check · no unit cards found in the game UI yet", "amber") end
							else
								state.aiMisses = 0
							end
							if INVX.invHead then INVX.invHead() end
						end)
					end
				end
				if now >= (ui.packAutoAt or 0) then
					ui.packAutoAt = now + 12
					if (ui.tab == "packs" or state.stealOn) and not state.busy then
						task.spawn(function()
							local entries = scanPacks(false)
							if #entries == 0 then entries = scanPacks(true) end
							state.packs = entries
							state.scannedAt = os.clock()
							if ui.tab == "packs" then refreshPackList() end
						end)
					end
				end
				if now >= (ui.remAutoAt or 0) then
					ui.remAutoAt = now + 20
					remoteCache.at = 0
					allRemotes()
					if ui.tab == "remotes" then refreshRemotes() end
				end
			end
			if now >= (ui.waveAt or 0) then
				ui.waveAt = now + 0.4
				readDungeonState(now)
			end
			if ui.tab == "dash" and now >= (ui.dashNext or 0) then
				ui.dashNext = now + 0.5
				refreshDash()
			end
			if ui.tab == "wave" and now >= (ui.waveNext or 0) then
				ui.waveNext = now + 0.5
				refreshWaveRows()
			end
			if ui.tab == "inv" and now >= (ui.invNext or 0) then
				ui.invNext = now + 0.5
				refreshInv()
			end
			if move.snaps > (ui.snapsSeen or 0) then
				ui.snapsSeen = move.snaps
				ui.autoTunePending = true
			end
			if state.autoTune ~= false and ui.autoTunePending and not state.busy and not move.testing and now >= (ui.autoTuneAt or 0) then
				ui.autoTunePending = false
				ui.autoTuneAt = now + 15
				state.aiFixes = (state.aiFixes or 0) + 1
				log("self-fix · snap-back seen → auto snap test", "amber")
				runSnapTest()
			end
			ui.tickAt = os.clock()
			task.wait(0.05)
		end
	end)
end

local function startWatchdog()
	if ui.watchdogOn then return end -- one watchdog only
	ui.watchdogOn = true
	task.spawn(function()
		while ui.gui ~= nil and ui.gui.Parent ~= nil do
			task.wait(1)
			if ui.tickAt and os.clock() - ui.tickAt > 2 then
				state.aiFixes = (state.aiFixes or 0) + 1
				log("self-fix · AI loop restarted", "amber")
				ui.ambientOn = false
				startAmbient()
			end
		end
	end)
end

local function moveWindow(offsetX, offsetY)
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
	UserInputService.InputBegan:Connect(function(input, processed)
		if processed then return end
		if input.KeyCode == Enum.KeyCode.RightControl and ui.root then
			setWindowVisible(not (ui.root.Visible == true))
		end
	end)
	UserInputService.InputChanged:Connect(function(input)
		if not ui.dragging or not ui.dragOrigin then return end
		if input.UserInputType ~= Enum.UserInputType.MouseMovement and input.UserInputType ~= Enum.UserInputType.Touch then return end
		local delta = input.Position - ui.dragStart
		moveWindow(ui.dragOrigin.X.Offset + delta.X, ui.dragOrigin.Y.Offset + delta.Y)
	end)
	UserInputService.InputEnded:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			ui.dragging = false
		end
	end)
	local camera = workspace.CurrentCamera
	if camera then
		camera:GetPropertyChangedSignal("ViewportSize"):Connect(function() fitWindow() end)
	end
end

local api = nil

local function boot()
	if not game:IsLoaded() then game.Loaded:Wait() end
	loadArgs()
	loadFlags()
	buildUI()
	buildSheet(ui.root)
	setTab("steal")

	if EMBED then
		startAmbient()
		startWatchdog()
		refreshStealRows()
		refreshMoveRows()
		refreshPackList()
		refreshDash()
		refreshWaveRows()
		if state.autoLoad then
			local okQ, whyQ = queueAutoLoad()
			if not okQ then log("auto load · " .. tostring(whyQ), "amber") end
		end
		if type(HOST) == "table" then
			HOST.stop = function()
				ui.halt = true
				for _, def in ipairs(stealDefs) do def.set(false) end
				ui.gui = nil
			end
		end
		if type(HOST.mounted) == "function" then pcall(HOST.mounted, ui.root) end
		setStatus("READY", "green")
		log(("PACK tab ready · %d remotes · anti-afk %s · auto load %s"):format(
			#allRemotes(), state.antiAfk and "ON" or "off", state.autoLoad and "ON" or "off"), "green")
		if state.autoLoad then
			log(("auto load restored · steal %s · claim %s · sell %s · inv auto-opens"):format(
				state.stealOn and "ON" or "off", state.claimOn and "ON" or "off", state.sellOn and "ON" or "off"), "cyan")
		end
		return
	end

	local previous = GENV[GENV_KEY]
	if type(previous) == "table" and type(previous.destroy) == "function" then
		pcall(previous.destroy)
	end
	ui.destroy = function()
		for _, def in ipairs(stealDefs) do def.set(false) end
		if ui.gui then pcall(function() ui.gui:Destroy() end) end
		ui.gui = nil
		if api and GENV[GENV_KEY] == api then GENV[GENV_KEY] = nil end
	end
	fitWindow()
	startInput()
	setWindowVisible(true)
	startAmbient()
	startWatchdog()
	refreshStealRows()
	refreshMoveRows()
	refreshPackList()
	refreshDash()
	refreshWaveRows()
	if state.autoLoad then
		local okQ, whyQ = queueAutoLoad()
		if okQ then
			log("auto load · scanner queued after teleport", "cyan")
		else
			log("auto load · " .. tostring(whyQ), "amber")
		end
		log(("auto load restored · steal %s · claim %s · sell %s"):format(
			state.stealOn and "ON" or "off", state.claimOn and "ON" or "off", state.sellOn and "ON" or "off"), "cyan")
	end

	api = {
		show = function() setWindowVisible(true) end,
		hide = function() setWindowVisible(false) end,
		toggle = function()
			if ui.root then setWindowVisible(not (ui.root.Visible == true)) end
		end,
		steal = function() runStealCycle() end,
		scan = function()
			local entries = scanPacks(true)
			state.packs = entries
			state.scannedAt = os.clock()
			refreshPackList()
			return #entries
		end,
		report = function() return buildReport() end,
		destroy = function() if ui.destroy then ui.destroy() end end,
	}
	GENV[GENV_KEY] = api
	setStatus("READY", "green")
	log(("PACK HUB ready · %d remotes · %d packs"):format(#allRemotes(), #(state.packs or {})), "green")
end

boot()
