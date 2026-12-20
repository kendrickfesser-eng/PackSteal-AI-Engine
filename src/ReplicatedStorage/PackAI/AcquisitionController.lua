--!nonstrict
-- PackAI/AcquisitionController.lua — steal interaction with real verification
-- Approach is handled by Mover (hop + snap), so "too far away" is never a
-- reason to give up: it closes the gap and retries.
--
-- Interaction paths tried in order, each verified before the next:
--   1. fireproximityprompt on the steal prompt
--   2. InputHoldBegin/End through the prompt's HoldDuration
--   3. firetouchinterest against the pack model
--   4. verified serverside remotes with several argument shapes
--
-- Success REQUIRES observable carry confirmation. A fired interaction is never
-- treated as a steal.

local Players = game:GetService("Players")

local Config = require(script.Parent:WaitForChild("Config"))
local PackDetector = require(script.Parent:WaitForChild("PackDetector"))
local Carry = require(script.Parent:WaitForChild("CarryingController"))
local LearningMemory = require(script.Parent:WaitForChild("LearningMemory"))
local Mover = require(script.Parent:WaitForChild("Mover"))

local LP = Players.LocalPlayer
local Acquire = {}

Acquire.lastRejected = nil
Acquire.rejectionCount = 0
Acquire.lastReason = nil

local function root()
	local c = LP and LP.Character
	return c and c:FindFirstChild("HumanoidRootPart")
end

local function partOf(entry)
	if not entry then return nil end
	local ok, part = pcall(function()
		local model = entry.model
		if not model or not model.Parent then return nil end
		if model:IsA("BasePart") then return model end
		return model.PrimaryPart or model:FindFirstChildWhichIsA("BasePart", true)
	end)
	if ok then return part end
	return nil
end

-- Close the gap before interacting: travel, then hard-snap if still far.
local function approach(entry)
	if not PackDetector.isAvailable(entry) then return false end
	local r = root()
	if not r then return false end
	local part = partOf(entry)
	if not part then return false end
	local dist = (r.Position - part.Position).Magnitude
	if dist <= 9 then return true end

	Mover.travel(part.Position, {
		arriveRadius = 7,
		maxTime = math.clamp(dist / 260 + 5, 5, 25),
		label = "to pack",
	})

	r = root()
	if not r then return false end
	part = partOf(entry)
	if not part then return false end
	if (r.Position - part.Position).Magnitude > 9 then
		Mover.snap(part.Position)
		local hum = LP and LP.Character and LP.Character:FindFirstChildOfClass("Humanoid")
		if hum then pcall(function() hum:MoveTo(part.Position) end) end
	end
	r = root()
	part = partOf(entry)
	return r ~= nil and part ~= nil and (r.Position - part.Position).Magnitude < 18
end

local function confirmed()
	local ok, res = pcall(function() return Carry.confirm() end)
	return ok and res == true
end

-- Wait briefly for the server to confirm the carry.
local function waitForCarry(seconds)
	local deadline = os.clock() + (seconds or Config.TUNABLES.AcquireVerifyTime)
	repeat
		if confirmed() then return true end
		task.wait()
	until os.clock() > deadline
	return confirmed()
end

