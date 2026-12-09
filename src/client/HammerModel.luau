--!strict
-- Hammer models built from parts: a design of its own for every template,
-- plus a visible touch for every mutation. The benches and the menu previews
-- both draw from here. Only Roblox's built-in materials are used; they are
-- physically based (colour, normal, roughness and metalness maps), so the
-- lighting picks up grain, knurling and scratches.
--
-- Hammer space: the origin is the middle of the head, where the handle goes
-- through it. +X runs from the striking face (at x = -faceOffset) to the back
-- of the head (claw, peen, ...), +Z runs down the handle toward the grip, and
-- +Y is sideways. A cylinder part's axis is its own X.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage.Shared
local Config = require(Shared.Config)
local HammerAssets = require(Shared.HammerAssets)
local Signal = require(Shared.Signal)
local Bevel = require(Shared.Bevel)
local Types = require(Shared.Types)
local Hammers = require(Shared.Logic.Hammers)
local Surface = require(script.Parent.Surface)

type HammerData = Types.HammerData
type HammerTemplate = Types.HammerTemplate

-- Gears and orbiting bits: parts that turn about `center`'s X axis.
export type Spinner = {
	center: CFrame,
	speed: number, -- radians per second
	indices: { number }, -- into Built.parts
	locals: { CFrame }, -- each part relative to the centre
}

-- The head's main block, so mutations know where to add bands and stripes.
export type Body = { x0: number, x1: number, hy: number, hz: number }

export type Built = {
	model: Model,
	parts: { BasePart },
	offsets: { CFrame }, -- each part in hammer space
	cframes: { CFrame }, -- scratch for posing
	faceOffset: number, -- origin to striking face, along -X
	radius: number, -- striking face radius
	body: Body,
	core: BasePart, -- carries lights, emitters and trail attachments
	coreOffset: CFrame,
	handleColor: Color3,
	spinners: { Spinner },
	rainbow: { BasePart },
}

export type Preview = {
	built: Built,
	camera: Camera,
	center: Vector3,
	distance: number,
}

-- "whole" is a library part that is both head and handle (one-piece meshes).
type Role = "metal" | "face" | "accent" | "handle" | "whole"

type Look = { material: Enum.Material, color: Color3, transparency: number }

