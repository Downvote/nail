--!strict
-- The Training tab, after its reference: the "Training" title between two
-- gold hammers, "Your Power" on the left (the equipped hammer's power at its
-- level, the strike power it gives and a bar of its EXP through the level),
-- "Training With" on the right (the hammer in a burst of light), a strip
-- with its level and how soon the next one comes, and the big gold Start
-- Training button. Everything is placed in the reference's pixels
-- (Forge.box on the 1672 x 941 screen).
-- START TRAINING sends you to the bench, where the hammer works a practice
-- nail on its own and gains EXP (see Actions.startTraining, Logic/Levels).

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Shared
local Config = require(Shared.Config)
local Hammers = require(Shared.Logic.Hammers)
local Training = require(Shared.Logic.Training)
local Format = require(Shared.Logic.Format)
local Levels = require(Shared.Logic.Levels)

local Client = script.Parent.Parent
local State = require(Client.State)
local UI = require(Client.UI)
local Forge = require(Client.Forge)
local Actions = require(Client.Actions)

local TrainingCard = {}

local SCREEN = Forge.SCREEN
local POWER = Forge.rect(320, 163, 815, 505)
local WITH = Forge.rect(870, 163, 1352, 505)
local STRIP = Forge.rect(378, 533, 1292, 640)
local START = Forge.rect(498, 676, 1172, 806)

local CREAM_FILL = ColorSequence.new({
	ColorSequenceKeypoint.new(0, Color3.fromHex("#FFFFFF")),
	ColorSequenceKeypoint.new(0.55, Color3.fromHex("#FFF4E0")),
	ColorSequenceKeypoint.new(1, Color3.fromHex("#F6DDB6")),
})
local YELLOW_FILL = ColorSequence.new({
	ColorSequenceKeypoint.new(0, Color3.fromHex("#FFF27A")),
	ColorSequenceKeypoint.new(0.5, Color3.fromHex("#FFD22E")),
	ColorSequenceKeypoint.new(1, Color3.fromHex("#F5A814")),
})
local GOLD_NAME_FILL = ColorSequence.new({
	ColorSequenceKeypoint.new(0, Color3.fromHex("#FFE77A")),
	ColorSequenceKeypoint.new(0.55, Color3.fromHex("#FFC93A")),
	ColorSequenceKeypoint.new(1, Color3.fromHex("#F3A51C")),
})
local YELLOW = Color3.fromHex("#FFD23C")
-- the Training panels: a brighter rim and more light inside than the rest
local HOT: Forge.PanelLook = {
	rim = Forge.RIM_HOT,
	rimWidth = 4,
	inner = 0.75,
	top = Color3.fromHex("#382120"),
	bottom = Color3.fromHex("#2E1E1A"),
}
local INK = Color3.fromHex("#2E1708")

type Refs = {
	page: Frame,
	power: TextLabel,
	mult: TextLabel,
	barFill: Frame,
	barValue: TextLabel,
	barRest: TextLabel,
	preview: Frame,
	hammerName: TextLabel,
	level: TextLabel,
	next: TextLabel,
	gain: TextLabel,
}
local refs: Refs? = nil
local shown: Forge.Shown? = nil

-- 1.32 -> "1.3"; 1234.5 -> "1,234"
function TrainingCard.amount(n: number): string
	if n < 100 then
		return (string.format("%.1f", n):gsub("%.0$", ""))
	end
	return Format.number(n)
end

-- Lettering at a reference box inside `rect`.
local function word(
	parent: GuiObject,
	rect: Forge.Rect,
	x0: number,
	y0: number,
	x1: number,
	y1: number,
	props: { [string]: any },
	outline: number?
): TextLabel
	props.Parent = parent
	return Forge.label(Forge.box(rect, x0, y0, x1, y1, props), outline)
end

