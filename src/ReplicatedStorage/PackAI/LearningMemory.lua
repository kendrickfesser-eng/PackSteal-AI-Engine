--!strict
-- PackAI/LearningMemory.lua — persistent learning architecture
-- Records route outcomes, acquisition outcomes and recovery results, keeps
-- rolling statistics, and biases future decisions via reliability estimates.
--
-- Persistence: if a sandboxed writefile/readfile exists (Studio plugins and
-- some executor environments), memory round-trips to disk as JSON and is
-- validated on load (schema + type checks; corrupt data is discarded, never
-- trusted). Otherwise it is session-only. reset() wipes it for game updates.

local HttpService = game:GetService("HttpService")
local Config = require(script.Parent:WaitForChild("Config"))

local Memory = {}

Memory.Routes = {}      -- routeId -> stats table
Memory.Packs = {}       -- packType|rarity -> stats
Memory.Methods = {}     -- traversal method name -> stats
Memory.Events = {}      -- chronological ring buffer of {t, kind, detail}
Memory.Session = {
	startedAt = os.clock(),
	deliveries = 0, failures = 0, recoveries = 0, navigationFailures = 0,
}
Memory.Dirty = false

local function newStats(): {[string]: number}
	return { attempts = 0, successes = 0, totalTime = 0, failures = 0, bestTime = math.huge }
end

local function bump(stats: {[string]: number}, success: boolean, duration: number)
	stats.attempts += 1
	if success then
		stats.successes += 1
		stats.totalTime += duration
		stats.bestTime = math.min(stats.bestTime, duration)
	else
		stats.failures += 1
	end
end

-- Public API -------------------------------------------------

function Memory.recordRoute(routeId: string, success: boolean, duration: number, detail: string?)
	local s = Memory.Routes[routeId] or newStats()
	bump(s, success, duration)
	Memory.Routes[routeId] = s
	Memory.push("route", ("%s %s %.1fs %s"):format(routeId, success and "OK" or "FAIL", duration, detail or ""))
	Memory.Session.navigationFailures += (not success) and 1 or 0
	Memory.Dirty = true
	Memory.prune()
end

function Memory.recordPack(packType: string, success: boolean, duration: number)
	local s = Memory.Packs[packType] or newStats()
	bump(s, success, duration)
	Memory.Packs[packType] = s
	Memory.push("pack", ("%s %s"):format(packType, success and "OK" or "FAIL"))
	Memory.Dirty = true
end

function Memory.recordMethod(method: string, success: boolean, duration: number)
	local s = Memory.Methods[method] or newStats()
	bump(s, success, duration)
	Memory.Methods[method] = s
	Memory.Dirty = true
end

function Memory.recordRecovery(success: boolean)
	Memory.Session.recoveries += success and 1 or 0
	Memory.Dirty = true
end

function Memory.push(kind: string, detail: string)
	Memory.Events[#Memory.Events + 1] = { t = os.time(), kind = kind, detail = detail }
	if #Memory.Events > 150 then table.remove(Memory.Events, 1) end
end

function Memory.recordDelivery(success: boolean, duration: number)
	if success then Memory.Session.deliveries += 1 else Memory.Session.failures += 1 end
	Memory.Dirty = true
end

-- Reliability in [0,1]. One attempt is NOT proof of a pattern: a single
-- success yields only 0.5, and confidence grows with attempts. Unknown
-- routes return nil so the planner treats them neutrally.
function Memory.reliability(routeId: string): number?
	local s = Memory.Routes[routeId]
	if not s or s.attempts == 0 then return nil end
	local rate = s.successes / s.attempts
	local confidence = math.min(1, s.attempts / 5) -- 5 attempts = fully trusted
	-- shrink toward 0.5 while confidence is low
	local shrunk = rate * confidence + 0.5 * (1 - confidence)
	return shrunk
end

function Memory.methodReliability(method: string): number?
	local s = Memory.Methods[method]
	if not s or s.attempts == 0 then return nil end
	local rate = s.successes / s.attempts
	local confidence = math.min(1, s.attempts / 4)
	return rate * confidence + 0.5 * (1 - confidence)
end

function Memory.prune()
	if #Memory.Events > Config.TUNABLES.MaxMemoryEntries then
		while #Memory.Events > Config.TUNABLES.MaxMemoryEntries do table.remove(Memory.Events, 1) end
	end
end

-- ============================================================
-- Persistence (validated; corrupt data is discarded)
-- ============================================================
local SCHEMA_KEYS = { "Routes", "Packs", "Methods" }

local function validStats(t: any): boolean
	if type(t) ~= "table" then return false end
	for _, k in ipairs({ "attempts", "successes", "totalTime", "failures" }) do
		if type(t[k]) ~= "number" or t[k] ~= t[k] then return false end -- NaN check
	end
	return t.attempts >= 0 and t.successes >= 0
end

function Memory.save(): boolean
	if not Config.Capabilities.HasWriteFile then return false end
	local ok, err = pcall(function()
		writefile(Config.TUNABLES.LearningSavePath, HttpService:JSONEncode({
			Routes = Memory.Routes, Packs = Memory.Packs, Methods = Memory.Methods,
			savedAt = os.time(),
		}))
	end)
	if not ok then warn("[PackAI] memory save failed: " .. tostring(err)) end
	return ok
end

function Memory.load(): boolean
	if not Config.Capabilities.HasReadFile then return false end
	local raw
	local ok = pcall(function() raw = readfile(Config.TUNABLES.LearningSavePath) end)
	if not ok or type(raw) ~= "string" then return false end
	local decoded
	ok = pcall(function() decoded = HttpService:JSONDecode(raw) end)
	if not ok or type(decoded) ~= "table" then
		warn("[PackAI] memory file corrupt — ignored")
		return false
	end
	for _, key in ipairs(SCHEMA_KEYS) do
		local section = decoded[key]
		if type(section) == "table" then
			for id, stats in pairs(section) do
				if validStats(stats) then
					Memory[key][id] = stats
				end
			end
		end
	end
	return true
end

function Memory.reset()
	table.clear(Memory.Routes) ; table.clear(Memory.Packs) ; table.clear(Memory.Methods)
	table.clear(Memory.Events)
	Memory.Session = { startedAt = os.clock(), deliveries = 0, failures = 0, recoveries = 0, navigationFailures = 0 }
	Memory.Dirty = false
end

-- Autosave hook: call Memory.tick() from the AI loop; writes at most every 30s.
local lastSave = 0
function Memory.tick()
	if Memory.Dirty and Config.TUNABLES.PersistLearning and os.clock() - lastSave > 30 then
		lastSave = os.clock()
		if Memory.save() then Memory.Dirty = false end
	end
end

return Memory
