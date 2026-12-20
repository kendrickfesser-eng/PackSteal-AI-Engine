--!nonstrict
-- PackAI/AIController.lua — the autonomous journey engine
-- One cycle: find the biggest-luck pack → travel → steal (verified) → carry
-- home to MY base → safe-zone check → deliver (verified) → reset.
--
-- Everything is fast: frame-paced movement, short verification windows, no
-- artificial sleeps. Every phase reports honestly and every failure routes
-- through RecoveryManager with retry limits.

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
local BaseFinder = require(script.Parent:WaitForChild("BaseFinder"))
local Mover = require(script.Parent:WaitForChild("Mover"))

local LP = Players.LocalPlayer
local AI = {}

AI.state = "IDLE"
AI.enabled = false
AI.running = false
AI.lastDecision = nil
AI.journeyLog = {}
AI.cycleCount = 0
AI.lastDelivery = nil
AI.lastBase = nil

local function setState(s, detail)
	AI.state = s
	AI.journeyLog[#AI.journeyLog + 1] = ("[%s] %s"):format(s, detail or "")
	if #AI.journeyLog > 60 then table.remove(AI.journeyLog, 1) end
	print(("[PackAI] %s — %s"):format(s, detail or ""))
end

local function root()
	local c = LP and LP.Character
	return c and c:FindFirstChild("HumanoidRootPart")
end

local function humanoid()
	local c = LP and LP.Character
	return c and c:FindFirstChildOfClass("Humanoid")
end

local function carrying()
	local ok, res = pcall(function() return Carry.confirm() end)
	return ok and res == true
end

-- Keep the character at maximum legitimate speed while active.
local keeper = false
local function startSpeedKeeper()
	if keeper then return end
	keeper = true
	task.spawn(function()
		while keeper do
			pcall(Mover.applySpeed)
			RunService.Heartbeat:Wait()
		end
	end)
end
local function stopSpeedKeeper()
	keeper = false
end

-- Wait for a live character (respawn).
local function waitCharacter(timeout)
	local deadline = os.clock() + (timeout or 8)
	while os.clock() < deadline do
		if root() and humanoid() then return true end
		task.wait(0.1)
	end
	return root() ~= nil
end

-- ============================================================
-- One full cycle
-- ============================================================
-- stealPack(pack) — full cycle for a specific pack
function AI.stealPack(pack)
	if AI.running then
		setState("BUSY", "a cycle is already running")
		return false
	end
	if not pack then
		setState("FAILED", "no pack given")
		return false
	end
	AI.running = true
	startSpeedKeeper()
	local t0 = os.clock()
	local ok, result = pcall(function()
		waitCharacter(6)
		Traversal.analyze()
		AI.lastBase = BaseFinder.find(true)
		setState("IDENTIFYING", ("%s luck=%s stage=%s"):format(
			tostring(pack.name), tostring(pack.luck or 0), tostring(pack.stage or "map")))

		-- ---------- 1) travel + acquire ----------
		setState("ACQUIRING", ("approach %s"):format(tostring(pack.name)))
		local acquired, reason = Acquire.acquire(pack)
		if not acquired then
			-- one quick retry with a fresh reference (instances move/respawn)
			local fresh = PackDetector.get(pack.id)
			if fresh then
				acquired, reason = Acquire.acquire(fresh)
				pack = fresh
			end
		end
		if not acquired then
			setState("FAILED", ("steal failed: %s"):format(tostring(reason)))
			return false
		end
		if not carrying() then
			setState("FAILED", "carry not confirmed after steal")
			return false
		end
		setState("CARRYING", ("carrying %s"):format(tostring(pack.name)))

		-- ---------- 2) return to MY base ----------
		local base = BaseFinder.find(true)
		AI.lastBase = base
		if not base.position then
			setState("FAILED", "own base not found — refusing to walk into another plot")
			Deliver.dropAtBase(nil)
			return false
		end
		setState("RETURNING", ("to %s via %s (conf %.2f)"):format(
			base.plot and base.plot.Name or "spawn", tostring(base.strategy), base.confidence or 0))

		local arrived = Nav.navigate(base.position, { safeZone = { position = base.position } }, function()
			return not carrying()
		end)

		if not carrying() then
			setState("FAILED", "carry lost on the way home")
			return false
		end
		if not arrived then
			-- hard fallback: verified hops straight at the base, then a snap
			setState("RECOVERING", ("nav fell short (%s) — direct run"):format(tostring(Nav.abortReason)))
			Mover.travel(base.position, { arriveRadius = 8, maxTime = 25, label = "direct home" })
			local r = root()
			if r and (r.Position - base.position).Magnitude > 25 then
				Mover.snap(base.position)
			end
		end

		-- ---------- 3) safe zone ----------
		local r = root()
		local inZone = r and base.position and (r.Position - base.position).Magnitude < 200
		setState("SAFE_ZONE_CHECK", inZone and "inside base protection" or "outside — forcing final approach")
		if not inZone and base.position then
			Mover.travel(base.position, { arriveRadius = 8, maxTime = 20, label = "enter base" })
		end

		-- ---------- 4) deliver ----------
		setState("DELIVERING", "placing on base")
		local delivered, note = Deliver.deliver(pack, base.plot)
		if not delivered then
			-- one retry at a different pad, then honest failure
			local alt = BaseFinder.find(true)
			if alt.plot then delivered, note = Deliver.deliver(pack, alt.plot) end
		end

		if delivered then
			setState("COMPLETED", ("delivered %s (%s) in %.1fs"):format(
				tostring(pack.name), tostring(note), os.clock() - t0))
			AI.cycleCount += 1
			AI.lastDelivery = { at = os.date("%H:%M:%S"), pack = pack.name, luck = pack.luck, note = note }
			Carry.packRef = nil
			Recovery.resetObjective()
			return true
		end

		setState("FAILED", ("delivery failed: %s"):format(tostring(note)))
		return false
	end)
	AI.running = false
	if not ok then
		setState("FAILED", "cycle error: " .. tostring(result))
		warn("[PackAI] cycle error: " .. tostring(result))
		pcall(function() Mover.snap(AI.lastBase and AI.lastBase.position or root() and root().Position) end)
	end
	return result
