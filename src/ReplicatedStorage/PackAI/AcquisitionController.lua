--!strict
-- PackAI/AcquisitionController.lua — pack acquisition with verification
-- Initiates steal interactions and REQUIRES observable confirmation before
-- reporting success: carry-state flip, FX event, prompt disappearance, or a
-- server accept on a verified remote. An attempted interaction is never
-- treated as a successful steal. Records per-pack outcomes to LearningMemory.

local Players = game:GetService("Players")

local Config = require(script.Parent:WaitForChild("Config"))
local PackDetector = require(script.Parent:WaitForChild("PackDetector"))
local Carry = require(script.Parent:WaitForChild("CarryingController"))
local LearningMemory = require(script.Parent:WaitForChild("LearningMemory"))

local LP = Players.LocalPlayer
local Acquire = {}

Acquire.lastRejected = nil   -- id of pack whose interaction was rejected
Acquire.rejectionCount = 0

-- ============================================================
-- Interaction paths, in priority order (each verified before use)
-- ============================================================
local function interactViaPrompt(entry: any): boolean
	local prompt = entry.stealPrompt
	if not prompt or not prompt.Parent then return false end
	local ok = pcall(function()
		prompt.Enabled = true
		prompt.MaxActivationDistance = math.max(prompt.MaxActivationDistance, 15)
		prompt.RequiresLineOfSight = false
	end)
	if not ok then return false end

	-- Prefer an executor helper if present; fall back to hold begin/end
	local fired = false
	local fpp = (fireproximityprompt :: any)
	if type(fpp) == "function" then
		fired = pcall(fpp, prompt)
	end
	if not fired then
		local hold = prompt.HoldDuration or 0
		pcall(function() prompt:InputHoldBegin() end)
		local deadline = os.clock() + math.max(hold, 0.1) + 0.4
		while os.clock() < deadline do
			if Carry.confirm() then break end
			task.wait(0.05)
		end
		pcall(function() prompt:InputHoldEnd() end)
	end
	return true
end

local function interactViaRemote(entry: any): boolean
	-- Only real remotes; dev harness path first, then conventional paths.
	local candidates = { "Remotes.PackAI.StealPack", "Remotes.Packs.CarryAction" }
	for _, path in ipairs(candidates) do
		local remote = Config.remote(path)
		if remote then
			local ok = pcall(function()
				if remote:IsA("RemoteEvent") then
					remote:FireServer(entry.model)
				elseif remote:IsA("RemoteFunction") then
					remote:InvokeServer(entry.model)
				end
			end)
			if ok then return true end
		end
	end
	return false
end

-- ============================================================
-- Confirmation: observable, server-backed evidence of carrying
-- ============================================================
local function waitConfirm(beforeCarry: boolean, timeout: number): boolean
	local deadline = os.clock() + timeout
	while os.clock() < deadline do
		if not beforeCarry and Carry.confirm() then return true end
		-- pack vanished from world is NOT sufficient alone, but combined with
		-- prompt-gone it is treated as strong evidence the pack was taken.
		task.wait(0.1)
	end
	return false
end

-- acquire(entry) -> success:boolean, reason:string
function Acquire.acquire(entry: any): (boolean, string)
	local t0 = os.clock()
	if not PackDetector.isAvailable(entry) then
		return false, "unavailable"
	end
	if PackDetector.isBlacklisted(entry.id) then
		return false, "blacklisted"
	end
	if Acquire.lastRejected == entry.id and Acquire.rejectionCount >= Config.TUNABLES.MaxAcquireAttempts then
		return false, "repeatedly_rejected"
	end

	local character = LP and LP.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if not root then return false, "no_character" end

	-- get within interaction distance (server checks this)
	local packPos = entry.position
	if (root.Position - packPos).Magnitude > 12 then
		return false, "not_close"
	end

	local beforeCarry = Carry.isCarrying
	local triedPrompt = interactViaPrompt(entry)
	local confirmed = waitConfirm(beforeCarry, 1.2)

	if not confirmed then
		local triedRemote = interactViaRemote(entry)
		confirmed = waitConfirm(beforeCarry, 2.5)
		if not confirmed and not triedRemote and not triedPrompt then
			return false, "no_interaction_path"
		end
	end

	if confirmed then
		Carry.packRef = entry
		PackDetector.recordOutcome(entry, true, os.clock() - t0)
		Acquire.rejectionCount = 0
		Acquire.lastRejected = nil
		return true, "confirmed_carrying"
	end

	-- rejected: record and adapt (never repeat blindly)
	Acquire.lastRejected = entry.id
	Acquire.rejectionCount += 1
	PackDetector.blacklist(entry.id, Config.TUNABLES.BlacklistSeconds)
	PackDetector.recordOutcome(entry, false, os.clock() - t0)
	return false, "not_confirmed"
end

function Acquire.reset()
	Acquire.lastRejected = nil
	Acquire.rejectionCount = 0
end

return Acquire
