--!strict
-- PackAI/CarryingController.lua — carrying-state truth management
-- The engine only believes the player is carrying when server-authoritative
-- evidence exists: a server-set attribute, a carrying-state remote answer, or
-- an FX/confirmation event. Visual tools or assumed states are never treated
-- as authoritative. Detects unexpected loss of carry state mid-journey.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(script.Parent:WaitForChild("Config"))
local Observation = require(script.Parent:WaitForChild("ObservationEngine"))
local LearningMemory = require(script.Parent:WaitForChild("LearningMemory"))

local LP = Players.LocalPlayer
local Carry = {}

Carry.isCarrying = false
Carry.sinceTime = nil
Carry.packRef = nil            -- last pack we believe we hold (for diagnostics)
Carry.lostUnexpectedly = false -- set when carry state vanished mid-return

-- Event listeners (cleaned up by Carry.shutdown)
local connections: {RBXScriptConnection} = {}

local function onAttribute(attr: string, value: any)
	if Config.Capabilities.StealingAttr == nil then
		-- first time we see a carrying-like attribute, adopt it
		for _, candidate in ipairs({ "Stealing", "Carrying", "CarryingPack", "HoldingPack" }) do
			if attr == candidate then
				Config.Capabilities.StealingAttr = attr
				break
			end
		end
	end
	if Config.Capabilities.StealingAttr == attr then
		Carry.setState(value == true, "attribute")
	end
end

local function connectEvents()
	if LP then
		connections[#connections + 1] = LP:GetAttributeChangedSignal("Stealing"):Connect(function()
			onAttribute("Stealing", LP:GetAttribute("Stealing"))
		end)
		for _, name in ipairs({ "Carrying", "CarryingPack", "HoldingPack" }) do
			connections[#connections + 1] = LP:GetAttributeChangedSignal(name):Connect(function()
				onAttribute(name, LP:GetAttribute(name))
			end)
		end
	end
	-- FX confirmation events: a PackGrab event is strong evidence of carry start
	local grab = Config.remote("Remotes.FX.PackGrab")
	if grab and grab:IsA("RemoteEvent") then
		connections[#connections + 1] = grab.OnClientEvent:Connect(function()
			if not Carry.isCarrying then
				Carry.setState(true, "fx_event")
			end
		end)
	end
	local delivered = Config.remote("Remotes.Christmas.Delivered")
	if delivered and delivered:IsA("RemoteEvent") then
		connections[#connections + 1] = delivered.OnClientEvent:Connect(function()
			-- delivery event implies carry ended successfully
			Carry.setState(false, "delivered_event")
		end)
	end
end

function Carry.setState(value: boolean, source: string)
	local previous = Carry.isCarrying
	if value == previous then return end
	Carry.isCarrying = value
	if value then
		Carry.sinceTime = os.clock()
		Carry.lostUnexpectedly = false
		LearningMemory.push("carry", ("started via %s"):format(source))
	else
		local duration = Carry.sinceTime and os.clock() - Carry.sinceTime or 0
		Carry.sinceTime = nil
		-- if we were in a return phase and carry ended without our consent,
		-- flag it: AIController inspects this to decide recovery vs completion.
		if previous and source ~= "delivered_event" and source ~= "manual_drop" then
			Carry.lostUnexpectedly = true
			LearningMemory.push("carry", ("lost unexpectedly after %.1fs via %s"):format(duration, source))
		end
	end
	Observation.invalidate() -- fresh snapshot for next decision
end

function Carry.confirm(): boolean
	-- Re-verify right now (not from cache): attribute, then remote query
	local attr = Config.Capabilities.StealingAttr
	if attr then
		local v = LP and LP:GetAttribute(attr)
		if v == true then Carry.isCarrying = true ; return true end
		if v == false then Carry.isCarrying = false ; return false end
	end
	local stateRemote = nil
	for path, remote in pairs(Config.Capabilities.Remotes) do
		if path:lower():find("carrystate", 1, true) then stateRemote = remote break end
	end
	if stateRemote and stateRemote:IsA("RemoteFunction") then
		local ok, state = pcall(function() return stateRemote:InvokeServer() end)
		if ok and type(state) == "boolean" then
			Carry.isCarrying = state
			return state
		end
	end
	return Carry.isCarrying -- last known evidence; never invented
end

function Carry.reset()
	Carry.isCarrying = false
	Carry.sinceTime = nil
	Carry.packRef = nil
	Carry.lostUnexpectedly = false
end

function Carry.shutdown()
	for _, c in ipairs(connections) do pcall(function() c:Disconnect() end) end
	table.clear(connections)
end

connectEvents()
return Carry
