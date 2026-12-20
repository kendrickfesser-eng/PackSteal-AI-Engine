--!strict
-- PackAI/RecoveryManager.lua — intelligent failure recovery
-- Detects non-progressing objectives and executes controlled recovery:
-- identify state → collect observations → decide recoverable → act → verify
-- → record. Enforces retry limits and timeouts so the engine never loops
-- endlessly. Falls back to clean abandonment with memory of why.

local Players = game:GetService("Players")

local Config = require(script.Parent:WaitForChild("Config"))
local Observation = require(script.Parent:WaitForChild("ObservationEngine"))
local Carry = require(script.Parent:WaitForChild("CarryingController"))
local Nav = require(script.Parent:WaitForChild("NavigationController"))
local LearningMemory = require(script.Parent:WaitForChild("LearningMemory"))

local LP = Players.LocalPlayer
local Recovery = {}

Recovery.attemptsByFailure = {} -- failureKind -> count (per objective)
Recovery.lastRecoveryAt = 0

local function character(): (Model?, Humanoid?, BasePart?)
	local c = LP and LP.Character
	local hum = c and c:FindFirstChildOfClass("Humanoid")
	local root = c and (c:FindFirstChild("HumanoidRootPart") :: BasePart?)
	return c, hum, root
end

-- classify why an objective is not progressing
-- returns: "respawned"|"no_character"|"nav_stuck"|"carry_lost"|"teleportable_recovery"|nil
function Recovery.classify(context: any): string?
	local char, hum, root = character()
	if not char or not hum or hum.Health <= 0 or not root then
		return "no_character"
	end
	if context and context.needNav and Nav.abortReason then
		return "nav_stuck"
	end
	if context and context.wasCarrying and not Carry.confirm() then
		return "carry_lost"
	end
	return nil
end

-- attemptRecovery(failureKind, context) -> recovered:boolean, note:string
function Recovery.attemptRecovery(failureKind: string, context: any): (boolean, string)
	-- retry limits
	local attempts = Recovery.attemptsByFailure[failureKind] or 0
	if attempts >= Config.TUNABLES.MaxRecoveryAttempts then
		return false, "recovery_limit"
	end
	-- cooldown between recoveries
	if os.clock() - Recovery.lastRecoveryAt < 1.5 then
		task.wait(1.5 - (os.clock() - Recovery.lastRecoveryAt))
	end
	Recovery.lastRecoveryAt = os.clock()
	Recovery.attemptsByFailure[failureKind] = attempts + 1

	Observation.build()

	if failureKind == "no_character" then
		-- wait for respawn, verify, then reset transient state
		local waited = 0
		while waited < 15 do
			local char, hum = character()
			if char and hum and hum.Health > 0 and char:FindFirstChild("HumanoidRootPart") then
				Carry.reset()
				Nav.cancel()
				LearningMemory.recordRecovery(true)
				Observation.invalidate()
				return true, "respawned"
			end
			task.wait(0.5) ; waited += 0.5
		end
		LearningMemory.recordRecovery(false)
		return false, "no_respawn"

	elseif failureKind == "nav_stuck" then
		-- unstick character: small physics reset + jump, then re-evaluate
		local _, _, root = character()
		if root then
			pcall(function()
				root.AssemblyLinearVelocity = Vector3.zero
				local hm = root.Parent and root.Parent:FindFirstChildOfClass("Humanoid")
				if hm then hm.Jump = true end
			end)
			task.wait(0.4)
		end
		Nav.aborted = false
		Nav.abortReason = nil
		LearningMemory.recordRecovery(true)
		return true, "unstuck"

	elseif failureKind == "carry_lost" then
		-- carrying ended unexpectedly: the pack objective is void; clean reset
		Carry.reset()
		Nav.cancel()
		LearningMemory.recordRecovery(false) -- recovery = acknowledged loss
		return true, "carry_loss_acknowledged"
	end

	LearningMemory.recordRecovery(false)
	return false, "unknown_failure"
end

function Recovery.resetObjective()
	table.clear(Recovery.attemptsByFailure)
end

return Recovery
