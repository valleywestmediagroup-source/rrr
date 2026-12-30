-- Pure combat math: impact damage, exchange resolution, weighted knockback and move speed.
-- Shared by the server and covered by headless tests.
local GameConfig = require(script.Parent.GameConfig)

local Combat = {}

Combat.SpeedMin = 0.5
Combat.SpeedMax = 2
Combat.SpeedDefault = 1

function Combat.sanitizeSpeed(value: any): number
	if type(value) ~= "number" or value ~= value or value == math.huge or value == -math.huge then
		return Combat.SpeedDefault
	end
	return math.clamp(math.floor(value * 20 + 0.5) / 20, Combat.SpeedMin, Combat.SpeedMax)
end

-- Damage grows with impact speed above a small threshold, and stops growing past a cap.
function Combat.impactDamage(speed: number, scale: number?): number
	local excess = math.max(0, speed - GameConfig.ImpactThreshold)
	local damage = excess * GameConfig.ImpactDamagePerSpeed * (scale or 1)
	return math.min(damage, GameConfig.MaxImpactDamage)
end

export type Side = {
	toward: number, -- speed of the impacting part toward the other part, studs/s
	startedAt: number?, -- when this wrestler began its current move, if it is attacking
	mass: number?,
}

-- Resolve a collision between two wrestlers' body parts.
-- Each side's score = its part's speed toward the other
--   + a bonus if it started its move first
--   + a smaller bonus if only it is attacking.
-- The higher score wins the exchange: the loser takes most of the damage, the winner little.
-- Near-equal scores split the damage evenly.
function Combat.resolveExchange(a: Side, b: Side): any
	local towardA = math.max(0, a.toward or 0)
	local towardB = math.max(0, b.toward or 0)
	local closing = towardA + towardB
	local scoreA = towardA
	local scoreB = towardB
	local firstA, firstB = false, false
	if a.startedAt and b.startedAt then
		if a.startedAt < b.startedAt - 0.001 then
			scoreA += GameConfig.InitiationBonus
			firstA = true
		elseif b.startedAt < a.startedAt - 0.001 then
			scoreB += GameConfig.InitiationBonus
			firstB = true
		end
	elseif a.startedAt then
		scoreA += GameConfig.AttackingBonus
		firstA = true
	elseif b.startedAt then
		scoreB += GameConfig.AttackingBonus
		firstB = true
	end

	local base = Combat.impactDamage(closing)
	local result = {
		closing = closing,
		scoreA = scoreA,
		scoreB = scoreB,
		winner = "tie",
		damageToA = 0,
		damageToB = 0,
		startedFirstA = firstA,
		startedFirstB = firstB,
	}
	if base <= 0 then
		return result
	end
	if scoreA > scoreB + GameConfig.ExchangeTieMargin then
		result.winner = "A"
		result.damageToB = base * GameConfig.WinnerDamageShare
		result.damageToA = base * GameConfig.LoserDamageShare
	elseif scoreB > scoreA + GameConfig.ExchangeTieMargin then
		result.winner = "B"
		result.damageToA = base * GameConfig.WinnerDamageShare
		result.damageToB = base * GameConfig.LoserDamageShare
	else
		result.damageToA = base * GameConfig.TieDamageShare
		result.damageToB = base * GameConfig.TieDamageShare
	end
	return result
end

-- Momentum of an impact: effective mass times speed.
function Combat.momentum(mass: number, speed: number): number
	return math.max(0, mass) * math.max(0, speed)
end

-- Momentum-based collision along the contact normal.
-- strikerMass: effective mass of the striking part (or assembly).
-- targetMass: mass of the wrestler being hit.
-- closingSpeed: relative speed of the two parts along the contact normal.
-- Returns the impulse, the target's velocity change, and the striker's velocity change.
function Combat.momentumTransfer(
	strikerMass: number,
	targetMass: number,
	closingSpeed: number
): (number, number, number)
	local m1 = math.max(0.05, strikerMass)
	local m2 = math.max(0.05, targetMass)
	local reduced = (m1 * m2) / (m1 + m2)
	local impulse = (1 + GameConfig.ImpactRestitution)
		* reduced
		* math.max(0, closingSpeed)
		* GameConfig.MomentumTransfer
	local targetDelta = math.min(GameConfig.MaxKnockbackSpeed, impulse / m2)
	local strikerDelta = math.min(GameConfig.MaxKnockbackSpeed, impulse / m1)
	return impulse, targetDelta, strikerDelta
end

-- Knockback velocity change for the target, plus a small lift.
-- nearRopes only matters for a very large momentum per unit mass, which can lift over the top rope.
function Combat.knockback(
	strikerMass: number,
	targetMass: number,
	closingSpeed: number,
	nearRopes: boolean
): (number, number, number)
	local impulse, targetDelta = Combat.momentumTransfer(strikerMass, targetMass, closingSpeed)
	local lift = math.min(GameConfig.MaxLift, targetDelta * GameConfig.LiftRatio)
	if nearRopes and impulse / math.max(0.05, targetMass) >= GameConfig.RingOutMomentumPerMass then
		lift = math.min(GameConfig.RingOutLift, impulse / math.max(0.05, targetMass) * GameConfig.RingOutLiftPerSpeed)
	end
	return targetDelta, lift, impulse
end

-- Damage weighting: a heavier strike relative to the target does more damage.
function Combat.weightFactor(strikerMass: number, targetMass: number): number
	local typicalShare = GameConfig.BodyBehindStrike + (1 - GameConfig.BodyBehindStrike) * 0.14
	local ratio = (math.max(0.05, strikerMass) / math.max(0.05, targetMass)) / typicalShare
	return math.clamp(math.sqrt(ratio), 0.5, 1.6)
end

-- Ragdoll when the received momentum per unit of the victim's mass passes the threshold.
function Combat.shouldRagdoll(impulse: number, victimMass: number): boolean
	return impulse / math.max(0.05, victimMass) >= GameConfig.RagdollVelocityThreshold
end

-- Fall damage from landing momentum (body mass times downward speed), above a speed threshold.
function Combat.landingDamage(mass: number, downwardSpeed: number): number
	local excess = math.max(0, downwardSpeed - GameConfig.LandingThreshold)
	local damage = mass * excess * GameConfig.LandingDamagePerMomentum
	return math.min(damage, GameConfig.MaxImpactDamage)
end

-- Estimated slide distance after a horizontal velocity change, for tuning and tests.
function Combat.slideDistance(speed: number): number
	return speed * speed / (2 * GameConfig.KnockbackDeceleration)
end

-- Move speed: faster moves swing limbs faster (harder hits) but recover more slowly.
function Combat.moveTiming(speed: number): any
	local s = Combat.sanitizeSpeed(speed)
	return {
		speed = s,
		angularVelocity = GameConfig.BaseJointAngularVelocity * s,
		duration = GameConfig.PoseDuration / math.sqrt(s),
		recovery = GameConfig.BaseRecovery * s,
		strikeDelay = 0.15 / s,
	}
end

function Combat.strengthWord(damage: number): string
	if damage >= GameConfig.BigHitDamage then
		return "hard"
	elseif damage >= 4 then
		return "solid"
	end
	return "light"
end

return Combat
