-- PackAI/VulnScan.lua — weakness / exploit-surface scanner (client-side).
-- Read-only: scan() walks what the client can see and reports things that may
-- be exploitable or worth probing:
--   * every remote in the game tree (RemoteEvent / RemoteFunction /
--     UnreliableRemoteEvent / Bindable*) with keyword hits and whether the
--     engine already knows it
--   * ProximityPrompts that are instant (HoldDuration ~ 0), no line-of-sight,
--     long range, or disabled
--   * ClickDetectors with long activation range
--   * attributes whose names look like luck / value / reward / owner / pack data
--   * world objects whose names look like free / reward / admin / vault spots
-- probeRemotes() is the only function that calls anything: it invokes each
-- RemoteFunction with no arguments (pcall) and records the answer. Firing
-- RemoteEvents is opt-in (opts.fireEvents = true) because unknown remotes
-- may have side effects.

local Config = require(script.Parent:WaitForChild("Config"))

local VulnScan = {}

VulnScan.lastReport = nil

local REMOTE_KEYWORDS = {
	"admin", "free", "reward", "claim", "give", "gift", "luck", "speed",
	"multiplier", "multiply", "hatch", "roll", "spin", "buy", "sell", "coin",
	"gem", "cash", "money", "win", "spawn", "steal", "grab", "pack", "force",
	"kick", "ban", "teleport", "tp", "drop", "vault", "chest", "bonus", "x2",
	"double", "daily",
}

local ATTR_KEYWORDS = {
	"luck", "multi", "value", "worth", "price", "coin", "gem", "cash", "gift",
	"reward", "admin", "owner", "pack", "tier", "rarity", "mutation", "weight",
	"slot", "level", "power", "rate", "bonus", "speed", "count",
}

local WORLD_KEYWORDS = {
	"admin", "free", "reward", "claim", "give", "gift", "vault", "chest",
	"safe", "coin", "gem", "cash", "shrine", "altar", "lever", "button",
	"portal", "shop", "spin", "wheel", "roll", "luck", "x2", "double",
	"bonus", "daily",
}

local function low(s)
	return tostring(s or ""):lower()
end

