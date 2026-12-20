--!nonstrict
-- PackAI/DeliveryController.lua — find a slot, place, verify
-- Slot detection is validated (attributes, names, occupancy) and placement is
-- attempted through every path the game actually exposes, then confirmed with
-- server-backed evidence: carrying clears, or a placed pack appears on the pad.
-- A nil response is never treated as success.

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")

local Config = require(script.Parent:WaitForChild("Config"))
local Carry = require(script.Parent:WaitForChild("CarryingController"))
local LearningMemory = require(script.Parent:WaitForChild("LearningMemory"))
local Mover = require(script.Parent:WaitForChild("Mover"))
local BaseFinder = require(script.Parent:WaitForChild("BaseFinder"))

local LP = Players.LocalPlayer
local Deliver = {}

Deliver.lastAttempt = 0
Deliver.deliveriesCompleted = 0
Deliver.lastResult = nil

local function root()
	local c = LP and LP.Character
	return c and c:FindFirstChild("HumanoidRootPart")
end

local function carrying()
	local ok, res = pcall(function() return Carry.confirm() end)
	return ok and res == true
end

-- ============================================================
-- Slots
-- ============================================================
local function slotLooksFree(part)
	local occupied = false
	pcall(function()
		for _, child in ipairs(part:GetChildren()) do
			if child:IsA("Model") and child:GetAttribute("PackId") ~= nil then occupied = true ; return end
			if child:IsA("BasePart") and child:GetAttribute("PackId") ~= nil then occupied = true ; return end
		end
		if part:GetAttribute("Occupied") == true or part:GetAttribute("Taken") == true then occupied = true end
		if Config.Capabilities.HasTags then
			local CS = game:GetService("CollectionService")
			if CS:HasTag(part, "OccupiedSlot") then occupied = true end
		end
	end)
	return not occupied
end

function Deliver.findSlots(basePlot)
	local slots = {}
	if not basePlot or not basePlot.Parent then return slots end
	pcall(function()
		for _, d in ipairs(basePlot:GetDescendants()) do
			if d:IsA("BasePart") and d.Parent then
				local n = tostring(d.Name):lower()
				local isPad = d:GetAttribute("SlotIndex") ~= nil
					or d:GetAttribute("PlacementSlot") ~= nil
					or n:find("slot", 1, true) ~= nil
					or n:find("pad", 1, true) ~= nil
					or n:find("plinth", 1, true) ~= nil
					or n:find("spot", 1, true) ~= nil
				if isPad then
					slots[#slots + 1] = {
						part = d,
						position = d.Position,
						index = d:GetAttribute("SlotIndex"),
						occupied = not slotLooksFree(d),
					}
				end
			end
		end
	end)
	table.sort(slots, function(a, b)
		if a.occupied ~= b.occupied then return not a.occupied end
		local ai, bi = tonumber(a.index) or 999, tonumber(b.index) or 999
		return ai < bi
	end)
	return slots
end

function Deliver.findAvailableSlot(basePlot)
	for _, slot in ipairs(Deliver.findSlots(basePlot)) do
		if not slot.occupied then return slot end
	end
	return nil
end

-- ============================================================
-- Delivery
-- ============================================================
local function placedOnSlot(slot, beforeCount)
	if not slot or not slot.part or not slot.part.Parent then return false end
	for _, child in ipairs(slot.part:GetChildren()) do
		if child:GetAttribute("PackId") ~= nil then return true end
	end
	return false
end

