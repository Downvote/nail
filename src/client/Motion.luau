--!strict
-- Motion for the menus: a page deals its blocks in as it opens (a row at a
-- time from the top, each fading in as it rises a little), and fades out
-- as it closes; buttons, cards and rows answer the mouse (a soft light, a
-- lift, a press); small idle and reward touches (a wiggle, a bounce, a
-- turn of a 3D icon).
--
-- Every effect ends on the frames' own looks: a page settles on exactly
-- what it was built as, and a value the page's own code changes part way
-- (a refresh, a slider) is left as that code set it.
--
-- The page-wide effects run on one Heartbeat while any is under way; the
-- hover touches are tweens. No Forge or UI here (both use this): sizes
-- come from the frames themselves.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local Cascade = require(ReplicatedStorage.Shared.Logic.Cascade)
local Sounds = require(script.Parent.Sounds)

local Motion = {}

-- the clock the effects run on (the offline previews stop it part way)
Motion.clock = os.clock

-- how long a block takes to show, and a page to fade out (seconds)
Motion.SHOW_TIME = 0.42
Motion.HIDE_TIME = 0.14
-- how far a block rises as it shows: a share of the page's height, kept
-- between these screen px
local RISE = 0.024
local RISE_MIN, RISE_MAX = 6, 26
-- a frame with this attribute (and all in it) is left alone; a frame with
-- GROUP is a container whose children show one by one
local SKIP = "MotionSkip"
local GROUP = "Cascade"
-- a block with STILL fades in where it is (a slider's pieces: its
-- highlight goes to where its buttons are)
local STILL = "MotionStill"

-- the light over a button or card: see-through this much under the mouse,
-- and while pressed
local HOVER_SEE = 0.88
local PRESS_SEE = 0.74
-- a row's band under the mouse
local BAND_SEE = 0.9
local BAND_COLOR = Color3.fromHex("#FFF1D6")
-- a raised card rises this share of its height under the mouse (px bounds)
local LIFT = 0.03
local LIFT_MIN, LIFT_MAX = 2, 6
-- and its shadow darkens by this much
local SHADOW_DEEPEN = 0.15
-- the hover tick: no more often than this (seconds), soft and high
local TICK_GAP = 0.07
local TICK_PITCH = 2.1
local TICK_VOLUME = 0.16

