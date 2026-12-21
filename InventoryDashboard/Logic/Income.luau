--!strict
--[[
	InventoryDashboard/Logic/Income.luau
	Location: ReplicatedStorage/InventoryDashboard/Logic/Income (ModuleScript)
	Purpose: every income calculation. Pure functions — never touches UI or game.
	         Missing income values are skipped, never treated as zero.
]]

local function init(ctx: any)
	local Util = ctx.Util
	local Income = {}

	function Income.incomeOf(character: any): number?
		if type(character) ~= "table" then return nil end
		local value = character.ModifiedIncome
		if Util.isNonNegative(value) then return value end
		return nil
	end

	function Income.calculateKnown(characters: { any })
		local total = 0
		local count = 0
		for _, character in ipairs(characters or {}) do
			local income = Income.incomeOf(character)
			if income ~= nil then
				total += income
				count += 1
			end
		end
		return total, count
	end

	function Income.equippedTotal(characters: { any })
		local total = 0
		local count = 0
		for _, character in ipairs(characters or {}) do
			if character.IsEquipped then
				local income = Income.incomeOf(character)
				if income ~= nil then
					total += income
					count += 1
				end
			end
		end
		return total, count
	end

	function Income.stats(characters: { any })
		local stats = {
			Total = #characters,
			Known = 0,
			Equipped = 0,
			Unequipped = 0,
			KnownIncome = 0,
			EquippedIncome = 0,
			BestId = nil :: string?,
			WorstId = nil :: string?,
			BestIncome = nil :: number?,
			WorstIncome = nil :: number?,
		}
		for _, character in ipairs(characters or {}) do
			if character.IsEquipped then
				stats.Equipped += 1
			else
				stats.Unequipped += 1
			end
			local income = Income.incomeOf(character)
			if income ~= nil then
				stats.Known += 1
				stats.KnownIncome += income
				if character.IsEquipped then stats.EquippedIncome += income end
				if stats.BestIncome == nil or income > stats.BestIncome then
					stats.BestIncome = income
					stats.BestId = character.Id
				end
				if stats.WorstIncome == nil or income < stats.WorstIncome then
					stats.WorstIncome = income
					stats.WorstId = character.Id
				end
			end
		end
		return stats
	end

	return Income
end

return init