-- deliver(entry, basePlot) -> ok, note
function Deliver.deliver(entry, basePlot)
	local t0 = os.clock()
	if not carrying() then
		Deliver.lastResult = "not_carrying"
		return false, "not_carrying"
	end

	-- Resolve the base ourselves if the caller had no plot.
	if not basePlot or not basePlot.Parent then
		local found = BaseFinder.find(true)
		basePlot = found.plot
	end
	if not basePlot or not basePlot.Parent then
		Deliver.lastResult = "no_base"
		return false, "no_base"
	end

	local slot = Deliver.findAvailableSlot(basePlot)
	local slotPos = slot and slot.position or (basePlot:GetPivot() and basePlot:GetPivot().Position)
	if not slotPos then
		Deliver.lastResult = "no_slot_position"
		return false, "no_slot_position"
	end

	-- stand on the pad before placing (the server checks distance)
	Mover.travel(slotPos, { arriveRadius = 6, maxTime = 10, label = "pad" })

	if os.clock() - Deliver.lastAttempt < Config.TUNABLES.DeliveryThrottle then
		task.wait(Config.TUNABLES.DeliveryThrottle - (os.clock() - Deliver.lastAttempt))
	end

	local packId = entry and entry.id or nil
	local accepted = nil
	local invoked = false

	local placeRemote = Config.remote("Remotes.Packs.PlaceOwned") or Config.remote("Remotes.PackAI.PlacePack")
	if placeRemote then
		invoked = pcall(function()
			local payloads = {
				{ Position = slotPos, PackId = packId, SlotIndex = slot and slot.index or nil },
				{ Position = slotPos, PackId = packId },
				{ slotPos, packId },
			}
			for _, payload in ipairs(payloads) do
				if placeRemote:IsA("RemoteFunction") then
					local ok, res = pcall(function() return placeRemote:InvokeServer(payload) end)
					if ok then accepted = res ; if res ~= nil then break end end
				elseif placeRemote:IsA("RemoteEvent") then
					pcall(function() placeRemote:FireServer(payload) end)
					accepted = true
					break
				end
			end
		end)
	end

	-- fallback: the carry action's "place" mode
	if not invoked or (accepted == nil and carrying()) then
		local carryRemote = Config.remote("Remotes.Packs.CarryAction")
		if carryRemote and carryRemote:IsA("RemoteEvent") then
			pcall(function()
				carryRemote:FireServer("place", true)
				carryRemote:FireServer("place")
				carryRemote:FireServer()
			end)
			invoked = true
		end
	end

	Deliver.lastAttempt = os.clock()

	local rejected = false
	if type(accepted) == "table" then
		if accepted.Success == false or accepted.success == false or accepted.Ok == false then rejected = true end
		local reason = tostring(accepted.Reason or accepted.reason or accepted.Error or accepted.error or ""):upper()
		if reason:find("NOSLOT", 1, true) or reason:find("FULL", 1, true)
			or reason:find("BUSY", 1, true) or reason:find("DENIED", 1, true) then rejected = true end
	end
	if type(accepted) == "string" then
		local up = accepted:upper()
		if up:find("FAIL", 1, true) or up:find("DENIED", 1, true) then rejected = true end
	end

	-- confirm: carry clears, or a pack appears on the pad
	local deadline = os.clock() + Config.TUNABLES.DeliveryVerifyTime
	local cleared, appeared = false, false
	repeat
		if not carrying() then cleared = true end
		if placedOnSlot(slot) then appeared = true end
		if cleared or appeared then break end
		task.wait()
	until os.clock() > deadline

	Deliver.lastResult = ("cleared=%s appeared=%s rejected=%s slot=%s"):format(
		tostring(cleared), tostring(appeared), tostring(rejected), slot and "yes" or "fallback")

	if rejected and not cleared and not appeared then
		LearningMemory.recordDelivery(false, os.clock() - t0)
		return false, "server_rejected"
	end
	if not cleared and not appeared then
		LearningMemory.recordDelivery(false, os.clock() - t0)
		return false, "carry_not_cleared"
	end

	Deliver.deliveriesCompleted += 1
	LearningMemory.recordDelivery(true, os.clock() - t0)
	return true, (appeared and "placed_confirmed" or "carry_cleared")
end

-- Drop so the pack is not lost when no slot is free (reported honestly).
function Deliver.dropAtBase(basePlot)
	local carryRemote = Config.remote("Remotes.Packs.CarryAction")
	if carryRemote and carryRemote:IsA("RemoteEvent") then
		local ok = pcall(function()
			carryRemote:FireServer("drop", true)
			carryRemote:FireServer("drop")
		end)
		if ok then return true, "dropped" end
	end
	return false, "no_drop_path"
end

return Deliver
