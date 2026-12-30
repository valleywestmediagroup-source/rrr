local function shared(name)
	return world:RequireModule(world:Find("ReplicatedStorage.Shared." .. name))
end

describe("momentum combat", function()
	beforeEach(function()
		world:LoadPrototype(PROTOTYPE_DIR)
	end)

	it("makes heavier strikers hit harder and heavier targets move less", function()
		local Combat = shared("Combat")
		local light = Combat.momentumTransfer(1, 12, 16)
		local heavy = Combat.momentumTransfer(3, 12, 16)
		expect(heavy > light).toBe(true)
		local _, movedLight = Combat.knockback(2, 8, 16, false)
		local _, movedHeavy = Combat.knockback(2, 18, 16, false)
		-- knockback returns horizontal, lift, impulse
		local hLight = Combat.knockback(2, 8, 16, false)
		local hHeavy = Combat.knockback(2, 18, 16, false)
		expect(hLight > hHeavy).toBe(true)
		expect(movedLight).toBeDefined()
		expect(movedHeavy).toBeDefined()
	end)

	it("keeps a typical hit within a couple of studs", function()
		local Combat = shared("Combat")
		local config = shared("GameConfig")
		local horizontal = Combat.knockback(config.ReferenceMass * 0.56, config.ReferenceMass, 14 * 1.6 * 0.45, false)
		expect(Combat.slideDistance(horizontal) <= config.TypicalHitMaxDisplacement).toBe(true)
	end)

	it("knocks down only when received momentum per mass passes the threshold", function()
		local Combat = shared("Combat")
		local config = shared("GameConfig")
		local smallImpulse = config.RagdollVelocityThreshold * config.ReferenceMass * 0.4
		local bigImpulse = config.RagdollVelocityThreshold * config.ReferenceMass * 1.2
		expect(Combat.shouldRagdoll(smallImpulse, config.ReferenceMass)).toBe(false)
		expect(Combat.shouldRagdoll(bigImpulse, config.ReferenceMass)).toBe(true)
		-- The same impulse is less likely to ragdoll a heavier wrestler.
		expect(Combat.shouldRagdoll(bigImpulse, config.ReferenceMass * 3)).toBe(false)
	end)

	it("scales fall damage with body mass and landing speed", function()
		local Combat = shared("Combat")
		local config = shared("GameConfig")
		local slow = Combat.landingDamage(config.ReferenceMass, config.LandingThreshold - 1)
		local light = Combat.landingDamage(config.ReferenceMass, config.LandingThreshold + 10)
		local heavy = Combat.landingDamage(config.ReferenceMass * 2, config.LandingThreshold + 10)
		expect(slow).toBe(0)
		expect(heavy > light).toBe(true)
	end)

	it("lets the wrestler who started first win a close exchange", function()
		local Combat = shared("Combat")
		local result = Combat.resolveExchange({ toward = 12, startedAt = 1 }, { toward = 12, startedAt = 1.4 })
		expect(result.winner).toBe("A")
		expect(result.damageToB > result.damageToA).toBe(true)
	end)

	it("sanitizes move speed", function()
		local Combat = shared("Combat")
		expect(Combat.sanitizeSpeed(9)).toBe(Combat.SpeedMax)
		expect(Combat.sanitizeSpeed("fast")).toBe(Combat.SpeedDefault)
		local slow = Combat.moveTiming(0.5)
		local fast = Combat.moveTiming(2)
		expect(fast.angularVelocity > slow.angularVelocity).toBe(true)
		expect(fast.recovery > slow.recovery).toBe(true)
	end)
	it("keeps typical normal punches modest and knocks down only with fast hits", function()
		local Combat = shared("Combat")
		local CharacterConfig = shared("CharacterConfig")
		local Rig = shared("Rig")
		local config = shared("GameConfig")
		local desc = Rig.describe(CharacterConfig.default())
		local total, arm = 0, 0
		for _, name in Rig.Order do
			local size = desc.parts[name].size
			local mass = size.X * size.Y * size.Z * config.BodyDensity
			total += mass
			if name == "RightUpperArm" or name == "RightLowerArm" or name == "RightHand" then
				arm += mass
			end
		end
		local effective = arm + config.BodyBehindStrike * (total - arm)
		local normalSpeed = Combat.moveTiming(1).angularVelocity * 1.6 * 0.45
		local fastSpeed = Combat.moveTiming(1.6).angularVelocity * 1.6 * 0.45
		local normal, _, normalImpulse = Combat.knockback(effective, total, normalSpeed, false)
		local _, _, fastImpulse = Combat.knockback(effective, total, fastSpeed, false)
		local distance = Combat.slideDistance(normal)
		expect(distance > 0.5 and distance <= config.TypicalHitMaxDisplacement).toBe(true)
		expect(Combat.shouldRagdoll(normalImpulse, total)).toBe(false)
		expect(Combat.shouldRagdoll(fastImpulse, total)).toBe(true)
		expect(Combat.weightFactor(effective * 2, total) > Combat.weightFactor(effective, total)).toBe(true)
	end)

	it("bends each rope at the contact point while keeping both ends fixed", function()
		local RopeVisual = shared("RopeVisual")
		local a, b = Vector3.new(-24, 5, -24), Vector3.new(24, 5, -24)
		local out = Vector3.new(0, 0, -1)
		expect((RopeVisual.point(a, b, out, 0, 1, 0.3) - a).Magnitude < 0.001).toBe(true)
		expect((RopeVisual.point(a, b, out, 1, 1, 0.3) - b).Magnitude < 0.001).toBe(true)
		local hit = RopeVisual.point(a, b, out, 0.3, 1, 0.3)
		local other = RopeVisual.point(a, b, out, 0.8, 1, 0.3)
		expect(hit.Z < other.Z).toBe(true)
		expect(other.Z < -24).toBe(true)
	end)
end)