local function buildTitle(page: Frame)
	Forge.display(
		Forge.box(SCREEN, 640, 26, 1030, 130, {
			Name = "Title",
			TextXAlignment = Enum.TextXAlignment.Center,
			Text = "Training",
			Parent = page,
		}),
		{
			fill = CREAM_FILL,
			outline = 6,
			outlineColor = INK,
			extrude = Color3.fromHex("#F7B52A"),
			depth = 10,
			shadow = 3,
		}
	)
	-- gold lines running out from the hammers
	for side = 0, 1 do
		local a, b = if side == 0 then 375 else 1145, if side == 0 then 528 else 1300
		local line = UI.new(
			"Frame",
			Forge.box(SCREEN, a, 80, b, 85, {
				Name = "Line",
				BackgroundColor3 = Color3.fromHex("#F6C23C"),
				BorderSizePixel = 0,
				Parent = page,
			})
		)
		UI.corner(1).Parent = line
		UI.new("UIGradient", {
			Transparency = NumberSequence.new({
				NumberSequenceKeypoint.new(0, if side == 0 then 1 else 0),
				NumberSequenceKeypoint.new(0.3, 0),
				NumberSequenceKeypoint.new(0.7, 0),
				NumberSequenceKeypoint.new(1, if side == 0 then 0 else 1),
			}),
			Parent = line,
		})
	end
	Forge.refIcon("titleHammer", SCREEN, 546, 42, 620, 116, { Parent = page })
	Forge.refIcon("titleHammer", SCREEN, 1052, 42, 1126, 116, { Parent = page })
end

local function buildPower(page: Frame): (TextLabel, TextLabel, Frame, TextLabel, TextLabel)
	local panel = Forge.goldPanel(
		Forge.box(SCREEN, POWER.x0, POWER.y0, POWER.x1, POWER.y1, {
			Name = "Power",
			Parent = page,
		}),
		28,
		HOT
	)
	-- no muscle by the words, and no streaks by the number
	word(panel, POWER, 380, 184, 755, 234, {
		TextXAlignment = Enum.TextXAlignment.Center,
		Text = "Your Power",
	}, 1.5)
	local power = Forge.display(
		Forge.box(POWER, 392, 246, 742, 356, {
			Name = "Power",
			TextXAlignment = Enum.TextXAlignment.Center,
			Text = "0",
			Parent = panel,
		}),
		{ fill = YELLOW_FILL, outline = 4.5, outlineColor = INK, shadow = 4 }
	)
	local mult = word(panel, POWER, 360, 360, 775, 404, {
		TextXAlignment = Enum.TextXAlignment.Center,
		RichText = true,
		Text = "",
	}, 1.5)
	-- the bar to the next half step
	local track = Forge.inset(
		Forge.box(POWER, 363, 420, 777, 478, { Name = "Bar", Parent = panel }),
		Color3.fromHex("#1B1213"),
		Color3.fromHex("#E2A548"),
		29,
		2
	)
	local fill = UI.new("Frame", {
		Name = "Fill",
		Size = UDim2.fromScale(0.5, 1),
		BackgroundColor3 = Color3.new(1, 1, 1),
		BorderSizePixel = 0,
		Parent = track,
	}, {
		UI.new("UIGradient", {
			Color = ColorSequence.new({
				ColorSequenceKeypoint.new(0, Color3.fromHex("#FFE35A")),
				ColorSequenceKeypoint.new(0.5, Color3.fromHex("#FFC82E")),
				ColorSequenceKeypoint.new(1, Color3.fromHex("#F49C14")),
			}),
			Rotation = 90,
		}),
	}) :: Frame
	Forge.corner(fill, 29)
	-- "414" over the fill's end, "/ 900" after it
	local value = Forge.label({
		Name = "Value",
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(0.5, 0.68),
		TextXAlignment = Enum.TextXAlignment.Right,
		ZIndex = 3,
		Parent = track,
	}, 2.5)
	local rest = Forge.label({
		Name = "Rest",
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(0.5, 0.68),
		TextXAlignment = Enum.TextXAlignment.Left,
		ZIndex = 3,
		Parent = track,
	}, 1.5)
	return power, mult, fill, value, rest
end

