-- Pure matchmaking rules: modes, party checks and grouping queued parties into matches.
-- Parties are never split. Covered by headless tests.
local Matchmaking = {}

Matchmaking.Modes = {
	Duel = {
		id = "Duel",
		name = "1v1 Duel",
		size = 2,
		minPlayers = 2,
		partyMax = 2,
		botFill = false,
	},
	BattleRoyale = {
		id = "BattleRoyale",
		name = "Battle Royale",
		size = 6,
		minPlayers = 3,
		partyMax = 6,
		botFill = true,
	},
}

Matchmaking.Order = { "Duel", "BattleRoyale" }

-- Seconds a Battle Royale group waits for more players before starting with at least 3.
Matchmaking.MinWait = 20
-- Seconds before a Battle Royale group fills its empty slots with AI bots.
Matchmaking.BotFillWait = 45
-- Seconds before a queue entry expires and the players are told.
Matchmaking.QueueTimeout = 180
-- Seconds a reserved match server waits for its players to arrive.
Matchmaking.ArrivalTimeout = 30
-- Seconds the results screen stays up before players return to a lobby.
Matchmaking.ResultsTime = 12

function Matchmaking.isMode(mode: any): boolean
	return type(mode) == "string" and Matchmaking.Modes[mode] ~= nil
end

function Matchmaking.modeName(mode: any): string
	local def = if type(mode) == "string" then Matchmaking.Modes[mode] else nil
	return if def then def.name else "Practice"
end

export type Ticket = {
	id: string,
	members: { number },
	queuedAt: number,
}

local function oldest(group: { Ticket }): number
	local t = math.huge
	for _, ticket in group do
		t = math.min(t, ticket.queuedAt)
	end
	return t
end

-- Group tickets (parties) for one mode.
-- Returns a list of matches { tickets, players, bots } and the tickets still waiting.
function Matchmaking.formMatches(mode: string, tickets: { Ticket }, now: number): ({ any }, { Ticket })
	local def = Matchmaking.Modes[mode]
	local matches = {}
	local waiting: { Ticket } = {}
	if not def then
		return matches, table.clone(tickets)
	end
	local sorted = table.clone(tickets)
	table.sort(sorted, function(a, b)
		if a.queuedAt ~= b.queuedAt then
			return a.queuedAt < b.queuedAt
		end
		return a.id < b.id
	end)

	-- First fit in arrival order: each party joins the earliest group it fits into.
	local groups: { { tickets: { Ticket }, players: number } } = {}
	for _, ticket in sorted do
		local size = #ticket.members
		if size > 0 and size <= def.size then
			local placed = false
			for _, group in groups do
				if group.players + size <= def.size then
					table.insert(group.tickets, ticket)
					group.players += size
					placed = true
					break
				end
			end
			if not placed then
				table.insert(groups, { tickets = { ticket }, players = size })
			end
		end
	end

	for _, group in groups do
		local waited = now - oldest(group.tickets)
		local bots = 0
		local start = false
		if group.players >= def.size then
			start = true
		elseif def.botFill and waited >= Matchmaking.BotFillWait and group.players >= 1 then
			start = true
			bots = def.size - group.players
		else
			start = waited >= Matchmaking.MinWait and group.players >= def.minPlayers
		end
		if start then
			table.insert(matches, { tickets = group.tickets, players = group.players, bots = bots })
		else
			for _, ticket in group.tickets do
				table.insert(waiting, ticket)
			end
		end
	end
	return matches, waiting
end

-- Tickets that waited longer than the queue timeout.
function Matchmaking.expired(tickets: { Ticket }, now: number): { Ticket }
	local out = {}
	for _, ticket in tickets do
		if now - ticket.queuedAt >= Matchmaking.QueueTimeout then
			table.insert(out, ticket)
		end
	end
	return out
end

-- Players found so far for a ticket: everyone in the group it would be placed in.
function Matchmaking.playersFound(mode: string, tickets: { Ticket }, ticketId: string): number
	local def = Matchmaking.Modes[mode]
	if not def then
		return 0
	end
	local sorted = table.clone(tickets)
	table.sort(sorted, function(a, b)
		if a.queuedAt ~= b.queuedAt then
			return a.queuedAt < b.queuedAt
		end
		return a.id < b.id
	end)
	local groups: { { ids: { string }, players: number } } = {}
	for _, ticket in sorted do
		local size = #ticket.members
		if size > 0 and size <= def.size then
			local placed = false
			for _, group in groups do
				if group.players + size <= def.size then
					table.insert(group.ids, ticket.id)
					group.players += size
					placed = true
					break
				end
			end
			if not placed then
				table.insert(groups, { ids = { ticket.id }, players = size })
			end
		end
	end
	for _, group in groups do
		if table.find(group.ids, ticketId) then
			return group.players
		end
	end
	return 0
end

-- Private party match: the party plays among themselves, with bots filling a Battle Royale up to 3.
function Matchmaking.privateBots(mode: string, partySize: number): number?
	local def = Matchmaking.Modes[mode]
	if not def or partySize < 1 or partySize > def.size then
		return nil
	end
	if mode == "Duel" then
		return if partySize == 1 then 1 else 0
	end
	return math.max(0, math.min(def.size, math.max(def.minPlayers, partySize)) - partySize)
end

return Matchmaking
