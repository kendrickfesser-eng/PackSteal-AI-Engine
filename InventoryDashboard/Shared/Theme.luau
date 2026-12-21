--!strict
--[[
	InventoryDashboard/Shared/Theme.luau
	Location: ReplicatedStorage/InventoryDashboard/Shared/Theme (ModuleScript)
	Purpose: the dashboard colour system + rarity tier colours. One place for every look decision.
]]

local Theme = {
	Bg = Color3.fromRGB(10, 12, 18),
	Panel = Color3.fromRGB(18, 21, 30),
	Card = Color3.fromRGB(24, 28, 40),
	Raised = Color3.fromRGB(32, 38, 54),
	Line = Color3.fromRGB(46, 54, 74),
	Text = Color3.fromRGB(238, 242, 250),
	Muted = Color3.fromRGB(146, 158, 180),
	Dim = Color3.fromRGB(96, 108, 132),
	Cyan = Color3.fromRGB(64, 196, 255),
	Violet = Color3.fromRGB(150, 120, 255),
	Green = Color3.fromRGB(84, 230, 150),
	Amber = Color3.fromRGB(255, 196, 80),
	Red = Color3.fromRGB(255, 96, 108),
	Gold = Color3.fromRGB(255, 215, 120),
}

Theme.Rarity = {
	Common = Color3.fromRGB(170, 178, 190),
	Uncommon = Color3.fromRGB(110, 226, 140),
	Rare = Color3.fromRGB(90, 170, 255),
	Epic = Color3.fromRGB(170, 110, 255),
	Legendary = Color3.fromRGB(255, 190, 70),
	Mythic = Color3.fromRGB(255, 110, 190),
	Mythical = Color3.fromRGB(255, 110, 190),
	Cosmic = Color3.fromRGB(120, 235, 255),
	Divine = Color3.fromRGB(255, 235, 150),
	Secret = Color3.fromRGB(120, 255, 190),
	Absolute = Color3.fromRGB(255, 120, 120),
	Godlike = Color3.fromRGB(255, 150, 60),
} :: { [string]: Color3 }

function Theme.rarityColour(rarity: string?): Color3
	if type(rarity) == "string" then
		local c = Theme.Rarity[rarity]
		if c then return c end
		local lower = string.lower(rarity)
		for name, colour in pairs(Theme.Rarity) do
			if string.lower(name) == lower then return colour end
		end
	end
	return Theme.Line
end

function Theme.earnings(): Color3
	return Theme.Green
end

return Theme
