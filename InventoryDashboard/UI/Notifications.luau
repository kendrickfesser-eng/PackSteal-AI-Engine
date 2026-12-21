--!strict
--[[
	InventoryDashboard/UI/Notifications.luau
	Location: ReplicatedStorage/InventoryDashboard/UI/Notifications (ModuleScript)
	Purpose: compact toasts (sync ok / updated / failed / missing info / empty search).
	         They sit at the top of the window, never over the bottom navigation.
]]

local function init(ctx: any)
	local Theme = ctx.Theme
	local Components = ctx.Components
	local Notifications = {}

	function Notifications.new(parent: Instance)
		local self = { Parent = parent, Last = nil :: any?, Current = nil :: any?, Queue = {} :: { any } }
		local holder = Components.new("Frame", {
			Parent = parent, Name = "Notifications",
			AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, 40),
			Size = UDim2.new(1, -16, 0, 22), BackgroundTransparency = 1,
		})
		holder.ZIndex = 20
		self.Holder = holder

		function self:push(text: string, kind: string?)
			local tone = Theme.Cyan
			if kind == "ok" then tone = Theme.Green
			elseif kind == "warn" then tone = Theme.Amber
			elseif kind == "error" then tone = Theme.Red end
			local pill = Components.pill({
				Parent = holder, Name = "Toast",
				Size = UDim2.new(1, 0, 0, 22),
				BackgroundColor3 = Theme.Panel,
				Text = "  " .. tostring(text),
				TextXAlignment = Enum.TextXAlignment.Center,
				TextTruncate = Enum.TextTruncate.AtEnd,
				TextColor3 = tone,
			})
			Components.stroke(pill, tone, 1)
			pill.Visible = true
			self.Current = pill
			task.delay(2.6, function()
				if self.Current == pill then
					pcall(function() pill:Destroy() end)
					self.Current = nil
				end
			end)
			if self.Current ~= pill and pill.Parent == nil then
				-- replaced before it timed out
				return
			end
		end

		function self:Destroy()
			pcall(function() holder:Destroy() end)
			self.Current = nil
		end

		return self
	end

	return Notifications
end

return init
