local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local CharacterConfig = require(Shared:WaitForChild("CharacterConfig"))
local PoseConfig = require(Shared:WaitForChild("PoseConfig"))
local GameConfig = require(Shared:WaitForChild("GameConfig"))
local Rig = require(Shared:WaitForChild("Rig"))
local Theme = require(Shared:WaitForChild("UIThemeManifest"))
local SoundManifest = require(Shared:WaitForChild("SoundManifest"))
local Combat = require(Shared:WaitForChild("Combat"))
local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local LocalEvents = ReplicatedStorage:WaitForChild("LocalEvents")

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")
local existingScreen = playerGui:FindFirstChild("WrestleScreen")
if existingScreen then
	existingScreen:Destroy()
end

local screen = Instance.new("ScreenGui")
screen.Name = "WrestleScreen"
screen.ResetOnSpawn = false
screen.Enabled = true
screen.DisplayOrder = 20
screen.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
screen.IgnoreGuiInset = false
screen.DisplayOrder = 5
screen.ResetOnSpawn = false
screen.Parent = playerGui

-- UI and its dependencies run from PlayerScripts, whether or not a character has spawned.
local uiModule = script.Parent:WaitForChild("UI")
local UI = require(uiModule)

local S: any = {
	state = nil,
	mode = nil,
	draft = CharacterConfig.default(),
	slot = 1,
	joint = 3,
	pose = {},
	previewAngle = 0,
	busy = false,
	toastToken = 0,
	previewPitch = 0.08,
	previewZoom = 1,
	settings = { RopeSpringiness = 0.5, CageMatch = false },
}

local function copy(t: any): any
	if type(t) ~= "table" then
		return t
	end
	local result = {}
	for k, v in t do
		result[k] = copy(v)
	end
	return result
end

local H: any = {} -- HUD references
local E: any = {} -- editor references

-- HUD ----------------------------------------------------------------------
H.top = UI.frame(screen, {
	Name = "MatchBanner",
	AnchorPoint = Vector2.new(0.5, 0),
	Position = UDim2.new(0.5, 0, 0, 8),
	Size = UDim2.new(0.42, 0, 0, 62),
	BackgroundColor3 = Theme.Background,
})
UI.new("UISizeConstraint", { MinSize = Vector2.new(220, 62), MaxSize = Vector2.new(520, 62) }, H.top)
H.status = UI.label(H.top, Theme.Title, {
	Position = UDim2.fromOffset(8, 3),
	Size = UDim2.new(1, -16, 0, 32),
	Font = Theme.FontBold,
	TextSize = 21,
	TextXAlignment = Enum.TextXAlignment.Center,
})
H.sub = UI.label(H.top, "Loading your wrestler...", {
	Position = UDim2.fromOffset(8, 34),
	Size = UDim2.new(1, -16, 0, 23),
	TextSize = 13,
	TextColor3 = Theme.Muted,
	TextXAlignment = Enum.TextXAlignment.Center,
})

H.progress = UI.frame(screen, {
	Name = "Progress",
	Position = UDim2.fromOffset(10, 8),
	Size = UDim2.fromOffset(190, 82),
	BackgroundColor3 = Theme.Background,
})
H.progressText = UI.label(H.progress, "Wins: 0   Points: 0", {
	Position = UDim2.fromOffset(10, 4),
	Size = UDim2.new(1, -20, 0, 26),
	Font = Theme.FontBold,
	TextSize = 13,
})
H.healthBack = UI.frame(H.progress, {
	Position = UDim2.fromOffset(10, 36),
	Size = UDim2.new(1, -20, 0, 14),
	BackgroundColor3 = Theme.PanelLight,
})
H.health = UI.frame(H.healthBack, { Size = UDim2.fromScale(1, 1), BackgroundColor3 = Theme.Success })
H.role = UI.label(H.progress, "", {
	Position = UDim2.fromOffset(10, 53),
	Size = UDim2.new(1, -20, 0, 24),
	TextSize = 12,
	TextColor3 = Theme.Muted,
})

H.menu = UI.frame(screen, {
	Name = "Menu",
	AnchorPoint = Vector2.new(1, 0),
	Position = UDim2.new(1, -10, 0, 8),
	Size = UDim2.fromOffset(150, 82),
	BackgroundTransparency = 1,
})
H.menuLayout = UI.list(H.menu, 6)

H.toast = UI.label(screen, "", {
	AnchorPoint = Vector2.new(0.5, 0),
	Position = UDim2.new(0.5, 0, 0, 78),
	Size = UDim2.new(0.6, 0, 0, 34),
	BackgroundTransparency = 0.1,
	BackgroundColor3 = Theme.Background,
	TextXAlignment = Enum.TextXAlignment.Center,
	Visible = false,
	ZIndex = 20,
})
UI.round(H.toast)

local function toast(message: string)
	S.toastToken += 1
	local token = S.toastToken
	H.toast.Text = message
	H.toast.Visible = true
	task.delay(3.5, function()
		if S.toastToken == token then
			H.toast.Visible = false
		end
	end)
end

H.bottom = UI.frame(screen, {
	Name = "ActionBar",
	AnchorPoint = Vector2.new(0.5, 1),
	Position = UDim2.new(0.5, 0, 1, -10),
	Size = UDim2.new(1, -20, 0, 112),
	BackgroundTransparency = 1,
})
UI.new("UISizeConstraint", { MaxSize = Vector2.new(720, 112) }, H.bottom)

H.moves = UI.frame(H.bottom, {
	Name = "Moves",
	AnchorPoint = Vector2.new(0.5, 0),
	Position = UDim2.fromScale(0.5, 0),
	Size = UDim2.new(0.65, 0, 0, 40),
	BackgroundTransparency = 1,
})
H.poses = UI.frame(H.bottom, {
	Name = "Poses",
	Position = UDim2.fromOffset(0, 46),
	Size = UDim2.new(1, 0, 0, 66),
	BackgroundTransparency = 1,
})

local moveDefs = {
	{ "Shove", "Shove [Q]" },
	{ "Grab", "Grab / Throw [E]" },
	{ "Flop", "Flop [Space]" },
}
for i, def in moveDefs do
	UI.button(H.moves, def[2], {
		Name = def[1],
		Position = UDim2.new((i - 1) / 3, 3, 0, 0),
		Size = UDim2.new(1 / 3, -6, 1, 0),
		BackgroundColor3 = if def[1] == "Grab" then Theme.Danger else Theme.Panel,
	}, function()
		LocalEvents.ActionButton:Fire(def[1])
	end)
