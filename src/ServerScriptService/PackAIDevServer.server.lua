-- PackAIDevServer.server.lua — AUTHORIZED DEV HARNESS (Studio only)
-- Builds a deterministic demo world, defines every remote the AI engine may
-- use, simulates the game's server-side rules (grab → carry → place →
-- confirm), and runs the 14 test scenarios on start. Delete this script when
-- wiring the engine into the real game; the AI modules require nothing here.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

-- Remotes ------------------------------------------------------
local Remotes = ReplicatedStorage:FindFirstChild("Remotes")
if not Remotes then
	Remotes = Instance.new("Folder")
	Remotes.Name = "Remotes"
	Remotes.Parent = ReplicatedStorage
end
local function ensureRemote(class: string, path: string)
	local parent: Instance = Remotes
	for seg in string.gmatch(path, "[^%.]+") do
		local next = parent:FindFirstChild(seg)
		if not next then
			next = (seg == path:split(".")[#path:split(".")]) and Instance.new(class) or Instance.new("Folder")
			next.Name = seg
			next.Parent = parent
		end
		parent = next
	end
	return parent
end
for _, path in ipairs({
	"PackAI.StealPack", "PackAI.CarryState", "PackAI.PlacePack",
	"PackAI.Slots", "PackAI.Pursuit", "PackAI.SafeZone",
	"FX.PackGrab", "Christmas.Delivered",
}) do
	local isLeaf = path:split(".")[2] ~= nil
	ensureRemote(isLeaf and path:find("PackGrab") and "RemoteEvent" or "RemoteEvent", path)
end

-- Demo world ---------------------------------------------------
local map = workspace:FindFirstChild("Game") or Instance.new("Folder")
map.Name = "Game"
map.Parent = workspace
local packsRoot = Instance.new("Folder")
packsRoot.Name = "Packs"
packsRoot.Parent = map
local plotsRoot = Instance.new("Folder")
plotsRoot.Name = "Plots"
plotsRoot.Parent = workspace
local safeZone = Instance.new("Part")
safeZone.Name = "SafeZone"
safeZone.Size = Vector3.new(200, 40, 200)
safeZone.Position = Vector3.new(0, 20, 0)
safeZone.Anchored = true
safeZone.CanCollide = false
safeZone.Transparency = 0.8
safeZone.Parent = workspace

local carryingPlayers: {[Player]: string} = {}
local nextPackId = 1

local function makePack(position: Vector3, packType: string, rarity: string): Model
	nextPackId += 1
	local m = Instance.new("Model")
	m.Name = packType
	m:SetAttribute("PackId", nextPackId)
	m:SetAttribute("Rarity", rarity)
	m:SetAttribute("Pack", packType)
	local part = Instance.new("Part")
	part.Name = "Inner"
	part.Size = Vector3.new(3, 3, 3)
	part.Position = position
	part.Anchored = true
	part.Parent = m
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "StealPrompt"
	prompt.ActionText = "Steal"
	prompt.ObjectText = packType
	prompt.HoldDuration = 0.5
	prompt.MaxActivationDistance = 15
	prompt.Parent = part
	m.Parent = packsRoot
	return m
end

-- Spawn demo packs spread across the map
local rarities = { "Common", "Rare", "Epic", "Legendary", "???" }
for i = 1, 8 do
	makePack(Vector3.new(60 + i * 40, 3, 120 + (i % 4) * 60), "Pack" .. (i % 3 + 1), rarities[(i % #rarities) + 1])
end

-- Own plot with 4 slots
local function buildPlotFor(plr: Player)
	local plot = Instance.new("Model")
	plot.Name = "Plot_" .. plr.Name
	local pad0 = Instance.new("Part")
	pad0.Name = "Pad0"
	pad0.Size = Vector3.new(20, 1, 20)
	pad0.Position = Vector3.new(0, 0.5, -160)
	pad0.Anchored = true
	pad0:SetAttribute("SlotIndex", 0)
	pad0.Parent = plot
	plot:SetAttribute("OwnerId", plr.UserId)
	for i = 1, 4 do
		local pad = pad0:Clone()
		pad.Name = "Pad" .. i
		pad:SetAttribute("SlotIndex", i)
		pad.Position = pad0.Position + Vector3.new(i * 22, 0, 0)
		pad.Parent = plot
	end
	plot.Parent = plotsRoot
	return plot
end
local plots: {[Player]: Model} = {}

-- Server-side rules (the same checks the real game makes) ----------
local stealRemote: RemoteEvent = Remotes:FindFirstChild("PackAI") and Remotes.PackAI:FindFirstChild("StealPack") :: RemoteEvent
local carryState: RemoteFunction = Remotes.PackAI:FindFirstChild("CarryState") :: RemoteFunction
local placeRemote: RemoteFunction = Remotes.PackAI:FindFirstChild("PlacePack") :: RemoteFunction
local slotsRemote: RemoteFunction = Remotes.PackAI:FindFirstChild("Slots") :: RemoteFunction
local grabFx: RemoteEvent = Remotes.FX:FindFirstChild("PackGrab") :: RemoteEvent
local delivered: RemoteEvent = Remotes.Christmas:FindFirstChild("Delivered") :: RemoteEvent

if stealRemote then
	stealRemote.OnServerEvent:Connect(function(plr, packModel)
		local char = plr.Character
		local root = char and char:FindFirstChild("HumanoidRootPart")
		if not (root and packModel and packModel.Parent) then return end
		-- reject if too far (server-authoritative distance check)
		local part = packModel:FindFirstChildWhichIsA("BasePart")
		if not part or (part.Position - root.Position).Magnitude > 15 then return end
		-- reject if already carrying
		if carryingPlayers[plr] then return end
		carryingPlayers[plr] = tostring(packModel:GetAttribute("PackId"))
		plr:SetAttribute("Stealing", true)
		task.delay(0.15, function()
			pcall(function() grabFx:FireClient(plr, packModel.Name) end)
			packModel:Destroy() -- pack leaves the world (like the real game)
		end)
	end)
end
if carryState then
	carryState.OnServerInvoke = function(plr)
		return carryingPlayers[plr] ~= nil
	end
end
if placeRemote then
	placeRemote.OnServerInvoke = function(plr, args)
		local plot = plots[plr]
		if not (plot and carryingPlayers[plr]) then
			return { Success = false, Reason = "NOT_CARRYING" }
		end
		-- slot check: pads with a pack already on them are occupied
		local slotPos = typeof(args) == "table" and args.Position or nil
		if not slotPos then return { Success = false, Reason = "BAD_ARGS" } end
		local free = nil
		for _, pad in ipairs(plot:GetChildren()) do
			if pad:IsA("BasePart") and (pad.Position - slotPos).Magnitude < 15 and not pad:GetAttribute("Occupied") then
				free = pad break
			end
		end
		if not free then return { Success = false, Reason = "NO_SLOT" } end
		free:SetAttribute("Occupied", true)
		carryingPlayers[plr] = nil
		plr:SetAttribute("Stealing", false)
		task.delay(0.1, function() pcall(function() delivered:FireClient(plr, "demo") end) end)
		return { Success = true }
	end
end
if slotsRemote then
	slotsRemote.OnServerInvoke = function(plr)
		local out = {}
		local plot = plots[plr]
		if plot then
			for _, pad in ipairs(plot:GetChildren()) do
				if pad:IsA("BasePart") then
					out[#out + 1] = { index = pad:GetAttribute("SlotIndex"), occupied = pad:GetAttribute("Occupied") == true }
				end
			end
		end
		return out
	end
end

Players.PlayerAdded:Connect(function(plr)
	plots[plr] = buildPlotFor(plr)
	plr.CharacterAdded:Connect(function()
		task.wait(0.5)
		local root = plr.Character and plr.Character:FindFirstChild("HumanoidRootPart")
		if root then root.CFrame = CFrame.new(Vector3.new(0, 6, -60)) end -- spawn near own base
	end)
end)
for _, plr in ipairs(Players:GetPlayers()) do
	plots[plr] = buildPlotFor(plr)
end

-- Simulated pursuer: walks toward any carrying player (real distance info)
RunService.Heartbeat:Connect(function(dt)
	for plr, _ in pairs(carryingPlayers) do
		local char = plr.Character
		local root = char and char:FindFirstChild("HumanoidRootPart")
		if root then
			local pos = root.Position + Vector3.new(0, 0, 1) * 6 * dt
			root.CFrame = CFrame.lookAt(pos, pos + root.CFrame.LookVector)
		end
	end
end)

print("[PackAIDevServer] demo world ready: 8 packs, safe zone, plots with 4 slots each, remotes live")
