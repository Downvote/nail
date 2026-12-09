--!strict
-- The bench screen ("Work"): the slanted combo count (top right), TAP TO
-- STRIKE (bottom), what's equipped (bottom left), End run (top left, in a
-- run) with the chests the run has earned so far under it, and strike
-- popups, banners and toasts. There is no timing indicator:
-- you read the swing off the hammer itself. While training, the bottom shows
-- your power and a Stop button, and each blow's gain floats up off the nail.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage.Shared
local Config = require(Shared.Config)
local Types = require(Shared.Types)
local Run = require(Shared.Logic.Run)
local Materials = require(Shared.Logic.Materials)
local Hammers = require(Shared.Logic.Hammers)
local Format = require(Shared.Logic.Format)
local Training = require(Shared.Logic.Training)

local Client = script.Parent.Parent
local State = require(Client.State)
local UI = require(Client.UI)
local Forge = require(Client.Forge)
local Actions = require(Client.Actions)
local Sounds = require(Client.Sounds)
local HammerModel = require(Client.HammerModel)
local RunController = require(script.Parent.RunController)

type StrikeOutcome = Types.StrikeOutcome

local C = Forge.C

local QUALITY_TEXT: { [string]: { text: string, color: Color3 } } = {
	Perfect = { text = "PERFECT!", color = Color3.fromHex("#FFD84A") },
	Good = { text = "GOOD", color = Color3.fromHex("#8EDB5C") },
	Off = { text = "OFF CENTER", color = Color3.fromHex("#FF9F3C") },
	Miss = { text = "MISS", color = Color3.fromHex("#E0573E") },
}

-- Where the bottom row sits: above the tab bar in the menu, lower in a run.
local BOTTOM_MENU = 0.865
local BOTTOM_RUN = 0.975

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

