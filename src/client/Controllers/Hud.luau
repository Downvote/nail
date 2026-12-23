--!strict
-- The bench screen ("Work"): STRIKE (bottom centre, shaking and wobbling
-- with every strike) in the mockup's dark plum glass, with AUTO beside it
-- (the same glass while off, yellow while on), and the last hit's judgement
-- bouncing in at the top centre. The slanted combo count sits top right
-- (no flame under it); in the bottom-right corner, the bench's
-- luck (a green clover and "LUCK x2.4") on the soft dark box the coins and
-- potions have. There is no
-- timing indicator: you read the swing off the hammer itself. There are no runs: the bench is always there, and you can
-- strike whenever you like.
-- There is no way out to the plaza from here any more (its button is gone;
-- the plaza's code is kept). Should you be out there, Workshop takes
-- STRIKE's place and brings you back.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage.Shared
local Config = require(Shared.Config)
local Types = require(Shared.Types)
local Materials = require(Shared.Logic.Materials)
local Run = require(Shared.Logic.Run)
local Format = require(Shared.Logic.Format)

local Client = script.Parent.Parent
local State = require(Client.State)
local UI = require(Client.UI)
local Forge = require(Client.Forge)
local Actions = require(Client.Actions)
local Sounds = require(Client.Sounds)
local RunController = require(script.Parent.RunController)

type StrikeOutcome = Types.StrikeOutcome

local C = Forge.C

-- Each hit's judgement: its word and the colour it is filled with.
local QUALITY_TEXT: { [string]: { text: string, color: Color3 } } = {
	Perfect = { text = "Perfect!", color = Color3.fromHex("#FFD84A") },
	Good = { text = "Good!", color = Color3.fromHex("#9BE06A") },
	Off = { text = "Off center", color = Color3.fromHex("#FFB25A") },
	Miss = { text = "Miss", color = Color3.fromHex("#F07A62") },
}

-- The judgement sits at the top centre, under the material's banner
-- (RarityBanner), in the combo's display type, slanted like it. Every strike it bounces in: it springs up from small, past full
-- size and back a few times, dropping in from above and rocking as it does.
local JUDGE_HOME = UDim2.fromScale(0.5, 0.12)
local JUDGE_TILT = -5 -- degrees, at rest
local JUDGE_START = 0.35 -- its size as it appears
local JUDGE_DROP = 0.05 -- it starts this far up (of the screen's height)
local JUDGE_TURN = 8 -- degrees it rocks at first, alternate sides each strike
local JUDGE_RATE = 3.2 -- bounces a second
local JUDGE_SETTLE = 0.12 -- each bounce dies to about a third every this many seconds
local JUDGE_LIFE = 0.75 -- then it sits still

-- The mockup's HUD pieces: dark plum glass with a faint lighter rim. STRIKE,
-- AUTO while it's off, and the way back from the plaza.
local GLASS = Color3.fromHex("#2D2029")
local GLASS_ALPHA = 0.16
local GLASS_EDGE = Color3.fromHex("#7D6674")
-- AUTO's rim: light yellow, on or off
local AUTO_RIM = Color3.fromHex("#FFE88C")

-- Where the bottom row sits.
local BOTTOM = 0.987
-- The STRIKE button sits a touch higher than the corners, mid screen.
local STRIKE_X = 0.5
local STRIKE_LIFT = 0.019
-- AUTO sits this many pixels right of STRIKE; gold while it's on.
local AUTO_GAP = 12
local AUTO_ON = ColorSequence.new({
	ColorSequenceKeypoint.new(0, Color3.fromHex("#FED33C")),
	ColorSequenceKeypoint.new(0.45, Color3.fromHex("#FCC432")),
	ColorSequenceKeypoint.new(1, Color3.fromHex("#E68E0F")),
})
local AUTO_FOLLOW = "Not with Follow-Through"
local AUTO_WAIT = Color3.fromHex("#A0301A") -- its caption on a nail it leaves to you
-- The work reference's corners, in its whole-screen pixels (1672 x 941,
-- scaled by the screen's height): the luck pill this far in from the
-- bottom-right corner, the combo's box this far in from the top-right one.
local ROW = {
	luckW = 230,
	luckH = 48,
	luckRight = 17,
	luckFoot = 31,
	comboW = 215,
	comboH = 160,
	comboRight = 42,
	comboTop = 108,
}
-- On a small screen the luck box keeps at least this scale, so its line
-- ("LUCK ×99,999" is the longest) fits in one line of 11 pt
-- (Forge.TEXT_FLOOR). A phone's 0.39 made it 63 px wide: "LUCK ×1,250"
-- wrapped and Roblox left out the value (request: "Luck dosent show on
-- mobile"). A call: 0.46, 74 px.
local LUCK_MIN_SCALE = 0.46
-- AUTO's word and caption, as shares of the button: where it's roomy, and
-- on a small button (a phone's is about 39 px tall), where the caption
-- needs a taller line to fit 11 pt and the word gives up a little.
local AUTO_ROOMY = { wordY = 0.13, wordH = 0.44, capY = 0.6, capW = 0.86, capH = 0.24 }
local AUTO_SMALL = { wordY = 0.08, wordH = 0.4, capY = 0.52, capW = 0.94, capH = 0.36 }
-- Roboto Condensed Bold's widest captions run about 0.43 of the lettering's
-- size a character; with a margin, how many fit at 11 pt (Format.reachCaption)
local CAPTION_EM = 0.45
-- the luck's cream lettering and green clover
local LUCK_INK = Color3.fromHex("#F8EAC9")
local CLOVER = Color3.fromHex("#4BD13A")
-- Every strike shakes STRIKE and sets it wobbling: it jolts about for a
-- moment while it rocks side to side, each swing smaller, and settles. The
-- first swing goes the other way from the last strike's.
local WOBBLE_LIFE = 0.26
local WOBBLE_TURN = 3 -- degrees, at the first swing
local WOBBLE_RATE = 7 -- rocks (there and back) a second
local WOBBLE_SETTLE = 0.14 -- the rocking dies to about a third every this many seconds
local SHAKE_PIXELS = 5 -- the jolt's reach at its start
local SHAKE_LIFE = 0.25
local SHAKE_SPEED = 45 -- how fast the jolt jumps about
local WOBBLE_POP = 1.1 -- STRIKE swells this much and springs back

-- Combo Up: when the combo goes up, three chevrons stacked beside the count
-- pop in from the bottom one up, rise and fade (bottom to top: orange, bright
-- yellow, pale gold, as on the sheet). Each is cut from a square turned 45
-- degrees: two of its sides, as arms, make the point.
local CHEVRON_COLORS = {
	Color3.fromHex("#FFB13E"),
	Color3.fromHex("#FFE65C"),
	Color3.fromHex("#F8D376"),
}
local CHEVRON_SQUARE = 0.62 -- the square's side, of the stack's width
local CHEVRON_ARM = 0.3 -- an arm's thickness, of the square's side
local CHEVRON_SHADOW = 0.08 -- the hard shadow drops this far, of the square's side
local CHEVRON_STAGGER = 0.07 -- seconds between each chevron popping in
local CHEVRON_POP = 0.2
local COMBO_UP_LIFE = 0.75
local COMBO_UP_FADE = 0.35 -- the last part of it
local COMBO_UP_RISE = 0.18 -- of the combo's height

type Chevron = { scale: UIScale }

local Hud = {}

local gui: ScreenGui
local refs: { [string]: any } = {}
local lastText: { [TextLabel]: string } = {}
local popupToken = 0
local shownFill = 0
local shownCount = 0
local chevrons: { Chevron } = {} -- bottom to top
local comboUpStart = 0 -- os.clock() the chevrons last popped (0: hidden)
local strikeHome = UDim2.new() -- where STRIKE sits when still
local wobbleStart = 0 -- os.clock() STRIKE last started wobbling (0: still)
local wobbleSide = 1
local judgeStart = 0 -- os.clock() the judgement last bounced in (0: still)
local judgeSide = 1
local offered: string? = nil -- the material shown on the other slab's button
local captionRoom = 40 -- characters of 11 pt that fit on AUTO's caption line

local function setText(label: TextLabel, text: string)
	if lastText[label] ~= text then
		lastText[label] = text
		label.Text = text
	end
end

local function sizeLimit(x: number, y: number): UISizeConstraint
	return UI.new("UISizeConstraint", { MaxSize = Vector2.new(x, y) })
end

local function aspect(object: GuiObject, ratio: number)
	UI.new("UIAspectRatioConstraint", { AspectRatio = ratio, Parent = object })
end

-- A piece of the mockup's HUD glass. `className` is Frame unless given.
local function glass(props: { [string]: any }, corner: UICorner, className: string?): GuiObject
	local frame = UI.new(className or "Frame", {
		BackgroundColor3 = GLASS,
		BackgroundTransparency = GLASS_ALPHA,
		BorderSizePixel = 0,
	}, { corner, UI.stroke(GLASS_EDGE, 1.5, 0.55) })
	for key, value in props do
		if key ~= "Parent" then
			(frame :: any)[key] = value
		end
	end
	frame.Parent = props.Parent
	return frame
end

-- A soft shadow under a button, as STRIKE has in the mockup: a dark rounded
-- slab a little bigger than the button and 4 px lower, behind it, keeping
-- to its size, place, turn and visibility.
local function dropShadow(button: GuiObject, name: string): Frame
	local shadow = UI.new("Frame", {
		Name = name,
		AnchorPoint = button.AnchorPoint,
		BackgroundColor3 = C.ink,
		BackgroundTransparency = 0.7,
		ZIndex = 1,
		Parent = button.Parent,
	}, { UI.corner(0.3) }) :: Frame
	-- the 6 px it's wider shared out evenly, whatever the anchor
	local across = 6 * (button.AnchorPoint.X - 0.5)
	local function follow()
		shadow.Size = UDim2.fromOffset(button.AbsoluteSize.X + 6, button.AbsoluteSize.Y + 4)
		shadow.Position = button.Position + UDim2.fromOffset(across, 4)
		shadow.Rotation = button.Rotation
		shadow.Visible = button.Visible
	end
	for _, property in { "AbsoluteSize", "Position", "Rotation", "Visible" } do
		button:GetPropertyChangedSignal(property):Connect(follow)
	end
	follow()
	return shadow
end

-- "x3.5" -> "×3.5" (`decades`: how big when x is math.huge)
local function times(x: number, decades: number?): string
	return (string.gsub(Format.times(x, decades), "^x", "×"))
end

---------------------------------------------------------------------------
-- Building
---------------------------------------------------------------------------
-- One chevron of the Combo Up stack: a square turned 45 degrees, its top
-- and left sides drawn as arms (they make the point), each lit along its
-- outer edge, over the same arms dropped down as a hard dark shadow.
local function buildChevron(parent: GuiObject, centreY: number, color: Color3): Chevron
	local square = UI.new("Frame", {
		Name = "Chevron",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, centreY),
		Size = UDim2.fromScale(CHEVRON_SQUARE, CHEVRON_SQUARE),
		SizeConstraint = Enum.SizeConstraint.RelativeXX,
		Rotation = 45,
		BackgroundTransparency = 1,
		Parent = parent,
	})
	local scale = UI.new("UIScale", { Scale = 0, Parent = square })
	-- straight down on screen is (1, 1) / sqrt(2) in the turned square
	local drop = CHEVRON_SHADOW / math.sqrt(2)
	local fill = ColorSequence.new({
		ColorSequenceKeypoint.new(0, color:Lerp(Color3.new(1, 1, 1), 0.45)),
		ColorSequenceKeypoint.new(0.45, color),
		ColorSequenceKeypoint.new(1, color:Lerp(Color3.fromHex("#B8561A"), 0.3)),
	})
	for _, upright in { false, true } do
		local size = if upright
			then UDim2.fromScale(CHEVRON_ARM, 1)
			else UDim2.fromScale(1, CHEVRON_ARM)
		UI.new("Frame", {
			Name = "Shadow",
			Position = UDim2.fromScale(drop, drop),
			Size = size,
			BackgroundColor3 = Forge.FANCY_SHADE,
			BorderSizePixel = 0,
			ZIndex = 1,
			Parent = square,
		})
		UI.new("Frame", {
			Name = "Arm",
			Size = size,
			BackgroundColor3 = Color3.new(1, 1, 1),
			BorderSizePixel = 0,
			ZIndex = 2,
			Parent = square,
		}, {
			-- lit along the outside of the point
			UI.new("UIGradient", { Color = fill, Rotation = if upright then 0 else 90 }),
		})
	end
	return { scale = scale }
end

local function build()
	gui = UI.screen("Hud", 5)

	-- The bench's luck, after the work reference: a green clover and
	-- "LUCK x2.4" in cream, on the menus' soft dark box (Forge.shade) as the
	-- coins and potions are, rather than a pill, in the bottom-right corner
	-- (right of AUTO, under the retry card: Wallet's, at the middle of the
	-- right edge). Sized and placed with the screen (layout). The potions
	-- run along the bottom from the bottom-left corner (Wallet).
	local luck = UI.new("Frame", {
		Name = "Luck",
		AnchorPoint = Vector2.new(1, 1),
		BackgroundTransparency = 1,
		Visible = false,
		Parent = gui,
	}) :: Frame
	local box = Forge.HUD_SHADE
	Forge.shade(luck, box.pad, box.feather, box.strength)
	Forge.icon("clover", {
		Name = "Clover",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.141, 0.5),
		Size = UDim2.fromScale(0.86, 0.86),
		SizeConstraint = Enum.SizeConstraint.RelativeYY,
		Color = CLOVER,
		ZIndex = 2,
		Parent = luck,
	})
	local luckValue = Forge.label({
		Name = "Value",
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.fromScale(0.26, 0.5),
		Size = UDim2.fromScale(0.7, 0.74),
		TextColor3 = LUCK_INK,
		Text = "LUCK ×1.0",
		ZIndex = 2,
		Parent = luck,
	}, 2)

	-- Combo: like the work reference, slanted display text, a cream "Combo"
	-- over a gold count, each with a dark outline and a hard shadow, on a
	-- dark smudge (no bar, and no flame sweeping under the count: request
	-- "remove the flame streak below combo"). It has no timer: only a miss
	-- or a lost nail ends it. Top right, clear of the coins above it
	-- (Wallet).
	local combo = UI.new("Frame", {
		AnchorPoint = Vector2.new(1, 0),
		BackgroundTransparency = 1,
		Rotation = -6,
		Visible = false,
		Parent = gui,
	})
	local ink = Forge.FANCY_INK
	UI.new("Frame", {
		Name = "Smudge",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.55),
		Size = UDim2.fromScale(1.2, 1.1),
		BackgroundColor3 = Color3.fromHex("#16121A"),
		BorderSizePixel = 0,
		ZIndex = 1,
		Parent = combo,
	}, {
		UI.corner(0.5),
		UI.new(
			"UIGradient",
			{ Type = Enum.GradientType.Radial, Transparency = Forge.softFalloff(0.3) }
		),
	})
	-- the lettering is the zoomed display text (Forge.display), as it is
	-- bigger than Roblox draws scaled text
	Forge.display({
		Name = "ComboWord",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.45, -0.04),
		Size = UDim2.fromScale(0.9, 0.48),
		Rotation = -4,
		FontFace = Forge.Fonts.display,
		TextXAlignment = Enum.TextXAlignment.Center,
		Text = "Combo",
		ZIndex = 2,
		Parent = combo,
	}, {
		fill = ColorSequence.new(Color3.fromHex("#FFFFFF"), Color3.fromHex("#E6DED4")),
		outline = 6,
		outlineColor = ink,
		shadow = 4,
		shadowTransparency = 0.1,
	})
	local comboCount = Forge.display({
		Name = "ComboCount",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, 0.26),
		Size = UDim2.fromScale(1.1, 0.8),
		FontFace = Forge.Fonts.display,
		TextXAlignment = Enum.TextXAlignment.Center,
		Text = "x1",
		ZIndex = 2,
		Parent = combo,
	}, {
		fill = ColorSequence.new({
			ColorSequenceKeypoint.new(0, Color3.fromHex("#FFF6CC")),
			ColorSequenceKeypoint.new(0.45, Color3.fromHex("#FAD65E")),
			ColorSequenceKeypoint.new(1, Color3.fromHex("#E9A82C")),
		}),
		outline = 7,
		outlineColor = ink,
		shadow = 6,
		shadowTransparency = 0.1,
	})
	-- Combo Up's chevrons (see CHEVRON_COLORS), faded as one
	local comboUp = UI.new("CanvasGroup", {
		Name = "ComboUp",
		AnchorPoint = Vector2.new(1, 1),
		Position = UDim2.fromScale(0.5, 0.86),
		Size = UDim2.fromScale(0.36, 0.55),
		BackgroundTransparency = 1,
		ZIndex = 2,
		Visible = false,
		Parent = combo,
	})
	aspect(comboUp, 0.66)
	chevrons = {}
	for i, color in CHEVRON_COLORS do
		table.insert(chevrons, buildChevron(comboUp, 0.9 - 0.3 * (i - 1), color))
	end

	-- STRIKE: strikes, on press rather than release, so the timing is yours. The mockup's dark glass pill with
	-- a soft shadow, a mouse beside the word (a tapping hand on touch
	-- screens).
	local strike = glass({
		Name = "Strike",
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.fromScale(STRIKE_X, BOTTOM - STRIKE_LIFT),
		Size = UDim2.fromScale(0.24, 0.126),
		AutoButtonColor = false,
		BackgroundTransparency = 0.08,
		Text = "",
		ZIndex = 2,
		Parent = gui,
	}, UI.corner(0.23), "TextButton") :: TextButton
	UI.new("UIScale", { Parent = strike })
	aspect(strike, 3.35)
	sizeLimit(450, 132).Parent = strike
	dropShadow(strike, "StrikeShadow")
	local touchOnly = UserInputService.TouchEnabled and not UserInputService.MouseEnabled
	local flash = UI.new("Frame", {
		Name = "Impact",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Color3.new(1, 1, 1),
		BorderSizePixel = 0,
		BackgroundTransparency = 1,
		ZIndex = 2,
		Parent = strike,
	}, { UI.corner(0.23) })
	Forge.icon(if touchOnly then "tap" else "mouse", {
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.fromScale(0.135, 0.5),
		Size = UDim2.fromScale(0.74, 0.74),
		SizeConstraint = Enum.SizeConstraint.RelativeYY,
		Color = C.cream,
		Weight = 0.8,
		ZIndex = 3,
		Parent = strike,
	})
	Forge.text({
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.fromScale(0.415, 0.5),
		Size = UDim2.fromScale(0.5, 0.51),
		TextStrokeTransparency = 1,
		Text = "STRIKE",
		ZIndex = 3,
		Parent = strike,
	})
	strike.InputBegan:Connect(function(input: InputObject)
		local kind = input.UserInputType
		if kind ~= Enum.UserInputType.MouseButton1 and kind ~= Enum.UserInputType.Touch then
			return
		end
		local scale = strike:FindFirstChildOfClass("UIScale") :: UIScale
		scale.Scale = 0.93
		TweenService:Create(scale, UI.Tweens.pop, { Scale = 1 }):Play()
		RunController.strike()
	end)

	-- AUTO, right of STRIKE: the hammer strikes by itself each time it's
	-- right over the head (always a Perfect), on nails as common as its cap
	-- (Run.autoCap: the commonest Config.AUTO_SHARE of what it finds), and leaves
	-- the combo as it is. A rarer nail waits for you. Yellow while it's on;
	-- while it's off, the same dark glass and cream lettering as STRIKE.
	-- Either way a light yellow rim, and STRIKE's soft shadow under it.
	-- Under the word, how rare a nail it takes.
	local auto = glass({
		Name = "Auto",
		AnchorPoint = Vector2.new(0, 1),
		Size = UDim2.fromScale(0.13, 0.126),
		AutoButtonColor = false,
		BackgroundTransparency = 0.08,
		Text = "",
		ZIndex = 2,
		Parent = gui,
	}, UI.corner(0.23), "TextButton") :: TextButton
	UI.new("UIScale", { Parent = auto })
	aspect(auto, 1.75)
	sizeLimit(232, 132).Parent = auto
	local autoRim = auto:FindFirstChildOfClass("UIStroke")
	if autoRim then
		autoRim.Color = AUTO_RIM
		autoRim.Thickness = 1
		autoRim.Transparency = 0.66
	end
	UI.new(
		"UIGradient",
		{ Name = "OnFill", Color = AUTO_ON, Rotation = 90, Enabled = false, Parent = auto }
	)
	local autoWord = Forge.text({
		Name = "Word",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, 0.13),
		Size = UDim2.fromScale(0.8, 0.44),
		TextXAlignment = Enum.TextXAlignment.Center,
		TextStrokeTransparency = 1,
		Text = "AUTO",
		ZIndex = 3,
		Parent = auto,
	})
	local autoCaption = Forge.text({
		Name = "Caption",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, 0.6),
		Size = UDim2.fromScale(0.86, 0.24),
		FontFace = Forge.Fonts.body,
		TextXAlignment = Enum.TextXAlignment.Center,
		TextStrokeTransparency = 1,
		TextColor3 = C.muted,
		Text = "",
		ZIndex = 3,
		Parent = auto,
	})
	-- beside STRIKE, whatever size STRIKE comes out at
	local function followAuto()
		auto.Position =
			UDim2.new(STRIKE_X, strike.AbsoluteSize.X / 2 + AUTO_GAP, BOTTOM - STRIKE_LIFT, 0)
	end
	strike:GetPropertyChangedSignal("AbsoluteSize"):Connect(followAuto)
	followAuto()
	dropShadow(auto, "AutoShadow")
	auto.Activated:Connect(function()
		UI.pop(auto, 0.93)
		if not State.auto and not Actions.autoAllowed() then
			State.AutoLocked:Fire() -- join the group first (Wallet asks)
			return
		end
		Actions.setAuto(not State.auto)
	end)

	-- Two Slabs (Growth Rings), left of STRIKE: the other slab this nail can
	-- go in, until its first hit. Its cube, name and odds; a tap swaps them.
	local other = glass({
		Name = "Other",
		AnchorPoint = Vector2.new(1, 1),
		Size = UDim2.fromScale(0.2, 0.126),
		AutoButtonColor = false,
		BackgroundTransparency = 0.08,
		Text = "",
		Visible = false,
		ZIndex = 2,
		Parent = gui,
	}, UI.corner(0.23), "TextButton") :: TextButton
	UI.new("UIScale", { Parent = other })
	aspect(other, 2.7)
	sizeLimit(356, 132).Parent = other
	local otherCube = UI.new("Frame", {
		Name = "Slab",
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.fromScale(0.05, 0.5),
		Size = UDim2.fromScale(0.72, 0.72),
		SizeConstraint = Enum.SizeConstraint.RelativeYY,
		BackgroundTransparency = 1,
		ZIndex = 3,
		Parent = other,
	})
	local function otherLine(name: string, y: number, h: number, props: { [string]: any })
		local line = Forge.text({
			Name = name,
			Position = UDim2.fromScale(0.36, y),
			Size = UDim2.fromScale(0.6, h),
			TextStrokeTransparency = 1,
			TextXAlignment = Enum.TextXAlignment.Left,
			TextTruncate = Enum.TextTruncate.AtEnd,
			Text = "",
			ZIndex = 3,
			Parent = other,
		})
		for key, value in props do
			(line :: any)[key] = value
		end
		return line
	end
	local otherWord = otherLine("Word", 0.1, 0.27, {
		FontFace = Forge.Fonts.body,
		TextColor3 = C.muted,
		Text = "Swap for",
	})
	local otherName = otherLine("Material", 0.37, 0.28, {})
	local otherChance = otherLine("Chance", 0.65, 0.26, { FontFace = Forge.Fonts.body })
	local function followOther()
		other.Position =
			UDim2.new(STRIKE_X, -strike.AbsoluteSize.X / 2 - AUTO_GAP, BOTTOM - STRIKE_LIFT, 0)
	end
	strike:GetPropertyChangedSignal("AbsoluteSize"):Connect(followOther)
	followOther()
	dropShadow(other, "OtherShadow")
	other.Activated:Connect(function()
		UI.pop(other, 0.93)
		RunController.swap()
	end)

	-- Back in from the plaza (where STRIKE sits, while outside): the same
	-- dark glass, an icon and a word.
	local function travelButton(
		name: string,
		icon: string,
		word: string,
		props: { [string]: any }
	): TextButton
		local button = glass({
			Name = name,
			AutoButtonColor = false,
			BackgroundTransparency = 0.08,
			Text = "",
			Visible = false,
			ZIndex = 2,
			Parent = gui,
		}, UI.corner(0.23), "TextButton") :: TextButton
		for key, value in props do
			(button :: any)[key] = value
		end
		UI.new("UIScale", { Parent = button })
		Forge.icon(icon, {
			AnchorPoint = Vector2.new(0, 0.5),
			Position = UDim2.fromScale(0.09, 0.5),
			Size = UDim2.fromScale(0.62, 0.62),
			SizeConstraint = Enum.SizeConstraint.RelativeYY,
			Color = C.cream,
			Weight = 0.8,
			ZIndex = 3,
			Parent = button,
		})
		Forge.text({
			AnchorPoint = Vector2.new(0, 0.5),
			Position = UDim2.fromScale(0.36, 0.5),
			Size = UDim2.fromScale(0.58, 0.46),
			TextStrokeTransparency = 1,
			TextXAlignment = Enum.TextXAlignment.Left,
			Text = word,
			ZIndex = 3,
			Parent = button,
		})
		return button
	end
	local homeButton = travelButton("Workshop", "home", "Workshop", {
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.fromScale(0.5, 0.968),
		Size = UDim2.fromScale(0.24, 0.11),
	})
	aspect(homeButton, 3.35)
	sizeLimit(400, 119).Parent = homeButton
	homeButton.Activated:Connect(function()
		UI.pop(homeButton, 0.93)
		Actions.goHome()
	end)

	-- The last hit's judgement, top centre, in the combo's display type: the
	-- word filled with its colour. Shown from the first strike; it bounces
	-- in on every strike (see updateJudgement).
	local judgement = UI.new("Frame", {
		Name = "Judgement",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = JUDGE_HOME,
		Size = UDim2.fromScale(0.26, 0.102),
		Rotation = JUDGE_TILT,
		BackgroundTransparency = 1,
		Visible = false,
		Parent = gui,
	})
	UI.new("UIScale", { Parent = judgement })
	aspect(judgement, 3.6)
	sizeLimit(420, 117).Parent = judgement
	local judgementWord = Forge.fancyText({
		Name = "Word",
		Size = UDim2.fromScale(1, 1),
		TextXAlignment = Enum.TextXAlignment.Center,
		Text = "",
		ZIndex = 2,
		Parent = judgement,
	}, {
		fill = Forge.fancyFill(QUALITY_TEXT.Perfect.color),
		outline = Forge.FANCY_INK,
		shadow = Forge.FANCY_SHADE,
		outlineScale = 0.085,
	})

	-- Strike feedback
	local popup = Forge.fancyText({
		Name = "Popup",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.3),
		Size = UDim2.fromScale(0.4, 0.085),
		Rotation = -4,
		TextXAlignment = Enum.TextXAlignment.Center,
		TextTransparency = 1,
		Parent = gui,
	}, {
		fill = Forge.fancyFill(QUALITY_TEXT.Perfect.color),
		outline = Forge.FANCY_INK,
		shadow = Forge.FANCY_SHADE,
	})
	local popupSub = Forge.text({
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.36),
		Size = UDim2.fromScale(0.3, 0.04),
		FontFace = Forge.Fonts.body,
		TextXAlignment = Enum.TextXAlignment.Center,
		TextStrokeTransparency = 0.2,
		TextTransparency = 1,
		Parent = gui,
	})
	local toasts = UI.new("Frame", {
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, 0.23),
		Size = UDim2.fromScale(0.3, 0.2),
		BackgroundTransparency = 1,
		Parent = gui,
	}, {
		UI.new("UIListLayout", {
			Padding = UDim.new(0.04, 0),
			HorizontalAlignment = Enum.HorizontalAlignment.Center,
		}),
	})

	refs = {
		judgement = judgement,
		judgementWord = judgementWord,
		luck = luck,
		luckValue = luckValue,
		combo = combo,
		comboCount = comboCount,
		comboUp = comboUp,
		strike = strike,
		flash = flash,
		auto = auto,
		autoWord = autoWord,
		autoCaption = autoCaption,
		other = other,
		otherCube = otherCube,
		otherWord = otherWord,
		otherName = otherName,
		otherChance = otherChance,
		homeButton = homeButton,
		popup = popup,
		popupSub = popupSub,
		toasts = toasts,
	}
