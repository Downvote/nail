--!strict
-- The bench screen ("Work"), laid out like the mockup's strike screen: the
-- plank card (top left: what you are nailing and how many strikes it is
-- taking), the round pause button (top right), what's equipped (bottom
-- left), STRIKE (bottom centre) and the last hit (bottom right), all in the
-- mockup's dark plum glass. The slanted combo count sits left of the pause
-- button, and the chests the run has earned so far run down the left under
-- the plank card. There is no timing indicator: you read the swing off the
-- hammer itself. Pausing dims the screen and offers Resume and End run.
-- While training, the bottom shows your power and a Stop button, and each
-- blow's gain floats up off the nail.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage.Shared
local Config = require(Shared.Config)
local Types = require(Shared.Types)
local Run = require(Shared.Logic.Run)
local Materials = require(Shared.Logic.Materials)
local Hammers = require(Shared.Logic.Hammers)
local Format = require(Shared.Logic.Format)
local Training = require(Shared.Logic.Training)
local BlockLooks = require(Shared.BlockLooks)

local Client = script.Parent.Parent
local State = require(Client.State)
local UI = require(Client.UI)
local Forge = require(Client.Forge)
local Actions = require(Client.Actions)
local Sounds = require(Client.Sounds)
local HammerModel = require(Client.HammerModel)
local RunController = require(script.Parent.RunController)
local StationRenderer = require(script.Parent.StationRenderer)

type StrikeOutcome = Types.StrikeOutcome
type MaterialDef = Types.MaterialDef

local C = Forge.C

-- The last-hit badge: the word, and the star's fill and rim.
local QUALITY_TEXT: { [string]: { text: string, color: Color3, rim: Color3 } } = {
	Perfect = {
		text = "Perfect!",
		color = Color3.fromHex("#FFD84A"),
		rim = Color3.fromHex("#E39A1E"),
	},
	Good = { text = "Good!", color = Color3.fromHex("#9BE06A"), rim = Color3.fromHex("#4E9A2A") },
	Off = {
		text = "Off center",
		color = Color3.fromHex("#FFB25A"),
		rim = Color3.fromHex("#C8661C"),
	},
	Miss = { text = "Miss", color = Color3.fromHex("#F07A62"), rim = Color3.fromHex("#A8382A") },
}

-- The mockup's HUD pieces: dark plum glass with a faint lighter rim.
local GLASS = Color3.fromHex("#2D2029")
local GLASS_ALPHA = 0.16
local GLASS_EDGE = Color3.fromHex("#7D6674")
local SOFT_TEXT = Color3.fromHex("#D9CDD3") -- second lines ("6 / 10 strikes")
local GAIN_TEXT = "#F7D04E" -- "+10%"

-- What a block of each kind of material is called on the plank card.
local PIECE: { [string]: string } = {
	Wood = "Plank",
	WoodPlanks = "Plank",
	Brick = "Block",
	Concrete = "Slab",
	Granite = "Slab",
	DiamondPlate = "Plate",
	Metal = "Plate",
	Basalt = "Slab",
	CrackedLava = "Block",
}

-- Where the bottom row sits: above the tab bar in the menu, lower in a run.
local BOTTOM_MENU = 0.865
local BOTTOM_RUN = 0.987
-- The STRIKE button sits a touch higher than the corners, mid screen.
local STRIKE_X = 0.53
local STRIKE_LIFT = 0.019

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