end

H.poseButtons = {}
for i = 1, #PoseConfig.Poses do
	H.poseButtons[i] = UI.button(H.poses, tostring(i), {
		Name = "Pose" .. i,
		Position = UDim2.new((i - 1) / 6, 3, 0, 0),
		Size = UDim2.new(1 / 6, -6, 1, 0),
		TextSize = 13,
	}, function()
		LocalEvents.PoseButton:Fire(i)
	end)
end

H.help = UI.label(screen, "Move: WASD / arrow keys / left stick     Poses: 1-6     Gamepad: D-pad, L1, R1", {
	AnchorPoint = Vector2.new(0.5, 1),
	Position = UDim2.new(0.5, 0, 1, -125),
	Size = UDim2.new(1, -20, 0, 22),
	TextSize = 12,
	TextXAlignment = Enum.TextXAlignment.Center,
	TextStrokeTransparency = 0.5,
})

-- Touch joystick
if UserInputService.TouchEnabled then
	local base = UI.frame(screen, {
		Name = "TouchJoystick",
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, 16, 1, -132),
		Size = UDim2.fromOffset(110, 110),
		BackgroundColor3 = Theme.Background,
		BackgroundTransparency = 0.25,
	})
	UI.new("UICorner", { CornerRadius = UDim.new(1, 0) }, base)
	local knob = UI.frame(base, {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(46, 46),
		BackgroundColor3 = Theme.Accent,
		ZIndex = 2,
	})
	UI.new("UICorner", { CornerRadius = UDim.new(1, 0) }, knob)
	local touchInput: InputObject? = nil
	local function moveTouch(position: Vector3)
		local center = base.AbsolutePosition + base.AbsoluteSize / 2
		local delta = Vector2.new(position.X - center.X, position.Y - center.Y)
		local radius = base.AbsoluteSize.X / 2
		if delta.Magnitude > radius then
			delta = delta.Unit * radius
		end
		knob.Position = UDim2.new(0.5, delta.X, 0.5, delta.Y)
		player:SetAttribute("TouchMove", Vector3.new(delta.X / radius, 0, delta.Y / radius))
	end
	base.InputBegan:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.Touch and not touchInput then
			touchInput = input
			moveTouch(input.Position)
		end
	end)
	UserInputService.InputChanged:Connect(function(input)
		if input == touchInput then
			moveTouch(input.Position)
		end
	end)
	UserInputService.InputEnded:Connect(function(input)
		if input == touchInput then
			touchInput = nil
			knob.Position = UDim2.fromScale(0.5, 0.5)
			player:SetAttribute("TouchMove", Vector3.zero)
		end
	end)
	H.joystick = base
end

-- Editor -------------------------------------------------------------------
E.panel = UI.frame(screen, {
	Name = "Editor",
	AnchorPoint = Vector2.new(0.5, 0.5),
	Position = UDim2.fromScale(0.5, 0.5),
	Size = UDim2.new(1, -20, 1, -20),
	BackgroundColor3 = Theme.Background,
	Visible = false,
	ZIndex = 10,
})
UI.new("UISizeConstraint", { MaxSize = Vector2.new(900, 620) }, E.panel)
E.title = UI.label(E.panel, "", {
	Position = UDim2.fromOffset(16, 8),
	Size = UDim2.new(1, -260, 0, 38),
	Font = Theme.FontBold,
	TextSize = 23,
})
E.switch = UI.button(E.panel, "Poses", {
	AnchorPoint = Vector2.new(1, 0),
	Position = UDim2.new(1, -124, 0, 10),
	Size = UDim2.fromOffset(120, 36),
}, function()
	if S.mode == "Character" then
		E.open("Poses")
	else
		E.open("Character")
	end
end)
E.closeButton = UI.button(E.panel, "Close", {
	AnchorPoint = Vector2.new(1, 0),
	Position = UDim2.new(1, -12, 0, 10),
	Size = UDim2.fromOffset(100, 36),
	BackgroundColor3 = Theme.Danger,
	ZIndex = 12,
}, function()
	E.close()
end)

E.controls = UI.scroll(E.panel, {
	Name = "Controls",
	Position = UDim2.fromOffset(12, 56),
	Size = UDim2.new(0.55, -18, 1, -120),
})
E.viewport = UI.new("ViewportFrame", {
	Name = "Preview",
	Position = UDim2.new(0.55, 0, 0, 56),
	Size = UDim2.new(0.45, -12, 1, -164),
	BackgroundColor3 = Theme.PreviewBackground,
	Ambient = Theme.PreviewAmbient,
	LightColor = Theme.PreviewLight,
	LightDirection = Theme.PreviewDirection,
}, E.panel)
UI.round(E.viewport)
E.camera = UI.new("Camera", { FieldOfView = 40 }, E.viewport)
E.viewport.CurrentCamera = E.camera

local rotateRow = UI.frame(E.panel, {
	Position = UDim2.new(0.55, 0, 1, -102),
	Size = UDim2.new(0.45, -12, 0, 34),
	BackgroundTransparency = 1,
})
UI.button(rotateRow, "Turn left", { Size = UDim2.new(0.5, -3, 1, 0), BackgroundColor3 = Theme.PanelLight }, function()
	S.previewAngle -= math.pi / 4
	E.refreshPreview()
end)
UI.button(rotateRow, "Turn right", {
	Position = UDim2.new(0.5, 3, 0, 0),
	Size = UDim2.new(0.5, -3, 1, 0),
	BackgroundColor3 = Theme.PanelLight,
}, function()
	S.previewAngle += math.pi / 4
	E.refreshPreview()
end)

