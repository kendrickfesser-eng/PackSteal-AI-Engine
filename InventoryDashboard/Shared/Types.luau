--!strict
--[[
	InventoryDashboard/Shared/Types.luau
	Location: ReplicatedStorage/InventoryDashboard/Shared/Types (ModuleScript)
	Purpose: shared Luau types and canonical field lists used by validation + normalisation.
]]

export type CharacterRecord = {
	Id: string,
	Name: string,
	Image: string?,
	Rarity: string?,
	Mutation: string?,
	Grade: string?,
	Level: number?,
	BaseIncome: number?,
	ModifiedIncome: number?,
	IsEquipped: boolean,
	LastUpdated: number,
	Slot: number?,
}

export type Snapshot = {
	Characters: { CharacterRecord },
	Revision: number,
	RetrievedAt: number,
	Source: string,
}

export type PageId = "Overview" | "Units" | "Packs" | "Analytics" | "Index" | "Settings"

export type SortMode =
	"income_desc" | "income_asc" | "name_asc" | "name_desc" |
	"level_desc" | "rarity_desc" | "equipped_first" | "unequipped_first"

export type StoreState = {
	Characters: { CharacterRecord },
	Revision: number,
	IsLoading: boolean,
	Error: string?,
	Source: string,
	RetrievedAt: number,
	Filters: { Rarities: { string }, Mutations: { string }, EquippedOnly: boolean, UnequippedOnly: boolean },
	SortMode: SortMode,
	Search: string,
	Page: PageId,
	SelectedId: string?,
	Mock: boolean,
}

export type ProviderInterface = {
	Kind: string,
	GetRecords: (self: any) -> ({ any }, string?),
	Subscribe: (self: any, callback: (any) -> ()) -> (() -> ())?,
	Destroy: (self: any) -> (),
}

local Types = {}

Types.FIELDS = {
	"Id", "Name", "Image", "Rarity", "Mutation", "Grade", "Level",
	"BaseIncome", "ModifiedIncome", "IsEquipped", "LastUpdated", "Slot",
} :: { string }

Types.RARITY_ORDER = {
	"Common", "Uncommon", "Rare", "Epic", "Legendary", "Mythic", "Mythical",
	"Cosmic", "Divine", "Secret", "Absolute", "Godlike",
} :: { string }

Types.MUTATIONS = {
	"Shiny", "Hybrid", "Secret", "Divine", "Awakened", "Golden", "Emerald",
	"Diamond", "Cursed", "Transcendent", "Rainbow",
} :: { string }

Types.GRADES = {
	"D", "C", "B", "A", "A+", "S", "S+", "Z", "Z+", "God", "Infinity",
	"Omega", "Dragon", "Emperor", "Demon", "Sigma",
} :: { string }

Types.SORT_LABELS = {
	income_desc = "Income ↓",
	income_asc = "Income ↑",
	name_asc = "Name A-Z",
	name_desc = "Name Z-A",
	level_desc = "Level ↓",
	rarity_desc = "Rarity ↓",
	equipped_first = "Equipped first",
	unequipped_first = "Unequipped first",
} :: { [string]: string }

return Types
