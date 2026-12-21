--!strict
--[[
	InventoryDashboard/Pages/Overview.luau
	Location: ReplicatedStorage/InventoryDashboard/Pages/Overview (ModuleScript)
	Purpose: the first page — player overview, economy monitor, best / worst unit, last changes.
]]

local function init(ctx: any)
	local Theme = ctx.Theme
	local Components = ctx.Components
	local Util = ctx.Util
	local Income = ctx.Income
	local Ranking = ctx.Ranking
	local Cleaner = ctx.Cleaner
	local Overview = {}

	function Overview.new(parent: Instance, deps: any)
		local page = { Cleaner = Cleaner.new(), Rows = {} :: { [string]: any } }
		local root = Components.new("Frame", {
			Parent = parent, Name = "OverviewPage",
			Size = UDim2.new(1, 0, 1, 0), BackgroundTransparency = 1,
		})
		page.Root = root
		local scroller = Components.scroller({ Parent = root, Size = UDim2.new(1, 0, 1, 0) })
		local list = Components.new("UIListLayout", { Parent = scroller })
		list.Padding = UDim.new(0, 8)
		list.SortOrder = Enum.SortOrder.LayoutOrder
		local pad = Components.new("UIPadding", { Parent = scroller })
		pad.PaddingTop = UDim.new(0, 8)
		pad.PaddingBottom = UDim.new(0, 8)
		pad.PaddingLeft = UDim.new(0, 10)
		pad.PaddingRight = UDim.new(0, 10)
		page.Scroller = scroller

		local order = 0
		local function stat(title: string, key: string)
			order += 1
			page.Rows[key] = Components.statCard(scroller, order, title)
		end
		stat("UNITS", "units")
		stat("EQUIPPED", "equipped")
		stat("INCOME / SEC (SUM OF UNITS)", "income")
		stat("ESTIMATED / MIN", "minute")
		stat("BEST UNIT", "best")
		stat("WORST UNIT", "worst")
		stat("AVERAGE UNIT", "average")
		stat("DUPLICATE GROUPS", "dupes")
		stat("CASH (HUD)", "cash")
		stat("DATA SOURCE", "source")
		stat("LAST UPDATE", "updated")

		order += 1
		local note = Components.card({
			Parent = scroller, LayoutOrder = order,
			Size = UDim2.new(1, 0, 0, 58),
		})
		Components.label({
			Parent = note, Position = UDim2.fromOffset(12, 6),
			Size = UDim2.new(1, -24, 0, 14), Text = "EQUIP BEST",
			TextSize = 10, Font = Enum.Font.Code, TextColor3 = Theme.Muted,
		})
		Components.label({
			Parent = note, Position = UDim2.fromOffset(12, 22),
			Size = UDim2.new(1, -24, 0, 30),
			Text = "The game's Equip Best button chooses the units. This hub only ranks them — it never presses Equip Best for you.",
			TextSize = 10, TextWrapped = true, TextColor3 = Theme.Muted, TextYAlignment = Enum.TextYAlignment.Top,
		})

		order += 1
		local changesCard = Components.card({
			Parent = scroller, LayoutOrder = order,
			Size = UDim2.new(1, 0, 0, 56),
		})
		Components.label({
			Parent = changesCard, Position = UDim2.fromOffset(12, 6),
			Size = UDim2.new(1, -24, 0, 14), Text = "LAST CHANGES",
			TextSize = 10, Font = Enum.Font.Code, TextColor3 = Theme.Muted,
		})
		page.Rows.changes = Components.label({
			Parent = changesCard, Position = UDim2.fromOffset(12, 22),
			Size = UDim2.new(1, -24, 0, 28), Text = "no changes yet",
			TextSize = 10, TextWrapped = true, TextColor3 = Theme.Text, TextYAlignment = Enum.TextYAlignment.Top,
		})

		function page.Render(state: any)
			local stats = state.Stats or {}
			local rows = page.Rows
			local total = stats.Total or 0
			local known = stats.Known or 0
			rows.units.Text = ("%d owned · %d readable"):format(total, known)
			rows.equipped.Text = ("%d equipped · %d unequipped"):format(stats.Equipped or 0, stats.Unequipped or 0)
			rows.income.Text = known > 0 and Util.formatNumber(stats.KnownIncome) or "N/A"
			rows.minute.Text = known > 0 and Util.formatNumber((stats.KnownIncome or 0) * 60) or "N/A"
			local best, worst = Ranking.best(state.Characters), Ranking.worst(state.Characters)
			rows.best.Text = best and ("%s · %s/s"):format(Util.trim(best.Name, 18), Util.formatNumber(Income.incomeOf(best))) or "N/A"
			rows.best.TextColor3 = best and Theme.Green or Theme.Muted
			rows.worst.Text = worst and ("%s · %s/s"):format(Util.trim(worst.Name, 18), Util.formatNumber(Income.incomeOf(worst))) or "N/A"
			rows.worst.TextColor3 = worst and Theme.Amber or Theme.Muted
			local average = known > 0 and (stats.KnownIncome or 0) / known or nil
			rows.average.Text = average and (Util.formatNumber(average) .. "/s") or "N/A"
			local dupes = ctx.Duplicates.groupsByName(state.Characters)
			rows.dupes.Text = ("%d name groups"):format(#dupes)
			local hud = deps.Provider and deps.Provider.readHud and deps.Provider.readHud() or nil
			rows.cash.Text = hud and hud.Cash and Util.formatNumber(hud.Cash) or "N/A (not on screen)"
			rows.cash.TextColor3 = hud and hud.Cash and Theme.Text or Theme.Muted
			rows.source.Text = state.Mock and ctx.Config.Provider.MockLabel or ("LIVE · game UI · %ds"):format(ctx.Config.RefreshSeconds)
			rows.source.TextColor3 = state.Mock and Theme.Amber or Theme.Green
			rows.updated.Text = state.RetrievedAt > 0 and ("%.0fs ago"):format(math.max(0, os.clock() - state.RetrievedAt)) or "waiting…"
			rows.changes.Text = deps.LastChanges or "no changes yet"
			rows.changes.TextColor3 = deps.LastChanges and Theme.Cyan or Theme.Muted
		end

		function page.Destroy()
			page.Cleaner:Destroy()
			pcall(function() root:Destroy() end)
		end

		page.Cleaner:Add(function() root:Destroy() end)
		return page
	end

	return Overview
end

return init
