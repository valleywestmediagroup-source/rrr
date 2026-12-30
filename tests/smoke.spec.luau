-- Runtime smoke test: server, client UI, character editing, poses and combat.
-- Adds mock implementations for Roblox APIs that the headless test bed leaves out.
-- These only exist inside tests; the game itself uses the real Roblox APIs.
local Mock = {}

function Mock.install(world)
	Mock.musicPlays = 0
	Mock.musicStops = 0
	local original = world._getClassMethod
	local groups = {}
	local collisions = {}
	Mock.changes = {}
	local extra = {
		Humanoid = {
			SetStateEnabled = function(self, state, enabled)
				local states = rawget(self, "_testStates") or {}
				states[tostring(state)] = enabled
				rawset(self, "_testStates", states)
			end,
			ChangeState = function(self, state)
				rawset(self, "_testState", state)
			end,
			GetState = function(self)
				return rawget(self, "_testState")
			end,
		},
		BasePart = {
			ApplyImpulse = function(self, impulse)
				local velocity = self.AssemblyLinearVelocity or Vector3.zero
				self.AssemblyLinearVelocity = velocity + impulse / (self.AssemblyMass or 1)
			end,
		},
		Sound = {
			Play = function(self)
				self.Playing = true
				if self.Name == "MatchMusic" then
					Mock.musicPlays += 1
				end
			end,
			Stop = function(self)
				self.Playing = false
				if self.Name == "MatchMusic" then
					Mock.musicStops += 1
				end
			end,
			Pause = function(self)
				self.Playing = false
				if self.Name == "MatchMusic" then
					Mock.musicStops += 1
				end
			end,
		},
		ContextActionService = {
			BindAction = function() end,
			UnbindAction = function() end,
		},
		PhysicsService = {
			IsCollisionGroupRegistered = function(_, name)
				return groups[name] == true
			end,
			RegisterCollisionGroup = function(_, name)
				groups[name] = true
			end,
			CollisionGroupSetCollidable = function(_, a, b, enabled)
				table.insert(Mock.changes, { a = a, b = b, enabled = enabled })
				collisions[a .. ":" .. b] = enabled
				collisions[b .. ":" .. a] = enabled
			end,
			CollisionGroupsAreCollidable = function(_, a, b)
				local value = collisions[a .. ":" .. b]
				if value == nil then
					return true
				end
				return value
			end,
		},
		ParticleEmitter = {
			Emit = function(self, count)
				rawset(self, "_emitted", count)
			end,
		},
		Debris = {
			AddItem = function(_, _item)
				-- Leave effects for inspection; the world is discarded after each test.
			end,
		},
	}
	world._getClassMethod = function(self, className, key)
		local found = original(self, className, key)
		if found then
			return found
		end
		if (className == "Part" or className == "BasePart") and extra.BasePart[key] then
			return extra.BasePart[key]
		end
		local set = extra[className]
		if set then
			return set[key]
		end
		return nil
	end

	local originalSignal = world._getClassSignal
	world._getClassSignal = function(self, className, key)
		if originalSignal(self, className, key) then
			return true
		end
		return key == "InputBegan"
			or key == "InputEnded"
			or key == "InputChanged"
			or key == "SelectionGained"
			or key == "SelectionLost"
			or key == "Ended"
	end

	local create = world.CreateInstance
	world.CreateInstance = function(self, className, parent)
		local inst = create(self, className, parent)
		if className == "Part" then
			if inst.AssemblyMass == nil then
				inst.AssemblyMass = 1
			end
			if inst.AssemblyLinearVelocity == nil then
				inst.AssemblyLinearVelocity = Vector3.zero
			end
		elseif inst:IsA("GuiObject") then
			inst.AbsoluteSize = Vector2.new(400, 400)
			inst.AbsolutePosition = Vector2.new(0, 0)
		end
		return inst
	end
	-- No physics engine runs headlessly; simulate friction and gravity.
	if world._wrestlingPhysics then
		return
	end
	world._wrestlingPhysics = true
	local heartbeat = world.game:GetService("RunService").Heartbeat
	heartbeat:Connect(function(dt)
		local step = dt or 1 / 60
		for _, model in world.workspace:GetChildren() do
			if model:IsA("Model") and model:GetAttribute("Health") ~= nil then
				for _, part in model:GetChildren() do
					if part:IsA("BasePart") then
						local v = part.AssemblyLinearVelocity or Vector3.zero
						if v.Magnitude > 0 then
							local h = Vector3.new(v.X, 0, v.Z)
							if h.Magnitude > 0 then
								h = h.Unit * math.max(0, h.Magnitude - 9 * step)
							end
							local y = v.Y
							if not model:GetAttribute("Floppy") then
								y = math.max(0, y - world.workspace.Gravity * step)
							end
							part.AssemblyLinearVelocity = Vector3.new(h.X, y, h.Z)
						end
					end
				end
			end
		end
	end)
