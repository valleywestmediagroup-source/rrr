-- Pure gameplay rules, shared and covered by headless tests.
local PoseConfig = require(script.Parent.PoseConfig)
local CharacterConfig = require(script.Parent.CharacterConfig)

local Rules = {}

function Rules.unlock(profile: any): { string }
	local newly = {}
	for i, pose in PoseConfig.Poses do
		local key = tostring(i)
		local starter = pose.wins == 0 and pose.points == 0
		if starter then
			profile.unlocked[key] = true
		elseif not profile.unlocked[key] and (profile.wins >= pose.wins or profile.points >= pose.points) then
			profile.unlocked[key] = true
			table.insert(newly, pose.name)
		end
	end
	return newly
end

function Rules.winner(fighters: { any }): any?
	local alive = {}
	for _, f in fighters do
		if f.alive then
			table.insert(alive, f)
		end
	end
	table.sort(alive, function(a, b)
		return a.health > b.health
	end)
	if #alive > 1 and alive[1].health == alive[2].health then
		return nil
	end
	return alive[1]
end

function Rules.reward(isWinner: boolean, humanCount: number): (number, number)
	if isWinner then
		return if humanCount > 1 then 25 else 10, 1
	end
	return 3, 0
end

function Rules.reach(body: any, baseScale: number): number
	local arms = body.UpperArmLength + body.LowerArmLength
	local legs = body.UpperLegLength + body.LowerLegLength
	return 3.2 + 2.4 * baseScale + 0.3 * baseScale * (math.max(arms, legs) - 2)
end

function Rules.damage(attack: any, isAI: boolean): number
	if isAI then
		return math.max(1, math.ceil(attack.damage * 0.4))
	end
	return attack.damage
end

function Rules.sanitizeMove(v: any): Vector3?
	if typeof(v) ~= "Vector3" then
		return nil
	end
	if not CharacterConfig.isNumber(v.X) or not CharacterConfig.isNumber(v.Z) then
		return nil
	end
	local flat = Vector3.new(v.X, 0, v.Z)
	if flat.Magnitude > 1 then
		return flat.Unit
	end
	return flat
end

-- Fixed-window rate limiter. Returns true when the request is allowed.
function Rules.newLimiter(maxRequests: number, window: number): any
	return { max = maxRequests, window = window, state = {} }
end

function Rules.allow(limiter: any, key: any, t: number): boolean
	local s = limiter.state[key]
	if not s or t - s.start >= limiter.window then
		limiter.state[key] = { start = t, count = 1 }
		return true
	end
	if s.count >= limiter.max then
		return false
	end
	s.count += 1
	return true
end

return Rules
