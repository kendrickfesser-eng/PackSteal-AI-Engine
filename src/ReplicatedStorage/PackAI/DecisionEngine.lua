--!strict
-- PackAI/DecisionEngine.lua — action-selection engine
-- Compares available actions with utility scoring: success probability
-- (learned), distance/travel time, enemy proximity, carrying state,
-- destination accessibility and previous outcomes. Produces one decision per
-- AI tick from the CURRENT observation — stale data is refused upstream.

local Config = require(script.Parent:WaitForChild("Config"))
local PackDetector = require(script.Parent:WaitForChild("PackDetector"))
local LearningMemory = require(script.Parent:WaitForChild("LearningMemory"))
local Pursuit = require(script.Parent:WaitForChild("PursuitMonitor"))

local Decision = {}

export type Decision = {
	action: string,        -- "recover"|"deliver"|"acquire"|"return_home"|"idle"
	pack: any?,            -- target pack for acquire/return
	reason: string,
	score: number,
}

-- Estimated success probability for acquiring a pack type (learned, neutral 0.5)
local function packSuccessProbability(packType: string): number
	local stats = nil
	for key, s in pairs(LearningMemory.Packs) do
		if string.find(key, packType, 1, true) then stats = s break end
	end
	if not stats or stats.attempts == 0 then return 0.5 end
	local confidence = math.min(1, stats.attempts / 4)
	return (stats.successes / stats.attempts) * confidence + 0.5 * (1 - confidence)
end

-- decide(obs, state) -> Decision
-- state: { wasCarrying: boolean, needNav: boolean, returning: boolean }
function Decision.decide(obs: any, state: {wasCarrying: boolean, needNav: boolean, returning: boolean}): Decision
	-- Priority 1: active carrying must not be abandoned for nearby packs
	if obs.carrying then
		return { action = "return_home", reason = "carrying", score = 10000, pack = nil }
	end
	-- Carry lost unexpectedly mid-return: recovery takes precedence
	if state.wasCarrying and not obs.carrying then
		return { action = "recover", reason = "carry_lost", score = 9000, pack = nil }
	end
	-- Navigation failure while returning
	if state.needNav then
		return { action = "recover", reason = "nav_stuck", score = 9500, pack = nil }
	end

	-- Priority 2..n: choose best acquisition opportunity by utility
	local charPos = obs.character and obs.character.position
	if not charPos then
		return { action = "recover", reason = "no_character", score = 9999, pack = nil }
	end

	local bestPack, bestUtility = nil, -math.huge
	for _, entry in ipairs(obs.packs) do
		if PackDetector.isAvailable(entry) and not PackDetector.isBlacklisted(entry.id) then
			local dist = (entry.position - charPos).Magnitude
			if dist < 6000 then
				local successProb = packSuccessProbability(tostring(entry.packType))
				local speed = Config.TUNABLES.HopStudsPerSecond
				local travelTime = dist / math.max(120, speed)
				local danger = Pursuit.active and Pursuit.threat or 0
				local blockedPenalty = obs.obstructionAhead and 0.2 or 0
				-- value is dominated by the pack's luck multiplier, so the AI
				-- always prefers the biggest luck it can realistically reach
				local luck = entry.luck or 0
				local value = 100 + luck * 10000 + entry.rarityRank * 250 + entry.weight * 0.3
				local utility = value * successProb
					/ (travelTime + 2.0)
					* (1 - danger * 0.6)
					* (1 - blockedPenalty * 0.4)
				if utility > bestUtility then
					bestPack, bestUtility = entry, utility
				end
			end
		end
	end

	if bestPack then
		return {
			action = "acquire",
			pack = bestPack,
			reason = ("pack %s luck=%s rarity=%s dist=%dm utility=%.0f"):format(
				tostring(bestPack.name), tostring(bestPack.luck or 0), tostring(bestPack.rarity),
				math.floor((bestPack.position - charPos).Magnitude), bestUtility),
			score = bestUtility,
		}
	end

	return { action = "idle", reason = "no_viable_packs", score = 0, pack = nil }
end

return Decision