local function buildHammer(page: Frame): (Frame, TextLabel)
	local panel = Forge.goldPanel(
		Forge.box(SCREEN, WITH.x0, WITH.y0, WITH.x1, WITH.y1, {
			Name = "TrainingWith",
			Parent = page,
		}),
		28,
		HOT
	)
	word(panel, WITH, 930, 182, 1292, 234, {
		TextXAlignment = Enum.TextXAlignment.Center,
		Text = "Training With",
	}, 1.5)
	-- a burst of light behind the hammer
	local glow = UI.new(
		"Frame",
		Forge.box(WITH, 975, 190, 1245, 452, {
			Name = "Glow",
			BackgroundTransparency = 1,
			Parent = panel,
		})
	) :: Frame
	Forge.glow(glow, Color3.fromHex("#FFC63A"))
	local preview = UI.new(
		"Frame",
		Forge.box(WITH, 985, 205, 1235, 435, {
			Name = "Preview",
			BackgroundTransparency = 1,
			ZIndex = 2,
			Parent = panel,
		})
	) :: Frame
	local name = Forge.display(
		Forge.box(WITH, 900, 424, 1322, 482, {
			Name = "HammerName",
			TextXAlignment = Enum.TextXAlignment.Center,
			Text = "",
			ZIndex = 3,
			Parent = panel,
		}),
		{ fill = GOLD_NAME_FILL, outline = 3, outlineColor = INK, shadow = 2 }
	)
	return preview, name
end

local function buildStrip(page: Frame): (TextLabel, TextLabel, TextLabel)
	local strip = Forge.goldPanel(
		Forge.box(SCREEN, STRIP.x0, STRIP.y0, STRIP.x1, STRIP.y1, {
			Name = "Strip",
			Parent = page,
		}),
		24,
		HOT
	)
	Forge.refIcon("statBolt", STRIP, 450, 551, 514, 624, { Parent = strip })
	word(strip, STRIP, 530, 547, 780, 584, {
		TextXAlignment = Enum.TextXAlignment.Center,
		Text = "Hammer Level",
	}, 1.5)
	local speed = word(strip, STRIP, 540, 583, 770, 628, {
		TextXAlignment = Enum.TextXAlignment.Center,
		TextColor3 = YELLOW,
		Text = "",
	}, 2)
	UI.new(
		"Frame",
		Forge.box(STRIP, 833, 557, 837, 619, {
			Name = "Divider",
			BackgroundColor3 = Color3.fromHex("#8C7A72"),
			BorderSizePixel = 0,
			Parent = strip,
		}),
		{ UI.corner(1) }
	)
	Forge.refIcon("statBars", STRIP, 880, 553, 948, 616, { Parent = strip })
	local next = word(strip, STRIP, 962, 547, 1264, 584, {
		TextXAlignment = Enum.TextXAlignment.Center,
		Text = "Next Level",
	}, 1.5)
	local gain = word(strip, STRIP, 962, 587, 1264, 620, {
		TextXAlignment = Enum.TextXAlignment.Center,
		TextColor3 = YELLOW,
		Text = "",
	}, 1.5)
	return speed, next, gain
end

local function buildStart(page: Frame)
	-- no streaks either side of the button
	local start = Forge.pill(
		Forge.box(SCREEN, START.x0, START.y0, START.x1, START.y1, {
			Name = "Start",
			Text = "",
			Parent = page,
		}),
		"gold",
		function()
			Actions.startTraining()
		end,
		44
	)
	-- the reference's button is bevelled: a white rim, a brown band and a
	-- glossy gold face inside it, in a wide glow
	local fill = start:FindFirstChild("Fill")
	if fill and fill:IsA("UIGradient") then
		fill.Color = ColorSequence.new(Color3.fromHex("#B05E06"), Color3.fromHex("#8A4200"))
	end
	local rim = start:FindFirstChild("Rim")
	if rim and rim:IsA("UIStroke") then
		Forge.restroke(rim, 4)
		local g = rim:FindFirstChildOfClass("UIGradient")
		if g then
			g.Color = ColorSequence.new({
				ColorSequenceKeypoint.new(0, Color3.fromHex("#FFFBEA")),
				ColorSequenceKeypoint.new(0.5, Color3.fromHex("#FFF0B8")),
				ColorSequenceKeypoint.new(1, Color3.fromHex("#FFFBEA")),
			})
		end
	end
	local halo = start:FindFirstChild("Halo")
	if halo then
		halo:Destroy()
	end
	Forge.halo(start, Color3.fromHex("#F79A1C"), 14, 0.7, 44)
	local face = Forge.inside(start, 6, 38)
	face.Name = "Face"
	face.BackgroundTransparency = 0
	face.BackgroundColor3 = Color3.new(1, 1, 1)
	UI.new("UIGradient", {
		Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, Color3.fromHex("#FEF8B4")),
			ColorSequenceKeypoint.new(0.09, Color3.fromHex("#FEEA52")),
			ColorSequenceKeypoint.new(0.5, Color3.fromHex("#FFD02C")),
			ColorSequenceKeypoint.new(0.9, Color3.fromHex("#FCA806")),
			ColorSequenceKeypoint.new(0.95, Color3.fromHex("#FEE316")),
			ColorSequenceKeypoint.new(1, Color3.fromHex("#FCD020")),
		}),
		Rotation = 90,
		Parent = face,
	})
	Forge.refIcon("play", START, 590, 700, 664, 780, { ZIndex = 3, Parent = start })
	Forge.display(
		Forge.box(START, 676, 696, 1096, 784, {
			Name = "Word",
			TextXAlignment = Enum.TextXAlignment.Center,
			Text = "Start Training",
			ZIndex = 3,
			Parent = start,
		}),
		{ fill = CREAM_FILL, outline = 4.5, outlineColor = INK, shadow = 4 }
	)
