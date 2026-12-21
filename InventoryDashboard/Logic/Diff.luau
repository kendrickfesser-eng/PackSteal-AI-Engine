--!strict
--[[
	InventoryDashboard/Logic/Diff.luau
	Location: ReplicatedStorage/InventoryDashboard/Logic/Diff (ModuleScript)
	Purpose: compare two inventory snapshots by character Id and report what really changed.
]]

local function init(ctx: any)
	local Normalizer = ctx.Normalizer
	local Diff = {}

	function Diff.compare(previous: any?, current: any)
		if not previous then
			return { Added = {}, Removed = {}, Updated = {} }
		end
		return Normalizer.diff(previous, current)
	end

	function Diff.describe(diff: any): string
		if not diff then return "no change" end
		local parts: { string } = {}
		if #diff.Added > 0 then parts[#parts + 1] = ("+%d new"):format(#diff.Added) end
		if #diff.Removed > 0 then parts[#parts + 1] = ("-%d gone"):format(#diff.Removed) end
		if #diff.Updated > 0 then parts[#parts + 1] = ("~%d changed"):format(#diff.Updated) end
		if #parts == 0 then return "no change" end
		return table.concat(parts, " · ")
	end

	return Diff
end

return init