local function fireTouch(char, model)
	local fn = rawget(_G, "firetouchinterest") or firetouchinterest
	if type(fn) ~= "function" then return end
	local parts, targets = {}, {}
	pcall(function()
		for _, d in ipairs(char:GetDescendants()) do
			if d:IsA("BasePart") then parts[#parts + 1] = d end
		end
		for _, d in ipairs(model:GetDescendants()) do
			if d:IsA("BasePart") then targets[#targets + 1] = d end
		end
	end)
	for i = 1, math.min(#parts, 6) do
		for j = 1, math.min(#targets, 4) do
			pcall(fn, parts[i], targets[j], 0)
			pcall(fn, parts[i], targets[j], 1)
		end
	end
end

-- 1) executor prompt fire
local function tryFirePrompt(entry)
	local prompt = entry.stealPrompt
	if not prompt or not prompt.Parent then return false end
	local fn = rawget(_G, "fireproximityprompt") or fireproximityprompt
	if type(fn) ~= "function" then return false end
	pcall(function()
		prompt.Enabled = true
		prompt.MaxActivationDistance = math.max(prompt.MaxActivationDistance or 0, 20)
		prompt.RequiresLineOfSight = false
	end)
	pcall(fn, prompt)
	return waitForCarry(0.45)
end

-- 2) prompt hold simulation
local function tryHoldPrompt(entry)
	local prompt = entry.stealPrompt
	if not prompt or not prompt.Parent then return false end
	local hold = tonumber(prompt.HoldDuration) or 0
	if hold <= 0 then hold = 0.15 end
	local okBegin = pcall(function() prompt:InputHoldBegin() end)
	if not okBegin then return false end
	local deadline = os.clock() + hold + 0.6
	local char = LP and LP.Character
	while os.clock() < deadline do
		if confirmed() then
			pcall(function() prompt:InputHoldEnd() end)
			return true
		end
		if char and entry.model and entry.model.Parent then fireTouch(char, entry.model) end
		task.wait()
	end
	pcall(function() prompt:InputHoldEnd() end)
	return waitForCarry(0.3)
end

-- 3) touch interest
local function tryTouch(entry)
	local char = LP and LP.Character
	local model = entry.model
	if not (char and model and model.Parent) then return false end
	for _ = 1, 3 do
		fireTouch(char, model)
		if waitForCarry(0.2) then return true end
	end
	return false
end

-- 4) verified remotes, several argument shapes
local function tryRemotes(entry)
	local candidates = { "Remotes.Packs.CarryAction", "Remotes.PackAI.StealPack" }
	local ids = { entry.id }
	pcall(function()
		local mid = entry.model and entry.model:GetAttribute("PackId")
		if mid ~= nil then ids[#ids + 1] = tostring(mid) end
	end)

	for _, path in ipairs(candidates) do
		local remote = Config.remote(path)
		if remote then
			local payloads = {
				{ PackId = entry.id, Model = entry.model },
				entry.model,
				entry.id,
			}
			for _, payload in ipairs(payloads) do
				pcall(function()
					if remote:IsA("RemoteEvent") then
						remote:FireServer(payload)
					elseif remote:IsA("RemoteFunction") then
						remote:InvokeServer(payload)
					end
				end)
				if waitForCarry(0.3) then return true end
			end
		end
	end
	return false
end

-- acquire(entry) -> success, reason
function Acquire.acquire(entry)
	local t0 = os.clock()
	if not entry then return false, "no_entry" end
	if PackDetector.isBlacklisted(entry.id) then return false, "blacklisted" end

	local okApproach = approach(entry)
	if not okApproach then
		Acquire.lastReason = "approach_failed"
		return false, "approach_failed"
	end

	if confirmed() then
		Carry.packRef = entry
		return true, "already_carrying"
	end

	local paths = { tryFirePrompt, tryHoldPrompt, tryTouch, tryRemotes }
	for _, attempt in ipairs(paths) do
		local ok, got = pcall(attempt, entry)
		if ok and got then
			Carry.packRef = entry
			PackDetector.recordOutcome(entry, true, os.clock() - t0)
			Acquire.lastRejected = nil
			Acquire.rejectionCount = 0
			Acquire.lastReason = "confirmed"
			LearningMemory.recordMethod("steal", true, os.clock() - t0)
			return true, "confirmed"
		end
	end

	-- Re-verify one last time: the prompt sometimes lands a frame late.
	if waitForCarry(0.5) then
		Carry.packRef = entry
		PackDetector.recordOutcome(entry, true, os.clock() - t0)
		Acquire.lastReason = "confirmed_late"
		return true, "confirmed_late"
	end

	Acquire.lastRejected = entry.id
	Acquire.rejectionCount += 1
	Acquire.lastReason = "not_confirmed"
	PackDetector.blacklist(entry.id, Config.TUNABLES.BlacklistSeconds)
	PackDetector.recordOutcome(entry, false, os.clock() - t0)
	LearningMemory.recordMethod("steal", false, os.clock() - t0)
	return false, "not_confirmed"
end

function Acquire.reset()
	Acquire.lastRejected = nil
	Acquire.rejectionCount = 0
	Acquire.lastReason = nil
end

return Acquire
