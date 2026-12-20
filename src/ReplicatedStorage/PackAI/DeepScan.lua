-- PackAI/DeepScan.lua — "scan for anything new that hasn't been added yet"
-- Walks the whole replicable map, streams around every stage and plot, then
-- inventories everything the engine COULD interact with and compares it with
-- what the engine already handles:
--
--   * pack-like instances (PackId/PackUID/PackName attributes, SpawnedPack /
--     PlacedPack / Pack tags, steal/grab/take prompts)
--   * interactables (ProximityPrompt, ClickDetector, TouchTransmitter)
--   * slots and pads, safe-zone-looking parts
--   * every remote under ReplicatedStorage, split into "used by the engine",
--     "recognised by keyword but not used", and "completely unknown"
--   * CollectionService tags actually present in the world
--
-- A signature = className|tags|attribute-names|prompt-text. Anything whose
-- signature is not in the seen registry is reported as NEW, which is exactly
-- what a game update produces. commit() marks the report as known.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Config = require(script.Parent:WaitForChild("Config"))
local PackDetector = require(script.Parent:WaitForChild("PackDetector"))

local LP = Players.LocalPlayer
local DeepScan = {}

DeepScan.seen = {}          -- signature -> true
DeepScan.lastReport = nil
DeepScan.savedAt = nil

local INTEREST_KEYWORDS = {
	"steal", "grab", "carry", "pack", "place", "slot", "safe", "zone",
	"return", "teleport", "home", "plot", "base", "claim", "deliver",
}

local function lower(s)
	return tostring(s or ""):lower()
end

-- Which remotes does the engine already use?
local function usedRemotePaths()
	local used = {}
	for path in pairs(Config.Capabilities.Remotes or {}) do used[path] = true end
	return used
end

local function collectTags()
	local tags = {}
	local count = 0
	local function note(inst)
		local ok, list = pcall(function() return CollectionService:GetTags(inst) end)
		if ok and type(list) == "table" then
			for _, t in ipairs(list) do
				if not tags[t] then tags[t] = 0 end
				tags[t] += 1
			end
		end
	end
	for _, d in ipairs(Workspace:GetDescendants()) do
		count += 1
		if count > Config.TUNABLES.DeepScanLimit then break end
		note(d)
	end
	return tags
end

