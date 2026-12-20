--!strict
-- The Daily Wheel page, standing straight on the blurred, darkened scene
-- like the other pages, with no title: the wheel on the left (its
-- twelve prizes, each with its flask, its chance and how many),
-- and on the right the spins left today, SPIN, the VIP pass (two spins a
-- day) and the list of prizes.
--
-- SPIN only asks (Actions.spinWheel). The wheel winds up while the server
-- decides where it stops (Systems/Wheel), then turns on to that prize and
-- slows to a stop under the pointer, ticking past every slice; then the
-- prize shows in the middle of the screen, which darkens behind it.
--
-- The wheel is a model (request: "Make the spin wheel look better with
-- actual texture and a model"): Shared.WheelAsset, tools/wheel/wheel.py,
-- loaded by Server.Systems.WheelMeshes, shown in a ViewportFrame whose
-- camera looks straight at it, so its face stays a true circle under the
-- labels: painted slices of lacquered wood in each prize's tier colour with
-- brass lines between them painted flush into the texture, brass pegs and
-- hub, a ring of bulbs, a red pointer and an A-frame stand whose legs run on
-- past the bottom of the screen, so its base never shows (request: "bring
-- the seperators back on the wheel and the stand, but make the stand extend
-- to below the bottom of the screen and it cut off before the base can be
-- seen, and the seperators should be part of the wheel texture instead of
-- being raised").
-- Spinning turns the face; the pointer kicks as each peg passes; the bulbs
-- (drawn over the model) glow softly, chase round while it spins and blink
-- when it stops, and the winning slice glows under the pointer.
--
-- Until the model is in (or if it never comes) the wheel is drawn flat.
-- The slices are drawn without any image: each is a round frame whose
-- UIGradient hides all but half of it (a half-disc that can face any way
-- without turning the frame), painted in turn so each slice's half-disc
-- covers the one before past its edge (two clipped halves of the wheel
-- keep that order right all the way round). Turning the wheel only turns
-- the gradients; the labels are placed round it each frame.
--
-- Built in the reference's own pixels (1672 x 941), like the other pages.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage.Shared
local Config = require(Shared.Config)
local Types = require(Shared.Types)
local Potions = require(Shared.Logic.Potions)
local Format = require(Shared.Logic.Format)
local Wheel = require(Shared.Logic.Wheel)
local Upgrades = require(Shared.Logic.Upgrades)
local Float = require(Shared.Logic.Flourish)
local WheelAsset = require(Shared.WheelAsset)
local TextureIds = require(Shared.TextureIds)

local Client = script.Parent.Parent
local State = require(Client.State)
local UI = require(Client.UI)
local Forge = require(Client.Forge)
local Sounds = require(Client.Sounds)
local Motion = require(Client.Motion)
local ShopModels = require(Client.ShopModels)
local StallModels = require(Client.StallModels)
local Actions = require(Client.Actions)
local Flourish = require(Client.Flourish)
local Kit = require(script.Parent.Kit)

type Profile = Types.Profile
type PotionDef = Types.PotionDef
type Rect = Forge.Rect

local WheelPage = {}

local rect = Forge.rect
local CREAM, GOLD, PEACH = Kit.CREAM, Kit.GOLD, Kit.PEACH

local SHEET = rect(38, 30, 1635, 898)
-- where it stands on the stage: with no title over it, lifted so the wheel
-- sits in the middle of the screen
local PLACE = rect(38, -50, 1635, 818)

-- A box measured on the UI reference (whole-screen pixels) on the sheet.
local function onScreen(x0: number, y0: number, x1: number, y1: number): Rect
	return Kit.fromScreen(PLACE, SHEET, x0, y0, x1, y1)
end

-- the wheel: its middle and its face's radius (reference px on the sheet),
-- its middle where the reference has it ((590, 490) on the screen) and the
-- model's ring as wide as the reference's gold ring (317 px from the
-- middle), so the old model (request: "use the old modelled wheel for the
-- wheel": its wooden ring of bulbs runs out further than the reference's
-- ring) clears the spins and prizes on its right
local RING_OUT = 317
local function ringStuds(): number
	for _, spec in WheelAsset.parts do
		if spec.name == "WheelRing" then
			return spec.max.X
		end
	end
	return WheelAsset.faceRadius
end
local MIDDLE = onScreen(590, 490, 590 + RING_OUT * WheelAsset.faceRadius / ringStuds(), 490)
local CX, CY, R = MIDDLE.x0, MIDDLE.y0, MIDDLE.x1 - MIDDLE.x0
-- the ring round the slices, as the model's (its face's radius out to its ring's)
local RIM = (ringStuds() / WheelAsset.faceRadius - 1) * R
local WR = rect(CX - R - 60, CY - R - 60, CX + R + 60, CY + R + 60) -- the wheel's box
local WSIZE = WR.x1 - WR.x0
local N = Wheel.COUNT
local WIDTH = Wheel.WIDTH
local DISCS = math.ceil(180 / WIDTH) + 1 -- half-discs a half of the wheel may need

-- slices: lacquer in the reference's colours, as the model's face
-- (tools/wheel/wheel_atlas.py): the first slice of the highest tier gold,
-- then clockwise from it the reference's order of plum, purple, red and teal
local GOLD_SLICE = Color3.fromHex("#D4921C")
local SLICE_ORDER: { Color3 } = {}
for _, hex in { "#6B2360", "#4B2C78", "#8C2830", "#0C7466", "#8C2830", "#4B2C78" } do
	table.insert(SLICE_ORDER, Color3.fromHex(hex))
end
for _, hex in { "#0C7466", "#8C2830", "#6B2360", "#0C7466", "#8C2830" } do
	table.insert(SLICE_ORDER, Color3.fromHex(hex))
end
local RING_GOLD = ColorSequence.new({
	ColorSequenceKeypoint.new(0, Color3.fromHex("#FFE08A")),
	ColorSequenceKeypoint.new(0.5, Color3.fromHex("#E0A436")),
	ColorSequenceKeypoint.new(1, Color3.fromHex("#9C6118")),
})
local FLASH = Color3.fromHex("#FFD86A")

-- the spin: how fast the wheel winds up while the server decides, and how
-- it then turns on to its prize (`turns` whole turns, easing out over
-- `time` seconds)
local WIND = { top = 900, rise = 1400 } -- degrees a second, and per second
-- a landing: whole turns, seconds, how far off a slice's middle it may
-- stop (of a slice), and how far past it it eases before settling back
-- (degrees; Shared.Logic.Wheel.turn) in the last `settle` of the time
local LAND = { turns = 4, time = 6, offset = 0.32, over = 0.1 * WIDTH, settle = 0.12 }
local WAIT_LIMIT = 5 -- seconds to wait for the server before giving up

-- prize rows: two columns of six, in the reference's screen pixels: each
-- column's left edge, the first row's middle, the rows' pitch and width
local ROW_X = { 928, 1300 }
local ROW_Y0, ROW_PITCH, ROW_W = 404, 62, 330

type Slice = {
	icon: Frame,
	glow: Frame,
	count: TextLabel,
	peg: Frame,
}
type Half = { clip: Frame, discs: { Frame }, gradients: { UIGradient } }
-- the model, once it's in: the face that turns and the pointer that kicks,
-- each with where it was exported
type Model = { face: BasePart, faceHome: CFrame, pointer: BasePart, pointerHome: CFrame }
type Bulb = { lamp: Frame, glow: Frame, level: number }

local profileNow: Profile? = nil
local pageRoot: Frame? = nil
local refs: { [string]: any } = {}
-- while a spin is ready: the glow behind the Spin button between these
-- see-throughs, this many breaths a second; the wheel on it turns this
-- many degrees a second
local READY_GLOW = { dim = 0.82, bright = 0.45 }
local READY_BREATH = 0.6
local READY_TURN = 40
local slices: { Slice } = {}
local halves: { Half } = {}
local dividers: { Frame } = {}
local model: Model? = nil
local flat: { GuiObject } = {} -- the flat wheel's pieces the model stands in for
local bulbs: { Bulb } = {}
local stoppedAt = -math.huge -- when the wheel last stopped on a prize
local blinkFor = 0 -- how long the bulbs blink after it stopped
local baseColors: { Color3 } = {}
local draws = Random.new()

local rotation = 0 -- degrees clockwise the wheel is turned
local phase: "idle" | "waiting" | "landing" = "idle"
local waitStart = 0
local speed = 0
local lastFrame = os.clock()
local landing = { from = 0, to = 0, start = 0, index = 0, potion = "", count = 0 }
local lastSlice = 0 -- the slice boundary last ticked past
local lastTick = 0
local flash = { index = 0, untilTime = 0 }
local dirty = true
local shownSecond = -1

local function segment(i: number): Types.WheelSegment
	return Config.WHEEL.segments[i]
end

local function potionOf(i: number): PotionDef
	return Config.POTION_BY_ID[segment(i).potion]
end

-- A place on the wheel `radius` from its middle at `angle` (degrees
-- clockwise from the top), as a scale position in the wheel's box.
local function polar(angle: number, radius: number): UDim2
	local a = math.rad(angle)
	return UDim2.fromScale(
		(CX + radius * math.sin(a) - WR.x0) / WSIZE,
		(CY - radius * math.cos(a) - WR.y0) / WSIZE
	)
end

---------------------------------------------------------------------------
-- The wheel
---------------------------------------------------------------------------
local function disc(
	parent: GuiObject,
	within: Rect,
	radius: number,
	props: { [string]: any }
): Frame
	props.Parent = parent
	props.BorderSizePixel = 0
	local frame = UI.new(
		"Frame",
		Forge.box(within, CX - radius, CY - radius, CX + radius, CY + radius, props)
	) :: Frame
	UI.corner(1).Parent = frame
	return frame
end

-- A half of the wheel (right: angles 0..180, left: 180..360), clipped,
-- holding the half-discs that paint it.
local function buildHalf(wheel: Frame, right: boolean): Half
	local box = if right then rect(CX, CY - R, CX + R, CY + R) else rect(CX - R, CY - R, CX, CY + R)
	local clip = UI.new(
		"Frame",
		Forge.box(WR, box.x0, box.y0, box.x1, box.y1, {
			Name = if right then "RightHalf" else "LeftHalf",
			BackgroundTransparency = 1,
			ClipsDescendants = true,
			ZIndex = 4,
			Parent = wheel,
		})
	) :: Frame
	local half: Half = { clip = clip, discs = {}, gradients = {} }
	for k = 1, DISCS do
		local d = disc(clip, box, R, {
			Name = `Slice{k}`,
			BackgroundColor3 = GOLD_SLICE,
			ZIndex = 4 + k,
		})
		-- only the half past the gradient's middle shows: a half-disc
		local gradient = UI.new("UIGradient", {
			Transparency = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 1),
				NumberSequenceKeypoint.new(0.499, 1),
				NumberSequenceKeypoint.new(0.501, 0),
				NumberSequenceKeypoint.new(1, 0),
			}),
			Parent = d,
		}) :: UIGradient
		table.insert(half.discs, d)
		table.insert(half.gradients, gradient)
	end
	return half
