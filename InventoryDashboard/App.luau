--!strict
--[[
	InventoryDashboard/App.luau
	Location: ReplicatedStorage/InventoryDashboard/App (ModuleScript)
	Purpose: the application bootstrap: module wiring, window, navigation, 2s sync,
	         snapshot diff, rendering control and cleanup.
	Dependencies: every module in Shared / Data / Logic / State / UI / Pages.
]]

local function init(ctx: any)
	local Players = ctx.Players
	local Config = ctx.Config
	local Theme = ctx.Theme
	local Util = ctx.Util
	local Components = ctx.Components
	local Layout = ctx.Layout
	local Cleaner = ctx.Cleaner
	local Provider = ctx.Provider
	local Normalizer = ctx.Normalizer
	local Store = ctx.Store
	local Income = ctx.Income
	local Diff = ctx.Diff
	local ErrorManager = ctx.ErrorManager
	local Notifications = ctx.Notifications

	local App = {}
	App.__index = App

	function App.new(options: any?)
		local opts = options or {}
		local self = setmetatable({}, App)
		self.Cleaner = Cleaner.new()
		self.Destroyed = false
		self.Pages = {}
		self.PageKey = nil
		self.Store = Store.new()
		self.LastSnapshot = nil
		self.LastDiffText = nil
		self.Provider = nil
		self.UnsubscribeStore = nil
		self.UnsubscribeProvider = nil
		self.Source = opts.Source or Config.Provider.Kind
		self.Embedded = opts.Embedded == true
		self.Parent = opts.Parent
		self.Notifications = Notifications.new(nil)
		return self
	end

	function App:buildUI()
		local window: any
		if self.Embedded then
			if not self.Parent then return end
			window = Components.new("Frame", {
				Parent = self.Parent, Name = "Window",
				Size = UDim2.new(1, 0, 1, 0), BackgroundColor3 = Theme.Bg,
				BorderSizePixel = 0, ClipsDescendants = true, BackgroundTransparency = 0,
			})
			self.TopH = 30
			self.NavH = 36
			self.Window = window
			self.Cleaner:Add(function() if window.Parent ~= nil then window:Destroy() end end)
		else
			local playerGui = nil
			local lp = Players.LocalPlayer
			if lp then
				local ok, pg = pcall(function() return lp:FindFirstChild("PlayerGui") end)
				if ok then playerGui = pg end
			end
			local gui = Components.new("ScreenGui", {
				Name = "InventoryDashboard",
				ResetOnSpawn = false,
				IgnoreGuiInset = true,
				DisplayOrder = 1000003,
				Enabled = true,
			})
			pcall(function() gui.Parent = playerGui end)
			if gui.Parent == nil then
				pcall(function() gui.Parent = ctx.CoreGui end)
			end
			ctx.Screen = gui
			self.Screen = gui
			self.Cleaner:Add(gui)

			local size = Layout.windowSize(gui)
			window = Components.new("Frame", {
				Parent = gui, Name = "Window",
				AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.new(0.5, 0, 0.5, 0),
				Size = size, BackgroundColor3 = Theme.Bg, BorderSizePixel = 0,
				ClipsDescendants = true,
			})
			Components.corner(window, 16)
			Components.stroke(window, Theme.Line, 1)
			self.TopH = Config.Window.TopBar
			self.NavH = Config.Window.BottomNav
			self.Window = window
			self.Cleaner:Add(function() window:Destroy() end)
		end

		local top = Components.new("Frame", {
			Parent = window, Name = "TopBar",
			Size = UDim2.new(1, 0, 0, self.TopH),
			BackgroundTransparency = 1,
		})
		local logo = Components.new("Frame", {
			Parent = top, Position = UDim2.fromOffset(10, 8), Size = UDim2.fromOffset(24, 24),
			BackgroundTransparency = 0, BorderSizePixel = 0, BackgroundColor3 = Theme.Cyan,
		})
		Components.corner(logo, 8)
		Components.label({
			Parent = logo, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.fromScale(1, 1), Text = "U", TextSize = 12, Font = Enum.Font.GothamBold,
			TextColor3 = Theme.Bg, TextXAlignment = Enum.TextXAlignment.Center,
		})
		Components.label({
			Parent = top, Position = UDim2.fromOffset(42, 12), Size = UDim2.fromOffset(180, 16),
			Text = Config.Title, TextSize = 12, Font = Enum.Font.GothamBold, TextColor3 = Theme.Text,
		})
		self.StatusPill = Components.pill({
			Parent = top, AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -46, 0.5, 0),
			Size = UDim2.fromOffset(78, 20), Text = "SYNCING…",
			TextXAlignment = Enum.TextXAlignment.Center,
		})
		local closeBtn = Components.button({
			Parent = top, AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -8, 0.5, 0),
			Size = UDim2.fromOffset(30, 26), Text = "×", TextSize = 16,
			BackgroundTransparency = 1, TextColor3 = Theme.Muted,
		})
		closeBtn.Activated:Connect(function()
			if not self.Embedded then self:setVisible(false) end
		end)
		if not self.Embedded then
			self.Bubble = Components.button({
				Parent = gui, Name = "Bubble", Visible = false,
				Position = UDim2.fromOffset(8, 8), Size = UDim2.fromOffset(96, 32),
				Text = "UNITS", BackgroundColor3 = Theme.Panel, TextColor3 = Theme.Cyan,
			})
			Components.stroke(self.Bubble, Theme.Cyan, 1)
			self.Bubble.Activated:Connect(function() self:setVisible(true) end)
			self.Cleaner:Add(self.Bubble)
		end

		-- page container + bottom navigation
		local navHeight = self.NavH
		self.PageHolder = Components.new("Frame", {
			Parent = window, Name = "PageHolder",
			Position = UDim2.fromOffset(0, self.TopH),
			Size = UDim2.new(1, 0, 1, -(self.TopH + navHeight)),
			BackgroundTransparency = 1,
		})
		local nav = Components.new("Frame", {
			Parent = window, Name = "BottomNav",
			AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, 0, 1, 0),
			Size = UDim2.new(1, -12, 0, navHeight - 6),
			BackgroundTransparency = 0, BorderSizePixel = 0, BackgroundColor3 = Theme.Panel,
		})
		Components.corner(nav, 12)
		Components.stroke(nav, Theme.Line, 1)
		self.Nav = nav
		self.Cleaner:Add(nav)

		self.Notifications = Notifications.new(window)

		-- navigation state machine
		self.NavButtons = {}
		local pages = Config.Pages
		for i, def in ipairs(pages) do
			local btn = Components.button({
				Parent = nav, Name = "Nav_" .. def.Id, LayoutOrder = i,
				Position = UDim2.new((i - 1) / #pages, 4, 0, 4),
				Size = UDim2.new(1 / #pages, -8, 1, -8),
				Text = def.Glyph .. " " .. def.Label, TextSize = 9,
				BackgroundColor3 = Theme.Card, TextColor3 = Theme.Muted,
			})
			btn.Activated:Connect(function() self:go(def.Id) end)
			self.NavButtons[def.Id] = btn
			self.Cleaner:Add(btn)
		end

		-- pages (built lazily, kept alive so state is preserved)
		local pageDeps = {
			Store = self.Store,
			Provider = self.Provider,
			OpenDetails = function(id: string) self:showDetails(id) end,
			LastChanges = nil,
		}
		self.PageDeps = pageDeps
		local defs = {
			{ Id = "Overview", Module = ctx.PageOverview },
			{ Id = "Units", Module = ctx.PageUnits },
			{ Id = "Packs", Module = ctx.PagePacks },
			{ Id = "Analytics", Module = ctx.PageAnalytics },
			{ Id = "Index", Module = ctx.PageIndex },
			{ Id = "Settings", Module = ctx.PageSettings },
		}
		for _, def in ipairs(defs) do
			local ok, page = pcall(def.Module.new, self.PageHolder, pageDeps)
			if ok and page then
				page.Root.Visible = false
				self.Pages[def.Id] = page
				self.Cleaner:Add(function() page.Destroy() end)
			else
				ErrorManager.report("App", "page " .. def.Id, page)
			end
		end
		local okD, details = pcall(ctx.PageDetails.new, self.PageHolder, pageDeps)
		if okD and details then
			self.Details = details
			self.Cleaner:Add(function() details.Destroy() end)
		end
	end

		function App:setVisible(visible: boolean)
			if self.Embedded then return end
			if self.Window then self.Window.Visible = visible end
			if self.Bubble then self.Bubble.Visible = not visible end
		end

	function App:showDetails(id: string)
		if self.Details then self.Details.Show(id) end
	end

	function App:go(pageId: string)
		if self.Destroyed then return end
		local pages = Config.Pages
		local valid = false
		for _, def in ipairs(pages) do
			if def.Id == pageId then valid = true; break end
		end
		if not valid then
			self.Notifications:push("That page is not available.", "warn")
			return
		end
		if self.PageKey == pageId then return end
		self.PageKey = pageId
		for id, page in pairs(self.Pages) do
			page.Root.Visible = id == pageId
		end
		for id, btn in pairs(self.NavButtons) do
			local on = id == pageId
			btn.BackgroundColor3 = on and Theme.Cyan or Theme.Card
			btn.TextColor3 = on and Theme.Bg or Theme.Muted
		end
		self.Store:setPage(pageId)
		self:renderCurrent()
	end

	function App:renderCurrent()
		if self.Destroyed then return end
		local state = self.Store:GetState()
		self.PageDeps.LastChanges = self.LastDiffText
		if self.StatusPill then
			if state.IsLoading then
				self.StatusPill.Text = "SYNCING…"
				self.StatusPill.TextColor3 = Theme.Amber
			elseif state.Mock then
				self.StatusPill.Text = "MOCK DATA"
				self.StatusPill.TextColor3 = Theme.Amber
			elseif state.Error then
				self.StatusPill.Text = "NO DATA"
				self.StatusPill.TextColor3 = Theme.Red
			else
				self.StatusPill.Text = ("LIVE · %ds"):format(Config.RefreshSeconds)
				self.StatusPill.TextColor3 = Theme.Green
			end
		end
		local page = self.Pages[self.PageKey]
		if page then
			local ok, err = pcall(page.Render, state)
			if not ok then ErrorManager.report("App", "render " .. tostring(self.PageKey), err) end
		end
		if self.Details and self.Details.Visible then
			local selected = state.SelectedId
			if selected then pcall(self.Details.Show, selected) end
		end
	end

	function App:applyRecords(payload: any)
		local source = tostring(payload and payload.Source or self.Source)
		local records = payload and payload.Records or {}
		local now = os.clock()
		self.Revision = (self.Revision or 0) + 1
		local snapshot = Normalizer.normalizeSnapshot(records, self.Revision, source, now)
		local previous = self.Store:GetState()
		local changed = #snapshot.Characters ~= #previous.Characters
		if not changed then
			for i, rec in ipairs(snapshot.Characters) do
				local old = previous.Characters[i]
				if not old or old.Id ~= rec.Id or old.ModifiedIncome ~= rec.ModifiedIncome or old.IsEquipped ~= rec.IsEquipped then
					changed = true
					break
				end
			end
		end
		if self.LastSnapshot then
			local diff = Diff.compare(self.LastSnapshot, snapshot)
			local text = Diff.describe(diff)
			if text ~= "no change" then
				self.LastDiffText = text
				self.Notifications:push("Inventory updated · " .. text, "ok")
			end
		end
		self.LastSnapshot = snapshot
		local stats = Income.stats(snapshot.Characters)
		self.Store:applySnapshot(snapshot, stats, source, source == "mock")
		self:renderCurrent()
	end

	function App:setSource(kind: string)
		self.Source = kind
		if self.Provider then
			pcall(function() self.Provider:Destroy() end)
			self.Provider = nil
		end
		self.Store:SetState({ IsLoading = true, Error = nil, Characters = {}, Stats = Income.stats({}) })
		self:startProvider()
	end

	function App:startProvider()
		local ok, provider = pcall(Provider.create, self.Source)
		if not ok or not provider then
			ErrorManager.report("App", "provider", provider)
			self.Store:setError("data provider could not start")
			self:renderCurrent()
			return
		end
		self.Provider = provider
		self.PageDeps.Provider = provider
		local selfRef = self
		local function handle(payload: any)
			if selfRef.Destroyed then return end
			local ok2, err = pcall(selfRef.applyRecords, selfRef, payload)
			if not ok2 then ErrorManager.report("App", "apply snapshot", err) end
		end
		local okSub, disconnect = pcall(function() return provider:Subscribe(handle) end)
		if okSub and type(disconnect) == "function" then
			self.UnsubscribeProvider = disconnect
			self.Cleaner:Add(disconnect)
		end
		-- first read right away (do not wait for the provider's first push)
		local okGet, records, err = pcall(function() return provider:GetRecords() end)
		if okGet and type(records) == "table" then
			handle({ Records = records, Error = err, Source = provider.Kind })
		end
	end

	function App:start()
		if self.Destroyed then return end
		self:buildUI()
		self:setVisible(true)
		self.UnsubscribeStore = self.Store:Subscribe(function()
			self:renderCurrent()
		end)
		self:startProvider()
		self:go("Overview")
		return self
	end

	function App:Destroy()
		if self.Destroyed then return end
		self.Destroyed = true
		if self.UnsubscribeStore then pcall(self.UnsubscribeStore) end
		if self.Provider then pcall(function() self.Provider:Destroy() end) end
		if self.Notifications then pcall(function() self.Notifications:Destroy() end) end
		self.Store:Destroy()
		self.Cleaner:Destroy()
	end

	return App
end

return init
