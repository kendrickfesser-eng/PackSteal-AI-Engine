--!strict
-- PackAI/HubUI.lua — PRESENTATION ONLY. Cosmetic script-hub window styled
-- after a dark "PRESETS" panel: sidebar logo, header row with Save Presets /
-- Customize Colors / Reset to Defaults / close, a grid of preset cards with
-- mini widgets, and accent color swatches. It owns NO engine logic: the AI
-- modules do not depend on it, and it never invokes remotes. Hook it up
-- optionally with HubUI.show() / HubUI.hide() / HubUI.toggle().

local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")
local TweenService = game:GetService("TweenService")

local LP = Players.LocalPlayer
local HubUI = {}

-- ============================================================
-- Theme / accent presets (colors sampled from the reference panel)
-- ============================================================
local ACCENTS = {
	{ name = "Lemon",     a = Color3.fromRGB(79, 124, 255), b = Color3.fromRGB(123, 97, 255) },
	{ name = "Midnight",  a = Color3.fromRGB(109, 93, 246), b = Color3.fromRGB(31, 138, 138) },
	{ name = "Crimson",   a = Color3.fromRGB(229, 72, 77),  b = Color3.fromRGB(122, 31, 43) },
	{ name = "Emerald",   a = Color3.fromRGB(34, 197, 94),  b = Color3.fromRGB(13, 148, 136) },
	{ name = "Softspace", a = Color3.fromRGB(168, 85, 247), b = Color3.fromRGB(236, 72, 153) },
	{ name = "Carbon",    a = Color3.fromRGB(251, 146, 60), b = Color3.fromRGB(194, 65, 12) },
}

local COLORS = {
	window = Color3.fromRGB(15, 15, 20),
	windowStroke = Color3.fromRGB(42, 42, 54),
	sidebar = Color3.fromRGB(19, 19, 26),
	cardTop = Color3.fromRGB(30, 27, 41),
	cardBottom = Color3.fromRGB(20, 20, 28),
	widget = Color3.fromRGB(34, 32, 46),
	widgetBtn = Color3.fromRGB(44, 42, 58),
	text = Color3.fromRGB(238, 238, 244),
	textDim = Color3.fromRGB(154, 157, 172),
	textFaint = Color3.fromRGB(110, 113, 128),
}

local currentAccent = 1
local gui: ScreenGui? = nil
local accentListeners: { (Color3, Color3) -> () } = {}

-- ============================================================
-- Instance helper
-- ============================================================
local function create(className: string, props: {[string]: any}, children: {Instance}?): Instance
	local inst = Instance.new(className)
	for k, v in pairs(props) do
		(inst :: any)[k] = v
	end
	if children then
		for _, child in ipairs(children) do child.Parent = inst end
	end
	return inst
end

local function label(props: {[string]: any}): TextLabel
	local defaults = {
		BackgroundTransparency = 1, Font = Enum.Font.Gotham, TextColor3 = COLORS.text,
		TextSize = 12, TextXAlignment = Enum.TextXAlignment.Left,
	}
	for k, v in pairs(defaults) do if props[k] == nil then props[k] = v end end
	return create("TextLabel", props) :: TextLabel
end

local function corner(radius: number): UICorner
	return create("UICorner", { CornerRadius = UDim.new(0, radius) }) :: UICorner
end

