--!strict
-- Small UI toolkit: instance builder, theme, buttons with press feedback,
-- and a few animation helpers. Sizes are Scale-based so the HUD fits phones
-- and monitors alike.

local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")

local Sounds = require(script.Parent.Sounds)
local Motion = require(script.Parent.Motion)

local UI = {}

UI.Colors = {
	ink = Color3.fromHex("#15131A"),
	panel = Color3.fromHex("#221E29"),
	panelLight = Color3.fromHex("#2E2937"),
	text = Color3.fromHex("#FFF7EA"),
	muted = Color3.fromHex("#B9AFA3"),
	gold = Color3.fromHex("#FFC93C"),
	green = Color3.fromHex("#4CD964"),
	red = Color3.fromHex("#FF5A4E"),
	orange = Color3.fromHex("#FF9F1C"),
	blue = Color3.fromHex("#3DA5FF"),
}

-- The mockup's lettering: a bold condensed sans for titles, labels and
-- buttons, a lighter weight for descriptions, and a round heavy face for the
-- combo count. Set these as FontFace (Font would drop the weight).
local CONDENSED = "rbxasset://fonts/families/RobotoCondensed.json"
UI.Fonts = {
	title = Font.new(CONDENSED, Enum.FontWeight.Bold),
	body = Font.new(CONDENSED, Enum.FontWeight.Bold),
	light = Font.new(CONDENSED, Enum.FontWeight.Regular),
	display = Font.new("rbxasset://fonts/families/FredokaOne.json", Enum.FontWeight.Regular),
}

-- how long a highlight takes to slide from one button to another (seconds)
UI.SLIDE_TIME = 0.3

