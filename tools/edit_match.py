
p='src/server/Match.luau'
s=open(p).read()

s=s.replace('-- Match loop: up to four wrestlers, or one player against a practice dummy.',
'-- Match loop: lobby practice (ready players, or one player against a practice bot)\n-- and assigned matches of 2 to 6 wrestlers from matchmaking.',1)

old='''local appliedSettingsKey = ""
'''
new='''local appliedSettingsKey = ""
-- Server role: "Lobby" runs practice and queues; "Match" runs one assigned match.
local role = "Lobby"
-- Assigned match: { mode, players = {Player}, bots, private }.
local session: any = nil
local sessionStarted = false
local sessionDone = false
local onSessionEnded: ((any) -> ())? = nil
'''
assert old in s
s=s.replace(old,new,1)

old='''local function displayName(f: any): string
	return if f.player then f.player.DisplayName else "Bouncy Bot"
end'''
new='''local function displayName(f: any): string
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
end'''
assert old in s
s=s.replace(old,new,1)

old='''						local target, distance = nearest(f)
						if target then'''
new='''						local target = chooseTarget(f)
						local distance = if target
							then flat(target.rig.pelvis.Position - pos).Magnitude
							else math.huge
						if target then'''
assert old in s
s=s.replace(old,new,1)

start=s.index('local function startRound()')
end=s.index('local function finishRound()')
new='''local function startRound()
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

'''
s=s[:start]+new+s[end:]

old='''	setPhase("Ended", GameConfig.Intermission, if winner then displayName(winner) .. " wins!" else "It's a draw!")
end'''
new='''	local text = if winner then displayName(winner) .. " wins!" else "It's a draw!"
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
				})
			end
		end
		session.results = results
		setPhase("Ended", Matchmaking.ResultsTime, text)
		return
	end
	setPhase("Ended", GameConfig.Intermission, text)
end'''
assert old in s
s=s.replace(old,new,1)

old='''			elseif phase == "Ended" then
				if now() >= phaseEnds then
					clearRound()
					if not startRound() then
						setPhase("Waiting", 0, "Waiting for wrestlers...")
					end
				end
			end'''
new='''			elseif phase == "Ended" then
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
			end'''
assert old in s
s=s.replace(old,new,1)

old='''		while true do
			task.wait(0.1)
			if paused then
				continue
			end
			if phase == "Waiting" then
				startRound()'''
new='''		while true do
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
				end'''
assert old in s
s=s.replace(old,new,1)

old='''return Match
'''
new='''-- Queued players are kept out of lobby practice rounds.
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
'''
assert s.endswith(old)
s=s[:-len(old)]+new

s=s.replace('local Combat = require(Shared.Combat)','local Combat = require(Shared.Combat)\nlocal Matchmaking = require(Shared.Matchmaking)',1)
open(p,'w').write(s)
print("ok")
