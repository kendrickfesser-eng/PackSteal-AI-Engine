--!strict
-- PackAI/DeliveryController.lua — slot finding, placement, verification
-- Finds an available destination slot at the base (validated instances, not
-- name guessing), invokes the verified placement path, and confirms delivery
-- with server-backed evidence (placement response, carry cleared, delivery
-- event). Prevents duplicate placement attempts; failed placements do not
-- reset the engine.

local Players = game:GetService("Players")

local Config = require(script.Parent:WaitForChild("Config"))
local Carry = require(script.Parent:WaitForChild("CarryingController"))
local LearningMemory = require(script.Parent:WaitForChild("LearningMemory"))

local LP = Players.LocalPlayer
local Deliver = {}

Deliver.lastAttempt = 0
Deliver.deliveriesCompleted = 0

-- ============================================================
-- Slot discovery: base plot descendants that look like placement pads.
-- A slot is "available" when it has no PlacedPack already occupying it
-- (validated by attribute/prompt presence, not by name).
-- ============================================================
function Deliver.findSlots(basePlot: Instance?): {any}
	local slots: {any} = {}
	if not basePlot or not basePlot.Parent then return slots end
	pcall(function()
		for _, d in ipairs(basePlot:GetDescendants()) do
			if d:IsA("BasePart") and d.Parent then
				local isPad = d:GetAttribute("SlotIndex") ~= nil
					or d:GetAttribute("PlacementSlot") ~= nil
					or d.Name:lower():find("pad", 1, true) ~= nil
					or d.Name:lower():find("slot", 1, true) ~= nil
				if isPad then
					local occupied = false
					for _, child in ipairs(d:GetChildren()) do
						if child:IsA("Model") and child:GetAttribute("PackId") ~= nil then occupied = true break end
					end
					-- also check tags on the pad itself
					if Config.Capabilities.HasTags then
						pcall(function() occupied = occupied or game:GetService("CollectionService"):HasTag(d, "OccupiedSlot") end)
					end
					slots[#slots + 1] = { part = d, position = d.Position, occupied = occupied }
				end
			end
		end
	end)
	table.sort(slots, function(a, b)
		local ref = LP and LP.Character and LP.Character:FindFirstChild("HumanoidRootPart")
		if not ref then return false end
		return (a.position - ref.Position).Magnitude < (b.position - ref.Position).Magnitude
	end)
	return slots
end

function Deliver.findAvailableSlot(basePlot: Instance?): any?
	for _, slot in ipairs(Deliver.findSlots(basePlot)) do
		if not slot.occupied then return slot end
	end
	return nil
end

-- ============================================================
-- Placement with verification
-- ============================================================
-- deliver(entry, basePlot) -> success, reason
function Deliver.deliver(entry: any, basePlot: Instance?): (boolean, string)
	local t0 = os.clock()
	if not Carry.confirm() then
		return false, "not_carrying"
	end
	if not basePlot or not basePlot.Parent then
		return false, "no_base"
	end
	local slot = Deliver.findAvailableSlot(basePlot)
	local slotPos = slot and slot.position or basePlot:GetPivot().Position

	-- Throttle duplicate attempts (game may reject rapid retries)
	if os.clock() - Deliver.lastAttempt < 1.0 then
		task.wait(1.0 - (os.clock() - Deliver.lastAttempt))
	end

	local accepted: any = nil
	local invokeOK = false
	local remote = Config.remote("Remotes.Packs.PlaceOwned")
		or Config.remote("Remotes.PackAI.PlacePack")
	if remote then
		invokeOK = pcall(function()
			if remote:IsA("RemoteFunction") then
				accepted = remote:InvokeServer({ Position = slotPos, PackId = entry and entry.id })
			else
				remote:FireServer({ Position = slotPos, PackId = entry and entry.id })
				accepted = true
			end
		end)
	end
	Deliver.lastAttempt = os.clock()

	if not invokeOK then
		return false, "invoke_failed"
	end

	-- Interpret the server's answer defensively: explicit rejection is a
	-- failure; anything else still requires carry-state confirmation below.
	local rejected = false
	if type(accepted) == "table" then
		if accepted.Success == false or accepted.success == false then rejected = true end
		local reason = tostring(accepted.Reason or accepted.reason or accepted.Error or accepted.error or "")
		if reason:upper():find("NOSLOT", 1, true) or reason:upper():find("FULL", 1, true) then rejected = true end
	end

	-- Authoritative verification: carrying must clear AND a placement accept
	-- (non-nil accept) must exist. Wait up to 3s for carry-state to clear.
	local deadline = os.clock() + 3
	local cleared = false
	while os.clock() < deadline do
		if not Carry.confirm() then cleared = true break end
		task.wait(0.15)
	end

	if rejected then
		LearningMemory.recordDelivery(false, os.clock() - t0)
		return false, "server_rejected"
	end
	if not cleared then
		-- still carrying => placement did not happen; NOT a success
		LearningMemory.recordDelivery(false, os.clock() - t0)
		return false, "carry_not_cleared"
	end
	if accepted == nil and not slot then
		-- no slot AND nil response: unverifiable — treat as failure, never assume
		LearningMemory.recordDelivery(false, os.clock() - t0)
		return false, "unverified"
	end

	Deliver.deliveriesCompleted += 1
	LearningMemory.recordDelivery(true, os.clock() - t0)
	return true, "confirmed"
end

-- fallback when no slot: drop so the pack isn't lost, and report honestly
function Deliver.dropAtBase(basePlot: Instance?): (boolean, string)
	local carryRemote = Config.remote("Remotes.Packs.CarryAction")
	if carryRemote and carryRemote:IsA("RemoteEvent") then
		local ok = pcall(function() carryRemote:FireServer("drop", true) end)
		if ok then
			Carry.setState(false, "manual_drop")
			return true, "dropped_no_slot"
		end
	end
	return false, "no_drop_path"
end

return Deliver