E.footer = UI.frame(E.panel, {
	Position = UDim2.new(0, 12, 1, -56),
	Size = UDim2.new(1, -24, 0, 44),
	BackgroundTransparency = 1,
})
E.message = UI.label(E.footer, "", { Size = UDim2.new(0.4, -8, 1, 0), TextSize = 12, TextColor3 = Theme.Muted })
E.reset = UI.button(E.footer, "Reset", {
	Position = UDim2.fromScale(0.34, 0),
	Size = UDim2.new(0.2, -6, 1, 0),
	BackgroundColor3 = Theme.PanelLight,
}, function()
	E.doReset()
end)
E.test = UI.button(E.footer, "Test", {
	Position = UDim2.fromScale(0.54, 0),
	Size = UDim2.new(0.2, -6, 1, 0),
	BackgroundColor3 = Theme.Primary,
}, function()
	E.doTest()
end)
E.save = UI.button(E.footer, "Apply", {
	Position = UDim2.fromScale(0.74, 0),
	Size = UDim2.new(0.26, 0, 1, 0),
	BackgroundColor3 = Theme.Accent,
	TextColor3 = Theme.AccentText,
	TextSize = 16,
}, function()
	E.doSave()
end)
E.fight = UI.button(E.footer, "Ready / Fight!", {
	Name = "ReadyFight",
	Position = UDim2.fromScale(0.76, 0),
	Size = UDim2.fromScale(0.24, 1),
	BackgroundColor3 = Theme.Success,
	TextSize = 16,
}, function()
	E.fightNow()
end)
function E.refreshPreview()
	if E.model then
		E.model:Destroy()
		E.model = nil
	end
	local character = if S.mode == "Character" then S.draft else (S.state and S.state.character or S.draft)
	local angles = if S.mode == "Poses" then S.pose else PoseConfig.Idle
	local model, desc = Rig.createVisual(character, CFrame.identity, angles, true)
	model.Parent = E.viewport
	E.model = model

	local box, size = model:GetBoundingBox()
	local radius = math.max(size.X, size.Y, size.Z, desc.height * 0.7)
	local aspectViewport = E.viewport.AbsoluteSize
	local aspect = if aspectViewport.Y > 0 then aspectViewport.X / aspectViewport.Y else 1
	local distance = radius * 1.65 / math.min(1, math.max(0.3, aspect))
	local pitch = math.clamp(S.previewPitch, math.rad(-10), math.rad(70))
	local dir = CFrame.Angles(0, S.previewAngle, 0) * CFrame.Angles(pitch, 0, 0) * Vector3.new(0, 0, -1)
	E.camera.CFrame = CFrame.lookAt(box.Position + dir.Unit * distance * S.previewZoom, box.Position)
end

local function section(text: string, order: number)
	return UI.label(E.controls, text, {
		LayoutOrder = order,
		Size = UDim2.new(1, 0, 0, 30),
		Font = Theme.FontBold,
		TextSize = 16,
		TextColor3 = Theme.Accent,
	})
end

local function cycle(text: string, value: string, order: number, change: (number) -> ())
	local row = UI.frame(E.controls, { Size = UDim2.new(1, 0, 0, 40), LayoutOrder = order })
	UI.label(row, text, { Position = UDim2.fromOffset(10, 0), Size = UDim2.new(0.34, -10, 1, 0), TextSize = 13 })
	local b: TextButton
	b = UI.button(row, value .. "  >", {
		Position = UDim2.new(0.34, 0, 0, 4),
		Size = UDim2.new(0.66, -5, 1, -8),
		BackgroundColor3 = Theme.PanelLight,
		TextSize = 13,
	}, function()
		change(1)
	end)
	return b
end

function E.characterControls()
	UI.clear(E.controls)
	local order = 0
	local function nextOrder(): number
		order += 1
		return order
	end
	section("Body shape", nextOrder())
	for _, s in CharacterConfig.Sliders do
		UI.slider(E.controls, s.label, s.min, s.max, s.step, S.draft.body[s.key], nextOrder(), function(v)
			S.draft.body[s.key] = v
			E.refreshPreview()
		end, if s.min < 0 then "%+.2f" else "%.2f")
	end

	section("Clothing and accessories", nextOrder())
	local cos = S.draft.cosmetics
	local outfitButton: TextButton
	outfitButton = cycle("Outfit", CharacterConfig.Outfits[cos.outfit], nextOrder(), function()
		cos.outfit = cos.outfit % #CharacterConfig.Outfits + 1
		outfitButton.Text = CharacterConfig.Outfits[cos.outfit] .. "  >"
		E.refreshPreview()
	end)
	local accessoryButton: TextButton
	accessoryButton = cycle("Accessory", CharacterConfig.Accessories[cos.accessory], nextOrder(), function()
		cos.accessory = cos.accessory % #CharacterConfig.Accessories + 1
		accessoryButton.Text = CharacterConfig.Accessories[cos.accessory] .. "  >"
		E.refreshPreview()
	end)

	for _, entry in
		{
			{ key = "skin", label = "Skin color" },
			{ key = "outfitColor", label = "Outfit color" },
			{ key = "accentColor", label = "Accent color" },
		}
	do
		local row = UI.frame(E.controls, { Size = UDim2.new(1, 0, 0, 86), LayoutOrder = nextOrder() })
		local title = UI.label(row, entry.label .. ": " .. CharacterConfig.Palette[cos[entry.key]].name, {
			Position = UDim2.fromOffset(10, 2),
			Size = UDim2.new(1, -20, 0, 22),
			TextSize = 13,
		})
		local swatches = {}
		local function refresh()
			title.Text = entry.label .. ": " .. CharacterConfig.Palette[cos[entry.key]].name
			for i, sw in swatches do
				sw.stroke.Enabled = cos[entry.key] == i
			end
		end
		for i, color in CharacterConfig.Palette do
			local col = (i - 1) % 5
			local line = math.floor((i - 1) / 5)
			local b = UI.button(row, "", {
				Name = entry.key .. color.name,
				Position = UDim2.new(col / 5, 5, 0, 27 + line * 28),
				Size = UDim2.new(1 / 5, -10, 0, 23),
				BackgroundColor3 = color.color,
			}, function()
				cos[entry.key] = i
				refresh()
				E.refreshPreview()
			end)
			local stroke = UI.new("UIStroke", {
				Color = Theme.Text,
				Thickness = 3,
				ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
			}, b)
			swatches[i] = { button = b, stroke = stroke }
		end
		refresh()
	end
end

local jointLabels: { [string]: string } = {
	Waist = "Waist",
	Neck = "Head and neck",
	LeftShoulder = "Left shoulder",
	LeftElbow = "Left elbow",
	LeftWrist = "Left wrist",
	RightShoulder = "Right shoulder",
	RightElbow = "Right elbow",
	RightWrist = "Right wrist",
	LeftHip = "Left hip",
	LeftKnee = "Left knee",
	LeftAnkle = "Left ankle",
	RightHip = "Right hip",
	RightKnee = "Right knee",
	RightAnkle = "Right ankle",
}

local function unlocked(slot: number): boolean
	return S.state ~= nil and S.state.unlocked[tostring(slot)] == true
end

function E.selectSlot(slot: number)
	S.slot = slot
	if unlocked(slot) then
		local saved = S.state.poses[tostring(slot)]
		S.pose = PoseConfig.sanitizeJoints(saved)
		S.moveSpeed = Combat.sanitizeSpeed(saved and saved.speed)
	else
		S.pose = PoseConfig.sanitizeJoints(PoseConfig.Poses[slot].joints)
		S.moveSpeed = Combat.SpeedDefault
	end
	E.poseControls()
	E.refreshPreview()
