--!strict
-- The bench screen ("Work"), laid out like the mockup's strike screen: the
-- round pause button (top right) and STRIKE (bottom centre, shaking and
-- wobbling with every strike), in the mockup's dark plum glass, and the last
-- hit's judgement bouncing in at the top centre. The slanted combo
-- count sits left of the pause button; top left, the materials the run has
-- gathered for crafting and, under them, the run's luck as it climbs (a
-- clover and x2.4) and, with a recipe boosted, the materials it makes twice
-- as likely. There is no timing indicator: you read the swing
-- off the hammer itself. Pausing dims the screen and offers Resume and
-- End run.
-- While training, the bottom shows your power and a Stop button, and each
-- blow's gain floats up off the nail.
-- Between runs, Plaza (bottom right) walks you out into the plaza; out
-- there, Workshop takes STRIKE's place and brings you back.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage.Shared
local Config = require(Shared.Config)
local Types = require(Shared.Types)
local Run = require(Shared.Logic.Run)
local Format = require(Shared.Logic.Format)
local Training = require(Shared.Logic.Training)
local Hammers = require(Shared.Logic.Hammers)
local Levels = require(Shared.Logic.Levels)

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

-- The judgement sits at the top centre in the combo's display type, slanted
-- like it. Every strike it bounces in: it springs up from small, past full
-- size and back a few times, dropping in from above and rocking as it does.
local JUDGE_HOME = UDim2.fromScale(0.5, 0.02)
local JUDGE_TILT = -5 -- degrees, at rest
local JUDGE_START = 0.35 -- its size as it appears
local JUDGE_DROP = 0.05 -- it starts this far up (of the screen's height)
local JUDGE_TURN = 8 -- degrees it rocks at first, alternate sides each strike
local JUDGE_RATE = 3.2 -- bounces a second
local JUDGE_SETTLE = 0.12 -- each bounce dies to about a third every this many seconds
local JUDGE_LIFE = 0.75 -- then it sits still

-- The mockup's HUD pieces: dark plum glass with a faint lighter rim.
local GLASS = Color3.fromHex("#2D2029")
local GLASS_ALPHA = 0.16
local GLASS_EDGE = Color3.fromHex("#7D6674")

-- Where the bottom row sits: above the tab bar in the menu, lower in a run.
local BOTTOM_MENU = 0.865
local BOTTOM_RUN = 0.987
-- The STRIKE button sits a touch higher than the corners, mid screen.
local STRIKE_X = 0.5
local STRIKE_LIFT = 0.019
-- Every strike shakes STRIKE and sets it wobbling: it jolts about for a
-- moment while it rocks side to side, each swing smaller, and settles. The
-- first swing goes the other way from the last strike's.
local WOBBLE_LIFE = 0.55
local WOBBLE_TURN = 9 -- degrees, at the first swing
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
local bannerToken = 0
local shownFill = 0
local shownCount = 0
local shownFound = -1 -- materials counted on the tally (-1: not counted yet)
local shownBoostSeed: number? = nil -- the run whose boost line is up
local chevrons: { Chevron } = {} -- bottom to top
local comboUpStart = 0 -- os.clock() the chevrons last popped (0: hidden)
local strikeHome = UDim2.new() -- where STRIKE sits when still
local wobbleStart = 0 -- os.clock() STRIKE last started wobbling (0: still)
local wobbleSide = 1
local judgeStart = 0 -- os.clock() the judgement last bounced in (0: still)
local judgeSide = 1

local function setText(label: TextLabel, text: string)
	if lastText[label] ~= text then
		lastText[label] = text
		label.Text = text
	end
end

-- x1.4 under ten, then whole: x24, x1,250
local function luckText(luck: number): string
	if luck < 10 then
		return string.format("x%.1f", luck)
	end
	return "x" .. Format.grouped(math.floor(luck + 0.5))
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

	-- The materials this run has gathered for crafting (one per material
	-- broken), top left: a pile of cubes and the total, straight on the scene
	-- with no panel behind them. The icon has a dark copy dropped behind it,
	-- like the display type's hard shadow, so it reads on the bright sky.
	local chestTally = UI.new("Frame", {
		Name = "MaterialTally",
		Position = UDim2.fromScale(0.022, 0.115),
		Size = UDim2.fromScale(0.12, 0.05),
		BackgroundTransparency = 1,
		Visible = false,
		Parent = gui,
	}, {
		UI.new("UIAspectRatioConstraint", { AspectRatio = 2.4 }),
	})
	sizeLimit(176, 74).Parent = chestTally
	for _, shadow in { true, false } do
		Forge.icon("cubes", {
			Name = if shadow then "CubesShadow" else "Cubes",
			AnchorPoint = Vector2.new(0, 0.5),
			Position = UDim2.fromScale(0, 0.5)
				+ (if shadow then UDim2.fromOffset(2, 3) else UDim2.new()),
			Size = UDim2.fromScale(1, 1),
			SizeConstraint = Enum.SizeConstraint.RelativeYY,
			Color = if shadow then C.ink else C.cream,
			Accent = if shadow then C.ink else C.goldText,
			Weight = 1.1,
			ZIndex = if shadow then 1 else 2,
			Parent = chestTally,
		})
	end
	local chestTotal = Forge.fancyText({
		Position = UDim2.fromScale(0.48, 0.04),
		Size = UDim2.fromScale(0.52, 0.92),
		TextXAlignment = Enum.TextXAlignment.Left,
		Text = "0",
		ZIndex = 2,
		Parent = chestTally,
	}, {
		fill = Forge.fancyFill(C.goldText),
		outline = Forge.FANCY_INK,
		shadow = Forge.FANCY_SHADE,
		outlineScale = 0.08,
	})

	-- The run's luck under the tally: a clover and x2.4, in the same type.
	local luck = UI.new("Frame", {
		Name = "Luck",
		Position = UDim2.fromScale(0.022, 0.175),
		Size = UDim2.fromScale(0.12, 0.05),
		BackgroundTransparency = 1,
		Visible = false,
		Parent = gui,
	}, {
		UI.new("UIAspectRatioConstraint", { AspectRatio = 2.4 }),
	})
	sizeLimit(176, 74).Parent = luck
	for _, shadow in { true, false } do
		Forge.icon("clover", {
			Name = if shadow then "CloverShadow" else "Clover",
			AnchorPoint = Vector2.new(0, 0.5),
			Position = UDim2.fromScale(0, 0.5)
				+ (if shadow then UDim2.fromOffset(2, 3) else UDim2.new()),
			Size = UDim2.fromScale(0.9, 0.9),
			SizeConstraint = Enum.SizeConstraint.RelativeYY,
			Color = if shadow then C.ink else Color3.fromHex("#8EE06A"),
			Accent = if shadow then C.ink else Color3.fromHex("#D8FFB0"),
			Weight = 1.1,
			ZIndex = if shadow then 1 else 2,
			Parent = luck,
		})
	end
	local luckValue = Forge.fancyText({
		Position = UDim2.fromScale(0.44, 0.04),
		Size = UDim2.fromScale(0.56, 0.92),
		TextXAlignment = Enum.TextXAlignment.Left,
		Text = "x1",
		ZIndex = 2,
		Parent = luck,
	}, {
		fill = Forge.fancyFill(Color3.fromHex("#B6F08A")),
		outline = Forge.FANCY_INK,
		shadow = Forge.FANCY_SHADE,
		outlineScale = 0.08,
	})

	-- the boosted recipe's materials under the luck: "x2 Topaz, Jade"
	local boostLine = Forge.text({
		Name = "Boost",
		Position = UDim2.fromScale(0.022, 0.228),
		Size = UDim2.fromScale(0.2, 0.03),
		TextXAlignment = Enum.TextXAlignment.Left,
		FontFace = Forge.Fonts.title,
		TextColor3 = Color3.fromHex("#FFD650"),
		TextStrokeTransparency = 0.2,
		Text = "",
		Visible = false,
		Parent = gui,
	})

	-- Combo: like the mockup, slanted display text, a cream "Combo" over a
	-- gold count, each with a dark outline and a hard shadow; a thin bar
	-- under it shows the combo draining. Top right, left of the pause button.
	local combo = UI.new("Frame", {
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.fromScale(0.895, 0.03),
		Size = UDim2.fromScale(0.2, 0.21),
		BackgroundTransparency = 1,
		Rotation = -11,
		Visible = false,
		Parent = gui,
	})
	sizeLimit(300, 320).Parent = combo
	UI.new("UIAspectRatioConstraint", { AspectRatio = 0.95, Parent = combo })
	local ink, shade = Forge.FANCY_INK, Forge.FANCY_SHADE
	Forge.fancyText({
		Name = "ComboWord",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.fromScale(1, 0),
		Size = UDim2.fromScale(1, 0.32),
		Rotation = -5,
		TextXAlignment = Enum.TextXAlignment.Right,
		Text = "Combo",
		ZIndex = 2,
		Parent = combo,
	}, {
		fill = ColorSequence.new(Color3.fromHex("#FFFFFF"), Color3.fromHex("#E6DED4")),
		outline = ink,
		shadow = shade,
		outlineScale = 0.085,
	})
	local comboCount = Forge.fancyText({
		Name = "ComboCount",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.fromScale(0.97, 0.3),
		Size = UDim2.fromScale(1, 0.56),
		TextXAlignment = Enum.TextXAlignment.Right,
		Text = "x1",
		ZIndex = 2,
		Parent = combo,
	}, {
		fill = ColorSequence.new({
			ColorSequenceKeypoint.new(0, Color3.fromHex("#FFF6CC")),
			ColorSequenceKeypoint.new(0.45, Color3.fromHex("#FAD65E")),
			ColorSequenceKeypoint.new(1, Color3.fromHex("#E9A82C")),
		}),
		outline = ink,
		shadow = shade,
		outlineScale = 0.085,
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
	local barBack = UI.new("Frame", {
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.fromScale(0.94, 0.9),
		Size = UDim2.fromScale(0.66, 0.05),
		BackgroundColor3 = C.ink,
		BackgroundTransparency = 0.35,
		Parent = combo,
	}, { UI.corner(1), UI.stroke(C.line, 1.5, 0.3) })
	local barFill = UI.new("Frame", {
		Size = UDim2.fromScale(0, 1),
		BackgroundColor3 = Color3.new(1, 1, 1),
		Parent = barBack,
	}, {
		UI.corner(1),
		UI.new("UIGradient", { Color = ColorSequence.new(C.goldText, Color3.fromHex("#FF8A2A")) }),
	})

	-- STRIKE: starts a run from the bench, then strikes. It strikes on press,
	-- not release, so the timing is yours. The mockup's dark glass pill with
	-- a soft shadow, a mouse beside the word (a tapping hand on touch
	-- screens).
	local strike = glass({
		Name = "Strike",
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.fromScale(STRIKE_X, BOTTOM_MENU - STRIKE_LIFT),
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
	local strikeShadow = UI.new("Frame", {
		Name = "StrikeShadow",
		AnchorPoint = strike.AnchorPoint,
		BackgroundColor3 = C.ink,
		BackgroundTransparency = 0.7,
		ZIndex = 1,
		Parent = gui,
	}, { UI.corner(0.3) }) :: Frame
	local function followStrike()
		strikeShadow.Size = UDim2.fromOffset(strike.AbsoluteSize.X + 6, strike.AbsoluteSize.Y + 4)
		strikeShadow.Position = strike.Position + UDim2.fromOffset(0, 4)
		strikeShadow.Rotation = strike.Rotation
		strikeShadow.Visible = strike.Visible
	end
	strike:GetPropertyChangedSignal("AbsoluteSize"):Connect(followStrike)
	strike:GetPropertyChangedSignal("Position"):Connect(followStrike)
	strike:GetPropertyChangedSignal("Rotation"):Connect(followStrike)
	strike:GetPropertyChangedSignal("Visible"):Connect(followStrike)
	followStrike()
	local touchOnly = UserInputService.TouchEnabled and not UserInputService.MouseEnabled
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
		if State.mode == "run" then
			RunController.strike()
		elseif State.mode == "menu" then
			Sounds.play("click", 1.1)
			Actions.startRun()
		end
	end)

	-- Going out to the plaza (bottom right, at the bench between runs) and
	-- back in (where STRIKE sits, while outside): the same dark glass, an
	-- icon and a word.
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
	local plazaButton = travelButton("Plaza", "flag", "Plaza", {
		AnchorPoint = Vector2.new(1, 1),
		Position = UDim2.fromScale(0.982, BOTTOM_MENU - STRIKE_LIFT),
		Size = UDim2.fromScale(0.16, 0.09),
	})
	aspect(plazaButton, 2.9)
	sizeLimit(270, 93).Parent = plazaButton
	plazaButton.Activated:Connect(function()
		Sounds.play("click", 1.1)
		UI.pop(plazaButton, 0.93)
		Actions.goOutside()
	end)
	local homeButton = travelButton("Workshop", "home", "Workshop", {
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.fromScale(STRIKE_X, BOTTOM_MENU - STRIKE_LIFT),
		Size = UDim2.fromScale(0.24, 0.11),
	})
	aspect(homeButton, 3.35)
	sizeLimit(400, 119).Parent = homeButton
	homeButton.Activated:Connect(function()
		Sounds.play("click", 1.1)
		UI.pop(homeButton, 0.93)
		Actions.goHome()
	end)

	-- The last hit's judgement, top centre, in the combo's display type: the
	-- word filled with its colour. Shown from the first strike of a run; it
	-- bounces in on every strike (see updateJudgement).
	local judgement = UI.new("Frame", {
		Name = "Judgement",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = JUDGE_HOME,
		Size = UDim2.fromScale(0.3, 0.14),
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

	-- Pause: the mockup's round dark button at the top right.
	local pauseButton = glass({
		Name = "Pause",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.fromScale(0.982, 0),
		Size = UDim2.fromScale(0.122, 0.122),
		SizeConstraint = Enum.SizeConstraint.RelativeYY,
		AutoButtonColor = false,
		BackgroundTransparency = 0.1,
		Text = "",
		Visible = false,
		Parent = gui,
	}, UI.corner(0.5), "TextButton") :: TextButton
	sizeLimit(132, 132).Parent = pauseButton
	Forge.icon("pause", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(0.86, 0.86),
		Color = Color3.fromHex("#FBEFF2"),
		Parent = pauseButton,
	})
	pauseButton.Activated:Connect(function()
		Sounds.play("click", 1.2)
		UI.pop(pauseButton, 0.9)
		Actions.setPaused(true)
	end)

	-- Paused: the screen dims (and swallows clicks, so none strike) under a
	-- glass panel with Resume and End run.
	local pauseShade = UI.new("TextButton", {
		Name = "PauseShade",
		Size = UDim2.fromScale(1, 1),
		AutoButtonColor = false,
		BackgroundColor3 = C.ink,
		BackgroundTransparency = 0.45,
		Text = "",
		Visible = false,
		ZIndex = 20,
		Parent = gui,
	})
	local pausePanel = glass({
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.46),
		Size = UDim2.fromScale(0.3, 0.42),
		BackgroundTransparency = 0.06,
		Parent = pauseShade,
	}, UI.cornerPx(16))
	aspect(pausePanel, 1.15)
	sizeLimit(380, 330).Parent = pausePanel
	Forge.fancyText({
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, 0.08),
		Size = UDim2.fromScale(0.8, 0.22),
		TextXAlignment = Enum.TextXAlignment.Center,
		Text = "Paused",
		Parent = pausePanel,
	}, {
		fill = Forge.fancyFill(C.cream),
		outline = Forge.FANCY_INK,
		shadow = Forge.FANCY_SHADE,
	})
	local resume = Forge.button(
		{
			AnchorPoint = Vector2.new(0.5, 0),
			Position = UDim2.fromScale(0.5, 0.4),
			Size = UDim2.fromScale(0.74, 0.22),
			Text = "Resume",
			Parent = pausePanel,
		},
		"gold",
		function()
			Actions.setPaused(false)
		end
	)
	Forge.buttonIcon(resume, "play")
	local quit = Forge.button({
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, 0.68),
		Size = UDim2.fromScale(0.74, 0.18),
		Text = "End run",
		Parent = pausePanel,
	}, "dark", Actions.endRun)
	Forge.buttonIcon(quit, "close")

	-- Training: your power, what it does, and Stop.
	local trainPanel = Forge.panel({
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.fromScale(0.5, BOTTOM_RUN),
		Size = UDim2.fromScale(0.34, 0.095),
		Visible = false,
		Parent = gui,
	})
	sizeLimit(500, 84).Parent = trainPanel
	UI.new("UIScale", { Parent = trainPanel })
	Forge.icon("power", {
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.fromScale(0.035, 0.5),
		Size = UDim2.fromScale(0.62, 0.62),
		SizeConstraint = Enum.SizeConstraint.RelativeYY,
		Color = C.goldText,
		Accent = C.goldText,
		Parent = trainPanel,
	})
	Forge.text({
		Position = UDim2.fromScale(0.17, 0.12),
		Size = UDim2.fromScale(0.5, 0.3),
		FontFace = Forge.Fonts.body,
		TextColor3 = C.muted,
		Text = "TRAINING",
		Parent = trainPanel,
	})
	local trainPower = Forge.text({
		Position = UDim2.fromScale(0.17, 0.42),
		Size = UDim2.fromScale(0.52, 0.44),
		RichText = true,
		TextColor3 = C.goldText,
		Text = "",
		Parent = trainPanel,
	})
	local stopTraining = Forge.button(
		{
			AnchorPoint = Vector2.new(1, 0.5),
			Position = UDim2.fromScale(0.965, 0.5),
			Size = UDim2.fromScale(0.25, 0.66),
			Text = "Stop",
			Parent = trainPanel,
		},
		"dark",
		function()
			Sounds.play("click", 1)
			Actions.stopTraining()
		end
	)
	sizeLimit(130, 52).Parent = stopTraining
	local floaters = UI.new("Frame", {
		Name = "TrainGains",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Parent = gui,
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
	local banner = Forge.fancyText({
		Name = "Banner",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.2),
		Size = UDim2.fromScale(0.6, 0.07),
		TextXAlignment = Enum.TextXAlignment.Center,
		TextTransparency = 1,
		Parent = gui,
	}, {
		fill = Forge.fancyFill(C.goldText),
		outline = Forge.FANCY_INK,
		shadow = Forge.FANCY_SHADE,
	})
	local toasts = UI.new("Frame", {
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, 0.11),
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
		pauseButton = pauseButton,
		pauseShade = pauseShade,
		chestTally = chestTally,
		chestTotal = chestTotal,
		luck = luck,
		luckValue = luckValue,
		boostLine = boostLine,
		combo = combo,
		comboCount = comboCount,
		comboUp = comboUp,
		barFill = barFill,
		strike = strike,
		plazaButton = plazaButton,
		homeButton = homeButton,
		popup = popup,
		popupSub = popupSub,
		banner = banner,
		toasts = toasts,
		trainPanel = trainPanel,
		trainPower = trainPower,
		floaters = floaters,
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

local function showBanner(text: string, color: Color3, holdTime: number)
	bannerToken += 1
	local mine = bannerToken
	local banner: TextLabel = refs.banner
	banner.Text = text
	Forge.setFancyFill(banner, Forge.fancyFill(color))
	UI.pop(banner.Parent :: GuiObject, 1.3)
	fadeLabel(banner, holdTime, function()
		return bannerToken == mine
	end)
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
-- Lays out the bench screen for the menu (tab bar showing), a run or training.
local function layout()
	local mode = State.mode
	local training = mode == "train"
	gui.Enabled = (State.tab == "work" or State.atBench())
		and not State.overlay
		and mode ~= "summary"
	local bottom = if State.atBench() then BOTTOM_RUN else BOTTOM_MENU
	strikeHome = UDim2.fromScale(STRIKE_X, bottom - STRIKE_LIFT)
	refs.strike.Position = strikeHome
	refs.pauseButton.Visible = mode == "run"
	refs.chestTally.Visible = mode == "run" and shownFound > 0
	refs.luck.Visible = mode == "run"
	refs.boostLine.Visible = mode == "run" and refs.boostLine.Text ~= ""
	local outside = State.outside
	refs.strike.Visible = mode ~= "starting" and not training and not outside
	refs.plazaButton.Visible = mode == "menu" and not outside
	refs.homeButton.Visible = mode == "menu" and outside
	refs.trainPanel.Visible = training
	if mode ~= "run" then
		refs.judgement.Visible = false
		refs.pauseShade.Visible = false
	end
end

local function refreshPower()
	local hammer = State.equippedHammer()
	if not hammer then
		return
	end
	local level, exp = Hammers.level(hammer)
	local power = Hammers.power(hammer)
	local need = Levels.need(level)
	local progress = if need > 0 then `{Format.number(exp)}/{Format.number(need)} EXP` else "MAX"
	setText(
		refs.trainPower,
		`Lv {level} <font color="#E2CDCA">{progress}  ·  {Format.number(power)} power  ·  strikes {Format.mult(
			Training.multiplier(power)
		)}</font>`
	)
end

-- A training blow landed: its EXP floats up off the nail and fades, and a
-- new level pops bigger.
local function onTrainBlow(gain: number, levelsUp: number)
	if State.mode ~= "train" then
		return
	end
	refreshPower()
	UI.pop(refs.trainPanel, if levelsUp > 0 then 1.12 else 1.04)
	if gain <= 0 and levelsUp <= 0 then
		return
	end
	local label = Forge.text({
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5 + (math.random() - 0.5) * 0.06, 0.42),
		Size = UDim2.fromScale(0.16, 0.055),
		TextXAlignment = Enum.TextXAlignment.Center,
		TextColor3 = C.goldText,
		TextStrokeTransparency = 0,
		Text = if levelsUp > 0 then "LEVEL UP!" else `+{Format.number(gain)} EXP`,
		Parent = refs.floaters,
	})
	UI.pop(label, if levelsUp > 0 then 1.8 else 1.4)
	local rise = TweenInfo.new(1.1, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
	TweenService:Create(label, rise, {
		Position = label.Position - UDim2.fromScale(0, 0.12),
		TextTransparency = 1,
		TextStrokeTransparency = 1,
	}):Play()
	task.delay(rise.Time, function()
		label:Destroy()
	end)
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
	-- just left of the count's text, which is right-aligned
	local count: TextLabel = refs.comboCount
	local width = (refs.combo :: Frame).AbsoluteSize.X
	local textLeft = 0.97 - (if width > 0 then count.TextBounds.X / width else 0.4)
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
		scale.Scale = 1
		judgement.Position = JUDGE_HOME
		judgement.Rotation = JUDGE_TILT
		return
	end
	-- 1 at the start, then swinging either side of 0 and dying away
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
	local run = State.run
	if State.mode ~= "run" or not run then
		refs.combo.Visible = false
		return
	end
	local now = Workspace:GetServerTimeNow()
	refs.pauseShade.Visible = run.active and run.pausedAt > 0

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
	refs.barFill.Size = UDim2.fromScale(math.clamp(shownFill, 0, 1), 1)

	-- The run's luck, as it climbs with every break (and a frenzy's)
	local stats = State.runStats
	if stats then
		setText(refs.luckValue, luckText(Run.luck(run, stats, now)))
	end

	-- The boost line: once a run
	if run.seed ~= shownBoostSeed then
		shownBoostSeed = run.seed
		local names: { string } = {}
		for _, id in run.boost or {} do
			local material = Config.MATERIAL_BY_ID[id]
			if material then
				table.insert(names, material.name)
			end
		end
		setText(refs.boostLine, if #names > 0 then `x2 {table.concat(names, ", ")}` else "")
		refs.boostLine.Visible = #names > 0
	end

	-- Material tally: only when the run's finds change.
	local earned = #run.found
	if earned ~= shownFound then
		setText(refs.chestTotal, tostring(earned))
		refs.chestTally.Visible = State.mode == "run" and earned > 0
		if earned > shownFound and shownFound >= 0 then
			UI.pop(refs.chestTally, 1.08)
		end
		shownFound = earned
	end
end

-- The judgement: the hit's word in its colour. It bounces in on every
-- strike. An off-centre hit counts toward the ones that snap the nail.
local function showJudgement(outcome: StrikeOutcome)
	local style = QUALITY_TEXT[outcome.quality] or QUALITY_TEXT.Good
	local text = style.text
	if outcome.quality == "Off" and (outcome.offs or 0) > 0 then
		text = `{text} {outcome.offs}/{Config.OFF_SNAP}`
	end
	setText(refs.judgementWord, text)
	Forge.setFancyFill(refs.judgementWord, Forge.fancyFill(style.color))
	refs.judgement.Visible = true
	judgeStart = os.clock()
	judgeSide = -judgeSide
	updateJudgement(judgeStart)
end

local function onStruck(outcome: StrikeOutcome)
	wobbleStrike()
	if outcome.snapped then
		-- the run is over: the rewards screen follows on its own
		showPopup("SNAPPED!", C.red, "The nail broke")
		return
	end
	showJudgement(outcome)

	-- a finished nail needs no caption: the plank drops away and the next
	-- one slides in
	if outcome.nailCompleted then
		Sounds.play("reward", 0.9)
	end
end

-- Materials gathered: no pop-up, just a coin sound as the tally ticks up
-- (the next material's reveal is MaterialReveal's).
local function onServerOutcome(outcome: StrikeOutcome)
	if #outcome.found > 0 then
		Sounds.play("coin", 1.1)
	end
end

local function onModeChanged(mode: State.Mode)
	if mode == "run" then
		shownFill = 0
		shownCount = 0
		shownFound = -1
		refs.judgement.Visible = false
		judgeStart = 0
		comboUpStart = 0
		refs.comboUp.Visible = false
	elseif mode == "train" then
		refreshPower()
		showBanner("TRAINING", C.goldText, 1)
	end
	layout()
end

---------------------------------------------------------------------------
-- Lifecycle
---------------------------------------------------------------------------
function Hud.init()
	build()
	Forge.flatten(gui) -- no borders inside borders
	State.Struck:Connect(onStruck)
	State.ServerOutcome:Connect(onServerOutcome)
	State.ModeChanged:Connect(onModeChanged)
	State.TabChanged:Connect(layout)
	State.OverlayChanged:Connect(layout)
	State.OutsideChanged:Connect(layout)
	State.TrainBlow:Connect(onTrainBlow)
	State.PowerChanged:Connect(function()
		if State.mode == "train" then
			refreshPower()
		end
	end)
	State.Notice:Connect(function(message)
		if gui.Enabled and State.mode == "run" then
			toast(message, Color3.fromHex("#FF9F3C"))
		end
	end)
end

function Hud.start()
	layout()
	RunService.RenderStepped:Connect(onFrame)
end

return Hud