end

---------------------------------------------------------------------------
-- Feedback
---------------------------------------------------------------------------
-- Shows a label, then fades it out after `holdTime`. Display text (see
-- Forge.fancyText) has its own outline, so only its text fades.
local function fadeLabel(label: TextLabel, holdTime: number, current: () -> boolean)
	local fancy = label:FindFirstChildOfClass("UIStroke") ~= nil
	label.TextTransparency = 0
	if not fancy then
		label.TextStrokeTransparency = 0
	end
	local goal = if fancy
		then { TextTransparency = 1 }
		else { TextTransparency = 1, TextStrokeTransparency = 1 }
	task.delay(holdTime, function()
		if current() then
			TweenService:Create(label, UI.Tweens.smooth, goal):Play()
		end
	end)
end

local function showPopup(text: string, color: Color3, sub: string)
	popupToken += 1
	local mine = popupToken
	local popup: TextLabel = refs.popup
	local popupSub: TextLabel = refs.popupSub
	popup.Text = text
	Forge.setFancyFill(popup, Forge.fancyFill(color))
	popupSub.Text = sub
	popupSub.TextColor3 = color:Lerp(Color3.new(1, 1, 1), 0.55)
	UI.pop(popup.Parent :: GuiObject, 1.45)
	local function current()
		return popupToken == mine
	end
	fadeLabel(popup, 0.45, current)
	fadeLabel(popupSub, 0.45, current)