end

local function fire(name, player, ...)
	world:FireServer(world:Find("ReplicatedStorage.Remotes." .. name), player, ...)
end

local function click(p, text)
	local screen = p.PlayerGui:FindFirstChild("WrestleScreen")
	for _, d in screen:GetDescendants() do
		if d:IsA("TextButton") and d.Text == text then
			local visible = true
			local node = d
			while node and node ~= screen do
				if node:IsA("GuiObject") and node.Visible == false then
					visible = false
				end
				node = node.Parent
			end
			if visible then
				world:AsClient(p, function()
					d.Activated:Fire()
				end)
				world:StepFrames(2)
				return d
			end
		end
	end
	error("No visible button: " .. text)
end

describe("ragdoll wrestling runtime", function()
	beforeEach(function()
		Mock.install(world)
		world:LoadPrototype(PROTOTYPE_DIR)
		world:StartServer()
		world:StepFrames(2)
	end)

	it("opens the character creator and waits until the player is ready", function()
		local p = world:AddPlayer("Alice", { client = true })
		world:StepFrames(10)
		expect(world.workspace:FindFirstChild("WrestlingArena")).toBeDefined()
		expect(p.Character).toBe(nil)
		local gui = p:FindFirstChild("PlayerGui")
		local screen = gui:FindFirstChild("WrestleScreen")
		expect(screen).toBeDefined()
		expect(screen.ResetOnSpawn).toBe(false)
		expect(screen.Editor.Visible).toBe(true)
		world:Advance(4)
		expect(world.workspace:GetAttribute("MatchPhase")).toBe("Waiting")
		expect(world.workspace:GetAttribute("MatchPaused")).toBe(true)
		click(p, "Close")
		world:Advance(1)
		expect(world.workspace:GetAttribute("MatchPaused")).toBe(false)
		expect(world.workspace:GetAttribute("MatchPhase")).toBe("Waiting")
		click(p, "Ready")
		world:Advance(3.5, 0.1)
		expect(p.Character).toBeDefined()
		expect(world.workspace:FindFirstChild("Bouncy Bot")).toBeDefined()
		expect(world.workspace:GetAttribute("MatchPhase")).toBe("Fighting")
	end)
end)

local function shared(name)
	return world:RequireModule(world:Find("ReplicatedStorage.Shared." .. name))
end

local function request(p, ...)
	world:Advance(0.25)
	return world:InvokeServer(world:Find("ReplicatedStorage.Remotes.Request"), p, ...)
end

local function solo()
	local p = world:AddPlayer("Alice", { client = true })
	world:Advance(0.2)
	click(p, "Close")
	click(p, "Ready")
	world:Advance(3.5, 0.1)
	expect(world.workspace:GetAttribute("MatchPhase")).toBe("Fighting")
	return p, world.workspace:FindFirstChild("Bouncy Bot")
end

local function approach(p, bot)
	bot:PivotTo(CFrame.new(p.Character.LowerTorso.Position + Vector3.new(0, 0, -3)))
end