---------------------------------------------------------------------------
-- Building
---------------------------------------------------------------------------
local function build()
	gui = UI.screen("Hud", 5)

	-- End the run early (only during a run).
	local endButton = Forge.button({
		Position = UDim2.fromScale(0.012, 0.02),
		Size = UDim2.fromScale(0.085, 0.045),
		Text = "End run",
		Visible = false,
		Parent = gui,
	}, "dark", Actions.endRun)
	sizeLimit(130, 40).Parent = endButton
	Forge.buttonIcon(endButton, "close")

	-- The chests this run will bring home, down the left side: the total on
	-- top, then a chip per kind found so far.
	local chestTally = UI.new("Frame", {
		Name = "ChestTally",
		Position = UDim2.fromScale(0.012, 0.09),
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
	local tallyHead = Forge.panel({
		Name = "Total",
		Size = UDim2.fromScale(1, 0.2),
		LayoutOrder = 0,
		Parent = chestTally,
	})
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
		FontFace = Forge.Fonts.body,
		TextColor3 = C.muted,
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
		local chip = Forge.panel({
			Name = chest.id,
			Size = UDim2.fromScale(0.86, 0.14),
			LayoutOrder = chest.order,
			Visible = false,
			Parent = chestTally,
		})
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

	-- Combo: like the mockup, slanted display text at the top right, a
	-- cream "Combo" over a gold count, each with a dark outline and a hard
	-- shadow; a thin bar under it shows the combo draining.
	local combo = UI.new("Frame", {
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.fromScale(0.955, 0.035),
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
	})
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

	-- Equipped: a slim pill with the hammer's name, its turning preview in a
	-- round badge standing out above and below the pill (as in the mockup).
	local equipped = Forge.panel({
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.fromScale(0.012, BOTTOM_MENU),
		Size = UDim2.fromScale(0.29, 0.065),
		Parent = gui,
	})
	UI.new("UIAspectRatioConstraint", { AspectRatio = 7.1, Parent = equipped })
	sizeLimit(440, 62).Parent = equipped
	Forge.text({
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.fromScale(0.05, 0.5),
		Size = UDim2.fromScale(0.29, 0.5),
		FontFace = Forge.Fonts.body,
		Text = "Equipped:",
		Parent = equipped,
	})
	local equippedBadge = UI.new("Frame", {
		Name = "Badge",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.43, 0.5),
		Size = UDim2.fromScale(1.45, 1.45),
		SizeConstraint = Enum.SizeConstraint.RelativeYY,
		BackgroundColor3 = C.panelBottom,
		BackgroundTransparency = 0.05,
		Parent = equipped,
	}, { UI.corner(0.3), UI.stroke(C.line, 1.5, 0.2) })
	local equippedIcon = UI.new("Frame", {
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Parent = equippedBadge,
	})
	local equippedName = Forge.text({
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.fromScale(0.555, 0.5),
		Size = UDim2.fromScale(0.42, 0.5),
		FontFace = Forge.Fonts.body,
		Text = "",
		Parent = equipped,
	})

	-- TAP TO STRIKE: starts a run from the bench, then strikes. It strikes on
	-- press, not release, so the timing is yours.
	-- (the mockup's: a wide dark button with a lighter rim and a soft
	-- shadow beneath, a mouse outline beside the words)
	local strike = UI.new("TextButton", {
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.fromScale(0.5, BOTTOM_MENU),
		Size = UDim2.fromScale(0.3, 0.114),
		AutoButtonColor = false,
		BackgroundColor3 = Color3.new(1, 1, 1),
		BackgroundTransparency = 0.04,
		Text = "",
		ZIndex = 2,
		Parent = gui,
	}, {
		UI.cornerPx(14),
		UI.new(
			"UIGradient",
			{ Color = ColorSequence.new(C.panelTop, C.panelBottom), Rotation = 90 }
		),
		UI.stroke(C.line, 2, 0.1),
		UI.new("UIScale"),
	}) :: TextButton
	UI.new("UIAspectRatioConstraint", { AspectRatio = 4.25, Parent = strike })
	sizeLimit(540, 128).Parent = strike
	local strikeShadow = UI.new("Frame", {
		Name = "StrikeShadow",
		AnchorPoint = strike.AnchorPoint,
		BackgroundColor3 = C.ink,
		BackgroundTransparency = 0.55,
		ZIndex = 1,
		Parent = gui,
	}, { UI.cornerPx(16) }) :: Frame
	local function followStrike()
		strikeShadow.Size = UDim2.fromOffset(strike.AbsoluteSize.X + 4, strike.AbsoluteSize.Y + 2)
		strikeShadow.Position = strike.Position + UDim2.fromOffset(0, 5)
		strikeShadow.Visible = strike.Visible
	end
	strike:GetPropertyChangedSignal("AbsoluteSize"):Connect(followStrike)
	strike:GetPropertyChangedSignal("Position"):Connect(followStrike)
	strike:GetPropertyChangedSignal("Visible"):Connect(followStrike)
	followStrike()
	Forge.icon("tap", {
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.fromScale(0.1, 0.5),
		Size = UDim2.fromScale(0.56, 0.56),
		SizeConstraint = Enum.SizeConstraint.RelativeYY,
		Color = C.cream,
		Parent = strike,
	})
	Forge.text({
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.fromScale(0.3, 0.5),
		Size = UDim2.fromScale(0.62, 0.48),
		TextXAlignment = Enum.TextXAlignment.Left,
		Text = "TAP TO STRIKE",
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
		endButton = endButton,
		chestTally = chestTally,
		chestTotal = chestTotal,
		combo = combo,
		comboCount = comboCount,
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
	refs.strike.Position = UDim2.fromScale(0.5, bottom)
	refs.equipped.Position = UDim2.fromScale(0.012, bottom)
	refs.endButton.Visible = mode == "run"
	refs.chestTally.Visible = mode == "run"
	refs.strike.Visible = mode ~= "starting" and not training
	refs.trainPanel.Visible = training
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

local function onFrame(dt: number)
	if not gui.Enabled then
		return
	end
	Forge.turn(equippedShown, true, os.clock(), 0.7, 0.5)

	local run = State.run
	if State.mode ~= "run" or not run then
		refs.combo.Visible = false
		return
	end
	local now = Workspace:GetServerTimeNow()

	-- Combo
	local fill = Run.comboFillAt(run, now)
	shownFill += (fill - shownFill) * (1 - math.exp(-dt * 18))
	local count = Run.comboCountAt(run, now)
	refs.combo.Visible = count > 0 or shownFill > 0.02
	setText(refs.comboCount, `x{math.max(count, 1)}`)
	if count > shownCount then
		UI.pop(refs.combo, 1.18)
	end
	shownCount = count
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
		if earned > shownChests and shownChests >= 0 then
			UI.pop(refs.chestTally, 1.08)
		end
		shownChests = earned
	end
end

local function onStruck(outcome: StrikeOutcome)
	local style = QUALITY_TEXT[outcome.quality] or QUALITY_TEXT.Good
	if outcome.snapped then
		showPopup("SNAPPED!", C.red, "The nail broke")
		showBanner("RUN OVER", C.red, 1.2)
		return
	end
	local sub = if outcome.depthGained > 0
		then `+{string.format("%.1f", outcome.depthGained * 100)}%  ·  {Format.mult(
			outcome.strength
		)}`
		else "combo lost"
	showPopup(style.text, style.color, sub)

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
