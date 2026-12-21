--!strict
--[[
	InventoryDashboard/Pages/Settings.luau
	Location: ReplicatedStorage/InventoryDashboard/Pages/Settings (ModuleScript)
	Purpose: data source + refresh info + what the game does and does not expose.
]]

local function init(ctx: any)
	local Theme = ctx.Theme
	local Components = ctx.Components
	local Config = ctx.Config
	local Cleaner = ctx.Cleaner
	local Settings = {}

	function Settings.new(parent: Instance, deps: any)
		local page = { Cleaner = Cleaner.new() }
		local root = Components.new("Frame", {
			Parent = parent, Name = "SettingsPage",
			Size = UDim2.new(1, 0, 1, 0), BackgroundTransparency = 1,
		})
		page.Root = root
		local scroller = Components.scroller({ Parent = root, Size = UDim2.new(1, 0, 1, 0) })
		local list = Components.new("UIListLayout", { Parent = scroller })
		list.Padding = UDim.new(0, 8)
		list.SortOrder = Enum.SortOrder.LayoutOrder
		local pad = Components.new("UIPadding", { Parent = scroller })
		pad.PaddingTop = UDim.new(0, 8)
		pad.PaddingBottom = UDim.new(0, 52)
		pad.PaddingLeft = UDim.new(0, 10)
		pad.PaddingRight = UDim.new(0, 10)

		local sourceCard = Components.card({ Parent = scroller, LayoutOrder = 1, Size = UDim2.new(1, 0, 0, 94) })
		Components.label({
			Parent = sourceCard, Position = UDim2.fromOffset(12, 8),
			Size = UDim2.new(1, -24, 0, 14), Text = "DATA SOURCE",
			TextSize = 10, Font = Enum.Font.Code, TextColor3 = Theme.Cyan,
		})
		local liveBtn = Components.button({
			Parent = sourceCard, Position = UDim2.fromOffset(12, 28), Size = UDim2.new(0.5, -16, 0, 26),
			Text = "Live · game UI",
		})
		local mockBtn = Components.button({
			Parent = sourceCard, Position = UDim2.new(0.5, 4, 0, 28), Size = UDim2.new(0.5, -16, 0, 26),
			Text = "Development mock",
		})
		local sourceNote = Components.label({
			Parent = sourceCard, Position = UDim2.fromOffset(12, 60),
			Size = UDim2.new(1, -24, 0, 28), TextWrapped = true, TextSize = 9,
			Text = "Mock data is labelled everywhere it appears and is never shown as live game data.",
			TextColor3 = Theme.Muted, TextYAlignment = Enum.TextYAlignment.Top,
		})
		liveBtn.Activated:Connect(function()
			if deps.SetSource then deps.SetSource("gameui") end
		end)
		mockBtn.Activated:Connect(function()
			if deps.SetSource then deps.SetSource("mock") end
		end)

		local infoCard = Components.card({ Parent = scroller, LayoutOrder = 2, Size = UDim2.new(1, 0, 0, 128) })
		Components.label({
			Parent = infoCard, Position = UDim2.fromOffset(12, 8),
			Size = UDim2.new(1, -24, 0, 14), Text = "WHAT THE GAME EXPOSES",
			TextSize = 10, Font = Enum.Font.Code, TextColor3 = Theme.Cyan,
		})
		Components.label({
			Parent = infoCard, Position = UDim2.fromOffset(12, 26),
			Size = UDim2.new(1, -24, 0, 94), TextWrapped = true, TextSize = 10,
			Text = "Verified: unit name, level (Lvl N), income per second (N ¥), artwork, rarity/mutation only when written on the card, equipped mark (✓).\nNot exposed: base income, grade, mutation multiplier, capacity.\nGrowing Packs: read from Workspace.Game.Packs models when the game spawns them.\nCash: read from the HUD label when it is on screen.",
			TextColor3 = Theme.Muted, TextYAlignment = Enum.TextYAlignment.Top,
		})

		local statusCard = Components.card({ Parent = scroller, LayoutOrder = 3, Size = UDim2.new(1, 0, 0, 84) })
		Components.label({
			Parent = statusCard, Position = UDim2.fromOffset(12, 8),
			Size = UDim2.new(1, -24, 0, 14), Text = "STATUS",
			TextSize = 10, Font = Enum.Font.Code, TextColor3 = Theme.Cyan,
		})
		local statusLabel = Components.label({
			Parent = statusCard, Position = UDim2.fromOffset(12, 26),
			Size = UDim2.new(1, -24, 0, 50), TextWrapped = true, Text = "-",
			TextSize = 10, Font = Enum.Font.Code, TextColor3 = Theme.Muted,
			TextYAlignment = Enum.TextYAlignment.Top,
		})

		function page.Render(state: any)
			local live = state.Source ~= "mock"
			liveBtn.BackgroundColor3 = live and Theme.Cyan or Theme.Raised
			liveBtn.TextColor3 = live and Theme.Bg or Theme.Muted
			mockBtn.BackgroundColor3 = (not live) and Theme.Amber or Theme.Raised
			mockBtn.TextColor3 = (not live) and Theme.Bg or Theme.Muted
			sourceNote.Text = state.Mock and Config.Provider.MockLabel
				or ("live reads the game's Units screen every %ds · source: %s"):format(Config.RefreshSeconds, tostring(state.Source or "-"))
			local lastErr = ctx.ErrorManager.last
			statusLabel.Text = table.concat({
				("version %s · refresh %ds"):format(Config.Version, Config.RefreshSeconds),
				("source %s · revision %d"):format(tostring(state.Source or "-"), tonumber(state.Revision) or 0),
				state.Error and ("error: " .. tostring(state.Error)) or "no errors",
				lastErr and ("last: %s.%s — %s"):format(lastErr.Module, lastErr.Operation, tostring(lastErr.Message)) or "clean",
			}, "\n")
		end

		function page.Destroy()
			page.Cleaner:Destroy()
			pcall(function() root:Destroy() end)
		end

		return page
	end

	return Settings
end

return init
