--!strict
--[[
	InventoryDashboard/Shared/Util.luau
	Location: ReplicatedStorage/InventoryDashboard/Shared/Util (ModuleScript)
	Purpose: pure helpers — number formatting / parsing, text normalising, small validators.
]]

local Util = {}

Util.SUFFIXES = {
	{ "Dc", 1e33 }, { "No", 1e30 }, { "Oc", 1e27 }, { "Sp", 1e24 }, { "Sx", 1e21 },
	{ "Qi", 1e18 }, { "Qa", 1e15 }, { "T", 1e12 }, { "B", 1e9 }, { "M", 1e6 },
	{ "K", 1e3 },
} :: { { string } }

function Util.formatNumber(value: number?): string
	if type(value) ~= "number" or value ~= value then return "N/A" end
	local sign = ""
	local v = value
	if v < 0 then sign = "-"; v = -v end
	for _, pair in ipairs(Util.SUFFIXES) do
		local mul = pair[2] :: number
		if v >= mul then
			local scaled = v / mul
			local text = string.format("%.1f", scaled)
			text = string.gsub(text, "%.0$", "")
			return sign .. text .. pair[1]
		end
	end
	if v >= 1000 then
		local text = string.format("%.0f", v)
		return sign .. (string.gsub(text:reverse(), "(%d%d%d)", "%1,"):reverse())
	end
	if v >= 100 then return sign .. string.format("%.0f", v) end
	return sign .. string.format("%.1f", v)
end

function Util.parseNumber(raw: any): number?
	if type(raw) == "number" then
		if raw == raw and raw ~= math.huge and raw ~= -math.huge then return raw end
		return nil
	end
	if type(raw) ~= "string" then return nil end
	local s = string.lower(raw)
	s = string.gsub(s, "%([^%)]*%)", "") -- "(x78)" / "(+18)" are not part of the number
	s = string.gsub(s, "%s+", "")
	s = string.gsub(s, "[^%w%.,%-]", "")
	-- 1,234,567 -> 1234567 (thousands), then 2,9 -> 2.9 (comma decimal)
	while true do
		local fixed = string.gsub(s, "(%d),(%d%d%d)", "%1%2")
		if fixed == s then break end
		s = fixed
	end
	s = string.gsub(s, "(%d),(%d)", "%1.%2")
	local digits, suffix = string.match(s, "^([%d]+%.?%d*)([a-z]*)")
	if not digits then return nil end
	local v = tonumber(digits)
	if not v then return nil end
	local sfx = suffix or ""
	if sfx ~= "" then
		for _, pair in ipairs(Util.SUFFIXES) do
			local tag = string.lower(pair[1])
			if string.sub(sfx, 1, #tag) == tag then
				return v * (pair[2] :: number)
			end
		end
		if sfx == "c" then return v end
		return v
	end
	return v
end

function Util.normalizeSearch(value: any): string
	if type(value) ~= "string" then return "" end
	local trimmed = string.match(value, "^%s*(.-)%s*$") or ""
	return string.lower(trimmed)
end

function Util.trim(value: any, limit: number?): string
	if type(value) ~= "string" then return "" end
	local s = string.match(value, "^%s*(.-)%s*$") or ""
	local max = limit or 60
	if #s > max then return string.sub(s, 1, max) end
	return s
end

function Util.isFinite(value: any): boolean
	return type(value) == "number" and value == value and value ~= math.huge and value ~= -math.huge
end

function Util.isNonNegative(value: any): boolean
	return Util.isFinite(value) and (value :: number) >= 0
end

function Util.now(): number
	return os.clock()
end

function Util.sameList(a: { string }, b: { string }): boolean
	if #a ~= #b then return false end
	for i = 1, #a do
		if a[i] ~= b[i] then return false end
	end
	return true
end

return Util
