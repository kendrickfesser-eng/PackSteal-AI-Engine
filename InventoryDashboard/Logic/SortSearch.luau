--!strict
--[[
	InventoryDashboard/Logic/SortSearch.luau
	Location: ReplicatedStorage/InventoryDashboard/Logic/SortSearch (ModuleScript)
	Purpose: filter chips, search and sorting. Works on copies, never edits inventory.
]]

local function init(ctx: any)
	local Util = ctx.Util
	local Income = ctx.Income
	local Ranking = ctx.Ranking
	local SortSearch = {}

	local function inList(list: { string }?, value: string?): boolean
		if type(list) ~= "table" or #list == 0 then return true end
		if type(value) ~= "string" then return false end
		local lower = string.lower(value)
		for _, item in ipairs(list) do
			if string.lower(tostring(item)) == lower then return true end
		end
		return false
	end

	function SortSearch.filter(characters: { any }, filters: any, search: string): { any }
		local out: { any } = {}
		local active = type(filters) == "table" and filters or {}
		local query = Util.normalizeSearch(search)
		for _, character in ipairs(characters or {}) do
			local keep = true
			if active.Rarities and #active.Rarities > 0 and not inList(active.Rarities, character.Rarity) then keep = false end
			if keep and active.Mutations and #active.Mutations > 0 and not inList(active.Mutations, character.Mutation) then keep = false end
			if keep and active.Grades and #active.Grades > 0 and not inList(active.Grades, character.Grade) then keep = false end
			if keep and active.Equipped == "equipped" and not character.IsEquipped then keep = false end
			if keep and active.Equipped == "unequipped" and character.IsEquipped then keep = false end
			if keep and query ~= "" then
				local income = Income.incomeOf(character)
				local hay = string.lower(table.concat({
					tostring(character.Name or ""),
					tostring(character.Rarity or ""),
					tostring(character.Mutation or ""),
					tostring(character.Grade or ""),
					tostring(character.Level or ""),
					income and Util.formatNumber(income) or "",
					character.IsEquipped and "equipped" or "unequipped",
				}, " "))
				if not string.find(hay, query, 1, true) then keep = false end
			end
			if keep then out[#out + 1] = character end
		end
		return out
	end

	local function levelOf(character: any): number
		local level = character and character.Level
		if Util.isNonNegative(level) then return level end
		return -1
	end

	function SortSearch.sort(list: { any }, mode: string?): { any }
		local out: { any } = {}
		for i, character in ipairs(list or {}) do out[i] = character end
		local sortMode = mode or "income_desc"
		table.sort(out, function(a, b)
			if sortMode == "name_asc" or sortMode == "name_desc" then
				local na, nb = string.lower(tostring(a.Name or "")), string.lower(tostring(b.Name or ""))
				if na ~= nb then
					if sortMode == "name_asc" then return na < nb end
					return na > nb
				end
			elseif sortMode == "level_desc" then
				local la, lb = levelOf(a), levelOf(b)
				if la ~= lb then return la > lb end
			elseif sortMode == "rarity_desc" then
				local ra, rb = Ranking.rarityRank(a), Ranking.rarityRank(b)
				if ra ~= rb then return ra > rb end
			elseif sortMode == "equipped_first" then
				if a.IsEquipped ~= b.IsEquipped then return a.IsEquipped == true end
			elseif sortMode == "unequipped_first" then
				if a.IsEquipped ~= b.IsEquipped then return a.IsEquipped ~= true end
			end
			local ia, ib = Income.incomeOf(a), Income.incomeOf(b)
			if ia ~= ib then
				if ia == nil then return false end
				if ib == nil then return true end
				if sortMode == "income_asc" then return ia < ib end
				return ia > ib
			end
			if tostring(a.Name or "") ~= tostring(b.Name or "") then return tostring(a.Name or "") < tostring(b.Name or "") end
			return tostring(a.Id or "") < tostring(b.Id or "")
		end)
		return out
	end

	function SortSearch.query(state: any): { any }
		local filtered = SortSearch.filter(state.Characters, state.Filters, state.Search)
		return SortSearch.sort(filtered, state.SortMode)
	end

	return SortSearch
end

return init
