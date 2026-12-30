local ReplicatedStorage = game:GetService("ReplicatedStorage")
local PhysicsService = game:GetService("PhysicsService")
local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local AssetManifest = require(ReplicatedStorage.Shared.AssetManifest)
local MatchSettings = require(ReplicatedStorage.Shared.MatchSettings)
local RopeVisual = require(ReplicatedStorage.Shared.RopeVisual)
local C = AssetManifest.Colors
local Ring = {}

local function block(parent: Instance, name: string, size: Vector3, cf: CFrame, color: Color3, collide: boolean?): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Size = size
	p.CFrame = cf
	p.Color = color
	p.Anchored = true
	p.CanCollide = collide ~= false
	AssetManifest.apply(p, "Fabric")
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Parent = parent
	return p
end

function Ring.build(settings: any?): Model
	local old = workspace:FindFirstChild("WrestlingArena")
	if old then
		old:Destroy()
	end
	local arena = Instance.new("Model")
	arena.Name = "WrestlingArena"
	local chosen = MatchSettings.sanitize(settings)
	local cage = chosen.CageMatch == true
	local _, _, ropeBounce = MatchSettings.rope(chosen)
	arena:SetAttribute("RopeBounce", ropeBounce)
	local postHeight = if cage then 16 else 7
	local turnbuckleHeight = if cage then 13 else 4.8
	local ropeLevels = if cage then 12 else 3
	arena:SetAttribute("CageMatch", cage)
	arena:SetAttribute("RopeSpringiness", chosen.RopeSpringiness)
	local size = GameConfig.RingSize
	local top = GameConfig.MatTop
	local half = size / 2

	local floor = block(arena, "ArenaFloor", Vector3.new(size + 60, 2, size + 60), CFrame.new(0, -1, 0), C.Floor)
	AssetManifest.apply(floor, "Concrete")
	block(arena, "RingBase", Vector3.new(size + 4, top - 1, size + 4), CFrame.new(0, (top - 1) / 2, 0), C.RingBase)
	local mat = block(arena, "Mat", Vector3.new(size + 4, 1, size + 4), CFrame.new(0, top - 0.5, 0), C.Mat)
	mat.CustomPhysicalProperties = PhysicalProperties.new(0.7, 0.2, 0.1, 1, 1)

	local function decal(name: string, s: Vector3, cf: CFrame, color: Color3): Part
		local p = block(arena, name, s, cf, color, false)
		p.CanTouch = false
		p.CanQuery = false
		return p
	end

	-- Center emblem: cylinders use their local X axis, so rotate to lay flat.
	local center = decal(
		"CenterCircle",
		Vector3.new(0.04, 12, 12),
		CFrame.new(0, top + 0.02, 0) * CFrame.Angles(0, 0, math.pi / 2),
		C.EmblemOuter
	)
	center.Shape = Enum.PartType.Cylinder
	local inner = decal(
		"CenterInner",
		Vector3.new(0.05, 9, 9),
		CFrame.new(0, top + 0.04, 0) * CFrame.Angles(0, 0, math.pi / 2),
		C.EmblemInner
	)
	inner.Shape = Enum.PartType.Cylinder

	local corners = {
		{ v = Vector3.new(-half, top, -half), color = C.RedCorner },
		{ v = Vector3.new(half, top, -half), color = C.BlueCorner },
		{ v = Vector3.new(half, top, half), color = C.RedCorner },
		{ v = Vector3.new(-half, top, half), color = C.BlueCorner },
	}
	for i, corner in corners do
		block(
			arena,
			"Post" .. i,
			Vector3.new(1.2, postHeight, 1.2),
			CFrame.new(corner.v + Vector3.new(0, postHeight / 2, 0)),
			C.Metal,
			true
		)
		block(
			arena,
			"Turnbuckle" .. i,
			Vector3.new(2, turnbuckleHeight, 2),
			CFrame.new(corner.v + Vector3.new(0, turnbuckleHeight / 2 + 0.6, 0)),
			corner.color,
			true
		)
		local p = corner.v * Vector3.new(0.72, 0, 0.72)
		decal("CornerPad" .. i, Vector3.new(5, 0.04, 5), CFrame.new(p.X, top + 0.02, p.Z), corner.color)
	end

	-- Ropes: one straight, anchored, invisible, solid collider per level and side.
	-- The visible rope is a smooth rubber tube between the posts; clients animate its deflection.
	if not PhysicsService:IsCollisionGroupRegistered("RingRopes") then
		PhysicsService:RegisterCollisionGroup("RingRopes")
	end
	PhysicsService:CollisionGroupSetCollidable("RingRopes", "RingRopes", false)
	PhysicsService:CollisionGroupSetCollidable("RingRopes", "Default", false)

	for i = 1, 4 do
		local a = corners[i].v
		local b = corners[i % 4 + 1].v
		for level = 1, ropeLevels do
			local spacing = if cage then (postHeight - 1.2) / ropeLevels else 1.2
			local offset = Vector3.new(0, 1.2 + spacing * (level - 1), 0)
			local start, finish = a + offset, b + offset
			local span = (finish - start).Magnitude
			local thickness = if cage then 0.3 else 0.4
			local collider = block(
				arena,
				"Rope" .. i .. "_" .. level,
				Vector3.new(span, thickness, thickness),
				CFrame.lookAt((start + finish) / 2, finish) * CFrame.Angles(0, math.pi / 2, 0),
				if level == 2 then C.White else C.Rope,
				true
			)
			collider.Transparency = 1
			collider.Anchored = true
			collider.CollisionGroup = "RingRopes"
			collider:SetAttribute("RopeSegment", true)
			collider:SetAttribute("RopeSide", i)
			collider:SetAttribute("RopeLevel", level)

			-- Outward horizontal direction, perpendicular to this side of the ring.
			local mid = (start + finish) / 2
			local outward = if i % 2 == 1
				then Vector3.new(0, 0, if mid.Z < 0 then -1 else 1)
				else Vector3.new(if mid.X < 0 then -1 else 1, 0, 0)
			local color = if level % 2 == 0 then C.White else C.Rope
			RopeVisual.build(collider, start, finish, outward, thickness, color, cage)
		end
		decal(
			"Boundary" .. i,
			if i % 2 == 1 then Vector3.new(size, 0.04, 0.4) else Vector3.new(0.4, 0.04, size),
			CFrame.new((a + b) / 2 + Vector3.new(0, 0.02, 0)),
			C.Boundary
		)
	end

	-- Colorful arena seating around the ring.
	local palette = C.Seats
	for side = 1, 4 do
		for row = 1, 3 do
			for seat = -4, 4 do
				local distance = half + 12 + row * 3
				local height = row * 1.5
				local cf = CFrame.Angles(0, (side - 1) * math.pi / 2, 0) * CFrame.new(seat * 6, height / 2, distance)
				block(
					arena,
					"Seat",
					Vector3.new(4.5, height, 2.2),
					cf,
					palette[(seat + row + side) % #palette + 1],
					true
				)
			end
		end
	end

	for _, part in arena:GetChildren() do
		if part:IsA("BasePart") then
			if string.sub(part.Name, 1, 4) == "Post" then
				AssetManifest.apply(part, "Metal")
			elseif string.sub(part.Name, 1, 4) == "Seat" or part.Name == "RingBase" then
				AssetManifest.apply(part, "Wood")
			end
		end
	end

	-- Spotlights mounted above the corners, aimed at the mat.
	for i, corner in corners do
		local lamp = block(
			arena,
			"ArenaLight" .. i,
			Vector3.new(2, 1, 2),
			CFrame.lookAt(corner.v * Vector3.new(1.1, 0, 1.1) + Vector3.new(0, 22, 0), Vector3.new(0, top, 0)),
			C.White,
			false
		)
		AssetManifest.apply(lamp, "Glow")
		lamp.CanTouch = false
		lamp.CanQuery = false
		local light = Instance.new("SpotLight")
		light.Face = Enum.NormalId.Front
		light.Angle = 100
		light.Range = 60
		light.Brightness = 1.5
		light.Parent = lamp
	end

	-- Invisible solid walls around the outer edge of the arena floor.
	local edge = (size + 60) / 2 - 1
	local wallHeight = 40
	local walls = {
		{ Vector3.new(edge * 2 + 2, wallHeight, 2), CFrame.new(0, wallHeight / 2, edge) },
		{ Vector3.new(edge * 2 + 2, wallHeight, 2), CFrame.new(0, wallHeight / 2, -edge) },
		{ Vector3.new(2, wallHeight, edge * 2 + 2), CFrame.new(edge, wallHeight / 2, 0) },
		{ Vector3.new(2, wallHeight, edge * 2 + 2), CFrame.new(-edge, wallHeight / 2, 0) },
	}
	for i, w in walls do
		local wall = block(arena, "ArenaWall" .. i, w[1], w[2], C.Floor, true)
		wall.Transparency = 1
		wall.CanQuery = false
	end

	if cage then
		-- Invisible ceiling just above the top rope so nobody can be launched over the cage.
		local ceiling = block(
			arena,
			"CageCeiling",
			Vector3.new(size + 4, 1, size + 4),
			CFrame.new(0, top + postHeight + 1.2, 0),
			C.Floor,
			true
		)
		ceiling.Transparency = 1
		ceiling.CanQuery = false
	end

	arena.Parent = workspace
	return arena
end

function Ring.spawnFrame(index: number, pelvisHeight: number): CFrame
	-- Six spots spaced evenly around the ring, facing the center.
	local count = GameConfig.MaxFighters
	local radius = GameConfig.RingSize * 0.3
	local angle = (index - 1) % count / count * math.pi * 2 + math.pi / 4
	local p = Vector3.new(math.cos(angle) * radius, GameConfig.MatTop + pelvisHeight + 0.2, math.sin(angle) * radius)
	return CFrame.lookAt(p, Vector3.new(0, p.Y, 0))
end

function Ring.waitingFrame(pelvisHeight: number): CFrame
	local p = Vector3.new(0, GameConfig.MatTop + pelvisHeight + 0.2, 0)
	return CFrame.lookAt(p, p + Vector3.new(0, 0, -1))
end

return Ring
