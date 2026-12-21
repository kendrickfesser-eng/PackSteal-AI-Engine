--!strict
--[[
	InventoryDashboard/State/Store.luau
	Location: ReplicatedStorage/InventoryDashboard/State/Store (ModuleScript)
	Purpose: the single shared application state. Every page reads from here.
	         Mutations only through Update(); subscribers are notified per change.
]]

local function init(ctx: any)
	local Config = ctx.Config
	local Util = ctx.Util
	local Store = {}
	Store.__index = Store

	local initialState = {
		Characters = {} :: { any },
		Revision = 0,
		IsLoading = true,
		Error = nil :: string?,
		Source = "none",
		RetrievedAt = 0,
		Filters = { Rarities = {}, Mutations = {}, Equipped = "", Grades = {} },
		SortMode = "income_desc",
		Search = "",
		Page = "Overview",
		SelectedId = nil :: string?,
		Mock = false,
		Stats = { Total = 0, Known = 0, Equipped = 0, Unequipped = 0, KnownIncome = 0, BestId = nil, WorstId = nil },
	}

	function Store.new()
		local self = setmetatable({}, Store)
		local state = table.clone(initialState) :: any
		state.Filters = { Rarities = {}, Mutations = {}, Grades = {}, Equipped = "" }
		self.state = state
		self.listeners = {} :: { { Id: number, Fn: (any) -> () } }
		self.nextListenerId = 1
		self.destroyed = false
		return self
	end

	function Store:GetState()
		return self.state
	end

	function Store:SetState(patch: { [string]: any })
		if self.destroyed then return end
		local nextState = table.clone(self.state)
		for key, value in pairs(patch) do
			(nextState :: any)[key] = value
		end
		self.state = nextState
		self:notify({ WholeState = true, Patch = patch })
	end

	function Store:Update(fn: (any) -> any?)
		if self.destroyed then return end
		local patch = fn(self.state)
		if type(patch) == "table" then
			self:SetState(patch)
		end
	end

	function Store:Subscribe(fn: (any) -> ()): () -> ()
		local id = self.nextListenerId
		self.nextListenerId += 1
		table.insert(self.listeners, { Id = id, Fn = fn })
		local function unsubscribe()
			for i, listener in ipairs(self.listeners) do
				if listener.Id == id then
					table.remove(self.listeners, i)
					break
				end
			end
		end
		return unsubscribe
	end

	function Store:notify(event: any)
		for _, listener in ipairs(table.clone(self.listeners)) do
			local ok, err = pcall(listener.Fn, event, self.state)
			if not ok then
				if ctx.ErrorManager then ctx.ErrorManager.report("Store", "notify", err) end
			end
		end
	end

	function Store:Destroy()
		self.destroyed = true
		table.clear(self.listeners)
	end

	-- helpers that keep updates predictable
	function Store:setPage(page: string)
		if self.state.Page ~= page then self:SetState({ Page = page }) end
	end

	function Store:setSearch(text: string)
		if self.state.Search ~= text then self:SetState({ Search = text }) end
	end

	function Store:setSort(mode: string)
		if self.state.SortMode ~= mode then self:SetState({ SortMode = mode }) end
	end

	function Store:setSelected(id: string?)
		if self.state.SelectedId ~= id then self:SetState({ SelectedId = id }) end
	end

	function Store:setFilters(filters: any)
		self:SetState({ Filters = filters })
	end

	function Store:applySnapshot(snapshot: any, stats: any, source: string, mock: boolean)
		self:SetState({
			Characters = snapshot.Characters,
			Revision = snapshot.Revision,
			IsLoading = false,
			Error = nil,
			Source = source,
			RetrievedAt = snapshot.RetrievedAt,
			Stats = stats,
			Mock = mock,
		})
	end

	function Store:setError(message: string)
		self:SetState({ IsLoading = false, Error = message })
	end

	return Store
end

return init
