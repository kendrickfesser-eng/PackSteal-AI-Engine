--!strict
--[[
	InventoryDashboard/Shared/Config.luau
	Location: ReplicatedStorage/InventoryDashboard/Shared/Config (ModuleScript)
	Purpose: every tunable number, label and game term in one place.
]]

local Config = {
	Version = "1.0.0",
	Title = "UNITS · INVENTORY",
	RefreshSeconds = 2, -- fast mode: re-read the game UI every 2 seconds
	RefreshSecondsSlow = 6, -- slow mode: when the 2 second reads find nothing
	Card = { MinWidth = 128, Gap = 8, Height = 124, ImageHeight = 56 },
	Window = { MaxWidth = 420, Padding = 8, BottomNav = 46, TopBar = 40, SearchBar = 34, ChipRow = 28 },
	Search = { DebounceSeconds = 0.12 },
	Limits = { Cards = 300, TextLength = 42 },
	Provider = {
		Kind = "auto", -- auto | gameui | mock
		MockLabel = "DEVELOPMENT MOCK DATA · not live game data",
	},
	Game = {
		IncomeMark = "¥",
		LevelWord = "Lvl",
		EquippedMarks = { "✓", "✔", "Equipped", "EQUIPPED" },
		IgnoreScreens = { "VPZ HUB", "PackHub", "InventoryDashboard" },
		CategoryWords = { "Units", "Items", "Gears", "Auras", "Packs", "Mounts" },
		MaxGuiNodes = 14000,
	},
	Terms = {
		Units = "Units",
		GrowingPacks = "Growing Packs",
		EquipBest = "Equip Best",
		Cash = "Cash",
		Index = "Index",
	},
	Pages = {
		{ Id = "Overview", Label = "Overview", Glyph = "◆" },
		{ Id = "Units", Label = "Units", Glyph = "▦" },
		{ Id = "Packs", Label = "Packs", Glyph = "◈" },
		{ Id = "Analytics", Label = "Stats", Glyph = "◔" },
		{ Id = "Index", Label = "Index", Glyph = "✦" },
		{ Id = "Settings", Label = "More", Glyph = "⋯" },
	},
}

return Config
