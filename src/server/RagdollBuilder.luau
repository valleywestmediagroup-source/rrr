local ReplicatedStorage = game:GetService("ReplicatedStorage")
local PhysicsService = game:GetService("PhysicsService")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Rig = require(Shared.Rig)
local PoseConfig = require(Shared.PoseConfig)
local GameConfig = require(Shared.GameConfig)
local UITheme = require(Shared.UIThemeManifest)

local RagdollBuilder = {}

local function attachment(parent: BasePart, name: string, cf: CFrame): Attachment
	local a = Instance.new("Attachment")
	a.Name = name
	a.CFrame = cf
	a.Parent = parent
	return a
end

function RagdollBuilder.setPose(rig: any, angles: any, strength: number?)
	rig.angles = angles or {}
	for name, j in rig.joints do
		local value = angles and angles[name]
		-- Attachment0 (the child) aligns itself with Attachment1 (the parent).
		j.motorAnchor.CFrame = Rig.rotation(value)
		j.legacy.Transform = CFrame.identity
		j.strength = strength or 1
	end
	RagdollBuilder.updateTorque(rig)
end

function RagdollBuilder.updateTorque(rig: any)
	for _, j in rig.joints do
		local active = not rig.floppy and not rig.rigid
		j.motor.Enabled = active
		j.motor.MaxTorque = if active then j.torque * (j.strength or 1) else 0
		j.motor.Responsiveness = if (j.strength or 1) > 1 then 40 else 20
	end
end

-- Switches between the active ragdoll and the original Motor6D rig.
-- Normal play uses the active ragdoll so wrestlers always wobble.
function RagdollBuilder.setRigid(rig: any, rigid: boolean)
	rig.rigid = rigid
	for _, j in rig.joints do
		if rigid then
			j.constraint.Enabled = false
			local rotation = Rig.rotation(rig.angles and rig.angles[j.name])
			-- C0 * transform * C1^-1 must equal the desired child transform.
			j.legacy.Transform = j.basis:Inverse() * rotation * j.basis
			j.legacy.Enabled = true
		else
			j.legacy.Enabled = false
			j.constraint.Enabled = true
		end
	end
	RagdollBuilder.updateTorque(rig)
end

function RagdollBuilder.setFloppy(rig: any, floppy: boolean)
	if rig.rigid then
		RagdollBuilder.setRigid(rig, false)
	end
	rig.floppy = floppy
	rig.balance.Enabled = not floppy
	rig.support.Enabled = not floppy
	rig.velocity.Enabled = not floppy
	rig.model:SetAttribute("Floppy", floppy)
	rig.humanoid.BreakJointsOnDeath = false
	rig.humanoid:ChangeState(Enum.HumanoidStateType.Physics)
	RagdollBuilder.updateTorque(rig)
end

function RagdollBuilder.collisionGroup(index: number): string
	local max = GameConfig.MaxFighters
	for i = 1, max do
		local name = "Wrestler" .. i
		if not PhysicsService:IsCollisionGroupRegistered(name) then
			PhysicsService:RegisterCollisionGroup(name)
		end
	end
	for i = 1, max do
		for k = 1, max do
			PhysicsService:CollisionGroupSetCollidable("Wrestler" .. i, "Wrestler" .. k, i ~= k)
		end
		-- Wrestlers, including ragdoll limbs, always collide with the ring and its ropes.
		PhysicsService:CollisionGroupSetCollidable("Wrestler" .. i, "Default", true)
		if PhysicsService:IsCollisionGroupRegistered("RingRopes") then
			PhysicsService:CollisionGroupSetCollidable("Wrestler" .. i, "RingRopes", true)
		end
	end
	return "Wrestler" .. index
end

function RagdollBuilder.setOwner(rig: any, player: Player?)
	rig.owner = player
	for _, part in rig.model:GetDescendants() do
		if part:IsA("BasePart") and not part.Anchored then
			part:SetNetworkOwner(player)
		end
	end
