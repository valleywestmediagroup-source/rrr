-- Free audio from the Roblox Creator Store.
-- Verified through the public Creator Store catalog: free, and published by Roblox,
-- ProSoundEffects or APMOfficial. Swap entries here to change game audio.
local SoundService = game:GetService("SoundService")
local Debris = game:GetService("Debris")
local TweenService = game:GetService("TweenService")

local SoundManifest = {}

SoundManifest.Sounds = {
	Click = { id = "rbxassetid://15675059323", volume = 0.35, source = "Roblox: Roblox_UI_Bright_Click" },
	Open = { id = "rbxassetid://15675037413", volume = 0.3, source = "Roblox: Roblox_UI_Paper_Swipe" },
	Error = { id = "rbxassetid://17208353912", volume = 0.35, source = "Roblox: Roblox GUI - Negative" },
	Swing = { id = "rbxassetid://9120728815", volume = 0.45, source = "ProSoundEffects: Whoosh Heavy Punches 1" },
	Hit = { id = "rbxassetid://9117969717", volume = 0.65, source = "ProSoundEffects: Punch Kit Beefy Hit 3" },
	Bounce = { id = "rbxassetid://9113854528", volume = 0.45, source = "ProSoundEffects: Comic Boinks 6" },
	Grab = {
		id = "rbxassetid://9126229255",
		volume = 0.5,
		source = "ProSoundEffects: Whoosh By Fast Airy Swooshing Whipping Thuds",
	},
	Unlock = { id = "rbxassetid://15675043410", volume = 0.5, source = "Roblox: Roblox_UI_Tonal_Stinger" },
	Start = { id = "rbxassetid://12221990", volume = 0.4, source = "Roblox: electronicpingshort.wav" },
	Cheer = { id = "rbxassetid://9113138035", volume = 0.4, source = "ProSoundEffects: Applause Tight 4", duration = 5 },
	Music = { id = "rbxassetid://1841476350", volume = 0.22, looped = true, source = "APMOfficial: Happy-Go-Lively" },
	LobbyMusic = {
		id = "rbxassetid://9047837288",
		volume = 0.22,
		looped = true,
		source = "APMOfficial: Playful Promenade",
	},
}

function SoundManifest.create(key: string, parent: Instance?): Sound
	local spec = SoundManifest.Sounds[key]
	assert(spec, "Unknown sound: " .. key)
	local sound = Instance.new("Sound")
	sound.Name = key
	sound.SoundId = spec.id
	sound.Volume = spec.volume
	sound.Looped = spec.looped == true
	sound.RollOffMaxDistance = 120
	sound.Parent = parent or SoundService
	return sound
end

local function playSound(key: string, parent: Instance?): Sound
	local spec = SoundManifest.Sounds[key]
	local sound = SoundManifest.create(key, parent)
	sound:Play()
	if spec.duration then
		task.delay(math.max(0, spec.duration - 1), function()
			if sound.Parent then
				pcall(function()
					TweenService:Create(sound, TweenInfo.new(1), { Volume = 0 }):Play()
				end)
			end
		end)
		Debris:AddItem(sound, spec.duration)
	elseif not spec.looped then
		Debris:AddItem(sound, 12)
	end
	return sound
end

local warned: { [string]: boolean } = {}

-- Audio is optional: a missing or unloadable sound must never stop the game.
function SoundManifest.play(key: string, parent: Instance?): Sound?
	local ok, result = pcall(playSound, key, parent)
	if ok then
		return result
	end
	if not warned[key] then
		warned[key] = true
		warn("[Rubber Ring Rumble] Sound unavailable:", key, result)
	end
	return nil
end

return SoundManifest
