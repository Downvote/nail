--!strict
-- In-run HUD: combo / frenzy bar (top), coins and the current nail (top
-- left), strike popups, banners and chest toasts.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage.Shared
local Config = require(Shared.Config)
local Types = require(Shared.Types)
local Run = require(Shared.Logic.Run)
local Materials = require(Shared.Logic.Materials)
local Format = require(Shared.Logic.Format)

local Client = script.Parent.Parent
local State = require(Client.State)
local UI = require(Client.UI)
local Actions = require(Client.Actions)
local Sounds = require(Client.Sounds)

type StrikeOutcome = Types.StrikeOutcome

local QUALITY_TEXT: { [string]: { text: string, color: Color3 } } = {
	Perfect = { text = "PERFECT!", color = Color3.fromHex("#FFD54A") },
	Good = { text = "GOOD", color = Color3.fromHex("#8CF28C") },
	Off = { text = "OFF CENTER!", color = Color3.fromHex("#FF9A3D") },
	Miss = { text = "MISS", color = Color3.fromHex("#C9BFB2") },
}

local COMBO_COLORS = ColorSequence.new(Color3.fromHex("#FF6A00"), Color3.fromHex("#FFE14D"))
local FRENZY_COLORS = ColorSequence.new(Color3.fromHex("#FF2E88"), Color3.fromHex("#FFB13B"))
local FRENZY_COLOR = Color3.fromHex("#FF4FA0")
local HINT_TEXT = "Click, tap or press Space when the hammer is over the nail head!"
local FRENZY_HINT = "FRENZY! Click as fast as you can!"

local Hud = {}

local gui: ScreenGui
local refs: { [string]: any } = {}
local shownFill = 0
local frenzyStyled = false
local frenzyHits = 0
local popupToken = 0
local bannerToken = 0

---------------------------------------------------------------------------
-- Building
---------------------------------------------------------------------------
local function sizeLimit(x: number, y: number): UISizeConstraint
	return UI.new("UISizeConstraint", { MaxSize = Vector2.new(x, y) })
end