end

function E.posePayload()
	local payload = copy(S.pose)
	payload.speed = S.moveSpeed or Combat.SpeedDefault
	return payload
end

function E.mirror()
	local result = {}
	for _, j in PoseConfig.Joints do
		local source = j.name
		if string.sub(j.name, 1, 4) == "Left" then
			source = "Right" .. string.sub(j.name, 5)
		elseif string.sub(j.name, 1, 5) == "Right" then
			source = "Left" .. string.sub(j.name, 6)
		end
		local a = S.pose[source] or { 0, 0, 0 }
		result[j.name] = { a[1], -a[2], -a[3] }
	end
	S.pose = PoseConfig.sanitizeJoints(result)
	E.poseControls()
	E.refreshPreview()
end

function E.poseControls()
	UI.clear(E.controls)
	local order = 0
	local function nextOrder(): number
		order += 1
		return order
	end
	section("Choose a pose button", nextOrder())
	local grid = UI.frame(E.controls, {
		Size = UDim2.new(1, 0, 0, 92),
		LayoutOrder = nextOrder(),
		BackgroundTransparency = 1,
	})
	for i, def in PoseConfig.Poses do
		local col = (i - 1) % 3
		local line = math.floor((i - 1) / 3)
		UI.button(grid, tostring(i) .. ". " .. (if unlocked(i) then def.name else def.name .. " (locked)"), {
			Position = UDim2.new(col / 3, 2, 0, line * 46),
			Size = UDim2.new(1 / 3, -4, 0, 42),
			BackgroundColor3 = if S.slot == i
				then Theme.Primary
				elseif unlocked(i) then Theme.PanelLight
				else Theme.Locked,
			TextSize = 12,
		}, function()
			E.selectSlot(i)
		end)
	end

	local def = PoseConfig.Poses[S.slot]
	local canEdit = unlocked(S.slot)
	E.save.Visible = canEdit
	E.reset.Visible = canEdit
	if not canEdit then
		UI.label(
			E.controls,
			string.format(
				"%s unlocks after %d win%s or %d points. You have %d wins and %d points. Win rounds or knock opponents out to earn progress.",
				def.name,
				def.wins,
				if def.wins == 1 then "" else "s",
				def.points,
				S.state.wins,
				S.state.points
			),
			{ LayoutOrder = nextOrder(), Size = UDim2.new(1, 0, 0, 100), TextSize = 15 }
		)
		return
	end

	E.save.Text = "Save"
	section("Choose a body part", nextOrder())
	local list = UI.frame(E.controls, {
		Size = UDim2.new(1, 0, 0, 7 * 34),
		LayoutOrder = nextOrder(),
		BackgroundTransparency = 1,
	})
	for i, j in PoseConfig.Joints do
		local col = (i - 1) % 2
		local line = math.floor((i - 1) / 2)
		UI.button(list, jointLabels[j.name], {
			Position = UDim2.new(col / 2, 2, 0, line * 34),
			Size = UDim2.new(0.5, -4, 0, 30),
			BackgroundColor3 = if S.joint == i then Theme.Primary else Theme.PanelLight,
			TextSize = 13,
		}, function()
			S.joint = i
			E.poseControls()
		end)
	end
	local joint = PoseConfig.Joints[S.joint]
	section("Rotate " .. jointLabels[joint.name], nextOrder())

	local axes = if joint.hinge then { 1 } else { 1, 2, 3 }
	local axisNames = { "Forward / back", "Twist", "Side to side" }
	local sliders: any = {}
	for _, axis in axes do
		local limit = if axis == 2 then (joint.twist or 70) else joint.limit
		sliders[axis] = UI.slider(
			E.controls,
			axisNames[axis],
			-limit,
			limit,
			5,
			S.pose[joint.name][axis],
			nextOrder(),
			function(v)
				S.pose[joint.name][axis] = v
				S.pose = PoseConfig.sanitizeJoints(S.pose)
				for otherAxis, slider in sliders do
					if otherAxis ~= axis then
						slider.set(S.pose[joint.name][otherAxis])
					end
				end
				E.refreshPreview()
			end,
			"%d°"
		)
	end

	local tools =
		UI.frame(E.controls, { Size = UDim2.new(1, 0, 0, 36), LayoutOrder = nextOrder(), BackgroundTransparency = 1 })
	UI.button(
		tools,
		"Reset this joint",
		{ Size = UDim2.new(0.5, -3, 1, 0), BackgroundColor3 = Theme.PanelLight, TextSize = 13 },
		function()
			S.pose[joint.name] = { 0, 0, 0 }
			E.poseControls()
			E.refreshPreview()
		end
	)
	UI.button(tools, "Mirror whole pose", {
		Position = UDim2.new(0.5, 3, 0, 0),
		Size = UDim2.new(0.5, -3, 1, 0),
		BackgroundColor3 = Theme.PanelLight,
		TextSize = 13,
	}, E.mirror)

	section("Move speed", nextOrder())
	UI.slider(
		E.controls,
		"Move speed (fast = slower recovery)",
		Combat.SpeedMin,
		Combat.SpeedMax,
		0.05,
		S.moveSpeed or Combat.SpeedDefault,
		nextOrder(),
		function(v)
			S.moveSpeed = v
		end,
		"%.2fx"
	)

	section("Copy this pose to another button", nextOrder())
	local copies =
		UI.frame(E.controls, { Size = UDim2.new(1, 0, 0, 38), LayoutOrder = nextOrder(), BackgroundTransparency = 1 })
	for i = 1, #PoseConfig.Poses do
		if i ~= S.slot and unlocked(i) then
			UI.button(copies, tostring(i), {
				Position = UDim2.new((i - 1) / 6, 2, 0, 0),
				Size = UDim2.new(1 / 6, -4, 1, 0),
				BackgroundColor3 = Theme.PanelLight,
			}, function()
				E.request("SavePose", i, E.posePayload())
			end)
		end
	end
	local description = if def.attack
		then "This button also attacks nearby opponents."
		else "This button performs a victory-style pose."
	UI.label(E.controls, description .. " Saving replaces the pose on that button.", {
		LayoutOrder = nextOrder(),
		Size = UDim2.new(1, 0, 0, 42),
		TextSize = 12,
		TextColor3 = Theme.Muted,
	})
end