UI.Tweens = {
	fast = TweenInfo.new(0.12, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
	pop = TweenInfo.new(0.28, Enum.EasingStyle.Back, Enum.EasingDirection.Out),
	smooth = TweenInfo.new(0.25, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
	slow = TweenInfo.new(0.6, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
	-- a highlight sliding from one button to another: easing in and out
	slide = TweenInfo.new(UI.SLIDE_TIME, Enum.EasingStyle.Quad, Enum.EasingDirection.InOut),
}

-- Create an instance with properties and children. Parent is applied last.
function UI.new(className: string, props: { [string]: any }?, children: { Instance }?): any
	local inst = Instance.new(className)
	local parent = nil
	if props then
		for key, value in props do
			if key == "Parent" then
				parent = value
			else
				(inst :: any)[key] = value
			end
		end
	end
	if children then
		for _, child in children do
			child.Parent = inst
		end
	end
	if parent then
		inst.Parent = parent
	end
	return inst
end

function UI.corner(radius: number?): UICorner
	return UI.new("UICorner", { CornerRadius = UDim.new(radius or 0.2, 0) })
end

function UI.cornerPx(px: number): UICorner
	return UI.new("UICorner", { CornerRadius = UDim.new(0, px) })
end

function UI.stroke(color: Color3?, thickness: number?, transparency: number?): UIStroke
	return UI.new("UIStroke", {
		Color = color or Color3.new(0, 0, 0),
		Thickness = thickness or 2,
		Transparency = transparency or 0.3,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
	})
end

function UI.padding(scale: number): UIPadding
	return UI.new("UIPadding", {
		PaddingTop = UDim.new(scale, 0),
		PaddingBottom = UDim.new(scale, 0),
		PaddingLeft = UDim.new(scale, 0),
		PaddingRight = UDim.new(scale, 0),
	})
end

function UI.textLimit(maxSize: number, minSize: number?): UITextSizeConstraint
	return UI.new("UITextSizeConstraint", { MaxTextSize = maxSize, MinTextSize = minSize or 8 })
end

function UI.label(props: { [string]: any }): TextLabel
	local label = UI.new("TextLabel", {
		BackgroundTransparency = 1,
		TextScaled = true,
		FontFace = UI.Fonts.body,
		TextColor3 = UI.Colors.text,
		Text = "",
	})
	for key, value in props do
		if key ~= "Parent" then
			(label :: any)[key] = value
		end
	end
	if props.Parent then
		label.Parent = props.Parent
	end
	return label
end

-- A button with hover, press-scale and click sound. Returns (button, setEnabled).
function UI.button(
	props: { [string]: any },
	onClick: () -> ()
): (TextButton, (enabled: boolean) -> ())
	local color: Color3 = props.BackgroundColor3 or UI.Colors.green
	local button = UI.new("TextButton", {
		AutoButtonColor = false,
		BackgroundColor3 = color,
		FontFace = UI.Fonts.title,
		TextScaled = true,
		TextColor3 = UI.Colors.text,
		Text = "",
	}) :: TextButton
	for key, value in props do
		if key ~= "Parent" then
			(button :: any)[key] = value
		end
	end
	UI.corner(0.25).Parent = button
	UI.stroke(Color3.new(0, 0, 0), 2, 0.5).Parent = button
	local scale = UI.new("UIScale", { Parent = button }) :: UIScale
	button.TextStrokeTransparency = 0.55

	local enabled = true
	local hovered = false
	local function refresh()
		local base = if enabled then color else color:Lerp(Color3.fromRGB(90, 90, 90), 0.7)
		local target = if hovered and enabled then base:Lerp(Color3.new(1, 1, 1), 0.12) else base
		TweenService:Create(button, UI.Tweens.fast, { BackgroundColor3 = target }):Play()
		button.TextTransparency = if enabled then 0 else 0.35
	end
	button.MouseEnter:Connect(function()
		hovered = true
		refresh()
	end)
	button.MouseLeave:Connect(function()
		hovered = false
		refresh()
		TweenService:Create(scale, UI.Tweens.fast, { Scale = 1 }):Play()
	end)
	button.MouseButton1Down:Connect(function()
		if enabled then
			TweenService:Create(scale, UI.Tweens.fast, { Scale = 0.94 }):Play()
		end
	end)
	button.MouseButton1Up:Connect(function()
		TweenService:Create(scale, UI.Tweens.pop, { Scale = 1 }):Play()
	end)
	button.Activated:Connect(function()
		if enabled then
			Sounds.play("click", 1.3)
			onClick()
		end
	end)

	Motion.button(button)
	if props.Parent then
		button.Parent = props.Parent
	end

	return button,
		function(value: boolean)
			color = (button:GetAttribute("BaseColor") :: Color3?) or color
			enabled = value
			button.Active = value
			refresh()
		end
end

-- Recolour a button made by UI.button (keeps hover/disabled behaviour).
function UI.setButtonColor(button: TextButton, color: Color3)
	button:SetAttribute("BaseColor", color)
	button.BackgroundColor3 = color
end

-- Scale-pop an element (needs or creates a UIScale).
function UI.pop(gui: GuiObject, from: number?)
	local scale = gui:FindFirstChildOfClass("UIScale") or UI.new("UIScale", { Parent = gui })
	scale.Scale = from or 1.25
	TweenService:Create(scale, UI.Tweens.pop, { Scale = 1 }):Play()
end

-- Open/close a panel with a quick scale animation.
function UI.show(gui: GuiObject, visible: boolean)
	local scale = gui:FindFirstChildOfClass("UIScale") or UI.new("UIScale", { Parent = gui })
	if visible then
		gui.Visible = true
		scale.Scale = 0.85
		TweenService:Create(scale, UI.Tweens.pop, { Scale = 1 }):Play()
	else
		gui.Visible = false
	end
end

function UI.screen(name: string, displayOrder: number): ScreenGui
	return UI.new("ScreenGui", {
		Name = name,
		ResetOnSpawn = false,
		ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets, -- keep clear of the top bar and notches
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		DisplayOrder = displayOrder,
		Parent = Players.LocalPlayer:WaitForChild("PlayerGui"),
	})
end

function UI.hex(color: string): Color3
	return Color3.fromHex(color)
end

return UI
