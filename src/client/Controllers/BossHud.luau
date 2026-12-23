--!strict
-- The boss fight's screen. When a boss's material comes up the screen goes
-- dark and the boss's name and title come in over it (the boss itself
-- arrives on the bench, see BossController). Once the hammer swings, the
-- dark lifts to a vignette and a line at the top says what to do:
--   target   "Hit the glowing nail!"
--   rising   "It's pulling the nail out - TAP!" with the nail's depth
--            draining in a red bar
--   pattern  "Watch the order" while the nails flash, then "Repeat the order 2/4"
-- Winning flashes the boss's glow and "Boss cleared!"; a nail torn out says so.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage.Shared
local Config = require(Shared.Config)
local Types = require(Shared.Types)
local Boss = require(Shared.Logic.Boss)
local Run = require(Shared.Logic.Run)
local Format = require(Shared.Logic.Format)

local Client = script.Parent.Parent
local State = require(Client.State)
local UI = require(Client.UI)
local Forge = require(Client.Forge)
local Sounds = require(Client.Sounds)

type RunState = Types.RunState
type StrikeOutcome = Types.StrikeOutcome

local C = Forge.C

local INTRO_DARK = 0.25 -- the screen's transparency at its darkest
local FIGHT_DARK = 0.72 -- the vignette's, once the fight is on

local BossHud = {}

local gui: ScreenGui
local shade: Frame
local vignette: Frame
local title: TextLabel
local subtitle: TextLabel
local odds: TextLabel
local titleBox: Frame
local hint: TextLabel
local phaseLabel: TextLabel
local riseBar: Frame
local riseFill: Frame
local outro: TextLabel

local shownKey = "" -- level|boss of the fight on screen
local introStart = 0
local lastKind = ""
local lastPhase = 0

local function build()
	gui = UI.screen("BossHud", 4)
	gui.IgnoreGuiInset = true

	shade = UI.new("Frame", {
		Name = "Shade",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Color3.new(0, 0, 0),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Parent = gui,
	})
	vignette = UI.new("Frame", {
		Name = "Vignette",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Color3.new(0, 0, 0),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Parent = gui,
	}, {
		UI.new("UIGradient", {
			Transparency = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 0),
				NumberSequenceKeypoint.new(0.22, 1),
				NumberSequenceKeypoint.new(0.78, 1),
				NumberSequenceKeypoint.new(1, 0),
			}),
		}),
	})

	titleBox = UI.new("Frame", {
		Name = "Title",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.26),
		Size = UDim2.fromScale(0.7, 0.2),
		BackgroundTransparency = 1,
		Visible = false,
		Parent = gui,
	})
	title = Forge.fancyText({
		Name = "Name",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, 0),
		Size = UDim2.fromScale(1, 0.55),
		TextXAlignment = Enum.TextXAlignment.Center,
		Parent = titleBox,
	}, {
		fill = Forge.fancyFill(C.goldText),
		outline = Forge.FANCY_INK,
		shadow = Forge.FANCY_SHADE,
	})
	subtitle = Forge.text({
		Name = "Subtitle",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, 0.58),
		Size = UDim2.fromScale(1, 0.2),
		TextXAlignment = Enum.TextXAlignment.Center,
		TextScaled = true,
		Parent = titleBox,
	})
	odds = Forge.text({
		Name = "Odds",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, 0.8),
		Size = UDim2.fromScale(1, 0.18),
		TextXAlignment = Enum.TextXAlignment.Center,
		TextScaled = true,
		TextColor3 = C.muted,
		Parent = titleBox,
	})

	hint = Forge.fancyText({
		Name = "Hint",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, 0.135),
		Size = UDim2.fromScale(0.55, 0.06),
		TextXAlignment = Enum.TextXAlignment.Center,
		Visible = false,
		Parent = gui,
	}, {
		fill = Forge.fancyFill(C.cream),
		outline = Forge.FANCY_INK,
		shadow = Forge.FANCY_SHADE,
	})
	phaseLabel = Forge.text({
		Name = "Phase",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, 0.2),
		Size = UDim2.fromScale(0.4, 0.03),
		TextXAlignment = Enum.TextXAlignment.Center,
		TextScaled = true,
		TextColor3 = C.muted,
		Visible = false,
		Parent = gui,
	})

	riseBar = UI.new("Frame", {
		Name = "Rise",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, 0.24),
		Size = UDim2.fromScale(0.28, 0.018),
		BackgroundColor3 = C.ink,
		BackgroundTransparency = 0.25,
		Visible = false,
		Parent = gui,
	}, {
		UI.corner(1),
		UI.stroke(C.line, 2, 0.2),
	})
	riseFill = UI.new("Frame", {
		Name = "Fill",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = C.red,
		Parent = riseBar,
	}, {
		UI.corner(1),
	})

	outro = Forge.fancyText({
		Name = "Outro",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.3),
		Size = UDim2.fromScale(0.6, 0.11),
		TextXAlignment = Enum.TextXAlignment.Center,
		TextTransparency = 1,
		Parent = gui,
	}, {
		fill = Forge.fancyFill(C.goldText),
		outline = Forge.FANCY_INK,
		shadow = Forge.FANCY_SHADE,
	})
