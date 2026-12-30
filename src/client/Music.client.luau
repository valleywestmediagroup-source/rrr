local ReplicatedStorage = game:GetService("ReplicatedStorage")
local SoundService = game:GetService("SoundService")

-- One looped track per client, independent of the UI, characters and match phases.
local function startMusic()
	local existing = SoundService:FindFirstChild("MatchMusic")
	if existing and existing:IsA("Sound") then
		return
	end
	local SoundManifest = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("SoundManifest"))
	-- Check again after waiting, in case this script was started twice.
	existing = SoundService:FindFirstChild("MatchMusic")
	if existing and existing:IsA("Sound") then
		return
	end
	local music = SoundManifest.create("Music", nil)
	music.Name = "MatchMusic"
	music.Looped = true
	music.Parent = SoundService
	music:Play()
end

local ok, err = pcall(startMusic)
if not ok then
	warn("[Rubber Ring Rumble] Music unavailable:", err)
end