type Builder = {
	R: number, -- face radius
	s: number, -- hammer size
	hr: number, -- handle radius
	preview: boolean,
	model: Model,
	parts: { BasePart },
	offsets: { CFrame },
	roles: { [number]: Role },
	faceOffset: number,
	body: Body,
	core: BasePart?,
	spinners: { Spinner },
	rainbow: { BasePart },
	effects: { Instance },
	worn: { [BasePart]: boolean }, -- already weathered (see weather())
	-- flat outer sides of the bevelled head blocks, for close-up wear
	-- (normal in the part's own space), and the striking face
	skins: { { part: BasePart, normal: Vector3 } },
	strike: { part: BasePart, normal: Vector3 }?,
}

local HammerModel = {}

-- Fires with a template id when its Creator Store model arrives from the
-- server (see Shared.HammerAssets), so anything already built can rebuild.
HammerModel.LibraryChanged = Signal.new() :: Signal.Signal<string>

local library: { [string]: Model } = {}

local function partCount(model: Model): number
	local n = 0
	for _, inst in model:GetDescendants() do
		if inst:IsA("BasePart") then
			n += 1
		end
	end
	return n
end

-- A model is ready once its measurements and all of its parts have arrived.
local function track(child: Instance)
	if not child:IsA("Model") then
		return
	end
	local model = child
	task.spawn(function()
		for _ = 1, 150 do
			if not model.Parent then
				return
			end
			local want = model:GetAttribute("PartCount")
			if
				typeof(want) == "number"
				and typeof(model:GetAttribute("FaceOffset")) == "number"
				and partCount(model) >= want
			then
				library[model.Name] = model
				HammerModel.LibraryChanged:Fire(model.Name)
				return
			end
			task.wait(0.1)
		end
	end)
end

task.spawn(function()
	local folder = ReplicatedStorage:WaitForChild(HammerAssets.FOLDER, 60)
	if not folder then
		return
	end
	for _, child in folder:GetChildren() do
		track(child)
	end
	folder.ChildAdded:Connect(track)
end)

-- Whether a template is drawn with its Creator Store model.
function HammerModel.hasLibrary(templateId: string): boolean
	return library[templateId] ~= nil
end

local HANDLE_ROT = CFrame.Angles(0, math.pi / 2, 0) -- part X -> hammer -Z (handles, rings)
local SIDE_ROT = CFrame.Angles(0, 0, math.pi / 2) -- part X -> hammer +Y (side discs)
-- WedgePart frames: the thin edge points along base +X.
local TAPER = CFrame.fromMatrix(Vector3.zero, Vector3.yAxis, -Vector3.zAxis) -- thins in Z
local TAPER_FLAT = CFrame.fromMatrix(Vector3.zero, Vector3.zAxis, Vector3.yAxis) -- narrows in Y

local SPARKLE = "rbxasset://textures/particles/sparkles_main.dds"
local SMOKE = "rbxasset://textures/particles/smoke_main.dds"

-- Newer materials fall back to older look-alikes on engines without them.
local FALLBACKS: { [string]: string } = {
	Rubber = "Plastic",
	Leather = "Fabric",
	Plaster = "Concrete",
}
local materialCache: { [string]: Enum.Material } = {}

local function materialOf(name: string): Enum.Material
	local cached = materialCache[name]
	if cached then
		return cached
	end
	local ok, item = pcall(function()
		return (Enum.Material :: any)[name]
	end)
	local result: Enum.Material
	if ok and item then
		result = item
	elseif FALLBACKS[name] then
		result = materialOf(FALLBACKS[name])
	else
		result = Enum.Material.Metal
	end
	materialCache[name] = result
	return result
end

local function look(material: string, color: string | Color3, transparency: number?): Look
	return {
		material = materialOf(material),
		color = if typeof(color) == "Color3" then color else Color3.fromHex(color),
		transparency = transparency or 0,
	}
end

local function darken(color: Color3, amount: number): Color3
	return color:Lerp(Color3.new(0, 0, 0), amount)
end

---------------------------------------------------------------------------
-- Part helpers (all positions in hammer space)
---------------------------------------------------------------------------
local function add(b: Builder, p: BasePart, cf: CFrame, l: Look, role: Role?): BasePart
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.Massless = true
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Material = l.material
	p.Color = l.color
	p.Transparency = l.transparency
	p.CastShadow = l.transparency < 0.5 and p.Size.Magnitude > 0.25
	p.CFrame = cf
	p.Parent = b.model
	table.insert(b.parts, p)
	table.insert(b.offsets, cf)
	if role then
		b.roles[#b.parts] = role
	end
	return p
end

local function cylinder(
	b: Builder,
	cf: CFrame,
	length: number,
	radius: number,
	l: Look,
	role: Role?
): BasePart
	local p = Instance.new("Part")
	p.Shape = Enum.PartType.Cylinder
	p.Size = Vector3.new(length, 2 * radius, 2 * radius)
	return add(b, p, cf, l, role)
end

-- A cylinder along the head axis, from x0 to x1.
local function rod(
	b: Builder,
	x0: number,
	x1: number,
	radius: number,
	l: Look,
	role: Role?
): BasePart
	return cylinder(b, CFrame.new((x0 + x1) / 2, 0, 0), math.abs(x1 - x0), radius, l, role)
end

-- A cylinder along the handle, from z0 to z1 (the handle itself, rings, grips).
local function sleeve(
	b: Builder,
	z0: number,
	z1: number,
	radius: number,
	l: Look,
	role: Role?
): BasePart
	return cylinder(
		b,
		CFrame.new(0, 0, (z0 + z1) / 2) * HANDLE_ROT,
		math.abs(z1 - z0),
		radius,
		l,
		role
	)
end

local function box(b: Builder, cf: CFrame, size: Vector3, l: Look, role: Role?): BasePart
	local p = Instance.new("Part")
	p.Size = size
	return add(b, p, cf, l, role)
end

-- Worn metal: edges rubbed back to bare, polished steel, grime on the flats,
-- and a striking face polished by use (see bevelBox() and weather()).
local EDGE_WEAR = 0.4
local FLAT_GRIME = 0.12
local FACE_POLISH = 0.3
local WEARING: { [Enum.Material]: boolean } = {
	[Enum.Material.Metal] = true,
	[Enum.Material.CorrodedMetal] = true,
	[Enum.Material.DiamondPlate] = true,
	[Enum.Material.Foil] = true,
}

-- Rust and grime wear off the edges first, down to bright metal.
local function bare(material: Enum.Material): Enum.Material
	return if material == Enum.Material.CorrodedMetal then Enum.Material.Metal else material
end

local function wornLook(l: Look, amount: number): Look
	return {
		material = bare(l.material),
		color = Bevel.worn(l.color, amount),
		transparency = l.transparency,
	}
end

local function grimyLook(l: Look): Look
	return {
		material = l.material,
		color = Bevel.grimy(l.color, FLAT_GRIME),
		transparency = l.transparency,
	}
end

local function newPiece(piece: Bevel.Piece): BasePart
	local p: BasePart = if piece.className == "WedgePart"
		then Instance.new("WedgePart")
		else Instance.new("Part")
	p.Size = piece.size
	return p
end

-- A box with the edges along its `axis` chamfered by `c` (an octagonal
-- prism): grime on the flats, worn bright on the edges. Returns the core.
-- The (A, B, C) axes of a bevel along `axis`, as in Shared.Bevel.
local BEVEL_AXES: { [string]: { Vector3 } } = {
	X = { Vector3.xAxis, Vector3.yAxis, Vector3.zAxis },
	Y = { Vector3.yAxis, Vector3.zAxis, Vector3.xAxis },
	Z = { Vector3.zAxis, Vector3.xAxis, Vector3.yAxis },
}

-- Notes the outer flat sides of a bevel piece: the core's two sides across
-- B (its sides across C are under the slabs), and a slab's outer face.
local function noteSkin(
	b: Builder,
	part: BasePart,
	piece: Bevel.Piece,
	axis: Bevel.Axis,
	chamfered: boolean
)
	local axes = BEVEL_AXES[axis]
	local B, C = axes[2], axes[3]
	if piece.kind == "core" then
		table.insert(b.skins, { part = part, normal = B })
		table.insert(b.skins, { part = part, normal = -B })
		if not chamfered then
			table.insert(b.skins, { part = part, normal = C })
			table.insert(b.skins, { part = part, normal = -C })
		end
	elseif piece.kind == "slab" then
		local out = if piece.offset.Position:Dot(C) > 0 then C else -C
		table.insert(b.skins, { part = part, normal = out })
	end
end

local function bevelBox(
	b: Builder,
	cf: CFrame,
	size: Vector3,
	axis: Bevel.Axis,
	c: number,
	l: Look,
	role: Role?
): BasePart
	local flat, edge = grimyLook(l), wornLook(l, EDGE_WEAR)
	local core: BasePart? = nil
	local pieces = Bevel.pieces(size, axis, c)
	for _, piece in pieces do
		local part = add(
			b,
			newPiece(piece),
			cf * piece.offset,
			if piece.kind == "edge" then edge else flat,
			role
		)
		b.worn[part] = true
		noteSkin(b, part, piece, axis, #pieces > 1)
		core = core or part
	end
	return core :: BasePart
end

local function ball(b: Builder, position: Vector3, diameter: number, l: Look, role: Role?): BasePart
	local p = Instance.new("Part")
	p.Shape = Enum.PartType.Ball
	p.Size = Vector3.one * diameter
	return add(b, p, CFrame.new(position), l, role)
end

-- A wedge running `length` along base +X to a thin edge, thinning in base Z.
local function taper(
	b: Builder,
	base: CFrame,
	length: number,
	width: number,
	thick: number,
	l: Look,
	role: Role?
): BasePart
	local p = Instance.new("WedgePart")
	p.Size = Vector3.new(width, thick, length)
	return add(b, p, base * CFrame.new(length / 2, 0, 0) * TAPER, l, role)
end

-- A wedge running `length` along base +X to a point, narrowing in base Y
-- (so the taper shows from the front: feathers, shards).
local function blade(
	b: Builder,
	base: CFrame,
	length: number,
	height: number,
	thick: number,
	l: Look,
	role: Role?
): BasePart
	local p = Instance.new("WedgePart")
	p.Size = Vector3.new(thick, height, length)
	return add(b, p, base * CFrame.new(length / 2, 0, 0) * TAPER_FLAT, l, role)
end

-- A flat strip from a to c lying on a surface with the given normal
-- (lightning bolts, cracks, stripes).
local function strip(
	b: Builder,
	a: Vector3,
	c: Vector3,
	width: number,
	depth: number,
	normal: Vector3,
	l: Look,
	role: Role?
): BasePart
	local along = (c - a).Unit
	local out = normal.Unit
	local side = out:Cross(along)
	return box(
		b,
		CFrame.fromMatrix((a + c) / 2, along, side),
		Vector3.new((c - a).Magnitude, width, depth),
		l,
		role
	)
end

-- The handle, with the steel wedge showing in the eye at its top end.
local function handle(b: Builder, z0: number, z1: number, radius: number, l: Look): BasePart
	local p = sleeve(b, z0, z1, radius, l, "handle")
	box(
		b,
		CFrame.new(0, 0, z0 - 0.012),
		Vector3.new(radius * 1.5, 0.05, 0.03),
		look("Metal", "#3C3F44")
	)
	return p
end

-- A gear (or any disc of parts) turning about `center`'s X axis.
local function gear(
	b: Builder,
	center: CFrame,
	radius: number,
	teeth: number,
	thick: number,
	l: Look,
	speed: number
)
	local spinner: Spinner = { center = center, speed = speed, indices = {}, locals = {} }
	local function piece(p: BasePart, localCF: CFrame)
		add(b, p, center * localCF, l, "accent")
		table.insert(spinner.indices, #b.parts)
		table.insert(spinner.locals, localCF)
	end
	local disc = Instance.new("Part")
	disc.Shape = Enum.PartType.Cylinder
	disc.Size = Vector3.new(thick, 2 * radius, 2 * radius)
	piece(disc, CFrame.identity)
	for k = 1, teeth do
		local tooth = Instance.new("Part")
		tooth.Size = Vector3.new(thick, radius * 0.32, radius * 0.3)
		piece(tooth, CFrame.Angles(k * 2 * math.pi / teeth, 0, 0) * CFrame.new(0, radius * 1.05, 0))
	end
	-- the axle doesn't turn
	cylinder(b, center, thick * 1.5, radius * 0.25, look("Metal", darken(l.color, 0.35)))
	table.insert(b.spinners, spinner)
end

---------------------------------------------------------------------------
-- Effects (benches only; viewports don't draw particles or lights)
---------------------------------------------------------------------------
local function effect(b: Builder, className: string, props: { [string]: any }): Instance?
	if b.preview then
		return nil
	end
	local inst = Instance.new(className)
	for key, value in props do
		(inst :: any)[key] = value
	end
	table.insert(b.effects, inst)
	return inst
end

local function glowLight(b: Builder, color: string, range: number, brightness: number)
	effect(b, "PointLight", {
		Color = Color3.fromHex(color),
		Range = range,
		Brightness = brightness,
		Shadows = false,
		Name = "AuraLight",
	})
end

local function particles(b: Builder, props: { [string]: any })
	local defaults: { [string]: any } = {
		Texture = SPARKLE,
		LightEmission = 1,
		LightInfluence = 0,
		Rate = 6,
		Lifetime = NumberRange.new(0.5, 1),
		Speed = NumberRange.new(0.5, 1.5),
		SpreadAngle = Vector2.new(180, 180),
		Size = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.18 * b.s),
			NumberSequenceKeypoint.new(1, 0),
		}),
		Name = "Aura",
	}
	for key, value in props do
		defaults[key] = value
	end
	effect(b, "ParticleEmitter", defaults)
end

---------------------------------------------------------------------------
-- Designs. Every design sets b.faceOffset and b.body; most set b.core.
---------------------------------------------------------------------------
local DESIGNS: { [string]: (b: Builder, t: HammerTemplate) -> () } = {}

-- An old iron workhorse: a heavy octagonal head, dark and pitted, its
-- edges and stepped face worn bright, on a thick plain wooden handle.
DESIGNS.rusty = function(b, t)
	local R, hr = b.R, b.hr
	local iron = look("CorrodedMetal", t.headColor)
	local hy = 0.9 * R
	b.core = bevelBox(
		b,
		CFrame.new(0.15 * R, 0, 0),
		Vector3.new(2.5 * R, 2 * hy, 2 * hy),
		"X",
		0.3 * R,
		iron,
		"metal"
	)
	bevelBox(
		b,
		CFrame.new(-1.275 * R, 0, 0),
		Vector3.new(0.35 * R, 1.64 * hy, 1.64 * hy),
		"X",
		0.24 * R,
		wornLook(iron, FACE_POLISH),
		"face"
	)
	handle(b, -hy - 0.02, 6.6, hr * 1.3, look("Wood", t.handleColor))
	b.faceOffset = 1.45 * R
	b.body = { x0 = -1.1 * R, x1 = 1.4 * R, hy = hy, hz = hy }
end

-- The classic: round face, curved split claw, steel shaft, rubber grip.
DESIGNS.claw = function(b, t)
	local R, hr = b.R, b.hr
	local steel = look("Metal", t.headColor)
	b.core = rod(b, -1.45 * R, -0.95 * R, R, steel, "face")
	rod(b, -1.5 * R, -1.45 * R, 0.86 * R, steel, "face")
	rod(b, -0.95 * R, -0.5 * R, 0.62 * R, steel, "metal")
	rod(b, -0.55 * R, -0.45 * R, 0.7 * R, steel, "metal")
	box(b, CFrame.identity, Vector3.new(1.0 * R, 0.95 * R, 1.15 * R), steel, "metal")
	for _, side in { -1, 1 } do
		local root = CFrame.new(0.5 * R, side * 0.24 * R, 0)
			* CFrame.Angles(0, 0, side * math.rad(7))
		local first = root * CFrame.Angles(0, -math.rad(12), 0)
		box(
			b,
			first * CFrame.new(0.45 * R, 0, 0),
			Vector3.new(0.9 * R, 0.38 * R, 0.62 * R),
			steel,
			"metal"
		)
		local second = first * CFrame.new(0.9 * R, 0, 0) * CFrame.Angles(0, -math.rad(26), 0)
		box(
			b,
			second * CFrame.new(0.3 * R, 0, 0),
			Vector3.new(0.62 * R, 0.32 * R, 0.5 * R),
			steel,
			"metal"
		)
		local tip = second * CFrame.new(0.6 * R, 0, 0) * CFrame.Angles(0, -math.rad(22), 0)
		taper(b, tip, 0.7 * R, 0.3 * R, 0.46 * R, steel, "metal")
	end
	handle(b, -0.6 * R, 2.6, hr * 0.85, look("Metal", "#9AA1A8"))
	local rubber = look("Rubber", t.handleColor)
	sleeve(b, 2.6, 6.5, hr * 1.25, rubber, "handle")
	for _, z in { 3.2, 3.9, 4.6, 5.3 } do
		sleeve(b, z, z + 0.08, hr * 1.33, rubber)
	end
	sleeve(b, 6.5, 6.75, hr * 1.45, rubber)
	b.faceOffset = 1.5 * R
	b.body = { x0 = -0.5 * R, x1 = 0.5 * R, hy = 0.475 * R, hz = 0.575 * R }
end

-- A two-tone rubber mallet: black striking side, white non-marring side.
DESIGNS.mallet = function(b, t)
	local R, hr = b.R, b.hr
	local black = look("Rubber", t.headColor)
	local white = look("Rubber", "#E1E1DC")
	b.core = rod(b, -1.3 * R, 0.75 * R, R, black, "face")
	rod(b, 0.75 * R, 1.3 * R, R * 1.005, white, "metal")
	rod(b, -1.38 * R, -1.3 * R, 0.9 * R, black, "face")
	rod(b, 1.3 * R, 1.38 * R, 0.9 * R, white)
	handle(b, -1.02 * R, 6.7, hr * 1.1, look("Wood", t.handleColor))
	sleeve(b, 6.35, 6.8, hr * 1.28, look("Rubber", "#1A1A1A"))
	b.faceOffset = 1.38 * R
	b.body = { x0 = -1.3 * R, x1 = 1.3 * R, hy = R, hz = R }
end

-- A machinist's ball-peen: bright face, round peen, hickory handle.
DESIGNS.peen = function(b, t)
	local R, hr = b.R, b.hr
	local steel = look("Metal", t.headColor)
	b.core = rod(b, -1.35 * R, -0.9 * R, R, steel, "face")
	rod(b, -1.4 * R, -1.35 * R, 0.86 * R, steel, "face")
	rod(b, -0.9 * R, -0.45 * R, 0.6 * R, steel, "metal")
	box(b, CFrame.identity, Vector3.new(0.96 * R, 0.9 * R, 1.05 * R), steel, "metal")
	rod(b, 0.45 * R, 0.95 * R, 0.42 * R, steel, "metal")
	ball(b, Vector3.new(1.3 * R, 0, 0), 1.3 * R, steel, "metal")
	local hickory = look("Wood", t.handleColor)
	handle(b, -0.56 * R, 6.6, hr, hickory)
	sleeve(b, 4.3, 6.3, hr * 1.15, hickory)
	sleeve(b, 0.53 * R, 0.53 * R + 0.25, hr * 1.12, look("Plastic", "#141414"))
	b.faceOffset = 1.4 * R
	b.body = { x0 = -0.48 * R, x1 = 0.48 * R, hy = 0.45 * R, hz = 0.525 * R }
end

-- A sledge: chamfered square head and a long hickory handle with a
-- rubber overstrike guard.
DESIGNS.sledge = function(b, t)
	local R, hr = b.R, b.hr
	local steel = look("Metal", t.headColor)
	local len = 3.5 * R
	b.core =
		bevelBox(b, CFrame.identity, Vector3.new(len, 2 * R, 2 * R), "X", 0.22 * R, steel, "metal")
	local faceSteel = wornLook(steel, FACE_POLISH)
	for _, sx in { -1, 1 } do
		bevelBox(
			b,
			CFrame.new(sx * (len / 2 + 0.03 * R), 0, 0),
			Vector3.new(0.06 * R, 1.8 * R, 1.8 * R),
			"X",
			0.2 * R,
			faceSteel,
			"face"
		)
	end
	local hickory = look("Wood", t.handleColor)
	handle(b, -1.02 * R, 8.8, hr * 1.25, hickory)
	sleeve(b, R, R + 0.7, hr * 1.45, look("Rubber", "#151515"))
	sleeve(b, 7.4, 8.8, hr * 1.4, hickory)
	b.faceOffset = len / 2 + 0.06 * R
	b.body = { x0 = -len / 2, x1 = len / 2, hy = R, hz = R }
end

-- A red framing hammer: milled face, straight rip claw, overmoulded grip.
DESIGNS.framer = function(b, t)
	local R, hr = b.R, b.hr
	local paint = look("Metal", t.headColor)
	local bright = look("Metal", "#C3C8CD")
	b.core = rod(b, -1.5 * R, -1.05 * R, R, bright, "face")
	rod(b, -1.55 * R, -1.5 * R, 0.86 * R, bright, "face")
	rod(b, -1.05 * R, -0.5 * R, 0.6 * R, paint, "metal")
	box(b, CFrame.identity, Vector3.new(1.1 * R, 1.0 * R, 1.2 * R), paint, "metal")
	local pocket = look("Metal", darken(Color3.fromHex(t.headColor), 0.45))
	for _, side in { -1, 1 } do
		box(b, CFrame.new(0, side * 0.505 * R, 0), Vector3.new(0.55 * R, 0.02, 0.6 * R), pocket)
		local root = CFrame.new(0.55 * R, side * 0.25 * R, 0)
			* CFrame.Angles(0, 0, side * math.rad(5))
		box(
			b,
			root * CFrame.new(0.75 * R, 0, 0),
			Vector3.new(1.5 * R, 0.36 * R, 0.55 * R),
			paint,
			"metal"
		)
		taper(b, root * CFrame.new(1.5 * R, 0, 0), 0.7 * R, 0.34 * R, 0.55 * R, bright, "metal")
	end
	-- the magnetic nail-starter slot on top
	box(
		b,
		CFrame.new(0, 0, -0.605 * R),
		Vector3.new(0.7 * R, 0.08 * R, 0.02),
		look("Metal", "#111111")
	)
	handle(b, -0.62 * R, 2.2, hr * 0.95, look("Plastic", "#1C1C1C"))
	local grip = look("Rubber", t.handleColor)
	sleeve(b, 2.2, 6.6, hr * 1.3, grip, "handle")
	for _, z in { 3.0, 3.7, 4.4, 5.1, 5.8 } do
		sleeve(b, z, z + 0.07, hr * 1.36, grip)
	end
	local accent = look("Plastic", t.headColor)
	sleeve(b, 2.2, 2.32, hr * 1.38, accent, "accent")
	sleeve(b, 6.5, 6.62, hr * 1.38, accent, "accent")
	b.faceOffset = 1.55 * R
	b.body = { x0 = -0.55 * R, x1 = 0.55 * R, hy = 0.5 * R, hz = 0.6 * R }
end

-- A storm maul: dark steel block, blue bands, glowing lightning runes and
-- storm-glass orbs.
DESIGNS.thunder = function(b, t)
	local R, hr = b.R, b.hr
	local dark = look("Metal", "#2B3140")
	local blue = look("Metal", t.headColor)
	local rune = look("Neon", "#8FB3FF")
	local hy, hz = 0.95 * R, 1.05 * R
	b.core = box(b, CFrame.identity, Vector3.new(3.1 * R, 2 * hy, 2 * hz), dark, "metal")
	for _, sx in { -1, 1 } do
		box(
			b,
			CFrame.new(sx * 1.38 * R, 0, 0),
			Vector3.new(0.24 * R, 2 * hy + 0.14 * R, 2 * hz + 0.14 * R),
			blue,
			"accent"
		)
		box(
			b,
			CFrame.new(sx * 1.585 * R, 0, 0),
			Vector3.new(0.07 * R, 1.6 * R, 1.8 * R),
			look("Metal", "#9AA3AD"),
			"face"
		)
	end
	-- a lightning bolt across the top and the bottom faces
	local bolt = {
		Vector3.new(-1.05 * R, 0.5 * R, 0),
		Vector3.new(-0.15 * R, -0.08 * R, 0),
		Vector3.new(0.18 * R, 0.24 * R, 0),
		Vector3.new(1.05 * R, -0.5 * R, 0),
	}
	for _, sz in { -1, 1 } do
		local z = sz * (hz + 0.012)
		for i = 1, #bolt - 1 do
			local a = bolt[i] + Vector3.new(0, 0, z)
			local c = bolt[i + 1] + Vector3.new(0, 0, z)
			strip(b, a, c, 0.12 * R, 0.025, Vector3.zAxis * sz, rune, "accent")
		end
	end
	for _, side in { -1, 1 } do
		ball(b, Vector3.new(0, side * hy, 0), 0.5 * R, look("Glass", "#6FA0FF", 0.15), "accent")
	end
	local wrap = look("Leather", t.handleColor)
	handle(b, -hz - 0.02, 6.8, hr * 1.15, wrap)
	local silver = look("Metal", "#C0C6CE")
	for _, z in { hz + 0.15, 3.0, 6.7 } do
		sleeve(b, z, z + 0.14, hr * 1.32, silver)
	end
	box(b, CFrame.new(0, 0, 6.95), Vector3.new(0.5, 0.5, 0.34), silver)
	b.faceOffset = 1.62 * R
	b.body = { x0 = -1.55 * R, x1 = 1.55 * R, hy = hy, hz = hz }
end

-- Ice and feathers: a crystal head with a cold light inside, swept wings,
-- a marble handle.
DESIGNS.feather = function(b, t)
	local R, hr = b.R, b.hr
	local silver = look("Metal", "#E9EEF5")
	b.core = rod(b, -1.35 * R, -0.95 * R, R, silver, "face")
	rod(b, -1.4 * R, -1.35 * R, 0.86 * R, silver, "face")
	rod(b, -0.98 * R, -0.88 * R, 0.76 * R, silver, "metal")
	rod(b, -0.9 * R, 0.7 * R, 0.68 * R, look("Ice", t.headColor, 0.08), "metal")
	rod(b, -0.7 * R, 0.5 * R, 0.4 * R, look("Neon", "#BFE3FF", 0.35))
	rod(b, 0.7 * R, 1.0 * R, 0.5 * R, silver, "metal")
	taper(b, CFrame.new(1.0 * R, 0, 0), 0.55 * R, 0.62 * R, 0.62 * R, silver, "metal")
	local plume = look("Glass", "#EEF6FF", 0.2)
	for _, side in { -1, 1 } do
		for i, length in { 1.75 * R, 1.45 * R, 1.15 * R } do
			local base = CFrame.new((-0.35 + 0.3 * i) * R, side * 0.6 * R, 0)
				* CFrame.Angles(0, 0, side * math.rad(28 + 20 * i))
			if side < 0 then
				base *= CFrame.Angles(math.pi, 0, 0) -- mirror the straight edge
			end
			blade(b, base, length, 0.42 * R, 0.07 * R, plume, "accent")
		end
	end
	local marble = look("Marble", t.handleColor)
	handle(b, -0.7 * R, 6.5, hr * 0.9, marble)
	for _, z in { 0.75 * R, 2.8, 6.45 } do
		sleeve(b, z, z + 0.12, hr * 1.15, silver)
	end
	ball(b, Vector3.new(0, 0, 6.72), 0.46, look("Ice", "#DDEEFF", 0.05))
	b.faceOffset = 1.4 * R
	b.body = { x0 = -0.9 * R, x1 = 0.7 * R, hy = 0.68 * R, hz = 0.68 * R }
end

-- A giant judge's gavel: mahogany barrel, gold bands and caps, turned handle.
DESIGNS.titan = function(b, t)
	local R, hr = b.R, b.hr
	local gold = look("Foil", t.headColor)
	local deep = look("Foil", "#A8812A")
	local mahogany = look("Wood", "#4A2412")
	b.core = rod(b, -0.95 * R, 0.95 * R, 1.12 * R, mahogany, "accent")
	for _, sx in { -1, 1 } do
		rod(b, sx * 0.95 * R, sx * 1.08 * R, 1.2 * R, gold, "metal")
		rod(b, sx * 1.08 * R, sx * 1.6 * R, R, gold, "face")
		rod(b, sx * 1.3 * R, sx * 1.36 * R, 1.03 * R, deep, "metal")
		rod(b, sx * 1.6 * R, sx * 1.65 * R, 0.9 * R, gold, "face")
		ball(b, Vector3.new(sx * 0.5 * R, 0, -1.1 * R), 0.22 * R, gold, "metal")
	end
	local wood = look("Wood", t.handleColor)
	handle(b, -1.14 * R, 6.4, hr * 1.05, wood)
	for _, z in { 1.6 * R, 2.6, 4.0 } do
		sleeve(b, z, z + 0.14, hr * 1.35, wood)
	end
	sleeve(b, 1.12 * R, 1.12 * R + 0.3, hr * 1.25, gold, "metal")
	sleeve(b, 6.28, 6.4, hr * 1.3, gold, "metal")
	ball(b, Vector3.new(0, 0, 6.6), hr * 3.2, wood)
	b.faceOffset = 1.65 * R
	b.body = { x0 = -0.95 * R, x1 = 0.95 * R, hy = 1.12 * R, hz = 1.12 * R }
end

-- Brass and copper with turning gears, a ticking gauge and a steam valve.
DESIGNS.clockwork = function(b, t)
	local R, hr = b.R, b.hr
	local brass = look("Metal", "#C9A227")
	local copper = look("Metal", t.headColor)
	b.core = rod(b, -1.45 * R, -1.0 * R, R, brass, "face")
	rod(b, -1.5 * R, -1.45 * R, 0.86 * R, brass, "face")
	rod(b, -1.0 * R, -0.6 * R, 0.65 * R, copper, "metal")
	local hy, hz = 0.5 * R, 0.625 * R
	box(b, CFrame.identity, Vector3.new(1.3 * R, 2 * hy, 2 * hz), copper, "metal")
	for _, sx in { -1, 1 } do
		for _, sy in { -1, 1 } do
			ball(b, Vector3.new(sx * 0.52 * R, sy * 0.38 * R, -hz), 0.12 * R, brass, "metal")
		end
	end
	for _, side in { -1, 1 } do
		gear(
			b,
			CFrame.new(0, side * (hy + 0.06 * R), 0) * SIDE_ROT,
			0.45 * R,
			8,
			0.1 * R,
			brass,
			side * 1.4
		)
	end
	-- a pressure gauge on top, its needle ticking round
	local gauge = CFrame.new(0.36 * R, 0, -hz - 0.03 * R) * HANDLE_ROT
	cylinder(b, gauge * CFrame.new(-0.02 * R, 0, 0), 0.05 * R, 0.25 * R, brass, "metal")
	cylinder(b, gauge, 0.06 * R, 0.2 * R, look("Plastic", "#F3EBD8"))
	local needle: Spinner = { center = gauge, speed = 0.9, indices = {}, locals = {} }
	local needleLocal = CFrame.new(0.04 * R, 0.07 * R, 0)
	box(b, gauge * needleLocal, Vector3.new(0.012, 0.15 * R, 0.025 * R), look("Metal", "#1A1A1A"))
	table.insert(needle.indices, #b.parts)
	table.insert(needle.locals, needleLocal)
	table.insert(b.spinners, needle)
	gear(
		b,
		CFrame.new(-0.36 * R, 0, -hz - 0.03 * R) * HANDLE_ROT,
		0.17 * R,
		6,
		0.05 * R,
		brass,
		-2.6
	)
	rod(b, 0.65 * R, 1.05 * R, 0.3 * R, copper, "metal")
	local valve = ball(b, Vector3.new(1.15 * R, 0, 0), 0.42 * R, brass, "metal")
	local wood = look("Wood", t.handleColor)
	handle(b, -hz - 0.04 * R, 6.6, hr, wood)
	for _, z in { hz + 0.2, 2.4, 4.4, 6.45 } do
		sleeve(b, z, z + 0.12, hr * 1.2, brass, "metal")
	end
	if not b.preview then
		local steam = Instance.new("ParticleEmitter")
		steam.Name = "Steam"
		steam.Texture = SMOKE
		steam.Rate = 1.5
		steam.Lifetime = NumberRange.new(0.8, 1.3)
		steam.Speed = NumberRange.new(1, 2)
		steam.SpreadAngle = Vector2.new(15, 15)
		steam.EmissionDirection = Enum.NormalId.Right
		steam.LightInfluence = 1
		steam.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.55),
			NumberSequenceKeypoint.new(1, 1),
		})
		steam.Size = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.2 * b.s),
			NumberSequenceKeypoint.new(1, 0.9 * b.s),
		})
		steam.Parent = valve
	end
	b.faceOffset = 1.5 * R
	b.body = { x0 = -0.65 * R, x1 = 0.65 * R, hy = hy, hz = hz }
