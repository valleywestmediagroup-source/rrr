local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local RopeVisual = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("RopeVisual"))

-- On impact the rubber rope bows outward at the contact point,
-- then oscillates back with a damped spring.
local remotes = ReplicatedStorage:WaitForChild("Remotes")
local impact = remotes:WaitForChild("RopeImpact")

type State = { offset: number, velocity: number, alpha: number, segments: { BasePart } }
local states: { [BasePart]: State } = {}

local function springinessOf(): number
	local value = workspace:GetAttribute("RopeSpringiness")
	local t = if type(value) == "number" then math.clamp(value, 0, 1) else 0.5
	if workspace:GetAttribute("CageMatch") == true then
		t = math.min(1, t + 0.2)
	end
	return t
end

impact.OnClientEvent:Connect(function(rope: Instance, alpha: number, strength: number)
	if typeof(rope) ~= "Instance" or not rope:IsA("BasePart") then
		return
	end
	local springiness = springinessOf()
	local state = states[rope]
	if not state then
		state = { offset = 0, velocity = 0, alpha = 0.5, segments = RopeVisual.segments(rope) }
		states[rope] = state
	end
	state.alpha = math.clamp(alpha or 0.5, 0.05, 0.95)
	state.velocity += (strength or 0.5) * (5 + 9 * springiness)
end)

RunService.RenderStepped:Connect(function(dt)
	local springiness = springinessOf()
	local stiffness = 90 - 55 * springiness
	local damping = 9 - 5 * springiness
	local h = math.min(dt, 1 / 30)
	for rope, state in states do
		if not rope.Parent then
			states[rope] = nil
			continue
		end
		state.velocity += (-stiffness * state.offset - damping * state.velocity) * h
		state.offset = math.clamp(state.offset + state.velocity * h, -1.2, 1.8)
		if math.abs(state.offset) < 0.01 and math.abs(state.velocity) < 0.02 then
			RopeVisual.draw(rope, 0, state.alpha, state.segments)
			states[rope] = nil
		else
			RopeVisual.draw(rope, state.offset, state.alpha, state.segments)
		end
	end
end)
