--!strict
--[[
	InventoryDashboard/Data/Provider.luau
	Location: ReplicatedStorage/InventoryDashboard/Data/Provider (ModuleScript)
	Purpose: the ONLY module that reads Steal an Anime Pack inventory data.
	         Authorized read-only source: the game's own Units cards in PlayerGui
	         (no remotes are invoked, nothing is written into the game).
	         A clearly-labelled mock provider is included for development/testing.
]]

local function init(ctx: any)
	local Config = ctx.Config
	local Util = ctx.Util
	local Players = ctx.Players
	local Provider = {}

	local function guiRoot(): any?
		local lp = Players.LocalPlayer
		if not lp then return nil end
		local ok, pg = pcall(function() return lp:FindFirstChild("PlayerGui") end)
		return ok and pg or nil
	end

	local function ignored(inst: any): boolean
		local names = Config.Game.IgnoreScreens
		local node = inst
		for _ = 1, 8 do
			node = node and node.Parent
			if not node then break end
			local ok, name = pcall(function() return node.Name end)
			if ok and type(name) == "string" then
				for _, n in ipairs(names) do
					if n == name then return true end
				end
				if ctx.Screen and node == ctx.Screen then return true end
			end
		end
		return false
	end

	local function pickName(texts: { string }): string?
		local best, bestLen = nil, 0
		for _, raw in ipairs(texts) do
			local t = Util.trim(raw, 42)
			if t ~= "" then
				local lower = string.lower(t)
				local skip = false
				if string.match(lower, "^lvl?%.?%s*%d+$") or string.match(lower, "^level%s*%d+$") then skip = true end
				if string.find(lower, "¥", 1, true) or string.find(lower, "$", 1, true) then skip = true end
				if string.match(t, "^[xX]?%d+$") then skip = true end
				if t == "✓" or t == "✔" or lower == "equipped" or lower == "unequipped" or lower == "locked" then skip = true end
				for _, m in ipairs(ctx.Types.MUTATIONS) do
					if string.lower(m) == lower then skip = true end
				end
				for _, g in ipairs(ctx.Types.GRADES) do
					if string.lower(g) == lower then skip = true end
				end
				for _, r in ipairs(ctx.Types.RARITY_ORDER) do
					if string.lower(r) == lower then skip = true end
				end
				if not skip and #t > bestLen then bestLen, best = #t, t end
			end
		end
		return best
	end

	-- read the game's Units cards straight from PlayerGui (visible or hidden, no clicking)
	function Provider.readGameCards(): ({ any }, string?)
		local pg = guiRoot()
		if not pg then return {}, "PlayerGui not found" end
		local ok, descs = pcall(function() return pg:GetDescendants() end)
		if not ok or type(descs) ~= "table" then return {}, "PlayerGui not readable" end
		local out: { any } = {}
		local n = 0
		for _, d in ipairs(descs) do
			n = n + 1
			if n > (Config.Game.MaxGuiNodes or 14000) then break end
			if d:IsA("GuiButton") and not ignored(d) then
				local texts: { string } = {}
				local image: string? = nil
				local okD, children = pcall(function() return d:GetDescendants() end)
				if okD and type(children) == "table" then
					for _, c in ipairs(children) do
						if #texts < 20 then
							local okT = pcall(function()
								if c:IsA("TextLabel") or c:IsA("TextButton") then
									local t = c.Text
									if type(t) == "string" and t ~= "" then texts[#texts + 1] = t end
								end
							end)
							if not okT then end
						end
						if image == nil then
							pcall(function()
								if c:IsA("ImageLabel") or c:IsA("ImageButton") then
									local img = c.Image
									if type(img) == "string" and img ~= "" then image = img end
								end
							end)
						end
					end
				end
				local hasLevel, hasIncome = false, false
				for _, t in ipairs(texts) do
					if string.match(t, "[Ll][Vv][Ll]?%.?%s*%d+") then hasLevel = true end
					if string.find(t, "¥", 1, true) then hasIncome = true end
				end
				if hasLevel and (hasIncome or image ~= nil) then
					local level: number? = nil
					local income: number? = nil
					local equipped = false
					local mutation: string? = nil
					local rarity: string? = nil
					for _, t in ipairs(texts) do
						local lower = string.lower(t)
						local lv = string.match(t, "[Ll][Vv][Ll]?%.?%s*(%d+)") or string.match(t, "[Ll]evel%s*(%d+)")
						if lv and level == nil then level = tonumber(lv) end
						local money = string.match(t, "([%d%,%.]+)%s*¥") or string.match(t, "¥%s*([%d%,%.]+)")
						if money and income == nil then income = Util.parseNumber(money) end
						if t == "✓" or t == "✔" or string.find(lower, "equipped", 1, true) then
							if not string.find(lower, "unequipped", 1, true) then equipped = true end
						end
						if mutation == nil then
							for _, m in ipairs(ctx.Types.MUTATIONS) do
								if string.lower(m) == lower then mutation = m; break end
							end
						end
						if rarity == nil then
							for _, r in ipairs(ctx.Types.RARITY_ORDER) do
								if string.lower(r) == lower then rarity = r; break end
							end
						end
					end
					local name = pickName(texts)
					if name == nil then
						pcall(function() name = tostring(d.Name) end)
					end
					if name and name ~= "" and name ~= "?" then
						out[#out + 1] = {
							Id = tostring(d.Name) .. "|" .. tostring(name) .. "|" .. tostring(#out + 1),
							Name = name,
							Image = image,
							Rarity = rarity,
							Mutation = mutation,
							Grade = nil,
							Level = level,
							BaseIncome = nil,
							ModifiedIncome = income,
							IsEquipped = equipped,
							Slot = #out + 1,
						}
					end
				end
			end
		end
		return out, nil
	end

	function Provider.newGameUi(): any
		local self = { Kind = "gameui" }
		local connections: { RBXScriptConnection } = {}
		local destroyed = false
		function self:GetRecords()
			return Provider.readGameCards()
		end
		function self:Subscribe(callback: (any) -> ())
			local lastKey = ""
			local running = true
			local thread = coroutine.create(function()
				while running and not destroyed do
					local ok, records, err = pcall(Provider.readGameCards)
					if ok and type(records) == "table" then
						local key = tostring(#records) .. "|" .. tostring(records[1] and records[1].Name or "")
						if key ~= lastKey then
							lastKey = key
							callback({ Records = records, Error = err, Source = "gameui" })
						end
					else
						callback({ Records = {}, Error = tostring(records), Source = "gameui" })
					end
					task.wait(Config.RefreshSeconds)
				end
			end)
			task.spawn(thread)
			local disconnect = function()
				running = false
				pcall(function() task.cancel(thread) end)
			end
			table.insert(connections, (disconnect :: any))
			return disconnect
		end
		function self:Destroy()
			destroyed = true
			for _, c in ipairs(connections) do
				if type(c) == "function" then pcall(c) end
			end
			table.clear(connections)
		end
		return self
	end

	-- development only: deterministic sample records, clearly marked as mock data
	function Provider.newMock(): any
		local self = { Kind = "mock" }
		local names = {
			"Rift Sorcerer", "Curse King", "Elf Hero", "Flame Dragon God", "Pink Rockstar",
			"Prime Carp", "Warrior Princess", "Beast King", "Admiral Of Love", "Carp",
		}
		local rarities = { "Secret", "Legendary", "Epic", "Rare", "Uncommon", "Common" }
		local mutations = { nil, "Shiny", "Golden", "Diamond", "Cursed", "Transcendent" }
		local timer: thread? = nil
		local destroyed = false
		function self:GetRecords()
			local out: { any } = {}
			for i, name in ipairs(names) do
				out[i] = {
					Id = "mock#" .. tostring(i) .. "|" .. name,
					Name = name,
					Rarity = rarities[(i % #rarities) + 1],
					Mutation = mutations[(i % #mutations) + 1],
					Level = math.floor(1000 / i),
					ModifiedIncome = 100 * (10 ^ (i - 1)),
					BaseIncome = 50 * (10 ^ (i - 1)),
					IsEquipped = i <= 4,
					Slot = i,
					Mock = true,
				}
			end
			return out, nil
		end
		function self:Subscribe(callback: (any) -> ())
			timer = coroutine.create(function()
				while not destroyed do
					local records = self:GetRecords()
					callback({ Records = records, Error = nil, Source = "mock" })
					task.wait(Config.RefreshSeconds)
				end
			end)
			task.spawn(timer)
			local disconnect = function()
				if timer then pcall(function() task.cancel(timer) end) end
			end
			return disconnect
		end
		function self:Destroy() destroyed = true end
		return self
	end

	-- HUD cash / income text (only when the game shows it on screen — otherwise nil)
	function Provider.readHud(): ({ [string]: any } | nil)
		local pg = guiRoot()
		if not pg then return nil end
		local cash, income = nil, nil
		local ok, descs = pcall(function() return pg:GetDescendants() end)
		if not ok or type(descs) ~= "table" then return nil end
		local n = 0
		for _, d in ipairs(descs) do
			n += 1
			if n > (Config.Game.MaxGuiNodes or 14000) then break end
			if not ignored(d) and d:IsA("TextLabel") then
				local okT, text = pcall(function() return d.Text end)
				if okT and type(text) == "string" and string.find(text, "$", 1, true) then
					local value = Util.parseNumber(text)
					if value and value > 0 then
						if string.find(text, "/s", 1, true) then
							income = math.max(income or 0, value)
						else
							cash = math.max(cash or 0, value)
						end
					end
				end
			end
		end
		if cash == nil and income == nil then return nil end
		return { Cash = cash, Income = income, Source = "hud" }
	end

	-- growing packs the game spawns in the world (no invented timers)
	function Provider.readGrowingPacks(): { any }
		local out: { any } = {}
		local ok = pcall(function()
			local gameF = workspace:FindFirstChild("Game")
			local packs = gameF and gameF:FindFirstChild("Packs")
			if not packs then return end
			for _, stage in ipairs(packs:GetChildren()) do
				local okD, descs = pcall(function() return stage:GetDescendants() end)
				if okD and type(descs) == "table" then
					for _, d in ipairs(descs) do
						local okM = pcall(function()
							if d:IsA("Model") or d:IsA("BasePart") then
								local id = d:GetAttribute("PackId") or d:GetAttribute("PackUID")
								if id ~= nil then
									local weight = nil
									local ready = nil
									local progress = nil
									local timeLeft = nil
									local rarity, mutation = nil, nil
									pcall(function()
										weight = d:GetAttribute("Weight")
										ready = d:GetAttribute("Ready")
										progress = d:GetAttribute("Progress") or d:GetAttribute("GrowProgress")
										timeLeft = d:GetAttribute("TimeLeft") or d:GetAttribute("GrowTime")
										rarity = d:GetAttribute("Rarity")
										mutation = d:GetAttribute("Mutation")
									end)
									out[#out + 1] = {
										Id = tostring(id),
										Name = tostring(d.Name),
										Rarity = rarity,
										Mutation = mutation,
										Weight = Util.isNonNegative(weight) and weight or nil,
										Ready = ready == true,
										Progress = Util.isNonNegative(progress) and progress or nil,
										TimeLeft = Util.isNonNegative(timeLeft) and timeLeft or nil,
										Path = tostring(stage.Name),
									}
								end
							end
						end)
						if not okM then end
					end
				end
			end
		end)
		if not ok then return {} end
		return out
	end

	-- index counter (only while the game's INDEX screen shows x / y)
	function Provider.readIndex(): ({ [string]: any } | nil)
		local pg = guiRoot()
		if not pg then return nil end
		local known, total = nil, nil
		local ok, children = pcall(function() return pg:GetChildren() end)
		if not ok or type(children) ~= "table" then return nil end
		for _, screen in ipairs(children) do
			local okN, name = pcall(function() return tostring(screen.Name) end)
			if okN and type(name) == "string" and string.find(string.lower(name), "index", 1, true) then
				local okD, descs = pcall(function() return screen:GetDescendants() end)
				if okD and type(descs) == "table" then
					for _, d in ipairs(descs) do
						if d:IsA("TextLabel") then
							local okT, text = pcall(function() return d.Text end)
							if okT and type(text) == "string" then
								local a, b = string.match(text, "(%d+)%s*/%s*(%d+)")
								if a and b then
									local na, nb = tonumber(a), tonumber(b)
									if na and nb and nb > 0 then
										known = math.max(known or 0, na)
										total = math.max(total or 0, nb)
									end
								end
							end
						end
					end
				end
			end
		end
		if known == nil or total == nil then return nil end
		return { Known = known, Total = total }
	end

	function Provider.create(kind: string?): any
		local k = kind or Config.Provider.Kind
		if k == "mock" then return Provider.newMock() end
		if k == "gameui" then return Provider.newGameUi() end
		local ui = Provider.newGameUi()
		local probe, _ = ui:GetRecords()
		if probe and #probe > 0 then return ui end
		ui:Destroy()
		return Provider.newGameUi() -- stay on the live source; empty = "no game data yet", not fake data
	end

	return Provider
end

return init
