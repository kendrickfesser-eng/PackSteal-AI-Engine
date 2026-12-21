--!strict
--[[
	InventoryDashboard/Shared/ErrorManager.luau
	Location: ReplicatedStorage/InventoryDashboard/Shared/ErrorManager (ModuleScript)
	Purpose: one place where every module reports errors — kind, module, operation, context.
	         Detailed diagnostics go to the output; the user only sees short messages.
]]

local function init(ctx: any)
	local ErrorManager = { last = nil :: any?, count = 0, recent = {} :: { any } }

	function ErrorManager.report(moduleName: string, operation: string, err: any, context: any?): any
		local entry = {
			Module = tostring(moduleName),
			Operation = tostring(operation),
			Message = tostring(err),
			Context = context,
			At = os.clock(),
		}
		ErrorManager.last = entry
		ErrorManager.count += 1
		table.insert(ErrorManager.recent, entry)
		if #ErrorManager.recent > 30 then table.remove(ErrorManager.recent, 1) end
		warn(("[InventoryDashboard] %s.%s failed: %s"):format(entry.Module, entry.Operation, entry.Message))
		return entry
	end

	function ErrorManager.userMessage(kind: string, detail: string?): string
		if kind == "provider" then return "Sync failed — " .. tostring(detail or "game data unavailable") end
		if kind == "validation" then return "Some unit records were skipped (invalid data)." end
		if kind == "empty" then return "Nothing matches your search." end
		if kind == "image" then return "Character artwork could not be loaded." end
		if kind == "navigation" then return "That page is not available." end
		return tostring(detail or "Something went wrong.")
	end

	return ErrorManager
end

return init
