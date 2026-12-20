--!strict
-- PackAI/AIController.lua — the autonomous main loop / finite-state machine
-- States: SEARCHING → IDENTIFYING → ACQUIRING → VERIFYING → CARRYING →
-- RETURNING → SAFE_ZONE_CHECK → DELIVERING → COMPLETED, plus RECOVERING and
-- FAILED. One state active at a time; every transition has entry/exit checks.
-- The observe→decide→execute→evaluate→learn cycle runs at a controlled
-- interval; long journeys run inside their own task so the brain stays
-- responsive and can interrupt on state changes.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local Config = require(script.Parent:WaitForChild("Config"))
local Observation = require(script.Parent:WaitForChild("ObservationEngine"))
local Decision = require(script.Parent:WaitForChild("DecisionEngine"))
local PackDetector = require(script.Parent:WaitForChild("PackDetector"))
local Acquire = require(script.Parent:WaitForChild("AcquisitionController"))
local Carry = require(script.Parent:WaitForChild("CarryingController"))
local Nav = require(script.Parent:WaitForChild("NavigationController"))
local Deliver = require(script.Parent:WaitForChild("DeliveryController"))
local Recovery = require(script.Parent:WaitForChild("RecoveryManager"))
local Traversal = require(script.Parent:WaitForChild("TraversalAnalyzer"))
local LearningMemory = require(script.Parent:WaitForChild("LearningMemory"))
local Performance = require(script.Parent:WaitForChild("PerformanceEvaluator"))

local LP = Players.LocalPlayer
local AI = {}

AI.state = "IDLE"
AI.enabled = false
AI.lastDecision = nil
AI.journeyLog = {}          -- per-cycle event trail
AI.cycleCount = 0

local function setState(s: string, detail: string?)
	AI.state = s
	AI.journeyLog[#AI.journeyLog + 1] = ("[%s] %s"):format(s, detail or "")
	if #AI.journeyLog > 40 then table.remove(AI.journeyLog, 1) end
end

local function charRoot(): BasePart?
	local c = LP and LP.Character
	return c and (c:FindFirstChild("HumanoidRootPart") :: BasePart?)
end

-- Speed keeper: apply max detected speed while active (verified capability only)
task.spawn(function()
	while true do
		task.wait(0.5)
		if AI.enabled then
			local hum = LP and LP.Character and LP.Character:FindFirstChildOfClass("Humanoid")
			local maxSpeed = Traversal.MaxWalkSpeed
			if hum and maxSpeed and hum.WalkSpeed < maxSpeed then
				pcall(function() hum.WalkSpeed = maxSpeed end)
			end
		end
	end
end)

-- ============================================================
-- Journey: acquire → return → safe zone → deliver (one full cycle)
-- Runs as its own task; the brain can observe and interrupt via Nav.cancel.
-- ============================================================
function AI.runJourney(pack: any)
	setState("ACQUIRING", ("pack=%s"):format(tostring(pack.name)))

	-- 1) travel to the pack (if not already close)
	local root = charRoot()
	if root and (root.Position - pack.position).Magnitude > 12 then
		setState("SEARCHING", "navigating to target")
		local obs = Observation.latest()
		local arrived = Nav.navigate(pack.position, obs, function()
			return Carry.confirm() -- stop the instant we are carrying
		end)
		if not arrived and not Carry.confirm() then
			setState("FAILED", "could not reach pack")
			Recovery.attemptRecovery("nav_stuck", { needNav = true, wasCarrying = false })
			return
		end
	end

	-- 2) acquire with verification
	pack = PackDetector.get(pack.id) or pack
	local acquired, reason = Acquire.acquire(pack)
	if not acquired then
		setState("FAILED", ("acquire rejected: %s"):format(reason))
		Recovery.attemptRecovery("nav_stuck", { needNav = true, wasCarrying = false })
		return
	end

	-- 3) VERIFYING → CARRYING (only on confirmed server-backed carry)
	if not Carry.confirm() then
		setState("FAILED", "carry not confirmed after acquire")
		return
	end
	setState("CARRYING", ("confirmed via server evidence, pack=%s"):format(tostring(pack.name)))
	Recovery.resetObjective()

	-- 4) RETURNING: plan & follow the best route, adapt on failure
	setState("RETURNING", "planning route")
	local obs = Observation.latest()
	local basePos = obs.base and obs.base.position
	if not basePos then
		setState("FAILED", "base not found")
		return
	end

	local arrived = Nav.navigate(basePos, obs, function()
		return not Carry.confirm() -- stop if carry ends unexpectedly
	end)

	if Nav.abortReason and Nav.abortReason ~= "" then
		-- dynamic route correction failed after recalcs → recovery decides
		setState("RECOVERING", ("nav aborted: %s"):format(Nav.abortReason))
		local ok, note = Recovery.attemptRecovery("nav_stuck", { needNav = true, wasCarrying = Carry.isCarrying })
		if ok and note == "unstuck" then
			-- one retry of return with fresh data
			obs = Observation.latest()
			basePos = obs.base and obs.base.position
			if basePos then
				arrived = Nav.navigate(basePos, obs, function() return not Carry.confirm() end)
			end
		elseif not ok then
			setState("FAILED", ("recovery exhausted: %s"):format(note))
			return
		end
	end

	if not Carry.confirm() then
		if Carry.lostUnexpectedly then
			setState("FAILED", "carry lost during return")
			Recovery.attemptRecovery("carry_lost", { wasCarrying = true })
			return
		end
	end

	-- 5) SAFE_ZONE_CHECK: validate protection before delivery
	setState("SAFE_ZONE_CHECK", "validating zone entry")
	obs = Observation.latest()
	if obs.safeZone and obs.safeZone.position then
		local rootNow = charRoot()
		local nearZone = rootNow and (rootNow.Position - obs.safeZone.position).Magnitude < 120
		setState("SAFE_ZONE_CHECK", nearZone and "in/near safe zone" or "not in safe zone (continuing)")
	else
		setState("SAFE_ZONE_CHECK", "no safe zone found in map; skipping (not treated as success)")
	end

	-- 6) DELIVERING with verification
	setState("DELIVERING", "finding slot")
	obs = Observation.latest()
	local okDeliver, deliverNote = Deliver.deliver(pack, obs.base and obs.base.plot)
	if okDeliver then
		setState("COMPLETED", ("delivered: %s"):format(deliverNote))
		AI.cycleCount += 1
		Carry.packRef = nil
	else
		-- no available slot → drop at base rather than fake a success
		local dropped = Deliver.dropAtBase(obs.base and obs.base.plot)
		setState("FAILED", ("delivery failed (%s); dropped=%s"):format(deliverNote, tostring(dropped)))
	end
