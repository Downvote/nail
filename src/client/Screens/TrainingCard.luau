--!strict
-- The Training tab, after the Training mockup: the title up top, "Your
-- Power" on the left (the big number, the strike power it gives and a bar to
-- the next half step), "Training With" on the right (the equipped hammer),
-- and in the middle, over the bench, how fast this hammer trains and the big
-- yellow Start Training button. The bench stays sharp behind it all.
-- START TRAINING sends you to the bench, where the hammer works a practice
-- nail on its own (see Actions.startTraining).

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Shared
local Config = require(Shared.Config)
local Hammers = require(Shared.Logic.Hammers)
local Training = require(Shared.Logic.Training)
local Format = require(Shared.Logic.Format)

local Client = script.Parent.Parent
local State = require(Client.State)
local UI = require(Client.UI)
local Forge = require(Client.Forge)
local Actions = require(Client.Actions)
local Sounds = require(Client.Sounds)

local TrainingCard = {}

local YELLOW = Color3.fromHex("#FFD43B")
local WHITE_FILL = ColorSequence.new({
	ColorSequenceKeypoint.new(0, Color3.fromHex("#FFFFFF")),
	ColorSequenceKeypoint.new(0.6, Color3.fromHex("#FFF6E2")),
	ColorSequenceKeypoint.new(1, Color3.fromHex("#F2DDB8")),
})
local YELLOW_FILL = ColorSequence.new({
	ColorSequenceKeypoint.new(0, Color3.fromHex("#FFF08A")),
	ColorSequenceKeypoint.new(0.5, YELLOW),
	ColorSequenceKeypoint.new(1, Color3.fromHex("#F4A91C")),
})
local DARK_TEXT = { outline = Color3.fromHex("#2A1E14"), shadow = Color3.fromHex("#140E0A") }

local refs: { [string]: any } = {}
local shown: Forge.Shown? = nil

-- 1.32 -> "1.3"; 1234.5 -> "1,234"
function TrainingCard.amount(n: number): string
	if n < 100 then
		return (string.format("%.1f", n):gsub("%.0$", ""))
	end
	return Format.number(n)
end

local function fancy(props: { [string]: any }, fill: ColorSequence): TextLabel
	return Forge.fancyText(props, {
		fill = fill,
		outline = DARK_TEXT.outline,
		shadow = DARK_TEXT.shadow,
		outlineScale = 0.07,
	})
end

local function plain(props: { [string]: any }): TextLabel
	local defaults: { [string]: any } = {
		FontFace = Forge.Fonts.display,
		TextXAlignment = Enum.TextXAlignment.Center,
		TextStrokeColor3 = Forge.INK,
		TextStrokeTransparency = 0.3,
	}
	for key, value in props do
		defaults[key] = value
	end
	return Forge.text(defaults)
end

-- The little yellow dashes that burst out round the big number and the
-- Start button: `count` dashes fanned about `angle` (degrees, 0 = right),
-- `rx` and `ry` out from `center` (as scales of the parent), each `len` of
-- the parent's width long.
local function burst(
	parent: GuiObject,
	center: UDim2,
	angle: number,
	count: number,
	rx: number,
	ry: number,
	len: number
)
	for k = 1, count do
		local a = angle + (k - (count + 1) / 2) * 36
		local r = math.rad(a)
		UI.new("Frame", {
			Name = "Dash",
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = center + UDim2.fromScale(math.cos(r) * rx, math.sin(r) * ry),
			Size = UDim2.fromScale(len, len * 0.32),
			SizeConstraint = Enum.SizeConstraint.RelativeXX,
			Rotation = a,
			BackgroundColor3 = YELLOW,
			BorderSizePixel = 0,
			Parent = parent,
		}, { UI.corner(1), UI.stroke(DARK_TEXT.outline, 2, 0) })
	end
end

local function buildTitle(page: Frame)
	local title = fancy({
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, -0.07),
		Size = UDim2.fromScale(0.32, 0.15),
		Text = "Training",
		Parent = page,
	}, WHITE_FILL)
	refs.title = title
	-- a yellow swoosh underneath
	UI.new("Frame", {
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, 0.075),
		Size = UDim2.fromScale(0.2, 0.014),
		BackgroundColor3 = YELLOW,
		BorderSizePixel = 0,
		Parent = page,
	}, { UI.corner(1), UI.stroke(DARK_TEXT.outline, 2, 0) })
	for side = -1, 1, 2 do
		Forge.icon("hammer", {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5 + side * 0.205, 0.0),
			Size = UDim2.fromScale(0.11, 0.11),
			SizeConstraint = Enum.SizeConstraint.RelativeYY,
			Rotation = if side < 0 then -10 else 10,
			Color = Color3.fromHex("#FFF6E2"),
			Accent = YELLOW,
			Parent = page,
		})
	end
