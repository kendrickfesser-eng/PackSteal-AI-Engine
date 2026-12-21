--!strict
--[[
	InventoryDashboard/Logic/Mutations.luau
	Location: ReplicatedStorage/InventoryDashboard/Logic/Mutations (ModuleScript)
	Purpose: rarity / mutation / grade breakdown. Rarity and grade are never mixed.
]]

local function init(ctx: any)
	local Income = ctx.Income
	local Mutations = {}

	local function group(characters: { any }, field: string, unknownLabel: string)
		local buckets: { [string]: any } = {}
		local order: { string } = {}
		for _, character in ipairs(characters or {}) do
			local raw = character[field]
			local key = type(raw) == "string" and raw ~= "" and raw or unknownLabel
			local bucket = buckets[key]
			if not bucket then
				bucket = { Name = key, Count = 0, Equipped = 0, Income = 0, Known = 0, Characters = {} }
				buckets[key] = bucket
				order[#order + 1] = key
			end
			bucket.Count += 1
			if character.IsEquipped then bucket.Equipped += 1 end
			bucket.Characters[#bucket.Characters + 1] = character
			local income = Income.incomeOf(character)
			if income ~= nil then
				bucket.Income += income
				bucket.Known += 1
			end
		end
		local out: { any } = {}
		for _, key in ipairs(order) do out[#out + 1] = buckets[key] end
		table.sort(out, function(a, b)
			if a.Income ~= b.Income then return a.Income > b.Income end
			if a.Count ~= b.Count then return a.Count > b.Count end
			return tostring(a.Name) < tostring(b.Name)
		end)
		return out
	end

	function Mutations.byRarity(characters: { any })
		return group(characters, "Rarity", "Unknown rarity")
	end

	function Mutations.byMutation(characters: { any })
		return group(characters, "Mutation", "No mutation")
	end

	function Mutations.byGrade(characters: { any })
		return group(characters, "Grade", "No grade")
	end

	return Mutations
end

return init
