
p='src/shared/GameConfig.luau'
s=open(p).read()
s=s.replace('MaxFighters = 4,','MaxFighters = 6,',1)
open(p,'w').write(s)

p='src/server/Ring.luau'
s=open(p).read()
old=s[s.index('function Ring.spawnFrame'):s.index('function Ring.waitingFrame')]
new='''function Ring.spawnFrame(index: number, pelvisHeight: number): CFrame
	-- Six spots spaced evenly around the ring, facing the center.
	local count = GameConfig.MaxFighters
	local radius = GameConfig.RingSize * 0.3
	local angle = (index - 1) % count / count * math.pi * 2 + math.pi / 4
	local p = Vector3.new(math.cos(angle) * radius, GameConfig.MatTop + pelvisHeight + 0.2, math.sin(angle) * radius)
	return CFrame.lookAt(p, Vector3.new(0, p.Y, 0))
end

'''
s=s.replace(old,new)
open(p,'w').write(s)
