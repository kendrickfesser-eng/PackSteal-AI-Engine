--!strict
--[[
	InventoryDashboard/UI/Layout.luau
	Location: ReplicatedStorage/InventoryDashboard/UI/Layout (ModuleScript)
	Purpose: mobile-first layout maths — card grid columns from the real width, safe insets.
]]

local function init(ctx: any)
	local Config = ctx.Config
	local Layout = {}

	-- how many cards fit side by side and how wide each one is
	function Layout.grid(availableWidth: number, minCardWidth: number, gap: number)
		local width = math.max(availableWidth, 120)
		local minWidth = math.max(minCardWidth, 96)
		local columns = math.max(1, math.floor((width + gap) / (minWidth + gap)))
		local cardWidth = (width - gap * (columns - 1)) / columns
		return columns, cardWidth
	end

	function Layout.viewport(gui: any): (number, number)
		local width, height = 390, 700
		pcall(function()
			local cam = workspace.CurrentCamera
			local size = cam and cam.ViewportSize
			if size then
				width = math.max(size.X, 240)
				height = math.max(size.Y, 320)
			end
		end)
		return width, height
	end

	function Layout.windowSize(gui: any): UDim2
		local width, height = Layout.viewport(gui)
		local h = math.floor(height * 0.86)
		if h > 760 then h = 760 end
		if h < 380 then h = 380 end
		return UDim2.fromOffset(math.min(width, 1000), h)
	end

	function Layout.isCompact(width: number): boolean
		return width < 360
	end

	return Layout
end

return init
