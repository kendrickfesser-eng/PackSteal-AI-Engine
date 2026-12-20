-- test_strip.lua — CI validation (plain Lua 5.1):
--  1. Every PackAI module, after LuauStrip, must be valid plain Lua syntax.
--  2. Hub.lua itself (which executors parse raw) must be valid plain Lua.
-- If Lua 5.1 can parse it, annotation-free executors like Delta can too.

local strip = dofile("tools/LuauStrip.lua").strip

local modules = {
	"Config", "LearningMemory", "PursuitMonitor", "PackDetector",
	"TraversalAnalyzer", "PerformanceEvaluator", "ObservationEngine",
	"RoutePlanner", "NavigationController", "CarryingController",
	"AcquisitionController", "DeliveryController", "RecoveryManager",
	"DecisionEngine", "AIController", "HubUI",
}

local base = "src/ReplicatedStorage/PackAI/"
local failures = 0

for _, name in ipairs(modules) do
	local f = io.open(base .. name .. ".lua", "r")
	assert(f, "missing module file: " .. base .. name .. ".lua")
	local src = f:read("*a")
	f:close()
	local stripped = strip(src)
	local chunk, err = loadstring(stripped, name)
	if chunk then
		print("OK   " .. name)
	else
		failures = failures + 1
		print("FAIL " .. name .. ": " .. tostring(err))
		local line = tonumber(tostring(err):match(":(%d+):"))
		if line then
			local shown = 0
			for ln in stripped:gmatch("[^\n]+") do
				shown = shown + 1
				if math.abs(shown - line) <= 1 then
					print("      " .. shown .. ": " .. ln)
				end
			end
		end
	end
end

local f = io.open("Hub.lua", "r")
assert(f, "missing Hub.lua")
local hubSrc = f:read("*a")
f:close()
local hubChunk, hubErr = loadstring(hubSrc, "Hub.lua")
if hubChunk then
	print("OK   Hub.lua (parses raw)")
else
	failures = failures + 1
	print("FAIL Hub.lua: " .. tostring(hubErr))
end

if failures > 0 then
	print("\n" .. failures .. " failure(s)")
	os.exit(1)
end
print("\nAll modules strip to valid plain Lua. Carry on.")
