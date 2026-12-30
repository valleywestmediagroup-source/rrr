-- Shared geometry used by both the live physics rig and the UI preview.
-- Locations are stored in unscaled studs; OverallScale is applied at the end.
local Rig = {}
local CharacterConfig = require(script.Parent.CharacterConfig)
local AssetManifest = require(script.Parent.AssetManifest)
local PoseConfig = require(script.Parent.PoseConfig)

Rig.Order = {
	"LowerTorso",
	"UpperTorso",
	"Head",
	"LeftUpperArm",
	"LeftLowerArm",
	"LeftHand",
	"RightUpperArm",
	"RightLowerArm",
	"RightHand",
	"LeftUpperLeg",
	"LeftLowerLeg",
	"LeftFoot",
	"RightUpperLeg",
	"RightLowerLeg",
	"RightFoot",
}

function Rig.rotation(angles: any): CFrame
	if not angles then
		return CFrame.identity
	end
	return CFrame.Angles(math.rad(angles[1] or 0), math.rad(angles[2] or 0), math.rad(angles[3] or 0))
end

local function split(upper: number, lower: number, offset: number)
	local total = upper + lower
	-- Keep both segments reasonably sized even with extreme slider combinations.
	local u = math.clamp(upper + offset * total, total * 0.15, total * 0.85)
	return u, total - u
end