end

local function buildWheel(sheet: Frame)
	local wheel = Kit.box(sheet, SHEET, WR.x0, WR.y0, WR.x1, WR.y1, { Name = "Wheel", ZIndex = 2 })
	refs.wheel = wheel
	-- a warm glow behind it, and the polished gold ring round the slices
	Kit.glow(
		wheel,
		WR,
		rect(CX - R - 60, CY - R - 60, CX + R + 60, CY + R + 60),
		Kit.SELECT_GLOW,
		0.3,
		2
	)
	local rim = disc(wheel, WR, R + RIM, {
		Name = "Rim",
		BackgroundColor3 = Color3.new(1, 1, 1),
		ZIndex = 3,
	})
	UI.new("UIGradient", { Color = RING_GOLD, Rotation = 90, Parent = rim })
	Forge.stroke(rim, Color3.fromHex("#6A3A10"), 3).Name = "Edge"
	table.insert(flat, rim)
	-- the slices' colours: the first of the highest tier gold, then the
	-- reference's order clockwise from it
	local top = 1
	for i = 2, N do
		if potionOf(i).tier > potionOf(top).tier then
			top = i
		end
	end
	for k = 0, N - 1 do
		local i = (top - 1 + k) % N + 1
		baseColors[i] = if k == 0 then GOLD_SLICE else SLICE_ORDER[(k - 1) % #SLICE_ORDER + 1]
	end
	-- the wheel starts with its gold top prize under the pointer, as drawn
	rotation = -Wheel.angleOf(top)
	halves = { buildHalf(wheel, true), buildHalf(wheel, false) }
	for _, half in halves do
		table.insert(flat, half.clip)
	end
	-- thin gold lines between the slices: diameters through the middle
	for k = 1, N // 2 do
		local line = Kit.box(wheel, WR, CX - R, CY - 1.5, CX + R, CY + 1.5, {
			Name = `Divider{k}`,
			BackgroundColor3 = Kit.RULE,
			BackgroundTransparency = 0.25,
			ZIndex = 20,
		})
		table.insert(dividers, line)
		table.insert(flat, line)
	end
	-- each prize: its flask (with a soft glow) toward the rim, as big as the
	-- reference's, and how many when more than one (its chance is in the
	-- list on the right, as in the reference); a gold stud on the ring at
	-- each slice's edge
	for i = 1, N do
		local potion = potionOf(i)
		local glow = Kit.glow(wheel, WR, rect(0, 0, 112, 112), Kit.kindColor(potion.kind), 0.4, 21)
		glow.AnchorPoint = Vector2.new(0.5, 0.5)
		local icon = Kit.potionIcon(wheel, WR, rect(0, 0, 88, 88), potion.kind)
		icon.AnchorPoint = Vector2.new(0.5, 0.5)
		icon.ZIndex = 22
		local count = Kit.word(wheel, WR, 0, 0, 50, 28, {
			Name = `Count{i}`,
			AnchorPoint = Vector2.new(0.5, 0.5),
			Text = `×{segment(i).count}`,
			TextColor3 = GOLD,
			TextXAlignment = Enum.TextXAlignment.Center,
			Visible = segment(i).count > 1,
			ZIndex = 24,
		}, 1.6)
		local peg = Kit.box(wheel, WR, 0, 0, 22, 22, {
			Name = `Peg{i}`,
			AnchorPoint = Vector2.new(0.5, 0.5),
			BackgroundColor3 = Color3.new(1, 1, 1),
			BackgroundTransparency = 0,
			ZIndex = 25,
		})
		UI.corner(1).Parent = peg
		UI.new("UIGradient", { Color = RING_GOLD, Rotation = 60, Parent = peg })
		table.insert(flat, peg)
		slices[i] = { icon = icon, glow = glow, count = count, peg = peg }
	end
	-- the hub: a gold cap with its star
	local hub = disc(wheel, WR, 0.17 * R, {
		Name = "Hub",
		BackgroundColor3 = Color3.new(1, 1, 1),
		ZIndex = 26,
	})
	UI.new("UIGradient", { Color = RING_GOLD, Rotation = 70, Parent = hub })
	Forge.stroke(hub, Color3.fromHex("#6A3A10"), 3)
	local star =
		Kit.icon("star", wheel, WR, CX - 30, CY - 30, CX + 30, CY + 30, Color3.fromHex("#FFE9A8"))
	star.ZIndex = 27
	table.insert(flat, hub)
	table.insert(flat, star)
	-- the flat wheel's pointer: the reference's gold diamond over the top of
	-- the ring (RefWheelPointer; the model has its own red flapper); it
	-- kicks as each peg passes
	local cx = 590
	local at = onScreen(cx - 39, 148, cx + 39, 236)
	local pointer = UI.new(
		"ImageLabel",
		Forge.box(SHEET, at.x0, at.y0, at.x1, at.y1, {
			Name = "Pointer",
			BackgroundTransparency = 1,
			Image = TextureIds.RefWheelPointer or "",
			ScaleType = Enum.ScaleType.Fit,
			ZIndex = 30,
			Parent = sheet,
		})
	) :: ImageLabel
	refs.pointer = pointer
	table.insert(flat, pointer)
	-- the winning slice's glow under the pointer (over the model, under
	-- the flasks)
	refs.winGlow = Kit.glow(
		wheel,
		WR,
		rect(CX - 0.36 * R, CY - 1.0 * R, CX + 0.36 * R, CY - 0.25 * R),
		FLASH,
		0.85,
		20
	)
	refs.winGlow.Name = "WinGlow"
	refs.winGlow.BackgroundTransparency = 1
	Motion.skip(refs.winGlow)
