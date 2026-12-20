-- PackAI/BaseFinder.lua — find MY base, never someone else's
-- The engine must always come home to the plot that belongs to the local
-- player. Plot folders are often ordered randomly and the first child is
-- frequently another player's plot, so this module requires POSITIVE ownership
-- evidence before it accepts a plot:
--
--   1.00  owner attribute / value equal to my UserId
--   0.95  my own placed packs inside the plot
--   0.90  a descendant named after my account or display name
--   0.85  a StringValue/ObjectValue holding my UserId or a reference to me
--   0.80  a text label / attribute containing my UserId
--   0.75  plot matching my RespawnLocation (the game spawns me on my plot)
--   0.60  plot nearest my first spawn position
--
-- If nothing reaches ACCEPT_CONFIDENCE the finder refuses to guess and falls
-- back to the spawn point, which is always mine. That is what stops the AI
-- walking into other players' bases.

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")

local Config = require(script.Parent:WaitForChild("Config"))

local LP = Players.LocalPlayer
local BaseFinder = {}

-- Mover is optional at load time (guards the require order); ground-snap when
-- it is available, otherwise return the raw position.
local MoverModule = nil
local function getMover()
	if MoverModule == nil then
		MoverModule = false
		local ok, mod = pcall(function()
			return require(script.Parent:WaitForChild("Mover"))
		end)
		if ok and type(mod) == "table" then MoverModule = mod end
	end
	return MoverModule or nil
end

local function Mover_ground(pos)
	local m = getMover()
	if m and m.ground then return m.ground(pos) end
	return pos
end

local ACCEPT_CONFIDENCE = 0.7

BaseFinder.cache = nil
BaseFinder.cachedAt = 0
BaseFinder.lastStrategy = "none"
BaseFinder.spawnPoint = nil

local OWNER_ATTRS = {
	"HatcheryOwner", "OwnerId", "OwnerUserId", "PlacementIntroOwnerUserId",
	"Owner", "PlayerId", "UserId", "OwnerName", "PlayerName", "ClaimedBy",
}

local function lower(s)
	return tostring(s or ""):lower()
end

local function myIdentities()
	local name = lower(LP and LP.Name)
	local display = lower(LP and LP.DisplayName)
	local id = LP and tostring(LP.UserId) or ""
	return id, name, display
end

local function partPosition(inst)
	local ok, pos = pcall(function()
		if inst:IsA("BasePart") then return inst.Position end
		if inst:IsA("Model") then
			if inst.PrimaryPart then return inst.PrimaryPart.Position end
			return inst:GetPivot().Position
		end
		local p = inst:FindFirstChildWhichIsA("BasePart", true)
		return p and p.Position or nil
	end)
	if ok and typeof(pos) == "Vector3" then return pos end
	return nil
end

-- A plot's landing spot: prefer an obvious platform, else the biggest part.
local function plotPosition(plot)
	local best, bestScore = nil, -math.huge
	local ok = pcall(function()
		for _, d in ipairs(plot:GetDescendants()) do
			if d:IsA("BasePart") and d.Parent then
				local n = lower(d.Name)
				local score = 0
				if n:find("spawn", 1, true) then score += 50 end
				if n:find("base", 1, true) then score += 40 end
				if n:find("plot", 1, true) then score += 30 end
				if n:find("center", 1, true) or n:find("centre", 1, true) then score += 25 end
				if n:find("pad", 1, true) or n:find("slot", 1, true) then score += 10 end
				-- flat wide parts are usually the floor
				score += math.clamp(d.Size.X * d.Size.Z / 400, 0, 20)
				if score > bestScore then bestScore = score ; best = d end
			end
		end
	end)
	if best then return best.Position, best end
	return partPosition(plot), nil
end

