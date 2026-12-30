-- Swappable art and effects. Gameplay code refers to these names only.
-- Roblox's built-in materials provide real surfaces without requiring uploads.
-- Set a Texture entry to an image id to overlay that material with a tiled texture.
local AssetManifest = {}

AssetManifest.Outfits = {
	{
		name = "Classic Padded Suit",
		top = "primary",
		upperArm = "primary",
		lowerArm = "primary",
		upperLeg = "primary",
		lowerLeg = "primary",
	},
	{
		name = "Hooded Training Set",
		top = "accent",
		upperArm = "accent",
		lowerArm = "accent",
		upperLeg = "primary",
		lowerLeg = "primary",
	},
	{
		name = "Striped Club Uniform",
		top = "primary",
		upperArm = "accent",
		lowerArm = "primary",
		upperLeg = "primary",
		lowerLeg = "accent",
	},
	{
		name = "Two-Tone Jumpsuit",
		top = "accent",
		upperArm = "primary",
		lowerArm = "accent",
		upperLeg = "accent",
		lowerLeg = "primary",
	},
}

AssetManifest.Colors = {
	Metal = Color3.fromRGB(220, 220, 230),
	Floor = Color3.fromRGB(45, 42, 65),
	RingBase = Color3.fromRGB(180, 40, 70),
	Mat = Color3.fromRGB(235, 232, 215),
	EmblemOuter = Color3.fromRGB(255, 195, 50),
	EmblemInner = Color3.fromRGB(75, 100, 190),
	RedCorner = Color3.fromRGB(230, 55, 65),
	BlueCorner = Color3.fromRGB(45, 125, 235),
	Rope = Color3.fromRGB(220, 50, 80),
	White = Color3.fromRGB(245, 245, 245),
	Boundary = Color3.fromRGB(90, 85, 110),
	Face = Color3.fromRGB(35, 30, 35),
	Seats = {
		Color3.fromRGB(240, 90, 90),
		Color3.fromRGB(80, 170, 240),
		Color3.fromRGB(250, 200, 70),
		Color3.fromRGB(120, 200, 130),
	},
}

AssetManifest.Textures = {} :: { [string]: string }

AssetManifest.Rope = {
	Material = "Rubber",
	Segments = 24,
	CageSegments = 16,
}

AssetManifest.Materials = {
	Skin = { material = Enum.Material.SmoothPlastic },
	Fabric = { material = Enum.Material.Fabric },
	Leather = { material = Enum.Material.Leather },
	Metal = { material = Enum.Material.Metal },
	Rubber = { material = Enum.Material.Rubber },
	Concrete = { material = Enum.Material.Concrete },
	Wood = { material = Enum.Material.WoodPlanks },
	Glow = { material = Enum.Material.Neon },
}

AssetManifest.Effects = {
	Hit = {
		texture = "rbxasset://textures/particles/sparkles_main.dds",
		color = Color3.fromRGB(255, 220, 90),
		count = 18,
		speed = 14,
		size = 0.7,
		lifetime = 0.4,
	},
	Dust = {
		texture = "rbxasset://textures/particles/smoke_main.dds",
		color = Color3.fromRGB(235, 230, 215),
		count = 12,
		speed = 5,
		size = 1.4,
		lifetime = 0.7,
	},
	Celebrate = {
		texture = "rbxasset://textures/particles/sparkles_main.dds",
		color = Color3.fromRGB(120, 220, 255),
		count = 40,
		speed = 18,
		size = 0.9,
		lifetime = 1.1,
	},
}

function AssetManifest.apply(p: BasePart, key: string, faces: { Enum.NormalId }?)
	local entry = AssetManifest.Materials[key]
	assert(entry, "Unknown material: " .. key)
	p.Material = entry.material
	local old = p:FindFirstChild("ManifestTexture")
	if old then
		old:Destroy()
	end
	local id = AssetManifest.Textures[key]
	if id and id ~= "" then
		for _, face in
			faces or {
				Enum.NormalId.Top,
				Enum.NormalId.Front,
				Enum.NormalId.Back,
				Enum.NormalId.Left,
				Enum.NormalId.Right,
			}
		do
			local t = Instance.new("Texture")
			t.Name = "ManifestTexture"
			t.Texture = id
			t.Face = face
			t.StudsPerTileU = 4
			t.StudsPerTileV = 4
			t.Parent = p
		end
	end
end

return AssetManifest
