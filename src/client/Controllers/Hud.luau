--!strict
-- The bench screen ("Work"): the slanted combo count (top right), TAP TO
-- STRIKE (bottom), what's equipped (bottom left), End run (top left, in a
-- run), and strike popups, banners and toasts. There is no timing indicator:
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

	-- Combo: slanted, cream with a dark outline, over a thin fill bar.
	local combo = UI.new("Frame", {
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.fromScale(0.975, 0.09),
		Size = UDim2.fromScale(0.16, 0.16),
		BackgroundTransparency = 1,
		Rotation = -9,
		Visible = false,
		Parent = gui,
	})
	sizeLimit(240, 230).Parent = combo
	UI.new("UIAspectRatioConstraint", { AspectRatio = 1.05, Parent = combo })
	Forge.text({
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.fromScale(1, 0),
		Size = UDim2.fromScale(0.85, 0.3),
		TextXAlignment = Enum.TextXAlignment.Right,
		TextStrokeTransparency = 0,
		TextStrokeColor3 = Color3.fromHex("#2A1A0E"),
		Text = "Combo",
		Parent = combo,
	})
	local comboCount = Forge.text({
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.fromScale(0.96, 0.26),
		Size = UDim2.fromScale(0.9, 0.5),
		TextXAlignment = Enum.TextXAlignment.Right,
		TextColor3 = Color3.fromHex("#FFF1C9"),
		TextStrokeTransparency = 0,
		TextStrokeColor3 = Color3.fromHex("#2A1A0E"),
		Text = "x1",
		Parent = combo,
	})
	local barBack = UI.new("Frame", {
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.fromScale(0.95, 0.82),
		Size = UDim2.fromScale(0.78, 0.07),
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
		UI.new("UIGradient", { Color = ColorSequence.new(C.goldLight, Color3.fromHex("#FF8A2A")) }),
	})

	-- Equipped: a little turning preview and the hammer's name.
	local equipped = Forge.panel({
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.fromScale(0.012, BOTTOM_MENU),
		Size = UDim2.fromScale(0.2, 0.07),
		Parent = gui,
	})
	sizeLimit(300, 64).Parent = equipped
	Forge.text({
		Position = UDim2.fromScale(0.05, 0.25),
		Size = UDim2.fromScale(0.32, 0.5),
		Font = Forge.Fonts.body,
		TextColor3 = C.muted,
		Text = "Equipped:",
		Parent = equipped,
	})
	local equippedIcon = UI.new("Frame", {
		Position = UDim2.fromScale(0.36, 0.05),
		Size = UDim2.fromScale(0.2, 0.9),
		BackgroundTransparency = 1,
		Parent = equipped,
	})
	local equippedName = Forge.text({
		Position = UDim2.fromScale(0.57, 0.22),
		Size = UDim2.fromScale(0.4, 0.56),
		Font = Forge.Fonts.body,
		Text = "",
		Parent = equipped,
	})

	-- TAP TO STRIKE: starts a run from the bench, then strikes. It strikes on
	-- press, not release, so the timing is yours.
	local strike = UI.new("TextButton", {
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.fromScale(0.5, BOTTOM_MENU),
		Size = UDim2.fromScale(0.2, 0.08),
		AutoButtonColor = false,
		BackgroundColor3 = Color3.new(1, 1, 1),
		Text = "",
		Parent = gui,
	}, {
		UI.cornerPx(14),
		UI.new(
			"UIGradient",
			{ Color = ColorSequence.new(C.panelTop, C.panelBottom), Rotation = 90 }
		),
		UI.stroke(C.line, 2.5, 0.05),
		UI.new("UIScale"),
	}) :: TextButton
	sizeLimit(300, 72).Parent = strike
	Forge.icon("tap", {
		Position = UDim2.fromScale(0.04, 0.18),
		Size = UDim2.fromScale(0.18, 0.64),
		Parent = strike,
	})
	Forge.text({
		Position = UDim2.fromScale(0.24, 0.2),
		Size = UDim2.fromScale(0.72, 0.6),
		TextXAlignment = Enum.TextXAlignment.Center,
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
		Color = C.goldLight,
		Accent = C.gold,
		Parent = trainPanel,
	})
	Forge.text({
		Position = UDim2.fromScale(0.17, 0.12),
		Size = UDim2.fromScale(0.5, 0.3),
		Font = Forge.Fonts.body,
		TextColor3 = C.muted,
		Text = "TRAINING",
		Parent = trainPanel,
	})
	local trainPower = Forge.text({
		Position = UDim2.fromScale(0.17, 0.42),
		Size = UDim2.fromScale(0.52, 0.44),
		RichText = true,
		TextColor3 = C.goldLight,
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
	local popup = Forge.text({
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.3),
		Size = UDim2.fromScale(0.4, 0.085),
		TextXAlignment = Enum.TextXAlignment.Center,
		TextStrokeTransparency = 0,
		TextTransparency = 1,
		Parent = gui,
	})
	local popupSub = Forge.text({
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.36),
		Size = UDim2.fromScale(0.3, 0.04),
		Font = Forge.Fonts.body,
		TextXAlignment = Enum.TextXAlignment.Center,
		TextStrokeTransparency = 0.2,
		TextTransparency = 1,
		Parent = gui,
	})
	local banner = Forge.text({
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.2),
		Size = UDim2.fromScale(0.6, 0.07),
		TextXAlignment = Enum.TextXAlignment.Center,
		TextStrokeTransparency = 0,
		TextTransparency = 1,
		Parent = gui,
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
local function fadeLabel(label: TextLabel, holdTime: number, current: () -> boolean)
	label.TextTransparency = 0
	label.TextStrokeTransparency = 0
	task.delay(holdTime, function()
		if current() then
			TweenService
				:Create(
					label,
					UI.Tweens.smooth,
					{ TextTransparency = 1, TextStrokeTransparency = 1 }
				)
				:Play()
		end
	end)
end

local function showPopup(text: string, color: Color3, sub: string)
	popupToken += 1
	local mine = popupToken
	local popup: TextLabel = refs.popup
	local popupSub: TextLabel = refs.popupSub
	popup.Text = text
	popup.TextColor3 = color
	popupSub.Text = sub
	popupSub.TextColor3 = color:Lerp(Color3.new(1, 1, 1), 0.55)
	UI.pop(popup, 1.45)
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
	banner.TextColor3 = color
	UI.pop(banner, 1.3)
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
	refs.strike.Visible = mode ~= "starting" and not training
	refs.trainPanel.Visible = training
end

local function refreshPower()
	local power = State.power()
	setText(
		refs.trainPower,
		`{Format.number(power)} <font color="#C4AE8E">power  ·  strikes {Format.mult(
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
		TextColor3 = C.goldLight,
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
		showBanner(`NAIL DRIVEN!  Next: {string.upper(material.name)}`, C.gold, 1.4)
		Sounds.play("reward", 0.9)
	end
end

local function onServerOutcome(outcome: StrikeOutcome)
	for _, chestId in outcome.chests do
		local chest = Config.CHEST_BY_ID[chestId]
		if chest then
			toast(`+1 {chest.name}!`, UI.hex(chest.color))
			Sounds.play("reward", 1.1)
		end
	end
end

local function onModeChanged(mode: State.Mode)
	if mode == "run" then
		shownFill = 0
		shownCount = 0
		local run = State.run
		if run and run.nailsDriven == 0 then
			showBanner("GET READY...", C.cream, 1.2)
		end
	elseif mode == "train" then
		refreshPower()
		showBanner("TRAINING", C.goldLight, 1)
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
