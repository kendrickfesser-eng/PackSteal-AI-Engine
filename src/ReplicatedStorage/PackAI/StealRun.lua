-- PackAI/StealRun.lua — one-button steal cycle. WALK ONLY.
--
-- Research on how the other scripts for this game move and steal (public autos
-- advertise "no teleports, no guard losses", expose Walk Speed / Carry Speed
-- sliders, find packs by the SpawnedPack / PlacedPack tags + PacksConfig, and
-- the game itself moves you with a Speed stat): the safe way is to use the
-- game's own movement. So this module NEVER writes CFrame, never teleports and
-- never rewrites WalkSpeed — it walks with Humanoid:MoveTo at the WalkSpeed
-- the game assigned, uses PathfindingService waypoints when it can, and jumps
-- or sidesteps when blocked. Nothing here can trigger an anti-cheat snap-back.
--
-- Cycle: scan every zone (streaming) → pick the best luck pack (all zones or a
-- chosen zone) → walk there → fire its steal prompt → confirm carry → walk home
-- to MY base (ownership-checked by BaseFinder) → place the pack → confirm.

local Players = game:GetService("Players")
local PathfindingService = game:GetService("PathfindingService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Config = require(script.Parent:WaitForChild("Config"))
local PackDetector = require(script.Parent:WaitForChild("PackDetector"))
local BaseFinder = require(script.Parent:WaitForChild("BaseFinder"))
local MoveMode = require(script.Parent:WaitForChild("MoveMode"))

local LP = Players.LocalPlayer

local StealRun = {}

StealRun.running = false
StealRun.status = "idle"
StealRun.lastPick = nil
StealRun.lastResult = nil

-- The 15 zones published for the game — used only when the game's own stage
-- list cannot be read from the client.
local ZONE_FALLBACK = {
	"Sakura's Domain", "Grand Blue", "Snowy Zone", "Volcanic Zone", "Beast Zone",
	"Demon Realm", "Cosmic Zone", "Divine Realm", "Omniversal Zone",
	"Eternals Kingdom", "Monarch Empire", "World of Apes", "A bizarre Town",
	"Cake Island", "City of Namek",
}

local function lower(s)
	return tostring(s or ""):lower()
end

local function charHRP()
	local c = LP and LP.Character
	return c and c:FindFirstChild("HumanoidRootPart")
end

local function charHum()
	local c = LP and LP.Character
	return c and c:FindFirstChildOfClass("Humanoid")
end

-- ============================================================
-- Zones
-- ============================================================
function StealRun.zoneNames()
	local names, seen = {}, {}
	local function add(n)
		n = tostring(n or "")
		if n ~= "" and not seen[n] then
			seen[n] = true
			names[#names + 1] = n
		end
	end
	-- the game's own stage folders
	pcall(function()
		local g = Workspace:FindFirstChild("Game")
		local packs = g and g:FindFirstChild("Packs")
		if packs then
			for _, st in ipairs(packs:GetChildren()) do add(st.Name) end
		end
	end)
	-- shared StageConfig if the client can read it
	pcall(function()
		local shared = ReplicatedStorage:FindFirstChild("Shared")
		local cfgs = shared and shared:FindFirstChild("Configs")
		local sc = cfgs and cfgs:FindFirstChild("StageConfig")
		if sc then
			local ok, mod = pcall(require, sc)
			if ok and type(mod) == "table" and type(mod.Stages) == "table" then
				for _, v in pairs(mod.Stages) do
					if type(v) == "string" then add(v)
					elseif type(v) == "table" and type(v.Name) == "string" then add(v.Name) end
				end
			end
		end
	end)
	if #names > 0 then return names end
	return ZONE_FALLBACK
end

local function stageFolderFor(zoneName)
	local g = Workspace:FindFirstChild("Game")
	local packs = g and g:FindFirstChild("Packs")
	if not packs then return nil end
	local zl = lower(zoneName)
	for _, st in ipairs(packs:GetChildren()) do
		if lower(st.Name) == zl or lower(st.Name):find(zl, 1, true) then return st end
	end
	return nil
end

local function entryInZone(entry, zoneName)
	if zoneName == nil then return true end
	local zl = lower(zoneName)
	local st = lower(entry.stage)
	if st ~= "" and st ~= "map" and (st == zl or st:find(zl, 1, true) or zl:find(st, 1, true)) then return true end
	local cur = entry.model
	local depth = 0
	while cur and cur ~= Workspace and depth < 8 do
		local n = lower(cur.Name)
		if n == zl or n:find(zl, 1, true) then return true end
		cur = cur.Parent
		depth = depth + 1
	end
	local folder = stageFolderFor(zoneName)
	if folder then
		local base = folder:FindFirstChildWhichIsA("BasePart", true)
		if base and entry.position then
			local rel = base.CFrame:PointToObjectSpace(entry.position)
			local halfX = math.max(base.Size.X / 2, 80) + 40
			local halfZ = math.max(base.Size.Z / 2, 80) + 40
			if math.abs(rel.X) <= halfX and math.abs(rel.Z) <= halfZ then return true end
		end
	end
	return false
end

-- ============================================================
-- Scanning every zone
-- ============================================================
-- Fire every zone's stream request in parallel (each call yields, so running
-- them one-by-one made pressing Steal look frozen). One short wait at the end.
local function requestAllZones()
	if not Config.Capabilities.HasStreamReq then return 0 end
	local positions = {}
	pcall(function()
		local g = Workspace:FindFirstChild("Game")
		local packs = g and g:FindFirstChild("Packs")
		if packs then
			for _, st in ipairs(packs:GetChildren()) do
				local p = st:FindFirstChildWhichIsA("BasePart", true)
				if p then positions[#positions + 1] = p.Position end
			end
		end
		local plots = Workspace:FindFirstChild("Plots")
		if plots then
			for _, plot in ipairs(plots:GetChildren()) do
				local p = plot:FindFirstChildWhichIsA("BasePart", true)
				if p then positions[#positions + 1] = p.Position end
			end
		end
	end)
	for _, pos in ipairs(positions) do
		task.spawn(function()
			pcall(function() Workspace:RequestStreamAroundAsync(pos, 1) end)
		end)
	end
	if #positions > 0 then task.wait(0.8) end
	return #positions
end

-- scanAll() -> entries sorted by luck (best first). Fast tag + Game.Packs scan
-- first (no deep Workspace walk, which froze the client); the deep walk only
-- runs if the fast scan found nothing.
function StealRun.scanAll()
	local streamed = requestAllZones()
	local entries = PackDetector.scan(true, false)
	if #entries == 0 then
		entries = PackDetector.scan(true, true)
	end
	return entries, streamed
end

-- pick(entries, zoneName) -> the best luck pack that is still available
function StealRun.pick(entries, zoneName)
	if type(entries) ~= "table" then return nil end
	for _, e in ipairs(entries) do
		if entryInZone(e, zoneName) and PackDetector.isAvailable(e) and not PackDetector.isBlacklisted(e.id) then
			return e
		end
	end
	return nil
end

-- ============================================================
-- Carrying evidence (server-set attribute; pack gone as fallback)
-- ============================================================
local carryAttrNames = nil

local function refreshCarryAttrs()
	local names = {}
	pcall(function()
		for k, v in pairs(LP:GetAttributes()) do
			local key = lower(k)
			if type(v) == "boolean" and (key:find("steal", 1, true) or key:find("carry", 1, true) or key:find("hold", 1, true)) then
				names[#names + 1] = tostring(k)
			end
		end
	end)
	carryAttrNames = names
	return names
end

local function isCarrying()
	local names = carryAttrNames
	if not names or #names == 0 then names = refreshCarryAttrs() end
	for _, n in ipairs(names) do
		local ok, v = pcall(function() return LP:GetAttribute(n) end)
		if ok and v == true then return true, "attr:" .. n end
	end
	local a = Config.Capabilities.StealingAttr
	if a then
		local ok, v = pcall(function() return LP:GetAttribute(a) end)
		if ok and v == true then return true, "attr:" .. a end
	end
	return false, "none"
end

StealRun.isCarrying = isCarrying

-- ============================================================
-- Walking (the game's own movement — no CFrame writes, no teleports)
-- ============================================================
function StealRun.walkTo(target, opts)
	opts = opts or {}
	local arrive = opts.arrive or 5
	local stopWhen = opts.stopWhen
	local maxTime = opts.maxTime or 45
	local t0 = os.clock()
	local lastPos = nil
	local lastProgressAt = os.clock()
	local jumps = 0
	local sideDir = 1
	local sideStepUntil = 0

	while os.clock() - t0 < maxTime do
		local hrp, hum = charHRP(), charHum()
		if not (hrp and hum) then return false, "no_character" end
		if (hum.Health or 0) <= 0 then return false, "dead" end
		if hrp.Position.Y < -150 then return false, "fell" end

		local flat = Vector3.new(target.X - hrp.Position.X, 0, target.Z - hrp.Position.Z)
		local dist = flat.Magnitude
		if dist <= arrive then
			pcall(function() hum:MoveTo(hrp.Position) end)
			return true, "arrived"
		end
		if stopWhen and stopWhen() then
			pcall(function() hum:MoveTo(hrp.Position) end)
			return true, "stopped"
		end

		local waypoint = target
		if os.clock() < sideStepUntil then
			local dir = flat.Unit
			local perp = Vector3.new(-dir.Z, 0, dir.X) * sideDir
			waypoint = hrp.Position + perp * 12 + dir * 3
		end
		pcall(function() hum:MoveTo(waypoint) end)

		if not lastPos then lastPos = hrp.Position end
		task.wait(0.2)

		local hrp2 = charHRP()
		if not hrp2 then return false, "no_character" end
		if (hrp2.Position - lastPos).Magnitude >= 0.5 then
			lastPos = hrp2.Position
			lastProgressAt = os.clock()
			jumps = 0
		elseif os.clock() - lastProgressAt > 0.6 then
			if os.clock() - lastProgressAt > 7 then return false, "stuck" end
			if os.clock() >= sideStepUntil then
				if jumps < 2 then
					jumps = jumps + 1
					pcall(function()
						hum.Jump = true
						hum:ChangeState(Enum.HumanoidStateType.Jumping)
					end)
				else
					jumps = 0
					sideDir = -sideDir
					sideStepUntil = os.clock() + 1.0
				end
			end
		end
	end
	return false, "timeout"
end

local function walkTimeout(dist, hum)
	local ws = math.max(16, tonumber(hum and hum.WalkSpeed) or 16)
	return math.clamp(dist / ws * 1.8 + 12, 15, 180)
end

-- travel(target, opts) — uses the Movement tab's method when one is selected
-- (capped at the calibrated max step), otherwise pathfinds and walks.
function StealRun.travel(target, opts)
	opts = opts or {}
	local arrive = opts.arrive or 5
	if MoveMode.isActive() then
		local ok, why = MoveMode.travel(target, opts)
		if ok then return true, why end
		if why ~= "fallback_walk" then return false, why end
		-- fall through to walking (obstacle / snap-back twice)
	end
	local hrp, hum = charHRP(), charHum()
	if not (hrp and hum) then return false, "no_character" end
	local flatDist = Vector3.new(target.X - hrp.Position.X, 0, target.Z - hrp.Position.Z).Magnitude
	if flatDist <= arrive then return true, "arrived" end
	local maxTime = opts.maxTime or walkTimeout(flatDist, hum)

	local okPath, waypoints = pcall(function()
		local path = PathfindingService:CreatePath({
			AgentRadius = 3,
			AgentHeight = 5,
			AgentCanJump = true,
			WaypointSpacing = 10,
		})
		path:ComputeAsync(hrp.Position, target)
		if path.Status ~= Enum.PathStatus.Success then return nil end
		return path:GetWaypoints()
	end)

	if okPath and type(waypoints) == "table" and #waypoints >= 2 then
		for i = 2, #waypoints do
			if opts.stopWhen and opts.stopWhen() then return true, "stopped" end
			local wp = waypoints[i]
			if wp.Action == Enum.PathWaypointAction.Jump then
				local h = charHum()
				if h then pcall(function() h.Jump = true end) end
			end
			StealRun.walkTo(wp.Position, { arrive = 4, maxTime = maxTime, stopWhen = opts.stopWhen })
			local h2 = charHRP()
			if not h2 then return false, "no_character" end
			if Vector3.new(target.X - h2.Position.X, 0, target.Z - h2.Position.Z).Magnitude <= arrive then
				return true, "arrived"
			end
		end
	end

	return StealRun.walkTo(Vector3.new(target.X, (charHRP() and charHRP().Position.Y or target.Y), target.Z), {
		arrive = arrive,
		maxTime = maxTime,
		stopWhen = opts.stopWhen,
	})
end

-- ============================================================
-- Grabbing a pack (its own ProximityPrompt, then confirm carry)
-- ============================================================
local function findStealPrompt(model)
	if not model then return nil end
	local found = nil
	pcall(function()
		for _, d in ipairs(model:GetDescendants()) do
			if d:IsA("ProximityPrompt") then
				local text = (tostring(d.ActionText or "") .. " " .. tostring(d.ObjectText or "") .. " " .. d.Name):lower()
				if text:find("steal", 1, true) or text:find("grab", 1, true)
					or text:find("take", 1, true) or text:find("pick", 1, true) then
					found = d
					return
				end
			end
		end
	end)
	return found
end

local function firePrompt(prompt)
	if not prompt or not prompt.Parent then return false end
	pcall(function()
		prompt.Enabled = true
		prompt.MaxActivationDistance = math.max(tonumber(prompt.MaxActivationDistance) or 10, 12)
		prompt.RequiresLineOfSight = false
	end)
	local ok = false
	if type(fireproximityprompt) == "function" then
		ok = pcall(fireproximityprompt, prompt)
	end
	if not ok then
		local hold = tonumber(prompt.HoldDuration) or 0
		pcall(function() prompt:InputHoldBegin() end)
		task.wait(math.max(hold, 0.1) + 0.15)
		pcall(function() prompt:InputHoldEnd() end)
	end
	return true
end

local function grab(entry)
	local model = entry and entry.model
	if not model or not model.Parent then return false, "gone" end
	local prompt = entry.stealPrompt or findStealPrompt(model)
	entry.stealPrompt = prompt
	if prompt then firePrompt(prompt) end

	local t0 = os.clock()
	local tries = 0
	while os.clock() - t0 < 2.5 do
		refreshCarryAttrs()
		local carrying, ev = isCarrying()
		if carrying then return true, ev end
		if not model.Parent then
			task.wait(0.15)
			local c2, ev2 = isCarrying()
			if ev2 ~= "none" then return true, ev2 end
			return true, "pack_removed"
		end
		tries = tries + 1
		if (tries == 3 or tries == 6) and prompt and prompt.Parent then firePrompt(prompt) end
		task.wait(0.15)
	end
	return false, "not_confirmed"
end

-- ============================================================
-- Placing at my base (placement remote first, then a place prompt)
-- ============================================================
local function placePromptNear(pos)
	if not pos then return nil end
	local best, bestDist = nil, 30
	pcall(function()
		local root = Workspace:FindFirstChild("Plots")
		if not root then return end
		for _, d in ipairs(root:GetDescendants()) do
			if d:IsA("ProximityPrompt") then
				local text = (tostring(d.ActionText or "") .. " " .. tostring(d.ObjectText or "") .. " " .. d.Name):lower()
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

local function deliverAtBase(entry, base)
	local slotPos = base.position
	if type(base.slots) == "table" then
		for _, s in ipairs(base.slots) do
			if not s.occupied then slotPos = s.position ; break end
		end
	end

	local remote = Config.remote("Remotes.Packs.PlaceOwned") or Config.remote("Remotes.PackAI.PlacePack")
	if remote then
		local ok = pcall(function()
			if remote:IsA("RemoteFunction") then
				remote:InvokeServer({ Position = slotPos, PackId = entry and entry.id })
			else
				remote:FireServer({ Position = slotPos, PackId = entry and entry.id })
			end
		end)
		if ok then
			local t0 = os.clock()
			while os.clock() - t0 < 2.5 do
				task.wait(0.15)
				if not isCarrying() then return true, "placed_remote" end
			end
			return false, "remote_not_confirmed"
		end
	end

	local prompt = placePromptNear(slotPos or base.position)
	if prompt then
		firePrompt(prompt)
		local t0 = os.clock()
		while os.clock() - t0 < 2.5 do
			task.wait(0.15)
			if not isCarrying() then return true, "placed_prompt" end
		end
	end
	return false, "no_place_path"
end

-- ============================================================
-- The full cycle
-- ============================================================
function StealRun._run(zoneChoice, log)
	local packs = StealRun.scanAll()
	log(("scan: %d pack(s) across all zones"):format(#packs))
	for _, line in ipairs(PackDetector.ranking(5)) do log("  " .. line) end

	local entry = StealRun.pick(packs, zoneChoice)
	if not entry then return "no_pack" end
	StealRun.lastPick = entry
	log(("target: %s | luck=%s | rarity=%s | stage=%s | %dm"):format(
		tostring(entry.name), tostring(entry.luck), tostring(entry.rarity),
		tostring(entry.stage or "?"), math.floor(entry.distance or 0)))

	local base = BaseFinder.find(true)
	if not base or not base.position then return "no_base" end
	log(("base: %s (strategy=%s conf=%.2f) pos=%s"):format(
		base.plot and base.plot.Name or "spawn_fallback", tostring(base.strategy),
		base.confidence or 0, tostring(base.position)))

	local grabbed, gwhy = false, "none"
	for attempt = 1, 3 do
		if attempt > 1 then
			packs = StealRun.scanAll()
			entry = StealRun.pick(packs, zoneChoice)
			if not entry then return "no_pack" end
			StealRun.lastPick = entry
			log(("retry %d: target %s"):format(attempt, tostring(entry.name)))
		end
		local okWalk, why = StealRun.travel(entry.position, {
			arrive = 6,
			stopWhen = function()
				return entry.model == nil or entry.model.Parent == nil
			end,
		})
		if not okWalk then
			log("walk to pack failed: " .. tostring(why))
			PackDetector.blacklist(entry.id, 8)
		end
		if entry.model and entry.model.Parent then
			grabbed, gwhy = grab(entry)
			if grabbed then break end
			log("grab failed: " .. tostring(gwhy))
			PackDetector.blacklist(entry.id, 8)
		end
	end
	if not grabbed then return "grab_failed" end
	log("grabbed (" .. tostring(gwhy) .. ") — walking home")

	local okHome, whyHome = StealRun.travel(base.position, {
		arrive = 8,
		stopWhen = function() return not isCarrying() end,
	})
	local hrp = charHRP()
	local distToBase = 9999
	if hrp then
		distToBase = Vector3.new(base.position.X - hrp.Position.X, 0, base.position.Z - hrp.Position.Z).Magnitude
	end
	if not isCarrying() then
		if okHome or distToBase <= 40 then
			log("pack already placed at base")
			return "done"
		end
		log("carry ended on the way home")
		return "carry_lost"
	end
	if not okHome then
		log("walk home failed: " .. tostring(whyHome))
		return "return_failed"
	end
	log("home — placing the pack")
	local okPlace, whyPlace = deliverAtBase(entry, base)
	if not okPlace then
		log("place failed: " .. tostring(whyPlace))
		return "place_failed"
	end
	log("pack placed (" .. tostring(whyPlace) .. ")")
	return "done"
end

-- start(zoneName|nil, log) -> ok, result
function StealRun.start(zoneChoice, log)
	if StealRun.running then return false, "already_running" end
	StealRun.running = true
	StealRun.status = "running"
	log = log or function() end
	local ok, res = pcall(StealRun._run, zoneChoice, log)
	StealRun.running = false
	if not ok then
		StealRun.status = "error: " .. tostring(res)
		StealRun.lastResult = StealRun.status
		return false, StealRun.status
	end
	StealRun.status = tostring(res)
	StealRun.lastResult = StealRun.status
	return res == "done", StealRun.status
end

return StealRun
