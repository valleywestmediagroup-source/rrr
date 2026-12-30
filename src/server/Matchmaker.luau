-- Matchmaking server: server role, friend parties, cross-server queues, reserved match servers.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TeleportService = game:GetService("TeleportService")
local MemoryStoreService = game:GetService("MemoryStoreService")
local HttpService = game:GetService("HttpService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Matchmaking = require(Shared.Matchmaking)
local GameRules = require(Shared.GameRules)
local Remotes = ReplicatedStorage:WaitForChild("Remotes")

local Match = require(script.Parent.Match)
local PlayerData = require(script.Parent.PlayerData)

local Matchmaker = {}

local IS_STUDIO = RunService:IsStudio()
local JOB = if game.JobId ~= "" then game.JobId else "studio-" .. HttpService:GenerateGUID(false)

local function retry(label: string, attempts: number, fn: () -> ...any): (boolean, ...any)
	local last: any = nil
	for i = 1, attempts do
		local results = table.pack(pcall(fn))
		if results[1] then
			return true, table.unpack(results, 2, results.n)
		end
		last = results[2]
		if i < attempts then
			task.wait(0.5 * i)
		end
	end
	warn("[Rubber Ring Rumble] " .. label .. " failed:", last)
	return false, last
end

-- ---------------------------------------------------------------- role
local role = "Lobby"
local matchInfo: any = nil -- on match servers: { mode, players = {userId}, bots, private }

local function detectRole()
	local reserved = game.PrivateServerId ~= "" and game.PrivateServerOwnerId == 0
	if not reserved then
		return
	end
	-- Reserved servers are match servers. Read the match description from the first arrival.
	role = "Match"
	local deadline = os.clock() + Matchmaking.ArrivalTimeout
	while not matchInfo and os.clock() < deadline do
		for _, player in Players:GetPlayers() do
			local ok, joinData = pcall(function()
				return player:GetJoinData()
			end)
			local data = ok and joinData and joinData.TeleportData
			if type(data) == "table" and data.kind == "match" and Matchmaking.isMode(data.mode) then
				matchInfo = data
				break
			end
		end
		if not matchInfo then
			task.wait(0.25)
		end
	end
end

-- ---------------------------------------------------------------- state
type Party = { id: string, leader: number, members: { number } }
local parties: { [string]: Party } = {}
local partyOf: { [number]: string } = {}
local partyMode: { [string]: string } = {}

type LocalTicket = { id: string, mode: string, members: { number }, queuedAt: number, partyId: string }
local localQueues: { [string]: { LocalTicket } } = { Duel = {}, BattleRoyale = {} }
local queuedTicket: { [number]: LocalTicket } = {}
local useLocal = IS_STUDIO
local memoryFailures = 0

local teleporting: { [number]: boolean } = {}
local limiter = GameRules.newLimiter(6, 2)

local function notify(player: Player?, message: string)
	if player and player.Parent == Players then
		Remotes.Notify:FireClient(player, message)
	end
end

local function playerById(userId: number): Player?
	for _, player in Players:GetPlayers() do
		if player.UserId == userId then
			return player
		end
	end
	return nil
end

local function nameOf(userId: number): string
	local p = playerById(userId)
	return if p then p.DisplayName else "Friend"
end

-- ---------------------------------------------------------------- memory store
local maps: { [string]: any } = {}
local function map(name: string): any
	if not maps[name] then
		maps[name] = MemoryStoreService:GetSortedMap("RRR_" .. name)
	end
	return maps[name]
end

local function memoryOk(ok: boolean)
	if ok then
		memoryFailures = 0
	else
		memoryFailures += 1
		if memoryFailures >= 3 and not useLocal then
			useLocal = true
			warn("[Rubber Ring Rumble] Matchmaking storage unavailable; matching players on this server only.")
		end
	end
end

-- Parties live in MemoryStore so friends on different servers can share one.
local function saveParty(party: Party)
	if IS_STUDIO then
		return
	end
	retry("Save party", 3, function()
		map("Parties"):SetAsync(party.id, { leader = party.leader, members = party.members }, 3600)
	end)
end

local function loadParty(partyId: string): Party?
	if parties[partyId] then
		return parties[partyId]
	end
	if IS_STUDIO then
		return nil
	end
	local ok, value = retry("Load party", 2, function()
		return map("Parties"):GetAsync(partyId)
	end)
	if ok and type(value) == "table" and type(value.members) == "table" then
		local party = { id = partyId, leader = value.leader, members = value.members }
		parties[partyId] = party
		return party
	end
	return nil
end

local function setPlayerParty(userId: number, partyId: string?)
	partyOf[userId] = partyId
	if IS_STUDIO then
		return
	end
	retry("Save party membership", 2, function()
		if partyId then
			map("PlayerParty"):SetAsync(tostring(userId), partyId, 3600)
		else
			map("PlayerParty"):RemoveAsync(tostring(userId))
		end
	end)
end

local function storedPartyOf(userId: number): string?
	if IS_STUDIO then
		return partyOf[userId]
	end
	local ok, value = retry("Load party membership", 2, function()
		return map("PlayerParty"):GetAsync(tostring(userId))
	end)
	return if ok and type(value) == "string" then value else partyOf[userId]
end

-- ---------------------------------------------------------------- parties
local function newParty(leader: number): Party
	local party = { id = HttpService:GenerateGUID(false), leader = leader, members = { leader } }
	parties[party.id] = party
	partyMode[party.id] = "Duel"
	saveParty(party)
	setPlayerParty(leader, party.id)
	return party
end

local function partyFor(player: Player): Party
	local id = partyOf[player.UserId]
	local party = id and parties[id]
	if party then
		return party
	end
	return newParty(player.UserId)
end

local function leaveParty(userId: number)
	local id = partyOf[userId]
	local party = id and parties[id]
	partyOf[userId] = nil
	if not party then
		return
	end
	local i = table.find(party.members, userId)
	if i then
		table.remove(party.members, i)
	end
	if #party.members == 0 then
		parties[party.id] = nil
	else
		if party.leader == userId then
			party.leader = party.members[1]
		end
		saveParty(party)
	end
end

local function joinParty(player: Player, party: Party)
	if table.find(party.members, player.UserId) then
		return
	end
	if #party.members >= 6 then
		notify(player, "That party is full.")
		return
	end
	leaveParty(player.UserId)
	table.insert(party.members, player.UserId)
	saveParty(party)
	setPlayerParty(player.UserId, party.id)
	for _, id in party.members do
		notify(playerById(id), player.DisplayName .. " joined the party.")
	end
end

local function friendIdFor(player: Player): (number?, string?)
	if player.FollowUserId and player.FollowUserId > 0 then
		return player.FollowUserId
	end
	local ok, joinData = pcall(function()
		return player:GetJoinData()
	end)
	if ok and type(joinData) == "table" then
		local referred = joinData.ReferredByPlayerId
		if type(referred) == "number" and referred > 0 then
			return referred
		end
		local data = joinData.TeleportData
		if type(data) == "table" and type(data.partyId) == "string" and data.kind ~= "return" then
			return nil, data.partyId
		end
	end
	return nil
end

-- ---------------------------------------------------------------- status to clients
local statusCache: { [number]: any } = {}

local function sendState(player: Player)
	if role ~= "Lobby" then
		Remotes.MatchmakingState:FireClient(player, { role = role, mode = matchInfo and matchInfo.mode })
		return
	end
	local party = partyFor(player)
	local members = {}
	for _, id in party.members do
		table.insert(members, { userId = id, name = nameOf(id), leader = id == party.leader })
	end
	local ticket = queuedTicket[player.UserId]
	local queue = nil
	if ticket then
		local found = statusCache[player.UserId]
		queue = {
			mode = ticket.mode,
			modeName = Matchmaking.modeName(ticket.mode),
			since = ticket.queuedAt,
			found = if found then found else #ticket.members,
			size = Matchmaking.Modes[ticket.mode].size,
		}
	end
	Remotes.MatchmakingState:FireClient(player, {
		role = role,
		party = {
			id = party.id,
			members = members,
			isLeader = party.leader == player.UserId,
			mode = partyMode[party.id] or "Duel",
		},
		queue = queue,
		localOnly = useLocal,
	})
end

local function broadcast()
	for _, player in Players:GetPlayers() do
		if PlayerData.get(player) then
			sendState(player)
		end
	end
end

-- ---------------------------------------------------------------- queue storage
local function queueMap(mode: string): any
	return map("Queue_" .. mode)
end

local function writeTicket(ticket: LocalTicket): boolean
	if useLocal then
		return true
	end
	local ok = retry("Queue join", 3, function()
		queueMap(ticket.mode):SetAsync(ticket.id, {
			id = ticket.id,
			members = ticket.members,
			queuedAt = ticket.queuedAt,
			partyId = ticket.partyId,
		}, Matchmaking.QueueTimeout + 60, ticket.queuedAt)
	end)
	memoryOk(ok)
	return ok or useLocal
end

local function removeTicket(ticket: LocalTicket)
	local list = localQueues[ticket.mode]
	local i = table.find(list, ticket)
	if i then
		table.remove(list, i)
	end
	for _, id in ticket.members do
		if queuedTicket[id] == ticket then
			queuedTicket[id] = nil
		end
		statusCache[id] = nil
	end
	if not useLocal then
		retry("Queue leave", 3, function()
			queueMap(ticket.mode):RemoveAsync(ticket.id)
		end)
	end
end

local function readQueue(mode: string): { any }?
	local ok, items = retry("Read queue", 2, function()
		return queueMap(mode):GetRangeAsync(Enum.SortDirection.Ascending, 200)
	end)
	memoryOk(ok)
	if not ok then
		return nil
	end
	local tickets = {}
	for _, item in items do
		if type(item.value) == "table" and type(item.value.members) == "table" then
			table.insert(tickets, item.value)
		end
	end
	return tickets
end

-- ---------------------------------------------------------------- teleport
local function teleport(players: { Player }, options: TeleportOptions?): boolean
	if #players == 0 then
		return true
	end
	if Match.isMidMatch() and role == "Match" then
		return false
	end
	local ok = retry("Teleport", 3, function()
		TeleportService:TeleportAsync(game.PlaceId, players, options)
	end)
	return ok
end

local function reserve(): string?
	local ok, code = retry("Reserve server", 3, function()
		return TeleportService:ReserveServer(game.PlaceId)
	end)
	return if ok then code else nil
end

local function optionsFor(code: string?, data: any): TeleportOptions
	local options = Instance.new("TeleportOptions")
	if code then
		options.ReservedServerAccessCode = code
	end
	options:SetTeleportData(data)
	return options
end

-- Start a match on this server (Studio, or when reserved servers are unavailable).
local function startLocalMatch(mode: string, players: { Player }, bots: number, private: boolean)
	local present = {}
	for _, p in players do
		if p.Parent == Players then
			table.insert(present, p)
			teleporting[p.UserId] = nil
		end
	end
	if #present == 0 then
		return
	end
	for _, p in present do
		notify(p, "Starting " .. Matchmaking.modeName(mode) .. " here.")
	end
	Match.startSession({ mode = mode, players = present, bots = bots, private = private, localMatch = true })
end

-- Teleport this server's players for an assignment.
local function dispatch(assignment: any, players: { Player })
	for _, p in players do
		teleporting[p.UserId] = true
	end
	if IS_STUDIO or assignment.localMatch or not assignment.accessCode then
		startLocalMatch(assignment.mode, players, assignment.bots or 0, assignment.private == true)
		return
	end
	local data = {
		kind = "match",
		mode = assignment.mode,
		players = assignment.players,
		bots = assignment.bots or 0,
		private = assignment.private == true,
		matchId = assignment.matchId,
	}
	local ok = teleport(players, optionsFor(assignment.accessCode, data))
	if not ok then
		for _, p in players do
			notify(p, "Could not reach the match server. Starting the match here instead.")
		end
		startLocalMatch(assignment.mode, players, assignment.bots or 0, assignment.private == true)
	end
end

local function membersHere(ids: { number }): { Player }
	local out = {}
	for _, id in ids do
		local p = playerById(id)
		if p then
			table.insert(out, p)
		end
	end
	return out
end

-- Create a match from grouped tickets: reserve a server and publish assignments.
local function launch(mode: string, tickets: { any }, bots: number)
	local ids = {}
	for _, t in tickets do
		for _, id in t.members do
			table.insert(ids, id)
		end
	end
	local assignment: any = {
		matchId = HttpService:GenerateGUID(false),
		mode = mode,
		players = ids,
		bots = bots,
		createdAt = os.time(),
	}
	if not IS_STUDIO then
		assignment.accessCode = reserve()
		if not assignment.accessCode then
			assignment.localMatch = true
		end
	end
	if useLocal or IS_STUDIO then
		for _, t in tickets do
			for _, lt in localQueues[mode] do
				if lt.id == t.id then
					removeTicket(lt)
					break
				end
			end
		end
		dispatch(assignment, membersHere(ids))
		broadcast()
		return
	end
	for _, t in tickets do
		retry("Remove matched ticket", 3, function()
			queueMap(mode):RemoveAsync(t.id)
		end)
	end
	for _, id in ids do
		retry("Write assignment", 3, function()
			map("Assignments"):SetAsync(tostring(id), assignment, 120)
		end)
	end
end

-- ---------------------------------------------------------------- matchmaker loop (one server at a time holds the lock)
local function acquireLock(): boolean
	local ok, result = retry("Matchmaker lock", 2, function()
		return map("Lock"):UpdateAsync("matchmaker", function(old)
			local nowT = os.time()
			if type(old) == "table" and old.owner ~= JOB and old.expires > nowT then
				return nil
			end
			return { owner = JOB, expires = nowT + 12 }
		end, 30)
	end)
	return ok and type(result) == "table" and result.owner == JOB
end

local function runMatchmaker()
	if not acquireLock() then
		return
	end
	local nowT = os.time()
	for _, mode in Matchmaking.Order do
		local tickets = readQueue(mode)
		if tickets then
			local live = {}
			for _, t in tickets do
				if nowT - t.queuedAt >= Matchmaking.QueueTimeout then
					retry("Expire ticket", 2, function()
						queueMap(mode):RemoveAsync(t.id)
					end)
					for _, id in t.members do
						retry("Write timeout", 2, function()
							map("Assignments"):SetAsync(tostring(id), { timeout = true }, 60)
						end)
					end
				else
					table.insert(live, t)
				end
			end
			local matches = Matchmaking.formMatches(mode, live, nowT)
			local matched: { [string]: boolean } = {}
			for _, m in matches do
				for _, t in m.tickets do
					matched[t.id] = true
				end
				launch(mode, m.tickets, m.bots)
			end
			-- Publish how many players each waiting ticket has found.
			for _, t in live do
				if not matched[t.id] then
					local found = Matchmaking.playersFound(mode, live, t.id)
					for _, id in t.members do
						pcall(function()
							map("Status"):SetAsync(tostring(id), { found = found, ticket = t.id }, 30)
						end)
					end
				end
			end
		end
	end
end

-- Each lobby server collects assignments for its own players and teleports them.
local handled: { [string]: boolean } = {}
local function pollAssignments()
	local groups: { [string]: { assignment: any, players: { Player } } } = {}
	for _, player in Players:GetPlayers() do
		local id = player.UserId
		local ticket = queuedTicket[id]
		if not teleporting[id] then
			local ok, assignment = pcall(function()
				return map("Assignments"):GetAsync(tostring(id))
			end)
			if ok and type(assignment) == "table" then
				pcall(function()
					map("Assignments"):RemoveAsync(tostring(id))
				end)
				if assignment.timeout then
					if ticket then
						removeTicket(ticket)
					end
					notify(player, "No match was found in time. Try queueing again.")
				else
					if ticket then
						removeTicket(ticket)
					end
					local key = assignment.matchId
					groups[key] = groups[key] or { assignment = assignment, players = {} }
					table.insert(groups[key].players, player)
				end
			elseif ticket and os.time() - ticket.queuedAt > Matchmaking.QueueTimeout + 30 then
				removeTicket(ticket)
				notify(player, "No match was found in time. Try queueing again.")
			else
				local okS, status = pcall(function()
					return map("Status"):GetAsync(tostring(id))
				end)
				if okS and type(status) == "table" and ticket ~= nil and status.ticket == ticket.id then
					statusCache[id] = status.found
				end
			end
		end
	end
	for key, group in groups do
		if not handled[key] then
			handled[key] = true
			dispatch(group.assignment, group.players)
		end
	end
	broadcast()
end

-- Local matching when MemoryStore is unavailable or in Studio.
local function runLocalMatchmaker()
	local nowT = os.time()
	for _, mode in Matchmaking.Order do
		local list = localQueues[mode]
		for i = #list, 1, -1 do
			local t = list[i]
			if nowT - t.queuedAt >= Matchmaking.QueueTimeout then
				local members = table.clone(t.members)
				removeTicket(t)
				for _, id in members do
					notify(playerById(id), "No match was found in time. Try queueing again.")
				end
			end
		end
		local matches = Matchmaking.formMatches(mode, list :: any, nowT)
		for _, m in matches do
			launch(mode, m.tickets, m.bots)
		end
		for _, t in list do
			local found = Matchmaking.playersFound(mode, list :: any, t.id)
			for _, id in t.members do
				statusCache[id] = found
			end
		end
	end
	broadcast()
end

-- ---------------------------------------------------------------- commands
local function cancelQueue(player: Player, quiet: boolean?)
	local ticket = queuedTicket[player.UserId]
	if not ticket then
		return
	end
	local members = table.clone(ticket.members)
	removeTicket(ticket)
	for _, id in members do
		local p = playerById(id)
		if p and not quiet then
			notify(p, if p == player then "Queue cancelled." else player.DisplayName .. " cancelled the queue.")
		end
	end
end

local function queueParty(player: Player, mode: string)
	local party = partyFor(player)
	if party.leader ~= player.UserId then
		notify(player, "Only the party leader can start the queue.")
		return
	end
	local def = Matchmaking.Modes[mode]
	if #party.members > def.partyMax then
		notify(player, "Your party is too big for " .. def.name .. ".")
		return
	end
	if queuedTicket[player.UserId] then
		cancelQueue(player, true)
	end
	local members = {}
	for _, id in party.members do
		if playerById(id) or not IS_STUDIO then
			table.insert(members, id)
		end
	end
	local ticket: LocalTicket = {
		id = HttpService:GenerateGUID(false),
		mode = mode,
		members = members,
		queuedAt = os.time(),
		partyId = party.id,
	}
	table.insert(localQueues[mode], ticket)
	for _, id in members do
		queuedTicket[id] = ticket
	end
	if not writeTicket(ticket) then
		removeTicket(ticket)
		notify(player, "Matchmaking is unavailable right now. Try again soon.")
		return
	end
	for _, id in members do
		notify(playerById(id), "Queued for " .. def.name .. ".")
	end
	broadcast()
end

local function privateMatch(player: Player)
	local party = partyFor(player)
	if party.leader ~= player.UserId then
		notify(player, "Only the party leader can start a private match.")
		return
	end
	local mode = partyMode[party.id] or "Duel"
	local bots = Matchmaking.privateBots(mode, #party.members)
	if bots == nil then
		notify(player, "Your party doesn't fit " .. Matchmaking.modeName(mode) .. ".")
		return
	end
	cancelQueue(player, true)
	local players = membersHere(party.members)
	local assignment: any = {
		matchId = HttpService:GenerateGUID(false),
		mode = mode,
		players = table.clone(party.members),
		bots = bots,
		private = true,
	}
	if not IS_STUDIO then
		assignment.accessCode = reserve()
	end
	if assignment.accessCode and #players < #party.members and not useLocal then
		for _, id in party.members do
			retry("Write private assignment", 3, function()
				map("Assignments"):SetAsync(tostring(id), assignment, 120)
			end)
		end
		for _, p in players do
			notify(p, "Starting a private match. Party members on other servers will be brought in.")
		end
		return
	end
	if assignment.accessCode then
		local data = {
			kind = "match",
			mode = mode,
			players = assignment.players,
			bots = bots,
			private = true,
			matchId = assignment.matchId,
		}
		if not teleport(players, optionsFor(assignment.accessCode, data)) then
			startLocalMatch(mode, players, bots, true)
		end
	else
		startLocalMatch(mode, players, bots, true)
	end
end

local function onCommand(player: Player, command: any, value: any)
	if role ~= "Lobby" or not PlayerData.get(player) then
		return
	end
	if not GameRules.allow(limiter, player, workspace:GetServerTimeNow()) then
		return
	end
	if teleporting[player.UserId] then
		return
	end
	if command == "SetMode" then
		local party = partyFor(player)
		if party.leader ~= player.UserId then
			notify(player, "Only the party leader picks the mode.")
		elseif Matchmaking.isMode(value) then
			partyMode[party.id] = value
		end
	elseif command == "Queue" then
		local party = partyFor(player)
		local mode = if Matchmaking.isMode(value) then value else (partyMode[party.id] or "Duel")
		queueParty(player, mode)
	elseif command == "Cancel" then
		cancelQueue(player)
	elseif command == "Private" then
		privateMatch(player)
	elseif command == "LeaveParty" then
		cancelQueue(player, true)
		leaveParty(player.UserId)
		newParty(player.UserId)
		notify(player, "You left the party.")
	end
	broadcast()
end

-- ---------------------------------------------------------------- players
local function onPlayer(player: Player)
	if role == "Match" then
		return
	end
	-- Returning from a match: restore the party they left with.
	local ok, joinData = pcall(function()
		return player:GetJoinData()
	end)
	local data = ok and joinData and joinData.TeleportData
	if type(data) == "table" and data.kind == "return" then
		Remotes.MatchResults:FireClient(player, data.results)
		if type(data.partyId) == "string" then
			local party = loadParty(data.partyId)
			if party then
				partyOf[player.UserId] = party.id
				if not table.find(party.members, player.UserId) then
					table.insert(party.members, player.UserId)
				end
				broadcast()
				return
			end
		end
	end
	local friendId, invitedParty = friendIdFor(player)
	local joined = false
	if invitedParty then
		local party = loadParty(invitedParty)
		if party then
			newParty(player.UserId)
			joinParty(player, party)
			joined = true
		end
	end
	if not joined and friendId and friendId > 0 and friendId ~= player.UserId then
		local friendPartyId = storedPartyOf(friendId)
		local party = friendPartyId and loadParty(friendPartyId)
		if party then
			newParty(player.UserId)
			joinParty(player, party)
			joined = true
		else
			local friend = playerById(friendId)
			if friend then
				newParty(player.UserId)
				joinParty(player, partyFor(friend))
				joined = true
			end
		end
	end
	if not joined then
		newParty(player.UserId)
	end
	broadcast()
end

local function onLeaving(player: Player)
	local id = player.UserId
	cancelQueue(player, true)
	if role == "Lobby" and not teleporting[id] then
		leaveParty(id)
		setPlayerParty(id, nil)
	end
	teleporting[id] = nil
	broadcast()
end

-- ---------------------------------------------------------------- match server flow
local function runMatchServer()
	Match.setRole("Match")
	local arrived: { [number]: Player } = {}
	local function track(player: Player)
		arrived[player.UserId] = player
	end
	Players.PlayerAdded:Connect(track)
	for _, p in Players:GetPlayers() do
		track(p)
	end
	detectRole()
	if not matchInfo then
		-- Unknown reserved server: treat whoever is here as a private Battle Royale.
		local ids = {}
		for id in arrived do
			table.insert(ids, id)
		end
		matchInfo = { mode = "BattleRoyale", players = ids, bots = 0, private = true }
	end
	local expected = matchInfo.players or {}
	local deadline = os.clock() + Matchmaking.ArrivalTimeout
	while os.clock() < deadline do
		local count = 0
		for _, id in expected do
			if arrived[id] and arrived[id].Parent == Players then
				count += 1
			end
		end
		if count >= #expected and #expected > 0 then
			break
		end
		task.wait(0.5)
	end
	local players = {}
	for _, id in expected do
		local p = arrived[id]
		if p and p.Parent == Players and PlayerData.get(p) then
			table.insert(players, p)
		end
	end
	for _, p in Players:GetPlayers() do
		if not table.find(players, p) and PlayerData.get(p) then
			table.insert(players, p)
		end
	end
	local bots = tonumber(matchInfo.bots) or 0
	local missing = math.max(0, #expected - #players)
	bots = math.min(require(Shared.GameConfig).MaxFighters - #players, bots + missing)
	if #players + bots < 2 then
		bots = math.max(bots, 2 - #players)
	end
	Match.startSession({ mode = matchInfo.mode, players = players, bots = bots, private = matchInfo.private == true })
end

local function returnPlayers(players: { Player }, results: any)
	if Match.isMidMatch() then
		return
	end
	local send = {}
	for _, p in players do
		if p.Parent == Players then
			table.insert(send, p)
		end
	end
	if #send == 0 then
		return
	end
	if IS_STUDIO then
		for _, p in send do
			Remotes.MatchResults:FireClient(p, results)
		end
		Match.endSession()
		return
	end
	-- TeleportAsync sends one TeleportData to everyone; include every player's result.
	local ok = teleport(send, optionsFor(nil, { kind = "return", results = results }))
	if not ok then
		for _, p in send do
			notify(p, "Could not return to the lobby. Rejoin from the game page to keep playing.")
			Remotes.MatchResults:FireClient(p, results)
		end
	end
end

-- ---------------------------------------------------------------- start
function Matchmaker.start()
	local reserved = game.PrivateServerId ~= "" and game.PrivateServerOwnerId == 0
	if reserved then
		role = "Match"
	end
	workspace:SetAttribute("ServerRole", role)
	Match.setRole(role)
	Match.setQueuedCheck(function(player)
		return queuedTicket[player.UserId] ~= nil or teleporting[player.UserId] == true
	end)

	Remotes.Matchmaking.OnServerEvent:Connect(onCommand)

	pcall(function()
		TeleportService.TeleportInitFailed:Connect(function(player, _result, message)
			teleporting[player.UserId] = nil
			notify(player, "Teleport failed: " .. tostring(message))
		end)
	end)

	Match.onSessionEnded(function(finished)
		local results = finished.results
		if role == "Match" then
			returnPlayers(Players:GetPlayers(), results)
		else
			for _, p in finished.players do
				Remotes.MatchResults:FireClient(p, results)
			end
			Match.endSession()
			broadcast()
		end
	end)

	if role == "Match" then
		task.spawn(runMatchServer)
		return
	end

	Players.PlayerAdded:Connect(function(player)
		task.spawn(function()
			local deadline = os.clock() + 30
			while not PlayerData.get(player) and player.Parent == Players and os.clock() < deadline do
				task.wait(0.2)
			end
			if player.Parent == Players and PlayerData.get(player) then
				onPlayer(player)
			end
		end)
	end)
	Players.PlayerRemoving:Connect(onLeaving)
	for _, player in Players:GetPlayers() do
		task.spawn(function()
			local deadline = os.clock() + 30
			while not PlayerData.get(player) and player.Parent == Players and os.clock() < deadline do
				task.wait(0.2)
			end
			if player.Parent == Players and PlayerData.get(player) then
				onPlayer(player)
			end
		end)
	end

	task.spawn(function()
		while true do
			task.wait(3)
			if useLocal then
				runLocalMatchmaker()
			else
				runMatchmaker()
				pollAssignments()
			end
		end
	end)
end

return Matchmaker