end

local function toast(text: string, color: Color3)
	local frame = Forge.panel({
		Size = UDim2.fromScale(1, 0.22),
		Parent = refs.toasts,
	})
	Forge.text({
		Position = UDim2.fromScale(0.05, 0.15),
		Size = UDim2.fromScale(0.9, 0.7),
		TextXAlignment = Enum.TextXAlignment.Center,
		TextColor3 = color,
		Text = text,
		Parent = frame,
	})
	UI.pop(frame, 0.6)
	task.delay(2.6, function()
		frame:Destroy()
	end)
end

---------------------------------------------------------------------------
-- Updates
---------------------------------------------------------------------------
-- AUTO's look: gold while it's on, plum glass while it's off.
local function styleAuto()
	local on = State.auto
	local auto: TextButton = refs.auto
	auto.BackgroundColor3 = if on then Color3.new(1, 1, 1) else GLASS
	auto.BackgroundTransparency = if on then 0.02 else 0.08
	local fill = auto:FindFirstChild("OnFill")
	if fill and fill:IsA("UIGradient") then
		fill.Enabled = on
	end
	refs.autoWord.Text = if on then "AUTO ON" else "AUTO"
	refs.autoWord.TextColor3 = if on then Color3.fromHex("#3A2208") else C.cream
end

