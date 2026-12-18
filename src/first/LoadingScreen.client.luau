--!strict
-- The loading screen at join, after the user's picture: wooden boards
-- across the whole screen, darker toward its edges, "Loading..." in big
-- cream lettering and under it a rounded gold bar in a dark track.
--
-- The boards are the game's own plank texture (TextureIds.WoodPlanks, the
-- courtyard's boards), tinted to the picture's red-brown. That texture has
-- four boards to a tile, its gaps every quarter; each board on the screen
-- is cut from it on its own, a different board slid along by a different
-- amount, so knots and nails don't line up down the screen. It lives in
-- ReplicatedFirst and runs before ReplicatedStorage has arrived, so it
-- keeps its own copy of the id (WOOD; tests/specs/Loading.spec.luau checks
-- it against TextureIds). Until the texture is in, the boards' plain
-- colour shows; it fades in once it is.
--
-- The main client (Client.Controllers.Loader, Shared.Logic.Loading) says
-- how far loading is through attributes on the local Player:
--   LoadProgress  number 0..1, the bar (already eased, never backwards)
--   LoadDone      true once everything is in
-- (it also sets LoadStatus, which this screen no longer shows: the picture
-- has only the word and the bar.) Until the first LoadProgress comes, the
-- bar creeps on its own up to CREEP; once LoadDone is set the screen fades
-- and goes. If the main client never says so (an error), it goes after
-- FAILSAFE seconds anyway, and a Skip button shows after SKIP_AFTER.

local ContentProvider = game:GetService("ContentProvider")
local Players = game:GetService("Players")
local ReplicatedFirst = game:GetService("ReplicatedFirst")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")

ReplicatedFirst:RemoveDefaultLoadingScreen()

local WOOD = "rbxassetid://116623400747931" -- TextureIds.WoodPlanks
local WOOD_BOARDS = 4 -- boards to one tile of it
-- boards up the screen, and how much of the top one is cut off: as in the
-- picture, grooves at about 0.42 and 0.65 of the screen's height, the word
-- and the bar on the board between them
local BOARDS = 4.58
local FIRST = 0.13
-- for each board down the screen: which of the tile's boards, and how far
-- along it slides (of a tile)
local CUTS = {
	{ board = 1, slide = 0 },
	{ board = 3, slide = 0.37 },
	{ board = 0, slide = 0.71 },
	{ board = 2, slide = 0.18 },
	{ board = 1, slide = 0.55 },
	{ board = 3, slide = 0.9 },
	{ board = 0, slide = 0.27 },
}
local WOOD_TINT = Color3.fromRGB(165, 90, 44) -- the plank texture to red-brown
local WOOD_PLAIN = Color3.fromHex("#5E1E0D") -- the boards before it loads
local WOOD_IN = 0.35 -- seconds the texture takes to fade in

local CREEP = 0.08 -- the bar's own creep before the main client reports
local CREEP_SPEED = 0.02 -- of the bar per second
local FAILSAFE = 60 -- seconds: go whatever, if the main client never says
local SKIP_AFTER = 15 -- seconds before Skip shows
local FADE = 0.6 -- seconds the screen takes to fade out

