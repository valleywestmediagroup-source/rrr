-- Scripted rope response for the solid invisible rope colliders.
-- When a wrestler hits a rope, push them back toward the ring center with a modest,
-- weighty rebound, and tell clients where to animate the rope's springy deflection.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local Rig = require(ReplicatedStorage.Shared.Rig)
local RagdollBuilder = require(script.Parent.RagdollBuilder)

local Ropes = {}
local lastRebound: { [Model]: number } = {}

local function flat(v: Vector3): Vector3
	return Vector3.new(v.X, 0, v.Z)
end

-- Outward normal of the side this rope belongs to.
local function outwardOf(rope: BasePart): Vector3
	local side = rope:GetAttribute("RopeSide")
	if side == 1 or side == 3 then
		return Vector3.new(0, 0, if rope.Position.Z < 0 then -1 else 1)
	end
	return Vector3.new(if rope.Position.X < 0 then -1 else 1, 0, 0)
end

function Ropes.reboundSpeed(incoming: number, springiness: number): number
	local t = math.clamp(springiness, 0, 1)
	local factor = GameConfig.RopeReboundMin + (GameConfig.RopeReboundMax - GameConfig.RopeReboundMin) * t
	return math.min(GameConfig.RopeReboundMaxSpeed, math.max(0, incoming) * factor)
end

-- Returns the rebound speed applied, or nil if nothing happened.
function Ropes.hit(rig: any, rope: BasePart, part: BasePart, now: number): number?
	local model = rig.model
	if lastRebound[model] and now - lastRebound[model] < GameConfig.RopeReboundCooldown then
		return nil
	end
	local outward = outwardOf(rope)
	local velocity = flat(part.AssemblyLinearVelocity or Vector3.zero)
	local incoming = velocity:Dot(outward)
	if incoming < 2 then
		return nil
	end
	lastRebound[model] = now
	local springiness = workspace:GetAttribute("RopeSpringiness") or 0.5
	if workspace:GetAttribute("CageMatch") == true then
		springiness = math.min(1, springiness + 0.2)
	end
	local rebound = Ropes.reboundSpeed(incoming, springiness)
	-- Cancel the outward motion and add the rebound toward the center.
	local delta = -outward * (incoming + rebound)
	RagdollBuilder.knock(rig, delta, 1, 0)

	local span = rope.Size.X
	local along = (part.Position - rope.Position):Dot(rope.CFrame.RightVector)
	local alpha = math.clamp(along / math.max(span, 0.1) + 0.5, 0.05, 0.95)
	local remote = ReplicatedStorage.Remotes:FindFirstChild("RopeImpact")
	if remote then
		remote:FireAllClients(rope, alpha, math.clamp(incoming / 20, 0.2, 1.5))
	end
	return rebound
end

function Ropes.forget(model: Model)
	lastRebound[model] = nil
end

-- Keep Rig referenced so rope code stays tied to body part names if extended.
Ropes.parts = Rig.Order

return Ropes