-- AUTO's word and caption for the button's size: a taller caption line on a
-- small button, and how many characters of 11 pt fit across it.
local function fitAuto()
	local auto: GuiObject = refs.auto
	local size = auto.AbsoluteSize
	if size.Y <= 0 then
		return -- not laid out yet
	end
	local shares = if size.Y * AUTO_ROOMY.capH < Forge.TEXT_FLOOR + 2
		then AUTO_SMALL
		else AUTO_ROOMY
	local word: TextLabel = refs.autoWord
	word.Position = UDim2.fromScale(0.5, shares.wordY)
	word.Size = UDim2.fromScale(0.8, shares.wordH)
	local caption: TextLabel = refs.autoCaption
	caption.Position = UDim2.fromScale(0.5, shares.capY)
	caption.Size = UDim2.fromScale(shares.capW, shares.capH)
	captionRoom = math.max(9, math.floor(size.X * shares.capW / (Forge.TEXT_FLOOR * CAPTION_EM)))
end

-- Lays out the bench screen: shown on the Work tab, at the bench or (just
-- the way back in) out in the plaza. The combo and the luck are sized and
-- placed in the work reference's pixels, scaled by the screen's height.
local function layout()
	gui.Enabled = State.tab == "work"
	local outside = State.outside
	strikeHome = UDim2.fromScale(STRIKE_X, BOTTOM - STRIKE_LIFT)
	refs.strike.Position = strikeHome
	-- the whole screen's height, the top bar's inset (CoreUISafeInsets)
	-- included, as the reference is a whole screen
	local inset = gui.AbsolutePosition.Y
	local k = math.max(gui.AbsoluteSize.Y + inset, 1) / 941
	local combo: Frame = refs.combo
	combo.Size = UDim2.fromOffset(ROW.comboW * k, ROW.comboH * k)
	combo.Position = UDim2.new(1, -ROW.comboRight * k, 0, math.max(0, ROW.comboTop * k - inset))
	local luck: Frame = refs.luck
	local luckK = math.max(k, LUCK_MIN_SCALE)
	luck.Size = UDim2.fromOffset(ROW.luckW * luckK, ROW.luckH * luckK)
	luck.Position = UDim2.new(1, -ROW.luckRight * k, 1, -ROW.luckFoot * k)
	fitAuto()
	refs.strike.Visible = not outside
	refs.auto.Visible = not outside
	luck.Visible = not outside
	refs.homeButton.Visible = outside
	if outside then
		refs.judgement.Visible = false
		refs.combo.Visible = false
	end
	styleAuto()