function E.request(command: string, a: any, b: any): boolean
	if S.busy then
		return false
	end
	S.busy = true
	local ok, result = pcall(function()
		return Remotes.Request:InvokeServer(command, a, b)
	end)
	S.busy = false
	if not ok or type(result) ~= "table" then
		E.message.Text = "Couldn't reach the server. Try again."
		return false
	end
	if result.state then
		H.setState(result.state)
	end
	E.message.Text = result.message or (if result.ok then "Saved." else "Something went wrong.")
	if not result.ok then
		SoundManifest.play("Error")
	end
	return result.ok == true
end

function E.doSave()
	if not S.state then
		E.message.Text = "Your wrestler is still loading. Try again in a moment."
		return
	end
	if S.mode == "Character" then
		if E.request("SaveCharacter", S.draft) then
			toast(E.message.Text)
			E.close()
			if player:GetAttribute("IsSettingsHost") ~= false then
				E.openSettings()
			end
		end
	elseif S.mode == "Poses" and unlocked(S.slot) then
		if E.request("SavePose", S.slot, E.posePayload()) then
			toast(E.message.Text)
		end
	end
end

function E.doReset()
	if S.mode == "Character" then
		S.draft = CharacterConfig.default()
		E.characterControls()
		E.refreshPreview()
		E.message.Text = "Default shape restored. Press Apply to use it."
	elseif S.mode == "Poses" and unlocked(S.slot) then
		if E.request("ResetPose", S.slot) then
			E.selectSlot(S.slot)
		end
	end
end

local function tellLobby(command: string, value: any)
	ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("Lobby"):FireServer(command, value)
end

function E.close()
	if not S.state then
		S.closedBeforeLoad = true
	end
	S.mode = nil
	E.panel.Visible = false
	if E.settingsPanel then
		E.settingsPanel.Visible = false
	end
	player:SetAttribute("EditingWrestler", false)
	tellLobby("Editing", false)
	if E.model then
		E.model:Destroy()
		E.model = nil
	end
end

function E.open(mode: string)
	if not S.state and mode ~= "Character" then
		toast("Your wrestler is still loading.")
		return
	end
	S.mode = mode
	S.draft = copy(if S.state then S.state.character else S.draft)
	player:SetAttribute("EditingWrestler", true)
	tellLobby("Editing", true)
	E.panel.Visible = true
	if E.settingsPanel then
		E.settingsPanel.Visible = false
	end
	E.message.Text = "Rounds pause while this window is open. Close or Escape goes back."
	E.controls.CanvasPosition = Vector2.zero
	SoundManifest.play("Open")
	if mode == "Character" then
		E.title.Text = Theme.Title .. " - Create your wrestler"
		E.switch.Text = "Pose editor"
		E.save.Text = "Apply character"
		E.save.Visible = true
		E.test.Visible = false
		E.fight.Visible = player:GetAttribute("InMatch") ~= true
		E.message.Size = UDim2.new(0.28, -8, 1, 0)
		E.reset.Position = UDim2.fromScale(0.28, 0)
		E.reset.Size = UDim2.new(0.2, -6, 1, 0)
		E.save.Position = UDim2.fromScale(0.48, 0)
		E.save.Size = UDim2.new(0.28, -6, 1, 0)
		E.reset.Visible = true
		E.reset.Text = "Reset character"
		E.characterControls()
		E.refreshPreview()
	else
		E.title.Text = "Pose editor"
		E.switch.Text = "Character"
		E.test.Visible = true
		E.fight.Visible = false
		E.message.Size = UDim2.new(0.34, -8, 1, 0)
		E.reset.Position = UDim2.fromScale(0.34, 0)
		E.reset.Size = UDim2.new(0.2, -6, 1, 0)
		E.save.Position = UDim2.fromScale(0.74, 0)
		E.save.Size = UDim2.new(0.26, 0, 1, 0)
		E.reset.Text = "Reset pose"
		if not unlocked(S.slot) then
			S.slot = 1
		end
		E.selectSlot(S.slot)
	end
end

UI.button(H.menu, "Edit wrestler", { LayoutOrder = 1, Size = UDim2.new(1, 0, 0, 38) }, function()
	E.open("Character")
end)
UI.button(H.menu, "Edit poses", { LayoutOrder = 2, Size = UDim2.new(1, 0, 0, 38) }, function()
	E.open("Poses")
end)
H.ready = UI.button(H.menu, "Ready", {
	LayoutOrder = 3,
	Size = UDim2.new(1, 0, 0, 38),
	BackgroundColor3 = Theme.Success,
}, function()
	E.readyUp()
end)
H.settingsButton = UI.button(H.menu, "Match settings", {
	LayoutOrder = 4,
	Size = UDim2.new(1, 0, 0, 38),
	BackgroundColor3 = Theme.PanelLight,
}, function()
	E.openSettings()
end)
H.menu.Size = UDim2.fromOffset(150, 170)

function E.doTest()
	if S.mode ~= "Poses" then
		E.refreshPreview()
		E.message.Text = "Preview updated."
		return
	end
	E.refreshPreview()
	E.request("TestPose", S.slot, E.posePayload())
end

function E.fightNow()
	if not S.state then
		toast("Your wrestler is still loading. Try again in a moment.")
		return
	end
	if S.mode == "Character" and E.panel.Visible then
		if not E.request("SaveCharacter", S.draft) then
			return
		end
	end
	E.readyUp()
end

function E.readyUp()
	if not S.state then
		toast("Your wrestler is still loading. Try again in a moment.")
		return
	end
	if E.panel.Visible then
		E.close()
	end
	if E.settingsPanel then
		E.settingsPanel.Visible = false
	end
	tellLobby("Ready", true)
	toast("Ready! Waiting for the match.")
end