local function build()
	gui = UI.screen("Hud", 5)
	gui.Enabled = false

	-- Combo bar
	local combo = UI.new("Frame", {
		Name = "Combo",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, 0.025),
		Size = UDim2.fromScale(0.46, 0.045),
		BackgroundColor3 = UI.Colors.ink,
		BackgroundTransparency = 0.15,
		Parent = gui,
	}, { UI.corner(0.5), UI.stroke(Color3.new(0, 0, 0), 3, 0.2), sizeLimit(760, 60) })
	local fillGradient = UI.new("UIGradient", { Color = COMBO_COLORS })
	local fill = UI.new("Frame", {
		Name = "Fill",
		Size = UDim2.fromScale(0, 1),
		BackgroundColor3 = Color3.new(1, 1, 1),
		Parent = combo,
	}, {
		UI.corner(0.5),
		fillGradient,
	})
	local comboLeft = UI.label({
		Name = "ComboText",
		Position = UDim2.fromScale(0.04, 0.12),
		Size = UDim2.fromScale(0.5, 0.76),
		TextXAlignment = Enum.TextXAlignment.Left,
		Font = UI.Fonts.title,
		TextStrokeTransparency = 0.2,
		ZIndex = 3,
		Text = "COMBO",
		Parent = combo,
	})
	local comboRight = UI.label({
		Name = "PowerText",
		Position = UDim2.fromScale(0.46, 0.12),
		Size = UDim2.fromScale(0.5, 0.76),
		TextXAlignment = Enum.TextXAlignment.Right,
		Font = UI.Fonts.title,
		TextStrokeTransparency = 0.2,
		ZIndex = 3,
		Text = "POWER 1.00x",
		Parent = combo,
	})

	-- Which nail and material (under the coins)
	local nailInfo = UI.new("Frame", {
		Name = "NailInfo",
		Position = UDim2.fromScale(0.02, 0.125),
		Size = UDim2.fromScale(0.18, 0.075),
		BackgroundTransparency = 1,
		Parent = gui,
	}, { sizeLimit(300, 72) })
	local nailLabel = UI.label({
		Size = UDim2.fromScale(1, 0.38),
		TextXAlignment = Enum.TextXAlignment.Left,
		TextColor3 = UI.Colors.muted,
		TextStrokeTransparency = 0.4,
		Text = "NAIL 1",
		Parent = nailInfo,
	})
	local materialLabel = UI.label({
		Position = UDim2.fromScale(0, 0.38),
		Size = UDim2.fromScale(1, 0.62),
		TextXAlignment = Enum.TextXAlignment.Left,
		Font = UI.Fonts.title,
		TextStrokeTransparency = 0.2,
		Text = "BALSA",
		Parent = nailInfo,
	})

	-- Coins (top-left: the player list owns the top-right corner)
	local coins = UI.new("Frame", {
		Name = "Coins",
		Position = UDim2.fromScale(0.02, 0.025),
		Size = UDim2.fromScale(0.15, 0.05),
		BackgroundColor3 = UI.Colors.ink,
		BackgroundTransparency = 0.15,
		Parent = gui,
	}, { UI.corner(0.5), UI.stroke(Color3.new(0, 0, 0), 2, 0.3), sizeLimit(260, 54) })
	UI.new("Frame", {
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.fromScale(0.05, 0.5),
		Size = UDim2.fromScale(0.7, 0.7),
		SizeConstraint = Enum.SizeConstraint.RelativeYY,
		BackgroundColor3 = UI.Colors.gold,
		Parent = coins,
	}, { UI.corner(1), UI.stroke(Color3.fromHex("#B8860B"), 2, 0) })
	local coinsLabel = UI.label({
		Position = UDim2.fromScale(0.3, 0.12),
		Size = UDim2.fromScale(0.64, 0.76),
		TextXAlignment = Enum.TextXAlignment.Right,
		Font = UI.Fonts.title,
		Text = "0",
		Parent = coins,
	})
	local runCoinsLabel = UI.label({
		Position = UDim2.fromScale(0.04, 1.08),
		Size = UDim2.fromScale(1, 0.55),
		TextXAlignment = Enum.TextXAlignment.Left,
		TextColor3 = UI.Colors.gold,
		TextStrokeTransparency = 0.4,
		Text = "",
		Parent = coins,
	})

	-- End run
	local endButton = UI.button({
		Name = "EndRun",
		AnchorPoint = Vector2.new(1, 1),
		Position = UDim2.fromScale(0.98, 0.95),
		Size = UDim2.fromScale(0.1, 0.05),
		BackgroundColor3 = Color3.fromHex("#B23A3A"),
		Text = "END RUN",
		Parent = gui,
	}, Actions.endRun)
	sizeLimit(170, 50).Parent = endButton

	-- Popups and banners
	local popup = UI.label({
		Name = "Popup",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.79, 0.42),
		Size = UDim2.fromScale(0.3, 0.1),
		Font = UI.Fonts.title,
		TextStrokeTransparency = 0,
		TextTransparency = 1,
		TextStrokeColor3 = Color3.fromHex("#2A1A0A"),
		ZIndex = 10,
		Parent = gui,
	})
	local popupSub = UI.label({
		Name = "PopupSub",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.79, 0.5),
		Size = UDim2.fromScale(0.25, 0.042),
		TextStrokeTransparency = 0.2,
		TextTransparency = 1,
		ZIndex = 10,
		Parent = gui,
	})
	local banner = UI.label({
		Name = "Banner",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.84),
		Size = UDim2.fromScale(0.5, 0.075),
		Font = UI.Fonts.title,
		TextStrokeTransparency = 0,
		TextTransparency = 1,
		ZIndex = 9,
		Parent = gui,
	})
	local toasts = UI.new("Frame", {
		Name = "Toasts",
		AnchorPoint = Vector2.new(1, 1),
		Position = UDim2.fromScale(0.975, 0.86),
		Size = UDim2.fromScale(0.2, 0.3),
		BackgroundTransparency = 1,
		Parent = gui,
	}, {
		UI.new("UIListLayout", {
			FillDirection = Enum.FillDirection.Vertical,
			HorizontalAlignment = Enum.HorizontalAlignment.Right,
			VerticalAlignment = Enum.VerticalAlignment.Bottom,
			SortOrder = Enum.SortOrder.LayoutOrder,
			Padding = UDim.new(0.02, 0),
		}),
	})
	local hint = UI.label({
		Name = "Hint",
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.fromScale(0.5, 0.95),
		Size = UDim2.fromScale(0.6, 0.045),
		TextStrokeTransparency = 0.3,
		Text = HINT_TEXT,
		Parent = gui,
	})

	refs = {
		combo = combo,
		fill = fill,
		comboLeft = comboLeft,
		fillGradient = fillGradient,
		comboRight = comboRight,
		materialLabel = materialLabel,
		nailLabel = nailLabel,
		coinsLabel = coinsLabel,
		runCoinsLabel = runCoinsLabel,
		popup = popup,
		popupSub = popupSub,
		banner = banner,
		toasts = toasts,
		hint = hint,
	}
