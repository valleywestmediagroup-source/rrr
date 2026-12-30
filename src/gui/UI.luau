local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local Theme = require(ReplicatedStorage.Shared.UIThemeManifest)
local SoundManifest = require(ReplicatedStorage.Shared.SoundManifest)

local UI = {}

function UI.new(className: string, props: { [string]: any }, parent: Instance?): any
	local obj = Instance.new(className)
	for k, v in props do
		(obj :: any)[k] = v
	end
	if obj:IsA("GuiObject") then
		obj.BorderSizePixel = 0
	end
	obj.Parent = parent
	return obj
end

function UI.round(obj: GuiObject, small: boolean?)
	local c = Instance.new("UICorner")
	c.CornerRadius = if small then Theme.SmallCorner else Theme.Corner
	c.Parent = obj
end

function UI.frame(parent: Instance, props: { [string]: any }): Frame
	local defaults: { [string]: any } = { BackgroundColor3 = Theme.Panel }
	for k, v in props do
		defaults[k] = v
	end
	local f = UI.new("Frame", defaults, parent)
	UI.round(f)
	return f
end

function UI.label(parent: Instance, text: string, props: { [string]: any }?): TextLabel
	local defaults: { [string]: any } = {
		BackgroundTransparency = 1,
		Text = text,
		TextColor3 = Theme.Text,
		Font = Theme.Font,
		TextSize = 15,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextWrapped = true,
		Size = UDim2.new(1, 0, 0, 28),
	}
	for k, v in props or {} do
		defaults[k] = v
	end
	return UI.new("TextLabel", defaults, parent)
end

function UI.button(parent: Instance, text: string, props: { [string]: any }?, callback: () -> ()): TextButton
	local defaults: { [string]: any } = {
		BackgroundColor3 = Theme.Primary,
		Text = text,
		TextColor3 = Theme.Text,
		Font = Theme.FontBold,
		TextSize = 14,
		TextWrapped = true,
		AutoButtonColor = true,
		Size = UDim2.new(1, 0, 0, 36),
	}
	for k, v in props or {} do
		defaults[k] = v
	end
	local b = UI.new("TextButton", defaults, parent)
	UI.round(b, true)
	b:SetAttribute("HasClickHandler", true)
	b.Activated:Connect(function()
		pcall(SoundManifest.play, "Click")
		callback()
	end)
	return b
end

function UI.list(parent: Instance, padding: number?): UIListLayout
	return UI.new("UIListLayout", {
		SortOrder = Enum.SortOrder.LayoutOrder,
		Padding = UDim.new(0, padding or 6),
	}, parent)
end

function UI.scroll(parent: Instance, props: { [string]: any }): ScrollingFrame
	local defaults: { [string]: any } = {
		BackgroundTransparency = 1,
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		CanvasSize = UDim2.new(),
		ScrollBarThickness = 6,
		ScrollingDirection = Enum.ScrollingDirection.Y,
	}
	for k, v in props do
		defaults[k] = v
	end
	local s = UI.new("ScrollingFrame", defaults, parent)
	UI.list(s)
	UI.new("UIPadding", {
		PaddingLeft = UDim.new(0, 4),
		PaddingRight = UDim.new(0, 12),
		PaddingTop = UDim.new(0, 4),
		PaddingBottom = UDim.new(0, 8),
	}, s)
	return s
end

local active: any = nil

local function updateSlider(x: number)
	if active then
		local track = active.track
		if track.Parent and track.AbsoluteSize.X > 0 then
			active.set((x - track.AbsolutePosition.X) / track.AbsoluteSize.X)
		end
	end
end

UserInputService.InputChanged:Connect(function(input)
	if active and (input.UserInputType == Enum.UserInputType.MouseMovement or input == active.input) then
		updateSlider(input.Position.X)
	end
end)
UserInputService.InputEnded:Connect(function(input)
	if active and (input == active.input or input.UserInputType == Enum.UserInputType.MouseButton1) then
		active = nil
	end
end)

function UI.slider(
	parent: Instance,
	label: string,
	min: number,
	max: number,
	step: number,
	initial: number,
	order: number,
	callback: (number) -> (),
	format: string?
): any
	local row = UI.frame(parent, { Size = UDim2.new(1, 0, 0, 58), LayoutOrder = order, BackgroundColor3 = Theme.Panel })
	local title =
		UI.label(row, label, { Position = UDim2.fromOffset(10, 2), Size = UDim2.new(1, -80, 0, 25), TextSize = 14 })
	local valueLabel = UI.label(row, "", {
		Position = UDim2.new(1, -70, 0, 2),
		Size = UDim2.fromOffset(60, 25),
		TextXAlignment = Enum.TextXAlignment.Right,
		TextColor3 = Theme.Accent,
		TextSize = 14,
	})
	local hit = UI.new("TextButton", {
		Text = "",
		AutoButtonColor = false,
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(12, 26),
		Size = UDim2.new(1, -24, 0, 28),
	}, row)
	local track = UI.new("Frame", {
		BackgroundColor3 = Theme.PanelLight,
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.fromScale(0, 0.5),
		Size = UDim2.new(1, 0, 0, 7),
	}, hit)
	UI.round(track, true)
	local fill = UI.new("Frame", { BackgroundColor3 = Theme.Primary, Size = UDim2.fromScale(0, 1) }, track)
	UI.round(fill, true)
	local knob = UI.new("Frame", {
		BackgroundColor3 = Theme.Accent,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0, 0.5),
		Size = UDim2.fromOffset(18, 18),
		ZIndex = 2,
	}, track)
	UI.new("UICorner", { CornerRadius = UDim.new(1, 0) }, knob)

	local value = initial
	local function render()
		local alpha = (value - min) / (max - min)
		fill.Size = UDim2.fromScale(alpha, 1)
		knob.Position = UDim2.fromScale(alpha, 0.5)
		valueLabel.Text = string.format(format or "%.2f", value)
	end
	local function setValue(v: number, notify: boolean)
		local snapped = min + math.floor((v - min) / step + 0.5) * step
		v = math.clamp(snapped, min, max)
		local changed = math.abs(v - value) > 0.0001
		value = v
		render()
		if notify and changed then
			callback(v)
		end
	end
	hit.InputBegan:Connect(function(input)
		if
			input.UserInputType == Enum.UserInputType.MouseButton1
			or input.UserInputType == Enum.UserInputType.Touch
		then
			active = {
				track = track,
				input = input,
				set = function(alpha: number)
					setValue(min + math.clamp(alpha, 0, 1) * (max - min), true)
				end,
			}
			updateSlider(input.Position.X)
		end
	end)
	-- Keyboard/gamepad selection can nudge a focused slider through these small steps.
	hit.SelectionGained:Connect(function()
		title.TextColor3 = Theme.Accent
	end)
	hit.SelectionLost:Connect(function()
		title.TextColor3 = Theme.Text
	end)
	render()
	return {
		row = row,
		button = hit,
		get = function()
			return value
		end,
		set = function(v: number)
			value = math.clamp(v, min, max)
			render()
		end,
	}
end

function UI.clear(container: Instance)
	active = nil
	for _, child in container:GetChildren() do
		if child:IsA("GuiObject") then
			child:Destroy()
		end
	end
end

return UI