-- ============================================================
-- Build
-- ============================================================
function HubUI.show()
	if gui then gui:Destroy() ; gui = nil end
	table.clear(accentListeners)
	local pg = LP:FindFirstChildOfClass("PlayerGui") or LP:WaitForChild("PlayerGui")

	gui = create("ScreenGui", {
		Name = "PackHubUI", ResetOnSpawn = false, IgnoreGuiInset = true,
		DisplayOrder = 1000, Parent = pg,
	}) :: ScreenGui

	-- Root window --------------------------------------------------
	local root = create("Frame", {
		Name = "Root", Size = UDim2.fromOffset(720, 470),
		Position = UDim2.new(0.5, 0, 0.5, 0), AnchorPoint = Vector2.new(0.5, 0.5),
		BackgroundColor3 = COLORS.window, BorderSizePixel = 0, Parent = gui,
	}) :: Frame
	corner(14).Parent = root
	create("UIStroke", { Color = COLORS.windowStroke, Thickness = 1, Parent = root })
	create("UIScale", { Scale = 1, Parent = root })

	-- Sidebar ------------------------------------------------------
	local sidebar = create("Frame", {
		Name = "Sidebar", Size = UDim2.new(0, 56, 1, 0),
		BackgroundColor3 = COLORS.sidebar, BorderSizePixel = 0, Parent = root,
	}) :: Frame
	corner(14).Parent = sidebar

	local logo = create("Frame", {
		Name = "Logo", Size = UDim2.fromOffset(34, 34), Position = UDim2.new(0.5, 0, 0, 12),
		AnchorPoint = Vector2.new(0.5, 0), BackgroundColor3 = Color3.fromRGB(28, 28, 38),
		BorderSizePixel = 0, Parent = sidebar,
	}) :: Frame
	corner(10).Parent = logo
	local logoStroke = create("UIStroke", { Color = COLORS.windowStroke, Thickness = 1, Parent = logo })
	create("ImageLabel", {
		BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1),
		Image = "rbxassetid://3926307971", ImageRectOffset = Vector2.new(964, 204),
		ImageRectSize = Vector2.new(36, 36), ImageColor3 = COLORS.textDim, Parent = logo,
	})

	local navData = { { icon = true }, { icon = true }, { icon = true } }
	for i, item in ipairs(navData) do
		local nav = create("Frame", {
			Name = "Nav" .. i, Size = UDim2.fromOffset(28, 28), Position = UDim2.new(0.5, 0, 0, 66 + (i - 1) * 36),
			AnchorPoint = Vector2.new(0.5, 0), BackgroundColor3 = i == 1 and COLORS.widget or COLORS.sidebar,
			BorderSizePixel = 0, Parent = sidebar,
		}) :: Frame
		corner(8).Parent = nav
		create("Frame", {
			Size = UDim2.fromOffset(12, 12), Position = UDim2.new(0.5, 0, 0.5, 0),
			AnchorPoint = Vector2.new(0.5, 0.5), BackgroundColor3 = i == 1 and COLORS.text or COLORS.textFaint,
			BorderSizePixel = 0, Parent = nav,
			ZIndex = 2,
		}, { corner(3) })
	end

	-- Accent listener for the active nav dot
	local activeDot = sidebar:FindFirstChild("Nav1") and (sidebar:FindFirstChild("Nav1") :: Frame):FindFirstChildWhichIsA("Frame")
	if activeDot then
		accentListeners[#accentListeners + 1] = function(a: Color3)
			activeDot.BackgroundColor3 = a
		end
	end

	-- Header -------------------------------------------------------
	local header = create("Frame", {
		Name = "Header", Size = UDim2.new(1, -80, 0, 64),
		Position = UDim2.fromOffset(72, 10), BackgroundTransparency = 1, Parent = root,
	}) :: Frame
	label({
		Name = "Title", Text = "PRESETS", Font = Enum.Font.GothamBlack, TextSize = 21,
		Position = UDim2.fromOffset(2, 4), Parent = header,
	})
	label({
		Name = "Desc1", Text = "A saved theme is the colors, shape, and font. Customize colors", TextSize = 11,
		TextColor3 = COLORS.textFaint, Position = UDim2.fromOffset(2, 32), Parent = header,
	})
	label({
		Name = "Desc2", Text = "and how they fit you", TextSize = 11,
		TextColor3 = COLORS.textFaint, Position = UDim2.fromOffset(2, 46), Parent = header,
	})

	-- Top-right controls -------------------------------------------
	local controls = create("Frame", {
		Name = "Controls", Size = UDim2.new(0, 320, 0, 22),
		Position = UDim2.new(1, -336, 0, 14), BackgroundTransparency = 1, Parent = root,
	}) :: Frame
	create("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal, VerticalAlignment = Enum.VerticalAlignment.Center,
		HorizontalAlignment = Enum.HorizontalAlignment.Right, Padding = UDim.new(0, 14), Parent = controls,
	})

	local function headerButton(name: string, iconColor: Color3, onClick: (() -> ())?)
		local btn = create("TextButton", {
			Name = name, Text = name, Font = Enum.Font.GothamMedium, TextSize = 11,
			TextColor3 = COLORS.textDim, BackgroundTransparency = 1,
			AutoButtonColor = false, Parent = controls,
		}) :: TextButton
		create("Frame", { -- icon dot
			Size = UDim2.fromOffset(6, 6), Position = UDim2.new(0, -10, 0.5, 0),
			AnchorPoint = Vector2.new(0, 0.5), BackgroundColor3 = iconColor,
			BorderSizePixel = 0, Parent = btn, ZIndex = 2,
		}, { corner(3) })
		if onClick then
			btn.MouseButton1Click:Connect(onClick)
		end
		btn.MouseEnter:Connect(function() btn.TextColor3 = COLORS.text end)
		btn.MouseLeave:Connect(function() btn.TextColor3 = COLORS.textDim end)
		return btn
	end

	local dotA = ACCENTS[currentAccent].a
	headerButton("Save Presets", dotA, function() end)
	headerButton("Customize Colors", ACCENTS[currentAccent].b, function() end)
	headerButton("Reset to Defaults", COLORS.textFaint, function() HubUI.setAccent(1) end)
	local closeBtn = create("TextButton", {
		Name = "Close", Text = "✕", Font = Enum.Font.GothamBold, TextSize = 13,
		TextColor3 = COLORS.textDim, BackgroundTransparency = 1, Size = UDim2.fromOffset(20, 20),
		Position = UDim2.new(1, -26, 0, 14), AutoButtonColor = false, Parent = root,
	}) :: TextButton
	closeBtn.MouseButton1Click:Connect(function() HubUI.hide() end)

	-- Preset card grid ---------------------------------------------
	local grid = create("ScrollingFrame", {
		Name = "Grid", Size = UDim2.new(1, -88, 1, -92), Position = UDim2.fromOffset(72, 74),
		BackgroundTransparency = 1, BorderSizePixel = 0, ScrollBarThickness = 2,
		ScrollBarImageColor3 = COLORS.textFaint, CanvasSize = UDim2.new(0, 0, 0, 0),
		Parent = root,
	}) :: ScrollingFrame
	create("UIGridLayout", {
		CellSize = UDim2.fromOffset(200, 150), CellPadding = UDim2.fromOffset(14, 14),
		SortOrder = Enum.SortOrder.LayoutOrder, Parent = grid,
	})

	for i, preset in ipairs(ACCENTS) do
		HubUI.buildCard(grid, i, preset)
	end

	-- Dragging (header area) ---------------------------------------
	HubUI.makeDraggable(root, header, sidebar)

	return gui
