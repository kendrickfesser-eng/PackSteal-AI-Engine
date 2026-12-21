--!strict
--[[
	InventoryDashboard/Pages/Packs.luau
	Location: ReplicatedStorage/InventoryDashboard/Pages/Packs (ModuleScript)
	Purpose: Growing Packs page — reads only what the game really exposes
	         (rows found in Workspace.Game.Packs). No invented countdowns or progress.
]]

local function init(ctx: any)
	local Theme = ctx.Theme
	local Components = ctx.Components
	local Util = ctx.Util
	local Cleaner = ctx.Cleaner
	local Packs = {}

	function Packs.new(parent: Instance, deps: any)
		local page = { Cleaner = Cleaner.new(), Rows = {} :: { any } }
		local root = Components.new("Frame", {
			Parent = parent, Name = "PacksPage",
			Size = UDim2.new(1, 0, 1, 0), BackgroundTransparency = 1,
		})
		page.Root = root
		local header = Components.label({
			Parent = root, Position = UDim2.fromOffset(12, 6),
			Size = UDim2.new(1, -24, 0, 14), Text = "GROWING PACKS · from Workspace.Game.Packs",
			TextSize = 10, Font = Enum.Font.Code, TextColor3 = Theme.Muted,
		})
		page.Header = header
		local scroller = Components.scroller({ Parent = root, Position = UDim2.fromOffset(0, 24), Size = UDim2.new(1, 0, 1, -24) })
		local list = Components.new("UIListLayout", { Parent = scroller })
		list.Padding = UDim.new(0, 8)
		list.SortOrder = Enum.SortOrder.LayoutOrder
		local pad = Components.new("UIPadding", { Parent = scroller })
		pad.PaddingTop = UDim.new(0, 6)
		pad.PaddingBottom = UDim.new(0, 52)
		pad.PaddingLeft = UDim.new(0, 10)
		pad.PaddingRight = UDim.new(0, 10)
		page.Scroller = scroller

		function page.Render(state: any)
			local records = {}
			if deps.Provider and deps.Provider.readGrowingPacks then
				records = deps.Provider.readGrowingPacks() or {}
			end
			header.Text = ("GROWING PACKS · %d found in Workspace.Game.Packs"):format(#records)
			for _, row in ipairs(page.Rows) do pcall(function() row:Destroy() end) end
			page.Rows = {}
			if #records == 0 then
				local card = Components.card({ Parent = scroller, LayoutOrder = 1, Size = UDim2.new(1, 0, 0, 64) })
				Components.label({
					Parent = card, Position = UDim2.fromOffset(12, 8),
					Size = UDim2.new(1, -24, 0, 16), Text = "No growing packs in the world right now",
					TextSize = 12, Font = Enum.Font.GothamSemibold, TextColor3 = Theme.Text,
				})
				Components.label({
					Parent = card, Position = UDim2.fromOffset(12, 28),
					Size = UDim2.new(1, -24, 0, 30), TextWrapped = true, TextSize = 10,
					Text = "The hub reads the pack models the game spawns under Workspace.Game.Packs. Weight, growth and time only show when the game exposes them as attributes.",
					TextColor3 = Theme.Muted, TextYAlignment = Enum.TextYAlignment.Top,
				})
				page.Rows[1] = card
				return
			end
			for index, record in ipairs(records) do
				local ready = record.Ready == true
				local card = Components.card({ Parent = scroller, LayoutOrder = index, Size = UDim2.new(1, 0, 0, 74) })
				Components.stroke(card, ready and Theme.Green or Theme.Line, 1)
				Components.label({
					Parent = card, Position = UDim2.fromOffset(12, 8),
					Size = UDim2.new(1, -90, 0, 16), Text = Util.trim(tostring(record.Name or "Pack"), 26),
					TextSize = 12, Font = Enum.Font.GothamSemibold, TextColor3 = Theme.Text,
					TextTruncate = Enum.TextTruncate.AtEnd,
				})
				if ready then
					local pill = Components.pill({
						Parent = card, AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -10, 0, 8),
						Size = UDim2.fromOffset(64, 16), Text = "READY", TextSize = 9,
						BackgroundColor3 = Theme.Green, TextColor3 = Theme.Bg,
						TextXAlignment = Enum.TextXAlignment.Center,
					})
					page.Cleaner:Add(pill)
				end
				local bits: { string } = {}
				if record.Rarity then bits[#bits + 1] = tostring(record.Rarity) end
				if record.Mutation then bits[#bits + 1] = tostring(record.Mutation) end
				if record.Weight then bits[#bits + 1] = "weight " .. Util.formatNumber(record.Weight) end
				if record.Progress then bits[#bits + 1] = ("progress %d%%"):format(math.floor(record.Progress * 100 + 0.5)) end
				if record.TimeLeft then bits[#bits + 1] = ("%ds left"):format(math.floor(record.TimeLeft)) end
				if #bits == 0 then bits[1] = "no extra data exposed by the game" end
				Components.label({
					Parent = card, Position = UDim2.fromOffset(12, 28),
					Size = UDim2.new(1, -24, 0, 12), Text = table.concat(bits, " · "),
					TextSize = 10, Font = Enum.Font.Code, TextColor3 = Theme.Muted,
					TextTruncate = Enum.TextTruncate.AtEnd,
				})
				Components.label({
					Parent = card, Position = UDim2.fromOffset(12, 44),
					Size = UDim2.new(1, -24, 0, 20), Text = tostring(record.Path or "-"),
					TextSize = 9, Font = Enum.Font.Code, TextColor3 = Theme.Dim,
					TextTruncate = Enum.TextTruncate.AtEnd,
				})
				page.Rows[#page.Rows + 1] = card
			end
		end

		function page.Destroy()
			page.Cleaner:Destroy()
			pcall(function() root:Destroy() end)
		end

		return page
	end

	return Packs
end

return init