end

-- stealBest() — scan, take the biggest luck multiplier available
function AI.stealBest(deep)
	local pack = PackDetector.best(deep ~= false)
	if not pack then
		setState("SEARCHING", "no stealable pack found (scan deeper?)")
		return false
	end
	return AI.stealPack(pack)
end

-- stealById(id)
function AI.stealById(id)
	local entry = PackDetector.get(tostring(id))
	if not entry then
		PackDetector.scan(true, true)
		entry = PackDetector.get(tostring(id))
	end
	if not entry then
		setState("FAILED", "pack id not found: " .. tostring(id))
		return false
	end
	return AI.stealPack(entry)
end

-- goHome() — return to my base (with or without a pack)
function AI.goHome()
	waitCharacter(6)
	local base = BaseFinder.find(true)
	AI.lastBase = base
	if not base.position then
		setState("FAILED", "own base not found")
		return false
	end
	setState("RETURNING", ("home via %s"):format(tostring(base.strategy)))
	local arrived = Nav.navigate(base.position, { safeZone = { position = base.position } }, function()
		return not carrying()
	end)
	if not arrived then
		Mover.travel(base.position, { arriveRadius = 8, maxTime = 25, label = "home" })
		local r = root()
		arrived = r ~= nil and (r.Position - base.position).Magnitude < 30
	end
	setState(arrived and "COMPLETED" or "FAILED", arrived and "home" or "could not reach base")
	return arrived
end

-- deliverNow() — place a carried pack at my base
function AI.deliverNow()
	local base = BaseFinder.find(true)
	local pack = Carry.packRef
	local ok, note = Deliver.deliver(pack, base.plot)
	setState(ok and "COMPLETED" or "FAILED", ("deliver: %s"):format(tostring(note)))
	if ok then AI.cycleCount += 1 end
	return ok, note
end

-- ============================================================
-- Autonomous brain (opt-in)
-- ============================================================
local brainBusy = false

local function brainTick()
	if brainBusy or not AI.enabled then return end
	local obs = Observation.latest()
	if not obs or not obs.character or not obs.character.position then
		Recovery.attemptRecovery("no_character", {})
		return
	end
	local state = {
		wasCarrying = carrying(),
		needNav = Nav.aborted and Nav.abortReason ~= nil,
		returning = false,
	}
	local d = Decision.decide(obs, state)
	AI.lastDecision = d

	if d.action == "return_home" then
		brainBusy = true
		task.spawn(function()
			pcall(AI.goHome)
			brainBusy = false
		end)
	elseif d.action == "recover" then
		Recovery.attemptRecovery(d.reason, { needNav = state.needNav, wasCarrying = state.wasCarrying })
	elseif d.action == "acquire" and d.pack then
		brainBusy = true
		task.spawn(function()
			pcall(AI.stealPack, d.pack)
			brainBusy = false
		end)
	else
		setState("SEARCHING", d.reason)
	end
end

function AI.start()
	if AI.enabled then return end
	Config.probe()
	Traversal.analyze()
	startSpeedKeeper()
	AI.enabled = true
	setState("IDLE", "auto brain started")
	task.spawn(function()
		while AI.enabled do
			pcall(brainTick)
			LearningMemory.tick()
			task.wait(Config.TUNABLES.DecisionInterval)
		end
	end)
end

function AI.stop()
	AI.enabled = false
	stopSpeedKeeper()
	Nav.cancel()
	Carry.shutdown()
end

function AI.status()
	local base = AI.lastBase or BaseFinder.find()
	return table.concat({
		("state=%s running=%s cycles=%d enabled=%s"):format(
			AI.state, tostring(AI.running), AI.cycleCount, tostring(AI.enabled)),
		("carry=%s navAbort=%s hops=%d"):format(
			tostring(carrying()), tostring(Nav.abortReason), Mover.hopsDone or 0),
		("base=%s strategy=%s conf=%.2f slots=%d"):format(
			base.plot and tostring(base.plot.Name) or "none", tostring(base.strategy),
			base.confidence or 0, #(base.slots or {})),
		("walkSpeed=%s"):format(tostring(Traversal.MaxWalkSpeed)),
		Performance.formatted(),
	}, "\n")
end

function AI.resetLearning()
	LearningMemory.reset()
	Acquire.reset()
	PackDetector.resetBlacklist()
	BaseFinder.invalidate()
end

return AI
