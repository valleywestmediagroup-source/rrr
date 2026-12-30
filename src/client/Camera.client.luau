local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local GameConfig = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("GameConfig"))

local player = Players.LocalPlayer

-- Every player starts from the same elevated angle, looking toward -Z.
-- Holding the middle mouse button orbits around the ring center and keeps that angle after release.
local center = Vector3.new(0, GameConfig.MatTop, 0)
local defaultDir = Vector3.new(0, 1, 0.62).Unit
local yaw = math.atan2(defaultDir.X, defaultDir.Z)
local pitch = math.asin(math.clamp(defaultDir.Y, -1, 1))
local zoom = 1
local orbiting = false
local previousBehavior = Enum.MouseBehavior.Default

local MIN_PITCH = math.rad(28)
local MAX_PITCH = math.rad(78)

local function editingPreview(): boolean
	return player:GetAttribute("EditingWrestler") == true
end

UserInputService.InputBegan:Connect(function(input, processed)
	if processed then
		return
	end
	if input.UserInputType == Enum.UserInputType.MouseButton3 and not editingPreview() then
		orbiting = true
		previousBehavior = UserInputService.MouseBehavior
		UserInputService.MouseBehavior = Enum.MouseBehavior.LockCurrentPosition
		player:SetAttribute("OrbitingCamera", true)
	end
end)

UserInputService.InputChanged:Connect(function(input)
	if orbiting and input.UserInputType == Enum.UserInputType.MouseMovement then
		yaw -= input.Delta.X * 0.008
		pitch = math.clamp(pitch + input.Delta.Y * 0.006, MIN_PITCH, MAX_PITCH)
	elseif input.UserInputType == Enum.UserInputType.MouseWheel and not editingPreview() then
		zoom = math.clamp(zoom - input.Position.Z * 0.08, 0.65, 1.45)
	end
end)

UserInputService.InputEnded:Connect(function(input)
	if input.UserInputType == Enum.UserInputType.MouseButton3 and orbiting then
		orbiting = false
		player:SetAttribute("OrbitingCamera", false)
		UserInputService.MouseBehavior = previousBehavior
	end
end)

local function update()
	local camera = workspace.CurrentCamera
	if not camera then
		return
	end
	camera.CameraType = Enum.CameraType.Scriptable
	camera.FieldOfView = 50
	local viewport = camera.ViewportSize
	local aspect = if viewport.Y > 0 then viewport.X / viewport.Y else 16 / 9
	local vertical = math.rad(camera.FieldOfView)
	local horizontal = 2 * math.atan(math.tan(vertical / 2) * aspect)
	local limiting = math.min(vertical, horizontal)
	-- Frame every wrestler: center on them and pull back when they spread out.
	local sum = Vector3.zero
	local count = 0
	local points = {}
	local arena = workspace:FindFirstChild("WrestlingArena")
	for _, model in workspace:GetChildren() do
		if model:IsA("Model") and model:GetAttribute("Health") ~= nil and model ~= arena then
			local root = model.PrimaryPart
				or model:FindFirstChild("HumanoidRootPart")
				or model:FindFirstChildWhichIsA("BasePart")
			if root then
				table.insert(points, root.Position)
				sum += root.Position
				count += 1
			end
		end
	end
	local spread = 0
	local focus = center
	if count > 0 and not editingPreview() then
		local middle = sum / count
		for _, p in points do
			spread = math.max(spread, (Vector3.new(p.X, 0, p.Z) - Vector3.new(middle.X, 0, middle.Z)).Magnitude)
		end
		focus = center:Lerp(Vector3.new(middle.X, center.Y, middle.Z), 0.6)
	end
	local extent = math.max(GameConfig.RingSize * 0.72, spread * 2 + 14)
	local distance = extent / math.tan(limiting / 2) * zoom
	local cp = math.cos(pitch)
	local offset = Vector3.new(math.sin(yaw) * cp, math.sin(pitch), math.cos(yaw) * cp)
	camera.CFrame = CFrame.lookAt(focus + offset * distance, focus)
	camera.Focus = CFrame.new(focus)
end

RunService:BindToRenderStep("FixedRingCamera", Enum.RenderPriority.Camera.Value + 1, update)
update()