end

---------------------------------------------------------------------------
-- The model
---------------------------------------------------------------------------
-- Studs on the face's plane -> reference px on the sheet.
local STUD = R / WheelAsset.faceRadius
-- Client.ShopModels' light: from the upper left, in front
local AMBIENT = Color3.fromRGB(150, 140, 134)
local LIGHT_COLOR = Color3.fromRGB(255, 243, 226)
local LIGHT_DIRECTION = Vector3.new(0.55, -1, -0.7)
-- the bulbs: lit, their glow, and how bright they sit while it spins (every
-- third lit, chasing round) and once it stops (blinking, then steady until
-- the prize's flash ends); while nothing happens a slow wave of light runs
-- round them (Shared.Logic.Flourish.twinkle)
local BULB_LIT = ColorSequence.new({
	ColorSequenceKeypoint.new(0, Color3.fromHex("#FFFBE8")),
	ColorSequenceKeypoint.new(0.5, Color3.fromHex("#FFE9A0")),
	ColorSequenceKeypoint.new(1, Color3.fromHex("#FFBF4A")),
})
local BULB_GLOW = Color3.fromHex("#FFD678")
local BULB = { dim = 0.08, chase = 6, blink = 6, blinkFor = 1.2, after = 0.8 }
local KICK = 16 -- degrees a passing peg pushes the pointer over
-- a top prize (request: "Do 1-8", item 8): this tier or better, or a slice
-- this unlikely; the bulbs blink this much longer for it
local TOP = { tier = 5, chance = 0.02, blink = 2.2 }

-- Puts the model in the wheel's box and hides the flat wheel. The
-- ViewportFrame is as tall as WheelAsset.view says: centred on the wheel
-- (the camera always looks through a frame's middle) and reaching far
-- below it, past the bottom of any screen; the half above the wheel is
-- empty.
local function showModel(folder: Instance)
	local wheel = refs.wheel :: Frame
	local view = WheelAsset.view
	local box = rect(
		CX - view.halfWidth * STUD,
		CY - (view.y + view.half) * STUD,
		CX + view.halfWidth * STUD,
		CY - (view.y - view.half) * STUD
	)
	local viewport = UI.new(
		"ViewportFrame",
		Forge.box(WR, box.x0, box.y0, box.x1, box.y1, {
			Name = "WheelModel",
			BackgroundTransparency = 1,
			Ambient = AMBIENT,
			LightColor = LIGHT_COLOR,
			LightDirection = LIGHT_DIRECTION,
			ZIndex = 4,
			Parent = wheel,
		})
	) :: ViewportFrame
	local camera = Instance.new("Camera")
	camera.FieldOfView = view.fov
	local distance = view.half / math.tan(math.rad(view.fov / 2))
	camera.CFrame = CFrame.lookAt(Vector3.new(0, view.y, distance), Vector3.new(0, view.y, 0))
	camera.Parent = viewport
	viewport.CurrentCamera = camera
	local parts: { [string]: BasePart } = {}
	for _, spec in WheelAsset.parts do
		local source = folder:FindFirstChild(spec.name)
		if not source or not source:IsA("BasePart") then
			viewport:Destroy()
			return
		end
		local part = source:Clone()
		part.Parent = viewport
		parts[spec.name] = part
	end
	model = {
		face = parts.WheelFace,
		faceHome = parts.WheelFace.CFrame,
		pointer = parts.WheelPointer,
		pointerHome = parts.WheelPointer.CFrame,
	}
	for _, piece in flat do
		piece.Visible = false
	end
	-- the bulbs, lit from here over the model's glass
	-- (the camera sees the plane z = 0 at STUD px a stud and the bulbs' glass
	-- stands in front of it, so they show a little further out)
	local lights = WheelAsset.bulbs
	local grow = distance / (distance - lights.front)
	local lampSize, glowSize = 0.11 * STUD * grow, 0.5 * STUD
	for j = 1, lights.count do
		local a = math.rad((j - 1) * 360 / lights.count)
		local x = CX + lights.radius * math.sin(a) * grow * STUD
		local y = CY - (view.y + (lights.radius * math.cos(a) - view.y) * grow) * STUD
		local glow = Kit.glow(
			wheel,
			WR,
			rect(x - glowSize, y - glowSize, x + glowSize, y + glowSize),
			BULB_GLOW,
			0.75,
			5
		)
		Motion.skip(glow)
		local lamp = disc(wheel, WR, lampSize, {
			Name = `Bulb{j}`,
			BackgroundColor3 = Color3.new(1, 1, 1),
			ZIndex = 6,
		})
		lamp.Position =
			UDim2.fromScale((x - lampSize - WR.x0) / WSIZE, (y - lampSize - WR.y0) / WSIZE)
		UI.new("UIGradient", { Type = Enum.GradientType.Radial, Color = BULB_LIT, Parent = lamp })
		Motion.skip(lamp)
		bulbs[j] = { lamp = lamp, glow = glow, level = -1 }
	end
	dirty = true
end

-- Whether every part of the model is in `folder` yet.
local function complete(folder: Instance): boolean
	for _, spec in WheelAsset.parts do
		if not folder:FindFirstChild(spec.name) then
			return false
		end
	end
	return true
end

-- Shows the model as soon as the server has it: once every part is in.
-- The folder reaches this client a moment before its parts do (the server
-- fills it before it parents it, but its children replicate after it, as
-- the shop's and the hammers' meshes do), so the parts are waited for
-- rather than looked for once when the folder appears.
local function watchModel()
	local connections: { RBXScriptConnection } = {}
	local function done()
		for _, connection in connections do
			connection:Disconnect()
		end
		table.clear(connections)
	end
	local function try(folder: Instance)
		if model or not complete(folder) then
			return
		end
		done()
		showModel(folder)
	end
	local function watch(folder: Instance)
		if not folder:IsA("Folder") then
			return
		end
		table.insert(
			connections,
			folder.ChildAdded:Connect(function()
				try(folder)
			end)
		)
		try(folder)
	end
	table.insert(
		connections,
		ReplicatedStorage.ChildAdded:Connect(function(child)
			if child.Name == "WheelMeshes" then
				watch(child)
			end
		end)
	)
	-- the server gave up on it: the flat wheel stays
	table.insert(
		connections,
		ReplicatedStorage:GetAttributeChangedSignal("WheelMeshesError"):Connect(done)
	)
	local folder = ReplicatedStorage:FindFirstChild("WheelMeshes")
	if folder then
		watch(folder)
	end
end

-- How bright bulb j is now (0..1).
local function bulbLevel(j: number, now: number): number
	if phase ~= "idle" then
		return if (j - 1 + math.floor(now * BULB.chase)) % 3 == 0 then 1 else BULB.dim
	end
	local since = now - stoppedAt
	if since < blinkFor then
		return if math.floor(since * BULB.blink * 2) % 2 == 0 then 1 else BULB.dim
	end
	if flash.index ~= 0 and now < flash.untilTime then
		return BULB.after
	end
	-- waiting: a slow wave of light runs round the rim
	return Float.twinkle(j, #bulbs, now)
end

-- The bulbs and the winning slice's glow, each frame the page shows.
local function drawLights(now: number)
	for j, bulb in bulbs do
		local level = bulbLevel(j, now)
		if level ~= bulb.level then
			bulb.level = level
			bulb.lamp.BackgroundTransparency = 1 - level
			bulb.glow.BackgroundTransparency = 1 - 0.8 * level
		end
	end
	local win = refs.winGlow :: Frame
	if flash.index ~= 0 and now < flash.untilTime then
		win.BackgroundColor3 = Kit.tierColor(potionOf(flash.index).tier):Lerp(FLASH, 0.35)
		win.BackgroundTransparency = 1 - 0.8 * (0.55 + 0.45 * math.sin(now * 7))
	elseif win.BackgroundTransparency ~= 1 then
		win.BackgroundTransparency = 1
	end
end

-- Draws the wheel turned by `rotation`.
local function drawWheel()
	local now = os.clock()
	local shown = model
	local kick = 0
	if phase ~= "idle" then
		-- a peg comes up under the tip from the left and pushes it over
		-- for the last quarter before it slips past; it snaps back at once
		local past = (rotation % WIDTH) / WIDTH
		kick = KICK * (if past > 0.75 then (past - 0.75) / 0.25 else math.max(0, 1 - past / 0.1))
	end
	-- the flat pointer kicks to the right, turned back about its middle
	local pointer = refs.pointer :: GuiObject?
	if pointer then
		pointer.Rotation = -kick
	end
	if shown then
		-- the face turns about the hub (on the origin, facing +Z: clockwise
		-- seen from the front is about -Z); the model's flapper kicks about
		-- its pivot
		shown.face.CFrame = CFrame.Angles(0, 0, -math.rad(rotation)) * shown.faceHome
		local pivot = WheelAsset.pivot
		shown.pointer.CFrame = CFrame.new(pivot)
			* CFrame.Angles(0, 0, math.rad(kick))
			* CFrame.new(-pivot)
			* shown.pointerHome
	end
	-- each half of the flat wheel: from the slice under its first edge,
	-- each slice after it in turn until the half's far edge
	local drawn: { Half } = if shown then {} else halves
	for h, half in drawn do
		local edge = if h == 1 then 0 else 180
		-- the slice covering the half's first edge, and where it starts
		local first = Wheel.under(rotation - edge)
		local start = (first - 1) * WIDTH + rotation
		-- bring `start` to just at or before `edge`
		start = edge - ((edge - start) % 360)
		for k = 1, DISCS do
			local i = (first + k - 2) % N + 1
			local s = start + (k - 1) * WIDTH
			local d = half.discs[k]
			if s < edge + 180 then
				d.Visible = true
				local color = baseColors[i]
				if flash.index == i and now < flash.untilTime then
					local pulse = 0.5 + 0.5 * math.cos((flash.untilTime - now) * 9)
					color = color:Lerp(FLASH, 0.25 + 0.3 * pulse)
				end
				d.BackgroundColor3 = color
				-- the gradient runs along `s` degrees from east, clockwise,
				-- so its showing half covers angles s..s+180 from the top
				half.gradients[k].Rotation = s % 360
			else
				d.Visible = false
			end
		end
	end
	for k, line in dividers do
		line.Rotation = rotation + (k - 1) * WIDTH - 90
	end
	for i, slice in slices do
		local mid = rotation + Wheel.angleOf(i)
		local at = polar(mid, 0.8 * R)
		slice.icon.Position = at
		slice.glow.Position = at
		slice.count.Position = polar(mid + 9, 0.6 * R)
		slice.peg.Position = polar(rotation + (i - 1) * WIDTH, R + RIM * 0.66)
	end
end

---------------------------------------------------------------------------
-- Spins, SPIN and VIP
---------------------------------------------------------------------------
local function spinsLeft(profile: Profile): number
	return Wheel.left(
		profile.wheel,
		Workspace:GetServerTimeNow(),
		profile.passes,
		Upgrades.perks(profile).spins
	)
end

local function fillSide()
	local profile = profileNow
	if not profile then
		return
	end
	local now = Workspace:GetServerTimeNow()
	local left = spinsLeft(profile)
	local allowance = Wheel.allowance(profile.passes, Upgrades.perks(profile).spins)
	refs.spins.Text = if left > 0
		then `<font color="{Kit.hex(GOLD)}">{left}</font> spin{if left == 1 then "" else "s"} left today`
		else "No spins left today"
	refs.reset.Text = if left > 0
		then `{allowance} a day · New spins in {Potions.clock(Wheel.nextDay(now) - now)}`
		else `Come back in {Potions.clock(Wheel.nextDay(now) - now)} for more`
	local ready = left > 0 and phase == "idle"
	refs.ready = ready
	Kit.restyle(refs.spin, refs.spinIcon, if ready then "yolk" else "beige")
	refs.setSpin(ready)
	local vip = profile.passes.vip == true
	refs.vipBuy.Visible = not vip
	-- on a phone only the spins (the line at the floor size would run under
	-- the price; request "Fix all 3", a call)
	local perks = if refs.vipSmall then "2 spins a day" else "x1.2 luck, 2 spins a day"
	refs.vipText.Text = if vip then `Yours: {perks}` else perks
end

local function onSpin()
	local profile = profileNow
	if not profile or phase ~= "idle" or spinsLeft(profile) < 1 then
		return
	end
	phase = "waiting"
	waitStart = os.clock()
	speed = 0
	Sounds.play("whoosh", 1, 0.6)
	Actions.spinWheel()
	fillSide()
end

local function buildSide(sheet: Frame)
	local at = onScreen(925, 120, 1420, 184)
	refs.spins = Kit.word(sheet, SHEET, at.x0, at.y0, at.x1, at.y1, {
		Name = "Spins",
		Text = "",
		RichText = true,
		ZIndex = 4,
	}, 2.4)
	refs.reset = Kit.soft(sheet, SHEET, onScreen(930, 184, 1420, 210), 23, {
		Name = "Reset",
		Text = "",
		TextColor3 = PEACH,
		TextWrapped = false,
	})
	local spinAt = onScreen(920, 218, 1200, 292)
	-- a warm glow behind the Spin button breathes while a spin is ready
	-- (the page's own frame drives it, so page fades leave it be)
	refs.spinGlow = Kit.glow(
		sheet,
		SHEET,
		rect(spinAt.x0 - 46, spinAt.y0 - 40, spinAt.x1 + 46, spinAt.y1 + 40),
		Color3.fromHex("#FFC94A"),
		0.55,
		2
	)
	refs.spinGlow.Name = "SpinGlow"
	refs.spinGlow.BackgroundTransparency = 1
	Motion.skip(refs.spinGlow)
	local button, glyph, setEnabled = Kit.pill(
		sheet,
		SHEET,
		spinAt,
		"Spin",
		"yolk",
		onSpin,
		40,
		"wheel",
		onScreen(966, 235, 1006, 275),
		onScreen(1018, 232, 1160, 278)
	)
	refs.spin, refs.spinIcon, refs.setSpin = button, glyph, setEnabled

	-- the VIP pass
	local V = onScreen(1212, 222, 1640, 290)
	local vip, body = Kit.raised(sheet, SHEET, V, 18, "Vip")
	local function inV(x0: number, y0: number, x1: number, y1: number): Rect
		return onScreen(x0, y0, x1, y1)
	end
	-- its crown is the Robux Shop's (request: "Make the vip crown match the
	-- one in the gamepass menu in the spins menu"): the shop's picture of
	-- it, then its 3D model in that place once the model is in
	-- (Client.StallModels: PassVip)
	local c = inV(1220, 230, 1284, 282)
	local crown = Kit.box(body, V, c.x0, c.y0, c.x1, c.y1, { Name = "Crown", ZIndex = 3 })
	local flat = UI.new("ImageLabel", {
		Name = "RefPassCrown",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Image = TextureIds.RefPassCrown or "",
		ScaleType = Enum.ScaleType.Fit,
		ZIndex = 3,
		Parent = crown,
	}) :: ImageLabel
	StallModels.show(crown, "PassVip", flat)
	-- the pass lifts under the mouse, its crown grows
	Motion.card(vip, nil, { icon = crown })
	local w = inV(1288, 228, 1420, 260)
	Kit.word(body, V, w.x0, w.y0, w.x1, w.y1, {
		Text = "VIP",
		TextColor3 = GOLD,
		ZIndex = 4,
	}, 1.6)
	refs.vipText = Kit.soft(body, V, inV(1288, 259, 1500, 282), 18, {
		Text = "",
		TextWrapped = false,
	})
	local def = Config.PASS_BY_ID.vip
	refs.vipBuy = Kit.pill(
		body,
		V,
		inV(1504, 233, 1628, 279),
		`R$ {Format.grouped(def.robux)}`,
		"green",
		function()
			Actions.buyRobux("pass", "vip")
		end,
		20
	)
	Kit.whenCompact(body, function(small)
		refs.vipSmall = small
		fillSide()
	end)
end

---------------------------------------------------------------------------
-- The prizes
---------------------------------------------------------------------------
local function buildPrizes(sheet: Frame)
	local icon = onScreen(930, 332, 964, 370)
	Kit.icon("potion", sheet, SHEET, icon.x0, icon.y0, icon.x1, icon.y1, CREAM)
	local heading = onScreen(974, 330, 1120, 372)
	Kit.word(
		sheet,
		SHEET,
		heading.x0,
		heading.y0,
		heading.x1,
		heading.y1,
		{ Text = "Prizes", ZIndex = 4 },
		1.8
	)
	local spark = onScreen(1420, 336, 1446, 362)
	Kit.icon("sparkle", sheet, SHEET, spark.x0, spark.y0, spark.x1, spark.y1, Kit.RULE_BRIGHT)
	Kit.soft(sheet, SHEET, onScreen(1452, 336, 1632, 362), 21, {
		Text = "Wheel exclusive",
		TextColor3 = CREAM,
		TextWrapped = false,
	})
	-- strongest first
	local order = {}
	for i = 1, N do
		table.insert(order, i)
	end
	table.sort(order, function(a, b)
		local pa, pb = potionOf(a), potionOf(b)
		if Wheel.chance(a) ~= Wheel.chance(b) then
			return Wheel.chance(a) < Wheel.chance(b)
		end
		return pa.id < pb.id
	end)
	for k, i in order do
		local potion = potionOf(i)
		local column = if k <= 6 then 1 else 2
		local row = (k - 1) % 6
		-- the row in the reference's screen pixels: its left edge and middle
		local x0 = ROW_X[column]
		local yc = ROW_Y0 + row * ROW_PITCH
		local B = onScreen(x0, yc - 26, x0 + ROW_W, yc + 34)
		local function inRow(ax: number, ay: number, bx: number, by: number): Rect
			return onScreen(x0 + ax, yc + ay, x0 + bx, yc + by)
		end
		local holder =
			Kit.box(sheet, SHEET, B.x0, B.y0, B.x1, B.y1, { Name = `Prize{i}`, ZIndex = 3 })
		Kit.glow(holder, B, inRow(-6, -28, 58, 36), Kit.kindColor(potion.kind), 0.35, 3)
		local bottle = Kit.potionIcon(holder, B, inRow(0, -24, 52, 32), potion.kind)
		-- a soft band under the mouse; the bottle grows and turns once
		Motion.row(holder, nil, {
			icon = bottle,
			onEnter = function()
				ShopModels.twirl(bottle)
			end,
		})
		local count = if segment(i).count > 1
			then ` <font color="{Kit.hex(GOLD)}">×{segment(i).count}</font>`
			else ""
		-- its name in its tier's colour, then what it does
		local n = inRow(62, -16, ROW_W - 64, 13)
		local nameLabel = Kit.word(holder, B, n.x0, n.y0, n.x1, n.y1, {
			Text = Kit.shortName(potion) .. count,
			RichText = true,
			TextColor3 = Kit.tierColor(potion.tier),
			ZIndex = 4,
		}, 1.4)
		-- on a phone the floor-sized words outgrow the row: the kind alone
		-- ("Twin Finds", not "Twin Finds Potion"; request "Fix all 3", a call)
		local kind = Config.POTION_KIND_BY_ID[potion.kind]
		local kindName = if kind then kind.name else potion.kind
		Kit.whenCompact(holder, function(small)
			nameLabel.Text = (if small then kindName else Kit.shortName(potion)) .. count
		end)
		Kit.soft(holder, B, inRow(62, 12, ROW_W - 30, 33), 21, {
			Text = Potions.brief(potion),
			TextColor3 = CREAM,
			TextWrapped = false,
		})
		local c = inRow(ROW_W - 72, -16, ROW_W, 13)
		local pct = Kit.word(holder, B, c.x0, c.y0, c.x1, c.y1, {
			Text = Wheel.percent(Wheel.chance(i)),
			TextColor3 = GOLD,
			TextXAlignment = Enum.TextXAlignment.Right,
			ZIndex = 4,
		}, 1.4)
		pct.Name = "Chance"
		if Potions.wheelOnly(potion) then
			local m = inRow(ROW_W - 26, 12, ROW_W - 4, 34)
			local mark = Kit.icon("sparkle", holder, B, m.x0, m.y0, m.x1, m.y1, Kit.RULE_BRIGHT)
			-- on a phone the floor-sized line under the name runs under the
			-- mark: it moves up beside the chance (a call)
			local up = inRow(ROW_W - 100, -12, ROW_W - 78, 10)
			local low, high = mark.Position, Forge.at(B, up.x0, up.y0, up.x1, up.y1)
			Kit.whenCompact(holder, function(small)
				mark.Position = if small then high else low
			end)
		end
	end
end

---------------------------------------------------------------------------
-- What a spin gave
---------------------------------------------------------------------------
local revealToken = 0

-- The prize, in the middle of the screen over a darkened screen (request:
-- "For the wheel rewards, make the reward show at the center over the
-- screen which gets darkened behind it, and no need for bordered boxes in
-- its descriptions"): its bottle in a burst of its light, and under it,
-- on a soft featherbox rather than a box with a border, its tier (and
-- chance, for a rare one), its name, what it does and that it went to
-- your potions. Every prize shows its own bottle model, a Blessing too
-- (request: "the blessing potion roll should show its model, not the cut
-- sprite"). It has a screen of its own over the menu, so the dark covers
-- the sidebar and the coins too; a tap anywhere closes it.
local REVEAL_DIM = 0.3 -- how see-through the dark over the screen is
-- how much larger than drawn below it shows, about the screen's middle
-- (the boxes below are laid out about (836, 464) in reference pixels)
local REVEAL_SIZE = 1.3
local REVEAL_FADE = TweenInfo.new(0.25, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)

local function hideReveal()
	revealToken += 1
	local mine = revealToken
	local screen = refs.revealGui :: ScreenGui?
	if not screen or not screen.Enabled then
		return
	end
	refs.reveal.Visible = false
	TweenService:Create(refs.revealDim, REVEAL_FADE, { BackgroundTransparency = 1 }):Play()
	task.delay(REVEAL_FADE.Time, function()
		if revealToken == mine then
			screen.Enabled = false
		end
	end)
end

local function buildReveal()
	local screen = UI.screen("WheelReveal", 12)
	screen.IgnoreGuiInset = true
	screen.ScreenInsets = Enum.ScreenInsets.None
	screen.Enabled = false
	refs.revealGui = screen
	-- the dark over the whole screen, which closes it when tapped
	local dim = UI.new("TextButton", {
		Name = "Dim",
		Size = UDim2.fromScale(1, 1),
		AutoButtonColor = false,
		BackgroundColor3 = Forge.SHADE_COLOR,
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Text = "",
		ZIndex = 1,
		Parent = screen,
	}) :: TextButton
	dim.Activated:Connect(hideReveal)
	refs.revealDim = dim
	-- a stage of the references' shape in the middle of the screen, so
	-- the prize is laid out in their pixels (1672 x 941)
	local S = Forge.SCREEN
	local stage = UI.new("Frame", {
		Name = "Stage",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		ZIndex = 2,
		Parent = screen,
	}, {
		UI.new("UIAspectRatioConstraint", { AspectRatio = S.x1 / S.y1 }),
	}) :: Frame
	local holder = Kit.box(stage, S, 0, 0, S.x1, S.y1, { Name = "Reveal", ZIndex = 40 })
	refs.reveal = holder
	refs.revealScale = UI.new("UIScale", { Parent = holder })
	local cx, cy = S.x1 / 2, S.y1 / 2
	local function at(x0: number, y0: number, x1: number, y1: number): Rect
		local z = REVEAL_SIZE
		return rect(
			cx + (x0 - cx) * z,
			cy + (y0 - 464) * z,
			cx + (x1 - cx) * z,
			cy + (y1 - 464) * z
		)
	end
	-- a burst of the prize's light round it and a hot core under the bottle
	refs.revealGlow = Kit.glow(holder, S, at(630, 240, 1042, 660), FLASH, 0.9, 41)
	Kit.glow(holder, S, at(716, 318, 956, 558), Color3.fromHex("#FFE9A6"), 0.8, 42)
	Kit.glow(holder, S, at(746, 380, 926, 560), Color3.fromHex("#FFD873"), 1, 42)
	-- what a top prize's ring swells from: round, about the bottle
	local burstAt = at(698, 300, 974, 576)
	refs.revealBurst = Kit.box(holder, S, burstAt.x0, burstAt.y0, burstAt.x1, burstAt.y1, {
		Name = "Burst",
		ZIndex = 42,
	})
	local icon = at(766, 350, 906, 525)
	refs.revealIcon = Kit.potionIcon(holder, S, icon)
	refs.revealIcon.ZIndex = 44
	-- the words on a soft dark featherbox, so they read over the light
	local words = at(566, 528, 1106, 694)
	local shade = Kit.box(holder, S, words.x0, words.y0, words.x1, words.y1, {
		Name = "Words",
		ZIndex = 43,
	})
	Forge.shade(shade, 0.22, 0.55, 0.75)
	local t = at(636, 536, 1036, 572)
	refs.revealTier = Kit.word(holder, S, t.x0, t.y0, t.x1, t.y1, {
		Text = "",
		TextXAlignment = Enum.TextXAlignment.Center,
		ZIndex = 45,
	}, 1.8)
	local n = at(616, 574, 1056, 624)
	refs.revealName = Kit.word(holder, S, n.x0, n.y0, n.x1, n.y1, {
		Text = "",
		RichText = true,
		TextColor3 = CREAM,
		TextXAlignment = Enum.TextXAlignment.Center,
		ZIndex = 45,
	}, 2)
	refs.revealDoes = Kit.soft(holder, S, at(586, 626, 1086, 654), 23 * REVEAL_SIZE, {
		Text = "",
		TextColor3 = CREAM,
		TextXAlignment = Enum.TextXAlignment.Center,
		TextWrapped = false,
		ZIndex = 45,
	})
	local a = at(636, 656, 1036, 684)
	local added = Kit.word(holder, S, a.x0, a.y0, a.x1, a.y1, {
		Text = "Added to Potions",
		TextColor3 = Color3.fromHex("#8EE05A"),
		TextXAlignment = Enum.TextXAlignment.Center,
		ZIndex = 45,
	}, 1.2)
	Forge.textIcon(added, "check", { Color = Color3.fromHex("#8EE05A") })
	holder.Visible = false
	-- leaving the Wheel page closes it
	State.TabChanged:Connect(function(tab)
		if tab ~= "wheel" then
			hideReveal()
		end
	end)
end

-- Whether the prize on `index` is a top prize.
local function isTop(potion: PotionDef, index: number): boolean
	return potion.tier >= TOP.tier or Wheel.chance(index) <= TOP.chance
end

-- A top prize: a ring swells off the card, a second, bigger burst of its
-- colour breaks off it and the wheel behind shakes a little.
local function celebrate(color: Color3)
	local card = refs.reveal :: GuiObject
	local burst = refs.revealBurst :: GuiObject
	Flourish.ring(burst, color, 1000) -- a circle at any size
	Flourish.shake(refs.wheel :: GuiObject, 5, 0.35)
	task.delay(0.25, function()
		if card.Visible then
			Flourish.burst(
				Flourish.point(burst, 0.5, 0.5),
				{ count = 40, scale = 1.1, color = color }
			)
		end
	end)
end

local function reveal(potion: PotionDef, count: number)
	revealToken += 1
	local mine = revealToken
	local rare = Wheel.chance(landing.index) <= TOP.chance
	refs.revealGlow.BackgroundColor3 = if rare then FLASH else Kit.kindColor(potion.kind)
	Kit.potionKind(refs.revealIcon, potion.kind)
	refs.revealIcon.Visible = true
	refs.revealTier.Text = if rare
		then `{Config.POTION_TIERS[potion.tier].id} · {Wheel.percent(Wheel.chance(landing.index))} prize!`
		else Config.POTION_TIERS[potion.tier].id
	refs.revealTier.TextColor3 = Kit.tierColor(potion.tier)
	refs.revealName.Text = if count > 1
		then `{Kit.shortName(potion)} <font color="{Kit.hex(GOLD)}">×{count}</font>`
		else Kit.shortName(potion)
	refs.revealDoes.Text = Potions.describe(potion, if profileNow then profileNow.passes else nil)
	local screen = refs.revealGui :: ScreenGui
	screen.Enabled = true
	refs.revealDim.BackgroundTransparency = 1
	TweenService:Create(refs.revealDim, REVEAL_FADE, { BackgroundTransparency = REVEAL_DIM }):Play()
	refs.reveal.Visible = true
	refs.revealScale.Scale = if rare then 0.4 else 0.6
	TweenService:Create(refs.revealScale, UI.Tweens.pop, { Scale = 1 }):Play()
	Sounds.play("chime")
	if isTop(potion, landing.index) then
		Sounds.play("fanfare")
		celebrate(Kit.tierColor(potion.tier))
	end
	task.delay(if rare then 6 else 3.2, function()
		if revealToken == mine then
			hideReveal()
		end
	end)
end

---------------------------------------------------------------------------
-- Building, refreshing and turning
---------------------------------------------------------------------------
function WheelPage.build(root: Frame)
	pageRoot = root
	local sheet = Kit.sheet(root, SHEET)
	buildWheel(sheet)
	buildSide(sheet)
	buildPrizes(sheet)
	buildReveal()
	Kit.moveTo(sheet, PLACE)
	watchModel()
	drawWheel()
end

function WheelPage.refresh(profile: Profile)
	profileNow = profile
	fillSide()
end

-- The server says where the wheel stops (segment 0: no spin after all).
function WheelPage.spun(index: number, potionId: string, count: number)
	if index < 1 or index > N then
		phase = "idle"
		fillSide()
		return
	end
	local to =
		Wheel.landing(rotation, index, LAND.turns, draws:NextNumber(-LAND.offset, LAND.offset))
	landing = {
		from = rotation,
		to = to,
		start = os.clock(),
		index = index,
		potion = potionId,
		count = count,
	}
	phase = "landing"
	fillSide()
end

-- The wheel stopped on its prize.
local function landed()
	phase = "idle"
	rotation = landing.to % 360
	flash = { index = landing.index, untilTime = os.clock() + 3 }
	stoppedAt = os.clock()
	blinkFor = BULB.blinkFor
	dirty = true
	local potion = Config.POTION_BY_ID[landing.potion]
	if potion then
		local top = isTop(potion, landing.index)
		if top then
			blinkFor += TOP.blink
		end
		if pageRoot and pageRoot.Visible then
			-- sparks fly off the pointer as it settles on the prize (more
			-- for a top prize)
			local wheel = refs.wheel :: Frame
			local tip = Flourish.point(wheel, 0.5, (CY - R + 28 - WR.y0) / WSIZE)
			Flourish.burst(tip, {
				count = if top then 44 else 26,
				scale = if top then 1.1 else 0.8,
				color = Kit.tierColor(potion.tier),
			})
			reveal(potion, landing.count)
		else
			State.Notice:Fire(`Daily Wheel: {Kit.shortName(potion)} ×{landing.count}`)
		end
	end
	fillSide()
end

-- Ticks past a slice edge (not faster than the ear can follow): light
-- and high while the wheel races (`pace`, degrees a second), heavier and
-- lower as it slows onto the prize.
local function tick(pace: number)
	local edge = math.floor(rotation / WIDTH)
	if edge ~= lastSlice then
		lastSlice = edge
		local now = os.clock()
		if now - lastTick > 0.05 then
			lastTick = now
			local slow = 1 - math.clamp(pace / WIND.top, 0, 1)
			Sounds.play("tick", 1.12 - 0.2 * slow + 0.06 * draws:NextNumber(), 0.55 + 0.45 * slow)
		end
	end
end

-- Every frame: the wheel turns while it spins (even with the page shut),
-- and the clocks tick once a second while the page shows.
function WheelPage.frame(root: Frame)
	local now = os.clock()
	local dt = math.min(0.1, now - lastFrame)
	lastFrame = now
	local before = rotation
	if phase == "waiting" then
		speed = math.min(WIND.top, speed + WIND.rise * dt)
		rotation += speed * dt
		if now - waitStart > WAIT_LIMIT then
			phase = "idle"
			fillSide()
		end
		dirty = true
	elseif phase == "landing" then
		local u = math.clamp((now - landing.start) / LAND.time, 0, 1)
		rotation = Wheel.turn(landing.from, landing.to, u, LAND.over, LAND.settle)
		dirty = true
		if u >= 1 then
			landed()
		end
	elseif flash.index ~= 0 then
		dirty = true
		if now > flash.untilTime then
			flash.index = 0
		end
	end
	if not root.Visible then
		return
	end
	-- a spin is ready: the glow behind the button breathes and the wheel
	-- on it turns slowly
	local glow = refs.spinGlow :: Frame
	if refs.ready then
		local breath = 0.5 + 0.5 * math.sin(now * READY_BREATH * 2 * math.pi)
		glow.BackgroundTransparency = READY_GLOW.dim - (READY_GLOW.dim - READY_GLOW.bright) * breath
		local icon = refs.spinIcon :: GuiObject?
		if icon then
			icon.Rotation = (icon.Rotation + READY_TURN * dt) % 360
		end
	else
		glow.BackgroundTransparency = 1
		-- no spin ready: the wheel on the button stands upright, not at
		-- whatever angle it had turned to (request: "the spin icon is
		-- slanted")
		local icon = refs.spinIcon :: GuiObject?
		if icon and icon.Rotation ~= 0 then
			icon.Rotation = 0
		end
	end
	if phase ~= "idle" then
		tick(if dt > 0 then math.abs(rotation - before) / dt else 0)
	end
	if dirty then
		dirty = false
		drawWheel()
	end
	if model then
		drawLights(now)
	end
	local second = math.floor(Workspace:GetServerTimeNow())
	if second ~= shownSecond then
		shownSecond = second
		fillSide()
	end
end

-- Whether the Daily Wheel has a spin for the player now (the tab's "!").
function WheelPage.hasSpin(profile: Profile): boolean
	return spinsLeft(profile) > 0
end

return WheelPage
