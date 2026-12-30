
import json
p='default.project.json'
d=json.load(open(p))
r=d['tree']['ReplicatedStorage']['Remotes']
for n in ['Matchmaking','MatchmakingState','MatchResults']:
    r[n]={'$className':'RemoteEvent'}
json.dump(d,open(p,'w'),indent=2)
open(p,'a').write('\n')

p='src/server/Main.server.luau'
s=open(p).read()
s=s.replace('local Match = require(script.Parent.Match)','local Match = require(script.Parent.Match)\nlocal Matchmaker = require(script.Parent.Matchmaker)',1)
s=s.replace('Match.start()\n','Match.start()\nMatchmaker.start()\n',1)
open(p,'w').write(s)

p='src/server/Matchmaker.luau'
s=open(p).read()
old='''	local friendId = friendIdFor(player)
	local joined = false
	if friendId and friendId > 0 and friendId ~= player.UserId then'''
new='''	local friendId, invitedParty = friendIdFor(player)
	local joined = false
	if invitedParty then
		local party = loadParty(invitedParty)
		if party then
			newParty(player.UserId)
			joinParty(player, party)
			joined = true
		end
	end
	if not joined and friendId and friendId > 0 and friendId ~= player.UserId then'''
assert old in s
s=s.replace(old,new,1)
old='''		if type(data) == "table" and type(data.partyId) == "string" then
			return -1, data.partyId
		end'''
new='''		if type(data) == "table" and type(data.partyId) == "string" and data.kind ~= "return" then
			return nil, data.partyId
		end'''
assert old in s
s=s.replace(old,new,1)
s=s.replace('local function friendIdFor(player: Player): number?','local function friendIdFor(player: Player): (number?, string?)',1)

# return keeps party
old='''	local ok = teleport(send, optionsFor(nil, { kind = "return", results = results }))'''
new='''	local ok = teleport(send, optionsFor(nil, { kind = "return", results = results }))'''
assert old in s

# private match: assign members on other servers
old='''	if assignment.accessCode then
		local data = {'''
new='''	if assignment.accessCode and #players < #party.members and not useLocal then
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
		local data = {'''
assert old in s
s=s.replace(old,new,1)
open(p,'w').write(s)
print('ok')