local function slotList(plot)
	local slots = {}
	pcall(function()
		for _, d in ipairs(plot:GetDescendants()) do
			if d:IsA("BasePart") and d.Parent then
				local n = lower(d.Name)
				local isSlot = d:GetAttribute("SlotIndex") ~= nil
					or d:GetAttribute("PlacementSlot") ~= nil
					or n:find("slot", 1, true) ~= nil
					or n:find("pad", 1, true) ~= nil
					or n:find("plinth", 1, true) ~= nil
				if isSlot then
					local occupied = false
					for _, c in ipairs(d:GetChildren()) do
						if c:IsA("Model") and c:GetAttribute("PackId") ~= nil then occupied = true ; break end
					end
					slots[#slots + 1] = {
						part = d,
						position = d.Position,
						index = d:GetAttribute("SlotIndex"),
						occupied = occupied,
					}
				end
			end
		end
	end)
	table.sort(slots, function(a, b)
		local ai = tonumber(a.index) or 999
		local bi = tonumber(b.index) or 999
		return ai < bi
	end)
	return slots
end

-- Ownership evidence for one plot.
local function inspectDescendant(d, myId, myName, myDisplay, bump)
	for _, attr in ipairs(OWNER_ATTRS) do
		local v = d:GetAttribute(attr)
		if v ~= nil then
			local s = tostring(v)
			local ls = lower(s)
			if s == myId then bump(1.0, "attr:" .. attr)
			elseif ls == myName or ls == myDisplay then bump(0.9, "attr:" .. attr .. "@name")
			elseif myId ~= "" and s:find(myId, 1, true) then bump(0.8, "attr:" .. attr .. "@id") end
		end
	end

	if d:IsA("StringValue") or d:IsA("IntValue") or d:IsA("NumberValue") then
		local s = tostring(d.Value)
		if s == myId then bump(0.85, "value:" .. d.Name)
		elseif lower(s) == myName or lower(s) == myDisplay then bump(0.8, "value:" .. d.Name) end
	elseif d:IsA("ObjectValue") then
		if d.Value == LP then bump(1.0, "objectvalue:" .. d.Name) end
	elseif d:IsA("TextLabel") then
		local t = lower(d.Text)
		if (myName ~= "" and t:find(myName, 1, true)) or (myDisplay ~= "" and t:find(myDisplay, 1, true)) then
			bump(0.8, "text:" .. d.Name)
		end
	end

	-- my own packs placed on this plot prove it is mine
	if d:IsA("Model") and d:GetAttribute("PackId") ~= nil then
		for _, attr in ipairs(OWNER_ATTRS) do
			local v = d:GetAttribute(attr)
			if v ~= nil and tostring(v) == myId then bump(0.95, "ownPack") end
		end
	end

	if myName ~= "" and (lower(d.Name) == myName or lower(d.Name) == myDisplay) then
		bump(0.9, "name:" .. d.Name)
	end
end

local function ownershipScore(plot, myId, myName, myDisplay)
	local conf, why = 0, nil
	local function bump(c, w)
		if c > conf then conf, why = c, w end
	end

	local ok = pcall(function()
		local checked = 0
		for _, d in ipairs(plot:GetDescendants()) do
			checked = checked + 1
			if checked % 400 == 0 then task.wait() end
			if d.Parent then
				inspectDescendant(d, myId, myName, myDisplay, bump)
			end
		end
	end)
	if not ok then return 0, nil end
	return conf, why
end