describe("ragdoll wrestling gameplay", function()
	beforeEach(function()
		Mock.install(world)
		world:LoadPrototype(PROTOTYPE_DIR)
		world:StartServer()
		world:StepFrames(2)
	end)

	it("reshapes the live wrestler and applies cosmetics", function()
		local p = solo()
		local before = p.Character
		local beforeArm = before.LeftUpperArm.Size.Y
		local beforeHead = before.Head.Size.Y
		local c = shared("CharacterConfig").default()
		c.body.UpperArmLength = 2
		c.body.HeadSize = 1.8
		c.body.OverallScale = 1.2
		c.cosmetics.outfit = 2
		c.cosmetics.outfitColor = 7
		c.cosmetics.accessory = 4
		local result = request(p, "SaveCharacter", c)
		expect(result.ok).toBe(true)
		local after = p.Character
		expect(after ~= before).toBe(true)
		expect(before.Parent).toBe(nil)
		expect(after.LeftUpperArm.Size.Y > beforeArm * 1.5).toBe(true)
		expect(after.Head.Size.Y > beforeHead).toBe(true)
		expect(after:FindFirstChild("Cape")).toBeDefined()
		expect(after.LeftLowerLeg.Color).toEqual(shared("CharacterConfig").Palette[7].color)

		local humanoid = after:FindFirstChildOfClass("Humanoid")
		expect(humanoid.BreakJointsOnDeath).toBe(false)
		expect(humanoid.HipHeight > 0).toBe(true)
		expect(humanoid.BodyHeightScale.Value).toBeCloseTo(1.2)
		local motors, constraints = 0, 0
		for _, d in after:GetDescendants() do
			if d:IsA("Motor6D") then
				motors += 1
				expect(d.Enabled).toBe(false)
			elseif d:IsA("BallSocketConstraint") then
				constraints += 1
				expect(d.LimitsEnabled).toBe(true)
				expect(d.TwistLimitsEnabled).toBe(true)
			elseif d:IsA("HingeConstraint") then
				constraints += 1
			end
		end
		expect(motors).toBe(14)
		expect(constraints).toBe(14)
		expect(after.LeftUpperArm.CollisionGroup).toBe("Wrestler1")
	end)

	it("opens the pose editor and saves and triggers poses", function()
		local p = solo()
		click(p, "Edit poses")
		expect(p.PlayerGui.WrestleScreen.Editor.Visible).toBe(true)
		click(p, "Mirror whole pose")
		click(p, "Save")
		world:Advance(0.2)

		local pose = shared("PoseConfig").sanitizeJoints({ LeftShoulder = { 30, 0, -45 } })
		expect(request(p, "SavePose", 1, pose).ok).toBe(true)
		expect(request(p, "SavePose", 6, pose).ok).toBe(false)
		click(p, "Close")

		world:AsClient(p, function()
			world:TapKey(Enum.KeyCode.One)
		end)
		world:Advance(0.3)
		local arm = p.Character.UpperTorso.LeftShoulderPoseTarget
		expect(arm).toBeDefined()
		local expected = shared("Rig").rotation(pose.LeftShoulder)
		expect((arm.CFrame.LookVector - expected.LookVector).Magnitude < 0.1).toBe(true)

		local locked = world.workspace:FindFirstChild("Bouncy Bot")
		expect(locked).toBeDefined()
		world:Advance(1.5)
		expect(request(p, "ResetPose", 1).ok).toBe(true)
	end)

	it("knocks opponents down, lets them recover, and wins by knockout", function()
		local p, bot = solo()
		approach(p, bot)
		fire("TriggerPose", p, 2)
		world:Advance(0.3)
		expect(bot:GetAttribute("Health") < 100).toBe(true)
		-- A normal punch staggers; it should not launch or flatten the opponent.
		expect(bot:GetAttribute("Floppy")).toBe(false)
		world:Advance(1.1)
		expect(bot:GetAttribute("Floppy")).toBe(false)

		for _ = 1, 20 do
			if world.workspace:GetAttribute("MatchPhase") ~= "Fighting" then
				break
			end
			world:Advance(1)
			if bot.Parent then
				approach(p, bot)
				fire("TriggerPose", p, 3)
				world:Advance(0.3)
			end
		end
		world:Advance(0.2)
		expect(world.workspace:GetAttribute("MatchPhase")).toBe("Ended")
		expect(world:GetLeaderstat(p, "Wins")).toBe(1)
		expect(world:GetLeaderstat(p, "Points")).toBe(15)
		local state = request(p, "Get").state
		expect(state.unlocked["4"]).toBe(true)
		expect(state.unlocked["5"]).toBe(nil)

		world:RemovePlayer(p)
		world:StepFrames(2)
		local saved = world:GetDataStoreData("RagdollWrestling_Studio_v1", "player_v1_" .. p.UserId)
		expect(saved).toBeDefined()
		expect(saved.wins).toBe(1)
		expect(saved.unlocked["4"]).toBe(true)
	end)

	it("grabs and throws an opponent out of the ring", function()
		local p, bot = solo()
		world:MoveCharacter(p, Vector3.new(20, p.Character.LowerTorso.Position.Y, 0))
		bot:PivotTo(CFrame.new(Vector3.new(23, bot.LowerTorso.Position.Y, 0)))
		fire("Action", p, "Grab")
		world:Advance(0.1)
		expect(bot.LowerTorso:FindFirstChild("GrabHold")).toBeDefined()
		expect(bot:GetAttribute("Floppy")).toBe(true)
		fire("Action", p, "Grab")
		world:Advance(0.1)
		expect(bot.LowerTorso:FindFirstChild("GrabHold")).toBe(nil)
		expect(bot:GetAttribute("Health") < 100).toBe(true)

		-- The headless world has no physics, so move the thrown wrestler along its flight.
		bot:PivotTo(CFrame.new(Vector3.new(28, bot.LowerTorso.Position.Y, 0)))
		world:Advance(0.2)
		expect(world.workspace:GetAttribute("MatchPhase")).toBe("Ended")
		expect(world:GetLeaderstat(p, "Wins")).toBe(1)
		world:Advance(6.5, 0.1)
		expect(world.workspace:GetAttribute("MatchPhase")).toBe("Countdown")
	end)

	it("replaces the practice opponent when a second player joins", function()
		local p = solo()
		local q = world:AddPlayer("Bob")
		world:Advance(0.2)
		expect(world.workspace:FindFirstChild("Bouncy Bot")).toBeDefined()
		world:FireServer(world:Find("ReplicatedStorage.Remotes.Lobby"), q, "Ready", true)
		world:Advance(0.3)
		expect(world.workspace:FindFirstChild("Bouncy Bot")).toBe(nil)
		expect(q.Character).toBeDefined()
		expect(q.Character.LeftHand.CollisionGroup).toBe("Wrestler2")
		world:RemovePlayer(q)
		world:Advance(0.2)
		expect(p.Character).toBeDefined()
	end)
end)