end

function RagdollBuilder.spawn(character: any, name: string, frame: CFrame, parent: Instance?, index: number?): any
	local desc = Rig.describe(character)
	local model = Rig.createVisual(character, frame, PoseConfig.Idle, false)
	model.Name = name
	local parts: any = {}
	for _, n in Rig.Order do
		parts[n] = model:FindFirstChild(n)
	end

	local pelvis: BasePart = parts.LowerTorso
	local root = Instance.new("Part")
	root.Name = "HumanoidRootPart"
	root.Size = Vector3.new(1, 1, 1) * desc.scale
	root.CFrame = pelvis.CFrame
	root.Transparency = 1
	root.CanCollide = false
	root.CanTouch = false
	root.CanQuery = false
	root.Massless = true
	root.Parent = model
	local weld = Instance.new("WeldConstraint")
	weld.Part0 = pelvis
	weld.Part1 = root
	weld.Parent = root
	model.PrimaryPart = root

	local humanoid = Instance.new("Humanoid")
	humanoid.RigType = Enum.HumanoidRigType.R15
	humanoid.RequiresNeck = false
	humanoid.BreakJointsOnDeath = false
	humanoid.AutoRotate = false
	humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
	humanoid.AutomaticScalingEnabled = false
	humanoid.Parent = model

	-- Standard R15 scale values. The custom limb sliders further adjust individual segments.
	local body = character.body
	local scales = {
		BodyHeightScale = body.OverallScale * body.TorsoHeight,
		BodyWidthScale = body.OverallScale * body.TorsoWidth,
		BodyDepthScale = body.OverallScale * math.max(0.8, body.TorsoWidth * 0.9) * body.TorsoDepth,
		HeadScale = body.OverallScale * body.HeadSize,
		BodyProportionScale = 0,
		BodyTypeScale = 0,
	}
	for scaleName, value in scales do
		local v = Instance.new("NumberValue")
		v.Name = scaleName
		v.Value = value
		v.Parent = humanoid
	end
	-- R15 HipHeight measures from the bottom of the root part to the soles.
	humanoid.HipHeight = math.max(0, desc.pelvisHeight - root.Size.Y / 2)
	humanoid:SetStateEnabled(Enum.HumanoidStateType.GettingUp, false)
	humanoid:SetStateEnabled(Enum.HumanoidStateType.Freefall, false)
	humanoid:SetStateEnabled(Enum.HumanoidStateType.FallingDown, false)
	humanoid:SetStateEnabled(Enum.HumanoidStateType.Jumping, false)

	-- Compute the mass carried by each joint, from the outer limbs inward.
	local carried: any = {}
	for _, n in Rig.Order do
		carried[n] = parts[n]:GetMass()
	end
	for i = #PoseConfig.Joints, 1, -1 do
		local j = PoseConfig.Joints[i]
		carried[j.parent] += carried[j.child]
	end

	local rig: any = {
		model = model,
		parts = parts,
		pelvis = pelvis,
		root = root,
		desc = desc,
		joints = {},
		humanoid = humanoid,
		rigid = false,
		floppy = false,
		mass = carried.LowerTorso,
		yaw = 0,
	}

	for _, j in PoseConfig.Joints do
		local p0, p1 = parts[j.parent], parts[j.child]
		local offsets = desc.joints[j.name]

		-- Both attachments share a basis, keeping the rest pose unchanged.
		-- Hinges rotate around X. Ball sockets use the limb axis (downward) as their twist axis.
		local basis = if j.hinge
			then CFrame.identity
			else CFrame.fromMatrix(Vector3.zero, Vector3.new(0, -1, 0), Vector3.new(1, 0, 0))
		local c0 = CFrame.new(offsets.a0) * basis
		local c1 = CFrame.new(offsets.a1) * basis

		local legacy = Instance.new("Motor6D")
		legacy.Name = j.name .. "Motor6D"
		legacy.Part0 = p0
		legacy.Part1 = p1
		legacy.C0 = c0
		legacy.C1 = c1
		legacy.Parent = p1
		legacy.Enabled = false

		local a0 = attachment(p0, j.name .. "A", legacy.C0)
		local a1 = attachment(p1, j.name .. "B", legacy.C1)
		local length = math.max(p1.Size.Y, 0.8 * desc.scale)
		local torque = carried[j.child] * workspace.Gravity * (length + 0.6 * desc.scale) * 1.8

		local constraint: any
		if j.hinge then
			local hinge = Instance.new("HingeConstraint")
			hinge.LimitsEnabled = true
			hinge.LowerAngle = -j.limit
			hinge.UpperAngle = j.limit
			constraint = hinge
		else
			local ball = Instance.new("BallSocketConstraint")
			ball.LimitsEnabled = true
			ball.UpperAngle = math.min(180, j.limit + 10)
			ball.TwistLimitsEnabled = true
			local twist = j.twist or 70
			ball.TwistLowerAngle = -math.min(180, twist + 10)
			ball.TwistUpperAngle = math.min(180, twist + 10)
			ball.MaxFrictionTorque = torque * 0.015
			constraint = ball
		end
		constraint.Name = j.name
		constraint.Attachment0 = a0
		constraint.Attachment1 = a1
		constraint.Parent = p1

		local childAnchor = attachment(p1, j.name .. "PoseChild", CFrame.identity)
		local parentAnchor = attachment(p0, j.name .. "PoseTarget", CFrame.identity)
		local motor = Instance.new("AlignOrientation")
		motor.Name = j.name .. "PoseMotor"
		motor.Mode = Enum.OrientationAlignmentMode.TwoAttachment
		motor.Attachment0 = childAnchor
		motor.Attachment1 = parentAnchor
		motor.ReactionTorqueEnabled = true
		motor.RigidityEnabled = false
		motor.MaxTorque = torque
		motor.MaxAngularVelocity = 20
		motor.Responsiveness = 20
		motor.Parent = p1

		rig.joints[j.name] = {
			name = j.name,
			constraint = constraint,
			motor = motor,
			motorAnchor = parentAnchor,
			legacy = legacy,
			basis = basis,
			hinge = j.hinge,
			torque = torque,
			strength = 1,
		}
	end

	-- One collision group per wrestler: limbs don't collide with the same body,
	-- but still collide with the arena and with other wrestlers.
	local group = RagdollBuilder.collisionGroup(index or 1)
	for _, part in model:GetDescendants() do
		if part:IsA("BasePart") then
			part.CollisionGroup = group
		end
	end

	local control = attachment(pelvis, "BodyControl", CFrame.identity)
	local mass = rig.mass

	local balance = Instance.new("AlignOrientation")
	balance.Name = "Balance"
	balance.Mode = Enum.OrientationAlignmentMode.OneAttachment
	balance.Attachment0 = control
	balance.MaxTorque = mass * workspace.Gravity * desc.height * 1.5
	balance.MaxAngularVelocity = 15
	balance.Responsiveness = 30
	balance.CFrame = frame.Rotation
	balance.Parent = pelvis

	local support = Instance.new("AlignPosition")
	support.Name = "Support"
	support.Mode = Enum.PositionAlignmentMode.OneAttachment
	support.Attachment0 = control
	support.ApplyAtCenterOfMass = true
	support.ForceLimitMode = Enum.ForceLimitMode.PerAxis
	support.ForceRelativeTo = Enum.ActuatorRelativeTo.World
	support.MaxAxesForce = Vector3.new(0, mass * workspace.Gravity * 4, 0)
	support.MaxVelocity = 30
	support.Responsiveness = 40
	support.Position = pelvis.Position
	support.Parent = pelvis

	local velocity = Instance.new("LinearVelocity")
	velocity.Name = "Movement"
	velocity.Attachment0 = control
	velocity.RelativeTo = Enum.ActuatorRelativeTo.World
	velocity.VelocityConstraintMode = Enum.VelocityConstraintMode.Plane
	velocity.PrimaryTangentAxis = Vector3.xAxis
	velocity.SecondaryTangentAxis = Vector3.zAxis
	velocity.ForceLimitMode = Enum.ForceLimitMode.Magnitude
	velocity.MaxForce = mass * 100
	velocity.PlaneVelocity = Vector2.zero
	velocity.Parent = pelvis

	rig.balance = balance
	rig.support = support
	rig.velocity = velocity

	local look = frame.LookVector
	rig.yaw = math.atan2(-look.X, -look.Z)

	local billboard = Instance.new("BillboardGui")
	billboard.Name = "Nameplate"
	billboard.Size = UDim2.fromOffset(140, 36)
	billboard.StudsOffset = Vector3.new(0, parts.Head.Size.Y / 2 + 1.5, 0)
	billboard.AlwaysOnTop = true
	billboard.Adornee = parts.Head
	billboard.Parent = parts.Head
	local label = Instance.new("TextLabel")
	label.Name = "Label"
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.TextColor3 = UITheme.Text
	label.TextStrokeTransparency = 0.2
	label.Font = UITheme.FontBold
	label.TextSize = 16
	label.Size = UDim2.new(1, 0, 0, 22)
	label.Text = name
	label.Parent = billboard
	local barBack = Instance.new("Frame")
	barBack.Name = "HealthBack"
	barBack.Position = UDim2.new(0.1, 0, 0, 24)
	barBack.Size = UDim2.new(0.8, 0, 0, 8)
	barBack.BackgroundColor3 = Color3.fromRGB(40, 40, 50)
	barBack.BorderSizePixel = 0
	barBack.Parent = billboard
	local bar = Instance.new("Frame")
	bar.Name = "HealthBar"
	bar.Size = UDim2.fromScale(1, 1)
	bar.BackgroundColor3 = Color3.fromRGB(80, 210, 120)
	bar.BorderSizePixel = 0
	bar.Parent = barBack

	RagdollBuilder.setPose(rig, PoseConfig.Idle, 1)
	model:SetAttribute("Floppy", false)
	model.Parent = parent or workspace
	humanoid:ChangeState(Enum.HumanoidStateType.Physics)
	RagdollBuilder.setOwner(rig, nil)
	return rig
