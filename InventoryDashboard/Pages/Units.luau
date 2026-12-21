--!strict
--[[
	InventoryDashboard/Pages/Units.luau
	Location: ReplicatedStorage/InventoryDashboard/Pages/Units (ModuleScript)
	Purpose: the units page — search, sort, filter sheet, responsive card grid, skeletons,
	         one card per unit updated in place (cards are never rebuilt on every sync).
]]

local function init(ctx: any)
	local Theme = ctx.Theme
	local Components = ctx.Components
	local Util = ctx.Util
	local Income = ctx.Income
	local Layout = ctx.Layout
	local Types = ctx.Types
	local SortSearch = ctx.SortSearch
	local Cleaner = ctx.Cleaner
	local Units = {}

	function Units.new(parent: Instance, deps: any)
		local page = { Cleaner = Cleaner.new(), Cards = {} :: { [string]: any }, Skeleton = nil :: any?, FilterSheet = nil :: any? }
		local root = Components.new("Frame", {
			Parent = parent, Name = "UnitsPage",
			Size = UDim2.new(1, 0, 1, 0), BackgroundTransparency = 1,
		})
		page.Root = root

		-- search + sort row
		local top = Components.new("Frame", {
			Parent = root, Position = UDim2.fromOffset(8, 6),
			Size = UDim2.new(1, -16, 0, 30), BackgroundTransparency = 1,
		})
		local searchBox = Components.new("TextBox", {
			Parent = top, Position = UDim2.fromOffset(0, 2),
			Size = UDim2.new(1, -118, 0, 26),
			BackgroundTransparency = 0, BorderSizePixel = 0, BackgroundColor3 = Theme.Panel,
			Font = Enum.Font.Gotham, TextSize = 12, PlaceholderText = "Search units, rarity, mutation…",
			PlaceholderColor3 = Theme.Dim, ClearTextOnFocus = false, Text = "",
			TextColor3 = Theme.Text, TextXAlignment = Enum.TextXAlignment.Left,
		})
		Components.corner(searchBox, 8)
		Components.stroke(searchBox, Theme.Line, 1)
		local sortBtn = Components.button({
			Parent = top, AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -58, 0, 2),
			Size = UDim2.fromOffset(56, 26), Text = "Sort", TextSize = 10,
		})
		local filterBtn = Components.button({
			Parent = top, AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, 0, 0, 2),
			Size = UDim2.fromOffset(54, 26), Text = "Filter", TextSize = 10,
			BackgroundColor3 = Theme.Cyan, TextColor3 = Theme.Bg,
		})
		local countLabel = Components.label({
			Parent = root, Position = UDim2.fromOffset(12, 38),
			Size = UDim2.new(1, -24, 0, 14), Text = "loading…",
			TextSize = 10, Font = Enum.Font.Code, TextColor3 = Theme.Muted,
		})

		local scroller = Components.scroller({
			Parent = root, Position = UDim2.fromOffset(0, 54),
			Size = UDim2.new(1, 0, 1, -54),
		})
		local grid = Components.new("UIGridLayout", { Parent = scroller })
		grid.SortOrder = Enum.SortOrder.LayoutOrder
		grid.CellPadding = UDim2.fromOffset(ctx.Config.Card.Gap, ctx.Config.Card.Gap)
		grid.HorizontalAlignment = Enum.HorizontalAlignment.Center
		grid.FillDirection = Enum.FillDirection.Horizontal
		local pad = Components.new("UIPadding", { Parent = scroller })
		pad.PaddingTop = UDim.new(0, 6)
		pad.PaddingBottom = UDim.new(0, 52)
		page.Scroller = scroller
		page.Grid = grid

		local empty = Components.label({
			Parent = root, AnchorPoint = Vector2.new(0.5, 0),
			Position = UDim2.new(0.5, 0, 0, 110), Size = UDim2.new(1, -40, 0, 40),
			Text = "", TextWrapped = true, TextXAlignment = Enum.TextXAlignment.Center,
			TextColor3 = Theme.Muted, Visible = false,
		})
		page.Empty = empty

		page.FilterSheet = ctx.FilterSheet.new(root, function(filters: any)
			deps.Store:setFilters(filters)
		end)

		-- debounced search → store
		local lastSearch = ""
		searchBox:GetPropertyChangedSignal("Text"):Connect(function()
			local text = searchBox.Text
			if text == lastSearch then return end
			lastSearch = text
			page.Cleaner:Add(task.delay(ctx.Config.Search.DebounceSeconds, function()
				if searchBox.Text == text then deps.Store:setSearch(text) end
			end))
		end)
		page.Cleaner:Add(function()
			searchBox:Destroy()
		end)

		sortBtn.Activated:Connect(function()
			local state = deps.Store:GetState()
			local order = table.clone(Types.SORT_LABELS)
			-- find next sort mode after the current one
			local keys: { string } = {}
			for key in pairs(order) do keys[#keys + 1] = key end
			table.sort(keys)
			local nextMode = keys[1]
			for i, key in ipairs(keys) do
				if key == state.SortMode and keys[i + 1] then nextMode = keys[i + 1]; break end
			end
			deps.Store:setSort(nextMode)
		end)
		filterBtn.Activated:Connect(function()
			page.FilterSheet:open(deps.Store:GetState().Filters)
		end)

		local function buildCard(character: any): any
			local card = Components.new("TextButton", {
				Parent = scroller, Name = "UnitCard", LayoutOrder = 0,
				Size = UDim2.fromOffset(132, 124),
				BackgroundTransparency = 0, BorderSizePixel = 0, AutoButtonColor = false,
				BackgroundColor3 = Theme.Card, Text = "",
			})
			Components.corner(card, 10)
			local colour = Theme.rarityColour(character.Rarity)
			local border = Components.stroke(card, colour, 1.5)
			local image, fallback = Components.imageBox(card, 56)
			image.Position = UDim2.fromOffset(8, 8)
			fallback.Text = string.sub(tostring(character.Name or "?"), 1, 1)
			local nameLabel = Components.label({
				Parent = card, Position = UDim2.fromOffset(8, 68),
				Size = UDim2.new(1, -16, 0, 14), Text = tostring(character.Name or "-"),
				TextSize = 10, Font = Enum.Font.GothamSemibold,
				TextTruncate = Enum.TextTruncate.AtEnd, TextColor3 = Theme.Text,
			})
			local levelLabel = Components.label({
				Parent = card, Position = UDim2.fromOffset(8, 82),
				Size = UDim2.fromOffset(52, 12), Text = "-",
				TextSize = 9, Font = Enum.Font.Code, TextColor3 = Theme.Muted,
			})
			local incomeLabel = Components.label({
				Parent = card, AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -8, 0, 82),
				Size = UDim2.fromOffset(68, 12), Text = "-",
				TextSize = 9, Font = Enum.Font.Code, TextXAlignment = Enum.TextXAlignment.Right,
				TextColor3 = Theme.Green,
			})
			local tagRow = Components.new("Frame", {
				Parent = card, Position = UDim2.fromOffset(8, 98),
				Size = UDim2.new(1, -16, 0, 16), BackgroundTransparency = 1,
			})
			local mutationPill = Components.pill({
				Parent = tagRow, Position = UDim2.fromOffset(0, 1),
				Size = UDim2.fromOffset(56, 14), Text = "", Visible = false,
				BackgroundColor3 = Theme.Violet, TextColor3 = Theme.Bg, TextSize = 8,
				TextXAlignment = Enum.TextXAlignment.Center,
			})
			local equippedPill = Components.pill({
				Parent = tagRow, AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, 0, 0, 1),
				Size = UDim2.fromOffset(52, 14), Text = "EQUIPPED", Visible = false,
				BackgroundColor3 = Theme.Green, TextColor3 = Theme.Bg, TextSize = 8,
				TextXAlignment = Enum.TextXAlignment.Center,
			})
			card.Activated:Connect(function()
				deps.Store:setSelected(character.Id)
				if deps.OpenDetails then deps.OpenDetails(character.Id) end
			end)
			page.Cleaner:Add(function() card:Destroy() end)
			return {
				Card = card, Border = border, Image = image, Fallback = fallback,
				Name = nameLabel, Level = levelLabel, Income = incomeLabel,
				Mutation = mutationPill, Equipped = equippedPill, Id = character.Id,
			}
		end

		local function updateCard(entry: any, character: any, order: number)
			entry.Card.LayoutOrder = order
			local colour = Theme.rarityColour(character.Rarity)
			entry.Border.Color = colour
			entry.Name.Text = tostring(character.Name or "-")
			entry.Fallback.Text = string.sub(tostring(character.Name or "?"), 1, 1)
			if type(character.Image) == "string" and character.Image ~= "" then
				if entry.Image.Image ~= character.Image then entry.Image.Image = character.Image end
				entry.Fallback.Visible = false
			else
				entry.Image.Image = ""
				entry.Fallback.Visible = true
			end
			entry.Level.Text = character.Level and ("Lvl %d"):format(character.Level) or "Lvl N/A"
			local income = Income.incomeOf(character)
			entry.Income.Text = income and (Util.formatNumber(income) .. "/s") or "N/A"
			local mutation = character.Mutation
			entry.Mutation.Visible = type(mutation) == "string" and mutation ~= ""
			if entry.Mutation.Visible then entry.Mutation.Text = Util.trim(string.upper(tostring(mutation)), 9) end
			entry.Equipped.Visible = character.IsEquipped == true
			if entry.Equipped.Visible then
				entry.Mutation.Position = UDim2.fromOffset(0, 1)
			end
		end

		function page.Render(state: any)
			local width = page.Scroller.AbsoluteSize.X
			local columns, cardWidth = Layout.grid(width - 8, ctx.Config.Card.MinWidth, ctx.Config.Card.Gap)
			grid.CellSize = UDim2.fromOffset(math.floor(cardWidth), ctx.Config.Card.Height)
			local list = SortSearch.query(state)
			countLabel.Text = ("%d of %d units · %s"):format(#list, #state.Characters, tostring(Types.SORT_LABELS[state.SortMode] or state.SortMode))
			-- loading skeletons
			if state.IsLoading and #state.Characters == 0 then
				if not page.Skeleton then
					page.Skeleton = {}
					for i = 1, 6 do
						local card = Components.card({
							Parent = scroller, Name = "UnitSkeleton", LayoutOrder = i,
							Size = UDim2.fromOffset(math.floor(cardWidth), ctx.Config.Card.Height),
							BackgroundColor3 = Theme.Panel,
						})
						page.Skeleton[i] = card
					end
				end
			elseif page.Skeleton then
				for _, card in ipairs(page.Skeleton) do pcall(function() card:Destroy() end) end
				page.Skeleton = nil
			end
			local seen: { [string]: boolean } = {}
			for index, character in ipairs(list) do
				seen[character.Id] = true
				local entry = page.Cards[character.Id]
				if not entry then
					entry = buildCard(character)
					page.Cards[character.Id] = entry
				end
				updateCard(entry, character, index)
			end
			for id, entry in pairs(page.Cards) do
				if not seen[id] then
					pcall(function() entry.Card:Destroy() end)
					page.Cards[id] = nil
				end
			end
			empty.Visible = #list == 0 and not state.IsLoading
			if empty.Visible then
				if #state.Characters == 0 then
					empty.Text = state.Error and ("No units found — " .. tostring(state.Error)) or "No units yet — the game's Units screen fills this list every 2 seconds."
					empty.TextColor3 = state.Error and Theme.Amber or Theme.Muted
				else
					empty.Text = "Nothing matches your search or filters."
					empty.TextColor3 = Theme.Muted
				end
			end
		end

		function page.Destroy()
			page.Cleaner:Destroy()
			if page.FilterSheet then page.FilterSheet:Destroy() end
			pcall(function() root:Destroy() end)
		end

		return page
	end

	return Units
end

return init