end

function TrainingCard.build(parent: Frame)
	buildTitle(parent)
	local power, mult, barFill, barValue, barRest = buildPower(parent)
	local preview, hammerName = buildHammer(parent)
	local level, next, gain = buildStrip(parent)
	buildStart(parent)
	refs = {
		page = parent,
		power = power,
		mult = mult,
		barFill = barFill,
		barValue = barValue,
		barRest = barRest,
		preview = preview,
		hammerName = hammerName,
		level = level,
		next = next,
		gain = gain,
	}
end

-- 75 -> "1m 15s"; 7300 -> "2h 1m"
function TrainingCard.duration(seconds: number): string
	local t = math.max(0, math.ceil(seconds))
	if t < 60 then
		return `{t}s`
	elseif t < 3600 then
		return `{t // 60}m {t % 60}s`
	elseif t < 86400 then
		return `{t // 3600}h {(t % 3600) // 60}m`
	end
	return `{t // 86400}d {(t % 86400) // 3600}h`
end

function TrainingCard.refresh()
	local r = refs
	if not r then
		return
	end
	local power = State.power()
	r.power.Text = Format.number(power)
	local mult = string.format("%.2fx", Training.multiplier(power))
	r.mult.Text = `Strike Power: <font color="#FFD23C">{mult}</font>`

	local hammer = State.equippedHammer()
	if not hammer then
		return
	end
	local template = Hammers.template(hammer)
	r.hammerName.Text = template.name

	-- the bar: the hammer's EXP through its level, its level riding the
	-- fill's end and the EXP after it
	local level, exp = Hammers.level(hammer)
	local need = Levels.need(level)
	local share = math.clamp(Levels.progress(level, exp), 0.2, 1)
	r.barFill.Size = UDim2.fromScale(share, 1)
	r.barValue.Text = `Lv {level}`
	r.barRest.Text = if need > 0 then `{Format.number(exp)} / {Format.number(need)} EXP` else "MAX"
	local split = math.min(share, 0.42)
	r.barValue.Position = UDim2.fromScale(split - 0.03, 0.5)
	r.barValue.Size = UDim2.fromScale(split - 0.05, 0.68)
	r.barRest.Position = UDim2.fromScale(split + 0.02, 0.5)
	r.barRest.Size = UDim2.fromScale(0.96 - split, 0.68)

	-- the strip: its level, and how soon training brings the next
	r.level.Text = `Lv {level} / {Config.LEVEL_MAX}`
	if need > 0 then
		r.next.Text = `Next Level in {TrainingCard.duration(Levels.secondsToNext(level, exp))}`
		local perHour = Config.TRAIN_EXP_PER_BLOW * 3600 / Config.TRAIN_INTERVAL
		r.gain.Text = `+{TrainingCard.amount(perHour)} EXP / Hour`
	else
		r.next.Text = "Max Level"
		r.gain.Text = "Fully trained"
	end
	shown = Forge.reshow(shown, hammer, 1, {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(1, 1),
		ZIndex = 2,
		Parent = r.preview,
	})
end

function TrainingCard.opened()
	TrainingCard.refresh()
end

function TrainingCard.frame(t: number)
	local r = refs
	if r then
		Forge.turn(shown, r.page.Visible, t, 0.6, 0.5)
	end
end

return TrainingCard