end

function RagdollBuilder.applyDeltaVelocity(rig: any, delta: Vector3)
	-- Root and pelvis are welded together, so apply once per assembly through the body parts.
	for _, n in Rig.Order do
		local part: BasePart = rig.parts[n]
		part:ApplyImpulse(delta * part.AssemblyMass)
	end
end

function RagdollBuilder.knock(rig: any, direction: Vector3, strength: number, lift: number?)
	local delta = direction * strength + Vector3.new(0, if lift ~= nil then lift else 8, 0)
	local owner = rig.owner
	if owner and owner.Parent then
		-- The owning client simulates its wrestler, so it applies the server's impulse there.
		ReplicatedStorage.Remotes.Impulse:FireClient(owner, rig.model, delta)
	else
		RagdollBuilder.applyDeltaVelocity(rig, delta)
	end
end

function RagdollBuilder.face(rig: any, direction: Vector3)
	local flat = Vector3.new(direction.X, 0, direction.Z)
	if flat.Magnitude > 0.01 then
		rig.yaw = math.atan2(-flat.X, -flat.Z)
	end
	rig.balance.CFrame = CFrame.Angles(0, rig.yaw, 0)
end

function RagdollBuilder.forward(rig: any): Vector3
	return CFrame.Angles(0, rig.yaw, 0).LookVector
end

function RagdollBuilder.supportHeight(rig: any): number
	return GameConfig.MatTop + rig.desc.pelvisHeight
end

return RagdollBuilder