end

-- A caged star: meteoric-iron frame, a burning core, two little moons.
DESIGNS.starforged = function(b, t)
	local R, hr = b.R, b.hr
	local iron = look("Metal", "#2A2433")
	local gold = look("Metal", "#E8C05A")
	rod(b, -1.5 * R, -1.1 * R, R, iron, "face")
	rod(b, -1.55 * R, -1.5 * R, 0.88 * R, iron, "face")
	rod(b, -1.15 * R, -1.1 * R, 1.03 * R, gold, "accent")
	rod(b, 1.1 * R, 1.35 * R, 0.85 * R, iron, "metal")
	rod(b, 1.1 * R, 1.15 * R, 0.88 * R, gold, "accent")
	local bar = 0.62 * R
	for _, sy in { -1, 1 } do
		for _, sz in { -1, 1 } do
			box(
				b,
				CFrame.new(0, sy * bar, sz * bar),
				Vector3.new(2.2 * R, 0.22 * R, 0.22 * R),
				iron,
				"metal"
			)
		end
	end
	box(b, CFrame.new(0, 0, bar), Vector3.new(0.4 * R, 2 * bar, 0.22 * R), iron, "metal")
	b.core = ball(b, Vector3.zero, 1.15 * R, look("Neon", t.headColor))
	local moons: Spinner = { center = CFrame.identity, speed = 1.8, indices = {}, locals = {} }
	for _, angle in { 0.4, 0.4 + math.pi } do
		local localCF = CFrame.Angles(angle, 0, 0) * CFrame.new(0, 1.08 * R, 0)
		ball(b, localCF.Position, 0.16 * R, look("Neon", "#FFFFFF"))
		table.insert(moons.indices, #b.parts)
		table.insert(moons.locals, localCF)
	end
	table.insert(b.spinners, moons)
	local spike = CFrame.new(1.35 * R, 0, 0)
	taper(b, spike, 0.8 * R, 0.5 * R, 0.5 * R, gold, "accent")
	taper(b, spike * CFrame.Angles(math.pi / 2, 0, 0), 0.8 * R, 0.5 * R, 0.5 * R, gold, "accent")
	local purple = look("Metal", t.handleColor)
	sleeve(b, bar, 6.7, hr, purple, "handle")
	for z = 1.4, 6.3, 1.2 do
		sleeve(b, z, z + 0.08, hr * 1.12, gold, "accent")
	end
	ball(b, Vector3.new(0, 0, 6.86), 0.42, look("Neon", t.headColor))
	b.faceOffset = 1.55 * R
	b.body = { x0 = -1.1 * R, x1 = 1.1 * R, hy = bar + 0.11 * R, hz = bar + 0.11 * R }
end

-- Obsidian shards around a violet core, a neon ring round the face.
DESIGNS.void = function(b, t)
	local R, hr = b.R, b.hr
	local obsidian = look("Glass", "#120A1C")
	local shard = look("Glass", t.headColor, 0.12)
	rod(b, -1.5 * R, -1.15 * R, R, obsidian, "face")
	rod(b, -1.18 * R, -1.12 * R, 1.02 * R, look("Neon", "#9B4DFF"), "accent")
	local hy, hz = 0.475 * R, 0.525 * R
	b.core =
		box(b, CFrame.new(-0.125 * R, 0, 0), Vector3.new(2.05 * R, 2 * hy, 2 * hz), shard, "metal")
	box(
		b,
		CFrame.new(-0.125 * R, 0, 0),
		Vector3.new(1.7 * R, 1.5 * hy, 1.5 * hz),
		look("Neon", "#8A2BE2", 0.25)
	)
	taper(b, CFrame.new(0.9 * R, 0, 0), 1.0 * R, 0.55 * R, 0.6 * R, shard, "metal")
	local shards = {
		{ x = 0.2, y = 0.45, angle = 70, length = 0.95 },
		{ x = -0.55, y = 0.4, angle = 112, length = 0.65 },
		{ x = 0.62, y = 0.38, angle = 38, length = 0.85 },
	}
	for _, side in { -1, 1 } do
		for _, s in shards do
			local base = CFrame.new(s.x * R, side * s.y * R, 0)
				* CFrame.Angles(0, 0, side * math.rad(s.angle))
			if side < 0 then
				base *= CFrame.Angles(math.pi, 0, 0)
			end
			blade(b, base, s.length * R, 0.42 * R, 0.34 * R, shard, "metal")
		end
	end
	handle(b, -hz - 0.03 * R, 6.6, hr, look("Basalt", t.handleColor))
	for _, z in { 1.5, 3.5, 5.5 } do
		sleeve(b, z, z + 0.05, hr * 1.12, look("Neon", "#9B4DFF"), "accent")
	end
	taper(b, CFrame.new(0, 0, 6.55) * CFrame.Angles(0, -math.pi / 2, 0), 0.6, 0.36, 0.36, shard)
	b.faceOffset = 1.5 * R
	b.body = { x0 = -1.15 * R, x1 = 0.9 * R, hy = hy, hz = hz }
end

-- Anything without a design of its own: a plain hammer in its colours.
local function generic(b: Builder, t: HammerTemplate)
	local R, hr = b.R, b.hr
	local head = look(t.headMaterial, t.headColor)
	b.core = rod(b, -1.35 * R, -0.9 * R, R, head, "face")
	rod(b, -0.9 * R, -0.45 * R, 0.62 * R, head, "metal")
	box(b, CFrame.identity, Vector3.new(0.96 * R, 0.9 * R, 1.05 * R), head, "metal")
	rod(b, 0.45 * R, 1.1 * R, 0.55 * R, head, "metal")
	handle(b, -0.56 * R, 6.6, hr, look("Wood", t.handleColor))
	b.faceOffset = 1.35 * R
	b.body = { x0 = -0.48 * R, x1 = 0.48 * R, hy = 0.45 * R, hz = 0.525 * R }
end

---------------------------------------------------------------------------
-- Auras: a template's particles and light, for its own design and for its
-- library model alike.
---------------------------------------------------------------------------
local AURAS: { [string]: (b: Builder) -> () } = {}

-- Crackling blue sparks and a storm-blue glow.
AURAS.thunder = function(b)
	particles(b, {
		Color = ColorSequence.new(Color3.fromHex("#9CC2FF")),
		Rate = 10,
		Lifetime = NumberRange.new(0.08, 0.2),
		Speed = NumberRange.new(2, 5),
	})
	glowLight(b, "#6F9BFF", 7, 0.9)
end

-- Drifting frost and a cold light.
AURAS.feather = function(b)
	particles(b, {
		Color = ColorSequence.new(Color3.fromHex("#E6F4FF")),
		Rate = 4,
		Lifetime = NumberRange.new(1, 1.6),
		Speed = NumberRange.new(0.2, 0.6),
		LightEmission = 0.6,
	})
	glowLight(b, "#BFE3FF", 6, 0.6)
end

-- A slow drift of golden motes.
AURAS.titan = function(b)
	particles(b, {
		Color = ColorSequence.new(Color3.fromHex("#FFE7A0")),
		Rate = 3,
		Lifetime = NumberRange.new(0.4, 0.7),
		Speed = NumberRange.new(0, 0.2),
	})
end

-- Starlight sparkles and a warm glow.
AURAS.starforged = function(b)
	particles(b, {
		Color = ColorSequence.new(Color3.fromHex("#FFF3B0"), Color3.fromHex("#B99CFF")),
		Rate = 9,
		Lifetime = NumberRange.new(0.6, 1.2),
		Speed = NumberRange.new(0.6, 1.6),
	})
	glowLight(b, "#FFE9A8", 10, 1.6)
end

-- Violet wisps that hang in the air, and a violet glow.
AURAS.void = function(b)
	particles(b, {
		Color = ColorSequence.new(Color3.fromHex("#B07CFF"), Color3.fromHex("#2A0A4A")),
		Rate = 8,
		Lifetime = NumberRange.new(0.7, 1.2),
		Speed = NumberRange.new(0.2, 0.6),
		Drag = 1.5,
		LightEmission = 0.7,
	})
	glowLight(b, "#9B4DFF", 9, 1.3)
end

---------------------------------------------------------------------------
-- Mutations
---------------------------------------------------------------------------
local function recolor(b: Builder, roles: { Role }, l: Look)
	for i, part in b.parts do
		local role = b.roles[i]
		if role and table.find(roles, role) then
			part.Material = l.material
			part.Color = l.color
			part.Transparency = l.transparency
			-- a library mesh's own texture would hide the new colour
			if part:IsA("MeshPart") then
				part.TextureID = ""
			end
			for _, child in part:GetChildren() do
				if child:IsA("SurfaceAppearance") then
					child:Destroy()
				elseif child:IsA("SpecialMesh") then
					child.TextureId = ""
				end
			end
		end
	end
end

local function hasRole(b: Builder, role: Role): boolean
	for _, r in b.roles do
		if r == role then
			return true
		end
	end
	return false
end

local MUTATIONS: { [string]: (b: Builder) -> () } = {}

-- Iron collars bolted round the head.
MUTATIONS.heavy = function(b)
	local body, R = b.body, b.R
	local iron = look("Metal", "#3A3F46")
	local span = body.x1 - body.x0
	local xs = if span > 0.8 * R
		then { body.x0 + 0.14 * R, body.x1 - 0.14 * R }
		else { (body.x0 + body.x1) / 2 }
	for _, x in xs do
		box(
			b,
			CFrame.new(x, 0, 0),
			Vector3.new(0.16 * R, 2 * body.hy + 0.1 * R, 2 * body.hz + 0.1 * R),
			iron
		)
		for _, sy in { -1, 1 } do
			ball(b, Vector3.new(x, sy * body.hy * 0.6, -body.hz - 0.05 * R), 0.1 * R, iron)
		end
	end
end

-- Racing stripes, and a wind trail as it swings.
MUTATIONS.swift = function(b)
	local body, R = b.body, b.R
	local stripe = look("Plastic", "#7FD3FF")
	for _, side in { -1, 1 } do
		box(
			b,
			CFrame.new((body.x0 + body.x1) / 2, side * (body.hy + 0.012), -0.18 * R),
			Vector3.new((body.x1 - body.x0) * 0.85, 0.02, 0.1 * R),
			stripe,
			"accent"
		)
	end
end

-- Copper coils round the neck of the handle; sparks crackle off the head.
MUTATIONS.charged = function(b)
	local copper = look("Metal", "#C87533")
	local z0 = b.body.hz + 0.25
	for i = 0, 3 do
		sleeve(b, z0 + i * 0.13, z0 + i * 0.13 + 0.07, b.hr * 1.38, copper)
	end
	particles(b, {
		Color = ColorSequence.new(Color3.fromHex("#FFE066")),
		Rate = 14,
		Lifetime = NumberRange.new(0.06, 0.16),
		Speed = NumberRange.new(3, 7),
		Name = "ChargedSparks",
	})
	glowLight(b, "#FFE066", 6, 0.8)
end

-- A stitched leather grip.
MUTATIONS.steady = function(b)
	sleeve(b, 3.6, 6.3, b.hr * 1.26, look("Leather", "#7A4A2A"), "handle")
	for _, z in { 3.68, 6.2 } do
		sleeve(b, z, z + 0.03, b.hr * 1.3, look("Fabric", "#E8D8B0"))
	end
end

-- Gold-plated head, glinting.
MUTATIONS.golden = function(b)
	recolor(b, { "metal", "face", "whole" }, look("Metal", "#FFC93C"))
	particles(b, {
		Color = ColorSequence.new(Color3.fromHex("#FFE9A0")),
		Rate = 4,
		Lifetime = NumberRange.new(0.25, 0.5),
		Speed = NumberRange.new(0, 0.3),
		Name = "Glints",
	})
end

-- Cracks glowing with heat inside; embers drift off.
MUTATIONS.titanic = function(b)
	local body, R = b.body, b.R
	local ember = look("Neon", "#FF8A5B")
	local z = -body.hz - 0.012
	local mid = (body.x0 + body.x1) / 2
	strip(
		b,
		Vector3.new(mid - 0.4 * R, 0.3 * body.hy, z),
		Vector3.new(mid, -0.1 * body.hy, z),
		0.05 * R,
		0.02,
		-Vector3.zAxis,
		ember
	)
	strip(
		b,
		Vector3.new(mid, -0.1 * body.hy, z),
		Vector3.new(mid + 0.35 * R, 0.25 * body.hy, z),
		0.04 * R,
		0.02,
		-Vector3.zAxis,
		ember
	)
	particles(b, {
		Color = ColorSequence.new(Color3.fromHex("#FFB15B"), Color3.fromHex("#FF4A1C")),
		Rate = 6,
		Lifetime = NumberRange.new(0.8, 1.4),
		Speed = NumberRange.new(0.5, 1.5),
		Acceleration = Vector3.new(0, 2, 0),
		Name = "Embers",
	})
	glowLight(b, "#FF8A4A", 6, 0.7)
end

-- A red-hot striking face, smoking.
MUTATIONS.overclocked = function(b)
	if not hasRole(b, "face") then
		-- a one-piece library head: a glowing plate on its striking face
		rod(
			b,
			-b.faceOffset - 0.03,
			-b.faceOffset + 0.04,
			b.R * 0.85,
			look("Neon", "#FF5A2A"),
			"face"
		)
	end
	recolor(b, { "face" }, look("Neon", "#FF5A2A"))
	particles(b, {
		Texture = SMOKE,
		Color = ColorSequence.new(Color3.fromHex("#5A4A48")),
		LightEmission = 0,
		LightInfluence = 1,
		Rate = 3,
		Lifetime = NumberRange.new(0.8, 1.4),
		Speed = NumberRange.new(0.6, 1.2),
		Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.6),
			NumberSequenceKeypoint.new(1, 1),
		}),
		Size = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.3 * b.s),
			NumberSequenceKeypoint.new(1, 1 * b.s),
		}),
		Name = "Heat",
	})
	glowLight(b, "#FF6A3A", 7, 1.1)
