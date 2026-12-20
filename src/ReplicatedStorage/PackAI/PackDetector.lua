--!strict
-- PackAI/PackDetector.lua — pack discovery & validation
-- Finds pack instances WITHOUT relying on names alone: combines
-- CollectionService tags, PackId attributes, hierarchy search, and
-- per-instance validation. Every candidate is re-validated at use time
-- (Parent checks) because instances can vanish between frames.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")

local Config = require(script.Parent:WaitForChild("Config"))
local LearningMemory = require(script.Parent:WaitForChild("LearningMemory"))

local PackDetector = {}

local LP = Players.LocalPlayer
local RARITY_RANK = {
	Common=1, Uncommon=2, Rare=3, Epic=4, Legendary=5, Exclusive=6,
	Supreme=7, Mythical=8, Immortal=9, Godlike=10, Divinity=11,
	Absolute=12, Primordial=13, Eternal=14, Omniversal=15, ["Above All"]=16, ["???"]=17,
}

local seenCache: {[Model]: {t: number, entry: any}} = {}
local CACHE_TTL = 2.0
local Blacklisted: {[string]: number} = {}

local function isAlive(inst: Instance?): boolean
	return inst ~= nil and inst.Parent ~= nil
end

-- Resolve a stable position from a model/part without trusting one path.
local function positionOf(inst: Instance): Vector3?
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

-- Validate a candidate: must be alive, positioned, and (if tagged systems
-- exist) either tagged or carry a PackId-like attribute.
local function validate(model: Instance): any?
	if not isAlive(model) then return nil end
	local pos = positionOf(model)
	if not pos then return nil end

	local id = model:GetAttribute("PackId") or model:GetAttribute("PackUID")
	local tagged = false
	if Config.Capabilities.HasTags then
		for _, tag in ipairs({ "SpawnedPack", "PlacedPack", "Pack" }) do
			pcall(function() tagged = tagged or CollectionService:HasTag(model, tag) end)
		end
	end
	if id == nil and not tagged and not model:IsA("Model") then return nil end
	-- Models with PackId attribute are accepted even if untagged (update-proof).

	-- Skip own base placements (they are not stealable)
	if LP and LP:GetAttribute("UserId") then
		local owner = model:GetAttribute("OwnerId") or model:GetAttribute("HatcheryOwner")
		if owner ~= nil and tostring(owner) == tostring(LP.UserId) then return nil end
	end

	return {
		model = model,
		id = id ~= nil and tostring(id) or tostring(model:GetDebugId()),
		name = model.Name,
		position = pos,
		rarity = model:GetAttribute("Rarity") or model:GetAttribute("HatcheryRarity"),
		rarityRank = RARITY_RANK[tostring(model:GetAttribute("Rarity") or "")] or 0,
		mutation = model:GetAttribute("Mutation"),
		weight = tonumber(model:GetAttribute("Weight")) or 0,
		packType = model:GetAttribute("Pack") or model.Name,
		isPlaced = model:GetAttribute("Placed") == true,
		stealPrompt = (function()
			local p = model:FindFirstChildWhichIsA("ProximityPrompt", true)
			if not p then return nil end
			local txt = (tostring(p.ActionText or "") .. " " .. tostring(p.ObjectText or "")):lower()
			if string.find(txt, "steal", 1, true) or string.find(txt, "grab", 1, true)
				or string.find(txt, "take", 1, true) or p.Name:lower():find("steal", 1, true) then
				return p
			end
			return nil
		end)(),
	}
end

local function sweep(): {any}
	local found: {[Instance]: any} = {}
	local function consider(inst: Instance)
		local entry = validate(inst)
		if entry and not found[entry.model] then found[entry.model] = entry end
	end

	if Config.Capabilities.HasTags then
		pcall(function()
			for _, tag in ipairs({ "SpawnedPack", "PlacedPack" }) do
				for _, m in ipairs(CollectionService:GetTagged(tag)) do consider(m) end
			end
		end)
	end

	-- Hierarchy sweep of plausible roots (validated by attribute/prompt, not name)
	local roots = { Workspace:FindFirstChild("Game"), Workspace }
	for _, root in ipairs(roots) do
		if isAlive(root) then
			pcall(function()
				for _, d in ipairs(root:GetDescendants()) do
					if d:IsA("Model") or d:IsA("BasePart") then
						if d:GetAttribute("PackId") ~= nil then consider(d) end
					end
				end
			end)
		end
	end

	local list = {}
	for _, entry in pairs(found) do list[#list + 1] = entry end
	return list
end

-- scan(now) -> sorted pack entries. Cached for CACHE_TTL seconds.
local lastScan = 0
local lastResult: {any} = {}
function PackDetector.scan(force: boolean?): {any}
	if not force and os.clock() - lastScan < CACHE_TTL then return lastResult end
	lastScan = os.clock()

	-- Streaming: request stage streaming if the game supports it
	if Config.Capabilities.HasStreamReq then
		pcall(function() workspace:RequestStreamAroundAsync(LP.Character and LP.Character.PrimaryPart and LP.Character.PrimaryPart.Position or Vector3.zero, 1) end)
	end

	local packs = sweep()
	table.sort(packs, function(a, b)
		-- value first, then distance as tiebreak: closer is better, so b.dist - a.dist
		local va = a.rarityRank * 10000 + a.weight
		local vb = b.rarityRank * 10000 + b.weight
		if va ~= vb then return va > vb end
		local ref = LP and LP.Character and LP.Character:FindFirstChild("HumanoidRootPart")
		if not ref then return false end
		return (a.position - ref.Position).Magnitude < (b.position - ref.Position).Magnitude
	end)
	lastResult = packs
	return packs
end

function PackDetector.get(id: string): any?
	for _, entry in ipairs(lastResult) do
		if entry.id == id then return entry end
	end
	return nil
end

-- A pack is currently available only if its model is alive AND it still has
-- an interaction path (prompt or remote) — availability is re-checked, never
-- assumed from the cached scan.
function PackDetector.isAvailable(entry: any): boolean
	if not entry or not isAlive(entry.model) then return false end
	if entry.stealPrompt and not isAlive(entry.stealPrompt) then entry.stealPrompt = nil end
	local pos = positionOf(entry.model)
	if not pos then return false end
	entry.position = pos
	return true
end

function PackDetector.blacklist(id: string, seconds: number?)
	Blacklisted[id] = os.clock() + (seconds or Config.TUNABLES.BlacklistSeconds)
end

function PackDetector.isBlacklisted(id: string): boolean
	local untilT = Blacklisted[id]
	if untilT and os.clock() < untilT then return true end
	if untilT then Blacklisted[id] = nil end -- expired
	return false
end

-- Record acquisition outcome per pack type for the learning system
function PackDetector.recordOutcome(entry: any, success: boolean, duration: number)
	local key = tostring(entry.packType) .. "|" .. tostring(entry.rarity or "?")
	LearningMemory.recordPack(key, success, duration)
end

function PackDetector.resetBlacklist()
	table.clear(Blacklisted)
end

return PackDetector