E.settingsPanel = UI.frame(screen, {
	Name = "MatchSettings",
	AnchorPoint = Vector2.new(0.5, 0.5),
	Position = UDim2.fromScale(0.5, 0.5),
	Size = UDim2.fromOffset(460, 340),
	BackgroundColor3 = Theme.Background,
	Visible = false,
	ZIndex = 15,
})
UI.label(E.settingsPanel, "Match settings", {
	Position = UDim2.fromOffset(16, 10),
	Size = UDim2.new(1, -130, 0, 36),
	Font = Theme.FontBold,
	TextSize = 22,
})
UI.button(E.settingsPanel, "Close", {
	AnchorPoint = Vector2.new(1, 0),
	Position = UDim2.new(1, -12, 0, 10),
	Size = UDim2.fromOffset(100, 36),
	BackgroundColor3 = Theme.Danger,
}, function()
	E.closeSettings()
end)
E.settingsBody = UI.scroll(E.settingsPanel, {
	Position = UDim2.fromOffset(12, 56),
	Size = UDim2.new(1, -24, 1, -116),
})
E.settingsMessage = UI.label(E.settingsPanel, "", {
	Position = UDim2.new(0, 16, 1, -52),
	Size = UDim2.new(0.45, 0, 0, 40),
	TextSize = 13,
	TextColor3 = Theme.Muted,
})
UI.button(E.settingsPanel, "Save settings", {
	AnchorPoint = Vector2.new(1, 1),
	Position = UDim2.new(1, -130, 1, -12),
	Size = UDim2.fromOffset(120, 36),
	BackgroundColor3 = Theme.Accent,
	TextColor3 = Theme.AccentText,
}, function()
	tellLobby("Settings", S.settings)
	E.settingsMessage.Text = "Settings sent."
end)
UI.button(E.settingsPanel, "Ready", {
	AnchorPoint = Vector2.new(1, 1),
	Position = UDim2.new(1, -12, 1, -12),
	Size = UDim2.fromOffset(108, 36),
	BackgroundColor3 = Theme.Success,
}, function()
	tellLobby("Settings", S.settings)
	E.closeSettings()
	E.readyUp()
end)

function E.closeSettings()
	if E.settingsPanel then
		E.settingsPanel.Visible = false
	end
	if not E.panel.Visible then
		player:SetAttribute("EditingWrestler", false)
		tellLobby("Editing", false)
	end
end

function E.openSettings()
	if E.panel.Visible then
		E.panel.Visible = false
		S.mode = nil
	end
	S.settings = {
		RopeSpringiness = workspace:GetAttribute("RopeSpringiness") or 0.5,
		CageMatch = workspace:GetAttribute("CageMatch") == true,
	}
	player:SetAttribute("EditingWrestler", true)
	tellLobby("Editing", true)
	E.settingsPanel.Visible = true
	UI.clear(E.settingsBody)
	local MatchSettings = require(Shared:WaitForChild("MatchSettings"))
	local order = 0
	for _, def in MatchSettings.Defs do
		order += 1
		if def.kind == "slider" then
			UI.slider(E.settingsBody, def.label, def.min, def.max, def.step, S.settings[def.key], order, function(v)
				S.settings[def.key] = v
			end, "%.2f")
		elseif def.kind == "toggle" then
			local b
			b = UI.button(E.settingsBody, def.label .. ": " .. (if S.settings[def.key] then "On" else "Off"), {
				LayoutOrder = order,
				Size = UDim2.new(1, 0, 0, 40),
				BackgroundColor3 = if S.settings[def.key] then Theme.Success else Theme.PanelLight,
			}, function()
				S.settings[def.key] = not S.settings[def.key]
				b.Text = def.label .. ": " .. (if S.settings[def.key] then "On" else "Off")
				b.BackgroundColor3 = if S.settings[def.key] then Theme.Success else Theme.PanelLight
			end)
		end
	end
	local host = player:GetAttribute("IsSettingsHost")
	E.settingsMessage.Text = if host == false
		then "Only the host can change these."
		else "You are the host. Changes apply at the next match start."
end

UserInputService.InputBegan:Connect(function(input, _processed)
	if input.KeyCode == Enum.KeyCode.Escape then
		if E.settingsPanel and E.settingsPanel.Visible then
			E.closeSettings()
		elseif E.panel.Visible then
			E.close()
		end
	end
end)

local previewOrbit = false
E.viewport.InputBegan:Connect(function(input)
	if input.UserInputType == Enum.UserInputType.MouseButton3 then
		previewOrbit = true
		UserInputService.MouseBehavior = Enum.MouseBehavior.LockCurrentPosition
	end
end)
UserInputService.InputChanged:Connect(function(input)
	if previewOrbit and E.panel.Visible and input.UserInputType == Enum.UserInputType.MouseMovement then
		S.previewAngle -= input.Delta.X * 0.01
		S.previewPitch = math.clamp(S.previewPitch + input.Delta.Y * 0.008, math.rad(-10), math.rad(70))
		E.refreshPreview()
	elseif E.panel.Visible and input.UserInputType == Enum.UserInputType.MouseWheel then
		local over = input.Position
		local pos = E.viewport.AbsolutePosition
		local size = E.viewport.AbsoluteSize
		if over.X >= pos.X and over.X <= pos.X + size.X and over.Y >= pos.Y and over.Y <= pos.Y + size.Y then
			S.previewZoom = math.clamp(S.previewZoom - input.Position.Z * 0.1, 0.6, 1.8)
			E.refreshPreview()
		end
	end
end)
UserInputService.InputEnded:Connect(function(input)
	if input.UserInputType == Enum.UserInputType.MouseButton3 and previewOrbit then
		previewOrbit = false
		if not player:GetAttribute("OrbitingCamera") then
			UserInputService.MouseBehavior = Enum.MouseBehavior.Default
		end
	end
end)

E.viewport.InputBegan:Connect(function(input)
	if input.UserInputType ~= Enum.UserInputType.MouseButton1 or S.mode ~= "Poses" or not E.model then
		return
	end
	local cam = E.camera
	local rel =
		Vector2.new(input.Position.X - E.viewport.AbsolutePosition.X, input.Position.Y - E.viewport.AbsolutePosition.Y)
	local ray = cam:ViewportPointToRay(rel.X, rel.Y)
	local best, bestDist = nil, 1e9
	for _, part in E.model:GetChildren() do
		if part:IsA("BasePart") and not part:GetAttribute("Cosmetic") then
			local localPos = part.CFrame:PointToObjectSpace(ray.Origin)
			local localDir = part.CFrame:VectorToObjectSpace(ray.Direction)
			local half = part.Size / 2
			local tmin, tmax = -1e9, 1e9
			local hit = true
			for _, axis in { "X", "Y", "Z" } do
				local o = localPos[axis]
				local d = localDir[axis]
				local h = half[axis]
				if math.abs(d) < 1e-6 then
					if o < -h or o > h then
						hit = false
					end
				else
					local t1 = (-h - o) / d
					local t2 = (h - o) / d
					if t1 > t2 then
						t1, t2 = t2, t1
					end
					tmin = math.max(tmin, t1)
					tmax = math.min(tmax, t2)
					if tmin > tmax then
						hit = false
					end
				end
			end
			if hit and tmin < bestDist and tmax >= 0 then
				bestDist = tmin
				best = part.Name
			end
		end
	end
	if best then
		for i, j in PoseConfig.Joints do
			if j.child == best then
				S.joint = i
				break
			elseif j.parent == best then
				S.joint = i
			end
		end
		E.poseControls()
	end
end)

