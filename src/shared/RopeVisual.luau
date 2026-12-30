-- Shared geometry for continuous, purely visual rubber ropes.
-- Collision belongs only to the separate straight collider.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local AssetManifest = require(ReplicatedStorage.Shared.AssetManifest)
local RopeVisual = {}

function RopeVisual.point(
	start: Vector3,
	finish: Vector3,
	outward: Vector3,
	u: number,
	offset: number,
	alpha: number
): Vector3
	local base = start:Lerp(finish, u)
	local sag = math.sin(u * math.pi) * 0.08
	local a = math.clamp(alpha, 0.05, 0.95)
	local w = if u <= a then u / a else (1 - u) / (1 - a)
	w = math.sin(math.clamp(w, 0, 1) * math.pi / 2)
	return base + outward * (offset * w) - Vector3.new(0, sag, 0)
end

function RopeVisual.build(
	collider: BasePart,
	start: Vector3,
	finish: Vector3,
	outward: Vector3,
	thickness: number,
	color: Color3,
	cage: boolean
): Folder
	local folder = Instance.new("Folder")
	folder.Name = "RopeVisual"
	collider:SetAttribute("RopeStart", start)
	collider:SetAttribute("RopeFinish", finish)
	collider:SetAttribute("RopeOutward", outward)
	collider:SetAttribute("RopeThickness", thickness)
	local count = if cage then AssetManifest.Rope.CageSegments else AssetManifest.Rope.Segments
	for i = 1, count do
		local p = Instance.new("Part")
		p.Name = "Tube" .. i
		p.Shape = Enum.PartType.Cylinder
		p.Anchored = true
		p.CanCollide = false
		p.CanTouch = false
		p.CanQuery = false
		p.Massless = true
		p.TopSurface = Enum.SurfaceType.Smooth
		p.BottomSurface = Enum.SurfaceType.Smooth
		p.Color = color
		AssetManifest.apply(p, AssetManifest.Rope.Material)
		if cage then
			p.Transparency = 0.3
		end
		p:SetAttribute("Index", i)
		p.Parent = folder
	end
	folder.Parent = collider
	RopeVisual.draw(collider, 0, 0.5)
	return folder
end

function RopeVisual.segments(collider: Instance): { BasePart }
	local result: { BasePart } = {}
	local folder = collider:FindFirstChild("RopeVisual")
	if folder then
		for _, child in folder:GetChildren() do
			local index = child:GetAttribute("Index")
			if child:IsA("BasePart") and type(index) == "number" then
				result[index] = child
			end
		end
	end
	return result
end

function RopeVisual.draw(collider: BasePart, offset: number, alpha: number, cached: { BasePart }?)
	local segments = cached or RopeVisual.segments(collider)
	local count = #segments
	if count == 0 then
		return
	end
	local start = collider:GetAttribute("RopeStart") :: Vector3
	local finish = collider:GetAttribute("RopeFinish") :: Vector3
	local outward = collider:GetAttribute("RopeOutward") :: Vector3
	local thickness = collider:GetAttribute("RopeThickness") :: number
	if not start or not finish or not outward or not thickness then
		return
	end
	local previous = RopeVisual.point(start, finish, outward, 0, offset, alpha)
	for i = 1, count do
		local nextPoint = RopeVisual.point(start, finish, outward, i / count, offset, alpha)
		local part = segments[i]
		if part then
			local delta = nextPoint - previous
			local length = delta.Magnitude
			if length > 0.001 then
				local x = delta.Unit
				local z = x:Cross(Vector3.yAxis).Unit
				local y = z:Cross(x).Unit
				-- Overlap adjacent pieces slightly so the bends have no visible gaps.
				part.Size = Vector3.new(length + thickness * 0.3, thickness, thickness)
				part.CFrame = CFrame.fromMatrix((previous + nextPoint) / 2, x, y, z)
			end
		end
		previous = nextPoint
	end
end

return RopeVisual
