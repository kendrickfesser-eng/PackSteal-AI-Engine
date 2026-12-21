--!strict
--[[
	InventoryDashboard/UI/Components.luau
	Location: ReplicatedStorage/InventoryDashboard/UI/Components (ModuleScript)
	Purpose: reusable constructors (labels, buttons, cards, chips, images, skeletons).
	         Every constructor returns the created instance — nothing duplicated per page.
]]

local function init(ctx: any)
	local Theme = ctx.Theme
	local Components = {}

	function Components.new(class: string, props: { [string]: any }?): any
		local obj = Instance.new(class)
		if props then
			for key, value in pairs(props) do
				(obj :: any)[key] = value
			end
		end
		return obj
	end

	function Components.corner(parent: Instance, radius: number): any
		local c = Instance.new("UICorner")
		c.CornerRadius = UDim.new(0, radius)
		c.Parent = parent
		return c
	end

	function Components.stroke(parent: Instance, colour: Color3, thickness: number?): any
		local s = Instance.new("UIStroke")
		s.Color = colour
		s.Thickness = thickness or 1
		s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
		s.Parent = parent
		return s
	end

	function Components.label(props: { [string]: any }): any
		local defaults: { [string]: any } = {
			BackgroundTransparency = 1,
			Font = Enum.Font.Gotham,
			TextSize = 12,
			TextColor3 = Theme.Text,
			TextXAlignment = Enum.TextXAlignment.Left,
			TextYAlignment = Enum.TextYAlignment.Center,
			RichText = false,
		}
		for key, value in pairs(props) do defaults[key] = value end
		return Components.new("TextLabel", defaults)
	end

	function Components.button(props: { [string]: any }): any
		local defaults: { [string]: any } = {
			BackgroundTransparency = 0,
			BorderSizePixel = 0,
			AutoButtonColor = false,
			BackgroundColor3 = Theme.Raised,
			Font = Enum.Font.GothamSemibold,
			TextSize = 11,
			TextColor3 = Theme.Text,
		}
		for key, value in pairs(props) do defaults[key] = value end
		local btn = Components.new("TextButton", defaults)
		Components.corner(btn, 8)
		return btn
	end

	function Components.pill(props: { [string]: any }): any
		local defaults: { [string]: any } = {
			BackgroundTransparency = 0,
			BorderSizePixel = 0,
			BackgroundColor3 = Theme.Raised,
			Font = Enum.Font.Code,
			TextSize = 10,
			TextColor3 = Theme.Muted,
		}
		for key, value in pairs(props) do defaults[key] = value end
		local lbl = Components.new("TextLabel", defaults)
		Components.corner(lbl, 6)
		return lbl
	end

	function Components.card(props: { [string]: any }): any
		local defaults: { [string]: any } = {
			BackgroundTransparency = 0,
			BorderSizePixel = 0,
			BackgroundColor3 = Theme.Card,
		}
		for key, value in pairs(props) do defaults[key] = value end
		local card = Components.new("Frame", defaults)
		Components.corner(card, 10)
		return card
	end

	function Components.statCard(parent: Instance, order: number, title: string): any
		local card = Components.card({
			Parent = parent, LayoutOrder = order,
			Size = UDim2.new(1, 0, 0, 46),
		})
		Components.label({
			Parent = card, Position = UDim2.fromOffset(12, 6),
			Size = UDim2.new(0.5, -12, 0, 14),
			Text = string.upper(title), TextSize = 10, Font = Enum.Font.Code,
			TextColor3 = Theme.Muted,
		})
		return Components.label({
			Parent = card, AnchorPoint = Vector2.new(1, 0),
			Position = UDim2.new(1, -12, 0, 4),
			Size = UDim2.new(0.5, -12, 0, 18),
			Text = "-", TextSize = 12, Font = Enum.Font.Code,
			TextXAlignment = Enum.TextXAlignment.Right,
			TextColor3 = Theme.Text,
		})
	end

	-- 1:1 artwork container with a placeholder letter + no stretching
	function Components.imageBox(parent: Instance, size: number): any
		local box = Components.new("ImageLabel", {
			Parent = parent,
			Size = UDim2.fromOffset(size, size),
			BackgroundTransparency = 0,
			BackgroundColor3 = Theme.Raised,
			BorderSizePixel = 0,
			Image = "",
			ScaleType = Enum.ScaleType.Fit,
		})
		Components.corner(box, 8)
		local fallback = Components.label({
			Parent = box, AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.fromScale(1, 1),
			Text = "", TextSize = math.floor(size * 0.42), Font = Enum.Font.GothamBold,
			TextXAlignment = Enum.TextXAlignment.Center,
			TextColor3 = Theme.Dim,
		})
		return box, fallback
	end

	function Components.skeleton(parent: Instance, height: number): any
		local card = Components.card({
			Parent = parent, Name = "Skeleton",
			Size = UDim2.new(1, 0, 0, height),
			BackgroundColor3 = Theme.Panel,
		})
		return card
	end

	function Components.scroller(props: { [string]: any }): any
		local defaults: { [string]: any } = {
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			ScrollingDirection = Enum.ScrollingDirection.Y,
			ScrollBarThickness = 3,
			ScrollBarImageColor3 = Theme.Dim,
			ScrollBarImageTransparency = 0.4,
			CanvasSize = UDim2.new(0, 0, 0, 0),
			AutomaticCanvasSize = Enum.AutomaticSize.Y,
			ClipsDescendants = true,
		}
		for key, value in pairs(props) do defaults[key] = value end
		return Components.new("ScrollingFrame", defaults)
	end

	return Components
end

return init