end

local function buildPower(page: Frame)
	local panel = Forge.darkPanel({
		Position = UDim2.fromScale(0.01, 0.14),
		Size = UDim2.fromScale(0.29, 0.48),
		Parent = page,
	})
	UI.new("UISizeConstraint", { MaxSize = Vector2.new(400, 340), Parent = panel })
	Forge.icon("power", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.16, 0.1),
		Size = UDim2.fromScale(0.27, 0.27),
		SizeConstraint = Enum.SizeConstraint.RelativeYY,
		Rotation = -8,
		Color = Color3.fromHex("#FFF2C8"),
		Accent = YELLOW,
		Parent = panel,
	})
	plain({
		Position = UDim2.fromScale(0.31, 0.06),
		Size = UDim2.fromScale(0.64, 0.15),
		TextXAlignment = Enum.TextXAlignment.Left,
		TextColor3 = Color3.fromHex("#FFF6E8"),
		Text = "Your Power",
		Parent = panel,
	})
	refs.power = fancy({
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, 0.25),
		Size = UDim2.fromScale(0.56, 0.3),
		Text = "0",
		Parent = panel,
	}, YELLOW_FILL)
	burst(panel, UDim2.fromScale(0.15, 0.4), 180, 3, 0.06, 0.07, 0.07)
	burst(panel, UDim2.fromScale(0.85, 0.4), 0, 3, 0.06, 0.07, 0.07)
	refs.mult = plain({
		Position = UDim2.fromScale(0.06, 0.57),
		Size = UDim2.fromScale(0.88, 0.14),
		TextColor3 = Color3.fromHex("#FFF6E8"),
		RichText = true,
		Text = "",
		Parent = panel,
	})
	local track = UI.new("Frame", {
		Position = UDim2.fromScale(0.07, 0.75),
		Size = UDim2.fromScale(0.86, 0.14),
		BackgroundColor3 = Color3.fromHex("#161214"),
		BorderSizePixel = 0,
		ClipsDescendants = false,
		Parent = panel,
	}, { UI.corner(1), UI.stroke(Color3.fromHex("#5B5557"), 2, 0.1) })
	refs.barFill = UI.new("Frame", {
		Size = UDim2.fromScale(0.5, 1),
		BackgroundColor3 = Color3.new(1, 1, 1),
		BorderSizePixel = 0,
		Parent = track,
	}, {
		UI.corner(1),
		UI.new("UIGradient", {
			Color = ColorSequence.new(Color3.fromHex("#FFE86A"), Color3.fromHex("#F5B21C")),
			Rotation = 90,
		}),
	})
	refs.barText = plain({
		Size = UDim2.fromScale(1, 1),
		RichText = true,
		TextColor3 = Color3.fromHex("#FFF6E8"),
		TextStrokeTransparency = 0,
		ZIndex = 2,
		Text = "",
		Parent = track,
	})
	UI.padding(0.12).Parent = refs.barText
end

local function buildHammer(page: Frame)
	local panel = Forge.darkPanel({
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.fromScale(0.99, 0.14),
		Size = UDim2.fromScale(0.255, 0.47),
		Parent = page,
	})
	UI.new("UISizeConstraint", { MaxSize = Vector2.new(360, 330), Parent = panel })
	plain({
		Position = UDim2.fromScale(0.05, 0.06),
		Size = UDim2.fromScale(0.9, 0.15),
		TextColor3 = Color3.fromHex("#FFF6E8"),
		Text = "Training With",
		Parent = panel,
	})
	refs.preview = UI.new("Frame", {
		Position = UDim2.fromScale(0.1, 0.22),
		Size = UDim2.fromScale(0.8, 0.5),
		BackgroundTransparency = 1,
		Parent = panel,
	})
	refs.hammerName = plain({
		Position = UDim2.fromScale(0.05, 0.74),
		Size = UDim2.fromScale(0.9, 0.15),
		TextColor3 = Color3.fromHex("#FFF6E8"),
		Text = "",
		Parent = panel,
	})
end

