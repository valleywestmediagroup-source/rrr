-- Optional bot-vs-bot playtest. Disabled by default.
-- Enable by setting the workspace attribute RunBotPlaytest to true before the server starts,
-- or by setting PlaytestEnabled below to true in a private test place.
-- Runs rule-level matches using the same combat math as live fights and prints stats.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local Combat = require(ReplicatedStorage.Shared.Combat)

local PlaytestEnabled = false
local MATCHES = 20

local function simulateMatch(seed: number)
	local rng = Random.new(seed)
	local health = { 100, 100 }
	local mass = { 10 + rng:NextNumber() * 6, 10 + rng:NextNumber() * 6 }
	local displacement = 0
	local hits = 0
	local knockdowns = 0
	local ringouts = 0
	for _ = 1, 80 do
		if health[1] <= 0 or health[2] <= 0 then
			break
		end
		local attacker = if rng:NextNumber() < 0.5 then 1 else 2
		local victim = 3 - attacker
		local speedA = 8 + rng:NextNumber() * 18
		local speedB = rng:NextNumber() * 6
		local startedA = 0
		local startedB = if rng:NextNumber() < 0.35 then 0.2 else nil
		local exchange = Combat.resolveExchange(
			{ toward = speedA, startedAt = startedA, mass = mass[attacker] * 0.563 },
			{ toward = speedB, startedAt = startedB, mass = mass[victim] * 0.563 }
		)
		local damage = if attacker == 1 then exchange.damageToB else exchange.damageToA
		if attacker == 2 then
			damage = exchange.damageToA
		end
		health[victim] = math.max(0, health[victim] - damage)
		local closing = speedA + speedB
		local horizontal, _, impulse = Combat.knockback(mass[attacker] * 0.563, mass[victim], closing, false)
		displacement += Combat.slideDistance(horizontal)
		hits += 1
		if Combat.shouldRagdoll(impulse, mass[victim]) then
			knockdowns += 1
		end
		if rng:NextNumber() < 0.02 and impulse / mass[victim] >= GameConfig.RingOutMomentumPerMass then
			ringouts += 1
			break
		end
	end
	return {
		hits = hits,
		knockdowns = knockdowns,
		ringouts = ringouts,
		avgDisplacement = if hits > 0 then displacement / hits else 0,
		ko = health[1] <= 0 or health[2] <= 0,
	}
end

local function run()
	if not PlaytestEnabled and workspace:GetAttribute("RunBotPlaytest") ~= true then
		return
	end
	local totals = { hits = 0, knockdowns = 0, ringouts = 0, displacement = 0, kos = 0 }
	for i = 1, MATCHES do
		local result = simulateMatch(i)
		totals.hits += result.hits
		totals.knockdowns += result.knockdowns
		totals.ringouts += result.ringouts
		totals.displacement += result.avgDisplacement
		if result.ko then
			totals.kos += 1
		end
	end
	print(
		string.format(
			"[Rubber Ring Rumble playtest] matches=%d kos=%d hits=%d knockdowns=%d ringouts=%d avgDisplacement=%.2f",
			MATCHES,
			totals.kos,
			totals.hits,
			totals.knockdowns,
			totals.ringouts,
			totals.displacement / MATCHES
		)
	)
end

task.defer(run)
