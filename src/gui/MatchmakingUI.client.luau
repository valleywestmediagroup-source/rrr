-- Matchmaking UI: friend invites, party, queue and results. Runs from PlayerScripts.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local SocialService = game:GetService("SocialService")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Theme = require(Shared:WaitForChild("UIThemeManifest"))
local Matchmaking = require(Shared:WaitForChild("Matchmaking"))
local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local UI = require(script.Parent:WaitForChild("UI"))

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")

local screen = Instance.new("ScreenGui")
screen.Name = "MatchmakingScreen"
screen.ResetOnSpawn = false
screen.DisplayOrder = 6
screen.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
screen.Parent = playerGui

local state: any = { role = "Lobby" }

local panel = UI.frame(screen, {
	Name = "Matchmaking",
	AnchorPoint = Vector2.new(0, 0.5),
	Position = UDim2.new(0, 10, 0.5, 0),
	Size = UDim2.fromOffset(230, 372),
	BackgroundColor3 = Theme.Background,
	BackgroundTransparency = 0.08,
})
UI.round(panel)

UI.label(panel, "Play with friends", {
	Position = UDim2.fromOffset(10, 8),
	Size = UDim2.new(1, -20, 0, 26),
	Font = Theme.FontBold,
	TextSize = 18,
	TextColor3 = Theme.Accent,
	TextXAlignment = Enum.TextXAlignment.Center,
})

local function send(command: string, value: any?)
	Remotes.Matchmaking:FireServer(command, value)
end

local inviteMessage: TextLabel
UI.button(panel, "Invite Friends", {
	Name = "InviteFriends",
	Position = UDim2.fromOffset(10, 40),
	Size = UDim2.new(1, -20, 0, 34),
	BackgroundColor3 = Theme.PanelLight,
}, function()
	local ok, can = pcall(function()
		return SocialService:CanSendGameInviteAsync(player)
	end)
	if not ok or not can then
		inviteMessage.Text = "Invites aren't available here."
		return
	end
	local options: any = nil
	pcall(function()
		options = Instance.new("ExperienceInviteOptions")
		options.LaunchData = "party"
	end)
	local prompted = pcall(function()
		SocialService:PromptGameInvite(player, options)
	end)
	if not prompted then
		pcall(function()
			SocialService:PromptGameInvite(player)
		end)
	end
end)
inviteMessage = UI.label(panel, "", {
	Position = UDim2.fromOffset(10, 74),
	Size = UDim2.new(1, -20, 0, 16),
	TextSize = 11,
	TextColor3 = Theme.Muted,
	TextXAlignment = Enum.TextXAlignment.Center,
})

local partyLabel = UI.label(panel, "Party: just you", {
	Name = "PartyList",
	Position = UDim2.fromOffset(10, 92),
	Size = UDim2.new(1, -20, 0, 58),
	TextSize = 13,
	TextYAlignment = Enum.TextYAlignment.Top,
})

local modeButtons: { [string]: TextButton } = {}
for i, mode in Matchmaking.Order do
	modeButtons[mode] = UI.button(panel, Matchmaking.modeName(mode), {
		Name = "Mode" .. mode,
		Position = UDim2.new((i - 1) * 0.5, 10 - (i - 1) * 4, 0, 152),
		Size = UDim2.new(0.5, -12, 0, 32),
		BackgroundColor3 = Theme.PanelLight,
		TextSize = 14,
	}, function()
		send("SetMode", mode)
	end)
end

local queueButton = UI.button(panel, "Queue", {
	Name = "QueueButton",
	Position = UDim2.fromOffset(10, 190),
	Size = UDim2.new(1, -20, 0, 36),
	BackgroundColor3 = Theme.Success,
}, function()
	if state.queue then
		send("Cancel")
	else
		send("Queue", state.party and state.party.mode)
	end
end)

local privateButton = UI.button(panel, "Private match", {
	Name = "PrivateMatch",
	Position = UDim2.fromOffset(10, 232),
	Size = UDim2.new(0.5, -14, 0, 32),
	BackgroundColor3 = Theme.PanelLight,
	TextSize = 14,
}, function()
	send("Private")
end)

UI.button(panel, "Leave party", {
	Name = "LeaveParty",
	Position = UDim2.new(0.5, 4, 0, 232),
	Size = UDim2.new(0.5, -14, 0, 32),
	BackgroundColor3 = Theme.PanelLight,
	TextSize = 14,
}, function()
	send("LeaveParty")
end)