end

-- Two Slabs: the other slab's button: there while the knot is on, clear
-- until the nail's first hit and faint after it.
local function updateOther(run: Types.RunState, stats: Types.RunStats)
	local button: TextButton = refs.other
	local id = if stats.slabs then run.other else nil
	button.Visible = id ~= nil
	if not id then
		return
	end
	if id ~= offered then
		offered = id
		local material = Materials.get(id)
		refs.otherCube:ClearAllChildren()
		Forge.showCube(material, 1, {
			Size = UDim2.fromScale(1, 1),
			ZIndex = 3,
			Parent = refs.otherCube,
		})
		setText(refs.otherName, material.name)
		setText(refs.otherChance, Format.chance(material.chance, material.decades))
		refs.otherChance.TextColor3 = Color3.fromHex(Materials.rarity(material).color)
	end
	local open = Run.canSwap(run)
	local faint = if open then 0 else 0.6
	button.BackgroundTransparency = if open then 0.08 else 0.55
	button.Active = open
	for _, line: TextLabel in { refs.otherWord, refs.otherName, refs.otherChance } do
		line.TextTransparency = faint
	end
	local cube = refs.otherCube:FindFirstChildOfClass("ViewportFrame")
	if cube then
		cube.ImageTransparency = faint
	end
end

