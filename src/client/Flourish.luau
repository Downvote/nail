--!strict
-- The menus' moments, drawn over everything on a layer of their own (the
-- numbers come from Shared.Logic.Flourish): a warm flash and a burst of
-- sparks, puffs of dust where something lands, bubbles rising from a
-- potion as it is drunk, a ring that swells off a card, and a short shake.
-- Request: "Polish everything even further, with more flavour to it".
--
-- Each moment lives for a second or two and then cleans itself away. They
-- all run on one Heartbeat while any is under way, on Motion's clock (so
-- the offline previews can stop them part way).

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage.Shared
local Logic = require(Shared.Logic.Flourish)
local TextureIds = require(Shared.TextureIds)

local Client = script.Parent
local UI = require(Client.UI)
local Forge = require(Client.Forge)
local Motion = require(Client.Motion)

local Flourish = {}

-- one moment under way: `step` draws it `t` seconds in and says when it
-- is over; `finish` cleans it away
type Moment = { start: number, step: (t: number) -> boolean, finish: () -> () }

local WARM = Color3.fromHex("#FFC04A")
local HOT = Color3.fromHex("#FFF3C8")
local DUST = Color3.fromHex("#C8A68A")

local layer: ScreenGui? = nil
local root: Frame? = nil
local moments: { Moment } = {}
local driver: RBXScriptConnection? = nil

-- The layer the moments draw on: over every menu, the whole screen.
local function surface(): Frame
	local existing = root
	if existing and existing.Parent then
		return existing
	end
	local gui = UI.screen("Flourish", 14)
	gui.IgnoreGuiInset = true
	gui.ScreenInsets = Enum.ScreenInsets.None
	layer = gui
	local frame = UI.new("Frame", {
		Name = "Moments",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Parent = gui,
	}) :: Frame
	root = frame
	return frame
end

-- The screen's height in px (sizes here are shares of it).
local function screenHeight(): number
	local frame = surface()
	return math.max(frame.AbsoluteSize.Y, 1)
end

-- A point of `gui` (`ax`, `ay` of the way across and down it) on the
-- layer, in px.
function Flourish.point(gui: GuiObject, ax: number?, ay: number?): Vector2
	local frame = surface()
	local at = gui.AbsolutePosition + gui.AbsoluteSize * Vector2.new(ax or 0.5, ay or 0.5)
	return at - frame.AbsolutePosition
end

local function stepAll()
	local now = Motion.clock()
	for i = #moments, 1, -1 do
		local m = moments[i]
		local ok, done = pcall(m.step, now - m.start)
		if not ok or done then
			m.finish()
			table.remove(moments, i)
		end
	end
	if #moments == 0 and driver then
		driver:Disconnect()
		driver = nil
	end
end

local function add(step: (t: number) -> boolean, finish: () -> ())
	table.insert(moments, { start = Motion.clock(), step = step, finish = finish })
	if not driver then
		driver = RunService.Heartbeat:Connect(stepAll)
	end
	-- the first frame now, so nothing shows a frame late in its rest place
	step(0)
end

-- A sprite `size` px across centred at `at` on the layer.
local function sprite(
	image: string?,
	at: Vector2,
	size: number,
	color: Color3,
	z: number
): ImageLabel
	return UI.new("ImageLabel", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromOffset(at.X, at.Y),
		Size = UDim2.fromOffset(size, size),
		BackgroundTransparency = 1,
		Image = image or "",
		ImageColor3 = color,
		ZIndex = z,
		Parent = surface(),
	}) :: ImageLabel
end

---------------------------------------------------------------------------
-- Moments
---------------------------------------------------------------------------
-- A warm flash at `at` with a burst of sparks fanning up and falling:
-- `count` sparks (default 30), `scale` sizes it all, `color` tints the
-- sparks (warm gold by default).
function Flourish.burst(
	at: Vector2,
	options: { count: number?, scale: number?, color: Color3?, seed: number? }?
)
	local o = options or {}
	local h = screenHeight()
	local scale = o.scale or 1
	local seed = o.seed or math.random(1, 997)
	local flash = sprite(TextureIds.FxGlow, at, 0.3 * h * scale, HOT, 2)
	local sparks: { { label: ImageLabel, spark: Logic.Spark } } = {}
	for k = 1, o.count or 30 do
		local s = Logic.spark(k, seed)
		local label = sprite(
			if k % 5 == 0 then TextureIds.FxTwinkle else TextureIds.FxDot,
			at,
			s.size * h * scale * (if k % 5 == 0 then 4 else 2.6),
			if k % 3 == 0 then HOT else (o.color or WARM),
			3
		)
		table.insert(sparks, { label = label, spark = s })
	end
	add(function(t: number): boolean
		local f = Logic.seg(t, 0, 0.55)
		flash.ImageTransparency = if t <= 0 then 0.2 else 0.2 + 0.8 * Logic.easeOut(f)
		local grow = 0.5 + 0.8 * Logic.seg(t, 0, 0.4)
		flash.Size = UDim2.fromOffset(0.3 * h * scale * grow, 0.3 * h * scale * grow)
		local alive = f < 1
		for _, p in sparks do
			local x, y, shows = Logic.sparkAt(p.spark, t)
			p.label.Position = UDim2.fromOffset(at.X + x * h * scale, at.Y + y * h * scale)
			p.label.ImageTransparency = 1 - shows
			p.label.Rotation = t * 240
			if shows > 0 then
				alive = true
			end
		end
		return not alive
	end, function()
		flash:Destroy()
		for _, p in sparks do
			p.label:Destroy()
		end
	end)