local status = UI.label(panel, "Not in a queue.", {
	Name = "QueueStatus",
	Position = UDim2.fromOffset(10, 270),
	Size = UDim2.new(1, -20, 0, 92),
	TextSize = 13,
	TextYAlignment = Enum.TextYAlignment.Top,
})

local results = UI.frame(screen, {
	Name = "MatchResults",
	AnchorPoint = Vector2.new(0.5, 0.5),
	Position = UDim2.fromScale(0.5, 0.5),
	Size = UDim2.fromOffset(380, 300),
	BackgroundColor3 = Theme.Background,
	Visible = false,
	ZIndex = 15,
})
UI.round(results)
local resultsTitle = UI.label(results, "Match results", {
	Position = UDim2.fromOffset(12, 10),
	Size = UDim2.new(1, -24, 0, 34),
	Font = Theme.FontBold,
	TextSize = 24,
	TextColor3 = Theme.Accent,
	TextXAlignment = Enum.TextXAlignment.Center,
})
local resultsBody = UI.label(results, "", {
	Position = UDim2.fromOffset(16, 52),
	Size = UDim2.new(1, -32, 1, -110),
	TextSize = 15,
	TextYAlignment = Enum.TextYAlignment.Top,
})
UI.button(results, "Close", {
	AnchorPoint = Vector2.new(0.5, 1),
	Position = UDim2.new(0.5, 0, 1, -12),
	Size = UDim2.fromOffset(140, 38),
}, function()
	results.Visible = false
end)

local function showResults(data: any)
	if type(data) ~= "table" then
		return
	end
	resultsTitle.Text = Matchmaking.modeName(data.mode) .. " results"
	local lines = { if data.winner then data.winner .. " wins!" else "It's a draw!", "" }
	local mine = nil
	for _, entry in data.players or {} do
		table.insert(lines, (if entry.won then "Winner: " else "") .. tostring(entry.name))
		if entry.userId == player.UserId then
			mine = entry
		end
	end
	if mine then
		table.insert(lines, "")
		table.insert(lines, string.format("Your progress: %d points, %d wins", mine.points or 0, mine.wins or 0))
		table.insert(lines, string.format("Unlocked poses: %d of 6", mine.unlocked or 0))
	end
	resultsBody.Text = table.concat(lines, "\n")
	results.Visible = true
end

local function refresh()
	local role = workspace:GetAttribute("ServerRole") or state.role or "Lobby"
	local inMatch = player:GetAttribute("InMatch") == true
	panel.Visible = role == "Lobby" and not inMatch
	local party = state.party
	if party then
		local names = {}
		for _, m in party.members do
			table.insert(names, m.name .. (if m.leader then " (leader)" else ""))
		end
		partyLabel.Text = "Party: " .. table.concat(names, ", ")
		for mode, button in modeButtons do
			button.BackgroundColor3 = if party.mode == mode then Theme.Accent else Theme.PanelLight
			button.AutoButtonColor = party.isLeader
		end
		queueButton.Visible = party.isLeader or state.queue ~= nil
		privateButton.Visible = party.isLeader
	end
	local q = state.queue
	if q then
		queueButton.Text = "Cancel queue"
		local waited = math.max(0, math.floor(workspace:GetServerTimeNow() - q.since))
		status.Text = string.format(
			"%s\nWait time: %d:%02d\nPlayers found: %d / %d%s",
			q.modeName,
			math.floor(waited / 60),
			waited % 60,
			q.found,
			q.size,
			if state.localOnly then "\nMatching players on this server." else ""
		)
	else
		queueButton.Text = "Queue"
		status.Text = if party and not party.isLeader
			then "Waiting for the party leader to pick a mode and queue."
			else "Not in a queue. Practice solo with Ready / Fight!."
	end
end

Remotes.MatchmakingState.OnClientEvent:Connect(function(payload)
	if type(payload) == "table" then
		state = payload
		refresh()
	end
end)

Remotes.MatchResults.OnClientEvent:Connect(showResults)

-- Results carried back from a match server.
pcall(function()
	local joinData = player:GetJoinData()
	local data = joinData and joinData.TeleportData
	if type(data) == "table" and data.kind == "return" then
		showResults(data.results)
	end
end)

RunService.Heartbeat:Connect(function()
	if screen.Parent then
		refresh()
	end
end)

task.spawn(function()
	while screen.Parent do
		send("Refresh")
		task.wait(5)
	end
end)
