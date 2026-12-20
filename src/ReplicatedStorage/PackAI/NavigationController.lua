--!strict
-- PackAI/NavigationController.lua — adaptive movement along planned routes
-- Follows route waypoints, monitors real progress (displacement, not intent),
-- detects stuck states, aborts and requests re-planning when a route stops
-- working, and never retries a failed route indefinitely (max recalcs then
-- hands control to RecoveryManager).

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")

local Config = require(script.Parent:WaitForChild("Config"))
local Traversal = require(script.Parent:WaitForChild("TraversalAnalyzer"))
local RoutePlanner = require(script.Parent:WaitForChild("RoutePlanner"))
local LearningMemory = require(script.Parent:WaitForChild("LearningMemory"))

local LP = Players.LocalPlayer
local Nav = {}

Nav.active = false
Nav.currentRoute = nil
Nav.aborted = false          -- set when navigation gave up; AI reads this
Nav.abortReason = nil
Nav.recalcsUsed = 0

local stopCondition: (() -> boolean)? = nil
local lastProgressPos: Vector3? = nil
local lastProgressTime = 0
local currentWaypointIndex = 1

local function hrp(): BasePart?
	local c = LP and LP.Character
	return c and (c:FindFirstChild("HumanoidRootPart") :: BasePart?)
end

local function hum(): Humanoid?
	local c = LP and LP.Character
	return c and c:FindFirstChildOfClass("Humanoid")
end

local function clampToMap(pos: Vector3): Vector3
	-- keep inside plausible map bounds if bounds were learned; else passthrough
	if Nav.bounds then
		local b = Nav.bounds
		return Vector3.new(math.clamp(pos.X, b.minX, b.maxX), pos.Y, math.clamp(pos.Z, b.minZ, b.maxZ))
	end
	return pos
end

function Nav.setBounds(minX: number, maxX: number, minZ: number, maxZ: number)
	Nav.bounds = { minX = minX, maxX = maxX, minZ = minZ, maxZ = maxZ }
end

-- ============================================================
-- Core: follow a route
-- ============================================================
-- navigate(from, to, context, stopWhen) -> true when reached, false when aborted
function Nav.navigate(to: Vector3, context: any?, stopWhen: (() -> boolean)?): boolean
	local root = hrp()
	if not root then return false end

	local startPos = root.Position
	local t0 = os.clock()
	local route = RoutePlanner.plan(startPos, clampToMap(to), context)
	if not route then
		Nav.abortReason = "no_route"
		return false
	end

	Nav.active = true
	Nav.currentRoute = route
	Nav.aborted = false
	Nav.abortReason = nil
	Nav.recalcsUsed = 0
	currentWaypointIndex = 1
	stopCondition = stopWhen
	lastProgressPos = startPos
	lastProgressTime = os.clock()

	local ok, err = pcall(function()
		Nav.followRoute(route, to, context, t0)
	end)
	Nav.active = false

	if not ok then
		Nav.abortReason = "error:" .. tostring(err)
		warn("[PackAI] navigation error: " .. tostring(err))
		return false
	end

	-- final verification: did we ACTUALLY arrive?
	local finalRoot = hrp()
	local arrived = finalRoot and (finalRoot.Position - to).Magnitude < 25
	if arrived then
		local dur = os.clock() - t0
		LearningMemory.recordRoute(route.id, true, dur)
	else
		LearningMemory.recordRoute(route.id, false, os.clock() - t0, Nav.abortReason)
	end
	return arrived or false
end

function Nav.followRoute(route: any, to: Vector3, context: any, t0: number)
	local wps = route.waypoints
	-- always append exact destination as last waypoint
	if (wps[#wps] - to).Magnitude > 1 then wps[#wps + 1] = to end

	while currentWaypointIndex <= #wps and not Nav.aborted do
		local target = clampToMap(wps[currentWaypointIndex])
		if stopCondition and stopCondition() then return end

		-- per-waypoint movement with stuck detection
		local reached = Nav.moveToWaypoint(target)
		if not reached then
			-- waypoint unreachable: try re-planning from here
			Nav.recalcsUsed += 1
			if Nav.recalcsUsed > Config.TUNABLES.MaxRouteRecalcs then
				Nav.aborted = true
				Nav.abortReason = "recalc_limit"
				LearningMemory.push("nav", "recalc limit reached; recovery required")
				return
			end
			LearningMemory.recordRoute(route.id, false, os.clock() - t0, "waypoint_stuck")
			local root = hrp()
			if not root then Nav.aborted = true ; return end
			local alt = RoutePlanner.planAlternatives(root.Position, to, route.id, context)
			if alt then
				Nav.currentRoute = alt
				route = alt
				currentWaypointIndex = 1
				wps = alt.waypoints
				if (wps[#wps] - to).Magnitude > 1 then wps[#wps + 1] = to end
				lastProgressTime = os.clock()
			else
				Nav.aborted = true
				Nav.abortReason = "no_alternative"
				return
			end
		else
			currentWaypointIndex += 1
		end
	end
end

-- Move toward a single waypoint with progress monitoring.
function Nav.moveToWaypoint(target: Vector3): boolean
	local t0 = os.clock()
	local start = hrp() and hrp().Position
	lastProgressPos = start
	lastProgressTime = os.clock()

	while not Nav.aborted do
		if stopCondition and stopCondition() then return true end
		local root, hm = hrp(), hum()
		if not (root and hm) then return false end
		if root.Position.Y < -200 then
			Nav.abortReason = "fell"
			Nav.aborted = true
			return false
		end

		local flat = Vector3.new(target.X - root.Position.X, 0, target.Z - root.Position.Z)
		if flat.Magnitude < Config.TUNABLES.WaypointReachRadius then
			return true
		end

		-- stuck detection: no displacement over the window
		if os.clock() - lastProgressTime > Config.TUNABLES.StuckWindow then
			if lastProgressPos and (root.Position - lastProgressPos).Magnitude < 3 then
				return false -- signal re-plan to caller
			end
			lastProgressPos = root.Position
			lastProgressTime = os.clock()
		end
		if os.clock() - t0 > Config.TUNABLES.StuckAbortTime
			and (root.Position - target).Magnitude > flat.Magnitude + 5 then
			return false
		end

		-- verified teleport shortcut if available and far
		if flat.Magnitude > 300 and Traversal.Methods["teleport"] and Traversal.Methods["teleport"].available then
			if Traversal.tryTeleport(target) then return true end
		end

		-- standard walk; high speed applied by SpeedKeeper (AIController)
		pcall(function() hm:MoveTo(Vector3.new(target.X, root.Position.Y, target.Z)) end)
		task.wait(Config.TUNABLES.NavigationTick)
	end
	return false
end

function Nav.cancel()
	Nav.aborted = true
	local hm = hum()
	if hm then pcall(function() hm:MoveTo(hrp() and hrp().Position or Vector3.zero) end) end
end

return Nav