describe("lobby, settings, pose editor flow", function()
	beforeEach(function()
		Mock.install(world)
		world:LoadPrototype(PROTOTYPE_DIR)
		world:StartServer()
		world:StepFrames(2)
	end)

	it("keeps creator edits while paused, then settings, match, poses and close", function()
		local p = world:AddPlayer("Alice", { client = true })
		world:Advance(0.3)
		local screen = p.PlayerGui.WrestleScreen
		expect(screen.ResetOnSpawn).toBe(false)
		expect(screen.Editor.Visible).toBe(true)
		expect(world.workspace:GetAttribute("MatchPaused")).toBe(true)

		-- Change a creator slider by clicking its track.
		local sliderButton
		for _, d in screen.Editor.Controls:GetDescendants() do
			if d:IsA("TextButton") and d.Parent and d.Parent:IsA("Frame") then
				local label = d.Parent:FindFirstChildWhichIsA("TextLabel")
				if label and label.Text == "Upper arm length" then
					sliderButton = d
				end
			end
		end
		expect(sliderButton).toBeDefined()
		world:AsClient(p, function()
			sliderButton.InputBegan:Fire({
				UserInputType = Enum.UserInputType.MouseButton1,
				Position = Vector3.new(sliderButton.AbsolutePosition.X + sliderButton.AbsoluteSize.X, 0, 0),
			})
		end)
		world:StepFrames(2)

		world:Advance(2)
		expect(world.workspace:GetAttribute("MatchPhase")).toBe("Waiting")
		expect(p.Character).toBe(nil)
		expect(screen.Editor.Visible).toBe(true)

		click(p, "Apply character")
		world:Advance(0.4)
		expect(p:GetAttribute("Ready")).toBe(true)
		-- Host sees match settings after confirming the character.
		expect(screen.MatchSettings.Visible).toBe(true)
		expect(world.workspace:GetAttribute("MatchPaused")).toBe(true)
		click(p, "Cage Match: Off")
		expect(world.workspace:GetAttribute("CageMatch")).toBe(false)
		click(p, "Save settings")
		world:Advance(0.3)
		expect(world.workspace:GetAttribute("CageMatch")).toBe(true)

		click(p, "Close")
		world:Advance(0.2)
		expect(screen.MatchSettings.Visible).toBe(false)

		click(p, "Ready")
		world:Advance(3.6, 0.1)
		expect(world.workspace:GetAttribute("MatchPhase")).toBe("Fighting")
		expect(world.workspace:FindFirstChild("WrestlingArena"):GetAttribute("CageMatch")).toBe(true)

		click(p, "Edit poses")
		expect(screen.Editor.Visible).toBe(true)
		expect(world.workspace:GetAttribute("MatchPaused")).toBe(true)
		local pausedEnds = world.workspace:GetAttribute("MatchEndsAt")
		world:Advance(2)
		expect(world.workspace:GetAttribute("MatchEndsAt")).toBe(pausedEnds)
		click(p, "Left shoulder")
		click(p, "Save")
		world:Advance(0.3)
		click(p, "Close")
		expect(screen.Editor.Visible).toBe(false)
		world:Advance(0.2)
		expect(world.workspace:GetAttribute("MatchPaused")).toBe(false)

		local pose = shared("PoseConfig").sanitizeJoints({ LeftShoulder = { 40, 0, -20 } })
		expect(request(p, "SavePose", 1, pose).ok).toBe(true)
		local again = request(p, "Get").state
		expect(again.poses["1"].LeftShoulder[1]).toBe(40)
		expect(again.poses["1"].LeftShoulder[3]).toBe(-20)
		expect(again.unlocked["1"]).toBe(true)
		expect(again.unlocked["6"]).toBe(nil)

		fire("TriggerPose", p, 1)
		world:Advance(0.25)
		local arm = p.Character.UpperTorso.LeftShoulderPoseTarget
		local expected = shared("Rig").rotation(pose.LeftShoulder)
		expect((arm.CFrame.LookVector - expected.LookVector).Magnitude < 0.15).toBe(true)
	end)

	it("closes the pose editor with its Close button", function()
		local p = solo()
		click(p, "Edit poses")
		expect(p.PlayerGui.WrestleScreen.Editor.Visible).toBe(true)
		click(p, "Close")
		expect(p.PlayerGui.WrestleScreen.Editor.Visible).toBe(false)
		expect(p:GetAttribute("EditingWrestler")).toBe(false)
	end)
end)

