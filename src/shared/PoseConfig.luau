-- Pose angles are degrees, stored as { x, y, z }.
-- The wrestler faces -Z. Positive X swings a hanging arm or leg forward (-Z).
-- Positive Z swings a hanging limb toward the wrestler's right (+X).
local CharacterConfig = require(script.Parent.CharacterConfig)
local PoseConfig = {}

PoseConfig.Joints = {
	{
		name = "Waist",
		parent = "LowerTorso",
		child = "UpperTorso",
		hinge = false,
		limit = 40,
		torso = true,
		twist = 35,
	},
	{ name = "Neck", parent = "UpperTorso", child = "Head", hinge = false, limit = 50, twist = 50 },
	{ name = "LeftShoulder", parent = "UpperTorso", child = "LeftUpperArm", hinge = false, limit = 160 },
	{ name = "LeftElbow", parent = "LeftUpperArm", child = "LeftLowerArm", hinge = true, limit = 150 },
	{ name = "LeftWrist", parent = "LeftLowerArm", child = "LeftHand", hinge = true, limit = 80 },
	{ name = "RightShoulder", parent = "UpperTorso", child = "RightUpperArm", hinge = false, limit = 160 },
	{ name = "RightElbow", parent = "RightUpperArm", child = "RightLowerArm", hinge = true, limit = 150 },
	{ name = "RightWrist", parent = "RightLowerArm", child = "RightHand", hinge = true, limit = 80 },
	{ name = "LeftHip", parent = "LowerTorso", child = "LeftUpperLeg", hinge = false, limit = 120 },
	{ name = "LeftKnee", parent = "LeftUpperLeg", child = "LeftLowerLeg", hinge = true, limit = 150 },
	{ name = "LeftAnkle", parent = "LeftLowerLeg", child = "LeftFoot", hinge = true, limit = 80 },
	{ name = "RightHip", parent = "LowerTorso", child = "RightUpperLeg", hinge = false, limit = 120 },
	{ name = "RightKnee", parent = "RightUpperLeg", child = "RightLowerLeg", hinge = true, limit = 150 },
	{ name = "RightAnkle", parent = "RightLowerLeg", child = "RightFoot", hinge = true, limit = 80 },
}

PoseConfig.Idle = {
	LeftShoulder = { 10, 0, -12 },
	RightShoulder = { 10, 0, 12 },
	LeftElbow = { 25, 0, 0 },
	RightElbow = { 25, 0, 0 },
}

PoseConfig.Keys = {
	Enum.KeyCode.One,
	Enum.KeyCode.Two,
	Enum.KeyCode.Three,
	Enum.KeyCode.Four,
	Enum.KeyCode.Five,
	Enum.KeyCode.Six,
}
PoseConfig.GamepadKeys = {
	Enum.KeyCode.DPadUp,
	Enum.KeyCode.DPadRight,
	Enum.KeyCode.DPadDown,
	Enum.KeyCode.DPadLeft,
	Enum.KeyCode.ButtonL1,
	Enum.KeyCode.ButtonR1,
}

PoseConfig.Poses = {
	{
		name = "Big Flex",
		wins = 0,
		points = 0,
		joints = {
			LeftShoulder = { 0, 0, -90 },
			RightShoulder = { 0, 0, 90 },
			-- Flexed elbows: positive X moves forearms forward.
			LeftElbow = { 110, 0, 0 },
			RightElbow = { 110, 0, 0 },
			Neck = { 15, 0, 0 },
			LeftHip = { 0, 0, -15 },
			RightHip = { 0, 0, 15 },
		},
	},
	{
		name = "Punch",
		wins = 0,
		points = 0,
		attack = { limb = "RightHand" },
		joints = {
			RightShoulder = { 90, 0, 0 },
			RightElbow = { 0, 0, 0 },
			LeftShoulder = { 45, 0, -15 },
			LeftElbow = { 100, 0, 0 },
			Waist = { -10, 20, 0 },
		},
	},
	{
		name = "Kick",
		wins = 0,
		points = 0,
		attack = { limb = "LeftFoot" },
		joints = {
			LeftHip = { 85, 0, 0 },
			LeftKnee = { 0, 0, 0 },
			RightKnee = { -15, 0, 0 },
			LeftShoulder = { 0, 0, -60 },
			RightShoulder = { 0, 0, 60 },
			Waist = { 15, 0, 0 },
		},
	},
	{
		name = "Star Pose",
		wins = 1,
		points = 20,
		attack = { limb = "RightHand", area = true },
		joints = {
			LeftShoulder = { 0, 0, -140 },
			RightShoulder = { 0, 0, 140 },
			LeftHip = { 0, 0, -35 },
			RightHip = { 0, 0, 35 },
			Neck = { 20, 0, 0 },
		},
	},
	{
		name = "Skyward Hero",
		wins = 2,
		points = 50,
		attack = { limb = "RightHand" },
		joints = {
			RightShoulder = { 160, 0, 10 },
			LeftShoulder = { -35, 0, -35 },
			LeftElbow = { 90, 0, 0 },
			LeftHip = { 35, 0, 0 },
			LeftKnee = { -30, 0, 0 },
			RightHip = { -20, 0, 0 },
		},
	},
	{
		name = "Chicken Dance",
		wins = 3,
		points = 100,
		attack = { limb = "LeftHand", area = true },
		joints = {
			LeftShoulder = { 0, 0, -45 },
			RightShoulder = { 0, 0, 45 },
			LeftElbow = { 120, 0, 0 },
			RightElbow = { 120, 0, 0 },
			Waist = { -30, 0, 0 },
			LeftHip = { 60, 0, -10 },
			LeftKnee = { -100, 0, 0 },
			Neck = { 0, 35, 20 },
		},
	},
}

function PoseConfig.sanitizeJoints(input: any): any
	local src = if type(input) == "table" then input else {}
	local result = {}
	for _, j in PoseConfig.Joints do
		local raw = src[j.name]
		local angles = { 0, 0, 0 }
		if type(raw) == "table" then
			for axis = 1, 3 do
				if (not j.hinge or axis == 1) and CharacterConfig.isNumber(raw[axis]) then
					angles[axis] = math.clamp(raw[axis], -j.limit, j.limit)
				end
			end
		end
		if not j.hinge then
			-- Twist around the vertical body axis; keep the combined tilt within the joint cone.
			local twist = j.twist or 70
			angles[2] = math.clamp(angles[2], -twist, twist)
			local tilt = math.sqrt(angles[1] ^ 2 + angles[3] ^ 2)
			-- CFrame.Angles order differs slightly from a simple cone; leave a small margin below.
			if tilt > j.limit then
				angles[1] *= j.limit / tilt
				angles[3] *= j.limit / tilt
			end
		end
		result[j.name] = angles
	end
	return result
end

function PoseConfig.isSlot(slot: any): boolean
	return CharacterConfig.isNumber(slot) and slot % 1 == 0 and slot >= 1 and slot <= #PoseConfig.Poses
end

return PoseConfig
