-- test_strip.lua — CI validation (plain Lua 5.1):
--  1. Unit checks for the LuauStrip converter on known Luau snippets.
--  2. Every PackAI module, after LuauStrip, must be valid plain Lua syntax.
--  3. Hub.lua itself (which executors parse raw) must be valid plain Lua.
-- If Lua 5.1 can parse it, annotation-free executors like Delta can too.

local strip = dofile("tools/LuauStrip.lua").strip

local failures = 0

-- ------------------------------------------------------------------
-- 1. unit checks for the converter
-- ------------------------------------------------------------------
local function check(name, src, mustHave, mustNotHave)
	local stripped = strip(src)
	local chunk, err = loadstring(stripped, name)
	if not chunk then
		failures = failures + 1
		print("FAIL unit/" .. name .. ": " .. tostring(err))
		print("     in:   " .. src:gsub("\n", "\\n"))
		print("     out:  " .. stripped:gsub("\n", "\\n"))
		return
	end
	if mustHave then
		for _, needle in ipairs(mustHave) do
			if not stripped:find(needle, 1, true) then
				failures = failures + 1
				print("FAIL unit/" .. name .. ": missing '" .. needle .. "' in: " .. stripped:gsub("\n", "\\n"))
				return
			end
		end
	end
	if mustNotHave then
		for _, needle in ipairs(mustNotHave) do
			if stripped:find(needle, 1, true) then
				failures = failures + 1
				print("FAIL unit/" .. name .. ": unexpected '" .. needle .. "' in: " .. stripped:gsub("\n", "\\n"))
				return
			end
		end
	end
	print("OK   unit: " .. name)
end

check("local annotation",
	"local x: number = 1\n",
	{ "local x ", "= 1" }, { ": number" })

check("local function signature",
	"local function f(a: number, b: string?): boolean\n\treturn a > 0\nend\n",
	{ "local function f(a, b)" }, { ": number", ": boolean" })

check("function statement with params and return type",
	"local M = {}\nfunction M.f(a: {[string]: any}, cb: (() -> ())?): (boolean, string)\n\treturn true, \"\"\nend\n",
	{ "function M.f(a, cb)" })

check("compound assignment inside if block",
	"local n = 0\nif n == 0 then n += 1 end\n",
	{ "n = n + ( 1 )" })

check("compound assignment with keywords in rhs",
	"local Memory = { Session = {} }\nlocal success = true\nif success then Memory.Session.deliveries += 1 else Memory.Session.failures += 1 end\n",
	{ "Memory.Session.deliveries = Memory.Session.deliveries + ( 1 )", "Memory.Session.failures = Memory.Session.failures + ( 1 )" })

check("compound -= and /= on one line",
	"local blocked, segs, danger = 1, 2, 3\nblocked /= segs ; danger /= segs\nblocked -= 1\n",
	{ "blocked = blocked / ( segs", "danger = danger / ( segs", "blocked = blocked - ( 1" })

check("compound with and/or rhs",
	"local Memory = { Session = {} }\nlocal success = true\nMemory.Session.navigationFailures += (not success) and 1 or 0\n",
	{ "Memory.Session.navigationFailures = Memory.Session.navigationFailures + (" })

check("as cast in table field",
	"local Config = {}\nConfig.Capabilities = {\n\tStealingAttr = nil as string?,\n\tGraceAttr = nil as string?,\n}\n",
	{ "StealingAttr = nil" }, { " as string" })

check(":: cast in expression",
	"local ok = pcall(function() return (writefile :: any) end)\nlocal g = (game :: any).HttpGet\n",
	{ "(writefile", "(game" }, { "::" })

check("export type block",
	"export type Route = {\n\tid: string,\n\treliability: number?, -- learned\n\tdescription: string,\n}\nlocal R = {}\n",
	{ "local R = {}" }, { "export type", "reliability" })

check("generic function",
	"local function id<T>(x: T): T\n\treturn x\nend\n",
	{ "local function id" }, { "<T>" })

check("strings and comments untouched",
	"local s = \"a += b -- c\" -- x += y\nreturn s\n",
	{ "\"a += b -- c\"" }, { "a = a +" })

-- ------------------------------------------------------------------
-- 2. every PackAI module must strip to valid plain Lua
-- ------------------------------------------------------------------
local modules = {
	"Config", "LearningMemory", "PursuitMonitor", "PackDetector",
	"TraversalAnalyzer", "PerformanceEvaluator", "ObservationEngine",
	"RoutePlanner", "NavigationController", "CarryingController",
	"AcquisitionController", "DeliveryController", "RecoveryManager",
	"DecisionEngine", "AIController", "HubUI",
	"BaseFinder", "Mover", "DeepScan", "VulnScan", "StealRun", "MoveMode",
}

local function linesOf(s)
	local out = {}
	local pos = 1
	local len = #s
	while true do
		local nl = s:find("\n", pos, true)
		if not nl then
			out[#out + 1] = s:sub(pos, len)
			break
		end
		out[#out + 1] = s:sub(pos, nl - 1)
		pos = nl + 1
	end
	return out
end

local base = "src/ReplicatedStorage/PackAI/"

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
			local lines = linesOf(stripped)
			for n = math.max(1, line - 2), math.min(#lines, line + 2) do
				local mark = (n == line) and " >> " or "    "
				print("    " .. mark .. n .. ": " .. lines[n])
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

local oc = io.open("OverflowCrack.lua", "r")
assert(oc, "missing OverflowCrack.lua")
local ocSrc = oc:read("*a")
oc:close()
local ocChunk, ocErr = loadstring(ocSrc, "OverflowCrack.lua")
if ocChunk then
	print("OK   OverflowCrack.lua (parses raw)")
else
	failures = failures + 1
	print("FAIL OverflowCrack.lua: " .. tostring(ocErr))
end

local sh = io.open("ScriptHub.lua", "r")
assert(sh, "missing ScriptHub.lua")
local shSrc = sh:read("*a")
sh:close()
local shChunk, shErr = loadstring(shSrc, "ScriptHub.lua")
if shChunk then
	print("OK   ScriptHub.lua (parses raw)")
else
	failures = failures + 1
	print("FAIL ScriptHub.lua: " .. tostring(shErr))
end

local tf = io.open("TFSHub.lua", "r")
assert(tf, "missing TFSHub.lua")
local tfSrc = tf:read("*a")
tf:close()
local tfChunk, tfErr = loadstring(tfSrc, "TFSHub.lua")
if tfChunk then
	print("OK   TFSHub.lua (parses raw)")
else
	failures = failures + 1
	print("FAIL TFSHub.lua: " .. tostring(tfErr))
end

local pk = io.open("PackHub.lua", "r")
assert(pk, "missing PackHub.lua")
local pkSrc = pk:read("*a")
pk:close()
local pkChunk, pkErr = loadstring(pkSrc, "PackHub.lua")
if pkChunk then
	print("OK   PackHub.lua (parses raw)")
else
	failures = failures + 1
	print("FAIL PackHub.lua: " .. tostring(pkErr))
end

if failures > 0 then
	print("\n" .. failures .. " failure(s)")
	os.exit(1)
end
print("\nAll modules strip to valid plain Lua. Carry on.")