end

-- Per-frame labels only touch Text when it changes (each write re-lays out
-- scaled text).
local lastText: { [TextLabel]: string } = {}
local function setText(label: TextLabel, text: string)
	if lastText[label] ~= text then
		lastText[label] = text
		label.Text = text
	end
end

---------------------------------------------------------------------------
-- Pieces of feedback
---------------------------------------------------------------------------
local function fadeLabel(label: TextLabel, holdTime: number, token: () -> boolean)
	label.TextTransparency = 0
	label.TextStrokeTransparency = 0
	task.delay(holdTime, function()
		if token() then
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
	popupSub.TextColor3 = color:Lerp(Color3.new(1, 1, 1), 0.5)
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
	local frame = UI.new("Frame", {
		Size = UDim2.fromScale(1, 0.2),
		BackgroundColor3 = UI.Colors.ink,
		BackgroundTransparency = 0.15,
		Parent = refs.toasts,
	}, { UI.corner(0.4), UI.stroke(color, 2, 0) })
	UI.label({
		Position = UDim2.fromScale(0.06, 0.15),
		Size = UDim2.fromScale(0.88, 0.7),
		Font = UI.Fonts.title,
		TextColor3 = color,
		TextStrokeTransparency = 0.3,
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
local function refreshStatic()
	local run = State.run
	if not run then
		return
	end
	local material = Materials.get(run.materialIndex)
	setText(refs.materialLabel, string.upper(material.name))
	setText(refs.nailLabel, `NAIL {run.nailsDriven + 1}`)
	setText(refs.runCoinsLabel, `+{Format.number(run.coinsEarned)} this run`)
end

local function onFrame(dt: number)
	if not gui.Enabled then
		return
	end
	local run, stats = State.run, State.runStats
	if not run or not stats then
		return
	end
	local t = Workspace:GetServerTimeNow()

	-- Combo bar. In a frenzy it turns into the frenzy timer (also while a
	-- frenzy that carried over waits for the next nail).
	local frenzy = if run.active then Run.frenzyPhase(run, t) else nil
	local frenzyBar = run.active and t < run.frenzyEnd
	if frenzyBar ~= frenzyStyled then
		frenzyStyled = frenzyBar
		refs.fillGradient.Color = if frenzyStyled then FRENZY_COLORS else COMBO_COLORS
	end
	if frenzyBar then
		shownFill =
			math.clamp((run.frenzyEnd - math.max(t, run.frenzyStart)) / Config.FRENZY_TIME, 0, 1)
		setText(refs.comboLeft, "FRENZY!")
		setText(refs.comboRight, `POWER {Format.mult(Run.strength(1, stats))}`)
	else
		local fill = Run.comboFillAt(run, t)
		shownFill += (fill - shownFill) * (1 - math.exp(-dt * 18))
		local count = Run.comboCountAt(run, t)
		setText(refs.comboLeft, if count > 0 then `COMBO x{count}` else "COMBO")
		setText(refs.comboRight, `POWER {Format.mult(Run.strength(fill, stats))}`)
	end
	refs.fill.Size = UDim2.fromScale(math.clamp(shownFill, 0, 1), 1)
	refs.fill.Visible = shownFill > 0.005

	if frenzy == "on" then
		setText(refs.hint, FRENZY_HINT)
		refs.hint.Visible = true
	else
		setText(refs.hint, HINT_TEXT)
		refs.hint.Visible = not State.hasStruck
			and run.active
			and not frenzyBar
			and t >= run.swayStart
	end
end

local function onStruck(outcome: StrikeOutcome)
	local style = QUALITY_TEXT[outcome.quality] or QUALITY_TEXT.Good
	if outcome.snapped then
		showPopup("SNAPPED!", UI.Colors.red, "The nail broke")
		showBanner("RUN OVER", UI.Colors.red, 1.2)
		return
	end
	local sub = if outcome.depthGained > 0
		then `+{string.format("%.1f", outcome.depthGained * 100)}%  ·  {Format.mult(
			outcome.strength
		)}`
		else "combo lost"
	if outcome.frenzy then
		frenzyHits += 1
		showPopup(`FRENZY x{frenzyHits}`, FRENZY_COLOR, sub)
		UI.pop(refs.combo, 1.05)
	else
		showPopup(style.text, style.color, sub)
		UI.pop(refs.combo, if outcome.quality == "Perfect" then 1.08 else 1.03)
	end
	if outcome.frenzyStarted then
		frenzyHits = 0
		showBanner("FRENZY! CLICK AS FAST AS YOU CAN!", FRENZY_COLOR, 1.8)
	end

	local run = State.run
	if outcome.nailCompleted and run then
		local material = Materials.get(run.materialIndex)
		showBanner(`NAIL DRIVEN!  Next: {string.upper(material.name)}`, UI.Colors.gold, 1.4)
		Sounds.play("reward", 0.9)
	end
	refreshStatic()
end

local function onServerOutcome(outcome: StrikeOutcome)
	for _, chestId in outcome.chests do
		local chest = Config.CHEST_BY_ID[chestId]
		if chest then
			toast(`+1 {chest.name}!`, UI.hex(chest.color))
			Sounds.play("reward", 1.1)
		end
	end
	refreshStatic()
end

local function onModeChanged(mode: State.Mode)
	gui.Enabled = mode == "run"
	if mode == "run" then
		shownFill = 0
		refreshStatic()
		local run = State.run
		if run and run.nailsDriven == 0 then
			showBanner("GET READY...", UI.Colors.text, 1.2)
		end
	end
end

---------------------------------------------------------------------------
-- Lifecycle
---------------------------------------------------------------------------
function Hud.init()
	build()
	State.Struck:Connect(onStruck)
	State.ServerOutcome:Connect(onServerOutcome)
	State.ModeChanged:Connect(onModeChanged)
	State.RunChanged:Connect(function()
		if gui.Enabled then
			refreshStatic()
		end
	end)
	State.CoinsChanged:Connect(function(coins)
		refs.coinsLabel.Text = Format.number(coins)
	end)
	State.Notice:Connect(function(message)
		if gui.Enabled then
			toast(message, UI.Colors.orange)
		end
	end)
end

function Hud.start()
	RunService.RenderStepped:Connect(onFrame)
end

return Hud
