--!nonstrict
-- PackAI/PackDetector.lua — pack discovery, LUCK ranking, validation
-- Finds every stealable pack in the replicated world without trusting names:
-- CollectionService tags, PackId/PackUID/PackName attributes, hierarchy sweeps
-- under Game.Packs / Plots, and steal-style prompts. Every candidate is
-- re-validated at use time because instances vanish between frames.
--
-- Each entry carries a LUCK MULTIPLIER score. The engine always prefers the
-- biggest luck multiplier it can reach, and only then distance/rarity.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Config = require(script.Parent:WaitForChild("Config"))
local LearningMemory = require(script.Parent:WaitForChild("LearningMemory"))
local BaseFinder = require(script.Parent:WaitForChild("BaseFinder"))

local PackDetector = {}

local LP = Players.LocalPlayer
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

local Blacklisted = {}

-- ============================================================
-- Config lookups (PacksConfig: name -> luck), resolved once
-- ============================================================
local packConfig = nil
local packConfigTried = false

local function getPacksConfig()
	if packConfigTried then return packConfig end
	packConfigTried = true
	local ok, mod = pcall(function()
		local shared = ReplicatedStorage:FindFirstChild("Shared")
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

-- ============================================================
-- Small helpers
-- ============================================================
local function isAlive(inst)
	return inst ~= nil and inst.Parent ~= nil
end

local function positionOf(inst)
	local ok, pos = pcall(function()
		if inst:IsA("BasePart") then return inst.Position end
		if inst:IsA("Model") then
			if inst.PrimaryPart then return inst.PrimaryPart.Position end
			return inst:GetPivot().Position
		end
		local part = inst:FindFirstChildWhichIsA("BasePart", true)
		return part and part.Position or nil
	end)
	if ok and typeof(pos) == "Vector3" then return pos end
	return nil
end

local function stealPromptOf(model)
	local best = nil
	pcall(function()
		for _, d in ipairs(model:GetDescendants()) do
			if d:IsA("ProximityPrompt") then
				local text = (tostring(d.ActionText or "") .. " " .. tostring(d.ObjectText or "") .. " " .. d.Name):lower()
				if text:find("steal", 1, true) or text:find("grab", 1, true)
					or text:find("take", 1, true) or text:find("pick", 1, true) then
					best = d
					return
				end
			end
		end
	end)
	return best
end

local function stageOf(model)
	local cur = model.Parent
	local depth = 0
	while cur and cur ~= Workspace and depth < 6 do
		local n = tostring(cur.Name):lower()
		if n:find("stage", 1, true) or n:find("zone", 1, true) then return cur.Name end
		cur = cur.Parent
		depth += 1
	end
	local attr = model:GetAttribute("Pack") or model:GetAttribute("Stage")
	return attr and tostring(attr) or nil
end

local function stageNumber(name)
	local n = tostring(name or ""):match("%d+")
	return tonumber(n) or 0
end

-- ============================================================
-- Luck scoring
-- ============================================================
-- Returns: luck multiplier (number?), source string
function PackDetector.luckOf(model, packName)
	for _, attr in ipairs(LUCK_ATTRS) do
		local ok, v = pcall(function() return model:GetAttribute(attr) end)
		if ok and type(v) == "number" and v > 0 then return v, "attr:" .. attr end
	end
	local fromConfig, tableName = configLuck(packName or model.Name)
	if fromConfig then return fromConfig, "config:" .. tostring(tableName) end
	local rarity = model:GetAttribute("Rarity") or model:GetAttribute("HatcheryRarity")
	local rank = RARITY_RANK[tostring(rarity)] or 0
	local mut = model:GetAttribute("Mutation")
	local mutScore = MUTATION_SCORE[tostring(mut)] or 0
	if rank > 0 or mutScore > 0 then
		return rank + mutScore / 20, "derived"
	end
	return nil, "none"
end

-- Weighted rank used for "steal the best pack" decisions.
function PackDetector.scoreLuck(entry)
	if not entry then return 0 end
	local luck = entry.luck or 0
	local stage = stageNumber(entry.stage)
	return luck * 1e6 * (1 + stage * 0.02)
		+ (entry.rarityRank or 0) * 1e4
		+ (entry.mutationScore or 0) * 1e3
		+ (entry.weight or 0) * 10
		+ (entry.isPlaced and -2e5 or 0)
end

-- ============================================================
-- Candidate validation
-- ============================================================
local function validate(model)
	if not isAlive(model) then return nil end
	local pos = positionOf(model)
	if not pos then return nil end

	local id = model:GetAttribute("PackId") or model:GetAttribute("PackUID")
	local tagged = false
	if Config.Capabilities.HasTags then
		pcall(function()
			for _, tag in ipairs({ "SpawnedPack", "PlacedPack", "Pack", "Stealable" }) do
				if CollectionService:HasTag(model, tag) then tagged = true ; break end
			end
		end)
	end

	local prompt = stealPromptOf(model)
	if id == nil and not tagged and not prompt then return nil end

	-- Never target our own base: those packs cannot be stolen.
	local ownPlot = false
	pcall(function() ownPlot = BaseFinder.isOwn(model) end)
	if ownPlot then return nil end

	local rarity = model:GetAttribute("Rarity") or model:GetAttribute("HatcheryRarity")
	local rarityRank = RARITY_RANK[tostring(rarity or "")] or 0
	local mutation = model:GetAttribute("Mutation")
	local mutationScore = MUTATION_SCORE[tostring(mutation or "")] or 0
	local weight = tonumber(model:GetAttribute("Weight")) or 0
	local luck, luckSource = PackDetector.luckOf(model, model.Name)

	local entry = {
		model = model,
		id = id ~= nil and tostring(id) or tostring(model:GetDebugId()),
		name = model.Name,
		position = pos,
		rarity = rarity,
		rarityRank = rarityRank,
		mutation = mutation,
		mutationScore = mutationScore,
		weight = weight,
		packType = model:GetAttribute("Pack") or model.Name,
		isPlaced = model:GetAttribute("Placed") == true,
		stage = stageOf(model),
		luck = luck or 0,
		luckSource = luckSource,
		stealPrompt = prompt,
	}
	entry.luckScore = PackDetector.scoreLuck(entry)
	return entry
end

-- ============================================================
-- Discovery sweep
-- ============================================================
local function sweep(deep)
	local found = {}
	local function consider(inst)
		local entry = validate(inst)
		if entry and not found[entry.model] then found[entry.model] = entry end
	end

	if Config.Capabilities.HasTags then
		pcall(function()
			for _, tag in ipairs({ "SpawnedPack", "PlacedPack", "Pack", "Stealable" }) do
				for _, m in ipairs(CollectionService:GetTagged(tag)) do consider(m) end
			end
		end)
	end

	local gameFolder = Workspace:FindFirstChild("Game")
	local packsRoot = gameFolder and gameFolder:FindFirstChild("Packs")
	if packsRoot then
		pcall(function()
			local n = 0
			for _, d in ipairs(packsRoot:GetDescendants()) do
				n = n + 1
				if n % 500 == 0 then task.wait() end
				if d:IsA("Model") or d:IsA("BasePart") then
					if d:GetAttribute("PackId") ~= nil or stealPromptOf(d) then consider(d) end
				end
			end
		end)
	end

	if deep then
		pcall(function()
			local count = 0
			for _, d in ipairs(Workspace:GetDescendants()) do
				count += 1
				if count > Config.TUNABLES.DeepScanLimit then break end
				if count % 1500 == 0 then task.wait() end
				if (d:IsA("Model") or d:IsA("BasePart")) and d:GetAttribute("PackId") ~= nil then
					consider(d)
				end
			end
		end)
		pcall(function()
			local count = 0
			for _, d in ipairs(Workspace:GetDescendants()) do
				count += 1
				if count > Config.TUNABLES.DeepScanLimit then break end
				if count % 1500 == 0 then task.wait() end
				if d:IsA("ProximityPrompt") then
					local text = (tostring(d.ActionText or "") .. " " .. tostring(d.ObjectText or "") .. " " .. d.Name):lower()
					if text:find("steal", 1, true) or text:find("grab", 1, true) then
						local parent = d.Parent
						if parent then
							local root = parent
							if root:IsA("BasePart") or root:IsA("Attachment") then
								root = root.Parent or root
							end
							consider(root)
						end
					end
				end
			end
		end)
		local plots = Workspace:FindFirstChild("Plots")
		if plots then
			pcall(function()
				local pi = 0
				for _, plot in ipairs(plots:GetChildren()) do
					pi += 1
					if pi % 3 == 0 then task.wait() end
					for _, d in ipairs(plot:GetDescendants()) do
						if d:IsA("Model") and d:GetAttribute("PackId") ~= nil then consider(d) end
					end
				end
			end)
		end
	end

	local list = {}
	for _, entry in pairs(found) do list[#list + 1] = entry end
	return list
end

local lastScan = 0
local lastResult = {}
local CACHE_TTL = 0.35

-- scan(force, deep) -> entries sorted by luck multiplier (best first)
function PackDetector.scan(force, deep)
	if not force and os.clock() - lastScan < CACHE_TTL and #lastResult > 0 then return lastResult end
	lastScan = os.clock()

	if Config.Capabilities.HasStreamReq and LP and LP.Character then
		local r = LP.Character:FindFirstChild("HumanoidRootPart")
		if r then pcall(function() Workspace:RequestStreamAroundAsync(r.Position, 1) end) end
	end

	local packs = sweep(deep)
	local ref = LP and LP.Character and LP.Character:FindFirstChild("HumanoidRootPart")
	for _, e in ipairs(packs) do
		e.distance = ref and (e.position - ref.Position).Magnitude or 9999
	end
	table.sort(packs, function(a, b)
		if a.luckScore ~= b.luckScore then return a.luckScore > b.luckScore end
		return (a.distance or 9999) < (b.distance or 9999)
	end)
	lastResult = packs
	return packs
end

function PackDetector.get(id)
	for _, entry in ipairs(lastResult) do
		if entry.id == id then return entry end
	end
	return nil
end

-- Best pack by luck multiplier that is actually reachable right now.
function PackDetector.best(deep)
	for _, entry in ipairs(PackDetector.scan(true, deep)) do
		if not PackDetector.isBlacklisted(entry.id) and PackDetector.isAvailable(entry) then
			return entry
		end
	end
	return nil
end

function PackDetector.ranking(count)
	local out = {}
	for i = 1, math.min(count or 10, #lastResult) do
		local e = lastResult[i]
		out[#out + 1] = ("%d. %s | luck=%s (%s) | rarity=%s | %s | %dm"):format(
			i, tostring(e.name), tostring(e.luck), tostring(e.luckSource or "?"),
			tostring(e.rarity or "?"), tostring(e.stage or "map"), math.floor(e.distance or 0))
	end
	return out
end

function PackDetector.isAvailable(entry)
	if not entry or not isAlive(entry.model) then return false end
	if entry.stealPrompt and not entry.stealPrompt.Parent then entry.stealPrompt = nil end
	local pos = positionOf(entry.model)
	if not pos then return false end
	entry.position = pos
	return true
end

function PackDetector.blacklist(id, seconds)
	Blacklisted[tostring(id)] = os.clock() + (seconds or Config.TUNABLES.BlacklistSeconds)
end

function PackDetector.isBlacklisted(id)
	local untilT = Blacklisted[tostring(id)]
	if untilT and os.clock() < untilT then return true end
	if untilT then Blacklisted[tostring(id)] = nil end
	return false
end

function PackDetector.recordOutcome(entry, success, duration)
	local key = tostring(entry.packType) .. "|" .. tostring(entry.rarity or "?")
	LearningMemory.recordPack(key, success, duration)
end

function PackDetector.resetBlacklist()
	table.clear(Blacklisted)
end

return PackDetector