-- One half of the strip: an icon, a small label and a yellow value.
local function stat(strip: Frame, x: number, icon: string, label: string): TextLabel
	Forge.icon(icon, {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(x, 0.5),
		Size = UDim2.fromScale(0.62, 0.62),
		SizeConstraint = Enum.SizeConstraint.RelativeYY,
		Color = Color3.fromHex("#FFE9A6"),
		Accent = YELLOW,
		Parent = strip,
	})
	plain({
		Position = UDim2.fromScale(x + 0.04, 0.13),
		Size = UDim2.fromScale(0.34, 0.33),
		TextColor3 = Color3.fromHex("#FFF6E8"),
		Text = label,
		Parent = strip,
	})
	return plain({
		Position = UDim2.fromScale(x + 0.04, 0.47),
		Size = UDim2.fromScale(0.34, 0.4),
		TextColor3 = YELLOW,
		Text = "",
		Parent = strip,
	})
end

local function buildStrip(page: Frame)
	local strip = Forge.darkPanel({
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, 0.69),
		Size = UDim2.fromScale(0.6, 0.13),
		Parent = page,
	}, 16)
	UI.new("UISizeConstraint", { MaxSize = Vector2.new(780, 92), Parent = strip })
	refs.speed = stat(strip, 0.11, "bolt", "Training Speed")
	refs.gain = stat(strip, 0.6, "bars", "Power Gain")
	UI.new("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.new(0, 3, 0.56, 0),
		BackgroundColor3 = Color3.fromHex("#6A6466"),
		BorderSizePixel = 0,
		Parent = strip,
	}, { UI.corner(1) })
end

local function buildStart(page: Frame)
	local holder = UI.new("Frame", {
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.fromScale(0.5, 1.0),
		Size = UDim2.fromScale(0.45, 0.155),
		BackgroundTransparency = 1,
		Parent = page,
	})
	UI.new("UISizeConstraint", { MaxSize = Vector2.new(580, 104), Parent = holder })
	local start = Forge.button(
		{
			Size = UDim2.fromScale(1, 1),
			Text = "",
			Parent = holder,
		},
		"yellow",
		function()
			Sounds.play("click", 1.1)
			Actions.startTraining()
		end
	)
	local corner = start:FindFirstChildOfClass("UICorner")
	if corner then
		corner.CornerRadius = UDim.new(0.3, 0)
	end
	fancy({
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.fromScale(0.28, 0.48),
		Size = UDim2.fromScale(0.62, 0.62),
		TextXAlignment = Enum.TextXAlignment.Left,
		Text = "Start Training",
		ZIndex = 3,
		Parent = start,
	}, WHITE_FILL)
	Forge.icon("play", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.19, 0.5),
		Size = UDim2.fromScale(0.62, 0.62),
		SizeConstraint = Enum.SizeConstraint.RelativeYY,
		Color = DARK_TEXT.outline,
		Accent = Color3.fromHex("#FFF6D0"),
		ZIndex = 3,
		Parent = start,
	})
	burst(holder, UDim2.fromScale(-0.04, 0.5), 180, 3, 0.035, 0.36, 0.05)
	burst(holder, UDim2.fromScale(1.04, 0.5), 0, 3, 0.035, 0.36, 0.05)
end

function TrainingCard.build(parent: Frame)
	refs.page = parent
	buildTitle(parent)
	buildPower(parent)
	buildHammer(parent)
	buildStrip(parent)
	buildStart(parent)
end

function TrainingCard.refresh()
	if not refs.power then
		return
	end
	local power = State.power()
	local _, above = Training.steps(power)
	refs.power.Text = Format.number(power)
	refs.mult.Text = `Strike Power: <font color="#FFD43B">{string.format(
		"%.2fx",
		Training.multiplier(power)
	)}</font>`
	refs.barFill.Size = UDim2.fromScale(math.clamp(power / math.max(1, above), 0.06, 1), 1)
	refs.barText.Text = `{Format.number(power)} / {Format.number(above)}`

	local hammer = State.equippedHammer()
	if not hammer then
		return
	end
	local template = Hammers.template(hammer)
	local gain = Training.gainPerBlow(Hammers.stats(hammer))
	refs.hammerName.Text = template.name
	refs.hammerName.TextColor3 = if template.rarity == "Common"
		then Color3.fromHex("#FFF6E8")
		else Forge.rarityColor(template.rarity)
	refs.speed.Text = string.format("%.2fx", gain / Config.TRAIN_BASE_GAIN)
	refs.gain.Text = `+{TrainingCard.amount(gain * 3600 / Config.TRAIN_INTERVAL)} Power / Hour`
	shown = Forge.reshow(shown, hammer, 1, {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(1, 1),
		Parent = refs.preview,
	})
end

function TrainingCard.opened()
	TrainingCard.refresh()
end

function TrainingCard.frame(t: number)
	if refs.page then
		Forge.turn(shown, refs.page.Visible, t, 0.6, 0.5)
	end
end

return TrainingCard
