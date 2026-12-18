--!strict
-- The first-join tutorial (Shared.Logic.Tutorial has the steps): once the
-- loading screen has gone, a new player gets a card at the top of the
-- screen, on the soft dark featherbox the HUD uses (Forge.shade): a row of
-- dots for how far along it is, the step's title, one short line with its
-- key words in gold, Next where the step only tells, and a small Skip in
-- the corner. A gold ring pulses round what the step is about (STRIKE,
-- AUTO, a sidebar tab, Auto Add), following it as it moves, and hides while
-- that isn't on screen. A step that asks for something moves on when the
-- player does it. At the end, or on Skip, the server is told (TutorialDone)
-- and the profile keeps it, so it never shows again. In Studio, /tutorial
-- (Systems/Cheats) shows it again from the start.
--
-- The hit ring (only while a step asks for strikes, so only in the
-- tutorial): a thin gold ring round your nail's head, and a second ring
-- that closes on it at an even speed and meets it just as the hammer is
-- right over the head, when the head ring lights and "HIT!" pops above it
-- (Shared.Logic.Tutorial.cue, timed by Run.nextCentre, the moment AUTO
-- strikes at).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage.Shared
local Net = require(Shared.Net)
local Logic = require(Shared.Logic.Tutorial)
local Run = require(Shared.Logic.Run)

local Client = script.Parent.Parent
local State = require(Client.State)
local UI = require(Client.UI)
local Forge = require(Client.Forge)
local Motion = require(Client.Motion)
local StationRenderer = require(script.Parent.StationRenderer)

local Tutorial = {}

local player = Players.LocalPlayer
local RC = Forge.REF_C

