--!strict
--[[
	InventoryDashboard/Logic/Ranking.luau
	Location: ReplicatedStorage/InventoryDashboard/Logic/Ranking (ModuleScript)
	Purpose: best / worst / ranked lists from validated income values.
]]

local function init(ctx: any)
	local Income = ctx.Income
	local Ranking = {}

	function Ranking.best(characters: { any }): any?
		local best: any? = nil
		for _, character in ipairs(characters or {}) do
			local income = Income.incomeOf(character)
			if income ~= nil then
				local bestIncome = best and Income.incomeOf(best) or nil
				if best == nil or bestIncome == nil or income > bestIncome then
					best = character
				end
			end
		end
		return best
	end

	function Ranking.worst(characters: { any }): any?
		local worst: any? = nil
		for _, character in ipairs(characters or {}) do
			local income = Income.incomeOf(character)
			if income ~= nil then
				local worstIncome = worst and Income.incomeOf(worst) or nil
				if worst == nil or worstIncome == nil or income < worstIncome then
					worst = character
				end
			end
		end
		return worst
	end

	function Ranking.rarityRank(character: any): number
		local rarity = character and character.Rarity
		if type(rarity) ~= "string" then return 0 end
		for index, name in ipairs(ctx.Types.RARITY_ORDER) do
			if string.lower(name) == string.lower(rarity) then
				return #ctx.Types.RARITY_ORDER - index + 1
			end
		end
		return 0
	end

	-- sorted copy, never mutates the inventory
	function Ranking.ranked(characters: { any }, onlyEquipped: boolean?): { any }
		local list: { any } = {}
		for _, character in ipairs(characters or {}) do
			if not onlyEquipped or character.IsEquipped then
				list[#list + 1] = character
			end
		end
		table.sort(list, function(a, b)
			local ia, ib = Income.incomeOf(a), Income.incomeOf(b)
			if ia ~= nil and ib ~= nil and ia ~= ib then return ia > ib end
			if (ia == nil) ~= (ib == nil) then return ia ~= nil end
			if a.Name ~= b.Name then return a.Name < b.Name end
			return tostring(a.Id) < tostring(b.Id)
		end)
		return list
	end

	return Ranking
end

return init
