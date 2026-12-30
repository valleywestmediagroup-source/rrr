-- Match loop: lobby practice (ready players, or one player against a practice bot)
-- and assigned matches of 2 to 6 wrestlers from matchmaking.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local GameConfig = require(Shared.GameConfig)
local CharacterConfig = require(Shared.CharacterConfig)
local PoseConfig = require(Shared.PoseConfig)
local Rig = require(Shared.Rig)
local GameRules = require(Shared.GameRules)
local Animations = require(Shared.Animations)
local SoundManifest = require(Shared.SoundManifest)
local Remotes = ReplicatedStorage:WaitForChild("Remotes")

local RagdollBuilder = require(script.Parent.RagdollBuilder)
local Ring = require(script.Parent.Ring)
local PlayerData = require(script.Parent.PlayerData)
local MatchSettings = require(Shared.MatchSettings)
local Combat = require(Shared.Combat)
local Matchmaking = require(Shared.Matchmaking)
local Ropes = require(script.Parent.Ropes)
local Effects = require(script.Parent.Effects)

local Match = {}
local fighters: { any } = {}
local registerRig: (any) -> ()
local byPlayer: { [Player]: any } = {}
local ready: { [Player]: boolean } = {}
local editing: { [Player]: boolean } = {}
local joined: { [Player]: boolean } = {}
local queue: { Player } = {}
local phase = "Waiting"
local phaseEnds = 0
local syncCallback: ((Player) -> ())? = nil
local settings = MatchSettings.default()
local settingsHost: Player? = nil
local paused = false
local pausedAt = 0
local appliedSettingsKey = ""
-- Server role: "Lobby" runs practice and queues; "Match" runs one assigned match.
local role = "Lobby"
-- Assigned match: { mode, players = {Player}, bots, private }.
local session: any = nil
local sessionStarted = false
local sessionDone = false
local onSessionEnded: ((any) -> ())? = nil

local function now(): number
	return workspace:GetServerTimeNow()
end

local function publishLobby()
	local hostId = if settingsHost then settingsHost.UserId else 0
	workspace:SetAttribute("SettingsHostUserId", hostId)
	workspace:SetAttribute("RopeSpringiness", settings.RopeSpringiness)
	workspace:SetAttribute("CageMatch", settings.CageMatch)
	workspace:SetAttribute("MatchPaused", paused)
	for player in joined do
		player:SetAttribute("Ready", ready[player] == true)
		player:SetAttribute("Editing", editing[player] == true)
		player:SetAttribute("IsSettingsHost", settingsHost == player)
	end
end

local function anyEditing(): boolean
	for player, on in editing do
		if on and player.Parent == Players then
			return true
		end
	end
	return false
end

local function shiftDeadlines(delta: number)
	phaseEnds += delta
	workspace:SetAttribute("MatchEndsAt", (workspace:GetAttribute("MatchEndsAt") or now()) + delta)
	for _, f in fighters do
		for _, key in
			{
				"floppyUntil",
				"knockedUntil",
				"posingUntil",
				"slideStart",
				"slideUntil",
				"attackUntil",
				"attackStartedAt",
				"attackActiveAt",
				"nextAttackAt",
				"recoveryUntil",
				"aiWindupUntil",
				"movementDisabledUntil",
				"lastPose",
				"lastShove",
				"lastFlop",
				"lastGrab",
				"nextAI",
				"removeAt",
				"lastHit",
				"lastBounce",
			}
		do
			if type(f[key]) == "number" then
				f[key] += delta
			end
		end
		if f.grab and type(f.grab.untilTime) == "number" then
			f.grab.untilTime += delta
		end
		if f.clip and type(f.clip.start) == "number" then
			f.clip.start += delta
		end
	end
end

local function refreshPause()
	local shouldPause = anyEditing()
	if shouldPause and not paused then
		paused = true
		pausedAt = now()
	elseif not shouldPause and paused then
		shiftDeadlines(now() - pausedAt)
		paused = false
	end
	publishLobby()
end

local function setPhase(newPhase: string, duration: number, status: string)
	phase = newPhase
	phaseEnds = now() + duration
	workspace:SetAttribute("MatchPhase", newPhase)
	workspace:SetAttribute("MatchStatus", status)
	workspace:SetAttribute("MatchEndsAt", workspace:GetServerTimeNow() + duration)
end

local function notify(player: Player?, message: string)
	if player then
		Remotes.Notify:FireClient(player, message)
	end
end

Match.notify = notify

function Match.onSync(callback: (Player) -> ())
	syncCallback = callback
end

local function award(player: Player?, points: number, wins: number)
	if not player then
		return
	end
	local profile = PlayerData.get(player)
	if not profile then
		return
	end
	profile.points += points
	profile.wins += wins
	local unlocked = PlayerData.refreshUnlocks(profile)
	for _, name in unlocked do
		notify(player, "New pose unlocked: " .. name .. "!")
	end
	PlayerData.updateLeaderstats(player)
	if syncCallback then
		syncCallback(player)
	end
end

local function flat(v: Vector3): Vector3
	return Vector3.new(v.X, 0, v.Z)
end

local function nearest(f: any, maxDistance: number?): (any?, number)
	local best, bestDistance = nil, maxDistance or math.huge
	for _, other in fighters do
		if other ~= f and other.alive then
			local d = flat(other.rig.pelvis.Position - f.rig.pelvis.Position).Magnitude
			if d < bestDistance then
				best = other
				bestDistance = d
			end
		end
	end
	return best, bestDistance
end

local function displayName(f: any): string
	if f.player then
		return f.player.DisplayName
	end
	return if f.botNumber and f.botNumber > 1 then "Bouncy Bot " .. f.botNumber else "Bouncy Bot"
end