local LOAD_WAIT = 75 -- seconds to wait for the loading screen at most
local START_DELAY = 1 -- seconds after it goes before the first card
local CARD_WIDTH = 0.3 -- of the screen's width
local CARD_MIN, CARD_MAX = 280, 540 -- its width in pixels at least and most
local CARD_TOP = 0.17 -- of the screen's height: under the rarity banner
local CARD_FOOT = 0.975 -- for a card at the bottom
local SHADE = { pad = 0.28, feather = 0.55, strength = 0.72 }
-- in reference pixels (Forge.k): the lettering, the Next pill's height,
-- the dots (a dot, the current one's length, the gap) and Skip's height
local TITLE_SIZE, BODY_SIZE, NEXT_HEIGHT = 36, 23, 38
local DOT, DOT_ON, DOT_GAP = 8, 24, 7
local SKIP_HEIGHT = 26
local SKIP_MIN = 20 -- pixels: Skip stays readable on small screens
local GOLD_HEX = RC.goldText:ToHex() -- the line's key words
local DOT_TWEEN = TweenInfo.new(0.22, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
-- the hit ring: its radius round the nail's head, in studs, and at least
-- this many reference pixels; how thick its gold lines are, and how far
-- the dark line under each shows past it on either side (so the rings
-- read over the bright sky behind the nail)
local CUE_RADIUS = 0.7
local CUE_MIN = 16
local CUE_LINE = 3
local CUE_EDGE = 1.25
local RING_GAP = 7 -- reference pixels between the ring and its target
local GLOW_GAP = 5 -- and between the ring and its soft glow
local RING_PULSE = 1.4 -- pulses a second
local RING_GOLD = RC.gold

local gui: ScreenGui? = nil
local card: Frame
local title: TextLabel
local body: TextLabel
local dots: { Frame } = {}
local skipButton: TextButton
local nextButton: TextButton
local foot: Frame
local ring: Frame
local ringStroke: UIStroke
local ringCorner: UICorner
local glow: Frame
local glowStroke: UIStroke
local glowCorner: UICorner
-- the hit ring's screen: the head ring, its light, the closing ring and
-- the word
local cueGui: ScreenGui? = nil
-- a ring: its gold line, and the dark line under it
type Loop = { front: Frame, line: UIStroke, back: Frame, shadow: UIStroke }
local cueHead: Loop
local cueLight: Frame
local cueRing: Loop
local cueWord: TextLabel
local cueWordStroke: UIStroke?
local index = 0
local over = false
local sizedFor = -1 -- the Forge.k the lettering was last sized for
local connections: { any } = {} -- RBXScriptConnections and Signal connections

-- What a step's ring goes round, if it's there.
local function findTarget(name: string?): GuiObject?
	if not name then
		return nil
	end
	local playerGui = player:FindFirstChildOfClass("PlayerGui")
	if not playerGui then
		return nil
	end
	local found: Instance? = nil
	if name == "strike" or name == "auto" then
		local hud = playerGui:FindFirstChild("Hud")
		found = hud and hud:FindFirstChild(if name == "strike" then "Strike" else "Auto")
	elseif name == "autoAdd" then
		local menus = playerGui:FindFirstChild("Menus")
		found = menus and menus:FindFirstChild("Auto Add", true)
	elseif string.sub(name, 1, 4) == "tab:" then
		local menu = playerGui:FindFirstChild("Menu")
		found = menu and menu:FindFirstChild(`{string.sub(name, 5)}Hit`, true)
	end
	return if found and found:IsA("GuiObject") then found else nil
end

-- The step's target, found once and kept while it's still on the screen's
-- tree; looked for again at most every LOOK_AGAIN seconds while it isn't
-- there (the deep search over the menus is too costly for every frame).
local LOOK_AGAIN = 0.5
local kept: { name: string?, inst: GuiObject?, at: number } =
	{ name = nil, inst = nil, at = -math.huge }
local function targetOf(name: string?): GuiObject?
	if kept.name == name and kept.inst and kept.inst:IsDescendantOf(player) then
		return kept.inst
	end
	local now = os.clock()
	if kept.name == name and now - kept.at < LOOK_AGAIN then
		return nil
	end
	kept.name, kept.inst, kept.at = name, findTarget(name), now
	return kept.inst
end

-- Whether `target` is on screen: it and everything it sits in shown.
local function shown(target: GuiObject): boolean
	local at: Instance? = target
	while at do
		if at:IsA("GuiObject") and not at.Visible then
			return false
		elseif at:IsA("ScreenGui") then
			return at.Enabled
		elseif at:IsA("CanvasGroup") and at.GroupTransparency > 0.9 then
			return false
		end
		at = at.Parent
	end
	return false
end

local function finish()
	if over then
		return
	end
	over = true
	Net.event("TutorialDone"):FireServer()
	local profile = State.profile
	if profile then
		profile.tutorialDone = true
	end
	for _, connection in connections do
		connection:Disconnect()
	end
	table.clear(connections)
	if cueGui then
		cueGui:Destroy()
		cueGui = nil
	end
	local screen = gui
	gui = nil
	if screen then
		ring.Visible = false
		glow.Visible = false
		Motion.fadeOut(card, function()
			screen:Destroy()
		end)
	end
end

local function place(step: Logic.Step)
	if step.where == "bottom" then
		card.AnchorPoint = Vector2.new(0.5, 1)
		card.Position = UDim2.fromScale(0.5, CARD_FOOT)
	else
		card.AnchorPoint = Vector2.new(0.5, 0)
		card.Position = UDim2.fromScale(0.5, CARD_TOP)
	end
end

local advance: (event: Logic.Event, tab: string?) -> ()

-- The dots: the steps done in dim gold, this one a longer gold bar, the
-- rest faint.
local function paintDots(animate: boolean)
	local k = Forge.k
	for i, dot in dots do
		local size = UDim2.fromOffset(
			math.floor((if i == index then DOT_ON else DOT) * k),
			math.max(4, math.floor(DOT * k))
		)
		dot.BackgroundColor3 = if i <= index then RC.gold else RC.cream
		dot.BackgroundTransparency = if i == index then 0 elseif i < index then 0.45 else 0.75
		if animate then
			TweenService:Create(dot, DOT_TWEEN, { Size = size }):Play()
		else
			dot.Size = size
		end
	end
end

local function show(i: number)
	index = i
	if Logic.finished(i) then
		finish()
		return
	end
	local step = Logic.STEPS[i]
	title.Text = step.title
	body.Text = Logic.rich(step.text, GOLD_HEX)
	paintDots(true)
	-- a step that waits for the player has no button: the foot goes
	foot.Visible = step.waitFor == nil
	nextButton.Text = if i == #Logic.STEPS then "Done" else "Next"
	place(step)
	Motion.bounce(card, 0.94)
	-- a step asking for the tab that's already open is done already
	if step.waitFor == "tab" and State.tab == step.tab then
		task.defer(advance, "tab", State.tab)
	end
end

advance = function(event: Logic.Event, tab: string?)
	if over or index < 1 then
		return
	end
	local after = Logic.advance(index, event, tab)
	if after ~= index then
		show(after)
	end
end

-- Sizes the lettering and the foot for the screen (Forge.k), when it changes.
local function sizeText()
	local k = Forge.k
	if k == sizedFor then
		return
	end
	sizedFor = k
	title.TextSize = math.max(16, math.floor(TITLE_SIZE * k))
	body.TextSize = math.max(13, math.floor(BODY_SIZE * k))
	local tall = math.max(28, math.floor(NEXT_HEIGHT * k))
	foot.Size = UDim2.new(1, 0, 0, tall + math.floor(4 * k))
	nextButton.Size = UDim2.fromOffset(math.floor(tall * 3.2), tall)
	local skipTall = math.max(SKIP_MIN, math.floor(SKIP_HEIGHT * k))
	skipButton.Size = UDim2.fromOffset(math.floor(skipTall * 2.6), skipTall)
	local row = dots[1] and dots[1].Parent
	if row and row:IsA("Frame") then
		row.Size = UDim2.new(1, 0, 0, math.max(6, math.floor(DOT * k)) + math.floor(2 * k))
		local list = row:FindFirstChildOfClass("UIListLayout")
		if list then
			list.Padding = UDim.new(0, math.floor(DOT_GAP * k))
		end
	end
	paintDots(false)
end

-- Puts `frame` round `at`/`size`, `gap` pixels out, its corners rounded
-- like a pill's (at most a third of its height).
local function wrap(frame: Frame, corner: UICorner, at: Vector2, size: Vector2, gap: number)
	frame.Position = UDim2.fromOffset(at.X - gap, at.Y - gap)
	frame.Size = UDim2.fromOffset(size.X + 2 * gap, size.Y + 2 * gap)
	corner.CornerRadius = UDim.new(0, math.min(size.X, size.Y) * 0.3 + gap)
end

-- The hit ring, on your nail's head while the step asks for strikes and
-- you're at the bench; hidden otherwise.
local function hideCue()
	local screen = cueGui
	if screen and screen.Enabled then
		screen.Enabled = false
	end
end

-- Puts a ring `size` pixels across at `at`, its gold line `thick` pixels
-- and `alpha` opaque, the dark line under it showing CUE_EDGE past it on
-- both sides (the strokes grow outwards from the frames' edges).
local function setLoop(loop: Loop, at: UDim2, size: number, thick: number, alpha: number)
	local edge = math.max(1, CUE_EDGE * Forge.k)
	local shown = alpha > 0
	loop.front.Visible, loop.back.Visible = shown, shown
	loop.front.Position, loop.back.Position = at, at
	loop.front.Size = UDim2.fromOffset(size, size)
	loop.back.Size = UDim2.fromOffset(size - 2 * edge, size - 2 * edge)
	loop.line.Thickness, loop.shadow.Thickness = thick, thick + 2 * edge
	loop.line.Transparency, loop.shadow.Transparency = 1 - alpha, 1 - 0.55 * alpha
end

local function updateCue(step: Logic.Step?)
	local screen = cueGui
	local run = State.run
	local camera = Workspace.CurrentCamera
	if
		not screen
		or not step
		or not step.cue
		or not State.working()
		or not run
		or not run.active
		or not camera
	then
		hideCue()
		return
	end
	local head = StationRenderer.myNailHead()
	local now = Workspace:GetServerTimeNow()
	-- the pass over the head that's coming, or the one just gone
	local at = Run.nextCentre(run, now - Logic.CUE_FLASH)
	if not head or not at then
		hideCue()
		return
	end
	local centre, inFront = camera:WorldToViewportPoint(head)
	if not inFront then
		hideCue()
		return
	end
	local edge = camera:WorldToViewportPoint(head + camera.CFrame.RightVector * CUE_RADIUS)
	local k = Forge.k
	local radius = math.max(
		CUE_MIN * k,
		(Vector2.new(edge.X, edge.Y) - Vector2.new(centre.X, centre.Y)).Magnitude
	)
	local cue = Logic.cue(at - now)
	local where = UDim2.fromOffset(centre.X, centre.Y)
	local across = UDim2.fromOffset(2 * radius, 2 * radius)
	setLoop(cueHead, where, 2 * radius, (CUE_LINE + 1.5 * cue.lit) * k, 1 - 0.45 * (1 - cue.lit))
	cueLight.Position, cueLight.Size = where, across
	cueLight.BackgroundTransparency = 1 - 0.38 * cue.lit
	local wide = 2 * radius * cue.scale
	setLoop(cueRing, where, wide, CUE_LINE * k, 0.9 * cue.ring)
	cueWord.Position = UDim2.fromOffset(centre.X, centre.Y - radius - 4 * k)
	cueWord.TextSize = math.max(16, math.floor(30 * k * (0.85 + 0.15 * cue.lit)))
	cueWord.TextTransparency = 1 - cue.lit
	local wordStroke = cueWordStroke
	if wordStroke then
		wordStroke.Transparency = 1 - cue.lit
	end
	screen.Enabled = true
end

-- The ring: round the step's target, pulsing, or hidden.
local clock = 0
local function follow(dt: number)
	if over or index < 1 then
		return
	end
	sizeText()
	clock += dt
	local step = Logic.STEPS[index]
	updateCue(step)
	local target = step and targetOf(step.target)
	if not target or not shown(target) then
		ring.Visible = false
		glow.Visible = false
		return
	end
	local k = Forge.k
	local size = target.AbsoluteSize
	local at = target.AbsolutePosition
	wrap(ring, ringCorner, at, size, RING_GAP * k)
	wrap(glow, glowCorner, at, size, (RING_GAP + GLOW_GAP) * k)
	local wave = 0.5 + 0.5 * math.sin(clock * RING_PULSE * 2 * math.pi)
	ringStroke.Thickness = (3 + 2 * wave) * k
	ringStroke.Transparency = 0.05 + 0.35 * (1 - wave)
	glowStroke.Thickness = (6 + 6 * wave) * k
	glowStroke.Transparency = 0.82 - 0.12 * wave
	ring.Visible = true
	glow.Visible = true
end

local function button(props: { [string]: any }): TextButton
	local b = UI.new("TextButton", {
		AutoButtonColor = false,
		BackgroundColor3 = props.color,
		BackgroundTransparency = props.see or 0,
		BorderSizePixel = 0,
		FontFace = Forge.Fonts.round,
		Text = props.text,
		TextColor3 = props.ink,
		TextScaled = true,
		Size = props.size,
		LayoutOrder = props.order,
		Name = props.name,
		Parent = props.parent,
	}) :: TextButton
	UI.new("UICorner", { CornerRadius = UDim.new(0.5, 0), Parent = b })
	UI.new("UIPadding", {
		PaddingTop = UDim.new(0.18, 0),
		PaddingBottom = UDim.new(0.18, 0),
		PaddingLeft = UDim.new(0, 10),
		PaddingRight = UDim.new(0, 10),
		Parent = b,
	})
	Motion.button(b)
	return b
end

local function build()
	local screen = UI.screen("Tutorial", 20)
	gui = screen

	-- the ring and its soft glow: outlines only, letting clicks through
	local function outline(name: string, z: number): (Frame, UIStroke, UICorner)
		local frame = UI.new("Frame", {
			Name = name,
			BackgroundTransparency = 1,
			Active = false,
			Interactable = false,
			Visible = false,
			ZIndex = z,
			Parent = screen,
		}) :: Frame
		local corner = UI.new("UICorner", { Parent = frame }) :: UICorner
		local stroke = UI.new("UIStroke", {
			Color = RING_GOLD,
			Thickness = 3,
			ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
			Parent = frame,
		}) :: UIStroke
		return frame, stroke, corner
	end
	glow, glowStroke, glowCorner = outline("Glow", 1)
	ring, ringStroke, ringCorner = outline("Ring", 2)

	-- The card holds the featherbox (Forge.shade) and, over it, the words
	-- in a frame of their own that grows to fit them; the card is as tall
	-- as that frame (fitCard). The featherbox must not sit among the
	-- laid-out words: there it was laid out as their first row, as tall as
	-- the card and more, which pushed the words off the bottom of the
	-- screen, and since its size comes from the card's, which it set, the
	-- card kept resizing and the dark box swept over the screen (request:
	-- "a flickering shadow that appears every few seconds across all
	-- graphics", "the tutorial isnt showing"; docs/expansion.md).
	card = UI.new("Frame", {
		Name = "Card",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, CARD_TOP),
		Size = UDim2.fromScale(CARD_WIDTH, 0),
		BackgroundTransparency = 1,
		ZIndex = 3,
		Parent = screen,
	}) :: Frame
	UI.new("UISizeConstraint", {
		MinSize = Vector2.new(CARD_MIN, 0),
		MaxSize = Vector2.new(CARD_MAX, math.huge),
		Parent = card,
	})
	Forge.shade(card, SHADE.pad, SHADE.feather, SHADE.strength)
	local content = UI.new("Frame", {
		Name = "Content",
		Size = UDim2.fromScale(1, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
		ZIndex = 3,
		Parent = card,
	}) :: Frame
	UI.new("UIListLayout", {
		FillDirection = Enum.FillDirection.Vertical,
		HorizontalAlignment = Enum.HorizontalAlignment.Center,
		SortOrder = Enum.SortOrder.LayoutOrder,
		Padding = UDim.new(0, 6),
		Parent = content,
	})
	UI.new("UIPadding", {
		PaddingTop = UDim.new(0, 8),
		PaddingBottom = UDim.new(0, 8),
		Parent = content,
	})
	-- the card as tall as its words, unscaled (Motion.bounce scales the card)
	local function fitCard()
		local bounce = card:FindFirstChildOfClass("UIScale")
		local k = if bounce and bounce.Scale > 0 then bounce.Scale else 1
		local tall = math.ceil(content.AbsoluteSize.Y / k)
		if card.Size.Y.Offset ~= tall then
			card.Size = UDim2.new(CARD_WIDTH, 0, 0, tall)
		end
	end
	content:GetPropertyChangedSignal("AbsoluteSize"):Connect(fitCard)
	fitCard()

	-- the dots: one a step, in a row over the title
	local row = UI.new("Frame", {
		Name = "Dots",
		Size = UDim2.new(1, 0, 0, DOT),
		BackgroundTransparency = 1,
		LayoutOrder = 1,
		ZIndex = 4,
		Parent = content,
	}) :: Frame
	UI.new("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		HorizontalAlignment = Enum.HorizontalAlignment.Center,
		VerticalAlignment = Enum.VerticalAlignment.Center,
		SortOrder = Enum.SortOrder.LayoutOrder,
		Padding = UDim.new(0, DOT_GAP),
		Parent = row,
	})
	table.clear(dots)
	for i in Logic.STEPS do
		local dot = UI.new("Frame", {
			Name = `Dot{i}`,
			Size = UDim2.fromOffset(DOT, DOT),
			BackgroundColor3 = RC.cream,
			BackgroundTransparency = 0.75,
			BorderSizePixel = 0,
			LayoutOrder = i,
			ZIndex = 4,
			Parent = row,
		}) :: Frame
		UI.new("UICorner", { CornerRadius = UDim.new(1, 0), Parent = dot })
		table.insert(dots, dot)
	end

	title = Forge.label({
		Name = "Title",
		Size = UDim2.fromScale(1, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		TextColor3 = RC.goldText,
		TextScaled = false,
		TextXAlignment = Enum.TextXAlignment.Center,
		TextWrapped = true,
		LayoutOrder = 2,
		ZIndex = 4,
		Parent = content,
	}, 2)

	-- one short line, its key words in gold (Logic.rich)
	body = Forge.label({
		Name = "Body",
		Size = UDim2.fromScale(1, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		FontFace = Forge.Fonts.softHeavy,
		TextColor3 = RC.cream,
		TextScaled = false,
		RichText = true,
		TextXAlignment = Enum.TextXAlignment.Center,
		TextWrapped = true,
		LayoutOrder = 3,
		ZIndex = 4,
		Parent = content,
	}, 1.5)

	foot = UI.new("Frame", {
		Name = "Foot",
		Size = UDim2.new(1, 0, 0, NEXT_HEIGHT),
		BackgroundTransparency = 1,
		LayoutOrder = 4,
		ZIndex = 4,
		Parent = content,
	}) :: Frame
	nextButton = button({
		name = "Next",
		text = "Next",
		color = RC.gold,
		ink = RC.outline,
		size = UDim2.fromOffset(NEXT_HEIGHT * 3, NEXT_HEIGHT),
		parent = foot,
	})
	nextButton.AnchorPoint = Vector2.new(0.5, 0.5)
	nextButton.Position = UDim2.fromScale(0.5, 0.5)
	nextButton.ZIndex = 5
	nextButton.Activated:Connect(function()
		advance("next")
	end)

	-- Skip, small and quiet in the card's top corner
	skipButton = button({
		name = "Skip",
		text = "Skip",
		color = Color3.new(0, 0, 0),
		see = 1,
		ink = RC.muted,
		size = UDim2.fromOffset(SKIP_HEIGHT * 2.6, SKIP_HEIGHT),
		parent = card,
	})
	skipButton.AnchorPoint = Vector2.new(1, 0)
	skipButton.Position = UDim2.new(1, -2, 0, 2)
	skipButton.ZIndex = 5
	skipButton.Activated:Connect(finish)

	-- The hit ring, on a screen of its own laid over the world: no inset,
	-- so its pixels are the camera's (WorldToViewportPoint). Nothing on it
	-- takes a click.
	local cue = UI.new("ScreenGui", {
		Name = "TutorialCue",
		DisplayOrder = 19,
		IgnoreGuiInset = true,
		ScreenInsets = Enum.ScreenInsets.None,
		ResetOnSpawn = false,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		Enabled = false,
		Parent = player:WaitForChild("PlayerGui"),
	}) :: ScreenGui
	cueGui = cue
	local function circle(name: string, z: number): Frame
		local frame = UI.new("Frame", {
			Name = name,
			AnchorPoint = Vector2.new(0.5, 0.5),
			BackgroundColor3 = RC.gold,
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			Active = false,
			Interactable = false,
			ZIndex = z,
			Parent = cue,
		}) :: Frame
		UI.new("UICorner", { CornerRadius = UDim.new(1, 0), Parent = frame })
		return frame
	end
	local function stroke(frame: Frame, color: Color3): UIStroke
		return UI.new("UIStroke", {
			Color = color,
			Thickness = CUE_LINE,
			Transparency = 1,
			ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
			Parent = frame,
		}) :: UIStroke
	end
	local function loop(name: string, z: number): Loop
		local back = circle(`{name}Shadow`, z)
		local front = circle(name, z + 1)
		return {
			front = front,
			line = stroke(front, RC.gold),
			back = back,
			shadow = stroke(back, RC.outline),
		}
	end
	-- a soft gold light on the head that comes up as the rings meet
	cueLight = circle("Light", 1)
	-- the head's own ring, and the one closing on it
	cueHead = loop("Head", 2)
	cueRing = loop("Ring", 4)
	cueWord = Forge.label({
		Name = "Hit",
		Text = "HIT!",
		AnchorPoint = Vector2.new(0.5, 1),
		Size = UDim2.fromOffset(160, 40),
		TextColor3 = RC.goldText,
		TextScaled = false,
		TextTransparency = 1,
		TextXAlignment = Enum.TextXAlignment.Center,
		TextYAlignment = Enum.TextYAlignment.Bottom,
		Active = false,
		Interactable = false,
		ZIndex = 6,
		Parent = cue,
	}, 2)
	cueWordStroke = cueWord:FindFirstChildOfClass("UIStroke")
	sizeText()
end

local function begin()
	if gui ~= nil and not over then
		return -- showing already
	end
	over = false
	index = 0
	sizedFor = -1
	kept.name, kept.inst, kept.at = nil, nil, -math.huge
	build()
	table.insert(
		connections,
		State.Struck:Connect(function()
			advance("strike")
		end)
	)
	table.insert(
		connections,
		State.ServerOutcome:Connect(function(outcome)
			if outcome.nailCompleted then
				advance("nail")
			end
		end)
	)
	table.insert(
		connections,
		State.TabChanged:Connect(function(tab)
			advance("tab", tab)
		end)
	)
	table.insert(connections, RunService.Heartbeat:Connect(follow))
	show(1)
end

function Tutorial.start()
	-- /tutorial (Studio, Systems/Cheats): again from its first step
	player:GetAttributeChangedSignal("TutorialReplay"):Connect(begin)
	-- after the loading screen
	local deadline = os.clock() + LOAD_WAIT
	while
		(player:GetAttribute("LoadDone") ~= true or not State.profile) and os.clock() < deadline
	do
		task.wait(0.25)
	end
	if not Logic.shouldRun(State.profile) then
		return
	end
	task.wait(START_DELAY)
	if not Logic.shouldRun(State.profile) then
		return
	end
	begin()
end

return Tutorial