-- the picture's sizes, as parts of the screen's height
local TITLE_Y = 0.465 -- the word's middle
local TITLE_SIZE = 0.083
local BAR_Y = 0.552 -- the bar's middle
local BAR_W = 0.62 -- (and at most this much of the screen's width:)
local BAR_W_MAX = 0.86
local BAR_H = 0.048
local BAR_INSET = 0.16 -- of the bar's height: the gold inside the track

local DISPLAY = Font.new("rbxasset://fonts/families/FredokaOne.json", Enum.FontWeight.Regular)
local SOFT = Font.new("rbxasset://fonts/families/Nunito.json", Enum.FontWeight.Bold)

local CREAM = Color3.fromHex("#FFF2DA")
local INK = Color3.fromHex("#3A1206") -- the word's outline
local SHADOW = Color3.fromHex("#220A03")
local TRACK_TOP = Color3.fromHex("#1E0904")
local TRACK_BOTTOM = Color3.fromHex("#3A170B")
local TRACK_RIM = Color3.fromHex("#140502")
local FILL_TOP = Color3.fromHex("#FFC73C")
local FILL_BOTTOM = Color3.fromHex("#F2A314")
local EDGE = Color3.new(0, 0, 0)

local gui = Instance.new("ScreenGui")
gui.Name = "Loading"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = true
gui.ScreenInsets = Enum.ScreenInsets.None
gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
gui.DisplayOrder = 1000

-- what fades when the screen goes: (instance, property, its own value)
type Fades = { { inst: Instance, prop: string, base: number } }
local fades: Fades = {}
local function fadesWith(inst: Instance, prop: string)
	table.insert(fades, { inst = inst, prop = prop, base = (inst :: any)[prop] })
end

-- the boards: a frame that takes every click, so nothing behind it does
local boards = Instance.new("Frame")
boards.Name = "Boards"
boards.Size = UDim2.fromScale(1, 1)
boards.BackgroundColor3 = WOOD_PLAIN
boards.BorderSizePixel = 0
boards.ClipsDescendants = true
boards.Active = true
boards.ZIndex = 0
boards.Parent = gui
fadesWith(boards, "BackgroundTransparency")

type Board = { strip: Frame, image: ImageLabel, cut: { board: number, slide: number } }
local strips: { Board } = {}
for i = 1, math.ceil(BOARDS) + 1 do
	local strip = Instance.new("Frame")
	strip.Name = `Board{i}`
	strip.BackgroundTransparency = 1
	strip.ClipsDescendants = true
	strip.ZIndex = 0
	strip.Parent = boards
	local image = Instance.new("ImageLabel")
	image.Name = "Wood"
	image.BackgroundTransparency = 1
	image.Image = WOOD
	image.ImageColor3 = WOOD_TINT
	image.ImageTransparency = 1 -- until the texture is in
	image.ScaleType = Enum.ScaleType.Tile
	image.ZIndex = 0
	image.Parent = strip
	table.insert(strips, { strip = strip, image = image, cut = CUTS[(i - 1) % #CUTS + 1] })
end

-- darker toward every edge, most in the corners: a black gradient in from
-- each side
local function edge(name: string, rotation: number, size: UDim2, position: UDim2, anchor: Vector2)
	local frame = Instance.new("Frame")
	frame.Name = name
	frame.AnchorPoint = anchor
	frame.Position = position
	frame.Size = size
	frame.BackgroundColor3 = EDGE
	frame.BorderSizePixel = 0
	frame.ZIndex = 1
	frame.Parent = gui
	local gradient = Instance.new("UIGradient")
	gradient.Rotation = rotation
	gradient.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.3),
		NumberSequenceKeypoint.new(0.4, 0.72),
		NumberSequenceKeypoint.new(1, 1),
	})
	gradient.Parent = frame
	fadesWith(frame, "BackgroundTransparency")
end
edge("EdgeLeft", 0, UDim2.fromScale(0.22, 1), UDim2.fromScale(0, 0), Vector2.new(0, 0))
edge("EdgeRight", 180, UDim2.fromScale(0.22, 1), UDim2.fromScale(1, 0), Vector2.new(1, 0))
edge("EdgeTop", 90, UDim2.fromScale(1, 0.3), UDim2.fromScale(0, 0), Vector2.new(0, 0))
edge("EdgeBottom", 270, UDim2.fromScale(1, 0.3), UDim2.fromScale(0, 1), Vector2.new(0, 1))

-- "Loading...": cream, outlined, on a dark shadow a little below
local function word(name: string, color: Color3, z: number): TextLabel
	local text = Instance.new("TextLabel")
	text.Name = name
	text.AnchorPoint = Vector2.new(0.5, 0.5)
	text.BackgroundTransparency = 1
	text.Size = UDim2.fromScale(1, 0.12)
	text.FontFace = DISPLAY
	text.TextColor3 = color
	text.Text = "Loading..."
	text.ZIndex = z
	text.Parent = gui
	return text
end
local shadow = word("TitleShadow", SHADOW, 2)
shadow.TextTransparency = 0.2
local title = word("Title", CREAM, 3)
local titleRim = Instance.new("UIStroke")
titleRim.Color = INK
titleRim.Transparency = 0.35
titleRim.LineJoinMode = Enum.LineJoinMode.Round
titleRim.Parent = title
fadesWith(shadow, "TextTransparency")
fadesWith(title, "TextTransparency")
fadesWith(titleRim, "Transparency")

local track = Instance.new("Frame")
track.Name = "Track"
track.AnchorPoint = Vector2.new(0.5, 0.5)
track.BackgroundColor3 = Color3.new(1, 1, 1)
track.BorderSizePixel = 0
track.ZIndex = 4
track.Parent = gui
local trackRound = Instance.new("UICorner")
trackRound.CornerRadius = UDim.new(0.5, 0)
trackRound.Parent = track
local trackShade = Instance.new("UIGradient")
trackShade.Rotation = 90
trackShade.Color = ColorSequence.new(TRACK_TOP, TRACK_BOTTOM)
trackShade.Parent = track
local trackRim = Instance.new("UIStroke")
trackRim.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
trackRim.Color = TRACK_RIM
trackRim.Parent = track
fadesWith(track, "BackgroundTransparency")
fadesWith(trackRim, "Transparency")

local fill = Instance.new("Frame")
fill.Name = "Fill"
fill.AnchorPoint = Vector2.new(0, 0.5)
fill.BackgroundColor3 = Color3.new(1, 1, 1)
fill.BorderSizePixel = 0
fill.Visible = false
fill.ZIndex = 5
fill.Parent = track
local fillRound = Instance.new("UICorner")
fillRound.CornerRadius = UDim.new(0.5, 0)
fillRound.Parent = fill
local fillShade = Instance.new("UIGradient")
fillShade.Rotation = 90
fillShade.Color = ColorSequence.new(FILL_TOP, FILL_BOTTOM)
fillShade.Parent = fill
fadesWith(fill, "BackgroundTransparency")

local skip = Instance.new("TextButton")
skip.Name = "Skip"
skip.AnchorPoint = Vector2.new(1, 1)
skip.Position = UDim2.new(1, -28, 1, -24)
skip.Size = UDim2.fromOffset(110, 40)
skip.BackgroundColor3 = TRACK_BOTTOM
skip.BackgroundTransparency = 0.15
skip.BorderSizePixel = 0
skip.AutoButtonColor = true
skip.FontFace = SOFT
skip.TextSize = 20
skip.TextColor3 = CREAM
skip.Text = "Skip"
skip.Visible = false
skip.ZIndex = 6
skip.Parent = gui
local skipRound = Instance.new("UICorner")
skipRound.CornerRadius = UDim.new(1, 0)
skipRound.Parent = skip
local skipRim = Instance.new("UIStroke")
skipRim.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
skipRim.Color = TRACK_RIM
skipRim.Thickness = 2
skipRim.Parent = skip
fadesWith(skip, "BackgroundTransparency")
fadesWith(skip, "TextTransparency")
fadesWith(skipRim, "Transparency")

---------------------------------------------------------------------------

local shown = 0
local barW, barH, inset = 0, 0, 0

-- Sizes and places everything for the screen's size.
local function fit()
	local size = gui.AbsoluteSize
	local w, h = size.X, size.Y
	if w < 1 or h < 1 then
		return
	end
	-- the boards
	local boardH = h / (BOARDS - FIRST)
	local tile = boardH * WOOD_BOARDS
	for i, b in strips do
		b.strip.Position = UDim2.fromOffset(0, math.floor((i - 1 - FIRST) * boardH))
		b.strip.Size = UDim2.new(1, 0, 0, math.ceil(boardH) + 1)
		b.image.TileSize = UDim2.fromOffset(tile, tile)
		b.image.Size = UDim2.fromOffset(w + tile, tile)
		b.image.Position = UDim2.fromOffset(-b.cut.slide * tile, -b.cut.board * boardH)
	end
	-- the word
	local textSize = math.max(28, math.floor(TITLE_SIZE * h))
	for _, label in { title, shadow } do
		label.TextSize = textSize
	end
	title.Position = UDim2.new(0.5, 0, TITLE_Y, 0)
	shadow.Position = UDim2.new(0.5, 0, TITLE_Y, math.max(2, 0.006 * h))
	titleRim.Thickness = math.max(1.5, 0.0028 * h)
	-- the bar
	barW = math.min(BAR_W * h, BAR_W_MAX * w)
	barH = math.max(14, BAR_H * h)
	inset = math.max(3, BAR_INSET * barH)
	track.Position = UDim2.fromScale(0.5, BAR_Y)
	track.Size = UDim2.fromOffset(barW, barH)
	trackRim.Thickness = math.max(1.5, 0.003 * h)
	fill.Position = UDim2.new(0, inset, 0.5, 0)
end

local function show(at: number)
	shown = math.max(shown, math.clamp(at, 0, 1))
	local h = barH - 2 * inset
	local room = barW - 2 * inset
	fill.Visible = shown > 0 and h > 0
	-- never narrower than it is tall, so its ends stay round
	fill.Size = UDim2.fromOffset(math.max(h, shown * room), h)
end

gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
	fit()
	show(shown)
end)
gui.Parent = playerGui
fit()

