--!nonstrict
-- Dumps arena, wrestlers and poses from the headless world for preview rendering.
local fs = require("@lune/fs")
local process = require("@lune/process")
local serde = require("@lune/serde")
local roblox = require("@lune/roblox")
local World = require("../../../harness/World")

local protoDir, outPath = process.args[1], process.args[2]
local w = World.new({})

-- Supply Humanoid methods missing from this version of the headless harness.
local groups = {}
local original = w._getClassMethod
w._getClassMethod = function(self, className, key)
	local found = original(self, className, key)
	if found then
		return found
	end
	if className == "Humanoid" and (key == "SetStateEnabled" or key == "ChangeState" or key == "GetState") then
		return function() end
	end
	if className == "PhysicsService" then
		if key == "IsCollisionGroupRegistered" then
			return function(_, name)
				return groups[name] == true
			end
		elseif key == "RegisterCollisionGroup" then
			return function(_, name)
				groups[name] = true
			end
		elseif key == "CollisionGroupSetCollidable" then
			return function() end
		end
	end
	if (className == "Part" or className == "BasePart") and key == "SetNetworkOwner" then
		return function() end
	end
	return nil
end

w:LoadPrototype(protoDir)
w:StartServer()
w:AddPlayer("PreviewOne", { displayName = "Red Wrestler" })
w:StepFrames(20, 1 / 60)

local shared = w:Find("ReplicatedStorage.Shared")
local C = w:RequireModule(shared.CharacterConfig)
local P = w:RequireModule(shared.PoseConfig)
local Rig = w:RequireModule(shared.Rig)
local Vec, CF = roblox.Vector3, roblox.CFrame

local function partsOf(model, offset)
	local parts = {}
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") and (d.Transparency or 0) < 1 then
			local cf = d.CFrame
			if offset then
				cf = offset * cf
			end
			local c = d.Color
			table.insert(parts, {
				name = d.Name,
				shape = tostring(d.Shape),
				material = tostring(d.Material),
				size = { d.Size.X, d.Size.Y, d.Size.Z },
				cf = { cf:GetComponents() },
				color = { math.floor(c.R * 255 + .5), math.floor(c.G * 255 + .5), math.floor(c.B * 255 + .5) },
			})
		end
	end
	return parts
end

local ws = w:Find("Workspace")
local out = { arena = {}, poses = {}, characters = {} }
for _, part in partsOf(ws:FindFirstChild("WrestlingArena")) do
	if string.sub(part.name, 1, 10) ~= "ArenaLight" then
		table.insert(out.arena, part)
	end
end

local function variant(i)
	local c = C.default()
	if i == 2 then
		c.body.HeadSize = 1.7
		c.body.UpperArmLength = 1.6
		c.body.TorsoWidth = 0.8
		c.cosmetics.outfit = 2
		c.cosmetics.outfitColor = 4
		c.cosmetics.accessory = 5
	elseif i == 3 then
		c.body.OverallScale = 1.3
		c.body.ArmThickness = 1.8
		c.body.LegThickness = 1.7
		c.body.TorsoWidth = 1.6
		c.cosmetics.outfit = 3
		c.cosmetics.outfitColor = 7
		c.cosmetics.accessory = 4
		c.cosmetics.skin = 2
	elseif i == 4 then
		c.body.UpperLegLength = 1.6
		c.body.LowerLegLength = 1.4
		c.body.KneePlacement = 0.15
		c.cosmetics.outfit = 4
		c.cosmetics.outfitColor = 6
		c.cosmetics.accentColor = 4
		c.cosmetics.accessory = 2
	elseif i == 5 then
		c.body.OverallScale = 0.75
		c.cosmetics.outfitColor = 8
		c.cosmetics.accessory = 3
	elseif i == 6 then
		c.cosmetics.outfitColor = 9
		c.cosmetics.accentColor = 3
		c.cosmetics.accessory = 6
	else
		c.cosmetics.accessory = 2
	end
	return c
end

local top = 4
for i = 1, 2 do
	local c = variant(i)
	local d = Rig.describe(c)
	local pos = if i == 1 then Vec.new(-3.5, top + d.pelvisHeight, 8) else Vec.new(3.5, top + d.pelvisHeight, 8)
	local model = Rig.createVisual(c, CF.new(pos) * CF.Angles(0, math.pi, 0), P.sanitizeJoints(P.Poses[if i == 1 then 1 else 2].joints), true)
	for _, part in partsOf(model) do
		table.insert(out.arena, part)
	end
end

for i, pose in P.Poses do
	local c = variant(1)
	local model = Rig.createVisual(c, CF.identity, P.sanitizeJoints(pose.joints), true)
	table.insert(out.poses, { name = pose.name, parts = partsOf(model) })
end
for i = 1, 6 do
	local c = variant(i)
	local d = Rig.describe(c)
	local model = Rig.createVisual(c, CF.new(0, d.pelvisHeight, 0), P.Idle, true)
	table.insert(out.characters, { name = C.Outfits[c.cosmetics.outfit], parts = partsOf(model) })
end

fs.writeFile(outPath, serde.encode("json", out))
print("preview data written")
