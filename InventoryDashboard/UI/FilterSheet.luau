--!strict
--[[
	InventoryDashboard/UI/FilterSheet.luau
	Location: ReplicatedStorage/InventoryDashboard/UI/FilterSheet (ModuleScript)
	Purpose: mobile bottom-sheet with multi-select rarity / mutation / grade filters
	         plus equipped state. Apply · Clear · Cancel. Selection is kept when closed.
]]

local function init(ctx: any)
	local Theme = ctx.Theme
	local Components = ctx.Components
	local Types = ctx.Types
	local Cleaner = ctx.Cleaner
	local FilterSheet = {}

	function FilterSheet.new(parent: Instance, onApply: (any) -> ())
		local self = { Parent = parent, Draft = nil :: any?, Visible = false, Cleaner = Cleaner.new() }
		local overlay = Components.new("TextButton", {
			Parent = parent, Name = "FilterOverlay", Visible = false,
			Size = UDim2.new(1, 0, 1, 0),
			BackgroundTransparency = 0.45, BackgroundColor3 = Color3.new(0, 0, 0),
			BorderSizePixel = 0, AutoButtonColor = false, Text = "",
		})
		overlay.ZIndex = 30
		local sheet = Components.card({
			Parent = parent, Name = "FilterSheet", Visible = false,
			AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, 0, 1, 0),
			Size = UDim2.new(1, -12, 0, 0),
			AutomaticSize = Enum.AutomaticSize.Y,
			BackgroundColor3 = Theme.Panel,
		})
		sheet.ZIndex = 31
		local layout = Components.new("UIListLayout", { Parent = sheet })
		layout.SortOrder = Enum.SortOrder.LayoutOrder
		layout.Padding = UDim.new(0, 6)
		layout.HorizontalAlignment = Enum.HorizontalAlignment.Left
		local pad = Components.new("UIPadding", { Parent = sheet })
		pad.PaddingTop = UDim.new(0, 12)
		pad.PaddingBottom = UDim.new(0, 12)
		pad.PaddingLeft = UDim.new(0, 12)
		pad.PaddingRight = UDim.new(0, 12)

		self.Overlay = overlay
		self.Sheet = sheet

		local function copyFilters(src: any): any
			return {
				Rarities = table.clone(src.Rarities or {}),
				Mutations = table.clone(src.Mutations or {}),
				Grades = table.clone(src.Grades or {}),
				Equipped = src.Equipped or "",
			}
		end

		local function chipRow(title: string, options: { string }, field: string, order: number)
			Components.label({
				Parent = sheet, LayoutOrder = order,
				Size = UDim2.new(1, 0, 0, 14), Text = title,
				TextSize = 10, Font = Enum.Font.Code, TextColor3 = Theme.Muted,
			})
			local row = Components.new("Frame", {
				Parent = sheet, LayoutOrder = order + 1,
				Size = UDim2.new(1, 0, 0, 28), BackgroundTransparency = 1,
			})
			local list = Components.new("UIListLayout", { Parent = row })
			list.FillDirection = Enum.FillDirection.Horizontal
			list.Padding = UDim.new(0, 6)
			list.SortOrder = Enum.SortOrder.LayoutOrder
			for i, option in ipairs(options) do
				local chip = Components.button({
					Parent = row, LayoutOrder = i,
					Size = UDim2.fromOffset(74, 26),
					Text = option, TextSize = 9,
					BackgroundColor3 = Theme.Raised, TextColor3 = Theme.Muted,
				})
				chip.Activated:Connect(function()
					if not self.Draft then return end
					local bucket = self.Draft[field]
					local found = nil
					for index, item in ipairs(bucket) do
						if string.lower(item) == string.lower(option) then found = index; break end
					end
					if found then
						table.remove(bucket, found)
						chip.BackgroundColor3 = Theme.Raised
						chip.TextColor3 = Theme.Muted
					else
						table.insert(bucket, option)
						chip.BackgroundColor3 = Theme.Cyan
						chip.TextColor3 = Theme.Bg
					end
				end)
			end
		end

		chipRow("RARITY", Types.RARITY_ORDER, "Rarities", 1)
		chipRow("MUTATION", Types.MUTATIONS, "Mutations", 3)
		chipRow("GRADE", Types.GRADES, "Grades", 5)

		local equippedRow = Components.new("Frame", {
			Parent = sheet, LayoutOrder = 7, Size = UDim2.new(1, 0, 0, 28), BackgroundTransparency = 1,
		})
		local elems = { { "Any", "" }, { "Equipped", "equipped" }, { "Unequipped", "unequipped" } }
		for i, pair in ipairs(elems) do
			local chip = Components.button({
				Parent = equippedRow, Position = UDim2.fromOffset((i - 1) * 80, 1),
				Size = UDim2.fromOffset(76, 26), Text = pair[1], TextSize = 9,
				BackgroundColor3 = Theme.Raised, TextColor3 = Theme.Muted,
			})
			chip.Activated:Connect(function()
				if not self.Draft then return end
				self.Draft.Equipped = pair[2]
				for k, c in ipairs(equippedRow:GetChildren()) do
					if c:IsA("TextButton") then
						c.BackgroundColor3 = Theme.Raised
						c.TextColor3 = Theme.Muted
					end
				end
				chip.BackgroundColor3 = Theme.Cyan
				chip.TextColor3 = Theme.Bg
			end)
		end

		local actions = Components.new("Frame", {
			Parent = sheet, LayoutOrder = 8, Size = UDim2.new(1, 0, 0, 34), BackgroundTransparency = 1,
		})
		local applyBtn = Components.button({
			Parent = actions, Position = UDim2.fromOffset(0, 2), Size = UDim2.new(0.4, -4, 0, 30),
			Text = "Apply", BackgroundColor3 = Theme.Cyan, TextColor3 = Theme.Bg,
		})
		local clearBtn = Components.button({
			Parent = actions, Position = UDim2.new(0.4, 0, 0, 2), Size = UDim2.new(0.3, -4, 0, 30),
			Text = "Clear",
		})
		local cancelBtn = Components.button({
			Parent = actions, Position = UDim2.new(0.7, 0, 0, 2), Size = UDim2.new(0.3, 0, 0, 30),
			Text = "Cancel",
		})

		function self:open(filters: any)
			self.Draft = copyFilters(filters or {})
			overlay.Visible = true
			sheet.Visible = true
		end

		function self:close()
			overlay.Visible = false
			sheet.Visible = false
		end

		applyBtn.Activated:Connect(function()
			if self.Draft then onApply(self.Draft) end
			self:close()
		end)
		clearBtn.Activated:Connect(function()
			self.Draft = { Rarities = {}, Mutations = {}, Grades = {}, Equipped = "" }
			onApply(self.Draft)
			self:close()
		end)
		cancelBtn.Activated:Connect(function() self:close() end)
		overlay.Activated:Connect(function() self:close() end)

		function self:Destroy()
			self.Cleaner:Destroy()
			pcall(function() overlay:Destroy() end)
			pcall(function() sheet:Destroy() end)
		end

		return self
	end

	return FilterSheet
end

return init
