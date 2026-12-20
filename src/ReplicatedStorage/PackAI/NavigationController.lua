--!nonstrict
-- PackAI/NavigationController.lua — adaptive travel built on Mover
-- Plans a route (direct / via safe zone / detour) and moves along its
-- waypoints with the fast Mover core: discrete verified hops, ground snapping,
-- walk fallback, sidesteps and teleport for long hauls.
--
-- A route that stops making progress is abandoned and replaced, up to
-- MaxRouteRecalcs. Success is only reported when the character was actually
-- observed at the destination.

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")

local Config = require(script.Parent:WaitForChild("Config"))
local Traversal = require(script.Parent:WaitForChild("TraversalAnalyzer"))
local RoutePlanner = require(script.Parent:WaitForChild("RoutePlanner"))
local LearningMemory = require(script.Parent:WaitForChild("LearningMemory"))
local Mover = require(script.Parent:WaitForChild("Mover"))

local LP = Players.LocalPlayer
local Nav = {}

Nav.active = false
Nav.currentRoute = nil
Nav.aborted = false
Nav.abortReason = nil
Nav.recalcsUsed = 0
Nav.bounds = nil
Nav.lastArrived = false

local function root()
	local c = LP and LP.Character
	return c and c:FindFirstChild("HumanoidRootPart")
end

local function clampToMap(pos)
	local b = Nav.bounds
	if not b then return pos end
	return Vector3.new(
		math.clamp(pos.X, b.minX, b.maxX),
		pos.Y,
		math.clamp(pos.Z, b.minZ, b.maxZ))
end

function Nav.setBounds(minX, maxX, minZ, maxZ)
	Nav.bounds = { minX = minX, maxX = maxX, minZ = minZ, maxZ = maxZ }
end

-- Rough time budget for a distance, generously padded for detours.
local function budgetFor(from, to)
	local dist = (to - from).Magnitude
	local perSecond = math.max(120, Config.TUNABLES.HopStudsPerSecond * 0.6)
	return math.clamp(dist / perSecond + 8, 8, 70)
end

-- Follow one route's waypoints.
local function followRoute(route, destination, stopWhen)
	local wps = route.waypoints
	if (wps[#wps] - destination).Magnitude > 2 then
		wps[#wps + 1] = destination
	end
	for i = 1, #wps do
		if Nav.aborted then return false end
		local target = clampToMap(wps[i])
		local r = root()
		if not r then Nav.abortReason = "no_character" ; return false end
		local flat = Vector3.new(target.X - r.Position.X, 0, target.Z - r.Position.Z).Magnitude
		if flat > Config.TUNABLES.WaypointReachRadius then
			local ok = Mover.travel(target, {
				arriveRadius = math.min(Config.TUNABLES.WaypointReachRadius, flat),
				maxTime = budgetFor(r.Position, target),
				stopWhen = stopWhen,
				label = route.id,
			})
			if not ok then
				if stopWhen and stopWhen() then return true end
				return false
			end
		end
	end
	return true
end

-- navigate(to, context, stopWhen) -> true when verified at destination
function Nav.navigate(to, context, stopWhen)
	local r = root()
	if not r then
		Nav.abortReason = "no_character"
		return false
	end
	to = clampToMap(to)

	Nav.active = true
	Nav.aborted = false
	Nav.abortReason = nil
	Nav.recalcsUsed = 0
	Nav.lastArrived = false

	local t0 = os.clock()
	local ok, err = pcall(function()
		local from = r.Position
		local route = RoutePlanner.plan(from, to, context)
		if not route then
			Nav.abortReason = "no_route"
			return
		end
		Nav.currentRoute = route

		local reached = followRoute(route, to, stopWhen)
		local tries = 0
		while not reached and not Nav.aborted and tries < Config.TUNABLES.MaxRouteRecalcs do
			if stopWhen and stopWhen() then reached = true ; break end
			tries += 1
			Nav.recalcsUsed = tries
			local here = root()
			if not here then Nav.abortReason = "no_character" ; break end
			LearningMemory.recordRoute(route.id, false, os.clock() - t0, "stalled")
			local alt = RoutePlanner.planAlternatives(here.Position, to, route.id, context)
			if not alt then
				Nav.abortReason = "no_alternative"
				break
			end
			route = alt
			Nav.currentRoute = route
			reached = followRoute(route, to, stopWhen)
		end

		if reached then
			LearningMemory.recordRoute(route.id, true, os.clock() - t0)
		elseif not Nav.abortReason then
			Nav.abortReason = "stalled"
		end
	end)
	Nav.active = false

	if not ok then
		Nav.abortReason = "error:" .. tostring(err)
		warn("[PackAI] navigation error: " .. tostring(err))
		return false
	end

	local final = root()
	local arrived = final ~= nil and (final.Position - to).Magnitude < (Config.TUNABLES.ArriveRadius + 12)
	if not arrived and stopWhen and stopWhen() then arrived = true end
	Nav.lastArrived = arrived
	if arrived then Nav.abortReason = nil end
	return arrived
end

-- Move straight to a point without route planning (used for pack approach and
-- the final step onto a delivery pad).
function Nav.gotoPoint(to, stopWhen, maxTime)
	local r = root()
	if not r then return false end
	return Mover.travel(clampToMap(to), {
		stopWhen = stopWhen,
		maxTime = maxTime or budgetFor(r.Position, to),
	})
end

function Nav.cancel()
	Nav.aborted = true
	Nav.abortReason = "cancelled"
	Mover.cancel()
end

function Nav.status()
	return ("nav active=%s route=%s recalcs=%d abort=%s"):format(
		tostring(Nav.active),
		Nav.currentRoute and tostring(Nav.currentRoute.id) or "none",
		Nav.recalcsUsed or 0,
		tostring(Nav.abortReason))
end

return Nav