local FAST = TweenInfo.new(0.14, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
local FLASH = TweenInfo.new(0.06, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
local SOFT = TweenInfo.new(0.3, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
local POP = TweenInfo.new(0.32, Enum.EasingStyle.Back, Enum.EasingDirection.Out)

-- the properties a fade carries, by class
local FADES: { [string]: { string } } = {
	Frame = { "BackgroundTransparency" },
	TextLabel = { "BackgroundTransparency", "TextTransparency", "TextStrokeTransparency" },
	TextButton = { "BackgroundTransparency", "TextTransparency", "TextStrokeTransparency" },
	TextBox = { "BackgroundTransparency", "TextTransparency", "TextStrokeTransparency" },
	ImageLabel = { "BackgroundTransparency", "ImageTransparency" },
	ImageButton = { "BackgroundTransparency", "ImageTransparency" },
	ViewportFrame = { "BackgroundTransparency", "ImageTransparency" },
	ScrollingFrame = { "BackgroundTransparency", "ScrollBarImageTransparency" },
	UIStroke = { "Transparency" },
}

-- Hover only where there is a mouse: a tap would leave things lit.
local touchOnly = UserInputService.TouchEnabled and not UserInputService.MouseEnabled

---------------------------------------------------------------------------
-- The driver: jobs of tracks, eased from one value to another
---------------------------------------------------------------------------
type Track = {
	inst: Instance,
	prop: string,
	from: any,
	to: any,
	last: any, -- what this last wrote: anything else there is the page's own
	free: boolean, -- the page's own code took it over
}
type Job = {
	tracks: { Track },
	delay: number,
	duration: number,
	start: number,
	shape: ((t: number) -> number)?, -- straight progress to eased; a quick start that settles without
	apply: ((e: number) -> ())?, -- a custom step (a 3D model's turn)
	finish: (() -> ())?,
	hiding: boolean?,
}

local jobs: { [Instance]: { Job } } = {}
local driver: RBXScriptConnection? = nil

local function blend(a: any, b: any, e: number): any
	if type(a) == "number" then
		return a + (b - a) * e
	end
	local A, B = a :: UDim2, b :: UDim2
	return UDim2.new(
		A.X.Scale + (B.X.Scale - A.X.Scale) * e,
		A.X.Offset + (B.X.Offset - A.X.Offset) * e,
		A.Y.Scale + (B.Y.Scale - A.Y.Scale) * e,
		A.Y.Offset + (B.Y.Offset - A.Y.Offset) * e
	)
end

-- Equal enough: Roblox keeps transparencies as 32-bit floats and offsets
-- as whole pixels, so what is read back is not quite what was written.
local function same(a: any, b: any): boolean
	if type(a) == "number" and type(b) == "number" then
		return math.abs(a - b) < 1e-3
	end
	if typeof(a) == "UDim2" and typeof(b) == "UDim2" then
		local A, B = a :: UDim2, b :: UDim2
		return math.abs(A.X.Scale - B.X.Scale) < 1e-4
			and math.abs(A.Y.Scale - B.Y.Scale) < 1e-4
			and math.abs(A.X.Offset - B.X.Offset) <= 1
			and math.abs(A.Y.Offset - B.Y.Offset) <= 1
	end
	return a == b
end

local function track(inst: Instance, prop: string, from: any, to: any): Track
	return { inst = inst, prop = prop, from = from, to = to, last = from, free = false }
end

-- Moves a track to `e` of the way, unless the page's own code has set it
-- since (then it is the page's from now on).
local function write(t: Track, e: number)
	if t.free then
		return
	end
	local inst = t.inst :: any
	if not same(inst[t.prop], t.last) then
		t.free = true
		return
	end
	local value = blend(t.from, t.to, e)
	inst[t.prop] = value
	t.last = value
end

local function progress(job: Job, elapsed: number): number
	local shape = job.shape
	if shape then
		local t = if job.duration > 0
			then math.clamp((elapsed - job.delay) / job.duration, 0, 1)
			else 1
		return if t >= 1 then 1 else shape(t)
	end
	return Cascade.progress(elapsed, job.delay, job.duration)
end

local function stepJob(job: Job, e: number)
	for _, t in job.tracks do
		write(t, e)
	end
	if job.apply then
		job.apply(e)
	end
end

local function step()
	local now = Motion.clock()
	local finished: { () -> () } = {}
	for root, list in jobs do
		local i = 1
		while i <= #list do
			local job = list[i]
			local elapsed = now - job.start
			if elapsed >= job.delay then
				local e = progress(job, elapsed)
				local done = elapsed >= job.delay + job.duration
				stepJob(job, if done then 1 else e)
				if done then
					table.remove(list, i)
					if job.finish then
						table.insert(finished, job.finish)
					end
					continue
				end
			end
			i += 1
		end
		if #list == 0 then
			jobs[root] = nil
		end
	end
	for _, finish in finished do
		finish()
	end
	if next(jobs) == nil and driver then
		driver:Disconnect()
		driver = nil
	end
end

local function run(root: Instance, list: { Job })
	local existing = jobs[root]
	if existing then
		for _, job in list do
			table.insert(existing, job)
		end
	else
		jobs[root] = list
	end
	if not driver then
		driver = RunService.Heartbeat:Connect(step)
	end
end

-- Ends everything under way on `root` at once, on its final looks.
function Motion.settle(root: Instance)
	local list = jobs[root]
	if not list then
		return
	end
	jobs[root] = nil
	for _, job in list do
		stepJob(job, 1)
		if job.finish then
			job.finish()
		end
	end
end

-- Ends everything under way on `root`, in it, or round it: a page's
-- cascade and a panel's in it must not both move the same frames.
local function settleAround(root: Instance)
	local around: { Instance } = {}
	for other in jobs do
		if other == root or other:IsDescendantOf(root) or root:IsDescendantOf(other) then
			table.insert(around, other)
		end
	end
	for _, other in around do
		Motion.settle(other)
	end
end

-- Ends everything under way anywhere (the offline previews, a teleport).
function Motion.settleAll()
	local roots = {}
	for root in jobs do
		table.insert(roots, root)
	end
	for _, root in roots do
		Motion.settle(root)
	end
end

-- Whether `root` is fading out.
function Motion.hiding(root: Instance): boolean
	local list = jobs[root]
	return list ~= nil and list[1] ~= nil and list[1].hiding == true
end

---------------------------------------------------------------------------
-- Pages: showing and hiding
---------------------------------------------------------------------------
-- Adds a track for every fading property under `inst` that shows (not
-- fully see-through), skipping frames marked SKIP and, unless `hidden`,
-- hidden ones. With `toward` nil each starts see-through and comes back to
-- its value; with a number each goes from its value to that. A block
-- dealt in takes its hidden parts too: one shown while it comes in (a
-- price's coin once its text is set) comes in with it, not at full.
local function fades(inst: Instance, into: { Track }, toward: number?, hidden: boolean?)
	if inst:GetAttribute(SKIP) then
		return
	end
	if not hidden and inst:IsA("GuiObject") and not inst.Visible then
		return
	end
	local props = FADES[inst.ClassName]
	if props then
		local any = inst :: any
		for _, prop in props do
			local value = any[prop] :: number
			if value < 1 then
				if toward then
					table.insert(into, track(inst, prop, value, toward))
				else
					any[prop] = 1
					table.insert(into, track(inst, prop, 1, value))
				end
			end
		end
	end
	for _, child in inst:GetChildren() do
		fades(child, into, toward, hidden)
	end
end

-- A part added to `block` while it comes in (a card's stat icon made
-- again as the list fills) joins its fade rather than showing at full:
-- it starts see-through and the block's job brings it in with the rest.
local function joins(inst: Instance, block: Instance, into: { Track })
	local at: Instance? = inst
	while at and at ~= block do
		if at:GetAttribute(SKIP) then
			return
		end
		at = at.Parent
	end
	local props = FADES[inst.ClassName]
	if not props then
		return
	end
	local any = inst :: any
	for _, prop in props do
		local value = any[prop] :: number
		if value < 1 then
			any[prop] = 1
			table.insert(into, track(inst, prop, 1, value))
		end
	end
end

local function overlaps(a: GuiObject, b: GuiObject): boolean
	local ap, as = a.AbsolutePosition, a.AbsoluteSize
	local bp, bs = b.AbsolutePosition, b.AbsoluteSize
	return ap.X < bp.X + bs.X and bp.X < ap.X + as.X and ap.Y < bp.Y + bs.Y and bp.Y < ap.Y + as.Y
end

local function isGroup(frame: GuiObject): boolean
	return frame.Name == "Sheet" or frame:GetAttribute(GROUP) == true or frame:IsA("ScrollingFrame")
end

-- The blocks that show one by one: `container`'s shown children, and the
-- children of any group among them (a page's sheet, a view, a list); in a
-- list only those in view.
local function gather(container: GuiObject, into: { GuiObject })
	local scroller = container:IsA("ScrollingFrame")
	for _, child in container:GetChildren() do
		if child:IsA("GuiObject") and child.Visible and not child:GetAttribute(SKIP) then
			if isGroup(child) then
				gather(child, into)
			elseif child.AbsoluteSize.X > 0 and child.AbsoluteSize.Y > 0 then
				if not scroller or overlaps(child, container) then
					table.insert(into, child)
				end
			end
		end
	end
end

-- Marks `frame` as a container whose children show one by one.
function Motion.group(frame: GuiObject)
	frame:SetAttribute(GROUP, true)
end

-- Marks `frame` to fade in where it is, without rising.
function Motion.still(frame: GuiObject)
	frame:SetAttribute(STILL, true)
end

-- Marks `frame` (and all in it) as left alone by page fades.
function Motion.skip(frame: Instance)
	frame:SetAttribute(SKIP, true)
end

export type ShowOptions = {
	rise: number?, -- a share of the root's height each block rises
	maxDelay: number?, -- the last block starts by then (seconds)
	duration: number?, -- each block's show (seconds)
}

-- Deals `root`'s blocks in: each, in reading order, fades in from
-- nothing as it rises into its place; a title rule draws out from its
-- left. Call it once `root` shows and is filled.
function Motion.cascade(root: GuiObject, options: ShowOptions?)
	local o: ShowOptions = options or {}
	settleAround(root)
	local blocks: { GuiObject } = {}
	gather(root, blocks)
	if #blocks == 0 then
		return
	end
	local boxes: { Cascade.Box } = table.create(#blocks)
	for i, block in blocks do
		local p, s = block.AbsolutePosition, block.AbsoluteSize
		boxes[i] = { x0 = p.X, y0 = p.Y, x1 = p.X + s.X, y1 = p.Y + s.Y }
	end
	local delays = Cascade.delays(boxes, { maxDelay = o.maxDelay })
	local rise = math.clamp(root.AbsoluteSize.Y * (o.rise or RISE), RISE_MIN, RISE_MAX)
	local now = Motion.clock()
	local list: { Job } = {}
	for i, block in blocks do
		local tracks: { Track } = {}
		fades(block, tracks, nil, true)
		if not block:GetAttribute(STILL) then
			local place = block.Position
			local below = place + UDim2.fromOffset(0, rise)
			block.Position = below
			table.insert(tracks, track(block, "Position", below, place))
		end
		if block.Name == "Rule" then
			local size = block.Size
			local short = UDim2.new(0, 0, size.Y.Scale, size.Y.Offset)
			block.Size = short
			table.insert(tracks, track(block, "Size", short, size))
		end
		local added = block.DescendantAdded:Connect(function(inst)
			joins(inst, block, tracks)
		end)
		table.insert(list, {
			tracks = tracks,
			delay = delays[i],
			duration = o.duration or Motion.SHOW_TIME,
			start = now,
			finish = function()
				added:Disconnect()
			end,
		})
	end
	run(root, list)
end

-- Fades `root` and all in it out, then hides it and puts every value back
-- as it was (for the next time it shows), then calls `done`.
function Motion.fadeOut(root: GuiObject, done: (() -> ())?)
	settleAround(root)
	local tracks: { Track } = {}
	fades(root, tracks, 1)
	run(root, {
		{
			tracks = tracks,
			delay = 0,
			duration = Motion.HIDE_TIME,
			start = Motion.clock(),
			shape = function(t: number): number
				return t * t
			end,
			hiding = true,
			finish = function()
				root.Visible = false
				for _, t in tracks do
					if not t.free then
						(t.inst :: any)[t.prop] = t.from
					end
				end
				if done then
					done()
				end
			end,
		},
	})
end

---------------------------------------------------------------------------
-- Hover and press
---------------------------------------------------------------------------
-- what puts each hover touch back to rest, for frames that hide under the
-- mouse (a hidden frame gets no MouseLeave)
local resets: { [Instance]: () -> () } = {}

local function remember(inst: Instance, reset: () -> ())
	resets[inst] = reset
	inst.Destroying:Connect(function()
		resets[inst] = nil
	end)
end

-- Puts every hover touch in `root` back to rest.
function Motion.unhover(root: Instance)
	for inst, reset in resets do
		if inst == root or inst:IsDescendantOf(root) then
			reset()
		end
	end
end

local lastTick = 0
local function tick()
	local now = Motion.clock()
	if now - lastTick >= TICK_GAP then
		lastTick = now
		Sounds.play("click", TICK_PITCH, TICK_VOLUME)
	end
end

-- Puts `layer` under everything else in `parent` (it still draws over
-- the parent's own fill: children always do).
local function under(layer: GuiObject, parent: Instance)
	local lowest = math.huge
	for _, child in parent:GetChildren() do
		-- a button's face (Client.Skin) stays under the light
		if child ~= layer and child:IsA("GuiObject") and not child:GetAttribute("Underlay") then
			lowest = math.min(lowest, child.ZIndex)
		end
	end
	layer.ZIndex = if lowest == math.huge then 1 else lowest - 1
end

-- A white layer over `parent`'s fill, shaped like it: made the first time
-- it is needed.
local function light(parent: GuiObject, name: string, color: Color3?): Frame
	local existing = parent:FindFirstChild(name)
	if existing and existing:IsA("Frame") then
		return existing
	end
	local frame = Instance.new("Frame")
	frame.Name = name
	frame.Size = UDim2.fromScale(1, 1)
	frame.BackgroundColor3 = color or Color3.new(1, 1, 1)
	frame.BackgroundTransparency = 1
	frame.BorderSizePixel = 0
	frame:SetAttribute(SKIP, true)
	local found = parent:FindFirstChildOfClass("UICorner")
	if found then
		local shape: UICorner = found
		local corner = Instance.new("UICorner")
		corner.CornerRadius = shape.CornerRadius
		shape:GetPropertyChangedSignal("CornerRadius"):Connect(function()
			corner.CornerRadius = shape.CornerRadius
		end)
		corner.Parent = frame
	end
	frame.Parent = parent
	return frame
end

local function scaleOf(gui: GuiObject): UIScale
	local scale = gui:FindFirstChildOfClass("UIScale")
	if scale then
		return scale
	end
	local made = Instance.new("UIScale")
	made.Parent = gui
	return made
end

-- A button lights softly under the mouse and brighter while pressed
-- (not while switched off: its Active is false), with a soft tick as the
-- mouse comes over it. Its own scale squash stays its own.
function Motion.button(button: GuiButton)
	if button:GetAttribute("MotionButton") then
		return
	end
	button:SetAttribute("MotionButton", true)
	local lit: Frame? = nil
	local over, down = false, false
	local function refresh(info: TweenInfo)
		local see = if not button.Active
			then 1
			elseif down then PRESS_SEE
			elseif over then HOVER_SEE
			else 1
		if see >= 1 and not lit then
			return
		end
		local layer = lit or light(button, "Lit")
		lit = layer
		under(layer, button)
		TweenService:Create(layer, info, { BackgroundTransparency = see }):Play()
	end
	button.MouseEnter:Connect(function()
		if touchOnly then
			return
		end
		over = true
		if button.Active then
			tick()
		end
		refresh(FAST)
	end)
	button.MouseLeave:Connect(function()
		over, down = false, false
		refresh(FAST)
	end)
	button.MouseButton1Down:Connect(function()
		down = true
		refresh(FLASH)
	end)
	button.MouseButton1Up:Connect(function()
		down = false
		refresh(SOFT)
	end)
	button:GetPropertyChangedSignal("Active"):Connect(function()
		refresh(FAST)
	end)
	remember(button, function()
		over, down = false, false
		if lit then
			lit.BackgroundTransparency = 1
		end
	end)
end

export type HoverOptions = {
	onEnter: (() -> ())?,
	onLeave: (() -> ())?,
	icon: GuiObject?, -- grows a little under the mouse
	tick: boolean?, -- false: no tick (default true)
}

local ICON_GROW = 1.07

local function hoverIcon(icon: GuiObject?, over: boolean)
	if icon then
		TweenService:Create(
			scaleOf(icon),
			if over then POP else FAST,
			{ Scale = if over then ICON_GROW else 1 }
		):Play()
	end
end

-- A raised card (a holder with a "Shadow" and a "Body", as Kit.raise
-- makes) lifts under the mouse, its shadow deepening and its face
-- lighting, and sinks back while pressed. `trigger` is what takes the
-- mouse (the card's hit button), the holder without it.
function Motion.card(holder: GuiObject, trigger: GuiObject?, options: HoverOptions?)
	local found = holder:FindFirstChild("Body")
	if not (found and found:IsA("GuiObject")) then
		return
	end
	local body: GuiObject = found
	local o: HoverOptions = options or {}
	local shadow = holder:FindFirstChild("Shadow")
	-- the shadow's own darkness, taken once: a hover mid-fade must not
	-- mistake a fading value for it
	local shadowSee = if shadow and shadow:IsA("GuiObject")
		then shadow.BackgroundTransparency
		else nil
	local hit = trigger or holder
	-- Kit.hit's own hover wash stands aside for this one
	hit:SetAttribute("MotionHover", true)
	local lit: Frame? = nil
	local over, down = false, false
	local function lift(): number
		return math.clamp(holder.AbsoluteSize.Y * LIFT, LIFT_MIN, LIFT_MAX)
	end
	local function refresh(info: TweenInfo)
		local up = if over and not down then lift() else 0
		TweenService:Create(body, info, { Position = UDim2.fromOffset(0, -up) }):Play()
		if shadow and shadow:IsA("GuiObject") and shadowSee then
			TweenService:Create(shadow, info, {
				BackgroundTransparency = if over
					then math.max(shadowSee - SHADOW_DEEPEN, 0)
					else shadowSee,
			}):Play()
		end
		local see = if down then PRESS_SEE elseif over then HOVER_SEE else 1
		if see < 1 or lit then
			local layer = lit or light(body, "Lit")
			lit = layer
			under(layer, body)
			TweenService:Create(layer, info, { BackgroundTransparency = see }):Play()
		end
	end
	hit.MouseEnter:Connect(function()
		if touchOnly then
			return
		end
		over = true
		if o.tick ~= false then
			tick()
		end
		refresh(FAST)
		hoverIcon(o.icon, true)
		if o.onEnter then
			o.onEnter()
		end
	end)
	hit.MouseLeave:Connect(function()
		if not over then
			return
		end
		over, down = false, false
		refresh(SOFT)
		hoverIcon(o.icon, false)
		if o.onLeave then
			o.onLeave()
		end
	end)
	if hit:IsA("GuiButton") then
		hit.MouseButton1Down:Connect(function()
			down = true
			refresh(FLASH)
		end)
		hit.MouseButton1Up:Connect(function()
			down = false
			refresh(SOFT)
		end)
	end
	remember(holder, function()
		over, down = false, false
		body.Position = UDim2.fromOffset(0, 0)
		if shadow and shadow:IsA("GuiObject") and shadowSee then
			shadow.BackgroundTransparency = shadowSee
		end
		if lit then
			lit.BackgroundTransparency = 1
		end
		if o.icon then
			scaleOf(o.icon).Scale = 1
		end
	end)
end

-- A row drawn without a box (an offer, a prize, a potion) gets a soft
-- warm band behind it under the mouse, fading out at its ends; its icon
-- grows a little. `trigger` is what takes the mouse, the row without it.
function Motion.row(frame: GuiObject, trigger: GuiObject?, options: HoverOptions?)
	local o: HoverOptions = options or {}
	local hit = trigger or frame
	hit:SetAttribute("MotionHover", true)
	local band: Frame? = nil
	local over = false
	local function shade(info: TweenInfo)
		if not over and not band then
			return
		end
		local layer = band
		if not layer then
			local made = light(frame, "Hover", BAND_COLOR)
			made.AnchorPoint = Vector2.new(0.5, 0.5)
			made.Position = UDim2.fromScale(0.5, 0.5)
			made.Size = UDim2.fromScale(1.03, 1.08)
			if not made:FindFirstChildOfClass("UICorner") then
				local corner = Instance.new("UICorner")
				corner.CornerRadius = UDim.new(0.22, 0)
				corner.Parent = made
			end
			local ends = Instance.new("UIGradient")
			ends.Transparency = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 1),
				NumberSequenceKeypoint.new(0.14, 0),
				NumberSequenceKeypoint.new(0.86, 0),
				NumberSequenceKeypoint.new(1, 1),
			})
			ends.Parent = made
			band = made
			layer = made
		end
		local shown = layer :: Frame
		under(shown, frame)
		TweenService:Create(shown, info, { BackgroundTransparency = if over then BAND_SEE else 1 })
			:Play()
	end
	hit.MouseEnter:Connect(function()
		if touchOnly or over then
			return
		end
		over = true
		if o.tick ~= false then
			tick()
		end
		shade(FAST)
		hoverIcon(o.icon, true)
		if o.onEnter then
			o.onEnter()
		end
	end)
	hit.MouseLeave:Connect(function()
		if not over then
			return
		end
		over = false
		shade(SOFT)
		hoverIcon(o.icon, false)
		if o.onLeave then
			o.onLeave()
		end
	end)
	remember(frame, function()
		over = false
		if band then
			band.BackgroundTransparency = 1
		end
		if o.icon then
			scaleOf(o.icon).Scale = 1
		end
	end)
end

---------------------------------------------------------------------------
-- Touches
---------------------------------------------------------------------------
-- A bounce: `gui` springs from `from` times its size back to its own.
function Motion.bounce(gui: GuiObject, from: number?)
	local scale = scaleOf(gui)
	scale.Scale = from or 1.16
	TweenService:Create(scale, POP, { Scale = 1 }):Play()
end

-- A wiggle: `gui` rocks either way a few times, smaller each time, and
-- comes to rest as it was.
function Motion.wiggle(gui: GuiObject, degrees: number?)
	Motion.settle(gui)
	local rest = gui.Rotation
	local swing = degrees or 9
	-- the rocking starts from rest, not from the first swing's end
	local rock = track(gui, "Rotation", rest + swing, rest)
	rock.last = rest
	run(gui, {
		{
			tracks = { rock },
			delay = 0,
			duration = 0.5,
			start = Motion.clock(),
			-- 1 - (how far out): rocking three half-swings, dying away
			shape = function(t: number): number
				return 1 - math.sin(t * math.pi * 3) * (1 - t) ^ 1.4
			end,
		},
	})
end

-- `apply(t)` every frame for `duration` seconds on Motion's clock, `t`
-- going from 0 to 1 (straight; the caller shapes it), ending on 1. A new
-- one on `key` ends the last at once.
function Motion.over(key: Instance, duration: number, apply: (t: number) -> ())
	Motion.settle(key)
	run(key, {
		{
			tracks = {},
			delay = 0,
			duration = duration,
			start = Motion.clock(),
			shape = function(t: number): number
				return t
			end,
			apply = apply,
		},
	})
end

-- One full turn of a 3D icon about its upright, easing in and out: `turn`
-- sets the model's angle (radians) from its own rest.
function Motion.spin(key: Instance, turn: (angle: number) -> (), duration: number?)
	Motion.settle(key)
	run(key, {
		{
			tracks = {},
			delay = 0,
			duration = duration or 1.1,
			start = Motion.clock(),
			shape = function(t: number): number
				return if t < 0.5 then 8 * t ^ 4 else 1 - (-2 * t + 2) ^ 4 / 2
			end,
			apply = function(e: number)
				turn(if e >= 1 then 0 else e * 2 * math.pi)
			end,
		},
	})
end

return Motion
