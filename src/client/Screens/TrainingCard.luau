--!strict
-- The Train tab. On the left, your trained power and what it does to your
-- strikes. On the right, the hammer you'd train with and how much power each
-- blow earns. START TRAINING sends you to the bench, where the hammer works a
-- practice nail on its own (see Actions.startTraining). Better hammers train
-- much faster, so the gain is front and centre.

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

local C = Forge.C

local TrainingCard = {}

local refs: { [string]: any } = {}
local shown: Forge.Shown? = nil

-- 1.32 -> "1.3"; 1234.5 -> "1,234"
function TrainingCard.amount(n: number): string
	if n < 100 then
		return (string.format("%.1f", n):gsub("%.0$", ""))
	end
	return Format.number(n)
end

-- The next half-step of strike power above `power`, and the power it needs.
local function nextStep(power: number): (number, number)
	local target = math.floor(Training.multiplier(power) * 2 + 1e-6) / 2 + 0.5
	local needed = ((target - 1) / Config.TRAIN_MULT_SCALE) ^ 2
	return target, needed
end

local function line(props: { [string]: any }): TextLabel
	local defaults: { [string]: any } = { TextXAlignment = Enum.TextXAlignment.Center }
	for key, value in props do
		defaults[key] = value
	end
	return Forge.text(defaults)
end

function TrainingCard.build(parent: Frame)
	refs.page = parent
	local panel = Forge.panel({
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, 0),
		Size = UDim2.fromScale(0.62, 1),
		Parent = parent,
	})
	Forge.header(panel, {
		title = "Training",
		icon = "train",
		onBack = function()
			State.setTab("work")
		end,
	})

	-- Your power
	local powerCard = Forge.card({
		Position = UDim2.fromScale(0.03, 0.14),
		Size = UDim2.fromScale(0.455, 0.47),
		Parent = panel,
	})
	Forge.icon("power", {
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, 0.06),
		Size = UDim2.fromScale(0.2, 0.2),
		SizeConstraint = Enum.SizeConstraint.RelativeYY,
		Color = C.goldLight,
		Accent = C.goldText,
		Parent = powerCard,
	})
	line({
		Position = UDim2.fromScale(0.05, 0.27),
		Size = UDim2.fromScale(0.9, 0.1),
		FontFace = Forge.Fonts.body,
		TextColor3 = C.muted,
		Text = "YOUR POWER",
		Parent = powerCard,
	})
	refs.power = line({
		Position = UDim2.fromScale(0.05, 0.37),
		Size = UDim2.fromScale(0.9, 0.24),
		TextColor3 = C.goldLight,
		Text = "0",
		Parent = powerCard,
	})
	refs.mult = line({
		Position = UDim2.fromScale(0.05, 0.63),
		Size = UDim2.fromScale(0.9, 0.12),
		RichText = true,
		Text = "",
		Parent = powerCard,
	})
	refs.nextStep = line({
		Position = UDim2.fromScale(0.05, 0.79),
		Size = UDim2.fromScale(0.9, 0.1),
		FontFace = Forge.Fonts.light,
		TextColor3 = C.muted,
		TextStrokeTransparency = 1,
		Text = "",
		Parent = powerCard,
	})

	-- The hammer you'd train with
	local hammerCard = Forge.card({
		Position = UDim2.fromScale(0.515, 0.14),
		Size = UDim2.fromScale(0.455, 0.47),
		Parent = panel,
	})
	line({
		Position = UDim2.fromScale(0.05, 0.05),
		Size = UDim2.fromScale(0.9, 0.1),
		FontFace = Forge.Fonts.body,
		TextColor3 = C.muted,
		Text = "TRAINING WITH",
		Parent = hammerCard,
	})
	refs.preview = UI.new("Frame", {
		Position = UDim2.fromScale(0.05, 0.16),
		Size = UDim2.fromScale(0.9, 0.42),
		BackgroundTransparency = 1,
		Parent = hammerCard,
	})
	refs.hammerName = line({
		Position = UDim2.fromScale(0.05, 0.59),
		Size = UDim2.fromScale(0.9, 0.12),
		Text = "",
		Parent = hammerCard,
	})
	refs.gain = line({
		Position = UDim2.fromScale(0.05, 0.73),
		Size = UDim2.fromScale(0.9, 0.12),
		TextColor3 = C.goldLight,
		RichText = true,
		Text = "",
		Parent = hammerCard,
	})
	refs.perMinute = line({
		Position = UDim2.fromScale(0.05, 0.86),
		Size = UDim2.fromScale(0.9, 0.09),
		FontFace = Forge.Fonts.light,
		TextColor3 = C.muted,
		TextStrokeTransparency = 1,
		Text = "",
		Parent = hammerCard,
	})

	Forge.text({
		Position = UDim2.fromScale(0.06, 0.64),
		Size = UDim2.fromScale(0.88, 0.13),
		FontFace = Forge.Fonts.light,
		TextColor3 = C.muted,
		TextStrokeTransparency = 1,
		TextWrapped = true,
		TextXAlignment = Enum.TextXAlignment.Center,
		Text = "Your hammer works a practice nail on its own. Every blow adds power, and power makes "
			.. "every strike in a run drive deeper. Better hammers train much faster.",
		Parent = panel,
	})

	local start = Forge.button(
		{
			AnchorPoint = Vector2.new(0.5, 1),
			Position = UDim2.fromScale(0.5, 0.95),
			Size = UDim2.fromScale(0.52, 0.13),
			Text = "START TRAINING",
			Parent = panel,
		},
		"gold",
		function()
			Sounds.play("click", 1.1)
			Actions.startTraining()
		end
	)
	UI.new("UISizeConstraint", { MaxSize = Vector2.new(360, 70), Parent = start })
end

function TrainingCard.refresh()
	if not refs.power then
		return
	end
	local power = State.power()
	local mult = Training.multiplier(power)
	local target, needed = nextStep(power)
	refs.power.Text = Format.number(power)
	refs.mult.Text = `Strike power <font color="#F9D266">{Format.mult(mult)}</font>`
	refs.nextStep.Text = `{Format.mult(target)} at {Format.number(needed)} power`

	local hammer = State.equippedHammer()
	if not hammer then
		return
	end
	local template = Hammers.template(hammer)
	local gain = Training.gainPerBlow(Hammers.stats(hammer))
	refs.hammerName.Text = template.name
	refs.hammerName.TextColor3 = Forge.rarityColor(template.rarity)
	refs.gain.Text = `+{TrainingCard.amount(gain)} <font color="#FFF4EE">power a blow</font>`
	refs.perMinute.Text = `about {TrainingCard.amount(gain * 60 / Config.TRAIN_INTERVAL)} a minute`
	shown = Forge.reshow(shown, hammer, 1.6, {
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
