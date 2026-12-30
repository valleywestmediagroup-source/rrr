-- General arena and match settings. Edit these to tune the game.
return {
	RingSize = 48,
	MatTop = 4,
	MaxFighters = 6,
	Countdown = 3,
	RoundTime = 90,
	Intermission = 6,
	MoveSpeed = 14,
	MaxHealth = 100,
	PoseDuration = 1.4,
	PoseCooldown = 0.7,
	GrabHoldTime = 1.2,
	GrabCooldown = 2,
	AutosaveInterval = 120,
	RopeSegments = 7,
	RopeStiffness = 900,
	RopeDamping = 45,
	RopeSag = 1.04,
	-- Rope visual and scripted rebound.
	RopeReboundMin = 0.15,
	RopeReboundMax = 0.35,
	RopeReboundMaxSpeed = 5,
	RopeReboundCooldown = 0.3,
	-- Combat tuning. Knockback values are velocity changes in studs per second.
	-- Impacts: damage = (impact speed - threshold) * damage per speed, capped.
	ImpactThreshold = 7,
	ImpactDamagePerSpeed = 3,
	MaxImpactDamage = 22,
	ImpactDebounce = 0.45,
	-- Exchange resolution.
	InitiationBonus = 7,
	AttackingBonus = 4,
	ExchangeTieMargin = 2,
	WinnerDamageShare = 1,
	LoserDamageShare = 0.15,
	TieDamageShare = 0.5,
	AttackWindow = 0.9,
	-- Momentum resolution. Knockback and knockdowns come from momentum:
	-- impulse = (1 + restitution) * reduced mass * closing speed * transfer.
	-- The velocity change of each wrestler is its share of that impulse divided by its own mass.
	ReferenceMass = 12,
	-- A strike carries the whole striking limb plus this fraction of the rest of the body.
	BodyBehindStrike = 0.5,
	BodyDensity = 0.7,
	ImpactRestitution = 0.1,
	MomentumTransfer = 1.1,
	MaxKnockbackSpeed = 7.5, -- safety cap on the resulting velocity change
	LiftRatio = 0.15, -- small upward component, a little cartoon bounce
	MaxLift = 2.5,
	-- A wrestler goes ragdoll when the momentum it receives, divided by its own mass,
	-- exceeds this velocity change (studs/s).
	RagdollVelocityThreshold = 6,
	KnockdownDuration = 1.1,
	BigHitDamage = 9,
	-- Rare ring-outs: only a very large momentum transfer near the ropes adds enough lift to clear the top rope.
	RingOutNearDistance = 5,
	RingOutMomentumPerMass = 8.5,
	RingOutLift = 38,
	RingOutLiftPerSpeed = 4,
	-- Landing and environment impacts use momentum too: mass * landing speed.
	LandingThreshold = 22,
	LandingDamagePerMomentum = 0.03,
	EnvironmentThreshold = 16,
	EnvironmentDamageScale = 0.45,
	ThrowSpeed = 10,
	MaxKnockbackSpeedCage = 5,
	-- Move speed slider.
	BaseJointAngularVelocity = 14,
	BaseRecovery = 0.35,
	-- Sliding estimate used to keep hits modest: horizontal speed decays at this rate.
	KnockbackDeceleration = 9,
	TypicalHitMaxDisplacement = 2.5,
}