local function keywordsIn(text, words)
	local hits = {}
	local lt = low(text)
	for _, w in ipairs(words) do
		if lt:find(w, 1, true) then hits[#hits + 1] = w end
	end
	return hits
end

local function describeValue(v)
	if type(v) == "table" then
		local parts = {}
		local n = 0
		for k, val in pairs(v) do
			n = n + 1
			if n <= 8 then parts[#parts + 1] = tostring(k) .. "=" .. tostring(val) end
		end
		if n > 8 then parts[#parts + 1] = ("... (%d keys)"):format(n) end
		return "{" .. table.concat(parts, ", ") .. "}"
	end
	return tostring(v)
end

VulnScan.describe = describeValue

-- ------------------------------------------------------------
-- scan(): read-only sweep, nothing is invoked or fired.
-- ------------------------------------------------------------
function VulnScan.scan(opts)
	opts = opts or {}
	local t0 = os.clock()
	local limit = tonumber(opts.limit) or tonumber(Config.TUNABLES.DeepScanLimit) or 60000
	local known = Config.Capabilities.Remotes or {}
	local report = {
		at = os.date("%H:%M:%S"),
		remotes = {},
		prompts = {},
		clickDetectors = {},
		attributes = {},
		worldHits = {},
		flagged = {},
		counts = { scanned = 0, remotes = 0, prompts = 0, clickDetectors = 0, attributes = 0 },
		probes = nil,
	}

	local scanned = 0
	local okWalk, all = pcall(function() return game:GetDescendants() end)
	if not okWalk or type(all) ~= "table" then all = {} end

	for _, d in ipairs(all) do
		scanned = scanned + 1
		if scanned > limit then break end
		local cls = d.ClassName
		if cls == "RemoteEvent" or cls == "RemoteFunction"
			or cls == "UnreliableRemoteEvent" or cls == "BindableEvent" or cls == "BindableFunction" then
			local path = d:GetFullName()
			local hits = keywordsIn(path, REMOTE_KEYWORDS)
			local knownPath = known[path] ~= nil or known[path:gsub("^game%.", "")] ~= nil
			local entry = {
				instance = d,
				path = path,
				className = cls,
				known = knownPath,
				keywords = hits,
			}
			report.remotes[#report.remotes + 1] = entry
			report.counts.remotes = report.counts.remotes + 1
			if #hits > 0 and not knownPath then
				report.flagged[#report.flagged + 1] = {
					kind = "remote",
					path = path,
					detail = ("%s | keywords: %s | not used by the engine"):format(cls, table.concat(hits, ",")),
				}
			end
		elseif cls == "ProximityPrompt" then
			local hold = tonumber(d.HoldDuration) or 0
			local range = tonumber(d.MaxActivationDistance) or 0
			local los = d.RequiresLineOfSight
			local flags = {}
			if hold <= 0.05 then flags[#flags + 1] = "instant" end
			if los == false then flags[#flags + 1] = "noLOS" end
			if range >= 25 then flags[#flags + 1] = ("longRange:%d"):format(math.floor(range)) end
			if d.Enabled == false then flags[#flags + 1] = "disabled" end
			local text = tostring(d.ActionText or "") .. " " .. tostring(d.ObjectText or "")
			local entry = {
				path = d:GetFullName(),
				hold = hold, range = range, los = los, enabled = d.Enabled,
				text = text, flags = flags,
			}
			report.prompts[#report.prompts + 1] = entry
			report.counts.prompts = report.counts.prompts + 1
			if #flags > 0 then
				report.flagged[#report.flagged + 1] = {
					kind = "prompt",
					path = entry.path,
					detail = ("%s [%s]"):format(text:sub(1, 48), table.concat(flags, ", ")),
				}
			end
		elseif cls == "ClickDetector" then
			local range = tonumber(d.MaxActivationDistance) or 0
			local entry = {
				path = d:GetFullName(),
				range = range,
				flags = range >= 50 and { "longRange" } or {},
			}
			report.clickDetectors[#report.clickDetectors + 1] = entry
			report.counts.clickDetectors = report.counts.clickDetectors + 1
			if #entry.flags > 0 then
				report.flagged[#report.flagged + 1] = {
					kind = "clickDetector",
					path = entry.path,
					detail = ("longRange:%d"):format(math.floor(range)),
				}
			end
		end

		-- attributes on any instance
		if report.counts.attributes < 300 then
			local okA, attrs = pcall(function() return d:GetAttributes() end)
			if okA and type(attrs) == "table" then
				for k, v in pairs(attrs) do
					local hits = keywordsIn(tostring(k), ATTR_KEYWORDS)
					if #hits > 0 then
						report.attributes[#report.attributes + 1] = {
							path = d:GetFullName(), name = tostring(k), value = describeValue(v),
							keywords = hits,
						}
						report.counts.attributes = report.counts.attributes + 1
						if report.counts.attributes >= 300 then break end
					end
				end
			end
		end

		-- world objects with suspicious names
		if #report.worldHits < 100 and (d:IsA("BasePart") or d:IsA("Model") or d:IsA("ClickDetector")) then
			local hits = keywordsIn(d.Name, WORLD_KEYWORDS)
			if #hits > 0 then
				report.worldHits[#report.worldHits + 1] = {
					path = d:GetFullName(), className = cls, keywords = hits,
				}
			end
		end
	end

	report.counts.scanned = scanned
	report.elapsed = os.clock() - t0
	VulnScan.lastReport = report
	return report
end

-- ------------------------------------------------------------
-- probeRemotes(): invokes RemoteFunctions with NO arguments (pcall).
-- RemoteEvents are only fired when opts.fireEvents == true.
-- ------------------------------------------------------------
function VulnScan.probeRemotes(report, opts)
	opts = opts or {}
	report = report or VulnScan.lastReport or VulnScan.scan(opts)
	local probes = {}
	local maxProbes = tonumber(opts.maxProbes) or 60
	for _, r in ipairs(report.remotes or {}) do
		if #probes >= maxProbes then break end
		local inst = r.instance
		if inst and inst.Parent then
			local entry = { path = r.path, className = r.className, known = r.known }
			if r.className == "RemoteFunction" then
				local ok, res = pcall(function() return inst:InvokeServer() end)
				entry.method = "InvokeServer()"
				entry.ok = ok
				entry.result = ok and describeValue(res) or tostring(res)
			elseif r.className == "RemoteEvent" or r.className == "UnreliableRemoteEvent" then
				if opts.fireEvents == true and not r.known then
					local ok, err = pcall(function() inst:FireServer() end)
					entry.method = "FireServer()"
					entry.ok = ok
					entry.result = ok and "fired" or tostring(err)
				else
					entry.method = "FireServer()"
					entry.result = (r.known and "skipped (engine already uses it)") or "not fired (opts.fireEvents=false)"
				end
			else
				entry.method = "none"
			end
			probes[#probes + 1] = entry
		end
	end
	report.probes = probes
	return probes
end

-- ------------------------------------------------------------
-- summarize(): lines for the console / clipboard
-- ------------------------------------------------------------
function VulnScan.summarize(report)
	report = report or VulnScan.lastReport
	if not report then return "no vuln scan yet — press Vuln Scan" end
	local c = report.counts or {}
	local lines = {
		("VulnScan %s in %.2fs — scanned %d instances"):format(tostring(report.at), report.elapsed or 0, c.scanned or 0),
		("remotes=%d prompts=%d clickDetectors=%d attrs=%d worldHits=%d flagged=%d"):format(
			c.remotes or 0, c.prompts or 0, c.clickDetectors or 0, c.attributes or 0,
			#(report.worldHits or {}), #(report.flagged or {})),
		"-- FLAGGED --",
	}
	for i = 1, math.min(#(report.flagged or {}), 40) do
		local f = report.flagged[i]
		lines[#lines + 1] = ("  [%s] %s — %s"):format(tostring(f.kind), tostring(f.path), tostring(f.detail))
	end
	lines[#lines + 1] = "-- REMOTES --"
	for i = 1, math.min(#(report.remotes or {}), 80) do
		local r = report.remotes[i]
		local kw = #(r.keywords or {}) > 0 and (" kw=" .. table.concat(r.keywords, ",")) or ""
		lines[#lines + 1] = ("  %s %s%s%s"):format(
			tostring(r.className), tostring(r.path), r.known and " [known]" or "", kw)
	end
	lines[#lines + 1] = "-- WORLD HITS --"
	for i = 1, math.min(#(report.worldHits or {}), 30) do
		local w = report.worldHits[i]
		lines[#lines + 1] = ("  %s %s kw=%s"):format(
			tostring(w.className), tostring(w.path), table.concat(w.keywords or {}, ","))
	end
	lines[#lines + 1] = "-- ATTRIBUTE HITS --"
	for i = 1, math.min(#(report.attributes or {}), 30) do
		local a = report.attributes[i]
		lines[#lines + 1] = ("  %s.%s = %s"):format(tostring(a.path), tostring(a.name), tostring(a.value))
	end
	if report.probes then
		lines[#lines + 1] = "-- PROBES --"
		for i = 1, math.min(#report.probes, 60) do
			local p = report.probes[i]
			lines[#lines + 1] = ("  %s %s ok=%s -> %s"):format(
				tostring(p.method or "?"), tostring(p.path), tostring(p.ok), tostring(p.result))
		end
	end
	return table.concat(lines, "\n")
end

function VulnScan.copy(text)
	if type(text) ~= "string" or #text == 0 then return false end
	if type(setclipboard) == "function" and pcall(setclipboard, text) then return true end
	if type(writeclipboard) == "function" and pcall(writeclipboard, text) then return true end
	if Delta and type(Delta.setclipboard) == "function" and pcall(Delta.setclipboard, text) then return true end
	return false
end

-- run(): scan (+ optional probe) + summarize + copy.
function VulnScan.run(opts)
	opts = opts or {}
	local report = VulnScan.scan(opts)
	if opts.probe then VulnScan.probeRemotes(report, opts) end
	local text = VulnScan.summarize(report)
	if opts.copy then report.copied = VulnScan.copy(text) end
	report.text = text
	return report, text
end

return VulnScan
