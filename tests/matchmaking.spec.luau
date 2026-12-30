local function shared(name)
	return world:RequireModule(world:Find("ReplicatedStorage.Shared." .. name))
end

local function ticket(id, count, queuedAt)
	local members = {}
	for i = 1, count do
		table.insert(members, tonumber(id:sub(2)) * 10 + i)
	end
	return { id = id, members = members, queuedAt = queuedAt }
end

local function ids(match)
	local out = {}
	for _, t in match.tickets do
		table.insert(out, t.id)
	end
	table.sort(out)
	return table.concat(out, ",")
end

describe("matchmaking rules", function()
	beforeEach(function()
		world:LoadPrototype(PROTOTYPE_DIR)
	end)

	it("pairs two solo players into a duel and waits for a second player", function()
		local M = shared("Matchmaking")
		local matches, waiting = M.formMatches("Duel", { ticket("t1", 1, 0) }, 5)
		expect(#matches).toBe(0)
		expect(#waiting).toBe(1)
		matches, waiting = M.formMatches("Duel", { ticket("t1", 1, 0), ticket("t2", 1, 1) }, 5)
		expect(#matches).toBe(1)
		expect(matches[1].players).toBe(2)
		expect(matches[1].bots).toBe(0)
		expect(#waiting).toBe(0)
	end)

	it("never splits a party and respects the mode size", function()
		local M = shared("Matchmaking")
		-- Two parties of two cannot share a duel.
		local matches = M.formMatches("Duel", { ticket("t1", 2, 0), ticket("t2", 2, 1) }, 1)
		expect(#matches).toBe(2)
		for _, m in matches do
			expect(#m.tickets).toBe(1)
			expect(m.players).toBe(2)
		end
		-- A party of three cannot enter a duel.
		matches = M.formMatches("Duel", { ticket("t3", 3, 0), ticket("t4", 1, 0) }, 1)
		expect(#matches).toBe(0)
	end)

	it("caps Battle Royale at 6 players and keeps parties whole", function()
		local M = shared("Matchmaking")
		local tickets = {
			ticket("t1", 4, 0),
			ticket("t2", 3, 1),
			ticket("t3", 2, 2),
			ticket("t4", 1, 3),
		}
		local matches, waiting = M.formMatches("BattleRoyale", tickets, 4)
		expect(#matches).toBe(1)
		expect(matches[1].players).toBe(6)
		expect(ids(matches[1])).toBe("t1,t3")
		expect(#waiting).toBe(2)
		for _, m in matches do
			expect(m.players <= 6).toBe(true)
			local total = 0
			for _, t in m.tickets do
				total += #t.members
			end
			expect(total).toBe(m.players)
		end
	end)

	it("starts Battle Royale with at least 3 players only after the minimum wait", function()
		local M = shared("Matchmaking")
		local tickets = { ticket("t1", 2, 0), ticket("t2", 1, 2) }
		local matches = M.formMatches("BattleRoyale", tickets, M.MinWait - 1)
		expect(#matches).toBe(0)
		matches = M.formMatches("BattleRoyale", tickets, M.MinWait + 1)
		expect(#matches).toBe(1)
		expect(matches[1].players).toBe(3)
		expect(matches[1].bots).toBe(0)
		-- Two players are not enough even after the minimum wait.
		matches = M.formMatches("BattleRoyale", { ticket("t1", 1, 0), ticket("t2", 1, 0) }, M.MinWait + 1)
		expect(#matches).toBe(0)
	end)

	it("fills empty Battle Royale slots with bots after the longer wait", function()
		local M = shared("Matchmaking")
		expect(M.BotFillWait > M.MinWait).toBe(true)
		local tickets = { ticket("t1", 1, 0), ticket("t2", 1, 1) }
		local matches = M.formMatches("BattleRoyale", tickets, M.BotFillWait - 1)
		expect(#matches).toBe(0)
		matches = M.formMatches("BattleRoyale", tickets, M.BotFillWait + 1)
		expect(#matches).toBe(1)
		expect(matches[1].players).toBe(2)
		expect(matches[1].bots).toBe(4)
		-- A duel never fills with bots.
		matches = M.formMatches("Duel", { ticket("t3", 1, 0) }, M.BotFillWait + 100)
		expect(#matches).toBe(0)
	end)

	it("expires queue entries after the queue timeout", function()
		local M = shared("Matchmaking")
		local expired = M.expired({ ticket("t1", 1, 0), ticket("t2", 1, 100) }, M.QueueTimeout + 1)
		expect(#expired).toBe(1)
		expect(expired[1].id).toBe("t1")
	end)

	it("reports players found for the group a ticket belongs to", function()
		local M = shared("Matchmaking")
		local tickets = { ticket("t1", 2, 0), ticket("t2", 1, 1), ticket("t3", 4, 2) }
		expect(M.playersFound("BattleRoyale", tickets, "t2")).toBe(3)
		expect(M.playersFound("BattleRoyale", tickets, "t3")).toBe(4)
	end)

	it("fills private Battle Royale matches with bots up to three wrestlers", function()
		local M = shared("Matchmaking")
		expect(M.privateBots("BattleRoyale", 1)).toBe(2)
		expect(M.privateBots("BattleRoyale", 2)).toBe(1)
		expect(M.privateBots("BattleRoyale", 4)).toBe(0)
		expect(M.privateBots("BattleRoyale", 7)).toBe(nil)
		expect(M.privateBots("Duel", 1)).toBe(1)
		expect(M.privateBots("Duel", 2)).toBe(0)
		expect(M.privateBots("Duel", 3)).toBe(nil)
	end)
end)
