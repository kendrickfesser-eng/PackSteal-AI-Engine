--!strict
--[[
	InventoryDashboard/Logic/Duplicates.luau
	Location: ReplicatedStorage/InventoryDashboard/Logic/Duplicates (ModuleScript)
	Purpose: duplicate detection by name + identity. Two copies of the same unit are
	         never merged when mutation / grade / level / income differ.
]]

local function init(ctx: any)
	local Income = ctx.Income
	local Util = ctx.Util
	local Duplicates = {}

	function Duplicates.signature(character: any): string
		local parts = {
			string.lower(tostring(character.Name or "")),
			string.lower(tostring(character.Mutation or "-")),
			string.lower(tostring(character.Grade or "-")),
			tostring(character.Level or "-"),
			tostring(Income.incomeOf(character) or "-"),
		}
		return table.concat(parts, "|")
	end

	function Duplicates.nameKey(character: any): string
		return string.lower(Util.trim(tostring(character.Name or ""), 64))
	end

	function Duplicates.groupsByName(characters: { any }): { any }
		local byName: { [string]: { Key: string, Name: string, Copies: { any }, CombinedIncome: number?, Equipped: number } } = {}
		local order: { string } = {}
		for _, character in ipairs(characters or {}) do
			local key = Duplicates.nameKey(character)
			if key ~= "" then
				local group = byName[key]
				if not group then
					group = { Key = key, Name = character.Name, Copies = {}, CombinedIncome = nil, Equipped = 0 }
					byName[key] = group
					order[#order + 1] = key
				end
				group.Copies[#group.Copies + 1] = character
				if character.IsEquipped then group.Equipped += 1 end
				local income = Income.incomeOf(character)
				if income ~= nil then
					group.CombinedIncome = (group.CombinedIncome or 0) + income
				end
			end
		end
		local out: { any } = {}
		for _, key in ipairs(order) do
			local group = byName[key]
			if #group.Copies > 1 then out[#out + 1] = group end
		end
		table.sort(out, function(a, b)
			if #a.Copies ~= #b.Copies then return #a.Copies > #b.Copies end
			return tostring(a.Name) < tostring(b.Name)
		end)
		return out
	end

	function Duplicates.identicalGroups(characters: { any }): { any }
		local bySig: { [string]: { Key: string, Name: string, Copies: { any }, CombinedIncome: number? } } = {}
		local order: { string } = {}
		for _, character in ipairs(characters or {}) do
			local sig = Duplicates.signature(character)
			local group = bySig[sig]
			if not group then
				group = { Key = sig, Name = character.Name, Copies = {}, CombinedIncome = nil }
				bySig[sig] = group
				order[#order + 1] = sig
			end
			group.Copies[#group.Copies + 1] = character
			local income = Income.incomeOf(character)
			if income ~= nil then
				group.CombinedIncome = (group.CombinedIncome or 0) + income
			end
		end
		local out: { any } = {}
		for _, key in ipairs(order) do
			local group = bySig[key]
			if #group.Copies > 1 then out[#out + 1] = group end
		end
		return out
	end

	return Duplicates
end

return init