-- AI picks a target: usually the nearest standing wrestler, sometimes another one nearby.
local function chooseTarget(f: any): any?
	local options = {}
	for _, other in fighters do
		if other ~= f and other.alive then
			local d = flat(other.rig.pelvis.Position - f.rig.pelvis.Position).Magnitude
			table.insert(options, { other = other, d = d })
		end
	end
	if #options == 0 then
		return nil
	end
	table.sort(options, function(a, b)
		return a.d < b.d
	end)
	local current = f.aiTarget
	if current and current.alive and f.aiTargetUntil and now() < f.aiTargetUntil then
		for _, o in options do
			if o.other == current then
				return current
			end
		end
	end
	local pick = options[1].other
	if #options > 1 and math.random() < 0.35 then
		pick = options[math.random(2, math.min(3, #options))].other
	end
	f.aiTarget = pick
	f.aiTargetUntil = now() + 4 + math.random() * 3
	return pick
end

local function updateLabel(f: any)
	local head = f.rig.parts.Head
	local plate = head:FindFirstChild("Nameplate")
	if plate then
		plate.Label.Text = string.format("%s  %d", displayName(f), math.ceil(f.health))
	end
	f.rig.model:SetAttribute("Health", f.health)
	if plate then
		local back = plate:FindFirstChild("HealthBack")
		local bar = back and back:FindFirstChild("HealthBar")
		if bar then
			local ratio = math.clamp(f.health / GameConfig.MaxHealth, 0, 1)
			bar.Size = UDim2.fromScale(ratio, 1)
			bar.BackgroundColor3 = if ratio > 0.35 then Color3.fromRGB(80, 210, 120) else Color3.fromRGB(225, 80, 90)
		end
	end
end

local function buildRig(f: any, frame: CFrame?): any
	local character = if f.player then PlayerData.get(f.player).character else CharacterConfig.default()
	if not f.player then
		character.cosmetics.outfitColor = 4
		character.cosmetics.accessory = 5
	end
	if not frame then
		frame = Ring.spawnFrame(f.index, Rig.describe(character).pelvisHeight)
	end
	local rig = RagdollBuilder.spawn(character, displayName(f), frame :: CFrame, nil, f.index)
	if f.player then
		local old = f.player.Character
		f.player.Character = rig.model
		if old and old ~= rig.model then
			old:Destroy()
		end
		RagdollBuilder.setOwner(rig, f.player)
		rig.model:SetAttribute("UserId", f.player.UserId)
	end
	return rig
end

local function addFighter(player: Player?, index: number)
	local f: any = {
		player = player,
		index = index,
		health = GameConfig.MaxHealth,
		alive = true,
		move = Vector3.zero,
		moveTime = 0,
		floppyUntil = 0,
		knockedUntil = 0,
		lastGrab = -100,
		walkPhase = 0,
		animTime = 0,
		lastPose = -100,
		lastShove = -100,
		lastFlop = -100,
		poseToken = 0,
		lastAttacker = nil,
		lastHit = -100,
		nextAI = now() + 3,
	}
	f.rig = buildRig(f, nil)
	registerRig(f)
	table.insert(fighters, f)
	if player then
		byPlayer[player] = f
		player:SetAttribute("InMatch", true)
	end
	updateLabel(f)
	return f
end

local function releaseGrab(f: any)
	local g = f.grab
	if not g then
		if f.grabbedBy then
			g = f.grabbedBy.grab
		end
	end
	if not g then
		return
	end
	local a, v = g.holder, g.victim
	a.grab = nil
	v.grabbedBy = nil
	for _, item in g.items do
		item:Destroy()
	end
	v.floppyUntil = math.max(v.floppyUntil, now() + 0.2)
end

local function clearGrabs(f: any)
	if f.grab then
		releaseGrab(f)
	end
	if f.grabbedBy then
		releaseGrab(f.grabbedBy)
	end
end

local function removeFighterModel(f: any)
	clearGrabs(f)
	if f.rig then
		f.rig.model:Destroy()
	end
	if f.player and f.player.Character == f.rig.model then
		f.player.Character = nil
	end
end

local function eliminate(f: any, reason: string)
	if not f.alive then
		return
	end
	clearGrabs(f)
	f.alive = false
	f.move = Vector3.zero
	if f.rig.model.Parent then
		Effects.burst(f.rig.pelvis.Position, "Dust", "Bounce")
		RagdollBuilder.setFloppy(f.rig, true)
	end
	f.removeAt = now() + 2

	local attacker = f.lastAttacker
	if attacker and attacker ~= f and now() - f.lastHit < 6 then
		award(attacker.player, 5, 0)
	end
	local message = displayName(f) .. (if reason == "ringout" then " flew out of the ring!" else " is knocked out!")
	Remotes.Notify:FireAllClients(message)
end

function Match.flop(f: any, duration: number)
	if not f or not f.alive then
		return
	end
	if f.grab then
		releaseGrab(f)
	end
	f.floppyUntil = math.max(f.floppyUntil, now() + duration)
	RagdollBuilder.setFloppy(f.rig, true)
end

local impactMemory: { [string]: number } = {}
local partOwner: { [BasePart]: any } = {}

-- All body parts are blocks with the same custom density; compute mass from their dimensions.
local function partMass(part: BasePart): number
	local size = part.Size
	return math.max(0.001, size.X * size.Y * size.Z * GameConfig.BodyDensity)
end

local function bodyMass(f: any): number
	local total = 0
	for _, name in Rig.Order do
		local part = f.rig.parts[name]
		if part then
			total += partMass(part)
		end
	end
	return if total > 0 then total else GameConfig.ReferenceMass
end

-- The striking part is connected to its whole limb, and the body drives the strike.
local function effectiveMass(f: any, name: string): number
	local chain = { name }
	local side = if string.sub(name, 1, 4) == "Left"
		then "Left"
		elseif string.sub(name, 1, 5) == "Right" then "Right"
		else ""
	if side ~= "" then
		if string.find(name, "Arm", 1, true) or string.find(name, "Hand", 1, true) then
			chain = { side .. "UpperArm", side .. "LowerArm", side .. "Hand" }
		elseif string.find(name, "Leg", 1, true) or string.find(name, "Foot", 1, true) then
			chain = { side .. "UpperLeg", side .. "LowerLeg", side .. "Foot" }
		end
	end
	local limb = 0
	for _, n in chain do
		local part = f.rig.parts[n]
		if part then
			limb += partMass(part)
		end
	end
	local total = bodyMass(f)
	return math.min(total, limb + GameConfig.BodyBehindStrike * math.max(0, total - limb))
end

local function debounce(key: string, t: number): boolean
	local last = impactMemory[key]
	if last and t - last < GameConfig.ImpactDebounce then
		return false
	end
	impactMemory[key] = t
	return true
end

local limbNames: { [string]: string } = {
	LeftHand = "left fist",
	RightHand = "right fist",
	LeftLowerArm = "left arm",
	RightLowerArm = "right arm",
	LeftUpperArm = "left arm",
	RightUpperArm = "right arm",
	LeftFoot = "left foot",
	RightFoot = "right foot",
	LeftLowerLeg = "left leg",
	RightLowerLeg = "right leg",
	LeftUpperLeg = "left leg",
	RightUpperLeg = "right leg",
	Head = "head",
	UpperTorso = "chest",
	LowerTorso = "hips",
}

local function limbLabel(name: string): string
	return limbNames[name] or "body"
end

local function feedback(payload: any)
	local remote = Remotes:FindFirstChild("CombatFeedback")
	if remote then
		remote:FireAllClients(payload)
	end
end

local flashes: { [BasePart]: { color: Color3, token: number } } = setmetatable({}, { __mode = "k" }) :: any

local function flash(part: BasePart?)
	if not part then
		return
	end
	local previous = flashes[part]
	local color = if previous then previous.color else part.Color
	local token = if previous then previous.token + 1 else 1
	flashes[part] = { color = color, token = token }
	part.Color = Color3.new(1, 1, 1)
	task.delay(0.12, function()
		local current = flashes[part]
		if current and current.token == token then
			if part.Parent then
				part.Color = color
			end
			flashes[part] = nil
		end
	end)
end

local function applyDamage(victim: any, amount: number, attacker: any?)
	if amount <= 0 or not victim.alive then
		return
	end
	victim.health = math.max(0, victim.health - amount)
	if attacker and attacker ~= victim then
		victim.lastAttacker = attacker
		victim.lastHit = now()
	end
	updateLabel(victim)
	if victim.health <= 0 then
		eliminate(victim, "ko")
	end
end

local function push(victim: any, direction: Vector3, horizontal: number, lift: number)
	if horizontal <= 0.01 and lift <= 0.01 then
		return
	end
	local flatDir = flat(direction)
	flatDir = if flatDir.Magnitude > 0.01 then flatDir.Unit else Vector3.zero
	RagdollBuilder.knock(victim.rig, flatDir, horizontal, lift)
	-- Carry the impact as a short, steadily slowing stagger.
	local duration = horizontal / GameConfig.KnockbackDeceleration
	victim.slideDirection = flatDir
	victim.slideSpeed = horizontal
	victim.slideStart = now()
	victim.slideUntil = now() + duration
	victim.movementDisabledUntil = victim.slideUntil
end

local function attacking(f: any, t: number): boolean
	return f.attackUntil ~= nil and t <= f.attackUntil and t >= (f.attackActiveAt or 0) and not f.rig.floppy
end

-- Estimated speed of a swinging limb when physics velocity is unavailable or tiny.
local function swingSpeed(f: any): number
	local timing = Combat.moveTiming(f.moveSpeed or 1)
	local reach = 1.6 * f.rig.desc.scale
	return timing.angularVelocity * reach * 0.45
end

local function towardSpeed(part: BasePart, direction: Vector3, f: any, t: number): number
	local v = part.AssemblyLinearVelocity or Vector3.zero
	local measured = math.max(0, v:Dot(direction))
	if attacking(f, t) then
		return math.max(measured, swingSpeed(f))
	end
	return measured
end

local function resolveWrestlerImpact(fa: any, partA: BasePart, nameA: string, fb: any, partB: BasePart, nameB: string)
	local t = now()
	if paused or phase ~= "Fighting" or not fa.alive or not fb.alive then
		return
	end
	local first, second = math.min(fa.index, fb.index), math.max(fa.index, fb.index)
	local key = "pair:" .. tostring(first) .. ":" .. tostring(second)
	if impactMemory[key] and t - impactMemory[key] < GameConfig.ImpactDebounce then
		return
	end

	local delta = partB.Position - partA.Position
	local dir = if delta.Magnitude > 0.01 then delta.Unit else RagdollBuilder.forward(fa.rig)
	local sideA = {
		toward = towardSpeed(partA, dir, fa, t),
		startedAt = if attacking(fa, t) then fa.attackStartedAt else nil,
		mass = effectiveMass(fa, nameA),
	}
	local sideB = {
		toward = towardSpeed(partB, -dir, fb, t),
		startedAt = if attacking(fb, t) then fb.attackStartedAt else nil,
		mass = effectiveMass(fb, nameB),
	}
	local exchange = Combat.resolveExchange(sideA, sideB)
	if exchange.closing <= GameConfig.ImpactThreshold and exchange.damageToA <= 0 and exchange.damageToB <= 0 then
		return
	end
	-- Each attack can connect with a given opponent only once.
	local aAttack = attacking(fa, t)
	local bAttack = attacking(fb, t)
	fa.attackHit = fa.attackHit or {}
	fb.attackHit = fb.attackHit or {}
	if (aAttack or bAttack) and (not aAttack or fa.attackHit[fb]) and (not bAttack or fb.attackHit[fa]) then
		return
	end
	if aAttack then
		fa.attackHit[fb] = true
		if not fa.attackArea then
			fa.attackUntil = -1
		end
	end
	if bAttack then
		fb.attackHit[fa] = true
		if not fb.attackArea then
			fb.attackUntil = -1
		end
	end
	impactMemory[key] = t
	exchange.damageToB =
		math.min(GameConfig.MaxImpactDamage, exchange.damageToB * Combat.weightFactor(sideA.mass, bodyMass(fb)))
	exchange.damageToA =
		math.min(GameConfig.MaxImpactDamage, exchange.damageToA * Combat.weightFactor(sideB.mass, bodyMass(fa)))

	local closing = math.max(exchange.closing, sideA.toward + sideB.toward)

	local function hitOne(
		attacker: any,
		victim: any,
		strikerMass: number,
		damage: number,
		direction: Vector3,
		strikerName: string,
		victimName: string,
		won: boolean
	)
		if damage <= 0.05 or not victim.alive then
			return
		end
		local half = GameConfig.RingSize / 2
		local pos = victim.rig.pelvis.Position
		local nearRopes = math.abs(pos.X) > half - GameConfig.RingOutNearDistance
			or math.abs(pos.Z) > half - GameConfig.RingOutNearDistance
		local cage = workspace:GetAttribute("CageMatch") == true
		local horizontal, lift, impulse =
			Combat.knockback(strikerMass, bodyMass(victim), closing, nearRopes and not cage)
		if cage then
			horizontal = math.min(horizontal, GameConfig.MaxKnockbackSpeedCage)
		end
		-- The loser of the exchange takes the push; the winner barely moves.
		if not won then
			horizontal *= 0.25
			lift *= 0.25
		end
		applyDamage(victim, damage, attacker)
		if not victim.alive then
			Effects.burst(victim.rig.parts[victimName].Position, "Hit", "Hit")
			feedback({
				kind = "hit",
				text = string.format(
					"%s knocked out %s, -%d",
					displayName(attacker),
					displayName(victim),
					math.floor(damage + 0.5)
				),
				damage = damage,
				position = victim.rig.parts[victimName].Position,
				victim = victim.rig.model,
			})
			return
		end
		push(victim, direction, horizontal, lift)
		if won and Combat.shouldRagdoll(impulse, bodyMass(victim)) then
			Match.flop(victim, GameConfig.KnockdownDuration)
			victim.knockedUntil = now() + GameConfig.KnockdownDuration
		end
		flash(victim.rig.parts[victimName])
		if not won then
			feedback({
				kind = "hit",
				damage = damage,
				position = victim.rig.parts[victimName].Position,
				victim = victim.rig.model,
			})
			return
		end
		local sound = if damage >= GameConfig.BigHitDamage then "Hit" else "Bounce"
		Effects.burst(victim.rig.parts[victimName].Position, "Hit", sound)
		local attackerName = displayName(attacker)
		local victimNameText = displayName(victim)
		local line = string.format(
			"%s's %s (%s) hit %s's %s, -%d",
			attackerName,
			limbLabel(strikerName),
			Combat.strengthWord(damage),
			victimNameText,
			limbLabel(victimName),
			math.floor(damage + 0.5)
		)
		if won then
			line = string.format(
				"%s's %s (%s) beat %s's %s, -%d",
				attackerName,
				limbLabel(strikerName),
				Combat.strengthWord(damage),
				victimNameText,
				limbLabel(victimName),
				math.floor(damage + 0.5)
			)
		end
		feedback({
			kind = "hit",
			text = line,
			damage = damage,
			position = victim.rig.parts[victimName].Position,
			victim = victim.rig.model,
		})
	end

	local aWon = exchange.winner == "A"
	local bWon = exchange.winner == "B"
	hitOne(fa, fb, sideA.mass, exchange.damageToB, dir, nameA, nameB, aWon or exchange.winner == "tie")
	hitOne(fb, fa, sideB.mass, exchange.damageToA, -dir, nameB, nameA, bWon or exchange.winner == "tie")
end

local function environmentImpact(f: any, part: BasePart, _name: string, other: BasePart)
	local t = now()
	if paused or phase ~= "Fighting" or not f.alive then
		return
	end
	local rope = other:GetAttribute("RopeSegment") == true
	local post = string.match(other.Name, "^Post%d+$") ~= nil or string.match(other.Name, "^Turnbuckle%d+$") ~= nil
	local mat = other.Name == "Mat" or other.Name == "ArenaFloor" or other.Name == "RingBase"
	if not (rope or post or mat) then
		return
	end
	if rope then
		local rebound = Ropes.hit(f.rig, other, part, t)
		if rebound and not f.rig.floppy then
			f.slideUntil = nil
			f.movementDisabledUntil =
				math.max(f.movementDisabledUntil or 0, t + math.max(0.15, rebound / GameConfig.KnockbackDeceleration))
			f.rig.velocity.Enabled = false
		end
	end
	local velocity = part.AssemblyLinearVelocity or Vector3.zero
	local speed
	if mat then
		speed = math.max(0, -velocity.Y)
		if speed < GameConfig.LandingThreshold then
			f.airborne = false
			return
		end
		if not debounce("land:" .. tostring(f.index), t) then
			return
		end
		local damage = Combat.landingDamage(bodyMass(f), speed)
		if damage > 0.2 then
			applyDamage(f, damage, f.lastAttacker)
			feedback({
				kind = "land",
				text = string.format("%s hit the mat, -%d", displayName(f), math.floor(damage + 0.5)),
				damage = damage,
				position = part.Position,
				victim = f.rig.model,
			})
		end
		return
	end
	speed = velocity.Magnitude
	if speed < GameConfig.EnvironmentThreshold then
		return
	end
	if not debounce("env:" .. tostring(f.index) .. ":" .. other.Name, t) then
		return
	end
	local damage = math.min(
		GameConfig.MaxImpactDamage,
		Combat.impactDamage(speed, GameConfig.EnvironmentDamageScale)
			* math.sqrt(bodyMass(f) / GameConfig.ReferenceMass)
	)
	if damage > 0.2 then
		applyDamage(f, damage, f.lastAttacker)
		feedback({
			kind = "env",
			text = string.format(
				"%s hit the %s, -%d",
				displayName(f),
				if rope then "ropes" else "post",
				math.floor(damage + 0.5)
			),
			damage = damage,
			position = part.Position,
			victim = f.rig.model,
		})
	end
end

local function onTouch(part: BasePart, other: BasePart)
	local owner = partOwner[part]
	if not owner or not other or not other:IsA("BasePart") then
		return
	end
	local otherOwner = partOwner[other]
	if otherOwner then
		if otherOwner.f ~= owner.f then
			resolveWrestlerImpact(owner.f, part, owner.name, otherOwner.f, other, otherOwner.name)
		end
	else
		environmentImpact(owner.f, part, owner.name, other)
	end
end

registerRig = function(f: any)
	for part, owner in partOwner do
		if owner.f == f or not part.Parent then
			partOwner[part] = nil
		end
	end
	for _, name in Rig.Order do
		local part = f.rig.parts[name]
		if part then
			partOwner[part] = { f = f, name = name }
			part.Touched:Connect(function(other)
				onTouch(part, other)
			end)
		end
	end
end

-- Headless worlds and slow contacts: also check nearby parts while an attack is active.
local function sampleContacts()
	local t = now()
	if paused or phase ~= "Fighting" then
		return
	end
	for _, f in fighters do
		if f.alive and attacking(f, t) and t >= (f.attackActiveAt or 0) and not f.grab and not f.grabbedBy then
			local limbName = f.attackLimb or "RightHand"
			local limb = f.rig.parts[limbName]
			if limb then
				for _, other in fighters do
					if other ~= f and other.alive then
						local best, bestName, bestDist = nil, nil, math.huge
						for _, name in Rig.Order do
							local part = other.rig.parts[name]
							local d = (part.Position - limb.Position).Magnitude
							if d < bestDist then
								best, bestName, bestDist = part, name, d
							end
						end
						local reach = 2.2 + 1.2 * f.rig.desc.scale
						local offset = flat(other.rig.pelvis.Position - f.rig.pelvis.Position)
						local inFront = f.attackArea
							or offset.Magnitude < 1.5
							or RagdollBuilder.forward(f.rig):Dot(offset.Unit) > 0.15
						if best and bestDist <= reach and inFront then
							resolveWrestlerImpact(f, limb, limbName, other, best, bestName :: string)
						end
					end
				end
			end
		end
	end
end

local function beginAttack(f: any, attack: any, speed: number?)
	local timing = Combat.moveTiming(speed or 1)
	f.moveSpeed = timing.speed
	f.attackStartedAt = now()
	f.attackHit = {}
	f.attackUntil = now() + GameConfig.AttackWindow
	f.attackLimb = if attack and attack.limb then attack.limb else "RightHand"
	f.attackArea = attack and attack.area == true
	for _, j in f.rig.joints do
		j.motor.MaxAngularVelocity = timing.angularVelocity
	end
	f.recoveryUntil = now() + timing.duration + timing.recovery
	f.nextAttackAt = now() + math.max(GameConfig.PoseCooldown, timing.strikeDelay + timing.recovery + 0.2)
	f.attackActiveAt = now() + timing.strikeDelay
end

local function aim(f: any)
	local target = nearest(f, 12)
	if target then
		RagdollBuilder.face(f.rig, target.rig.pelvis.Position - f.rig.pelvis.Position)
	end
end

function Match.performPose(f: any, angles: any, attack: any?, preview: boolean?, speed: number?): boolean
	if not f or not f.alive or f.rig.floppy or f.grab then
		return false
	end
	if phase ~= "Fighting" and phase ~= "Countdown" then
		return false
	end
	if not preview and now() - f.lastPose < GameConfig.PoseCooldown then
		return false
	end
	if not preview and f.nextAttackAt and now() < f.nextAttackAt then
		return false
	end
	if not preview then
		f.lastPose = now()
	end
	f.poseToken += 1
	local rig = f.rig
	if attack then
		aim(f)
	end
	local timing = Combat.moveTiming(speed or f.moveSpeed or 1)
	f.posingUntil = now() + timing.duration
	f.clip = {
		from = rig.angles or PoseConfig.Idle,
		target = angles,
		start = now(),
		duration = timing.duration,
		speed = timing.speed,
	}
	if attack and phase == "Fighting" and not preview then
		beginAttack(f, attack, speed)
		SoundManifest.play("Swing", rig.parts.RightHand)
	end
	return true
end

function Match.previewPose(player: Player, angles: any)
	local f = byPlayer[player]
	if f and f.alive and not f.rig.floppy and (phase ~= "Fighting" or paused) then
		Match.performPose(f, angles, nil, true)
	end
end

function Match.shove(f: any)
	if not f or not f.alive or f.rig.floppy or phase ~= "Fighting" then
		return
	end
	if now() - f.lastShove < 1 then
		return
	end
	f.lastShove = now()
	aim(f)
	beginAttack(f, { limb = "RightHand" }, 1)
	f.posingUntil = now() + 0.4
end

local function throwGrabbed(f: any)
	local g = f.grab
	if not g then
		return
	end
	local v = g.victim
	releaseGrab(f)
	if not f.alive or not v.alive then
		return
	end
	local direction = Vector3.zero
	if f.move.Magnitude > 0.1 then
		direction = flat(f.move).Unit
	elseif f.throwDirection then
		direction = f.throwDirection
	else
		direction = flat(v.rig.pelvis.Position - f.rig.pelvis.Position)
		direction = if direction.Magnitude > 0.01 then direction.Unit else RagdollBuilder.forward(f.rig)
	end
	f.throwDirection = nil
	RagdollBuilder.face(f.rig, direction)
	-- A throw transfers the thrower's momentum. Damage and knockdown come from that momentum.
	local throwSpeed = GameConfig.ThrowSpeed
		+ flat(f.rig.pelvis.AssemblyLinearVelocity or Vector3.zero).Magnitude * 0.25
	local impulse, targetDelta = Combat.momentumTransfer(bodyMass(f), bodyMass(v), throwSpeed)
	local damage = Combat.impactDamage(throwSpeed) * math.clamp(bodyMass(f) / math.max(0.05, bodyMass(v)), 0.6, 1.6)
	applyDamage(v, damage, f)
	if v.alive then
		local lift = math.min(GameConfig.MaxLift, targetDelta * GameConfig.LiftRatio)
		push(v, direction, targetDelta, lift)
		if Combat.shouldRagdoll(impulse, bodyMass(v)) then
			Match.flop(v, GameConfig.KnockdownDuration)
		end
		feedback({
			kind = "throw",
			text = string.format("%s threw %s, -%d", displayName(f), displayName(v), math.floor(damage + 0.5)),
			damage = damage,
			position = v.rig.pelvis.Position,
			victim = v.rig.model,
		})
	end
	Effects.burst(v.rig.pelvis.Position, "Dust", "Grab")
	f.clip = nil
	f.posingUntil = 0
end

function Match.grab(f: any)
	if not f or not f.alive or phase ~= "Fighting" then
		return
	end
	if f.grab then
		throwGrabbed(f)
		return
	end
	if f.rig.floppy or f.grabbedBy or now() - f.lastGrab < GameConfig.GrabCooldown then
		return
	end
	local range = 4 + 1.8 * f.rig.desc.scale
	local target = nearest(f, range)
	f.lastGrab = now()
	if not target or target.grabbedBy or target.grab then
		notify(f.player, "Get closer to another wrestler to grab them.")
		SoundManifest.play("Error", f.rig.pelvis)
		f.lastGrab = now() - GameConfig.GrabCooldown + 0.3
		return
	end

	aim(f)
	f.poseToken += 1
	f.clip = nil
	f.posingUntil = now() + GameConfig.GrabHoldTime
	RagdollBuilder.setPose(f.rig, Animations.Grab, 1.5)
	Match.flop(target, GameConfig.GrabHoldTime + 0.5)

	-- Pull the captured wrestler in front of the holder with a temporary constraint.
	local holderAnchor = Instance.new("Attachment")
	holderAnchor.Name = "GrabHolder"
	holderAnchor.Position = Vector3.new(0, 0.6, -2.8 * math.max(f.rig.desc.scale, target.rig.desc.scale))
	holderAnchor.Parent = f.rig.pelvis
	local victimAnchor = Instance.new("Attachment")
	victimAnchor.Name = "GrabVictim"
	victimAnchor.Parent = target.rig.pelvis
	local hold = Instance.new("AlignPosition")
	hold.Name = "GrabHold"
	hold.Mode = Enum.PositionAlignmentMode.TwoAttachment
	hold.Attachment0 = victimAnchor
	hold.Attachment1 = holderAnchor
	hold.ApplyAtCenterOfMass = true
	hold.ReactionForceEnabled = false
	hold.MaxForce = target.rig.mass * workspace.Gravity * 6
	hold.MaxVelocity = 60
	hold.Responsiveness = 60
	hold.Parent = target.rig.pelvis

	f.grab = {
		holder = f,
		victim = target,
		untilTime = now() + GameConfig.GrabHoldTime,
		items = { hold, holderAnchor, victimAnchor },
	}
	target.grabbedBy = f
	SoundManifest.play("Grab", f.rig.pelvis)
end

function Match.getFighter(player: Player): any
	return byPlayer[player]
end

function Match.trigger(player: Player, slot: any)
	local profile = PlayerData.get(player)
	if not profile then
		return
	end
	if not PlayerData.isUnlocked(profile, slot) then
		if PoseConfig.isSlot(slot) then
			local p = PoseConfig.Poses[slot]
			notify(
				player,
				string.format(
					"%s unlocks at %d win%s or %d points.",
					p.name,
					p.wins,
					if p.wins == 1 then "" else "s",
					p.points
				)
			)
		end
		return
	end
	local f = byPlayer[player]
	if f then
		local saved = profile.poses[tostring(slot)]
		Match.performPose(f, saved, PoseConfig.Poses[slot].attack, false, saved.speed)
	end
end

function Match.move(player: Player, value: any)
	local f = byPlayer[player]
	local v = GameRules.sanitizeMove(value)
	if f and v then
		f.move = v
		f.moveTime = now()
	end
end

function Match.action(player: Player, action: any)
	local f = byPlayer[player]
	if not f or not f.alive then
		return
	end
	if action == "Shove" then
		Match.shove(f)
	elseif action == "Grab" then
		Match.grab(f)
	elseif action == "Flop" and phase == "Fighting" then
		if now() - f.lastFlop >= 2.5 then
			f.lastFlop = now()
			Match.flop(f, 1.2)
		end
	end
end

function Match.rebuild(player: Player): string
	local f = byPlayer[player]
	if not f or not f.alive then
		return "Character saved for your next round."
	end
	if phase == "Ended" then
		return "Character saved. It will appear at the start of your next round."
	end
	if phase == "Fighting" and (f.rig.floppy or f.grab or f.grabbedBy or now() < f.knockedUntil) then
		-- Keep the current wrestler; the saved settings are used next round unless applied later.
		return "Character saved. Stand steady and apply again, or wait for the next round."
	end
	if f.lastRebuild and now() - f.lastRebuild < 1 then
		return "Character saved. Wait a moment before applying another change."
	end
	f.lastRebuild = now()
	local old = f.rig
	local character = PlayerData.get(player).character
	local height = Rig.describe(character).pelvisHeight
	local pos = old.pelvis.Position
	local p = Vector3.new(pos.X, GameConfig.MatTop + height + 0.2, pos.Z)
	f.rig = buildRig(f, CFrame.new(p) * CFrame.Angles(0, old.yaw, 0))
	registerRig(f)
	old.model:Destroy()
	f.poseToken += 1
	f.clip = nil
	f.floppyUntil = 0
	f.posingUntil = 0
	updateLabel(f)
	return "Character applied!"
end

local function freeIndex(): number?
	for i = 1, GameConfig.MaxFighters do
		local used = false
		for _, f in fighters do
			if f.index == i then
				used = true
			end
		end
		if not used then
			return i
		end
	end
	return nil
end

function Match.addPlayer(player: Player)
	if joined[player] then
		return
	end
	joined[player] = true
	ready[player] = false
	editing[player] = false
	player:SetAttribute("InMatch", false)
	player:SetAttribute("Ready", false)
	if settingsHost == nil then
		settingsHost = player
	end
	publishLobby()
end

function Match.setEditing(player: Player, value: any)
	if not joined[player] or type(value) ~= "boolean" then
		return
	end
	editing[player] = value
	refreshPause()
end

function Match.setReady(player: Player)
	if not joined[player] then
		return
	end
	if ready[player] then
		return
	end
	ready[player] = true
	editing[player] = false
	if not table.find(queue, player) then
		table.insert(queue, player)
	end
	if settingsHost == nil or settingsHost.Parent ~= Players then
		settingsHost = player
	end
	refreshPause()

	if (phase == "Countdown" or phase == "Fighting") and not paused then
		-- Join the next round rather than interrupting this one, except replace the practice bot if there is room.
		for i, f in fighters do
			if not f.player then
				f.alive = false
				removeFighterModel(f)
				table.remove(fighters, i)
				for _, other in fighters do
					if other.lastAttacker == f then
						other.lastAttacker = nil
					end
				end
				break
			end
		end
		local index = freeIndex()
		if index and not byPlayer[player] then
			addFighter(player, index)
		else
			notify(player, "You're ready. You'll join the next round.")
		end
	end
end

function Match.isHost(player: Player): boolean
	return settingsHost == player
end

function Match.setSettings(player: Player, input: any): (boolean, string)
	if settingsHost ~= player then
		return false, "Only the host can change match settings."
	end
	if phase == "Countdown" or phase == "Fighting" or phase == "Ended" then
		-- Store for the next match start, but never rebuild the ring mid-match.
		settings = MatchSettings.sanitize(input)
		publishLobby()
		return true, "Settings saved for the next match."
	end
	settings = MatchSettings.sanitize(input)
	publishLobby()
	return true, "Match settings saved."
end

function Match.getSettings(): any
	return settings
end

local function applyRingSettings()
	local key = tostring(settings.RopeSpringiness) .. ":" .. tostring(settings.CageMatch)
	if key == appliedSettingsKey and workspace:FindFirstChild("WrestlingArena") then
		return
	end
	appliedSettingsKey = key
	Ring.build(settings)
end

function Match.removePlayer(player: Player)
	ready[player] = nil
	editing[player] = nil
	joined[player] = nil
	if settingsHost == player then
		settingsHost = nil
		for other in joined do
			if other.Parent == Players then
				settingsHost = other
				break
			end
		end
	end
	refreshPause()
	local idx = table.find(queue, player)
	if idx then
		table.remove(queue, idx)
	end
	local f = byPlayer[player]
	if f then
		f.alive = false
		f.disconnected = true
		removeFighterModel(f)
		local i = table.find(fighters, f)
		if i then
			table.remove(fighters, i)
		end
		for _, other in fighters do
			if other.lastAttacker == f then
				other.lastAttacker = nil
			end
		end
	end
	byPlayer[player] = nil
end

local function clearRound()
	for _, f in fighters do
		removeFighterModel(f)
		if f.player then
			if byPlayer[f.player] == f then
				byPlayer[f.player] = nil
				f.player:SetAttribute("InMatch", false)
			end
		end
	end
	table.clear(fighters)
	table.clear(byPlayer)
end

local function startRound()
	clearRound()
	applyRingSettings()
	if session then
		local index = 0
		for _, player in session.players do
			if player.Parent == Players and index < GameConfig.MaxFighters then
				index += 1
				addFighter(player, index)
			end
		end
		for b = 1, session.bots do
			if index < GameConfig.MaxFighters then
				index += 1
				local bot = addFighter(nil, index)
				bot.botNumber = b
				updateLabel(bot)
			end
		end
		if index == 0 then
			return false
		end
		sessionStarted = true
		workspace:SetAttribute("MatchMode", session.mode)
		setPhase("Countdown", GameConfig.Countdown, Matchmaking.modeName(session.mode) .. ": get ready!")
		return true
	end
	-- Players who missed the previous round are placed at the front below.
	local selected = {}
	for _, player in queue do
		if
			ready[player]
			and not editing[player]
			and player.Parent == Players
			and not Match.isQueued(player)
			and #selected < GameConfig.MaxFighters
		then
			table.insert(selected, player)
		end
	end
	if #selected == 0 then
		return false
	end
	for i, player in selected do
		addFighter(player, i)
	end
	if #selected == 1 then
		addFighter(nil, 2)
	end
	local waiting = {}
	for _, player in queue do
		if not table.find(selected, player) then
			table.insert(waiting, player)
		end
	end
	for _, player in selected do
		table.insert(waiting, player)
	end
	queue = waiting
	workspace:SetAttribute("MatchMode", "Practice")
	setPhase("Countdown", GameConfig.Countdown, "Get ready!")
	return true
end

local function finishRound()
	local winner = GameRules.winner(fighters)
	local realPlayers = 0
	for _, f in fighters do
		if f.player then
			realPlayers += 1
		end
	end

	-- Clear grabs before rewarding; release doesn't change health.
	for _, f in fighters do
		clearGrabs(f)
	end
	for _, f in fighters do
		f.move = Vector3.zero
		if f.player then
			local points, wins = GameRules.reward(f == winner, realPlayers)
			award(f.player, points, wins)
		end
		if f.alive then
			f.rig.velocity.PlaneVelocity = Vector2.zero
		end
	end
	if winner then
		RagdollBuilder.setFloppy(winner.rig, false)
		winner.clip = nil
		RagdollBuilder.setPose(winner.rig, PoseConfig.Poses[1].joints, 1.2)
		Effects.burst(winner.rig.parts.Head.Position + Vector3.new(0, 2, 0), "Celebrate", nil)
		SoundManifest.play("Cheer")
	end
	local text = if winner then displayName(winner) .. " wins!" else "It's a draw!"
	if session then
		local results = { mode = session.mode, winner = if winner then displayName(winner) else nil, players = {} }
		for _, f in fighters do
			if f.player then
				local profile = PlayerData.get(f.player)
				table.insert(results.players, {
					userId = f.player.UserId,
					name = f.player.DisplayName,
					won = f == winner,
					points = if profile then profile.points else 0,
					wins = if profile then profile.wins else 0,
					unlocked = if profile
						then (function()
							local n = 0
							for _, v in profile.unlocked do
								if v then
									n += 1
								end
							end
							return n
						end)()
						else 0,
				})
			end
		end
		session.results = results
		setPhase("Ended", Matchmaking.ResultsTime, text)
		return
	end
	setPhase("Ended", GameConfig.Intermission, text)
end

local function step(dt: number)
	if paused then
		return
	end
	local t = now()
	local half = GameConfig.RingSize / 2
	sampleContacts()
	for i = #fighters, 1, -1 do
		local f = fighters[i]
		if f then
			local rig = f.rig
			if not f.alive then
				if f.removeAt and t >= f.removeAt then
					f.removeAt = nil
					removeFighterModel(f)
				end
			elseif not rig.model.Parent then
				eliminate(f, "ko")
			else
				local pos = rig.pelvis.Position

				if f.grab and phase == "Fighting" and t >= f.grab.untilTime then
					throwGrabbed(f)
				end

				if rig.floppy and t >= f.floppyUntil then
					RagdollBuilder.setFloppy(rig, false)
					f.knockedUntil = math.min(f.knockedUntil, t + 0.1)
				end

				local movement = f.move
				if f.player then
					if t - f.moveTime > 1 then
						movement = Vector3.zero
					end
				else
					-- Simple practice opponent: approach the player and occasionally punch.
					movement = Vector3.zero
					if phase == "Fighting" then
						if not f.aiReady then
							f.aiReady = true
							f.nextAI = math.max(f.nextAI, t + 1.5)
						end
						local target = chooseTarget(f)
						local distance = if target then flat(target.rig.pelvis.Position - pos).Magnitude else math.huge
						if target then
							local delta = flat(target.rig.pelvis.Position - pos)
							if
								(math.abs(pos.X) > half - 4 or math.abs(pos.Z) > half - 4)
								and flat(pos).Magnitude > 0
							then
								movement = -flat(pos).Unit * 0.7
							elseif distance > 4 then
								movement = delta.Unit * 0.55
							end
							-- Readable attacks: face the target, wind up visibly, then strike.
							if f.aiWindupUntil and t >= f.aiWindupUntil then
								f.aiWindupUntil = nil
								if distance < 6.5 and not f.rig.floppy then
									f.aiCount = (f.aiCount or 0) + 1
									if f.aiCount % 4 == 0 then
										Match.grab(f)
									else
										local slot = if f.aiCount % 3 == 0 then 3 else 2
										local pose = PoseConfig.Poses[slot]
										Match.performPose(f, pose.joints, pose.attack, false, pose.speed or 1)
									end
								end
								f.nextAI = t + 2.1
							elseif f.aiWindupUntil then
								movement = Vector3.zero
								RagdollBuilder.face(f.rig, target.rig.pelvis.Position - pos)
							elseif t >= f.nextAI then
								if distance < 6 and not f.rig.floppy then
									f.aiWindupUntil = t + 0.45
									f.clip = {
										from = f.rig.angles or PoseConfig.Idle,
										target = PoseConfig.Poses[1].joints,
										start = t,
										duration = 0.4,
									}
									f.posingUntil = t + 0.45
									movement = Vector3.zero
								else
									f.nextAI = t + 0.6
									RagdollBuilder.face(f.rig, target.rig.pelvis.Position - pos)
								end
							end
						end
					end
				end

				if phase ~= "Fighting" then
					movement = Vector3.zero
				end

				-- Ring-out only when the wrestler ends up outside the ring, after going over the ropes.
				-- Cage matches disable ring-outs entirely.
				local cage = workspace:GetAttribute("CageMatch") == true
				local outside = math.abs(pos.X) > half + 1.2 or math.abs(pos.Z) > half + 1.2
				local onOutsideFloor = outside and pos.Y < GameConfig.MatTop - 0.5
				if phase == "Fighting" and not cage and (outside or onOutsideFloor or pos.Y < -2) then
					eliminate(f, "ringout")
				else
					-- Update procedural animation at 20 Hz, including rigid recovery checkpoints.
					f.animTime += dt or (1 / 60)
					if f.animTime >= 0.05 then
						local elapsed = f.animTime
						f.animTime = 0
						if not rig.floppy and phase ~= "Ended" then
							if f.clip then
								local clip = f.clip
								local age = t - clip.start
								if age >= clip.duration then
									f.clip = nil
									RagdollBuilder.setPose(rig, PoseConfig.Idle, 1)
								else
									RagdollBuilder.setPose(
										rig,
										Animations.pose(clip.from, clip.target, age, clip.duration, clip.speed),
										1.5
									)
								end
							elseif f.grab then
								RagdollBuilder.setPose(rig, Animations.Grab, 1.5)
							elseif movement.Magnitude > 0.05 then
								f.walkPhase += elapsed * 10 * math.max(0.5, movement.Magnitude)
								RagdollBuilder.setPose(
									rig,
									Animations.walk(f.walkPhase, math.min(1, movement.Magnitude)),
									1
								)
								f.walking = true
							elseif f.walking then
								f.walking = false
								RagdollBuilder.setPose(rig, PoseConfig.Idle, 1)
							end
						elseif rig.floppy and not f.grabbedBy then
							f.clip = nil
							f.walking = true
						end
					end

					rig.support.Position = Vector3.new(pos.X, RagdollBuilder.supportHeight(rig), pos.Z)
					if not rig.floppy then
						local temporarilyDisabled = f.movementDisabledUntil and t < f.movementDisabledUntil
						rig.velocity.Enabled = not temporarilyDisabled
						rig.velocity.PlaneVelocity = Vector2.new(movement.X, movement.Z) * GameConfig.MoveSpeed
						if f.slideUntil and t < f.slideUntil then
							local remaining =
								math.max(0, f.slideSpeed - GameConfig.KnockbackDeceleration * (t - f.slideStart))
							rig.velocity.Enabled = true
							rig.velocity.PlaneVelocity = Vector2.new(f.slideDirection.X, f.slideDirection.Z) * remaining
						end
						if movement.Magnitude > 0.05 and not (f.posingUntil and t < f.posingUntil) then
							RagdollBuilder.face(rig, movement)
						end
					end
				end
			end
		end
	end
end

function Match.start()
	setPhase("Waiting", 0, "Waiting for wrestlers...")
	Ring.build(settings)
	appliedSettingsKey = tostring(settings.RopeSpringiness) .. ":" .. tostring(settings.CageMatch)
	RunService.Heartbeat:Connect(step)
	publishLobby()
	task.spawn(function()
		while true do
			task.wait(0.1)
			if paused then
				continue
			end
			if phase == "Waiting" then
				if session then
					if not sessionStarted then
						startRound()
					end
				elseif role == "Lobby" then
					startRound()
				end
			elseif phase == "Countdown" then
				if now() >= phaseEnds then
					setPhase("Fighting", GameConfig.RoundTime, "Fight!")
					SoundManifest.play("Start")
				end
			elseif phase == "Fighting" then
				local alive, humans = 0, 0
				for _, f in fighters do
					if f.alive then
						alive += 1
					end
					if f.player then
						humans += 1
					end
				end
				if humans == 0 then
					clearRound()
					setPhase("Waiting", 0, "Waiting for wrestlers...")
				elseif alive <= 1 or now() >= phaseEnds then
					finishRound()
				end
			elseif phase == "Ended" then
				if now() >= phaseEnds then
					if session then
						if not sessionDone then
							sessionDone = true
							local finished = session
							if onSessionEnded then
								task.spawn(onSessionEnded, finished)
							end
						end
					else
						clearRound()
						if not startRound() then
							setPhase("Waiting", 0, "Waiting for wrestlers...")
						end
					end
				end
			end
		end
	end)
end

-- Queued players are kept out of lobby practice rounds.
local queuedCheck: ((Player) -> boolean)? = nil
function Match.setQueuedCheck(callback: (Player) -> boolean)
	queuedCheck = callback
end
function Match.isQueued(player: Player): boolean
	return queuedCheck ~= nil and queuedCheck(player)
end

function Match.setRole(newRole: string)
	role = newRole
	workspace:SetAttribute("ServerRole", newRole)
end

function Match.getRole(): string
	return role
end

-- True while a round is counting down or being fought.
function Match.isMidMatch(): boolean
	return phase == "Countdown" or phase == "Fighting"
end

function Match.onSessionEnded(callback: (any) -> ())
	onSessionEnded = callback
end

-- Start an assigned match with the given players and bots.
function Match.startSession(config: any)
	session = config
	sessionStarted = false
	sessionDone = false
	if phase ~= "Waiting" then
		clearRound()
		setPhase("Waiting", 0, "Preparing match...")
	end
end

-- After a local (Studio or fallback) match, return to the lobby practice loop.
function Match.endSession()
	session = nil
	sessionStarted = false
	sessionDone = false
	clearRound()
	workspace:SetAttribute("MatchMode", "Practice")
	setPhase("Waiting", 0, "Waiting for wrestlers...")
end

function Match.sessionPlayersPresent(): number
	if not session then
		return 0
	end
	local n = 0
	for _, player in session.players do
		if player.Parent == Players then
			n += 1
		end
	end
	return n
end

return Match
