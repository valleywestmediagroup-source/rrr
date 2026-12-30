-- Procedural animation clips drive the ragdoll's motors.
-- Each pose starts with a small wind-up, snaps into the pose, and settles back.
local PoseConfig = require(script.Parent.PoseConfig)
local Animations = {}

local zero = { 0, 0, 0 }

local function smooth(t: number): number
	t = math.clamp(t, 0, 1)
	return t * t * (3 - 2 * t)
end

function Animations.blend(a: any, b: any, t: number): any
	local alpha = smooth(t)
	local result = {}
	for _, j in PoseConfig.Joints do
		local x = a[j.name] or zero
		local y = b[j.name] or zero
		result[j.name] = {
			x[1] + (y[1] - x[1]) * alpha,
			x[2] + (y[2] - x[2]) * alpha,
			x[3] + (y[3] - x[3]) * alpha,
		}
	end
	return result
end

function Animations.walk(phase: number, amount: number): any
	local result = Animations.blend(PoseConfig.Idle, PoseConfig.Idle, 0)
	local swing = math.sin(phase) * amount
	result.LeftHip = { 30 * swing, 0, 0 }
	result.RightHip = { -30 * swing, 0, 0 }
	result.LeftKnee = { -math.max(0, -swing) * 35, 0, 0 }
	result.RightKnee = { -math.max(0, swing) * 35, 0, 0 }
	result.LeftAnkle = { 0, 0, 0 }
	result.RightAnkle = { 0, 0, 0 }
	result.LeftShoulder = { 10 - 25 * swing, 0, -12 }
	result.RightShoulder = { 10 + 25 * swing, 0, 12 }
	result.Waist = { 0, 6 * swing, 0 }
	return result
end

Animations.Grab = {
	LeftShoulder = { 85, 0, -8 },
	RightShoulder = { 85, 0, 8 },
	LeftElbow = { 25, 0, 0 },
	RightElbow = { 25, 0, 0 },
	Waist = { -10, 0, 0 },
}

function Animations.pose(from: any, target: any, elapsed: number, duration: number, speed: number?): any
	local windup = 0.08 / (speed or 1)
	local strikeEnd = 0.2 / (speed or 1)
	local settle = 0.3
	if elapsed < windup then
		return Animations.blend(from, target, elapsed / windup * 0.25)
	elseif elapsed < strikeEnd then
		return Animations.blend(from, target, 0.25 + 0.75 * (elapsed - windup) / (strikeEnd - windup))
	elseif elapsed < duration - settle then
		-- A small triumphant wobble keeps the held pose alive.
		local result = Animations.blend(target, target, 0)
		local neck = result.Neck
		neck[3] = math.clamp(neck[3] + math.sin(elapsed * 9) * 4, -50, 50)
		return result
	end
	return Animations.blend(target, PoseConfig.Idle, (elapsed - (duration - settle)) / settle)
end

return Animations