-- Collect candidate plots without assuming a folder name exists.
local function candidatePlots()
	local out = {}
	local seen = {}
	local function add(inst)
		if inst and not seen[inst] and inst:IsA("Model") then
			seen[inst] = true
			out[#out + 1] = inst
		end
	end
	local plotsFolder = Workspace:FindFirstChild("Plots")
	if plotsFolder then
		for _, child in ipairs(plotsFolder:GetChildren()) do add(child) end
	end
	if #out == 0 then
		-- fall back to any top-level model whose name mentions "plot"
		for _, child in ipairs(Workspace:GetChildren()) do
			if child:IsA("Model") and lower(child.Name):find("plot", 1, true) then add(child) end
		end
	end
	return out
end

local function rememberSpawn()
	if BaseFinder.spawnPoint then return end
	local char = LP and LP.Character
	local r = char and char:FindFirstChild("HumanoidRootPart")
	if r then BaseFinder.spawnPoint = r.Position end
end

-- Nearest plot to a position (used only as a weak signal).
local function nearestPlot(plots, pos)
	local best, bestDist = nil, math.huge
	for _, plot in ipairs(plots) do
		local p = partPosition(plot)
		if p then
			local d = (p - pos).Magnitude
			if d < bestDist then best, bestDist = plot, d end
		end
	end
	return best, bestDist
end

function BaseFinder.invalidate()
	BaseFinder.cachedAt = 0
	BaseFinder.cache = nil
end

-- find(force) -> { plot, position, confidence, strategy, slots }
function BaseFinder.find(force)
	local now = os.clock()
	if not force and BaseFinder.cache and now - BaseFinder.cachedAt < Config.TUNABLES.BaseCacheSeconds then
		local plot = BaseFinder.cache.plot
		if plot and plot.Parent then return BaseFinder.cache end
		BaseFinder.cache = nil -- plot was destroyed: re-resolve
	end

	rememberSpawn()
	local myId, myName, myDisplay = myIdentities()
	local plots = candidatePlots()

	local result = {
		plot = nil, position = nil, confidence = 0,
		strategy = "none", slots = {}, radius = 120,
	}

	local bestPlot, bestConf, bestWhy = nil, 0, nil
	for _, plot in ipairs(plots) do
		local conf, why = ownershipScore(plot, myId, myName, myDisplay)
		if conf > bestConf then bestPlot, bestConf, bestWhy = plot, conf, why end
	end

	-- RespawnLocation points at my own spawn pad on most variants
	if bestConf < ACCEPT_CONFIDENCE and LP and LP.RespawnLocation then
		local respawn = LP.RespawnLocation
		if respawn and respawn.Parent then
			local near, dist = nearestPlot(plots, respawn.Position)
			if near and dist and dist < 400 then
				bestPlot, bestConf, bestWhy = near, 0.75, "respawn_location"
			end
		end
	end

	-- first spawn position (the game spawns you on your own plot)
	if bestConf < ACCEPT_CONFIDENCE and BaseFinder.spawnPoint then
		local near, dist = nearestPlot(plots, BaseFinder.spawnPoint)
		if near and dist and dist < 400 then
			bestPlot, bestConf, bestWhy = near, 0.6, "spawn_position"
		end
	end

	if bestPlot and bestConf >= ACCEPT_CONFIDENCE then
		local pos, part = plotPosition(bestPlot)
		result.plot = bestPlot
		result.position = pos and Mover_ground(pos) or nil
		result.confidence = bestConf
		result.strategy = bestWhy or "owner"
		result.slots = slotList(bestPlot)
		result.anchorPart = part
	else
		-- refuse to guess: the spawn point is always mine
		result.plot = nil
		result.confidence = bestConf
		result.strategy = myId ~= "" and "spawn_fallback" or "unknown"
		result.position = BaseFinder.spawnPoint or (LP and LP.RespawnLocation and LP.RespawnLocation.Position) or nil
		result.slots = {}
	end

	if result.position then
		result.position = Mover_ground(result.position)
	end

	BaseFinder.cache = result
	BaseFinder.cachedAt = now
	BaseFinder.lastStrategy = result.strategy
	return result
end

-- is this plot mine? (public, used by scanners to skip own packs)
function BaseFinder.isOwn(inst)
	if not inst then return false end
	-- Fast path: the resolved own plot is cached, so just check ancestry.
	local cached = BaseFinder.cache
	if cached == nil then
		local okf = pcall(function() BaseFinder.find() end)
		cached = okf and BaseFinder.cache or nil
	end
	if cached and cached.plot then
		local cur = inst
		local depth = 0
		while cur and cur ~= Workspace and depth < 12 do
			if cur == cached.plot then return true end
			cur = cur.Parent
			depth = depth + 1
		end
	end
	local myId, myName, myDisplay = myIdentities()
	local cur = inst
	local depth = 0
	while cur and cur ~= Workspace and depth < 12 do
		if lower(cur.Name):find("plot", 1, true) or cur:GetAttribute("SlotIndex") ~= nil then
			local conf = ownershipScore(cur, myId, myName, myDisplay)
			if conf >= ACCEPT_CONFIDENCE then return true end
		end
		cur = cur.Parent
		depth = depth + 1
	end
	return false
end

function BaseFinder.describe()
	local b = BaseFinder.find()
	return ("base=%s strategy=%s confidence=%.2f pos=%s slots=%d"):format(
		b.plot and b.plot.Name or "none", tostring(b.strategy),
		b.confidence or 0, tostring(b.position), #(b.slots or {}))
end

return BaseFinder