function H.setState(state: any)
	if type(state) ~= "table" then
		return
	end
	local first = S.state == nil
	S.state = state
	H.progressText.Text = string.format("Wins: %d    Points: %d", state.wins, state.points)
	for i, def in PoseConfig.Poses do
		local b = H.poseButtons[i]
		if unlocked(i) then
			b.Text = tostring(i) .. "\n" .. def.name
			b.BackgroundColor3 = if def.attack then Theme.Primary else Theme.Panel
		else
			b.Text = string.format("%d. Locked\n%d wins / %d pts", i, def.wins, def.points)
			b.BackgroundColor3 = Theme.Locked
		end
	end
	if first then
		local changedDefault = false
		if S.mode == "Character" then
			local default = CharacterConfig.default()
			for key, value in default.body do
				if S.draft.body[key] ~= value then
					changedDefault = true
				end
			end
			for key, value in default.cosmetics do
				if S.draft.cosmetics[key] ~= value then
					changedDefault = true
				end
			end
		end
		if S.closedBeforeLoad or (E.settingsPanel and E.settingsPanel.Visible) then
			-- Respect the player's choice to close the initial creator while loading.
			if S.closedBeforeLoad and not E.panel.Visible and not (E.settingsPanel and E.settingsPanel.Visible) then
				tellLobby("Editing", false)
			end
		else
			local earlyDraft = copy(S.draft)
			E.open("Character")
			if changedDefault and not state.created then
				S.draft = earlyDraft
				E.characterControls()
				E.refreshPreview()
			end
		end
	end
end

Remotes.StateSync.OnClientEvent:Connect(H.setState)
Remotes.Notify.OnClientEvent:Connect(function(message)
	if type(message) == "string" then
		toast(message)
		if string.find(message, "New pose unlocked", 1, true) then
			SoundManifest.play("Unlock")
		end
	end
end)

-- Compact layout for small screens: put side panels below the banner.
local function layout()
	local camera = workspace.CurrentCamera
	local width = if camera then camera.ViewportSize.X else 1024
	if width < 760 then
		H.progress.Position = UDim2.fromOffset(8, 76)
		H.progress.Size = UDim2.fromOffset(150, 76)
		H.menu.Position = UDim2.new(1, -8, 0, 76)
		H.menu.Size = UDim2.fromOffset(120, 170)
		H.toast.Position = UDim2.new(0.5, 0, 0, 158)
		H.toast.Size = UDim2.new(0.9, 0, 0, 34)
	else
		H.progress.Position = UDim2.fromOffset(10, 8)
		H.progress.Size = UDim2.fromOffset(190, 82)
		H.menu.Position = UDim2.new(1, -10, 0, 8)
		H.menu.Size = UDim2.fromOffset(150, 170)
		H.toast.Position = UDim2.new(0.5, 0, 0, 78)
		H.toast.Size = UDim2.new(0.6, 0, 0, 34)
	end
end
layout()
if workspace.CurrentCamera then
	workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize"):Connect(layout)
end

-- Lobby instructions are visible before any wrestler spawns.
H.lobby = UI.frame(screen, {
	Name = "LobbyPanel",
	AnchorPoint = Vector2.new(0.5, 0.5),
	Position = UDim2.fromScale(0.5, 0.5),
	Size = UDim2.new(0.86, 0, 0, 286),
	BackgroundColor3 = Theme.Background,
	BackgroundTransparency = 0.08,
	Active = false,
	Visible = false,
	ZIndex = 4,
})
UI.new("UISizeConstraint", { MaxSize = Vector2.new(520, 286) }, H.lobby)
UI.label(H.lobby, Theme.Title, {
	Position = UDim2.fromOffset(16, 12),
	Size = UDim2.new(1, -32, 0, 44),
	Font = Theme.FontBold,
	TextSize = 30,
	TextColor3 = Theme.Accent,
	TextXAlignment = Enum.TextXAlignment.Center,
})
UI.label(
	H.lobby,
	"Create your wrestler and design poses, then press Ready / Fight!\n\n"
		.. "Play against Bouncy Bot or other ready players. Knock rivals out or launch them over the top rope to win.\n\n"
		.. "Move with WASD, use 1-6 for poses, Q to shove, and E to grab and throw.",
	{
		Position = UDim2.fromOffset(16, 62),
		Size = UDim2.new(1, -32, 0, 150),
		TextSize = 15,
		TextXAlignment = Enum.TextXAlignment.Center,
	}
)
H.lobbyFight = UI.button(H.lobby, "Ready / Fight!", {
	Name = "ReadyFight",
	AnchorPoint = Vector2.new(0.5, 1),
	Position = UDim2.new(0.5, 0, 1, -14),
	Size = UDim2.new(0.6, 0, 0, 46),
	BackgroundColor3 = Theme.Success,
	TextSize = 18,
}, function()
	E.fightNow()
end)

local function updateLobby()
	local phase = workspace:GetAttribute("MatchPhase") or "Waiting"
	local inMatch = player:GetAttribute("InMatch") == true
	local isReady = player:GetAttribute("Ready") == true
	H.lobby.Visible = not E.panel.Visible
		and not E.settingsPanel.Visible
		and not inMatch
		and (phase == "Waiting" or not isReady)
	H.lobbyFight.Text = if isReady then "Ready / Fight! (waiting)" else "Ready / Fight!"
	H.bottom.Visible = inMatch and not E.panel.Visible and not E.settingsPanel.Visible
end