end

-- Puffs of dust rolling out either way from `at` along the floor, as far
-- as `width` px.
function Flourish.dust(at: Vector2, width: number)
	local h = screenHeight()
	local puffs: { { label: ImageLabel, dir: number, speed: number, up: number, size: number } } =
		{}
	for k = 1, 10 do
		local size = (0.026 + 0.024 * Logic.hash(k, 300)) * h
		table.insert(puffs, {
			label = sprite(TextureIds.FxSmokePuff, at, size, DUST, 1),
			dir = if k % 2 == 0 then 1 else -1,
			speed = 0.3 + 0.7 * Logic.hash(k, 400),
			up = (0.01 + 0.025 * Logic.hash(k, 500)) * h,
			size = size,
		})
	end
	add(function(t: number): boolean
		local u = Logic.seg(t, 0, 0.9)
		local e = Logic.easeOut(u)
		for _, p in puffs do
			p.label.Position = UDim2.fromOffset(
				at.X + p.dir * (0.04 * width + p.speed * width * 0.5 * e),
				at.Y - p.up * e
			)
			local grow = 0.6 + 0.9 * u
			p.label.Size = UDim2.fromOffset(p.size * grow, p.size * grow)
			p.label.ImageTransparency = 0.35 + 0.65 * u
		end
		return u >= 1
	end, function()
		for _, p in puffs do
			p.label:Destroy()
		end
	end)
end

-- Bubbles rising from `at` (a potion being drunk) in its colour, with a
-- soft glow.
function Flourish.bubbles(at: Vector2, color: Color3)
	local h = screenHeight()
	local glow = sprite(TextureIds.FxGlow, at, 0.16 * h, color, 1)
	local rise: { { label: ImageLabel, x: number, delay: number, size: number, up: number } } = {}
	for k = 1, 12 do
		local size = (0.01 + 0.014 * Logic.hash(k, 600)) * h
		table.insert(rise, {
			label = sprite(TextureIds.FxBubble, at, size, color:Lerp(Color3.new(1, 1, 1), 0.5), 2),
			x = (Logic.hash(k, 700) - 0.5) * 0.08 * h,
			delay = 0.06 * k * Logic.hash(k, 800),
			size = size,
			up = (0.1 + 0.08 * Logic.hash(k, 900)) * h,
		})
	end
	add(function(t: number): boolean
		glow.ImageTransparency = 0.3 + 0.7 * Logic.seg(t, 0.1, 0.9)
		local alive = t < 0.9
		for k, b in rise do
			local u = Logic.seg(t, b.delay, b.delay + 0.9)
			b.label.Visible = u > 0 and u < 1
			b.label.Position = UDim2.fromOffset(
				at.X + b.x + 0.012 * h * math.sin(u * 7 + k),
				at.Y - b.up * Logic.easeOut(u)
			)
			b.label.ImageTransparency = 0.1 + 0.9 * u ^ 2
			if u < 1 then
				alive = true
			end
		end
		return not alive
	end, function()
		glow:Destroy()
		for _, b in rise do
			b.label:Destroy()
		end
	end)
end

-- A ring in `color` swelling off `holder`'s edge and fading (a card just
-- turned over). It is drawn in the holder, round its first child named
-- "Body" if it has one.
function Flourish.ring(holder: GuiObject, color: Color3, radius: number?)
	local body = holder:FindFirstChild("Body")
	local target: GuiObject = if body and body:IsA("GuiObject") then body else holder
	local ring = UI.new("Frame", {
		Name = "Ring",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		ZIndex = target.ZIndex + 6,
		Parent = target,
	}) :: Frame
	Motion.skip(ring)
	Forge.corner(ring, radius or 24)
	local stroke = UI.stroke(color, 3, 0)
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	stroke.Parent = ring
	local scale = Instance.new("UIScale")
	scale.Parent = ring
	add(function(t: number): boolean
		local u = Logic.seg(t, 0, 0.55)
		scale.Scale = 1 + 0.12 * Logic.easeOut(u)
		stroke.Transparency = u
		return u >= 1
	end, function()
		ring:Destroy()
	end)
end

-- `frame` shakes `px` px (dying away) for `duration` seconds, then is put
-- back where it was.
function Flourish.shake(frame: GuiObject, px: number, duration: number)
	local home = frame.Position
	add(function(t: number): boolean
		local u = Logic.seg(t, 0, duration)
		local k = px * (1 - u)
		frame.Position = home + UDim2.fromOffset(k * math.sin(t * 95), k * math.cos(t * 77))
		return u >= 1
	end, function()
		frame.Position = home
	end)
end

-- Ends every moment under way at once (a teleport, the offline previews).
function Flourish.clear()
	for _, m in moments do
		m.finish()
	end
	table.clear(moments)
	if driver then
		driver:Disconnect()
		driver = nil
	end
end

-- The layer (for the offline previews to find it).
function Flourish.gui(): ScreenGui?
	return layer
end

return Flourish
