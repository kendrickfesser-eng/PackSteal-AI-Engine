--!strict
-- PackAI/PerformanceEvaluator.lua — performance indicators from LearningMemory
-- Exposes the metrics the DecisionEngine and RecoveryManager use to judge
-- whether a strategy is improving or degrading.

local LearningMemory = require(script.Parent:WaitForChild("LearningMemory"))

local Eval = {}

local function rate(stats): number?
	if not stats or stats.attempts == 0 then return nil end
	return stats.successes / stats.attempts
end

local function avgTime(stats): number?
	if not stats or stats.successes == 0 then return nil end
	return stats.totalTime / stats.successes
end

-- Overall session health
function Eval.sessionSummary()
	local mem = LearningMemory.Session
	local total = mem.deliveries + mem.failures
	return {
		deliveryRate = total > 0 and mem.deliveries / total or nil,
		deliveries = mem.deliveries,
		failures = mem.failures,
		recoveries = mem.recoveries,
		navigationFailures = mem.navigationFailures,
		uptime = os.clock() - mem.startedAt,
	}
end

-- Per-route report; used by RoutePlanner's scoring and the test runner.
function Eval.routeReport(): { {[string]: any} }
	local out = {}
	for id, stats in pairs(LearningMemory.Routes) do
		out[#out + 1] = {
			id = id, attempts = stats.attempts, successes = stats.successes,
			rate = rate(stats), avgTime = avgTime(stats), bestTime = stats.bestTime < math.huge and stats.bestTime or nil,
		}
	end
	table.sort(out, function(a, b) return (a.rate or -1) > (b.rate or -1) end)
	return out
end

-- Is a route degrading? True when its recent trend is worse than its
-- overall rate (compares last-attempt window via event stream).
function Eval.routeDegrading(routeId: string): boolean
	local stats = LearningMemory.Routes[routeId]
	if not stats or stats.attempts < 3 then return false end
	local rateOverall = rate(stats) or 0.5
	-- count failures in the last 3 recorded route events mentioning this id
	local recentFails = 0
	local checked = 0
	for i = #LearningMemory.Events, 1, -1 do
		local ev = LearningMemory.Events[i]
		if ev.kind == "route" and string.find(ev.detail, routeId, 1, true) then
			checked += 1
			if string.find(ev.detail, "FAIL", 1, true) then recentFails += 1 end
			if checked >= 3 then break end
		end
	end
	return checked == 3 and recentFails >= 2 and rateOverall < 0.5
end

function Eval.topMethod(): (string?, number?)
	local best, bestR
	for method, stats in pairs(LearningMemory.Methods) do
		local r = rate(stats)
		if r and (not bestR or r > bestR) then best, bestR = method, r end
	end
	return best, bestR
end

function Eval.formatted(): string
	local s = Eval.sessionSummary()
	local lines = {
		("uptime %.0fs | deliveries %d | failures %d | recoveries %d"):format(
			s.uptime, s.deliveries, s.failures, s.recoveries),
	}
	for _, r in ipairs(Eval.routeReport()) do
		lines[#lines + 1] = ("route %-22s %d/%d (%.0f%%)%s"):format(
			r.id, r.successes, r.attempts, (r.rate or 0) * 100,
			Eval.routeDegrading(r.id) and " DEGRADING" or "")
	end
	return table.concat(lines, "\n")
end

return Eval