function Rig.describe(character: any): any
	local b = character.body
	local c = character.cosmetics
	local P = CharacterConfig.Palette
	local skin = P[c.skin].color
	local outfitColor = P[c.outfitColor].color
	local accent = P[c.accentColor].color
	local outfit = AssetManifest.Outfits[c.outfit]

	local tw, th = b.TorsoWidth, b.TorsoHeight
	local td = math.max(0.8, tw * 0.9) * b.TorsoDepth
	local clothing = { primary = outfitColor, accent = accent }
	local ua, la = split(1.25 * b.UpperArmLength, 1.15 * b.LowerArmLength, b.ElbowPlacement)
	local ul, ll = split(1.15 * b.UpperLegLength, 1.15 * b.LowerLegLength, b.KneePlacement)
	local aw, lw = 0.85 * b.ArmThickness, 0.95 * b.LegThickness
	local hs = 1.3 * b.HeadSize

	local parts: any = {}
	local joints: any = {}
	local s = b.OverallScale

	local function part(name: string, size: Vector3, color: Color3, material: string?)
		parts[name] = {
			size = Vector3.new(math.max(0.1, size.X * s), math.max(0.1, size.Y * s), math.max(0.1, size.Z * s)),
			color = color,
			material = material or "Fabric",
		}
	end

	-- parentEnd and childEnd are offsets from each part's center, before overall scaling.
	local function joint(name: string, parentEnd: Vector3, childEnd: Vector3)
		joints[name] = { a0 = parentEnd * s, a1 = childEnd * s }
	end

	local lowerH, upperH = 0.6 * th, 1.5 * th
	part("LowerTorso", Vector3.new(1.9 * tw, lowerH, 1 * td), outfitColor)
	local upperColor = clothing[outfit.top]
	part("UpperTorso", Vector3.new(2 * tw, upperH, 1.1 * td), upperColor)
	part("Head", Vector3.new(hs, hs, hs), skin, "Skin")
	joint("Waist", Vector3.new(0, lowerH / 2, 0), Vector3.new(0, -upperH / 2, 0))
	joint("Neck", Vector3.new(0, upperH / 2, 0), Vector3.new(0, -hs / 2, 0))

	for _, side in { "Left", "Right" } do
		local sign = if side == "Left" then -1 else 1
		-- Every outfit covers the torso, arms and legs.
		local upperArmColor = clothing[outfit.upperArm]
		local lowerArmColor = clothing[outfit.lowerArm]
		local upperLegColor = clothing[outfit.upperLeg]
		local lowerLegColor = clothing[outfit.lowerLeg]
		part(side .. "UpperArm", Vector3.new(aw, ua, aw), upperArmColor)
		part(side .. "LowerArm", Vector3.new(aw * 0.9, la, aw * 0.9), lowerArmColor)
		part(side .. "Hand", Vector3.new(aw, 0.55, aw), accent, "Leather")
		part(side .. "UpperLeg", Vector3.new(lw, ul, lw), upperLegColor)
		part(side .. "LowerLeg", Vector3.new(lw * 0.9, ll, lw * 0.9), lowerLegColor)
		part(side .. "Foot", Vector3.new(lw * 1.1, 0.4, lw * 1.6), accent, "Leather")

		joint(
			side .. "Shoulder",
			Vector3.new(sign * (tw + aw / 2), upperH / 2 - math.min(aw, upperH) / 2, 0),
			Vector3.new(0, ua / 2, 0)
		)
		joint(side .. "Elbow", Vector3.new(0, -ua / 2, 0), Vector3.new(0, la / 2, 0))
		joint(side .. "Wrist", Vector3.new(0, -la / 2, 0), Vector3.new(0, 0.275, 0))
		joint(
			side .. "Hip",
			Vector3.new(sign * math.max(0.3, 1.9 * tw / 2 - lw / 2), -lowerH / 2, 0),
			Vector3.new(0, ul / 2, 0)
		)
		joint(side .. "Knee", Vector3.new(0, -ul / 2, 0), Vector3.new(0, ll / 2, 0))
		joint(side .. "Ankle", Vector3.new(0, -ll / 2, 0), Vector3.new(0, 0.2, 0.15 * lw))
	end

	local accessories = {}
	local function accessory(
		parent: string,
		name: string,
		size: Vector3,
		offset: Vector3,
		color: Color3,
		shape: Enum.PartType?
	)
		table.insert(accessories, {
			parent = parent,
			name = name,
			size = size * s,
			offset = CFrame.new(offset * s),
			color = color,
			shape = shape or Enum.PartType.Block,
		})
	end

	-- Simple face, always visible from the front.
	for _, sign in { -1, 1 } do
		accessory(
			"Head",
			"Eye",
			Vector3.new(hs * 0.13, hs * 0.18, 0.08),
			Vector3.new(sign * hs * 0.23, hs * 0.1, -hs / 2 - 0.02),
			AssetManifest.Colors.Face
		)
	end
	accessory(
		"Head",
		"Smile",
		Vector3.new(hs * 0.36, hs * 0.07, 0.08),
		Vector3.new(0, -hs * 0.22, -hs / 2 - 0.02),
		AssetManifest.Colors.Face
	)
	accessory("LowerTorso", "Belt", Vector3.new(1.95 * tw, 0.22 * th, 1.05 * td), Vector3.zero, accent)
	accessory(
		"UpperTorso",
		"ChestBadge",
		Vector3.new(0.5 * tw, 0.5 * th, 0.08),
		Vector3.new(0, 0.15 * th, -1.1 * td / 2 - 0.03),
		accent
	)
	accessory("UpperTorso", "Collar", Vector3.new(0.8, 0.18, 0.8), Vector3.new(0, upperH / 2 - 0.02, 0), accent)

	local item = CharacterConfig.Accessories[c.accessory]
	if item == "Top Hat" then
		accessory("Head", "HatBrim", Vector3.new(hs * 1.4, 0.15, hs * 1.4), Vector3.new(0, hs / 2 + 0.07, 0), accent)
		accessory(
			"Head",
			"TopHat",
			Vector3.new(hs * 0.85, hs * 0.8, hs * 0.85),
			Vector3.new(0, hs / 2 + hs * 0.4, 0),
			outfitColor
		)
	elseif item == "Crown" then
		accessory("Head", "CrownBase", Vector3.new(hs * 0.9, 0.25, hs * 0.9), Vector3.new(0, hs / 2 + 0.12, 0), accent)
		for _, x in { -1, 0, 1 } do
			for _, z in { -1, 1 } do
				accessory(
					"Head",
					"CrownPoint",
					Vector3.new(0.22, 0.45, 0.22),
					Vector3.new(x * hs * 0.36, hs / 2 + 0.45, z * hs * 0.36),
					accent
				)
			end
		end
	elseif item == "Cape" then
		local depth = 1.1 * td
		accessory(
			"UpperTorso",
			"Cape",
			Vector3.new(1.9 * tw, 2.8 * th, 0.12),
			Vector3.new(0, upperH / 2 - 1.4 * th, depth / 2 + 0.12),
			accent
		)
		accessory(
			"Head",
			"Mask",
			Vector3.new(hs * 1.02, hs * 0.3, 0.08),
			Vector3.new(0, hs * 0.12, -hs / 2 - 0.01),
			outfitColor
		)
	elseif item == "Cap" then
		accessory(
			"Head",
			"Cap",
			Vector3.new(hs * 1.05, hs * 0.3, hs * 1.05),
			Vector3.new(0, hs / 2 + hs * 0.12, 0),
			outfitColor
		)
		accessory("Head", "CapBrim", Vector3.new(hs, 0.12, hs * 0.6), Vector3.new(0, hs / 2, -hs * 0.72), accent)
	elseif item == "Scarf" then
		accessory(
			"UpperTorso",
			"Scarf",
			Vector3.new(1.3 * tw, 0.3, 1.15 * td),
			Vector3.new(0, upperH / 2 - 0.1, 0),
			accent
		)
		accessory(
			"UpperTorso",
			"ScarfTail",
			Vector3.new(0.4, 1.1 * th, 0.15),
			Vector3.new(0.4 * tw, upperH / 2 - 0.6 * th, -1.1 * td / 2 - 0.1),
			accent
		)
	end

	return {
		parts = parts,
		joints = joints,
		accessories = accessories,
		pelvisHeight = (ul + ll + 0.4 + lowerH / 2) * s,
		height = (ul + ll + 0.4 + lowerH + upperH + hs) * s,
		scale = s,
	}