end

-- Rainbow trim that keeps shifting hue.
MUTATIONS.prismatic = function(b)
	local body = b.body
	local band = box(
		b,
		CFrame.new((body.x0 + body.x1) / 2, 0, 0),
		Vector3.new(0.12 * b.R, 2 * body.hy + 0.06 * b.R, 2 * body.hz + 0.06 * b.R),
		look("Neon", "#9DFFF0"),
		"accent"
	)
	table.insert(b.rainbow, band)
	for i, part in b.parts do
		if b.roles[i] == "accent" and part ~= band then
			table.insert(b.rainbow, part)
		end
	end
	particles(b, {
		Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, Color3.fromHex("#FF5B5B")),
			ColorSequenceKeypoint.new(0.33, Color3.fromHex("#FFE05B")),
			ColorSequenceKeypoint.new(0.66, Color3.fromHex("#5BFF9D")),
			ColorSequenceKeypoint.new(1, Color3.fromHex("#5B8CFF")),
		}),
		Rate = 8,
		Name = "Prism",
	})
end

---------------------------------------------------------------------------
-- Library models
---------------------------------------------------------------------------
-- How much a library model grows with hammer size. Built-in designs grow
-- only their heads; a one-piece mesh can only grow as a whole, so it grows
-- more gently to keep its handle near the hand.
local function growth(s: number): number
	return 0.6 + 0.4 * s