-- Combo Up: the chevrons pop in bottom first beside the count, rise and fade.
local function popComboUp()
	comboUpStart = os.clock()
	for _, chevron in chevrons do
		chevron.scale.Scale = 0
	end
	local comboUp: CanvasGroup = refs.comboUp
	comboUp.GroupTransparency = 0
	comboUp.Visible = true
end

local function updateComboUp(now: number)
	if comboUpStart == 0 then
		return
	end
	local comboUp: CanvasGroup = refs.comboUp
	local t = now - comboUpStart
	if t >= COMBO_UP_LIFE then
		comboUpStart = 0
		comboUp.Visible = false
		return
	end
	for i, chevron in chevrons do
		local p = math.clamp((t - (i - 1) * CHEVRON_STAGGER) / CHEVRON_POP, 0, 1)
		-- out past full size and back (a back ease)
		local q = p - 1
		chevron.scale.Scale = if p <= 0 then 0 else 1 + 2.70158 * q * q * q + 1.70158 * q * q
	end
	-- just left of the count's text
	-- the count is centred in the box, each character about 0.28 of the
	-- box wide (TextBounds can't be trusted under the display text's zoom)
	local count: TextLabel = refs.comboCount
	local textLeft = 0.5 - math.min(0.5, (utf8.len(count.Text) or 2) * 0.14)
	local rise = 1 - (1 - t / COMBO_UP_LIFE) ^ 2
	comboUp.Position = UDim2.fromScale(textLeft - 0.03, 0.86 - COMBO_UP_RISE * rise)
	comboUp.GroupTransparency =
		math.clamp((t - (COMBO_UP_LIFE - COMBO_UP_FADE)) / COMBO_UP_FADE, 0, 1)
