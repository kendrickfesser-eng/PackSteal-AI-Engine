--!strict
--[[
	InventoryDashboard/Pages/IndexPage.luau
	Location: ReplicatedStorage/InventoryDashboard/Pages/IndexPage (ModuleScript)
	Purpose: Index progress — only shows numbers the game's Index screen really exposes.
]]

local function init(ctx: any)
	local Theme = ctx.Theme
	local Components = ctx.Components
	local Cleaner = ctx.Cleaner
	local IndexPage = {}

	function IndexPage.new(parent: Instance, deps: any)
		local page = { Cleaner = Cleaner.new() }
		local root = Components.new("Frame", {
			Parent = parent, Name = "IndexPage",
			Size = UDim2.new(1, 0, 1, 0), BackgroundTransparency = 1,
		})
		page.Root = root
		local scroller = Components.scroller({ Parent = root, Size = UDim2.new(1, 0, 1, 0) })
		local list = Components.new("UIListLayout", { Parent = scroller })
		list.Padding = UDim.new(0, 8)
		local pad = Components.new("UIPadding", { Parent = scroller })
		pad.PaddingTop = UDim.new(0, 8)
		pad.PaddingBottom = UDim.new(0, 52)
		pad.PaddingLeft = UDim.new(0, 10)
		pad.PaddingRight = UDim.new(0, 10)

		function page.Render(state: any)
			for child in ipairs(scroller:GetChildren()) do
				if child:IsA("Frame") then child:Destroy() end
			end
			local data = deps.Provider and deps.Provider.readIndex and deps.Provider.readIndex() or nil
			local card = Components.card({ Parent = scroller, LayoutOrder = 1, Size = UDim2.new(1, 0, 0, 92) })
			Components.label({
				Parent = card, Position = UDim2.fromOffset(12, 8),
				Size = UDim2.new(1, -24, 0, 14), Text = "INDEX PROGRESS",
				TextSize = 10, Font = Enum.Font.Code, TextColor3 = Theme.Cyan,
			})
			if data and data.Total and data.Total > 0 then
				local percent = math.clamp((data.Known or 0) / data.Total, 0, 1) * 100
				Components.label({
					Parent = card, Position = UDim2.fromOffset(12, 26),
					Size = UDim2.new(1, -24, 0, 16),
					Text = ("discovered %d / %d · %.1f%%"):format(data.Known or 0, data.Total, percent),
					TextSize = 13, Font = Enum.Font.GothamSemibold, TextColor3 = Theme.Text,
				})
				Components.label({
					Parent = card, Position = UDim2.fromOffset(12, 46),
					Size = UDim2.new(1, -24, 0, 12),
					Text = ("undiscovered %d · read from the game's Index screen"):format(math.max(0, data.Total - (data.Known or 0))),
					TextSize = 10, Font = Enum.Font.Code, TextColor3 = Theme.Muted,
				})
			else
				Components.label({
					Parent = card, Position = UDim2.fromOffset(12, 26),
					Size = UDim2.new(1, -24, 0, 58), TextWrapped = true,
					Text = "The Index numbers only exist while the game's INDEX screen is open. The hub reads its counter (x / y) and never claims a unit is discovered without that counter. Open INDEX once and it stays cached here.",
					TextSize = 11, TextColor3 = Theme.Muted, TextYAlignment = Enum.TextYAlignment.Top,
				})
			end
		end

		function page.Destroy()
			page.Cleaner:Destroy()
			pcall(function() root:Destroy() end)
		end

		return page
	end

	return IndexPage
end

return init