-- The "+1" that pops by the nail each time a strike drives it: up and left
-- of the head (the hammer's handle is off to its right), toward the camera,
-- in studs. It pops, rises and fades.
local PLUS_FROM = Vector3.new(-1.35, 0.75, 0.6)
local PLUS_SIZE = UDim2.fromScale(1.2, 0.8) -- studs
local PLUS_RISE = 0.9
local PLUS_LIFE = 0.8
local PLUS_FADE = 0.3 -- the last part of it
local PLUS_COUNT = 3 -- shown at once at most (quick strikes reuse the oldest)

type Chevron = { scale: UIScale }
type Plus = {
	gui: BillboardGui,
	at: Attachment,
	label: TextLabel,
	scale: UIScale,
	start: number, -- os.clock() it popped (0: hidden)
}

local Hud = {}

local gui: ScreenGui
local refs: { [string]: any } = {}
local lastText: { [TextLabel]: string } = {}
local popupToken = 0
local bannerToken = 0
local shownFill = 0
local shownCount = 0
local equippedShown: Forge.Shown? = nil
local shownChests = -1 -- chests counted on the tally (-1: not counted yet)
local shownMaterial = 0 -- material index the plank card shows
local plankIcon: ViewportFrame? = nil
local chevrons: { Chevron } = {} -- bottom to top
local comboUpStart = 0 -- os.clock() the chevrons last popped (0: hidden)
local pluses: { Plus } = {}
local nextPlus = 1
type ChestChip = { frame: Frame, count: TextLabel }
local chestChips: { [string]: ChestChip } = {}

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

-- "Oak Plank", "Granite Slab", "Adamantite Block +2".
local function pieceName(material: MaterialDef): string
	local noun = PIECE[material.robloxMaterial] or "Block"
	local base, more = string.match(material.name, "^(.-)( %+%d+)$")
	if base and more then
		return `{base} {noun}{more}`
	end
	return `{material.name} {noun}`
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

-- The "+1"s, made once and reused: each a BillboardGui over everything,
-- on an attachment moved to where the nail was struck.
local function buildPluses(parent: Instance)
	for _ = 1, PLUS_COUNT do
		local at = Instance.new("Attachment")
		at.Name = "ProgressText"
		at.Parent = Workspace.Terrain
		local billboard = UI.new("BillboardGui", {
			Name = "ProgressText",
			Adornee = at,
			Size = PLUS_SIZE,
			AlwaysOnTop = true,
			LightInfluence = 0,
			ClipsDescendants = false,
			ResetOnSpawn = false,
			ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
			Enabled = false,
			Parent = parent,
		})
		local box = UI.new("Frame", {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.fromScale(1, 1),
			BackgroundTransparency = 1,
			Parent = billboard,
		})
		local scale = UI.new("UIScale", { Parent = box })
		local label = Forge.fancyText({
			Name = "Plus",
			Size = UDim2.fromScale(1, 1),
			TextXAlignment = Enum.TextXAlignment.Center,
			Text = "+1",
			Parent = box,
		}, {
			fill = ColorSequence.new({
				ColorSequenceKeypoint.new(0, Color3.fromHex("#FFF6CC")),
				ColorSequenceKeypoint.new(0.45, Color3.fromHex("#FAD65E")),
				ColorSequenceKeypoint.new(1, Color3.fromHex("#E9A82C")),
			}),
			outline = Forge.FANCY_INK,
			shadow = Forge.FANCY_SHADE,
			outlineScale = 0.09,
		})
		table.insert(pluses, { gui = billboard, at = at, label = label, scale = scale, start = 0 })
	end
end

local function build()
	gui = UI.screen("Hud", 5)

	-- The plank card: a darker tile with the block being nailed, its name,
	-- and the strikes taken on this nail over the strikes it will take at
	-- the combo you hold now.
	local plankCard = glass({
		Name = "PlankCard",
		Position = UDim2.fromScale(0.022, 0.115),
		Size = UDim2.fromScale(0.29, 0.15),
		Visible = false,
		Parent = gui,
	}, UI.corner(0.15))
	aspect(plankCard, 3.55)
	sizeLimit(540, 156).Parent = plankCard
	local plankTile = UI.new("Frame", {
		Name = "Tile",
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, 1, 0.5, 0),
		Size = UDim2.fromScale(1.13, 0.96),
		SizeConstraint = Enum.SizeConstraint.RelativeYY,
		BackgroundColor3 = GLASS,
		BackgroundTransparency = 0.25,
		Parent = plankCard,
	}, { UI.corner(0.15) })
	local plankName = Forge.text({
		Position = UDim2.fromScale(0.385, 0.1),
		Size = UDim2.fromScale(0.58, 0.36),
		TextStrokeTransparency = 1,
		Text = "",
		Parent = plankCard,
	})
	local plankStrikes = Forge.text({
		Position = UDim2.fromScale(0.385, 0.56),
		Size = UDim2.fromScale(0.58, 0.3),
		FontFace = Forge.Fonts.light,
		TextColor3 = SOFT_TEXT,
		TextStrokeTransparency = 1,
		Text = "",
		Parent = plankCard,
	})

	-- The chests this run will bring home, down the left side: the total on
	-- top, then a chip per kind found so far.
	local chestTally = UI.new("Frame", {
		Name = "ChestTally",
		Position = UDim2.fromScale(0.022, 0.3),
		Size = UDim2.fromScale(0.12, 0.42),
		BackgroundTransparency = 1,
		Visible = false,
		Parent = gui,
	}, {
		UI.new("UIListLayout", {
			Padding = UDim.new(0.018, 0),
			SortOrder = Enum.SortOrder.LayoutOrder,
		}),
		UI.new("UIAspectRatioConstraint", { AspectRatio = 0.5 }),
	})
	sizeLimit(176, 352).Parent = chestTally
	local tallyHead = glass({
		Name = "Total",
		Size = UDim2.fromScale(1, 0.2),
		LayoutOrder = 0,
		Parent = chestTally,
	}, UI.corner(0.22))
	Forge.icon("chest", {
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.fromScale(0.07, 0.5),
		Size = UDim2.fromScale(0.62, 0.62),
		SizeConstraint = Enum.SizeConstraint.RelativeYY,
		Color = C.cream,
		Accent = C.goldText,
		Parent = tallyHead,
	})
	Forge.text({
		Position = UDim2.fromScale(0.36, 0.14),
		Size = UDim2.fromScale(0.6, 0.3),
		FontFace = Forge.Fonts.light,
		TextColor3 = SOFT_TEXT,
		TextStrokeTransparency = 1,
		Text = "Chests",
		Parent = tallyHead,
	})
	local chestTotal = Forge.fancyText({
		Position = UDim2.fromScale(0.36, 0.42),
		Size = UDim2.fromScale(0.6, 0.46),
		Text = "0",
		Parent = tallyHead,
	}, {
		fill = Forge.fancyFill(C.goldText),
		outline = Forge.FANCY_INK,
		shadow = Forge.FANCY_SHADE,
		outlineScale = 0.08,
	})
	for _, chest in Config.CHESTS do
		local color = UI.hex(chest.color)
		local chip = glass({
			Name = chest.id,
			Size = UDim2.fromScale(0.86, 0.14),
			LayoutOrder = chest.order,
			Visible = false,
			Parent = chestTally,
		}, UI.corner(0.25))
		local box = UI.new("Frame", {
			AnchorPoint = Vector2.new(0, 0.5),
			Position = UDim2.fromScale(0.05, 0.5),
			Size = UDim2.fromScale(0.74, 0.74),
			SizeConstraint = Enum.SizeConstraint.RelativeYY,
			BackgroundColor3 = color:Lerp(C.ink, 0.55),
			Parent = chip,
		}, { UI.cornerPx(6), UI.stroke(color, 1.5, 0.15) })
		Forge.icon("chest", {
			Position = UDim2.fromScale(0.12, 0.12),
			Size = UDim2.fromScale(0.76, 0.76),
			Color = C.cream,
			Accent = color,
			Parent = box,
		})
		Forge.text({
			Position = UDim2.fromScale(0.36, 0.1),
			Size = UDim2.fromScale(0.36, 0.8),
			FontFace = Forge.Fonts.body,
			TextColor3 = color:Lerp(Color3.new(1, 1, 1), 0.35),
			TextStrokeTransparency = 1,
			Text = chest.name,
			Parent = chip,
		})
		local count = Forge.text({
			AnchorPoint = Vector2.new(1, 0),
			Position = UDim2.fromScale(0.95, 0.1),
			Size = UDim2.fromScale(0.25, 0.8),
			TextXAlignment = Enum.TextXAlignment.Right,
			Text = "x0",
			Parent = chip,
		})
		chestChips[chest.id] = { frame = chip, count = count }
	end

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

	-- Equipped: as in the mockup, a round dark badge with the hammer in it
	-- (held still, head up, handle to the lower left), and a glass pill
	-- running out behind it with "Equipped:" over the hammer's name.
	local equipped = UI.new("Frame", {
		Name = "Equipped",
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.fromScale(0.012, BOTTOM_MENU),
		Size = UDim2.fromScale(0.22, 0.126),
		BackgroundTransparency = 1,
		Parent = gui,
	})
	aspect(equipped, 2.93)
	sizeLimit(400, 132).Parent = equipped
	local equippedPill = glass({
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.fromScale(0.12, 0.5),
		Size = UDim2.fromScale(0.88, 0.86),
		Parent = equipped,
	}, UI.corner(0.3))
	Forge.text({
		Position = UDim2.fromScale(0.373, 0.13),
		Size = UDim2.fromScale(0.6, 0.36),
		FontFace = Forge.Fonts.light,
		TextColor3 = SOFT_TEXT,
		TextStrokeTransparency = 1,
		Text = "Equipped:",
		Parent = equippedPill,
	})
	local equippedName = Forge.text({
		Position = UDim2.fromScale(0.373, 0.5),
		Size = UDim2.fromScale(0.6, 0.38),
		TextStrokeTransparency = 1,
		Text = "",
		Parent = equippedPill,
	})
	local equippedBadge = UI.new("Frame", {
		Name = "Badge",
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.fromScale(0, 0.5),
		Size = UDim2.fromScale(1, 1),
		SizeConstraint = Enum.SizeConstraint.RelativeYY,
		BackgroundColor3 = Color3.fromHex("#271B23"),
		BackgroundTransparency = 0.08,
		ZIndex = 2,
		Parent = equipped,
	}, { UI.corner(0.5), UI.stroke(GLASS_EDGE, 1.5, 0.35) })
	local equippedIcon = UI.new("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(0.84, 0.84),
		BackgroundTransparency = 1,
		ZIndex = 2,
		Parent = equippedBadge,
	})
	-- the little spark by the handle, as on the mockup's hammer icon
	Forge.icon("sparkle", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.8, 0.78),
		Size = UDim2.fromScale(0.3, 0.3),
		Color = Color3.fromHex("#FFC74A"),
		Accent = Color3.fromHex("#FFE08A"),
		ZIndex = 3,
		Parent = equippedBadge,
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
		strikeShadow.Visible = strike.Visible
	end
	strike:GetPropertyChangedSignal("AbsoluteSize"):Connect(followStrike)
	strike:GetPropertyChangedSignal("Position"):Connect(followStrike)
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

	-- The last hit, bottom right: a star and "Perfect! +10%" (how far that
	-- strike drove the nail). Shown from the first strike of a run.
	local lastHit = glass({
		Name = "LastHit",
		AnchorPoint = Vector2.new(1, 1),
		Position = UDim2.fromScale(0.985, BOTTOM_RUN),
		Size = UDim2.fromScale(0.19, 0.072),
		Visible = false,
		Parent = gui,
	}, UI.corner(0.25))
	aspect(lastHit, 4.55)
	sizeLimit(340, 76).Parent = lastHit
	local lastHitStar = Forge.icon("star", {
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.fromScale(0.04, 0.5),
		Size = UDim2.fromScale(0.86, 0.86),
		SizeConstraint = Enum.SizeConstraint.RelativeYY,
		Color = QUALITY_TEXT.Perfect.rim,
		Accent = QUALITY_TEXT.Perfect.color,
		Weight = 0.7,
		Parent = lastHit,
	})
	local lastHitText = Forge.text({
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.fromScale(0.25, 0.5),
		Size = UDim2.fromScale(0.72, 0.56),
		RichText = true,
		TextStrokeTransparency = 1,
		Text = "",
		Parent = lastHit,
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

	pluses = {}
	buildPluses(gui.Parent :: Instance)

	refs = {
		plankCard = plankCard,
		plankTile = plankTile,
		plankName = plankName,
		plankStrikes = plankStrikes,
		lastHit = lastHit,
		lastHitStar = lastHitStar,
		lastHitText = lastHitText,
		pauseButton = pauseButton,
		pauseShade = pauseShade,
		chestTally = chestTally,
		chestTotal = chestTotal,
		combo = combo,
		comboCount = comboCount,
		comboUp = comboUp,
		barFill = barFill,
		equipped = equipped,
		equippedIcon = equippedIcon,
		equippedName = equippedName,
		strike = strike,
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
	refs.strike.Position = UDim2.fromScale(STRIKE_X, bottom - STRIKE_LIFT)
	refs.equipped.Position = UDim2.fromScale(0.012, bottom)
	refs.plankCard.Visible = mode == "run"
	refs.pauseButton.Visible = mode == "run"
	refs.chestTally.Visible = mode == "run" and shownChests > 0
	refs.strike.Visible = mode ~= "starting" and not training
	refs.trainPanel.Visible = training
	if mode ~= "run" then
		refs.lastHit.Visible = false
		refs.pauseShade.Visible = false
	end
end

local function refreshPower()
	local power = State.power()
	setText(
		refs.trainPower,
		`{Format.number(power)} <font color="#E2CDCA">power  ·  strikes {Format.mult(
			Training.multiplier(power)
		)}</font>`
	)
end

-- A training blow landed: its gain floats up off the nail and fades.
local function onTrainBlow(gain: number)
	if State.mode ~= "train" then
		return
	end
	refreshPower()
	UI.pop(refs.trainPanel, 1.04)
	local amount = if gain < 100
		then (string.format("%.1f", gain):gsub("%.0$", ""))
		else Format.number(gain)
	local label = Forge.text({
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5 + (math.random() - 0.5) * 0.06, 0.42),
		Size = UDim2.fromScale(0.16, 0.055),
		TextXAlignment = Enum.TextXAlignment.Center,
		TextColor3 = C.goldText,
		TextStrokeTransparency = 0,
		Text = `+{amount}`,
		Parent = refs.floaters,
	})
	UI.pop(label, 1.4)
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

local function refreshEquipped()
	local hammer = State.equippedHammer()
	if not hammer then
		return
	end
	setText(refs.equippedName, Hammers.template(hammer).name)
	equippedShown = Forge.reshow(equippedShown, hammer, 1, {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(1, 1),
		Parent = refs.equippedIcon,
	})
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

-- A "+1" by the nail head for a strike that drove the nail.
local function popPlus(at: Vector3)
	if State.mode ~= "run" or not gui.Enabled or #pluses == 0 then
		return
	end
	local plus = pluses[nextPlus]
	nextPlus = nextPlus % #pluses + 1
	plus.at.WorldPosition = at + PLUS_FROM
	plus.gui.StudsOffsetWorldSpace = Vector3.zero
	plus.scale.Scale = 0.5
	plus.label.TextTransparency = 0
	plus.start = os.clock()
	plus.gui.Enabled = true
end

-- Each frame: a "+1" pops up past full size, settles, rises and fades.
local function updatePluses(now: number)
	local shown = gui.Enabled and State.mode == "run"
	for _, plus in pluses do
		if plus.start > 0 then
			local t = now - plus.start
			if t >= PLUS_LIFE or not shown then
				plus.start = 0
				plus.gui.Enabled = false
			else
				local p = t / PLUS_LIFE
				plus.gui.StudsOffsetWorldSpace = Vector3.new(0, PLUS_RISE * (1 - (1 - p) ^ 2), 0)
				plus.scale.Scale = if t < 0.1
					then 0.5 + 0.75 * t / 0.1
					else 1.25 - 0.25 * math.min(1, (t - 0.1) / 0.12)
				if t > PLUS_LIFE - PLUS_FADE then
					plus.label.TextTransparency = (t - (PLUS_LIFE - PLUS_FADE)) / PLUS_FADE
				end
			end
		end
	end
end

local function onFrame(dt: number)
	updatePluses(os.clock())
	if not gui.Enabled then
		return
	end
	-- held still, as the mockup's icon is (gears and trims still move)
	Forge.turn(equippedShown, true, os.clock(), 0.7, 0)

	local run = State.run
	if State.mode ~= "run" or not run then
		refs.combo.Visible = false
		return
	end
	local now = Workspace:GetServerTimeNow()
	refs.pauseShade.Visible = run.active and run.pausedAt > 0

	-- Plank card: the block, its name, and strikes so far over strikes in all
	-- (those still to come counted as perfect hits at the combo you hold).
	if run.materialIndex ~= shownMaterial then
		shownMaterial = run.materialIndex
		local material = Materials.get(run.materialIndex)
		if plankIcon then
			plankIcon:Destroy()
		end
		-- drawn as the bench dresses the block (BlockLooks)
		plankIcon = Forge.plankIcon(BlockLooks.forIcon(material), {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.fromScale(0.94, 0.94),
			Parent = refs.plankTile,
		})
		setText(refs.plankName, pieceName(material))
	end
	local stats = State.runStats
	local left = if stats then Run.strikesLeft(run, stats, now) else 0
	local total = run.nailStrikes + (if left < math.huge then left else 0)
	setText(refs.plankStrikes, `{run.nailStrikes} / {total} strikes`)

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

	-- Chest tally: recount only when the run's chests change.
	local earned = #run.chestsEarned
	if earned ~= shownChests then
		local counts: { [string]: number } = {}
		for _, chestId in run.chestsEarned do
			counts[chestId] = (counts[chestId] or 0) + 1
		end
		for chestId, chip in chestChips do
			local n = counts[chestId] or 0
			chip.frame.Visible = n > 0
			setText(chip.count, `x{n}`)
		end
		setText(refs.chestTotal, tostring(earned))
		refs.chestTally.Visible = State.mode == "run" and earned > 0
		if earned > shownChests and shownChests >= 0 then
			UI.pop(refs.chestTally, 1.08)
		end
		shownChests = earned
	end
end

-- The last-hit badge: the star in the hit's colour, its word, and how far
-- it drove the nail. It pops on every strike.
local function showLastHit(outcome: StrikeOutcome)
	local style = QUALITY_TEXT[outcome.quality] or QUALITY_TEXT.Good
	local gain = outcome.depthGained * 100
	local amount = if gain <= 0
		then ""
		elseif gain < 9.95 then string.format("%.1f", gain)
		else string.format("%d", math.floor(gain + 0.5))
	local tail = if gain > 0 then ` <font color="{GAIN_TEXT}">+{amount}%</font>` else ""
	setText(refs.lastHitText, style.text .. tail)
	Forge.recolorIcon(refs.lastHitStar, style.rim, style.color)
	refs.lastHit.Visible = true
	UI.pop(refs.lastHit, 1.12)
end

local function onStruck(outcome: StrikeOutcome)
	if outcome.snapped then
		showPopup("SNAPPED!", C.red, "The nail broke")
		showBanner("RUN OVER", C.red, 1.2)
		return
	end
	showLastHit(outcome)

	local run = State.run
	if outcome.nailCompleted and run then
		local material = Materials.get(run.materialIndex)
		showBanner(`NAIL DRIVEN!  Next: {string.upper(material.name)}`, C.goldText, 1.4)
		Sounds.play("reward", 0.9)
	end
end

-- A chest found: no pop-up, just a coin sound as the tally ticks up.
local function onServerOutcome(outcome: StrikeOutcome)
	if #outcome.chests > 0 then
		Sounds.play("coin", 1.1)
	end
end

local function onModeChanged(mode: State.Mode)
	if mode == "run" then
		shownFill = 0
		shownCount = 0
		shownChests = -1
		shownMaterial = 0
		refs.lastHit.Visible = false
		comboUpStart = 0
		refs.comboUp.Visible = false
		local run = State.run
		if run and run.nailsDriven == 0 then
			showBanner("GET READY...", C.cream, 1.2)
		end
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
	State.Struck:Connect(onStruck)
	State.ServerOutcome:Connect(onServerOutcome)
	State.ModeChanged:Connect(onModeChanged)
	State.TabChanged:Connect(layout)
	State.OverlayChanged:Connect(layout)
	State.ProfileChanged:Connect(refreshEquipped)
	State.TrainBlow:Connect(onTrainBlow)
	StationRenderer.ProgressMade:Connect(popPlus)
	State.PowerChanged:Connect(function()
		if State.mode == "train" then
			refreshPower()
		end
	end)
	-- the equipped hammer's Creator Store model arrived: swap the preview
	HammerModel.LibraryChanged:Connect(refreshEquipped)
	State.Notice:Connect(function(message)
		if gui.Enabled and State.mode == "run" then
			toast(message, Color3.fromHex("#FF9F3C"))
		end
	end)
end

function Hud.start()
	layout()
	refreshEquipped()
	RunService.RenderStepped:Connect(onFrame)
end

return Hud