end

-- A strike: STRIKE swells, shakes and starts to wobble.
local function wobbleStrike()
	wobbleStart = os.clock()
	wobbleSide = -wobbleSide
	UI.pop(refs.strike, WOBBLE_POP)
end

-- Each frame while it wobbles: it rocks to and fro, each swing smaller,
-- while the jolt dies away, then it sits still where it belongs.
local function updateWobble(now: number)
	if wobbleStart == 0 then
		return
	end
	local strike: TextButton = refs.strike
	local t = now - wobbleStart
	if t >= WOBBLE_LIFE then
		wobbleStart = 0
		strike.Rotation = 0
		strike.Position = strikeHome
		return
	end
	strike.Rotation = wobbleSide
		* WOBBLE_TURN
		* math.exp(-t / WOBBLE_SETTLE)
		* math.sin(2 * math.pi * WOBBLE_RATE * t)
	local reach = SHAKE_PIXELS * math.max(0, 1 - t / SHAKE_LIFE)
	strike.Position = strikeHome
		+ UDim2.fromOffset(
			math.round(2 * reach * math.noise(t * SHAKE_SPEED, 0.5, wobbleStart)),
			math.round(2 * reach * math.noise(0.5, t * SHAKE_SPEED, wobbleStart))
		)
end

-- Each frame while the judgement bounces in: a damped spring takes it from
-- small and high up past full size, back under and settling, while it rocks
-- about its slant; then it sits still where it belongs.
local function updateJudgement(now: number)
	if judgeStart == 0 then
		return
	end
	local judgement: Frame = refs.judgement
	local scale = judgement:FindFirstChildOfClass("UIScale") :: UIScale
	local t = now - judgeStart
	if t >= JUDGE_LIFE then
		judgeStart = 0
		judgement.Visible = false
		scale.Scale = 1
		judgement.Position = JUDGE_HOME
		judgement.Rotation = JUDGE_TILT
		return
	end
	-- 1 at the start, then swinging either side of 0 and dying away
	refs.judgementWord.TextTransparency = math.clamp((t - 0.51) / 0.24, 0, 1)
	local spring = math.exp(-t / JUDGE_SETTLE) * math.cos(2 * math.pi * JUDGE_RATE * t)
	scale.Scale = 1 - (1 - JUDGE_START) * spring
	judgement.Position = JUDGE_HOME - UDim2.fromScale(0, JUDGE_DROP * spring)
	judgement.Rotation = JUDGE_TILT + judgeSide * JUDGE_TURN * spring
