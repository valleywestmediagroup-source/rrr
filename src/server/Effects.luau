local Debris = game:GetService("Debris")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local AssetManifest = require(ReplicatedStorage.Shared.AssetManifest)
local SoundManifest = require(ReplicatedStorage.Shared.SoundManifest)

local Effects = {}

function Effects.burst(position: Vector3, kind: string, sound: string?)
	local spec = AssetManifest.Effects[kind]
	local anchor = Instance.new("Part")
	anchor.Name = "ImpactEffect"
	anchor.Size = Vector3.new(0.2, 0.2, 0.2)
	anchor.Transparency = 1
	anchor.Anchored = true
	anchor.CanCollide = false
	anchor.CanTouch = false
	anchor.CanQuery = false
	anchor.CFrame = CFrame.new(position)
	anchor.Parent = workspace

	local e = Instance.new("ParticleEmitter")
	e.Texture = spec.texture
	e.Color = ColorSequence.new(spec.color)
	e.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, spec.size), NumberSequenceKeypoint.new(1, 0) })
	e.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.1), NumberSequenceKeypoint.new(1, 1) })
	e.Lifetime = NumberRange.new(spec.lifetime * 0.6, spec.lifetime)
	e.Speed = NumberRange.new(spec.speed * 0.5, spec.speed)
	e.SpreadAngle = Vector2.new(180, 180)
	e.Acceleration = Vector3.new(0, -15, 0)
	e.LightEmission = if kind == "Dust" then 0 else 0.6
	e.Rate = 0
	e.Parent = anchor
	e:Emit(spec.count)
	if sound then
		SoundManifest.play(sound, anchor)
	end
	Debris:AddItem(anchor, 3)
end

return Effects
