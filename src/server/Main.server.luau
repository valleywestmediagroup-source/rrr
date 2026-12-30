local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local GameConfig = require(Shared.GameConfig)
local CharacterConfig = require(Shared.CharacterConfig)
local PoseConfig = require(Shared.PoseConfig)
local Combat = require(Shared.Combat)
local GameRules = require(Shared.GameRules)
local Remotes = ReplicatedStorage:WaitForChild("Remotes")

local Ring = require(script.Parent.Ring)
local PlayerData = require(script.Parent.PlayerData)
local Match = require(script.Parent.Match)
local Matchmaker = require(script.Parent.Matchmaker)

Players.CharacterAutoLoads = false
Ring.build()

local loading: { [Player]: boolean } = {}
local releasing: { [number]: boolean } = {}

local limiters = {
	get = GameRules.newLimiter(10, 2),
	request = GameRules.newLimiter(6, 2),
	pose = GameRules.newLimiter(8, 1),
	move = GameRules.newLimiter(30, 1),
	stop = GameRules.newLimiter(10, 1),
	action = GameRules.newLimiter(8, 1),
	rebuild = GameRules.newLimiter(2, 2),
	lobby = GameRules.newLimiter(12, 2),
}

local function allowed(player: Player, kind: string): boolean
	return GameRules.allow(limiters[kind], player, workspace:GetServerTimeNow())
end

local function sync(player: Player)
	local profile = PlayerData.get(player)
	if profile and player.Parent == Players then
		Remotes.StateSync:FireClient(player, PlayerData.snapshot(profile))
	end
end
Match.onSync(sync)

local function onPlayerAdded(player: Player)
	if loading[player] or PlayerData.get(player) then
		return
	end
	loading[player] = true
	while releasing[player.UserId] do
		task.wait(0.1)
	end
	local loaded, profile = pcall(PlayerData.load, player)
	loading[player] = nil
	if not loaded then
		warn("[Rubber Ring Rumble] Could not load player:", profile)
		Remotes.Notify:FireClient(player, "Your wrestler couldn't be loaded. Please rejoin.")
		return
	end
	if player.Parent ~= Players then
		PlayerData.release(player)
		return
	end
	PlayerData.updateLeaderstats(player)
	Match.addPlayer(player)
	sync(player)
	if not profile.canSave then
		Match.notify(player, "Saving is unavailable. Progress will only last for this session.")
	end
end

local function response(player: Player, ok: boolean, message: string?)
	local profile = PlayerData.get(player)
	return {
		ok = ok,
		message = message,
		state = if profile then PlayerData.snapshot(profile) else nil,
	}
end

Remotes.Request.OnServerInvoke = function(player: Player, command: any, a: any, b: any)
	local profile = PlayerData.get(player)
	if command == "Get" then
		if not allowed(player, "get") then
			return { ok = false, message = "Please wait a moment and try again." }
		end
		return response(player, profile ~= nil)
	end
	if not profile then
		return { ok = false, message = "Your wrestler is still loading." }
	end
	if not allowed(player, "request") then
		return response(player, false, "Please wait a moment and try again.")
	end

	if command == "SaveCharacter" then
		if type(a) ~= "table" then
			return response(player, false, "Invalid character.")
		end
		if not allowed(player, "rebuild") then
			return response(player, false, "Please wait a moment before changing your wrestler again.")
		end
		profile.character = CharacterConfig.sanitize(a)
		profile.created = true
		Match.setReady(player)
		local message = Match.rebuild(player)
		return response(player, true, message)
	elseif command == "SavePose" then
		if not PlayerData.isUnlocked(profile, a) or type(b) ~= "table" then
			return response(player, false, "That pose slot is locked or invalid.")
		end
		profile.poses[tostring(a)] = PoseConfig.sanitizeJoints(b)
		profile.poses[tostring(a)].speed = Combat.sanitizeSpeed(b.speed)
		Match.previewPose(player, profile.poses[tostring(a)])
		return response(player, true, "Pose saved to button " .. a .. ".")
	elseif command == "TestPose" then
		if type(b) ~= "table" then
			return response(player, false, "Invalid pose.")
		end
		local pose = PoseConfig.sanitizeJoints(b)
		Match.previewPose(player, pose)
		return response(player, true, "Testing this pose.")
	elseif command == "ResetPose" then
		if not PlayerData.isUnlocked(profile, a) then
			return response(player, false, "That pose slot is locked or invalid.")
		end
		profile.poses[tostring(a)] = PoseConfig.sanitizeJoints(PoseConfig.Poses[a].joints)
		profile.poses[tostring(a)].speed = Combat.SpeedDefault
		return response(player, true, "Original pose restored.")
	end
	return response(player, false, "Unknown request.")
end

Remotes.Lobby.OnServerEvent:Connect(function(player, command, value)
	if not allowed(player, "lobby") then
		return
	end
	if command == "Editing" then
		Match.setEditing(player, value)
	elseif command == "Ready" then
		Match.setReady(player)
	elseif command == "Settings" then
		local ok, message = Match.setSettings(player, value)
		Match.notify(player, message)
		if not ok then
			return
		end
	end
end)

Remotes.TriggerPose.OnServerEvent:Connect(function(player, slot)
	if allowed(player, "pose") then
		Match.trigger(player, slot)
	end
end)

Remotes.Move.OnServerEvent:Connect(function(player, value)
	-- Allow a stop message promptly; ignore excessive movement updates.
	if typeof(value) == "Vector3" and value == Vector3.zero then
		if allowed(player, "stop") then
			Match.move(player, value)
		end
	elseif allowed(player, "move") then
		Match.move(player, value)
	end
end)

Remotes.Action.OnServerEvent:Connect(function(player, action)
	if allowed(player, "action") then
		Match.action(player, action)
	end
end)

Players.PlayerAdded:Connect(onPlayerAdded)
Players.PlayerRemoving:Connect(function(player)
	Match.removePlayer(player)
	releasing[player.UserId] = true
	local ok, err = pcall(PlayerData.release, player)
	releasing[player.UserId] = nil
	if not ok then
		warn("[Rubber Ring Rumble] Could not release player data:", err)
	end
	for _, limiter in limiters do
		limiter.state[player] = nil
	end
end)
for _, player in Players:GetPlayers() do
	task.spawn(onPlayerAdded, player)
end

task.spawn(function()
	while true do
		task.wait(GameConfig.AutosaveInterval)
		for _, player in Players:GetPlayers() do
			if PlayerData.get(player) then
				task.spawn(PlayerData.save, player)
			end
		end
	end
end)

game:BindToClose(function()
	local pending = 0
	for _, player in Players:GetPlayers() do
		if PlayerData.get(player) then
			pending += 1
			task.spawn(function()
				PlayerData.save(player)
				pending -= 1
			end)
		end
	end
	local deadline = workspace:GetServerTimeNow() + 25
	while pending > 0 and workspace:GetServerTimeNow() < deadline do
		task.wait(0.1)
	end
end)

Match.start()
Matchmaker.start()