end

-- ============================================================
-- Preset card
-- ============================================================
function HubUI.buildCard(grid: ScrollingFrame, index: number, preset: any)
	local selected = index == currentAccent
	local card = create("Frame", {
		Name = "Card_" .. preset.name, LayoutOrder = index,
		BackgroundColor3 = COLORS.cardBottom, BorderSizePixel = 0, Parent = grid,
	}) :: Frame
	corner(12).Parent = card
	local stroke = create("UIStroke", {
		Color = selected and preset.a or COLORS.windowStroke, Thickness = selected and 1.5 or 1, Parent = card,
	})
	create("UIGradient", {
		Color = ColorSequence.new(COLORS.cardTop, COLORS.cardBottom),
		Rotation = 90, Parent = card,
	})

	-- Notification widget (top): dot + "Delivery Update" + subtitle
	local dot = create("Frame", {
		Name = "Dot", Size = UDim2.fromOffset(8, 8), Position = UDim2.fromOffset(14, 16),
		BackgroundColor3 = preset.a, BorderSizePixel = 0, Parent = card,
	}) :: Frame
	corner(4).Parent = dot
	label({
		Text = "Delivery Update", Font = Enum.Font.GothamBold, TextSize = 13,
		Position = UDim2.fromOffset(30, 10), Parent = card,
	})
	label({
		Text = "Your order #10 is ready", TextSize = 10, TextColor3 = COLORS.textFaint,
		Position = UDim2.fromOffset(30, 28), Parent = card,
	})

	-- Mini widget: "Vehicle Menu" row + "Open Trunk" button
	local widget = create("Frame", {
		Name = "Widget", Size = UDim2.new(1, -24, 0, 46), Position = UDim2.fromOffset(12, 50),
		BackgroundColor3 = COLORS.widget, BorderSizePixel = 0, Parent = card,
	}) :: Frame
	corner(10).Parent = widget
	label({
		Text = "Vehicle Menu", Font = Enum.Font.GothamMedium, TextSize = 11,
		Position = UDim2.fromOffset(10, 6), Parent = widget,
	})
	local trunk = create("Frame", {
		Name = "Trunk", Size = UDim2.new(1, -20, 0, 18), Position = UDim2.fromOffset(10, 24),
		BackgroundColor3 = COLORS.widgetBtn, BorderSizePixel = 0, Parent = widget,
	}) :: Frame
	corner(8).Parent = trunk
	label({
		Text = "Open Trunk", TextSize = 10, TextColor3 = COLORS.textDim,
		Position = UDim2.fromOffset(8, 2), Parent = trunk,
	})

	-- Bottom-left: accent swatch pills + name
	local pillA = create("Frame", {
		Name = "PillA", Size = UDim2.fromOffset(12, 12), Position = UDim2.fromOffset(14, 118),
		BackgroundColor3 = preset.a, BorderSizePixel = 0, Parent = card,
	}) :: Frame
	corner(4).Parent = pillA
	local pillB = create("Frame", {
		Name = "PillB", Size = UDim2.fromOffset(12, 12), Position = UDim2.fromOffset(30, 118),
		BackgroundColor3 = preset.b, BorderSizePixel = 0, Parent = card,
	}) :: Frame
	corner(4).Parent = pillB
	label({
		Text = preset.name, TextSize = 10, TextColor3 = COLORS.textDim,
		Position = UDim2.fromOffset(48, 116), Parent = card,
	})

	-- Selected card shows a white "Return to Defaults" pill (as in reference)
	if selected then
		local reset = create("TextButton", {
			Name = "ReturnToDefaults", Text = "Return to Defaults", Font = Enum.Font.GothamMedium,
			TextSize = 10, TextColor3 = Color3.fromRGB(20, 20, 26), BackgroundColor3 = COLORS.text,
			Size = UDim2.fromOffset(96, 22), Position = UDim2.new(1, -106, 1, -32),
			AutoButtonColor = false, BorderSizePixel = 0, Parent = card,
		}) :: TextButton
		corner(8).Parent = reset
		reset.MouseButton1Click:Connect(function() HubUI.setAccent(1) end)
	end

	-- Clicking a card selects that accent
	card.InputBegan:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			HubUI.setAccent(index)
		end
	end)

	-- Keep stroke/dot in sync when accents change
	accentListeners[#accentListeners + 1] = function(a: Color3)
		stroke.Color = (index == currentAccent) and a or COLORS.windowStroke
		stroke.Thickness = (index == currentAccent) and 1.5 or 1
		dot.BackgroundColor3 = a
	end
end

-- ============================================================
-- Accent switching + helpers
-- ============================================================
function HubUI.setAccent(index: number)
	if not ACCENTS[index] then return end
	currentAccent = index
	local a, b = ACCENTS[index].a, ACCENTS[index].b
	for _, fn in ipairs(accentListeners) do
		pcall(fn, a, b)
	end
	-- retint header icon dots
	if gui then
		local controls = gui:FindFirstChild("Root") and (gui:FindFirstChild("Root") :: Frame):FindFirstChild("Controls")
		if controls then
			local i = 0
			for _, child in ipairs(controls:GetChildren()) do
				if child:IsA("TextButton") then
					local icon = child:FindFirstChildWhichIsA("Frame")
					if icon then
						i += 1
						local col = (i == 1 and a) or (i == 2 and b) or COLORS.textFaint
						TweenService:Create(icon, TweenInfo.new(0.2), { BackgroundColor3 = col }):Play()
					end
				end
			end
		end
	end
end

function HubUI.makeDraggable(root: Frame, ...: GuiObject)
	local dragging = false
	local dragStart, startPos
	local input = UserInputService
	for _, handle in ipairs({ ... }) do
		handle.InputBegan:Connect(function(io)
			if io.UserInputType == Enum.UserInputType.MouseButton1 or io.UserInputType == Enum.UserInputType.Touch then
				dragging = true
				dragStart = io.Position
				startPos = root.Position
			end
		end)
	end
	input.InputChanged:Connect(function(io)
		if dragging and (io.UserInputType == Enum.UserInputType.MouseMovement or io.UserInputType == Enum.UserInputType.Touch) then
			local delta = io.Position - (dragStart :: Vector3)
			root.Position = UDim2.new(
				startPos.X.Scale, startPos.X.Offset + delta.X,
				startPos.Y.Scale, startPos.Y.Offset + delta.Y)
		end
	end)
	input.InputEnded:Connect(function(io)
		if io.UserInputType == Enum.UserInputType.MouseButton1 or io.UserInputType == Enum.UserInputType.Touch then
			dragging = false
		end
	end)
end

function HubUI.hide()
	if gui then gui:Destroy() ; gui = nil end
end

function HubUI.toggle()
	if gui then HubUI.hide() else HubUI.show() end
end

function HubUI.currentAccentName(): string
	return ACCENTS[currentAccent].name
end

return HubUI
