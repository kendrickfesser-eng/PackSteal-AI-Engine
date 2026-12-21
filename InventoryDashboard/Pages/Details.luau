--!strict
--[[
	InventoryDashboard/Pages/Details.luau
	Location: ReplicatedStorage/InventoryDashboard/Pages/Details (ModuleScript)
	Purpose: character inspection overlay — full record, artwork, rank and comparison.
]]

local function init(ctx: any)
	local Theme = ctx.Theme
	local Components = ctx.Components
	local Util = ctx.Util
	local Income = ctx.Income
	local Ranking = ctx.Ranking
	local Cleaner = ctx.Cleaner
	local Details = {}

	function Details.new(parent: Instance, deps: any)
		local page = { Cleaner = Cleaner.new(), Visible = false }
		local overlay = Components.new("TextButton", {
			Parent = parent, Name = "DetailsOverlay", Visible = false,
			Size = UDim2.new(1, 0, 1, 0), BackgroundTransparency = 0.5,
			BackgroundColor3 = Color3.new(0, 0, 0), BorderSizePixel = 0, AutoButtonColor = false, Text = "",
		})
		overlay.ZIndex = 25
		local panel = Components.card({
			Parent = parent, Name = "DetailsPanel", Visible = false,
			AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.new(0.5, 0, 0.5, 0),
			Size = UDim2.new(1, -20, 0, 0), AutomaticSize = Enum.AutomaticSize.Y,
			BackgroundColor3 = Theme.Panel,
		})
		panel.ZIndex = 26
		local layout = Components.new("UIListLayout", { Parent = panel })
		layout.Padding = UDim.new(0, 6)
		layout.SortOrder = Enum.SortOrder.LayoutOrder
		local pad = Components.new("UIPadding", { Parent = panel })
		pad.PaddingTop = UDim.new(0, 12)
		pad.PaddingBottom = UDim.new(0, 12)
		pad.PaddingLeft = UDim.new(0, 12)
		pad.PaddingRight = UDim.new(0, 12)

		local head = Components.new("Frame", {
			Parent = panel, LayoutOrder = 1, Size = UDim2.new(1, 0, 0, 76), BackgroundTransparency = 1,
		})
		local image, fallback = Components.imageBox(head, 64)
		image.Position = UDim2.fromOffset(0, 4)
		local nameLabel = Components.label({
			Parent = head, Position = UDim2.fromOffset(76, 6),
			Size = UDim2.new(1, -76, 0, 18), Text = "-",
			TextSize = 14, Font = Enum.Font.GothamBold, TextColor3 = Theme.Text,
			TextTruncate = Enum.TextTruncate.AtEnd,
		})
		local subLabel = Components.label({
			Parent = head, Position = UDim2.fromOffset(76, 26),
			Size = UDim2.new(1, -76, 0, 14), Text = "-",
			TextSize = 10, Font = Enum.Font.Code, TextColor3 = Theme.Muted,
			TextTruncate = Enum.TextTruncate.AtEnd,
		})
		local incomeLabel = Components.label({
			Parent = head, Position = UDim2.fromOffset(76, 44),
			Size = UDim2.new(1, -76, 0, 20), Text = "-",
			TextSize = 16, Font = Enum.Font.GothamBold, TextColor3 = Theme.Green,
			TextTruncate = Enum.TextTruncate.AtEnd,
		})
		local rows = {}
		local rowNames = {
			{ "rarity", "RARITY" }, { "mutation", "MUTATION" }, { "grade", "GRADE" },
			{ "level", "LEVEL" }, { "base", "BASE INCOME" }, { "equipped", "EQUIPPED" },
			{ "rank", "RANK BY INCOME" }, { "compare", "VS COLLECTION" },
		}
		for i, pair in ipairs(rowNames) do
			rows[pair[1]] = Components.statCard(panel, 1 + i, pair[2])
		end
		local backBtn = Components.button({
			Parent = panel, LayoutOrder = 20, Size = UDim2.new(1, 0, 0, 32),
			Text = "Back", BackgroundColor3 = Theme.Raised,
		})
		backBtn.Activated:Connect(function() page.Hide() end)
		overlay.Activated:Connect(function() page.Hide() end)

		function page.Show(id: string)
			local state = deps.Store:GetState()
			local character = nil
			local ranked = Ranking.ranked(state.Characters)
			local position = nil
			for i, item in ipairs(ranked) do
				if item.Id == id then character = item; position = i; break end
			end
			if not character then return end
			page.Visible = true
			overlay.Visible = true
			panel.Visible = true
			nameLabel.Text = tostring(character.Name or "-")
			subLabel.Text = ("%s · %s"):format(
				character.Rarity and string.upper(tostring(character.Rarity)) or "rarity N/A",
				character.Mutation and string.upper(tostring(character.Mutation)) or "no mutation")
			local income = Income.incomeOf(character)
			incomeLabel.Text = income and (Util.formatNumber(income) .. "/s") or "N/A"
			incomeLabel.TextColor3 = income and Theme.Green or Theme.Muted
			if type(character.Image) == "string" and character.Image ~= "" then
				image.Image = character.Image
				fallback.Visible = false
			else
				image.Image = ""
				fallback.Text = string.sub(tostring(character.Name or "?"), 1, 1)
				fallback.Visible = true
			end
			rows.rarity.Text = character.Rarity and tostring(character.Rarity) or "N/A"
			rows.mutation.Text = character.Mutation and tostring(character.Mutation) or "none"
			rows.grade.Text = character.Grade and tostring(character.Grade) or "N/A"
			rows.level.Text = character.Level and ("Lvl %d"):format(character.Level) or "N/A"
			rows.base.Text = character.BaseIncome and (Util.formatNumber(character.BaseIncome) .. "/s") or "N/A"
			rows.equipped.Text = character.IsEquipped and "YES" or "no"
			rows.rank.Text = position and ("#%d of %d"):format(position, #ranked) or "N/A"
			local best = Ranking.best(state.Characters)
			if best and best.Id ~= character.Id and income ~= nil then
				local bestIncome = Income.incomeOf(best)
				if bestIncome ~= nil then
					local diff = income - bestIncome
					rows.compare.Text = ("%s %s/s vs best"):format(diff >= 0 and "+" or "-", Util.formatNumber(math.abs(diff)))
				else
					rows.compare.Text = "best income unknown"
				end
			elseif best and best.Id == character.Id then
				rows.compare.Text = "the best unit you own"
			else
				rows.compare.Text = "N/A"
			end
		end

		function page.Hide()
			page.Visible = false
			overlay.Visible = false
			panel.Visible = false
		end

		function page.Destroy()
			page.Cleaner:Destroy()
			pcall(function() overlay:Destroy() end)
			pcall(function() panel:Destroy() end)
		end

		return page
	end

	return Details
end

return init
