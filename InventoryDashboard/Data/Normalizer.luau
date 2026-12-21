--!strict
--[[
	InventoryDashboard/Data/Normalizer.luau
	Location: ReplicatedStorage/InventoryDashboard/Data/Normalizer (ModuleScript)
	Purpose: turn any raw record into one predictable CharacterRecord + snapshots + snapshot diff.
	Dependencies: Shared/Types, Shared/Util (passed in as ctx).
]]

export type CharacterRecord = any
export type Snapshot = any

local function init(ctx: any)
	local Types = ctx.Types
	local Util = ctx.Util
	local Normalizer = {}

	function Normalizer.normalizeCharacter(raw: any, index: number, now: number): CharacterRecord?
		if type(raw) ~= "table" then return nil end
		local name = raw.Name
		if type(name) ~= "string" or name == "" then return nil end
		local id = raw.Id
		if type(id) ~= "string" or id == "" then
			id = "unit#" .. tostring(index) .. "|" .. name
		end
		local level: number? = nil
		if Util.isNonNegative(raw.Level) then level = math.floor(raw.Level) end
		local baseIncome: number? = nil
		if Util.isNonNegative(raw.BaseIncome) then baseIncome = raw.BaseIncome end
		local modified: number? = nil
		if Util.isNonNegative(raw.ModifiedIncome) then modified = raw.ModifiedIncome end
		if modified == nil and Util.isNonNegative(raw.Income) then modified = raw.Income end
		local image: string? = nil
		if type(raw.Image) == "string" and raw.Image ~= "" then image = raw.Image end
		local rarity: string? = nil
		if type(raw.Rarity) == "string" and raw.Rarity ~= "" then rarity = Util.trim(raw.Rarity, 24) end
		local mutation: string? = nil
		if type(raw.Mutation) == "string" and raw.Mutation ~= "" then mutation = Util.trim(raw.Mutation, 24) end
		local grade: string? = nil
		if type(raw.Grade) == "string" and raw.Grade ~= "" then grade = Util.trim(raw.Grade, 12) end
		return {
			Id = id,
			Name = Util.trim(name, 42),
			Image = image,
			Rarity = rarity,
			Mutation = mutation,
			Grade = grade,
			Level = level,
			BaseIncome = baseIncome,
			ModifiedIncome = modified,
			IsEquipped = raw.IsEquipped == true,
			LastUpdated = now,
			Slot = Util.isNonNegative(raw.Slot) and math.floor(raw.Slot) or index,
		}
	end

	function Normalizer.normalizeSnapshot(records: { any }, revision: number, source: string, now: number): Snapshot
		local out: { CharacterRecord } = {}
		local seen: { [string]: boolean } = {}
		for i, raw in ipairs(records or {}) do
			local rec = Normalizer.normalizeCharacter(raw, i, now)
			if rec then
				local id = rec.Id :: string
				if seen[id] then
					id = id .. "#" .. tostring(i)
					rec.Id = id
				end
				seen[id] = true
				if #out < (ctx.Config.Limits.Cards or 300) then
					table.insert(out, rec)
				end
			end
		end
		return {
			Characters = out,
			Revision = revision,
			RetrievedAt = now,
			Source = source,
		}
	end

	function Normalizer.diff(previous: Snapshot?, current: Snapshot)
		local result = { Added = {}, Removed = {}, Updated = {} }
		if not previous then return result end
		local before: { [string]: CharacterRecord } = {}
		for _, rec in ipairs(previous.Characters) do before[rec.Id] = rec end
		local after: { [string]: boolean } = {}
		for _, rec in ipairs(current.Characters) do
			after[rec.Id] = true
			local old = before[rec.Id]
			if not old then
				table.insert(result.Added, rec.Id)
			else
				local changed: { string } = {}
				for _, field in ipairs({ "Name", "Rarity", "Mutation", "Grade", "Level", "ModifiedIncome", "IsEquipped" }) do
					if old[field] ~= rec[field] then changed[#changed + 1] = field end
				end
				if #changed > 0 then
					result.Updated[#result.Updated + 1] = { Id = rec.Id, Fields = changed }
				end
			end
		end
		for _, rec in ipairs(previous.Characters) do
			if not after[rec.Id] then table.insert(result.Removed, rec.Id) end
		end
		return result
	end

	function Normalizer.isEmptyDiff(diff: any): boolean
		return #diff.Added == 0 and #diff.Removed == 0 and #diff.Updated == 0
	end

	return Normalizer
end

return init
