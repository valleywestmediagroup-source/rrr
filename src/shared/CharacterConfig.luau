-- Slider ranges and cosmetic choices shared by the server and the UI.
local AssetManifest = require(script.Parent.AssetManifest)
local CharacterConfig = {}

CharacterConfig.Sliders = {
	{ key = "UpperArmLength", label = "Upper arm length", min = 0.5, max = 2, default = 1, step = 0.05 },
	{ key = "LowerArmLength", label = "Lower arm length", min = 0.5, max = 2, default = 1, step = 0.05 },
	{ key = "UpperLegLength", label = "Upper leg length", min = 0.5, max = 2, default = 1, step = 0.05 },
	{ key = "LowerLegLength", label = "Lower leg length", min = 0.5, max = 2, default = 1, step = 0.05 },
	{ key = "ElbowPlacement", label = "Elbow position (up / down)", min = -0.2, max = 0.2, default = 0, step = 0.05 },
	{ key = "KneePlacement", label = "Knee position (up / down)", min = -0.2, max = 0.2, default = 0, step = 0.05 },
	{ key = "ArmThickness", label = "Arm thickness", min = 0.5, max = 2, default = 1, step = 0.05 },
	{ key = "LegThickness", label = "Leg thickness", min = 0.5, max = 2, default = 1, step = 0.05 },
	{ key = "TorsoWidth", label = "Torso width", min = 0.6, max = 1.8, default = 1, step = 0.05 },
	{ key = "TorsoDepth", label = "Torso depth", min = 0.7, max = 1.6, default = 1, step = 0.05 },
	{ key = "TorsoHeight", label = "Torso height", min = 0.6, max = 1.6, default = 1, step = 0.05 },
	{ key = "HeadSize", label = "Head size", min = 0.6, max = 2, default = 1, step = 0.05 },
	{ key = "OverallScale", label = "Overall size", min = 0.6, max = 1.4, default = 1, step = 0.05 },
}

CharacterConfig.Palette = {
	{ name = "Peach", color = Color3.fromRGB(255, 204, 153) },
	{ name = "Brown", color = Color3.fromRGB(125, 79, 52) },
	{ name = "Red", color = Color3.fromRGB(230, 55, 65) },
	{ name = "Blue", color = Color3.fromRGB(45, 125, 235) },
	{ name = "Yellow", color = Color3.fromRGB(255, 211, 45) },
	{ name = "Green", color = Color3.fromRGB(80, 200, 110) },
	{ name = "Purple", color = Color3.fromRGB(155, 85, 220) },
	{ name = "Pink", color = Color3.fromRGB(255, 120, 190) },
	{ name = "Black", color = Color3.fromRGB(35, 35, 45) },
	{ name = "White", color = Color3.fromRGB(245, 245, 240) },
}

CharacterConfig.Outfits = {}
for i, outfit in AssetManifest.Outfits do
	CharacterConfig.Outfits[i] = outfit.name
end
CharacterConfig.Accessories = { "None", "Top Hat", "Crown", "Cape", "Cap", "Scarf" }

function CharacterConfig.isNumber(v: any): boolean
	return type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge
end

local function choice(v: any, count: number, default: number): number
	if CharacterConfig.isNumber(v) and v % 1 == 0 and v >= 1 and v <= count then
		return v
	end
	return default
end

function CharacterConfig.sanitize(input: any): any
	local src = if type(input) == "table" then input else {}
	local srcBody = if type(src.body) == "table" then src.body else {}
	local srcCos = if type(src.cosmetics) == "table" then src.cosmetics else {}
	local body = {}
	for _, s in CharacterConfig.Sliders do
		local v = srcBody[s.key]
		if CharacterConfig.isNumber(v) then
			body[s.key] = math.clamp(v, s.min, s.max)
		else
			body[s.key] = s.default
		end
	end
	local p = #CharacterConfig.Palette
	return {
		body = body,
		cosmetics = {
			skin = choice(srcCos.skin, p, 1),
			outfitColor = choice(srcCos.outfitColor, p, 3),
			accentColor = choice(srcCos.accentColor, p, 5),
			outfit = choice(srcCos.outfit, #CharacterConfig.Outfits, 1),
			accessory = choice(srcCos.accessory, #CharacterConfig.Accessories, 1),
		},
	}
end

function CharacterConfig.default()
	return CharacterConfig.sanitize(nil)
end

return CharacterConfig