local function attrNames(inst)
	local names = {}
	local ok = pcall(function()
		for k in pairs(inst:GetAttributes()) do names[#names + 1] = tostring(k) end
	end)
	table.sort(names)
	return names
end

local function signatureOf(inst, promptText, tags)
	return table.concat({
		inst.ClassName,
		table.concat(tags, ","),
		table.concat(attrNames(inst), ","),
		lower(promptText),
	}, "|")
end

local function promptInfo(inst)
	local text, obj = "", ""
	pcall(function()
		text = tostring(inst.ActionText or "")
		obj = tostring(inst.ObjectText or "")
	end)
	return (text .. " " .. obj .. " " .. inst.Name)
end

local function looksPacky(inst, tagList)
	if inst:GetAttribute("PackId") ~= nil or inst:GetAttribute("PackUID") ~= nil
		or inst:GetAttribute("PackName") ~= nil then return true end
	for _, t in ipairs(tagList) do
		local lt = lower(t)
		if lt:find("pack", 1, true) then return true end
	end
	return false
end

local function streamAround(position, radius)
	if not Config.Capabilities.HasStreamReq or not position then return end
	pcall(function() Workspace:RequestStreamAroundAsync(position, radius or 1) end)
end

-- Ask the server to stream every stage and every plot, so a scan sees the map
-- instead of only the loaded bubble.
function DeepScan.streamAll()
	local requested = 0
	local packsRoot = Workspace:FindFirstChild("Game")
	packsRoot = packsRoot and packsRoot:FindFirstChild("Packs")
	if packsRoot then
		for _, stage in ipairs(packsRoot:GetChildren()) do
			local part = stage:FindFirstChildWhichIsA("BasePart", true)
			if part then streamAround(part.Position, 1) ; requested += 1 end
		end
	end
	local plots = Workspace:FindFirstChild("Plots")
	if plots then
		for _, plot in ipairs(plots:GetChildren()) do
			local part = plot:FindFirstChildWhichIsA("BasePart", true)
			if part then streamAround(part.Position, 1) ; requested += 1 end
		end
	end
	local r = LP and LP.Character and LP.Character:FindFirstChild("HumanoidRootPart")
	if r then streamAround(r.Position, 2) ; requested += 1 end
	if requested > 0 and Config.TUNABLES.DeepScanStreamWait > 0 then
		task.wait(Config.TUNABLES.DeepScanStreamWait)
	end
	return requested
end

-- Full scan. Returns a report table; nothing here mutates game state.
function DeepScan.run(opts)
	opts = opts or {}
	local t0 = os.clock()
	local report = {
		at = os.date("%H:%M:%S"),
		streamed = DeepScan.streamAll(),
		packs = {},
		interactables = {},
		slots = {},
		safeZones = {},
		plots = {},
		remotes = { used = {}, recognised = {}, unknown = {} },
		tags = {},
		newSignatures = {},
		counts = {},
	}

	-- 1) packs the detector already understands
	report.packs = PackDetector.scan(true)
	report.counts.packs = #report.packs

	-- 2) walk the world
	local seen = 0
	local tagCounts = {}
	for _, d in ipairs(Workspace:GetDescendants()) do
		seen += 1
		if seen > Config.TUNABLES.DeepScanLimit then break end
		local okTags, tagList = pcall(function() return CollectionService:GetTags(d) end)
		if not okTags then tagList = {} end
		for _, t in ipairs(tagList) do tagCounts[t] = (tagCounts[t] or 0) + 1 end

		if d:IsA("ProximityPrompt") then
			local info = promptInfo(d)
			local sig = signatureOf(d, info, tagList)
			report.interactables[#report.interactables + 1] = {
				kind = "ProximityPrompt",
				path = d:GetFullName(),
				text = info,
				hold = d.HoldDuration,
				enabled = d.Enabled,
				signature = sig,
			}
		elseif d:IsA("ClickDetector") or d:IsA("TouchTransmitter") then
			report.interactables[#report.interactables + 1] = {
				kind = d.ClassName,
				path = d:GetFullName(),
				text = d.Name,
				signature = signatureOf(d, d.Name, tagList),
			}
		end

		if looksPacky(d, tagList) then
			local sig = signatureOf(d, "", tagList)
			if not DeepScan.seen[sig] then
				report.newSignatures[#report.newSignatures + 1] = {
					what = "pack-like", path = d:GetFullName(), signature = sig,
				}
			end
		end

		if d:IsA("BasePart") then
			local n = lower(d.Name)
			local isSlot = d:GetAttribute("SlotIndex") ~= nil or d:GetAttribute("PlacementSlot") ~= nil
				or n:find("slot", 1, true) or n:find("pad", 1, true)
			if isSlot then
				report.slots[#report.slots + 1] = { path = d:GetFullName(), position = d.Position }
			end
			if n:find("safe", 1, true) and (n:find("zone", 1, true) or n:find("area", 1, true)) then
				report.safeZones[#report.safeZones + 1] = { path = d:GetFullName(), position = d.Position }
			end
		end
	end
	report.counts.instances = seen
	report.counts.interactables = #report.interactables
	report.counts.slots = #report.slots
	report.counts.investigated = seen

	-- 3) plots
	local plots = Workspace:FindFirstChild("Plots")
	if plots then
		for _, plot in ipairs(plots:GetChildren()) do
			local p = plot:FindFirstChildWhichIsA("BasePart", true)
			report.plots[#report.plots + 1] = {
				name = plot.Name,
				position = p and p.Position or nil,
				children = #plot:GetChildren(),
			}
		end
	end
	report.counts.plots = #report.plots

	-- 4) remotes
	local used = usedRemotePaths()
	local function walkRemote(inst, path)
		if inst:IsA("RemoteEvent") or inst:IsA("RemoteFunction")
			or inst:IsA("UnreliableRemoteEvent") then
			local lpath = lower(path)
			if used[path] then
				report.remotes.used[#report.remotes.used + 1] = path
			else
				local interesting = false
				for _, kw in ipairs(INTEREST_KEYWORDS) do
					if lpath:find(kw, 1, true) then interesting = true ; break end
				end
				if interesting then
					report.remotes.recognised[#report.remotes.recognised + 1] = path
				else
					report.remotes.unknown[#report.remotes.unknown + 1] = path
				end
			end
		end
	end
	for _, d in ipairs(ReplicatedStorage:GetDescendants()) do
		walkRemote(d, d:GetFullName():gsub("^ReplicatedStorage%.", ""))
	end
	table.sort(report.remotes.recognised)
	table.sort(report.remotes.unknown)

	-- 5) tags present
	local tagList = {}
	for tag, count in pairs(tagCounts) do tagList[#tagList + 1] = { tag = tag, count = count } end
	table.sort(tagList, function(a, b) return a.count > b.count end)
	report.tags = tagList

	report.elapsed = os.clock() - t0
	DeepScan.lastReport = report
	return report
end

-- Mark everything currently visible as known (call after reviewing a report).
function DeepScan.commit(report)
	report = report or DeepScan.lastReport
	if not report then return 0 end
	local n = 0
	for _, item in ipairs(report.newSignatures or {}) do
		if item.signature and not DeepScan.seen[item.signature] then
			DeepScan.seen[item.signature] = true
			n += 1
		end
	end
	for _, pack in ipairs(report.packs or {}) do
		local key = "pack|" .. tostring(pack.packType) .. "|" .. tostring(pack.rarity)
		if not DeepScan.seen[key] then DeepScan.seen[key] = true ; n += 1 end
	end
	return n
end

function DeepScan.reset()
	DeepScan.seen = {}
	DeepScan.lastReport = nil
end

-- Human-readable summary, used by the hub console output.
function DeepScan.summarize(report)
	report = report or DeepScan.lastReport
	if not report then return "no scan yet — run Deep Scan" end
	local lines = {
		("DeepScan %s in %.2fs (streamed %d zones)"):format(report.at, report.elapsed or 0, report.streamed or 0),
		("packs=%d interactables=%d slots=%d plots=%d instances=%d"):format(
			report.counts.packs or 0, report.counts.interactables or 0,
			report.counts.slots or 0, report.counts.plots or 0, report.counts.instances or 0),
		("new signatures not handled yet: %d"):format(#(report.newSignatures or {})),
	}
	for i = 1, math.min(#(report.newSignatures or {}), 10) do
		local item = report.newSignatures[i]
		lines[#lines + 1] = ("  NEW %s -> %s"):format(item.what, item.path)
	end
	lines[#lines + 1] = ("unused remotes that look relevant: %d"):format(#(report.remotes.recognised or {}))
	for i = 1, math.min(#(report.remotes.recognised or {}), 12) do
		lines[#lines + 1] = "  remote " .. report.remotes.recognised[i]
	end
	lines[#lines + 1] = ("other remotes: %d"):format(#(report.remotes.unknown or {}))
	return table.concat(lines, "\n")
end

return DeepScan