-- the texture: fetched first, faded in once it's there
task.spawn(function()
	pcall(function()
		ContentProvider:PreloadAsync({ strips[1].image })
	end)
end)
local woodIn = false
local function checkWood()
	if woodIn or not strips[1].image.IsLoaded then
		return
	end
	woodIn = true
	for _, b in strips do
		TweenService:Create(b.image, TweenInfo.new(WOOD_IN), { ImageTransparency = 0 }):Play()
	end
end

local started = os.clock()
local creep = 0
local leaving = false
local beat: RBXScriptConnection? = nil

local function leave()
	if leaving then
		return
	end
	leaving = true
	show(1)
	if beat then
		beat:Disconnect()
		beat = nil
	end
	boards.Active = false
	for _, b in strips do
		fadesWith(b.image, "ImageTransparency")
	end
	local t = Instance.new("NumberValue")
	t.Changed:Connect(function(value: number)
		for _, f in fades do
			(f.inst :: any)[f.prop] = f.base + (1 - f.base) * value
		end
	end)
	local tween = TweenService:Create(
		t,
		TweenInfo.new(FADE, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		{ Value = 1 }
	)
	tween.Completed:Connect(function()
		gui:Destroy()
		t:Destroy()
	end)
	tween:Play()
end

local function report()
	local at = player:GetAttribute("LoadProgress")
	if type(at) == "number" and at == at then
		show(at)
	end
	if player:GetAttribute("LoadDone") == true then
		leave()
	end
end

player:GetAttributeChangedSignal("LoadProgress"):Connect(report)
player:GetAttributeChangedSignal("LoadDone"):Connect(report)
skip.Activated:Connect(leave)

beat = RunService.Heartbeat:Connect(function(dt)
	local age = os.clock() - started
	checkWood()
	if player:GetAttribute("LoadProgress") == nil then
		creep = math.min(CREEP, creep + CREEP_SPEED * dt)
		show(creep)
	end
	if age >= SKIP_AFTER and not skip.Visible then
		skip.Visible = true
	end
	if age >= FAILSAFE then
		leave()
	end
end)

report()