end

local function attrNumber(model: Model, name: string, default: number): number
	local value = model:GetAttribute(name)
	return if typeof(value) == "number" then value else default
end

-- A Creator Store model (already in hammer space at size 1, see
-- HammerLibrary on the server), grown to this hammer's size. Its parts are
-- sorted into roles by where they sit, so mutations can recolour the head.
local function fromLibrary(b: Builder, source: Model)
	local model = b.model
	local g = growth(b.s)
	local grown = pcall(function()
		model:ScaleTo(model:GetScale() * g)
	end)
	if not grown then
		g = 1
	end
	local faceOffset = attrNumber(source, "FaceOffset", 1) * g
	local backOffset = attrNumber(source, "BackOffset", 1) * g
	local hy = attrNumber(source, "HalfWidth", 0.5) * g
	local hz = attrNumber(source, "HalfHeight", 0.5) * g
	b.R = math.max(0.2, math.min(hy, hz))
	b.hr = math.max(0.05, attrNumber(source, "HandleRadius", 0.15) * g)
	b.faceOffset = faceOffset
	b.body = { x0 = -0.7 * faceOffset, x1 = 0.7 * backOffset, hy = hy, hz = hz }

	for _, inst in model:GetDescendants() do
		if not inst:IsA("BasePart") then
			continue
		end
		inst.Anchored = true
		inst.CanCollide = false
		inst.CanQuery = false
		inst.CanTouch = false
		inst.Massless = true
		table.insert(b.parts, inst)
		table.insert(b.offsets, inst.CFrame)
		if inst:GetAttribute("Fx") then
			continue
		end
		local half = inst.Size / 2
		local zMin, zMax, xMax = math.huge, -math.huge, -math.huge
		for _, sx in { -1, 1 } do
			for _, sy in { -1, 1 } do
				for _, sz in { -1, 1 } do
					local p = inst.CFrame:PointToWorldSpace(
						Vector3.new(sx * half.X, sy * half.Y, sz * half.Z)
					)
					zMin = math.min(zMin, p.Z)
					zMax = math.max(zMax, p.Z)
					xMax = math.max(xMax, p.X)
				end
			end
		end
		local role: Role
		if zMax <= hz * 1.25 + 0.05 then
			role = if xMax < -0.4 * faceOffset then "face" else "metal"
		elseif zMin >= hz * 0.8 then
			role = "handle"
		else
			role = "whole"
		end
		b.roles[#b.parts] = role
	end

	-- An invisible block filling the head: lights, particles and trails hang
	-- off it, so they sit on the head whatever the mesh is like.
	b.core = box(
		b,
		CFrame.new((backOffset - faceOffset) / 2, 0, 0),
		Vector3.new(faceOffset + backOffset, 2 * hy, 2 * hz) * 0.8,
		look("SmoothPlastic", "#FFFFFF", 1)
	)
end

---------------------------------------------------------------------------
-- Weathering
---------------------------------------------------------------------------
-- How far a part reaches along `direction` from its centre.
local function reach(cf: CFrame, size: Vector3, direction: Vector3): number
	return math.abs(cf.XVector:Dot(direction)) * size.X / 2
		+ math.abs(cf.YVector:Dot(direction)) * size.Y / 2
		+ math.abs(cf.ZVector:Dot(direction)) * size.Z / 2
end

-- Chamfers part i (a plain block) along the head axis, in place: the part
-- becomes the core, and the slabs and worn edges are added after it.
local function chamferPart(b: Builder, i: number)
	local part, cf, role = b.parts[i], b.offsets[i], b.roles[i]
	local axis = Bevel.axisNear(cf, Vector3.xAxis)
	local c = Bevel.chamfer(part.Size, axis, 0.16, 0.03, 0.25 * b.R)
	local l: Look = { material = part.Material, color = part.Color, transparency = 0 }
	local flat, edge = grimyLook(l), wornLook(l, EDGE_WEAR)
	local pieces = Bevel.pieces(part.Size, axis, c)
	part.Size = pieces[1].size
	part.Color = flat.color
	b.worn[part] = true
	noteSkin(b, part, pieces[1], axis, #pieces > 1)
	for k = 2, #pieces do
		local piece = pieces[k]
		local added = add(
			b,
			newPiece(piece),
			cf * piece.offset,
			if piece.kind == "edge" then edge else flat,
			role
		)
		b.worn[added] = true
		noteSkin(b, added, piece, axis, true)
	end
end

-- Wear on the metal of a built-in design (Creator Store models keep their
-- own textures): the solid blocks of the head get chamfered edges worn
-- bright, the rest of the metal some grime, and the striking face a polish.
-- Runs after the mutations, so a golden head wears to bright gold.
local function weather(b: Builder)
	local skip: { [BasePart]: boolean } = {}
	for _, spinner in b.spinners do
		for _, index in spinner.indices do
			skip[b.parts[index]] = true
		end
	end
	for _, part in b.rainbow do
		skip[part] = true
	end
	local count = #b.parts
	local function wears(i: number): boolean
		local part, role = b.parts[i], b.roles[i]
		return (role == "metal" or role == "face")
			and not b.worn[part]
			and not skip[part]
			and part.Transparency == 0
			and WEARING[part.Material] == true
	end

	-- the striking face: the face part reaching furthest toward -X
	local face: number? = nil
	local faceX = math.huge
	for i = 1, count do
		if b.roles[i] == "face" and wears(i) then
			local part = b.parts[i]
			local x = b.offsets[i].Position.X - reach(b.offsets[i], part.Size, Vector3.xAxis)
			if x < faceX - 1e-3 then
				face, faceX = i, x
			end
		end
	end

	for i = 1, count do
		if i == face or not wears(i) then
			continue
		end
		local part = b.parts[i]
		local size = part.Size
		local solid = part:IsA("Part")
			and (part :: Part).Shape == Enum.PartType.Block
			and math.min(size.X, size.Y, size.Z) >= 0.5 * b.R
		if solid then
			chamferPart(b, i)
		else
			part.Color = Bevel.grimy(part.Color, FLAT_GRIME)
		end
	end
	if face then
		local part = b.parts[face]
		part.Color = Bevel.worn(part.Color, FACE_POLISH)
		part.Material = bare(part.Material)
		local toward = b.offsets[face]:VectorToObjectSpace(-Vector3.xAxis)
		b.strike = { part = part, normal = toward }
	end
end

-- The NormalId of the part face nearest `normal` (in the part's own space).
local function faceToward(normal: Vector3): Enum.NormalId
	local ax, ay, az = math.abs(normal.X), math.abs(normal.Y), math.abs(normal.Z)
	if ax >= ay and ax >= az then
		return if normal.X > 0 then Enum.NormalId.Right else Enum.NormalId.Left
	elseif ay >= az then
		return if normal.Y > 0 then Enum.NormalId.Top else Enum.NormalId.Bottom
	end
	return if normal.Z > 0 then Enum.NormalId.Back else Enum.NormalId.Front
end

-- Close-up wear drawn on the head (see Surface): rust, pits and scratches on
-- its flat sides, scuffs on the striking face. Faces too small to show any
-- are skipped.
local MIN_SKIN = 0.3 -- studs, each way

local function detail(b: Builder)
	for k, skin in b.skins do
		local part = skin.part
		local face = faceToward(skin.normal)
		local size = part.Size
		local across = if face == Enum.NormalId.Top or face == Enum.NormalId.Bottom
			then math.min(size.X, size.Z)
			elseif face == Enum.NormalId.Left or face == Enum.NormalId.Right then math.min(
				size.Z,
				size.Y
			)
			else math.min(size.X, size.Y)
		if across >= MIN_SKIN and part.Transparency == 0 then
			Surface.headSide(part, face, 31 * k + 5)
		end
	end
	local strike = b.strike
	if strike then
		Surface.strikingFace(strike.part, faceToward(strike.normal), 977)
	end
end

---------------------------------------------------------------------------
-- Building and posing
---------------------------------------------------------------------------
function HammerModel.key(templateId: string, mutations: { string }, size: number): string
	local csv = table.concat(mutations, ",")
	local source = if library[templateId] then "|lib" else ""
	return templateId .. "|" .. csv .. "|" .. tostring(math.floor(size * 100 + 0.5)) .. source
end

-- Builds a hammer with its parts in hammer space (head centre at the origin).
-- `preview` leaves out lights and particles, for ViewportFrames; `detailed`
-- adds close-up wear to a built-in design's head (your own bench's hammer).
function HammerModel.build(
	templateId: string,
	mutations: { string },
	size: number,
	preview: boolean?,
	detailed: boolean?
): Built
	local template = Config.HAMMER_BY_ID[templateId] or Config.HAMMER_BY_ID[Config.STARTER_HAMMER]
	local s = math.clamp(size, 0.5, Config.MAX_EFFECTIVE_SIZE)
	local source = library[template.id]
	local model = if source then source:Clone() else Instance.new("Model")
	model.Name = template.name
	local b: Builder = {
		R = Config.HAMMER_FACE_HALF * s,
		s = s,
		hr = 0.2 * (0.75 + 0.25 * s),
		preview = preview == true,
		model = model,
		parts = {},
		offsets = {},
		roles = {},
		faceOffset = Config.HAMMER_FACE_HALF * s,
		body = { x0 = 0, x1 = 0, hy = 0, hz = 0 },
		core = nil,
		spinners = {},
		rainbow = {},
		effects = {},
		worn = {},
		skins = {},
		strike = nil,
	}
	if source then
		fromLibrary(b, source)
	else
		local design = DESIGNS[template.id] or generic
		design(b, template)
	end
	local aura = AURAS[template.id]
	if aura then
		aura(b)
	end
	for _, id in mutations do
		local mutate = MUTATIONS[id]
		if mutate then
			mutate(b)
		end
	end
	if not source then
		weather(b)
		if detailed and not b.preview then
			detail(b)
		end
	end

	local core = b.core or b.parts[1]
	local coreIndex = table.find(b.parts, core) or 1
	for _, inst in b.effects do
		inst.Parent = core
	end
	local cframes = table.create(#b.parts, CFrame.identity)
	local handleColor = Color3.fromHex("#8A6A4A")
	for i, part in b.parts do
		local role = b.roles[i]
		if role == "handle" or role == "whole" then
			handleColor = part.Color
			break
		end
	end
	return {
		model = model,
		parts = b.parts,
		offsets = b.offsets,
		cframes = cframes,
		faceOffset = b.faceOffset,
		radius = b.R,
		body = b.body,
		core = core,
		coreOffset = b.offsets[coreIndex],
		handleColor = handleColor,
		spinners = b.spinners,
		rainbow = b.rainbow,
	}
end

function HammerModel.fromData(hammer: HammerData, preview: boolean?): Built
	local size = Hammers.effectiveSize(Hammers.stats(hammer))
	return HammerModel.build(hammer.template, hammer.mutations, size, preview)
end

-- An attachment on the core part at a point given in hammer space.
function HammerModel.attach(built: Built, name: string, position: Vector3): Attachment
	local attachment = Instance.new("Attachment")
	attachment.Name = name
	attachment.Position = built.coreOffset:PointToObjectSpace(position)
	attachment.Parent = built.core
	return attachment
end

-- Puts the hammer's head centre at `cf` (hammer space -> world), turning its
-- gears and shifting its rainbow trim to time `t`.
function HammerModel.pose(built: Built, cf: CFrame, t: number)
	local offsets = built.offsets
	for _, spinner in built.spinners do
		local base = spinner.center * CFrame.Angles(t * spinner.speed, 0, 0)
		for i, index in spinner.indices do
			offsets[index] = base * spinner.locals[i]
		end
	end
	local cframes = built.cframes
	for i, offset in offsets do
		cframes[i] = cf * offset
	end
	Workspace:BulkMoveTo(built.parts, cframes, Enum.BulkMoveMode.FireCFrameChanged)
	for i, part in built.rainbow do
		part.Color = Color3.fromHSV((t * 0.25 + i * 0.09) % 1, 0.55, 1)
	end
end

---------------------------------------------------------------------------
-- Previews
---------------------------------------------------------------------------
-- Icon pose: head up and tilted, handle running down to the lower left,
-- seen from the side and a little from above.
local ICON_POSE = CFrame.Angles(math.rad(18), math.rad(-26), 0)
	* CFrame.fromMatrix(Vector3.zero, Vector3.new(0.94, -0.34, 0).Unit, Vector3.zAxis)
local PREVIEW_FOV = 24

local function frame(built: Built, camera: Camera, aspect: number): (Vector3, number)
	local minV = Vector3.one * math.huge
	local maxV = -minV
	for i, part in built.parts do
		local cf = ICON_POSE * built.offsets[i]
		part.CFrame = cf
		if part.Transparency >= 0.95 then
			continue -- the invisible core, or a carrier for particles
		end
		local half = part.Size / 2
		for _, sx in { -1, 1 } do
			for _, sy in { -1, 1 } do
				for _, sz in { -1, 1 } do
					local corner =
						cf:PointToWorldSpace(Vector3.new(sx * half.X, sy * half.Y, sz * half.Z))
					minV = minV:Min(corner)
					maxV = maxV:Max(corner)
				end
			end
		end
	end
	local center = (minV + maxV) / 2
	local extent = (maxV - minV) / 2
	local tanHalf = math.tan(math.rad(PREVIEW_FOV / 2))
	local distance = math.max(extent.Y / tanHalf, extent.X / (tanHalf * math.max(aspect, 0.1)))
			* 1.08
		+ extent.Z
	camera.FieldOfView = PREVIEW_FOV
	camera.CFrame = CFrame.lookAt(center + Vector3.new(0, 0, distance), center)
	return center, distance
end

-- A ViewportFrame showing the hammer. `aspect` is the frame's width / height.
function HammerModel.preview(hammer: HammerData, aspect: number): (ViewportFrame, Preview)
	local viewport = Instance.new("ViewportFrame")
	viewport.BackgroundTransparency = 1
	viewport.Ambient = Color3.fromRGB(128, 120, 114)
	viewport.LightColor = Color3.fromRGB(255, 243, 226)
	viewport.LightDirection = Vector3.new(-0.55, -1, -0.75)
	local camera = Instance.new("Camera")
	camera.Parent = viewport
	viewport.CurrentCamera = camera
	local built = HammerModel.fromData(hammer, true)
	built.model.Parent = viewport
	local center, distance = frame(built, camera, aspect)
	return viewport, { built = built, camera = camera, center = center, distance = distance }
end

-- Turns the preview camera round the hammer (for slowly spinning displays).
function HammerModel.orbit(preview: Preview, yaw: number)
	local offset = CFrame.Angles(0, yaw, 0):VectorToWorldSpace(Vector3.new(0, 0, preview.distance))
	preview.camera.CFrame = CFrame.lookAt(preview.center + offset, preview.center)
end

-- Brings a preview to life at time `t`: gears turn, rainbow trim shifts and
-- the camera swings `yaw` radians round the hammer. Viewport parts are not in
-- the Workspace, so they are moved one by one rather than in bulk.
function HammerModel.animate(preview: Preview, t: number, yaw: number)
	local built = preview.built
	local offsets = built.offsets
	for _, spinner in built.spinners do
		local base = spinner.center * CFrame.Angles(t * spinner.speed, 0, 0)
		for i, index in spinner.indices do
			local offset = base * spinner.locals[i]
			offsets[index] = offset
			built.parts[index].CFrame = ICON_POSE * offset
		end
	end
	for i, part in built.rainbow do
		part.Color = Color3.fromHSV((t * 0.25 + i * 0.09) % 1, 0.55, 1)
	end
	HammerModel.orbit(preview, yaw)
end

return HammerModel