end

local function onFrame(dt: number)
	updateWobble(os.clock())
	updateJudgement(os.clock())
	if not gui.Enabled then
		return
	end
	local run, stats = State.run, State.runStats
	if State.outside or not run or not stats then
		refs.combo.Visible = false
		refs.other.Visible = false
		return
	end
	local now = Workspace:GetServerTimeNow()
	updateOther(run, stats)

	-- Combo
	local fill = Run.comboFillAt(run, now)
	shownFill += (fill - shownFill) * (1 - math.exp(-dt * 18))
	local count = Run.comboCountAt(run, now)
	refs.combo.Visible = count > 0 or shownFill > 0.02
	setText(refs.comboCount, `x{math.max(count, 1)}`)
	if count > shownCount then
		UI.pop(refs.combo, 1.18)
		if count > 1 then -- x1 is only the start of one
			popComboUp()
		end
	end
	shownCount = count
	updateComboUp(os.clock())

	-- The bench's luck: the hammer's own, with Luck potions and VIP
	setText(
		refs.luckValue,
		`LUCK {times(Run.luck(run, stats, now), Run.luckDecades(run, stats, now))}`
	)

	-- AUTO's caption: how rare a nail it takes, or that this one is yours
	-- (every one is with Follow-Through, a Growth Rings knot)
	local waiting = State.auto and not Run.canAuto(run, stats)
	local caption: TextLabel = refs.autoCaption
	setText(
		caption,
		if stats.follow and captionRoom >= #AUTO_FOLLOW
			then AUTO_FOLLOW
			elseif waiting or stats.follow then "Your strike!"
			else Format.reachCaption(
				Run.autoReach(stats),
				captionRoom,
				Run.autoReachDecades(stats)
			)
	)
	caption.TextColor3 = if waiting
		then AUTO_WAIT
		elseif State.auto then Color3.fromHex("#5A3410")
		else C.muted
end

-- The judgement: the hit's word in its colour. It bounces in on every
-- strike. An off-centre hit counts toward the ones that snap the nail.
local function showJudgement(outcome: StrikeOutcome)
	local style = QUALITY_TEXT[outcome.quality] or QUALITY_TEXT.Good
	local text = style.text
	local boss = State.run and State.run.boss
	JUDGE_HOME = if boss then UDim2.fromScale(0.5, 0.66) else UDim2.fromScale(0.5, 0.12)
	if outcome.wrongNail then
		text = "Wrong nail"
	end
	if
		not boss
		and not outcome.wrongNail
		and outcome.quality == "Off"
		and (outcome.offs or 0) > 0
	then
		text = `{text} {outcome.offs}/{Run.offSnap(State.runStats)}`
	end
	setText(refs.judgementWord, text)
	Forge.setFancyFill(refs.judgementWord, Forge.fancyFill(style.color))
	refs.judgement.Visible = true
	judgeStart = os.clock()
	judgeSide = -judgeSide
	updateJudgement(judgeStart)
end

local function onStruck(outcome: StrikeOutcome)
	if outcome.auto then
		UI.pop(refs.auto, 1.06)
	else
		wobbleStrike()
	end
	if outcome.snapped then
		refs.judgement.Visible = false
		judgeStart = 0
		if outcome.tornOut then
			return
		end
		-- the nail is lost, and its material with it: the next one comes
		showPopup("SNAPPED!", C.red, "Next nail coming up")
		return
	end
	if not outcome.bossWon then
		showJudgement(outcome)
	end
	if not outcome.auto and outcome.quality == "Perfect" then
		refs.flash.BackgroundTransparency = 0.6
		TweenService:Create(refs.flash, UI.Tweens.smooth, { BackgroundTransparency = 1 }):Play()
	end

	-- a finished nail needs no caption: the plank drops away and the next
	-- one slides in
	if outcome.nailCompleted then
		Sounds.play("reward", 0.9)
	end
end

-- Materials gathered: no pop-up, just a coin sound as the tally ticks up
-- (the material on the block shows in RarityBanner's banner).
local function onServerOutcome(outcome: StrikeOutcome)
	if #outcome.found > 0 then
		Sounds.play("coin", 1.1)
	end
end

---------------------------------------------------------------------------
-- Lifecycle
---------------------------------------------------------------------------
function Hud.init()
	build()
	Forge.flatten(gui) -- no borders inside borders
	Forge.floorText(gui) -- no set-size lettering under 11 pt, on a phone too
	State.Struck:Connect(onStruck)
	State.ServerOutcome:Connect(onServerOutcome)
	State.TabChanged:Connect(layout)
	gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(layout)
	refs.auto:GetPropertyChangedSignal("AbsoluteSize"):Connect(fitAuto) -- it follows STRIKE
	State.OutsideChanged:Connect(layout)
	State.AutoChanged:Connect(styleAuto)
	-- at the bench the HUD shows notices; elsewhere the menu does
	State.Notice:Connect(function(message)
		if State.atBench() then
			toast(message, Color3.fromHex("#FF9F3C"))
		end
	end)
end

function Hud.start()
	layout()
	RunService.RenderStepped:Connect(onFrame)
end

return Hud
