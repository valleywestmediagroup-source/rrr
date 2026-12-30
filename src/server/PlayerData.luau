local DataStoreService = game:GetService("DataStoreService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local CharacterConfig = require(ReplicatedStorage.Shared.CharacterConfig)
local PoseConfig = require(ReplicatedStorage.Shared.PoseConfig)
local Combat = require(ReplicatedStorage.Shared.Combat)

local PlayerData = {}
local profiles: { [Player]: any } = {}
local store: DataStore? = nil

-- Studio playtests use a separate store so testing doesn't overwrite live progress.
do
	local ok, result = pcall(function()
		return DataStoreService:GetDataStore(
			if RunService:IsStudio() then "RagdollWrestling_Studio_v1" else "RagdollWrestling_v1"
		)
	end)
	if ok then
		store = result
	else
		warn("[Rubber Ring Rumble] DataStore unavailable:", result)
	end
end

local function count(v: any): number
	if CharacterConfig.isNumber(v) then
		return math.max(0, math.floor(v))
	end
	return 0
end

local GameRules = require(ReplicatedStorage.Shared.GameRules)
PlayerData.refreshUnlocks = GameRules.unlock

function PlayerData.load(player: Player): any
	local saved: any = nil
	local canSave = false
	if store then
		local finished = false
		local abandoned = false
		task.spawn(function()
			for attempt = 1, 3 do
				if abandoned then
					break
				end
				local ok, result = pcall(function()
					return (store :: DataStore):GetAsync("player_v1_" .. player.UserId)
				end)
				if abandoned then
					break
				end
				if ok then
					saved = result
					canSave = true
					break
				end
				warn("[Rubber Ring Rumble] Load attempt " .. attempt .. " failed:", result)
				if attempt < 3 then
					task.wait(attempt)
				end
			end
			finished = true
		end)
		local waited = 0
		while not finished and waited < 8 do
			local elapsed = task.wait(0.1)
			waited += if type(elapsed) == "number" and elapsed > 0 then elapsed else 0.1
		end
		if not finished then
			abandoned = true
			saved = nil
			canSave = false
			warn("[Rubber Ring Rumble] Loading saved data timed out; using a session-only default wrestler.")
		end
	end
	local src = if type(saved) == "table" then saved else {}
	local profile = {
		version = 1,
		character = CharacterConfig.sanitize(src.character),
		wins = count(src.wins),
		points = count(src.points),
		created = src.created == true,
		unlocked = {},
		poses = {},
		canSave = canSave,
		saving = false,
	}
	if type(src.unlocked) == "table" then
		for i = 1, #PoseConfig.Poses do
			local key = tostring(i)
			if src.unlocked[key] == true then
				profile.unlocked[key] = true
			end
		end
	end
	PlayerData.refreshUnlocks(profile)
	for i, pose in PoseConfig.Poses do
		local key = tostring(i)
		local custom = if type(src.poses) == "table" then src.poses[key] else nil
		local useCustom = profile.unlocked[key] and type(custom) == "table"
		profile.poses[key] = PoseConfig.sanitizeJoints(if useCustom then custom else pose.joints)
		-- Move speed is stored beside the joint angles; older saves default to normal speed.
		profile.poses[key].speed = Combat.sanitizeSpeed(if useCustom then custom.speed else nil)
	end
	profiles[player] = profile
	return profile
end

function PlayerData.get(player: Player): any
	return profiles[player]
end

function PlayerData.isUnlocked(profile: any, slot: any): boolean
	return PoseConfig.isSlot(slot) and profile.unlocked[tostring(slot)] == true
end

function PlayerData.snapshot(profile: any): any
	return {
		character = profile.character,
		wins = profile.wins,
		points = profile.points,
		created = profile.created,
		unlocked = profile.unlocked,
		poses = profile.poses,
		canSave = profile.canSave,
	}
end

function PlayerData.updateLeaderstats(player: Player)
	local profile = profiles[player]
	if not profile then
		return
	end
	local stats = player:FindFirstChild("leaderstats")
	if not stats then
		stats = Instance.new("Folder")
		stats.Name = "leaderstats"
		for _, n in { "Wins", "Points" } do
			local v = Instance.new("IntValue")
			v.Name = n
			v.Parent = stats
		end
		stats.Parent = player
	end
	local wins = stats:FindFirstChild("Wins") :: IntValue
	local points = stats:FindFirstChild("Points") :: IntValue
	wins.Value = profile.wins
	points.Value = profile.points
end

function PlayerData.save(player: Player): boolean
	local profile = profiles[player]
	if not profile or not store or not profile.canSave then
		return false
	end
	-- Serialize saves so an older snapshot cannot overwrite a newer one.
	while profile.saving do
		task.wait(0.1)
	end
	profile.saving = true
	local payload = {
		version = 1,
		character = profile.character,
		wins = profile.wins,
		points = profile.points,
		created = profile.created,
		unlocked = profile.unlocked,
		poses = profile.poses,
	}
	local saved = false
	for attempt = 1, 3 do
		local ok, err = pcall(function()
			(store :: DataStore):UpdateAsync("player_v1_" .. player.UserId, function()
				return payload
			end)
		end)
		if ok then
			saved = true
			break
		end
		warn("[Rubber Ring Rumble] Save attempt " .. attempt .. " failed:", err)
		if attempt < 3 then
			task.wait(attempt)
		end
	end
	profile.saving = false
	return saved
end

function PlayerData.release(player: Player)
	PlayerData.save(player)
	profiles[player] = nil
end

return PlayerData