end

local function hideFight()
	shownKey = ""
	titleBox.Visible = false
	local holder = hint.Parent :: Frame
	holder.Visible = false
	phaseLabel.Visible = false
	riseBar.Visible = false
	TweenService:Create(shade, TweenInfo.new(0.6), { BackgroundTransparency = 1 }):Play()
	TweenService:Create(vignette, TweenInfo.new(0.6), { BackgroundTransparency = 1 }):Play()
end

local function showOutro(text: string, color: Color3)
	outro.Text = text
	Forge.setFancyFill(outro, Forge.fancyFill(color))
	outro.TextTransparency = 0
	UI.pop(outro.Parent :: GuiObject, 1.6)
	task.delay(1.6, function()
		TweenService:Create(outro, TweenInfo.new(0.5), { TextTransparency = 1 }):Play()
	end)
end

local function startFight(_run: RunState, boss: Types.BossState)
	local def = Boss.def(boss)
	local material = Config.MATERIAL_BY_ID[def.material]
	introStart = os.clock()
	lastKind = ""
	lastPhase = 0
	title.Text = string.upper(def.name)
	Forge.setFancyFill(title, Forge.fancyFill(Color3.fromHex(def.glow)))
	subtitle.Text = def.title
	subtitle.TextColor3 = C.cream
	odds.Text = if material
		then `{material.name}  ·  {Format.chance(material.chance, material.decades)}`
		else ""
	titleBox.Visible = true
	UI.pop(titleBox, 1.4)
	shade.BackgroundTransparency = 1
	TweenService:Create(shade, TweenInfo.new(0.8), { BackgroundTransparency = INTRO_DARK }):Play()
	Sounds.play("thump", 0.6, 1)
	task.delay(0.5, function()
		Sounds.play("snap", 0.5, 0.6)
	end)
end

local function hintFor(boss: Types.BossState, c: number): string
	local kind = Boss.phaseKind(boss)
	if kind == "target" then
		return "Hit the glowing nail!"
	elseif kind == "rising" then
		return "Strike fast to keep it down!"
	end
	if c < boss.showUntil then
		return "Watch the order"
	end
	return `Repeat the order  {boss.patternPos}/{#boss.pattern}`
end

local function onFrame()
	local run = State.run
	local boss = if run and State.atBench() and run.active then run.boss else nil
	if not run or not boss then
		if shownKey ~= "" then
			hideFight()
		end
		return
	end
	local key = `{run.level}|{boss.id}`
	if key ~= shownKey then
		shownKey = key
		startFight(run, boss)
	end
	local now = Workspace:GetServerTimeNow()
	local c = Run.clock(run, now)
	local swinging = c >= run.swayStart

	if swinging and titleBox.Visible and os.clock() - introStart > 1 then
		-- the fight is on: the name goes and the dark lifts to a vignette
		titleBox.Visible = false
		TweenService:Create(shade, TweenInfo.new(0.5), { BackgroundTransparency = 0.88 }):Play()
		TweenService:Create(vignette, TweenInfo.new(0.5), { BackgroundTransparency = FIGHT_DARK })
			:Play()
	end

	local kind = Boss.phaseKind(boss)
	local holder = hint.Parent :: Frame
	holder.Visible = swinging
	phaseLabel.Visible = swinging
	if swinging then
		hint.Text = hintFor(boss, c)
		local phases = #Boss.def(boss).phases
		local goal = (Config.BOSS_PHASE_GOAL :: any)[kind] :: number
		phaseLabel.Text = if phases > 1
			then `Phase {boss.phase}/{phases}  ·  {math.min(boss.progress, goal)}/{goal}`
			else "Drive one nail all the way in"
		if kind ~= lastKind or boss.phase ~= lastPhase then
			if lastKind ~= "" then
				UI.pop(hint.Parent :: GuiObject, 1.3)
				Sounds.play("whoosh", 0.8)
			end
			lastKind, lastPhase = kind, boss.phase
		end
	end

	riseBar.Visible = swinging and kind == "rising"
	if kind == "rising" then
		local depth = math.clamp(Boss.depthAt(boss, boss.target, c), 0, 1)
		riseFill.Size = UDim2.fromScale(depth, 1)
		riseFill.BackgroundColor3 = C.red:Lerp(C.goldText, depth)
	end
end

local function onOutcome(outcome: StrikeOutcome)
	if outcome.bossWon then
		showOutro("Boss cleared!", C.goldText)
		Sounds.play("reward", 0.8)
		Sounds.play("perfect", 0.7)
	elseif outcome.tornOut then
		showOutro("TORN OUT!", C.red)
	elseif outcome.wrongNail then
		Sounds.play("snap", 1.3, 0.4)
	elseif outcome.patternDone then
		Sounds.play("perfect", 1.2)
	end
end

function BossHud.init()
	build()
	State.Struck:Connect(onOutcome)
	State.ServerOutcome:Connect(function(outcome)
		-- only the server knows when the boss tore the nail out
		if outcome.tornOut then
			onOutcome(outcome)
		end
	end)
end

function BossHud.start()
	RunService.RenderStepped:Connect(onFrame)
end

return BossHud
