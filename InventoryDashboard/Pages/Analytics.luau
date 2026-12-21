--!strict
--[[
	InventoryDashboard/Pages/Analytics.luau
	Location: ReplicatedStorage/InventoryDashboard/Pages/Analytics (ModuleScript)
	Purpose: collections analytics — totals, averages, rarity / mutation / grade breakdown, duplicates.
]]

local function init(ctx: any)
	local Theme = ctx.Theme
	local Components = ctx.Components
	local Util = ctx.Util
	local Income = ctx.Income
	local Mutations = ctx.Mutations
	local Duplicates = ctx.Duplicates
	local Cleaner = ctx.Cleaner
	local Analytics = {}

	function Analytics.new(parent: Instance, deps: any)
		local page = { Cleaner = Cleaner.new() }
		local root = Components.new("Frame", {
			Parent = parent, Name = "AnalyticsPage",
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

		function page.Render(state: any)
			for child in ipairs(scroller:GetChildren()) do
				if child:IsA("Frame") then child:Destroy() end
			end
			local order = 0
			local function section(title: string, lines: { string })
				order += 1
				local height = 34 + math.max(#lines, 1) * 14
				local card = Components.card({ Parent = scroller, LayoutOrder = order, Size = UDim2.new(1, 0, 0, height) })
				Components.label({
					Parent = card, Position = UDim2.fromOffset(12, 6),
					Size = UDim2.new(1, -24, 0, 14), Text = title,
					TextSize = 10, Font = Enum.Font.Code, TextColor3 = Theme.Cyan,
				})
				for i, line in ipairs(lines) do
					Components.label({
						Parent = card, Position = UDim2.fromOffset(12, 22 + (i - 1) * 14),
						Size = UDim2.new(1, -24, 0, 12), Text = line,
						TextSize = 10, Font = Enum.Font.Code, TextColor3 = Theme.Text,
						TextTruncate = Enum.TextTruncate.AtEnd,
					})
				end
				if #lines == 0 then
					Components.label({
						Parent = card, Position = UDim2.fromOffset(12, 22),
						Size = UDim2.new(1, -24, 0, 12), Text = "no data",
						TextSize = 10, Font = Enum.Font.Code, TextColor3 = Theme.Muted,
					})
				end
			end

			local stats = state.Stats or {}
			local values: { number } = {}
			for _, character in ipairs(state.Characters) do
				local income = Income.incomeOf(character)
				if income ~= nil then values[#values + 1] = income end
			end
			table.sort(values)
			local median: number? = nil
			if #values > 0 then
				if #values % 2 == 1 then
					median = values[(#values + 1) / 2]
				else
					median = (values[#values / 2] + values[#values / 2 + 1]) / 2
				end
			end
			section("COLLECTION", {
				("total units: %d · readable income: %d"):format(stats.Total or 0, stats.Known or 0),
				("equipped: %d · unequipped: %d"):format(stats.Equipped or 0, stats.Unequipped or 0),
				("income/s of equipped units: %s"):format(stats.EquippedIncome and Util.formatNumber(stats.EquippedIncome) or "N/A"),
				("average income: %s/s"):format((stats.Known or 0) > 0 and Util.formatNumber((stats.KnownIncome or 0) / stats.Known) or "N/A"),
				("median income: %s/s"):format(median and Util.formatNumber(median) or "N/A"),
			})
			local function lines(groupList: { any }, unitLabel: string): { string }
				local out: { string } = {}
				for _, bucket in ipairs(groupList) do
					out[#out + 1] = ("%s · %d %s · %s/s"):format(
						Util.trim(tostring(bucket.Name), 18), bucket.Count, unitLabel,
						bucket.Known > 0 and Util.formatNumber(bucket.Income) or "N/A")
				end
				return out
			end
			section("RARITY", lines(Mutations.byRarity(state.Characters), "units"))
			section("MUTATION", lines(Mutations.byMutation(state.Characters), "units"))
			section("GRADE", lines(Mutations.byGrade(state.Characters), "units"))
			local dupLines: { string } = {}
			for _, group in ipairs(Duplicates.groupsByName(state.Characters)) do
				dupLines[#dupLines + 1] = ("%s ×%d · %s/s · equipped %d"):format(
					Util.trim(tostring(group.Name), 18), #group.Copies,
					group.CombinedIncome and Util.formatNumber(group.CombinedIncome) or "N/A", group.Equipped or 0)
			end
			section("DUPLICATES (same name — copies kept separate)", dupLines)
		end

		function page.Destroy()
			page.Cleaner:Destroy()
			pcall(function() root:Destroy() end)
		end

		return page
	end

	return Analytics
end

return init
