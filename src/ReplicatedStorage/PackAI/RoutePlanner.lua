--!strict
-- PackAI/RoutePlanner.lua — multi-route evaluation & adaptive selection
-- Builds candidate routes from the current position to a destination using
-- known anchors (stages, safe zone, base, map landmarks), scores each route
-- with: length, travel time, obstruction, pursuit danger and LEARNED
-- reliability. Shortest is not automatically best: safety/reliability can
-- outweigh distance. Returns the best route plus alternatives for fallback.

local Workspace = game:GetService("Workspace")
local Players = game:GetService("Players")

local Config = require(script.Parent:WaitForChild("Config"))
local Traversal = require(script.Parent:WaitForChild("TraversalAnalyzer"))
local Pursuit = require(script.Parent:WaitForChild("PursuitMonitor"))
local LearningMemory = require(script.Parent:WaitForChild("LearningMemory"))

local LP = Players.LocalPlayer
local Planner = {}

-- ============================================================
-- Anchor discovery (validated landmarks used as waypoints)
-- ============================================================
local anchors: { {name: string, position: Vector3} } = {}

local function addAnchor(name: string, pos: Vector3?)
	if pos and typeof(pos) == "Vector3" then
		for _, a in ipairs(anchors) do
			if a.name == name then a.position = pos ; return end
		end
		anchors[#anchors + 1] = { name = name, position = pos }
	end
end

function Planner.refreshAnchors()
	table.clear(anchors)
	-- Stage anchors: real stage instances (validated by content, not name)
	local packsRoot = Workspace:FindFirstChild("Game") and Workspace.Game:FindFirstChild("Packs")
	if packsRoot then
		for _, stg in ipairs(packsRoot:GetChildren()) do
			local part = stg:FindFirstChildWhichIsA("BasePart", true)
			if part then addAnchor("stage:" .. stg.Name, part.Position) end
		end
	end
	-- Plot anchors
	local plots = Workspace:FindFirstChild("Plots")
	if plots then
		for _, plot in ipairs(plots:GetChildren()) do
			local part = plot:FindFirstChildWhichIsA("BasePart", true)
			if part then addAnchor("plot:" .. plot.Name, part.Position) end
		end
	end
	-- Safe zone anchor
	local sz = Workspace:FindFirstChild("SafeZone") or Workspace:FindFirstChild("Safe Zone")
	if sz and sz:IsA("BasePart") then addAnchor("safezone", sz.Position) end
end

-- ============================================================
-- Route construction
-- ============================================================
export type Route = {
	id: string,
	waypoints: {Vector3},
	length: number,
	estimatedTime: number,
	score: number,          -- higher = better
	blockedFraction: number,
	dangerFraction: number,
	reliability: number?,   -- learned, may be nil
	description: string,
}

local function routeLength(wps: {Vector3}): number
	local total = 0
	for i = 1, #wps - 1 do total += (wps[i + 1] - wps[i]).Magnitude end
	return total
end

-- build candidate routes: direct, anchor-detoured (via safe zone and nearby
-- stages that lie roughly toward the destination), plus a wide detour.
local function buildCandidates(from: Vector3, to: Vector3, context: any?): {Route}
	local candidates: {Route} = {}
	local speed = Traversal.MaxWalkSpeed or 24

	local function makeRoute(id: string, wps: {Vector3}, description: string): Route
		local length = routeLength(wps)
		local blocked = 0
		local danger = 0
		for i = 1, #wps - 1 do
			blocked += Traversal.segmentBlocked(wps[i], wps[i + 1])
			danger += Pursuit.segmentDanger(wps[i], wps[i + 1])
		end
		local segs = math.max(1, #wps - 1)
		blocked /= segs ; danger /= segs
		local time = length / speed + segs * 0.8 -- corner/turn overhead
		local reliability = LearningMemory.reliability(id)
		return {
			id = id, waypoints = wps, length = length, estimatedTime = time,
			score = 0, blockedFraction = blocked, dangerFraction = danger,
			reliability = reliability, description = description,
		}
	end

	-- 1) direct
	candidates[#candidates + 1] = makeRoute("direct", { from, to }, "straight line")

	-- 2) via safe zone (safer: ends pursuit when the zone works)
	if context and context.safeZone and context.safeZone.position then
		local sz = context.safeZone.position
		candidates[#candidates + 1] = makeRoute("via_safezone", { from, sz, to }, "through safe zone")
	end

	-- 3) via an anchor that lies roughly between from and to (shortcut sanity)
	local directLen = (to - from).Magnitude
	for _, a in ipairs(anchors) do
		local detour = (a.position - from).Magnitude + (to - a.position).Magnitude
		if detour < directLen * 1.6 and (a.position - from).Magnitude > 25 then
			candidates[#candidates + 1] = makeRoute("via_" .. a.name, { from, a.position, to }, ("detour via %s"):format(a.name))
			if #candidates >= 8 then break end
		end
	end

	-- 4) wide safety detour: perpendicular offset away from nearest threat
	if Pursuit.active and Pursuit.closest then
		local away = (from - Pursuit.closest.position).Unit
		local perp = Vector3.new(-away.Z, 0, away.X) * 45
		candidates[#candidates + 1] = makeRoute("wide_detour", { from, from + perp, to }, "wide evade detour")
	end

	return candidates
end

-- ============================================================
-- Scoring & selection
-- ============================================================
local function scoreRoute(route: Route): number
	local base = 1000 - route.length * 0.8         -- shorter is better, mildly
	base -= route.blockedFraction * Config.TUNABLES.ObstructionPenaltyPerBlocked
	base -= route.dangerFraction * 1000 * Config.TUNABLES.ThreatPenaltyWeight
	base -= route.estimatedTime * 2
	-- learned reliability dominates when known (nil = neutral 0.5)
	base += (route.reliability or 0.5) * 600
	-- degrading routes (recent failures) get penalized hard
	if LearningMemory.reliability(route.id) and LearningMemory.reliability(route.id)! < 0.35 then
		base -= 350
	end
	return base
end

-- plan(from, to, context) -> best Route (scored) or nil
function Planner.plan(from: Vector3, to: Vector3, context: any?): Route?
	Planner.refreshAnchors()
	local candidates = buildCandidates(from, to, context)
	if #candidates == 0 then return nil end
	local best: Route? = nil
	for _, route in ipairs(candidates) do
		route.score = scoreRoute(route)
		if not best or route.score > best.score then best = route end
	end
	if best then
		LearningMemory.push("plan", ("picked %s score=%d len=%d danger=%.2f"):format(best.id, best.score, best.length, best.dangerFraction))
	end
	return best
end

-- planAlternatives: for dynamic re-routing after a failure, exclude a failed id
function Planner.planAlternatives(from: Vector3, to: Vector3, exclude: string, context: any?): Route?
	Planner.refreshAnchors()
	local candidates = buildCandidates(from, to, context)
	local best: Route? = nil
	for _, route in ipairs(candidates) do
		if route.id ~= exclude then
			route.score = scoreRoute(route)
			if not best or route.score > best.score then best = route end
		end
	end
	return best
end

function Planner.anchorCount(): number
	return #anchors
end

return Planner
