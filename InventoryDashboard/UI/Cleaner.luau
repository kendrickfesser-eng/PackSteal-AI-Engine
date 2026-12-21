--!strict
--[[
	InventoryDashboard/UI/Cleaner.luau
	Location: ReplicatedStorage/InventoryDashboard/UI/Cleaner (ModuleScript)
	Purpose: every page / overlay tracks its connections, instances and tweens here
	         so nothing keeps running after the page is left.
]]

local function init(ctx: any)
	local Cleaner = {}
	Cleaner.__index = Cleaner

	function Cleaner.new()
		return setmetatable({ Tasks = {} :: { any }, Destroyed = false }, Cleaner)
	end

	function Cleaner:Add(task: any)
		if self.Destroyed then
			Cleaner.safeDestroy(task, ctx)
			return task
		end
		table.insert(self.Tasks, task)
		return task
	end

	function Cleaner.safeDestroy(item: any, context: any)
		if typeof(item) == "RBXScriptConnection" then
			pcall(function() item:Disconnect() end)
		elseif typeof(item) == "Instance" then
			pcall(function() item:Destroy() end)
		elseif type(item) == "function" then
			local ok, err = pcall(item)
			if not ok and context and context.ErrorManager then
				context.ErrorManager.report("Cleaner", "cleanup", err)
			end
		elseif typeof(item) == "thread" then
			pcall(function() task.cancel(item) end)
		end
	end

	function Cleaner:Destroy()
		if self.Destroyed then return end
		self.Destroyed = true
		for index = #self.Tasks, 1, -1 do
			Cleaner.safeDestroy(self.Tasks[index], ctx)
		end
		table.clear(self.Tasks)
	end

	return Cleaner
end

return init