end

-- ============================================================
-- Brain tick: observe → decide → execute
-- ============================================================
local busy = false

local function brainTick()
	if busy or not AI.enabled then return end
	local obs = Observation.latest()
	if not obs or not obs.character or not obs.character.position then
		-- respawn in progress; recovery decides
		Recovery.attemptRecovery("no_character", {})
		return
	end

	local state = {
		wasCarrying = Carry.isCarrying,
		needNav = Nav.aborted and Nav.abortReason ~= nil,
		returning = false,
	}
	local d = Decision.decide(obs, state)
	AI.lastDecision = d

	if d.action == "recover" then
		setState("RECOVERING", d.reason)
		local ok = Recovery.attemptRecovery(d.reason, { needNav = state.needNav, wasCarrying = state.wasCarrying })
		if not ok then setState("FAILED", "recovery failed") end
	elseif d.action == "acquire" and d.pack then
		busy = true
		local pack = d.pack
		task.spawn(function()
			local okRun, err = pcall(AI.runJourney, pack)
			if not okRun then
				setState("FAILED", ("journey error: %s"):format(tostring(err)))
				warn("[PackAI] journey error: " .. tostring(err))
				Recovery.resetObjective()
			end
			busy = false
		end)
	else
		setState("SEARCHING", d.reason)
	end
end

-- ============================================================
-- Public control
-- ============================================================
function AI.start()
	if AI.enabled then return end
	Config.probe()
	Traversal.analyze()
	AI.enabled = true
	setState("IDLE", "AI started")
	task.spawn(function()
		while AI.enabled do
			task.wait(Config.TUNABLES.DecisionInterval)
			pcall(brainTick)
			LearningMemory.tick()
		end
	end)
end

function AI.stop()
	AI.enabled = false
	Nav.cancel()
	Carry.shutdown()
end

function AI.status(): string
	local perf = Performance.formatted()
	local last = AI.lastDecision
	return table.concat({
		("state=%s enabled=%s cycles=%d"):format(AI.state, tostring(AI.enabled), AI.cycleCount),
		last and ("lastDecision=%s (%s)"):format(last.action, last.reason) or "lastDecision=nil",
		("carrying=%s navAborted=%s"):format(tostring(Carry.isCarrying), tostring(Nav.abortReason)),
		perf,
	}, "\n")
end

function AI.resetLearning()
	LearningMemory.reset()
	Acquire.reset()
	if PackDetector.resetBlacklist then
		PackDetector.resetBlacklist()
	end
end

return AI
