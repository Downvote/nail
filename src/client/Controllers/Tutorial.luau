--!strict
-- The first-join tutorial (Shared.Logic.Tutorial has the steps): once the
-- loading screen has gone, a new player gets a card at the top of the
-- screen, on the soft dark featherbox the HUD uses (Forge.shade): a row of
-- dots for how far along it is, the step's words (no title) with their key
-- words in gold, Next where the step only tells, and a small Skip in the
-- corner. On the bench the card sits under the rarity banner; with a menu
-- page open it sits higher, over the page's left part. Gold rings pulse
-- round what the step is about (STRIKE, AUTO, sidebar tabs, Auto Add and
-- then Combine), following them as they move, and hide while they aren't
-- on screen; a step about a page rings that page's tab until it's open. A
-- step that asks for something moves on when the player does it. The build
-- step asks the server for its three materials (TutorialGift). At the end,
-- or on Skip, the server is told (TutorialDone) and the profile keeps it,
-- so it never shows again. In Studio, /tutorial (Systems/Cheats) shows it
-- again from the start.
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
-- The card and its featherbox, larger than they were (request: "make the
-- featherboxing and font of the tutorial bigger"): its width (of the
-- screen's, at least and at most so many pixels), and the featherbox
-- reaching further past it.
local CARD_WIDTH = 0.4
local CARD_MIN, CARD_MAX = 340, 780
local CARD_TOP = 0.17 -- of the screen's height: under the rarity banner
-- with a menu page open: at the top, its middle over the Hammer page's
-- three slots (Head, Handle, Socket) and as wide as them, so the longest
-- line and its Done stay above the slots' names (call)
local PAGE_TOP, PAGE_X, PAGE_WIDTH = 0.01, 0.4, 0.46
local SHADE = { pad = 0.4, feather = 0.62, strength = 0.76 }
-- in reference pixels (Forge.k): the lettering, the Next pill's height,
-- the dots (a dot, the current one's length, the gap) and Skip's height
local BODY_SIZE, BODY_MIN, NEXT_HEIGHT = 30, 15, 46
local DOT, DOT_ON, DOT_GAP = 10, 30, 9
local SKIP_HEIGHT = 30
local SKIP_MIN = 22 -- pixels: Skip stays readable on small screens
local GOLD_HEX = RC.goldText:ToHex() -- the line's key words
local DOT_TWEEN = TweenInfo.new(0.22, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
-- the hit ring: its radius round the nail's head, in studs, and at least
-- this many reference pixels; how thick its gold lines are (plain lines,
-- no border: request "Dont add borders to the rings")
local CUE_RADIUS = 0.7
local CUE_MIN = 16
local CUE_LINE = 3
local RING_GAP = 7 -- reference pixels between the ring and its target
local GLOW_GAP = 5 -- and between the ring and its soft glow
local RING_PULSE = 1.4 -- pulses a second
local RING_GOLD = RC.gold

local gui: ScreenGui? = nil
local card: Frame
local body: TextLabel
local dots: { Frame } = {}
local skipButton: TextButton
local nextButton: TextButton
local foot: Frame
-- the pulsing rings, one for each thing a step points at (two at most):
-- a gold outline and its soft glow
type Halo = {
	ring: Frame,
	ringStroke: UIStroke,
	ringCorner: UICorner,
	glow: Frame,
	glowStroke: UIStroke,
	glowCorner: UICorner,
}
local HALOS = 2
local halos: { Halo } = {}
-- the hit ring's screen: the head ring, its light, the closing ring and
-- the word
local cueGui: ScreenGui? = nil
-- a ring: its frame and its gold line
type Loop = { frame: Frame, line: UIStroke }
local cueHead: Loop
local cueLight: Frame
local cueRing: Loop
local cueWord: TextLabel
local cueWordStroke: UIStroke?
local index = 0
local over = false
local shownAt = 0 -- os.clock() when this step came up
-- an event that came before the step had been up Logic.READ_TIME: it
-- counts once that time is up
local held: { event: Logic.Event, tab: string? }? = nil
local sizedFor = -1 -- the Forge.k the lettering was last sized for
-- the hammer's parts as the build step began: Combine has worked once
-- they're different
local hammerWas = ""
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
	elseif name == "autoAdd" or name == "combine" then
		local menus = playerGui:FindFirstChild("Menus")
		found = menus
			and menus:FindFirstChild(if name == "combine" then "Combine" else "Auto Add", true)
	elseif string.sub(name, 1, 4) == "tab:" then
		-- the sidebar is on the Menus screen (Client.Controllers.Menu's
		-- menuGui), each tab's <id>Hit button over its row; it was looked
		-- for on the Menu screen, which holds only the notice, so no tab
		-- was ever ringed (request: "this step should highlight the hammer
		-- icon")
		local menus = playerGui:FindFirstChild("Menus")
		local sidebar = menus and menus:FindFirstChild("Sidebar")
		found = sidebar and sidebar:FindFirstChild(`{string.sub(name, 5)}Hit`)
	end
	return if found and found:IsA("GuiObject") then found else nil
end

-- A target, found once and kept while it's still on the screen's tree;
-- looked for again at most every LOOK_AGAIN seconds while it isn't there
-- (the deep search over the menus is too costly for every frame).
local LOOK_AGAIN = 0.5
local kept: { [string]: { inst: GuiObject?, at: number } } = {}
local function targetOf(name: string): GuiObject?
	local entry = kept[name]
	if entry and entry.inst and entry.inst:IsDescendantOf(player) then
		return entry.inst
	end
	local now = os.clock()
	if entry and now - entry.at < LOOK_AGAIN then
		return nil
	end
	local inst = findTarget(name)
	kept[name] = { inst = inst, at = now }
	return inst
end

-- What a ring named `name` goes round: "build" is Auto Add until Combine
-- can be pressed (it has a new hammer to make), then Combine.
local function resolve(name: string): GuiObject?
	if name == "build" then
		local combine = targetOf("combine")
		if combine and combine.Active then
			return combine
		end
		return targetOf("autoAdd")
	end
	return targetOf(name)
end

-- What the step's rings go round now: a step about a page that isn't open
-- rings that page's tab instead.
local function ringNames(step: Logic.Step): { string }?
	if step.tab and step.waitFor ~= "tab" and State.tab ~= step.tab then
		return { `tab:{step.tab}` }
	end
	return step.targets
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
		for _, halo in halos do
			halo.ring.Visible = false
			halo.glow.Visible = false
		end
		Motion.fadeOut(card, function()
			screen:Destroy()
		end)
	end
end

-- The card's width: wider over a menu page.
local function cardWidth(): number
	return if State.tab == "work" then CARD_WIDTH else PAGE_WIDTH
end

-- The card under the rarity banner on the bench, higher, wider and to the
-- left over a menu page.
local function place()
	card.AnchorPoint = Vector2.new(0.5, 0)
	card.Position = if State.tab == "work"
		then UDim2.fromScale(0.5, CARD_TOP)
		else UDim2.fromScale(PAGE_X, PAGE_TOP)
	card.Size = UDim2.new(cardWidth(), 0, 0, card.Size.Y.Offset)
end

-- The hammer's parts, to tell when Combine has changed them.
local function hammerKey(): string
	local profile = State.profile
	if not profile then
		return ""
	end
	local hammer = profile.hammer :: any
	return `{hammer.head or ""}/{hammer.handle or ""}/{hammer.socket or ""}`
end

-- The Next button, where the step has one (once its page is open).
local function showFoot()
	local step = Logic.STEPS[index]
	foot.Visible = step ~= nil and Logic.hasNext(step, State.tab)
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
	shownAt = os.clock()
	held = nil
	if Logic.finished(i) then
		finish()
		return
	end
	local step = Logic.STEPS[i]
	body.Text = Logic.rich(step.text, GOLD_HEX)
	paintDots(true)
	-- a step that waits for the player has no button: the foot goes
	showFoot()
	nextButton.Text = if i == #Logic.STEPS then "Done" else "Next"
	place()
	Motion.bounce(card, 0.94)
	if step.waitFor == "combine" then
		hammerWas = hammerKey()
	end
	if step.gift then
		Net.event("TutorialGift"):FireServer()
	end
	-- a step asking for the tab that's already open is done already
	if step.waitFor == "tab" and State.tab == step.tab then
		task.defer(advance, "tab", State.tab)
	end
end

advance = function(event: Logic.Event, tab: string?)
	if over or index < 1 then
		return
	end
	local when = Logic.timing(event, os.clock() - shownAt)
	if when == "drop" then
		return
	elseif when == "later" then
		if Logic.advance(index, event, tab) ~= index and held == nil then
			held = { event = event, tab = tab }
			local at = index
			task.delay(shownAt + Logic.READ_TIME - os.clock() + 0.05, function()
				local wait = held
				if wait and index == at and not over then
					held = nil
					advance(wait.event, wait.tab)
				end
			end)
		end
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
	body.TextSize = math.max(BODY_MIN, math.floor(BODY_SIZE * k))
	local tall = math.max(28, math.floor(NEXT_HEIGHT * k))
	foot.Size = UDim2.new(1, 0, 0, tall + math.floor(4 * k))
	nextButton.Size = UDim2.fromOffset(math.floor(tall * 3.2), tall)
	local skipTall = math.max(SKIP_MIN, math.floor(SKIP_HEIGHT * k))
	skipButton.Size = UDim2.fromOffset(math.floor(skipTall * 2.6), skipTall)
	local row = dots[1] and dots[1].Parent
	if row and row:IsA("Frame") then
		row.Size = UDim2.new(1, 0, 0, math.max(7, math.floor(DOT * k)) + math.floor(2 * k))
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
-- and `alpha` opaque.
local function setLoop(loop: Loop, at: UDim2, size: number, thick: number, alpha: number)
	loop.frame.Visible = alpha > 0
	loop.frame.Position = at
	loop.frame.Size = UDim2.fromOffset(size, size)
	loop.line.Thickness = thick
	loop.line.Transparency = 1 - alpha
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
	local names = step and ringNames(step)
	local k = Forge.k
	local wave = 0.5 + 0.5 * math.sin(clock * RING_PULSE * 2 * math.pi)
	-- targets sit on screens with other insets (the sidebar's Menus screen
	-- runs to the device's edge), so place rings from this screen's corner
	local origin = if gui then gui.AbsolutePosition else Vector2.zero
	for i, halo in halos do
		local name = names and names[i]
		local target = name and resolve(name)
		if not target or not shown(target) then
			halo.ring.Visible = false
			halo.glow.Visible = false
			continue
		end
		local size = target.AbsoluteSize
		local at = target.AbsolutePosition - origin
		wrap(halo.ring, halo.ringCorner, at, size, RING_GAP * k)
		wrap(halo.glow, halo.glowCorner, at, size, (RING_GAP + GLOW_GAP) * k)
		halo.ringStroke.Thickness = (3 + 2 * wave) * k
		halo.ringStroke.Transparency = 0.05 + 0.35 * (1 - wave)
		halo.glowStroke.Thickness = (6 + 6 * wave) * k
		halo.glowStroke.Transparency = 0.82 - 0.12 * wave
		halo.ring.Visible = true
		halo.glow.Visible = true
	end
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
	-- it is about the bench: out on the plots it waits
	screen.Enabled = State.place == "bench"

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
	table.clear(halos)
	for i = 1, HALOS do
		local glow, glowStroke, glowCorner = outline(`Glow{i}`, 1)
		local ring, ringStroke, ringCorner = outline(`Ring{i}`, 2)
		table.insert(halos, {
			ring = ring,
			ringStroke = ringStroke,
			ringCorner = ringCorner,
			glow = glow,
			glowStroke = glowStroke,
			glowCorner = glowCorner,
		})
	end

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
		Padding = UDim.new(0, 10),
		Parent = content,
	})
	UI.new("UIPadding", {
		PaddingTop = UDim.new(0, 10),
		PaddingBottom = UDim.new(0, 10),
		Parent = content,
	})
	-- the card as tall as its words, unscaled (Motion.bounce scales the card)
	local function fitCard()
		local bounce = card:FindFirstChildOfClass("UIScale")
		local k = if bounce and bounce.Scale > 0 then bounce.Scale else 1
		local tall = math.ceil(content.AbsoluteSize.Y / k)
		if card.Size.Y.Offset ~= tall then
			card.Size = UDim2.new(cardWidth(), 0, 0, tall)
		end
	end
	content:GetPropertyChangedSignal("AbsoluteSize"):Connect(fitCard)
	fitCard()

	-- the dots: one a step, in a row over the words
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

	-- the step's words, no title (request: "remove the titles of tutorial
	-- steps"), their key words in gold (Logic.rich)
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
		local frame = circle(name, z)
		return { frame = frame, line = stroke(frame, RC.gold) }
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
	table.clear(kept)
	hammerWas = ""
	build()
	table.insert(
		connections,
		State.Struck:Connect(function(outcome)
			if Logic.strikeCounts(outcome) then
				advance("strike")
			end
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
			place()
			showFoot()
			advance("tab", tab)
		end)
	)
	table.insert(
		connections,
		State.AutoChanged:Connect(function(on)
			if on then
				advance("auto")
			end
		end)
	)
	-- the hammer's parts changed while the build step waits: Combine worked
	table.insert(
		connections,
		State.ProfileChanged:Connect(function()
			local step = Logic.STEPS[index]
			if step and step.waitFor == "combine" and hammerKey() ~= hammerWas then
				advance("combine")
			end
		end)
	)
	table.insert(connections, RunService.Heartbeat:Connect(follow))
	table.insert(
		connections,
		State.PlaceChanged:Connect(function(at: State.Place)
			local screen = gui
			if screen then
				screen.Enabled = at == "bench"
			end
		end)
	)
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
