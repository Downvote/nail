--!strict
-- In-run HUD: combo bar (top), timing strip, bend gauge, depth meter with
-- chest milestones (left), coins (top right), strike popups and banners.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage.Shared
local Config = require(Shared.Config)
local Types = require(Shared.Types)
local Run = require(Shared.Logic.Run)
local Hammers = require(Shared.Logic.Hammers)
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

local Hud = {}

local gui: ScreenGui
local refs: { [string]: any } = {}
local milestoneMarkers: { Frame } = {}
local markersFor = 0 -- material index the markers were built for
local shownFill = 0
local shownDepth = 0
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
	local fill = UI.new("Frame", {
		Name = "Fill",
		Size = UDim2.fromScale(0, 1),
		BackgroundColor3 = Color3.new(1, 1, 1),
		Parent = combo,
	}, {
		UI.corner(0.5),
		UI.new("UIGradient", {
			Color = ColorSequence.new(Color3.fromHex("#FF6A00"), Color3.fromHex("#FFE14D")),
		}),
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

	-- Timing strip: where the hammer is vs. the nail head's sweet spot
	local strip = UI.new("Frame", {
		Name = "Timing",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, 0.08),
		Size = UDim2.fromScale(0.46, 0.02),
		BackgroundColor3 = UI.Colors.ink,
		BackgroundTransparency = 0.3,
		Parent = gui,
	}, { UI.corner(0.5), sizeLimit(760, 26) })
	local goodZone = UI.new("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(0.2, 1),
		BackgroundColor3 = Color3.fromHex("#8CF28C"),
		BackgroundTransparency = 0.55,
		Parent = strip,
	}, { UI.corner(0.5) })
	local perfectZone = UI.new("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(0.1, 1),
		BackgroundColor3 = Color3.fromHex("#FFD54A"),
		BackgroundTransparency = 0.1,
		Parent = strip,
	}, { UI.corner(0.5) })
	local headTick = UI.new("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.new(0, 3, 1.5, 0),
		BackgroundColor3 = Color3.new(1, 1, 1),
		BorderSizePixel = 0,
		ZIndex = 2,
		Parent = strip,
	})
	local hammerMarker = UI.new("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0, 0.5),
		Size = UDim2.new(0, 12, 2.1, 0),
		BackgroundColor3 = UI.Colors.orange,
		ZIndex = 3,
		Parent = strip,
	}, { UI.cornerPx(4), UI.stroke(Color3.new(0, 0, 0), 2, 0.1) })

	-- Bend gauge
	local bend = UI.new("Frame", {
		Name = "Bend",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, 0.115),
		Size = UDim2.fromScale(0.2, 0.015),
		BackgroundColor3 = Color3.new(1, 1, 1),
		Parent = gui,
	}, {
		UI.corner(0.5),
		UI.stroke(Color3.new(0, 0, 0), 2, 0.3),
		sizeLimit(340, 18),
		UI.new("UIGradient", {
			Color = ColorSequence.new({
				ColorSequenceKeypoint.new(0, Color3.fromHex("#FF3B30")),
				ColorSequenceKeypoint.new(0.25, Color3.fromHex("#FFCC00")),
				ColorSequenceKeypoint.new(0.5, Color3.fromHex("#4CD964")),
				ColorSequenceKeypoint.new(0.75, Color3.fromHex("#FFCC00")),
				ColorSequenceKeypoint.new(1, Color3.fromHex("#FF3B30")),
			}),
		}),
	})
	local needle = UI.new("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.new(0, 5, 2.2, 0),
		BackgroundColor3 = Color3.new(1, 1, 1),
		Parent = bend,
	}, { UI.cornerPx(2), UI.stroke(Color3.new(0, 0, 0), 2, 0) })
	UI.label({
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(0, -8, 0.5, 0),
		Size = UDim2.fromScale(0.35, 1.8),
		TextXAlignment = Enum.TextXAlignment.Right,
		TextColor3 = UI.Colors.muted,
		TextStrokeTransparency = 0.4,
		Text = "BEND",
		Parent = bend,
	})

	-- Depth meter
	local depth = UI.new("Frame", {
		Name = "Depth",
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.fromScale(0.035, 0.57),
		Size = UDim2.fromScale(0.032, 0.44),
		BackgroundColor3 = UI.Colors.ink,
		BackgroundTransparency = 0.2,
		Parent = gui,
	}, { UI.corner(0.35), UI.stroke(Color3.new(0, 0, 0), 3, 0.2) })
	local depthFill = UI.new("Frame", {
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.fromScale(0, 1),
		Size = UDim2.fromScale(1, 0),
		BackgroundColor3 = UI.Colors.gold,
		Parent = depth,
	}, { UI.corner(0.35) })
	local materialLabel = UI.label({
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.fromScale(0, -0.03),
		Size = UDim2.fromScale(6, 0.08),
		TextXAlignment = Enum.TextXAlignment.Left,
		Font = UI.Fonts.title,
		TextStrokeTransparency = 0.2,
		Text = "BALSA",
		Parent = depth,
	})
	local nailLabel = UI.label({
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.fromScale(0, -0.115),
		Size = UDim2.fromScale(5, 0.05),
		TextXAlignment = Enum.TextXAlignment.Left,
		TextColor3 = UI.Colors.muted,
		TextStrokeTransparency = 0.4,
		Text = "NAIL 1",
		Parent = depth,
	})
	local percentLabel = UI.label({
		Position = UDim2.fromScale(0, 1.02),
		Size = UDim2.fromScale(4, 0.06),
		TextXAlignment = Enum.TextXAlignment.Left,
		Font = UI.Fonts.title,
		TextStrokeTransparency = 0.3,
		Text = "0%",
		Parent = depth,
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
		Text = "Click, tap or press Space when the hammer is over the nail head!",
		Parent = gui,
	})

	refs = {
		combo = combo,
		fill = fill,
		comboLeft = comboLeft,
		comboRight = comboRight,
		goodZone = goodZone,
		perfectZone = perfectZone,
		headTick = headTick,
		hammerMarker = hammerMarker,
		needle = needle,
		depth = depth,
		depthFill = depthFill,
		materialLabel = materialLabel,
		nailLabel = nailLabel,
		percentLabel = percentLabel,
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
			TweenService:Create(label, UI.Tweens.smooth, { TextTransparency = 1, TextStrokeTransparency = 1 }):Play()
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

local function rebuildMilestones(materialIndex: number)
	for _, marker in milestoneMarkers do
		marker:Destroy()
	end
	table.clear(milestoneMarkers)
	local material = Materials.get(materialIndex)
	for i, milestone in material.milestones do
		local chest = Config.CHEST_BY_ID[milestone.chest]
		local marker = UI.new("Frame", {
			Name = `Milestone{i}`,
			AnchorPoint = Vector2.new(0, 0.5),
			Position = UDim2.new(1, 6, 1 - milestone.depth, 0),
			Size = UDim2.fromScale(0.9, 0.9),
			SizeConstraint = Enum.SizeConstraint.RelativeXX,
			BackgroundColor3 = if chest then UI.hex(chest.color) else UI.Colors.gold,
			BackgroundTransparency = 0.55,
			ZIndex = 2,
			Parent = refs.depth,
		}, { UI.corner(0.3), UI.stroke(Color3.new(0, 0, 0), 2, 0.2) })
		table.insert(milestoneMarkers, marker)
	end
	markersFor = materialIndex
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
	if markersFor ~= run.materialIndex then
		rebuildMilestones(run.materialIndex)
	end
	for i, marker in milestoneMarkers do
		marker.BackgroundTransparency = if i <= run.milestonesHit then 0 else 0.55
	end
	setText(refs.materialLabel, string.upper(material.name))
	setText(refs.nailLabel, `NAIL {run.nailsDriven + 1}`)
	refs.depthFill.BackgroundColor3 = UI.hex(material.color):Lerp(Color3.new(1, 1, 1), 0.15)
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

	-- Combo
	local fill = Run.comboFillAt(run, t)
	shownFill += (fill - shownFill) * (1 - math.exp(-dt * 18))
	refs.fill.Size = UDim2.fromScale(math.clamp(shownFill, 0, 1), 1)
	refs.fill.Visible = shownFill > 0.005
	local count = Run.comboCountAt(run, t)
	setText(refs.comboLeft, if count > 0 then `COMBO x{count}` else "COMBO")
	setText(refs.comboRight, `POWER {Format.mult(Run.strength(fill, stats))}`)

	-- Timing strip
	local material = Materials.get(run.materialIndex)
	local perfect, good = Run.windows(stats, material)
	local head = Run.headOffset(run.depth, run.bend)
	local hammerX = if run.active then Run.swayOffset(run, t) else 0
	refs.goodZone.Position = UDim2.fromScale(0.5 + head / 2, 0.5)
	refs.goodZone.Size = UDim2.fromScale(good, 1)
	refs.perfectZone.Position = UDim2.fromScale(0.5 + head / 2, 0.5)
	refs.perfectZone.Size = UDim2.fromScale(perfect, 1)
	refs.headTick.Position = UDim2.fromScale(0.5 + head / 2, 0.5)
	refs.hammerMarker.Position = UDim2.fromScale(0.5 + hammerX / 2, 0.5)
	local ready = run.active and t >= run.swayStart and t >= run.lastStrike + Hammers.cooldown(stats)
	local inPerfect = math.abs(hammerX - head) <= perfect
	refs.hammerMarker.BackgroundTransparency = if ready then 0 else 0.65
	refs.hammerMarker.BackgroundColor3 = if inPerfect and ready then Color3.fromHex("#FFF27A") else UI.Colors.orange

	-- Bend
	refs.needle.Position = UDim2.fromScale(0.5 + math.clamp(run.bend, -1, 1) / 2, 0.5)

	-- Depth
	shownDepth += (run.depth - shownDepth) * (1 - math.exp(-dt * 16))
	refs.depthFill.Size = UDim2.fromScale(1, math.clamp(shownDepth, 0, 1))
	setText(refs.percentLabel, Format.percent(run.depth))

	refs.hint.Visible = not State.hasStruck and run.active and t >= run.swayStart
end

local function onStruck(outcome: StrikeOutcome)
	local style = QUALITY_TEXT[outcome.quality] or QUALITY_TEXT.Good
	if outcome.snapped then
		showPopup("SNAPPED!", UI.Colors.red, "The nail broke")
		showBanner("RUN OVER", UI.Colors.red, 1.2)
		return
	end
	local sub = if outcome.depthGained > 0
		then `+{string.format("%.1f", outcome.depthGained * 100)}%  ·  {Format.mult(outcome.strength)}`
		else "combo lost"
	showPopup(style.text, style.color, sub)
	UI.pop(refs.combo, if outcome.quality == "Perfect" then 1.08 else 1.03)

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
		shownFill, shownDepth = 0, 0
		markersFor = 0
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