local heartbeat: RBXScriptConnection? = nil
heartbeat = RunService.Heartbeat:Connect(function()
	if screen.Parent == nil then
		if heartbeat then
			heartbeat:Disconnect()
		end
		return
	end
	local phase = workspace:GetAttribute("MatchPhase") or "Waiting"
	local status = workspace:GetAttribute("MatchStatus") or Theme.Title
	local ends = workspace:GetAttribute("MatchEndsAt") or 0
	local remaining = math.max(0, math.ceil(ends - workspace:GetServerTimeNow()))
	H.status.Text = status
	if phase == "Countdown" then
		H.sub.Text = "Starting in " .. remaining
	elseif phase == "Fighting" then
		H.sub.Text = string.format(
			"%d:%02d  |  Knock out or throw rivals out of the ring",
			math.floor(remaining / 60),
			remaining % 60
		)
	elseif phase == "Ended" then
		H.sub.Text = "Next round in " .. remaining
	else
		H.sub.Text = "Waiting for wrestlers..."
	end

	local character = player.Character
	local health = if character then character:GetAttribute("Health") else nil
	if type(health) == "number" then
		H.health.Size = UDim2.fromScale(math.clamp(health / GameConfig.MaxHealth, 0, 1), 1)
		H.health.BackgroundColor3 = if health > 35 then Theme.Success else Theme.Danger
		H.role.Text = string.format("Health %d", math.ceil(health))
	else
		H.health.Size = UDim2.fromScale(0, 1)
		H.role.Text = if player:GetAttribute("InMatch")
			then "Eliminated - next round soon"
			else "Watching - you'll play next round"
	end
	updateLobby()
end)

-- Combat readability: opponent health bars, combat log, floating damage numbers.
H.opponents = UI.frame(screen, {
	Name = "OpponentHealth",
	AnchorPoint = Vector2.new(0, 0),
	Position = UDim2.fromOffset(10, 96),
	Size = UDim2.fromOffset(190, 120),
	BackgroundTransparency = 1,
})
UI.list(H.opponents, 4)

H.combatLog = UI.frame(screen, {
	Name = "CombatLog",
	AnchorPoint = Vector2.new(0.5, 1),
	Position = UDim2.new(0.5, 0, 1, -150),
	Size = UDim2.new(0.6, 0, 0, 78),
	BackgroundColor3 = Theme.Background,
	BackgroundTransparency = 0.25,
	Visible = false,
})
UI.list(H.combatLog, 2)
local logLines: { TextLabel } = {}
for i = 1, 3 do
	logLines[i] = UI.label(H.combatLog, "", {
		LayoutOrder = i,
		Size = UDim2.new(1, -12, 0, 22),
		Position = UDim2.fromOffset(6, 0),
		TextSize = 13,
		TextXAlignment = Enum.TextXAlignment.Center,
	})
end
local logHistory: { string } = {}

local function pushLog(text: string)
	table.insert(logHistory, 1, text)
	while #logHistory > 3 do
		table.remove(logHistory)
	end
	for i = 1, 3 do
		logLines[i].Text = logHistory[i] or ""
	end
	H.combatLog.Visible = #logHistory > 0
end

local function refreshOpponents()
	for _, child in H.opponents:GetChildren() do
		if child:IsA("GuiObject") then
			child:Destroy()
		end
	end
	local order = 0
	for _, model in workspace:GetChildren() do
		if model:IsA("Model") and model ~= player.Character and model:GetAttribute("Health") ~= nil then
			order += 1
			local health = model:GetAttribute("Health")
			local row = UI.frame(H.opponents, {
				LayoutOrder = order,
				Size = UDim2.new(1, 0, 0, 28),
				BackgroundColor3 = Theme.Background,
				BackgroundTransparency = 0.2,
			})
			UI.label(row, model.Name, {
				Position = UDim2.fromOffset(6, 0),
				Size = UDim2.new(1, -12, 0, 14),
				TextSize = 11,
			})
			local back = UI.frame(row, {
				Position = UDim2.fromOffset(6, 16),
				Size = UDim2.new(1, -12, 0, 8),
				BackgroundColor3 = Theme.PanelLight,
			})
			local ratio = math.clamp((if type(health) == "number" then health else 0) / GameConfig.MaxHealth, 0, 1)
			UI.frame(back, {
				Size = UDim2.fromScale(ratio, 1),
				BackgroundColor3 = if ratio > 0.35 then Theme.Success else Theme.Danger,
			})
		end
	end
	local camera = workspace.CurrentCamera
	local small = camera ~= nil and camera.ViewportSize.X < 760
	if small then
		H.opponents.Position = UDim2.fromOffset(8, 158)
		H.opponents.Size = UDim2.fromOffset(150, 120)
	else
		H.opponents.Position = UDim2.fromOffset(10, 96)
		H.opponents.Size = UDim2.fromOffset(190, 120)
	end
	local editing = player:GetAttribute("EditingWrestler") == true
	H.opponents.Visible = order > 0 and player:GetAttribute("InMatch") == true and not editing
	H.combatLog.Visible = #logHistory > 0 and player:GetAttribute("InMatch") == true and not editing
end

local function floatDamage(position: Vector3, damage: number)
	local anchor = Instance.new("Part")
	anchor.Name = "DamageNumber"
	anchor.Size = Vector3.new(0.2, 0.2, 0.2)
	anchor.Transparency = 1
	anchor.Anchored = true
	anchor.CanCollide = false
	anchor.CanTouch = false
	anchor.CanQuery = false
	anchor.Position = position + Vector3.new(0, 2, 0)
	anchor.Parent = workspace
	local gui = Instance.new("BillboardGui")
	gui.Size = UDim2.fromOffset(80, 36)
	gui.AlwaysOnTop = true
	gui.Adornee = anchor
	gui.Parent = anchor
	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.Font = Theme.FontBold
	label.TextSize = 22
	label.TextColor3 = if damage >= GameConfig.BigHitDamage then Theme.Accent else Theme.Text
	label.TextStrokeTransparency = 0.3
	label.Text = "-" .. tostring(math.floor(damage + 0.5))
	label.Parent = gui
	task.spawn(function()
		for i = 1, 12 do
			anchor.Position += Vector3.new(0, 0.12, 0)
			label.TextTransparency = i / 14
			task.wait(0.05)
		end
		anchor:Destroy()
	end)
end

local feedbackRemote = Remotes:FindFirstChild("CombatFeedback")
if feedbackRemote then
	feedbackRemote.OnClientEvent:Connect(function(payload)
		if type(payload) ~= "table" then
			return
		end
		if type(payload.text) == "string" then
			pushLog(payload.text)
		end
		if typeof(payload.position) == "Vector3" and type(payload.damage) == "number" and payload.damage > 0 then
			floatDamage(payload.position, payload.damage)
		end
	end)
end

task.spawn(function()
	while screen.Parent do
		refreshOpponents()
		task.wait(0.25)
	end
end)

-- Show the creator immediately, even while saved data is still loading.
E.open("Character")
updateLobby()

task.spawn(function()
	while not S.state do
		local ok, result = pcall(function()
			return Remotes.Request:InvokeServer("Get")
		end)
		if ok and type(result) == "table" and result.state and not S.state then
			H.setState(result.state)
		end
		if not S.state then
			task.wait(0.5)
		end
	end
end)
