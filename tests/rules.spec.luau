-- Pure rule tests for customization, poses, scoring and rate limits.
local function shared(name)
	return world:RequireModule(world:Find("ReplicatedStorage.Shared." .. name))
end

describe("shared wrestling rules", function()
	beforeEach(function()
		world:LoadPrototype(PROTOTYPE_DIR)
	end)

	it("clamps character input and rejects invalid values", function()
		local C = shared("CharacterConfig")
		local c = C.sanitize({
			body = { HeadSize = 100, UpperArmLength = 0 / 0, OverallScale = -5 },
			cosmetics = { outfit = 99, accessory = 2 },
		})
		expect(c.body.HeadSize).toBe(2)
		expect(c.body.UpperArmLength).toBe(1)
		expect(c.body.OverallScale).toBe(0.6)
		expect(c.cosmetics.outfit).toBe(1)
		expect(c.cosmetics.accessory).toBe(2)
	end)

	it("moves elbows and knees without changing total limb length", function()
		local C, Rig = shared("CharacterConfig"), shared("Rig")
		local c = C.default()
		local a = Rig.describe(c)
		c.body.ElbowPlacement = 0.2
		c.body.KneePlacement = -0.2
		local b = Rig.describe(c)
		expect(b.parts.LeftUpperArm.size.Y > a.parts.LeftUpperArm.size.Y).toBe(true)
		expect(b.parts.LeftUpperLeg.size.Y < a.parts.LeftUpperLeg.size.Y).toBe(true)
		expect(b.parts.LeftUpperArm.size.Y + b.parts.LeftLowerArm.size.Y).toBeCloseTo(
			a.parts.LeftUpperArm.size.Y + a.parts.LeftLowerArm.size.Y
		)
	end)

	it("keeps every outfit fully covered", function()
		local C, Rig = shared("CharacterConfig"), shared("Rig")
		for outfit = 1, #C.Outfits do
			local c = C.default()
			c.cosmetics.outfit = outfit
			local d = Rig.describe(c)
			for name, part in d.parts do
				if name ~= "Head" then
					expect(part.material ~= "Skin").toBe(true)
				end
			end
		end
	end)

	it("starts with three poses and unlocks three more", function()
		local P, R = shared("PoseConfig"), shared("GameRules")
		expect(#P.Poses).toBe(6)
		local profile = { wins = 0, points = 0, unlocked = {} }
		R.unlock(profile)
		local count = 0
		for _ in profile.unlocked do
			count += 1
		end
		expect(count).toBe(3)
		profile.wins = 1
		expect(#R.unlock(profile)).toBe(1)
		profile.points = 100
		expect(#R.unlock(profile)).toBe(2)
		expect(#R.unlock(profile)).toBe(0)
		local pose = P.sanitizeJoints({ LeftElbow = { 999, 50, 50 }, Neck = { -999, 0, 0 } })
		expect(pose.LeftElbow).toEqual({ 150, 0, 0 })
		expect(pose.Neck[1]).toBe(-50)
	end)

	it("selects winners and limits remote requests", function()
		local R = shared("GameRules")
		local a = { alive = true, health = 40 }
		local b = { alive = true, health = 60 }
		expect(R.winner({ a, b }) == b).toBe(true)
		b.health = 40
		expect(R.winner({ a, b })).toBe(nil)
		b.alive = false
		expect(R.winner({ a, b }) == a).toBe(true)
		local l = R.newLimiter(2, 1)
		expect(R.allow(l, "p", 0)).toBe(true)
		expect(R.allow(l, "p", 0.1)).toBe(true)
		expect(R.allow(l, "p", 0.2)).toBe(false)
		expect(R.allow(l, "p", 1.1)).toBe(true)
		expect(R.sanitizeMove(Vector3.new(0 / 0, 0, 0))).toBe(nil)
	end)
end)
