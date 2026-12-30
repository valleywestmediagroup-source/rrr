local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local RunService = game:GetService("RunService")
local StarterGui = game:GetService("StarterGui")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local PoseConfig = require(Shared:WaitForChild("PoseConfig"))
local Rig = require(Shared:WaitForChild("Rig"))
local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local LocalEvents = ReplicatedStorage:WaitForChild("LocalEvents")
local player = Players.LocalPlayer

local function triggerPose(slot: number)
	if player:GetAttribute("EditingWrestler") then
		return
	end
	Remotes.TriggerPose:FireServer(slot)
end

local function triggerAction(action: string)
	if player:GetAttribute("EditingWrestler") then
		return
	end
	Remotes.Action:FireServer(action)
end

LocalEvents.PoseButton.Event:Connect(triggerPose)
LocalEvents.ActionButton.Event:Connect(triggerAction)

local poseBindings = {}
for i, key in PoseConfig.Keys do
	poseBindings[key] = i
	poseBindings[PoseConfig.GamepadKeys[i]] = i
end
local actionBindings = {
	[Enum.KeyCode.Q] = "Shove",
	[Enum.KeyCode.ButtonX] = "Shove",
	[Enum.KeyCode.E] = "Grab",
	[Enum.KeyCode.ButtonY] = "Grab",
	[Enum.KeyCode.Space] = "Flop",
	[Enum.KeyCode.ButtonA] = "Flop",
}
UserInputService.InputBegan:Connect(function(input, processed)
	if processed or UserInputService:GetFocusedTextBox() then
		return
	end
	local slot = poseBindings[input.KeyCode]
	if slot then
		triggerPose(slot)
	elseif actionBindings[input.KeyCode] then
		triggerAction(actionBindings[input.KeyCode])
	end
end)

Remotes.Impulse.OnClientEvent:Connect(function(model: Instance, delta: Vector3)
	if model ~= player.Character then
		return
	end
	for _, name in Rig.Order do
		local part = model:FindFirstChild(name)
		if part and part:IsA("BasePart") then
			part:ApplyImpulse(delta * part.AssemblyMass)
		end
	end
end)

local function down(key: Enum.KeyCode): number
	return if UserInputService:IsKeyDown(key) then 1 else 0
end

local last = Vector3.zero
local elapsed = 0
RunService.RenderStepped:Connect(function(dt)
	elapsed += dt
	local x, z = 0, 0
	if not player:GetAttribute("EditingWrestler") and not UserInputService:GetFocusedTextBox() then
		x = math.max(down(Enum.KeyCode.D), down(Enum.KeyCode.Right))
			- math.max(down(Enum.KeyCode.A), down(Enum.KeyCode.Left))
		z = math.max(down(Enum.KeyCode.S), down(Enum.KeyCode.Down))
			- math.max(down(Enum.KeyCode.W), down(Enum.KeyCode.Up))
		for _, input in UserInputService:GetGamepadState(Enum.UserInputType.Gamepad1) do
			if input.KeyCode == Enum.KeyCode.Thumbstick1 then
				local pos = input.Position
				if math.abs(pos.X) > 0.15 or math.abs(pos.Y) > 0.15 then
					x += pos.X
					z -= pos.Y
				end
			end
		end
		local touch = player:GetAttribute("TouchMove")
		if typeof(touch) == "Vector3" then
			x += touch.X
			z += touch.Z
		end
	end
	local move = Vector3.new(x, 0, z)
	if move.Magnitude > 1 then
		move = move.Unit
	end
	local changed = (move - last).Magnitude > 0.01
	if (changed and (elapsed >= 0.05 or move == Vector3.zero)) or (elapsed >= 0.3 and move ~= Vector3.zero) then
		Remotes.Move:FireServer(move)
		last = move
		elapsed = 0
	end
end)

task.spawn(function()
	-- Custom wrestlers don't use Roblox's default reset button.
	for _ = 1, 10 do
		local ok = pcall(function()
			StarterGui:SetCore("ResetButtonCallback", false)
		end)
		if ok then
			break
		end
		task.wait(0.5)
	end
end)