end

-- Forward kinematics: returns the CFrame of every body part.
function Rig.solve(desc: any, root: CFrame, angles: any): any
	local frames: any = { LowerTorso = root }
	for _, j in PoseConfig.Joints do
		local offsets = desc.joints[j.name]
		frames[j.child] = frames[j.parent]
			* CFrame.new(offsets.a0)
			* Rig.rotation(angles and angles[j.name])
			* CFrame.new(-offsets.a1)
	end
	return frames
end

-- Builds an anchored-or-unanchored visual model. Server adds physics afterwards.
function Rig.createVisual(character: any, root: CFrame, angles: any, anchored: boolean): (Model, any)
	local desc = Rig.describe(character)
	local frames = Rig.solve(desc, root, angles)
	local model = Instance.new("Model")
	model.Name = "Wrestler"
	local parts: any = {}

	for _, name in Rig.Order do
		local info = desc.parts[name]
		local p = Instance.new("Part")
		p.Name = name
		p.Size = info.size
		p.Color = info.color
		AssetManifest.apply(p, info.material)
		p.TopSurface = Enum.SurfaceType.Smooth
		p.BottomSurface = Enum.SurfaceType.Smooth
		p.CFrame = frames[name]
		p.Anchored = anchored
		p.CustomPhysicalProperties = PhysicalProperties.new(0.7, 0.15, 0.1, 1, 1)
		p.Parent = model
		parts[name] = p
	end

	for _, a in desc.accessories do
		local p = Instance.new("Part")
		p.Name = a.name
		p.Shape = a.shape
		p.Size = Vector3.new(math.max(0.05, a.size.X), math.max(0.05, a.size.Y), math.max(0.05, a.size.Z))
		p.Color = a.color
		local material = if a.name == "Eye" or a.name == "Smile"
			then "Skin"
			elseif string.find(a.name, "Crown") or a.name == "Belt" then "Metal"
			else "Fabric"
		AssetManifest.apply(p, material)
		p.CFrame = parts[a.parent].CFrame * a.offset
		p.CanCollide = false
		p.CanTouch = false
		p.CanQuery = false
		p.Massless = true
		p.Anchored = anchored
		p:SetAttribute("Cosmetic", true)
		p.Parent = model
		if not anchored then
			local weld = Instance.new("WeldConstraint")
			weld.Part0 = parts[a.parent]
			weld.Part1 = p
			weld.Parent = p
		end
	end
	model.PrimaryPart = parts.LowerTorso
	return model, desc
end

return Rig