describe("solid ropes and launcher heights", function()
	beforeEach(function()
		Mock.install(world)
		world:LoadPrototype(PROTOTYPE_DIR)
		world:StartServer()
		world:StepFrames(2)
	end)

	it("never disables wrestler collision with ropes or posts", function()
		local scripts = 0
		local ropeSettings = 0
		for _, serviceName in { "ServerScriptService", "ReplicatedStorage", "StarterPlayer", "StarterGui" } do
			local service = world.game:GetService(serviceName)
			for _, d in service:GetDescendants() do
				if d:IsA("LuaSourceContainer") then
					scripts += 1
					local source = d.Source
					assert(not string.find(source, "passRopes", 1, true), d.Name .. " still contains passRopes")
					assert(
						not string.find(source, "NoCollisionConstraint", 1, true),
						d.Name .. " creates a NoCollisionConstraint"
					)
					for line in string.gmatch(source, "[^\n]+") do
						if string.find(line, "SetCollidable", 1, true) then
							local call = string.match(line, "CollisionGroupSetCollidable%s*%((.-)%)")
							assert(call, d.Name .. " has an unexpected collision toggle: " .. line)
							local allowed = (
								d.Name == "Ring"
								and (
									string.match(call, '^"RingRopes",%s*"RingRopes",%s*false$')
									or string.match(call, '^"RingRopes",%s*"Default",%s*false$')
								)
							)
								or (
									d.Name == "RagdollBuilder"
									and (
										string.match(
											call,
											'^"Wrestler"%s*%.%.%s*i,%s*"Wrestler"%s*%.%.%s*k,%s*i%s*~=%s*k$'
										)
										or string.match(call, '^"Wrestler"%s*%.%.%s*i,%s*"Default",%s*true$')
										or string.match(call, '^"Wrestler"%s*%.%.%s*i,%s*"RingRopes",%s*true$')
									)
								)
							assert(allowed, d.Name .. " changes collision unexpectedly: " .. line)
							if string.find(line, "RingRopes", 1, true) then
								ropeSettings += 1
							end
						end
					end
				end
			end
		end
		expect(scripts >= 20).toBe(true)
		expect(ropeSettings >= 3).toBe(true)

		local function checkSolid(arena: Instance, models: { any })
			local ropes, posts = 0, 0
			for _, d in arena:GetChildren() do
				if d:IsA("BasePart") then
					if d:GetAttribute("RopeSegment") then
						ropes += 1
						expect(d.CanCollide).toBe(true)
						expect(d.CollisionGroup).toBe("RingRopes")
					elseif string.match(d.Name, "^Post%d+$") or string.match(d.Name, "^Turnbuckle%d+$") then
						posts += 1
						expect(d.CanCollide).toBe(true)
						expect(d.CollisionGroup or "Default").toBe("Default")
					end
				end
			end
			expect(ropes > 0).toBe(true)
			expect(posts).toBe(8)
			for _, model in models do
				if model and model.Parent then
					for _, name in shared("Rig").Order do
						local part = model:FindFirstChild(name)
						expect(part.CanCollide).toBe(true)
						expect(string.match(part.CollisionGroup, "^Wrestler%d+$") ~= nil).toBe(true)
					end
				end
			end
			local physics = world.game:GetService("PhysicsService")
			for i = 1, 4 do
				expect(physics:CollisionGroupsAreCollidable("Wrestler" .. i, "RingRopes")).toBe(true)
				expect(physics:CollisionGroupsAreCollidable("Wrestler" .. i, "Default")).toBe(true)
			end
			for _, change in Mock.changes do
				if change.a == "RingRopes" or change.b == "RingRopes" then
					local other = if change.a == "RingRopes" then change.b else change.a
					if not change.enabled then
						expect(other == "RingRopes" or other == "Default").toBe(true)
					end
				end
			end
		end

		local p, bot = solo()
		local config = shared("GameConfig")
		local arena = world.workspace:FindFirstChild("WrestlingArena")
		checkSolid(arena, { p.Character, bot })

		local function resetVelocity()
			bot.LowerTorso.AssemblyLinearVelocity = Vector3.zero
			p.Character.LowerTorso.AssemblyLinearVelocity = Vector3.zero
		end

		local function horizontalSpeed(model)
			local v = model.LowerTorso.AssemblyLinearVelocity or Vector3.zero
			return Vector3.new(v.X, 0, v.Z).Magnitude
		end

		resetVelocity()
		approach(p, bot)
		fire("Action", p, "Shove")
		world:Advance(0.3)
		local normalSpeed = horizontalSpeed(bot)
		local normalMove = shared("Combat").slideDistance(normalSpeed)
		expect(bot:GetAttribute("Health") < 100).toBe(true)
		expect(normalMove <= config.TypicalHitMaxDisplacement).toBe(true)
		checkSolid(arena, { p.Character, bot })
		world:Advance(1.5)

		resetVelocity()
		approach(p, bot)
		fire("TriggerPose", p, 3)
		world:Advance(0.25)
		local strongSpeed = horizontalSpeed(bot)
		expect(strongSpeed <= config.MaxKnockbackSpeed + 0.01).toBe(true)
		checkSolid(arena, { p.Character, bot })

		-- Each rope is one anchored invisible solid collider plus a continuous visual tube.
		local colliders, beams = 0, 0
		for _, d in arena:GetChildren() do
			if d:IsA("BasePart") and d:GetAttribute("RopeSegment") then
				colliders += 1
				expect(d.Anchored).toBe(true)
				expect(d.Transparency).toBe(1)
				expect(d.CanCollide).toBe(true)
				local visual = d:FindFirstChild("RopeVisual")
				expect(visual).toBeDefined()
				if visual then
					beams += 1
					expect(#visual:GetChildren()).toBe(24)
					for _, tube in visual:GetChildren() do
						expect(tube.Shape).toBe(Enum.PartType.Cylinder)
						expect(tube.Material).toBe(Enum.Material.Rubber)
						expect(tube.Anchored).toBe(true)
						expect(tube.CanCollide).toBe(false)
						expect(tube.CanTouch).toBe(false)
						expect(tube.Transparency).toBe(0)
						local expected = if d:GetAttribute("RopeLevel") % 2 == 0
							then shared("AssetManifest").Colors.White
							else shared("AssetManifest").Colors.Rope
						expect(tube.Color).toBe(expected)
					end
				end
			end
			if d:IsA("SpringConstraint") then
				error("segmented spring rope still exists")
			end
		end
		expect(colliders).toBe(12)
		expect(beams).toBe(12)
	end)

	it("keeps cage ropes and posts solid after strong hits", function()
		local p = world:AddPlayer("Alice", { client = true })
		world:Advance(0.3)
		click(p, "Close")
		fire("Lobby", p, "Settings", { RopeSpringiness = 0.5, CageMatch = true })
		click(p, "Ready")
		world:Advance(3.5, 0.1)
		expect(world.workspace:GetAttribute("MatchPhase")).toBe("Fighting")
		local arena = world.workspace:FindFirstChild("WrestlingArena")
		expect(arena:GetAttribute("CageMatch")).toBe(true)
		local bot = world.workspace:FindFirstChild("Bouncy Bot")
		bot.LowerTorso.AssemblyLinearVelocity = Vector3.zero
		approach(p, bot)
		fire("TriggerPose", p, 3)
		world:Advance(0.25)
		local v = bot.LowerTorso.AssemblyLinearVelocity or Vector3.zero
		expect(Vector3.new(v.X, 0, v.Z).Magnitude <= shared("GameConfig").MaxKnockbackSpeed + 0.01).toBe(true)

		for _, d in arena:GetChildren() do
			if d:IsA("BasePart") and (d:GetAttribute("RopeSegment") or string.match(d.Name, "^Post%d+$")) then
				expect(d.CanCollide).toBe(true)
			end
		end
		for i = 1, 4 do
			local physics = world.game:GetService("PhysicsService")
			expect(physics:CollisionGroupsAreCollidable("Wrestler" .. i, "RingRopes")).toBe(true)
		end
	end)
end)

describe("joining without a character", function()
	beforeEach(function()
		Mock.install(world)
	end)

	local function start()
		world:LoadPrototype(PROTOTYPE_DIR)
		world:StartServer()
		world:StepFrames(2)
	end

	it("starts every client script without StarterGui when characters do not auto-load", function()
		start()
		local players = world.game:GetService("Players")
		local starterGui = world.game:GetService("StarterGui")
		local starterPlayer = world.game:GetService("StarterPlayer")
		if players.CharacterAutoLoads == false then
			for _, d in starterGui:GetDescendants() do
				assert(
					not d:IsA("LocalScript") and not d:IsA("Script"),
					"Client script depends on character spawn: " .. d.Name
				)
			end
			local characterScripts = starterPlayer:FindFirstChild("StarterCharacterScripts")
			if characterScripts then
				for _, d in characterScripts:GetDescendants() do
					assert(not d:IsA("LocalScript"), "Client script depends on a character: " .. d.Name)
				end
			end
		end
		local guiScript = starterPlayer.StarterPlayerScripts.GUI:FindFirstChild("GameUI")
		expect(guiScript).toBeDefined()
		expect(guiScript:IsA("LocalScript")).toBe(true)

		world:SetDataStoreFailure({ latency = 1 })
		local p = world:AddPlayer("Alice", { client = true })
		world:StepFrames(3)
		expect(p.Character).toBe(nil)
		local screen = p.PlayerGui:FindFirstChild("WrestleScreen")
		expect(screen).toBeDefined()
		-- The creator is visible before saved data finishes loading.
		expect(screen.Editor.Visible).toBe(true)
		expect(screen.Editor:FindFirstChild("ReadyFight", true)).toBeDefined()
		world:Advance(2)
		world:SetDataStoreFailure({ latency = 0 })
		for _, d in p.PlayerGui:GetDescendants() do
			if d:IsA("ScreenGui") then
				expect(d.ResetOnSpawn).toBe(false)
			end
			if d:IsA("TextButton") and d.Text ~= "" then
				assert(d:GetAttribute("HasClickHandler") == true, "Button has no click handler: " .. d.Text)
			end
		end
		expect(screen.Editor.Visible).toBe(true)
		local audio = world.game:GetService("SoundService")
		local function clicks()
			local n = 0
			for _, d in audio:GetChildren() do
				if d:IsA("Sound") and d.Name == "Click" then
					n += 1
				end
			end
			return n
		end
		local before = clicks()
		click(p, "Close")
		expect(clicks() > before).toBe(true)
		expect(screen.LobbyPanel.Visible).toBe(true)
		local music = audio:FindFirstChild("MatchMusic")
		expect(music).toBeDefined()
		expect(music.Playing).toBe(true)
		expect(music.Looped).toBe(true)
		expect(Mock.musicPlays).toBe(1)
		click(p, "Edit wrestler")
		click(p, "Ready / Fight!")
		world:Advance(3.5, 0.1)
		expect(world.workspace:GetAttribute("MatchPhase")).toBe("Fighting")
		expect(p.Character).toBeDefined()
		expect(screen.Editor.Visible).toBe(false)
		expect(screen.LobbyPanel.Visible).toBe(false)
	end)

	it("lets the player create a wrestler and fight when DataStore fails", function()
		start()
		world:SetDataStoreFailure({ failRate = 1 })
		local p = world:AddPlayer("Alice", { client = true })
		world:Advance(5, 0.1)
		local state = request(p, "Get")
		expect(state.ok).toBe(true)
		expect(state.state.canSave).toBe(false)
		expect(state.state.wins).toBe(0)
		expect(p.PlayerGui.WrestleScreen.Editor.Visible).toBe(true)
		click(p, "Ready / Fight!")
		world:Advance(3.5, 0.1)
		expect(world.workspace:GetAttribute("MatchPhase")).toBe("Fighting")
		expect(p.Character).toBeDefined()
		world:RemovePlayer(p)
		world:StepFrames(2)
	end)

	it("falls back to a session-only wrestler when loading saved data is too slow", function()
		start()
		world:SetDataStoreFailure({ latency = 20 })
		local p = world:AddPlayer("Alice", { client = true })
		world:StepFrames(3)
		expect(p.PlayerGui.WrestleScreen.Editor.Visible).toBe(true)
		world:Advance(9, 0.1)
		local state = request(p, "Get")
		expect(state.ok).toBe(true)
		expect(state.state.canSave).toBe(false)
		world:Advance(12, 0.2)
		expect(request(p, "Get").state.canSave).toBe(false)
	end)

	it("keeps buttons working when sounds fail or are missing", function()
		start()
		local p = world:AddPlayer("Alice", { client = true })
		world:Advance(0.3)
		local sounds = shared("SoundManifest")
		sounds.Sounds.Click = nil
		sounds.Sounds.Open = nil
		local original = world._getClassMethod
		world._getClassMethod = function(self, className, key)
			if className == "Sound" and (key == "Play" or key == "Stop") then
				return function()
					error("Simulated sound failure")
				end
			end
			return original(self, className, key)
		end
		expect(sounds.play("Swing")).toBe(nil)
		click(p, "Pose editor")
		expect(p.PlayerGui.WrestleScreen.Editor.Visible).toBe(true)
		click(p, "Character")
		click(p, "Ready / Fight!")
		world:Advance(3.5, 0.1)
		expect(world.workspace:GetAttribute("MatchPhase")).toBe("Fighting")
		expect(p.Character).toBeDefined()
	end)
end)

describe("continuous music", function()
	beforeEach(function()
		Mock.install(world)
		world:LoadPrototype(PROTOTYPE_DIR)
		world:StartServer()
		world:StepFrames(2)
	end)

	it("plays one original track from join through editing, matches, respawns and UI rebuilds", function()
		local p = world:AddPlayer("Alice", { client = true })
		world:StepFrames(3)
		local audio = world.game:GetService("SoundService")
		local music = audio:FindFirstChild("MatchMusic")
		expect(music).toBeDefined()
		expect(p.Character).toBe(nil)
		expect(p.PlayerGui.WrestleScreen.Editor.Visible).toBe(true)
		expect(world.game:GetService("StarterPlayer").StarterPlayerScripts:FindFirstChild("Music")).toBeDefined()

		local manifest = shared("SoundManifest").Sounds
		local function checkMusic()
			local count = 0
			for _, d in world.game:GetDescendants() do
				if
					d:IsA("Sound")
					and (
						d.Name == "MatchMusic"
						or d.Name == "Music"
						or d.Name == "LobbyMusic"
						or d.SoundId == manifest.Music.id
						or (manifest.LobbyMusic and d.SoundId == manifest.LobbyMusic.id)
						or d.Looped
					)
				then
					count += 1
					expect(d == music).toBe(true)
				end
			end
			expect(count).toBe(1)
			expect(audio:FindFirstChild("MatchMusic") == music).toBe(true)
			expect(music.SoundId).toBe("rbxassetid://1841476350")
			expect(music.Looped).toBe(true)
			expect(music.Playing).toBe(true)
			expect(Mock.musicPlays).toBe(1)
			expect(Mock.musicStops).toBe(0)
		end
		checkMusic()

		click(p, "Close")
		world:Advance(0.3)
		expect(p.PlayerGui.WrestleScreen.LobbyPanel.Visible).toBe(true)
		checkMusic()
		click(p, "Match settings")
		checkMusic()
		click(p, "Close")
		checkMusic()
		click(p, "Edit wrestler")
		click(p, "Ready / Fight!")
		world:Advance(0.3)
		expect(world.workspace:GetAttribute("MatchPhase")).toBe("Countdown")
		checkMusic()
		world:Advance(3.3, 0.1)
		expect(world.workspace:GetAttribute("MatchPhase")).toBe("Fighting")
		checkMusic()

		click(p, "Edit poses")
		checkMusic()
		click(p, "Close")
		world:Advance(0.3)
		checkMusic()

		local before = p.Character
		local c = shared("CharacterConfig").default()
		c.body.HeadSize = 1.5
		expect(request(p, "SaveCharacter", c).ok).toBe(true)
		world:Advance(0.2)
		expect(p.Character ~= before).toBe(true)
		checkMusic()

		-- Rebuild the interface and rerun both client scripts.
		local scripts = p:FindFirstChild("PlayerScripts")
		world:AsClient(p, function()
			world:RunScript(scripts.GUI.GameUI, "client")
			world:RunScript(scripts.Music, "client")
		end)
		world:StepFrames(5)
		expect(p.PlayerGui:FindFirstChild("WrestleScreen")).toBeDefined()
		if p.PlayerGui.WrestleScreen.Editor.Visible then
			click(p, "Close")
		end
		checkMusic()

		local beforeRound = p.Character
		local bot = world.workspace:FindFirstChild("Bouncy Bot")
		bot:PivotTo(CFrame.new(Vector3.new(28, 8, 0)))
		world:Advance(0.2)
		expect(world.workspace:GetAttribute("MatchPhase")).toBe("Ended")
		checkMusic()
		world:Advance(6.5, 0.1)
		expect(world.workspace:GetAttribute("MatchPhase")).toBe("Countdown")
		expect(p.Character ~= beforeRound).toBe(true)
		checkMusic()
		world:Advance(3.3, 0.1)
		expect(world.workspace:GetAttribute("MatchPhase")).toBe("Fighting")
		checkMusic()
	end)
end)
