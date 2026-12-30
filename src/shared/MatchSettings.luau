-- Match settings shared by the server and the settings screen.
-- Add a new setting here and it shows up in the UI and is validated on the server.
local CharacterConfig = require(script.Parent.CharacterConfig)
local GameConfig = require(script.Parent.GameConfig)

local MatchSettings = {}

MatchSettings.Defs = {
	{
		key = "RopeSpringiness",
		kind = "slider",
		label = "Rope springiness",
		min = 0,
		max = 1,
		step = 0.05,
		default = 0.5,
	},
	{
		key = "CageMatch",
		kind = "toggle",
		label = "Cage Match",
		default = false,
	},
}

function MatchSettings.default(): any
	local s = {}
	for _, d in MatchSettings.Defs do
		s[d.key] = d.default
	end
	return s
end

function MatchSettings.sanitize(input: any): any
	local src = if type(input) == "table" then input else {}
	local out = {}
	for _, d in MatchSettings.Defs do
		local v = src[d.key]
		if d.kind == "toggle" then
			out[d.key] = if type(v) == "boolean" then v else d.default
		else
			if CharacterConfig.isNumber(v) then
				local snapped = d.min + math.floor((v - d.min) / d.step + 0.5) * d.step
				out[d.key] = math.clamp(snapped, d.min, d.max)
			else
				out[d.key] = d.default
			end
		end
	end
	return out
end

-- Maps the 0-1 springiness slider onto rope spring stiffness and damping.
-- Higher springiness means a softer spring that bounces more (less damping).
function MatchSettings.rope(settings: any): (number, number, number)
	local t = math.clamp(settings.RopeSpringiness or 0.5, 0, 1)
	local stiffness = GameConfig.RopeStiffness * (1.6 - 1.2 * t)
	local damping = GameConfig.RopeDamping * (1.8 - 1.4 * t)
	local bounce = 0.25 + 0.6 * t
	if settings.CageMatch then
		stiffness *= 0.7
		damping *= 0.6
		bounce = math.min(0.95, bounce + 0.25)
	end
	return stiffness, damping, bounce
end

return MatchSettings
