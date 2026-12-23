--!strict
-- Hammer models built from parts: a design of its own for some templates
-- and a plain hammer in its material's colours for the rest. The benches and the menu previews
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
local HammerMesh = require(Shared.HammerMesh)
local SocketMesh = require(Shared.SocketMesh)
local SlabAsset = require(Shared.SlabAsset)
local SlabSkin = require(Shared.SlabSkin)
local Signal = require(Shared.Signal)
local Bevel = require(Shared.Bevel)
local Types = require(Shared.Types)
local Hammers = require(Shared.Logic.Hammers)
local Build = require(Shared.Logic.Build)
local HammerDress = require(Shared.Logic.HammerDress)
local HammerForms = require(Shared.Logic.HammerForms)
local Materials = require(Shared.Logic.Materials)
local Parts = require(Shared.Logic.Parts)
local Surface = require(script.Parent.Surface)
local LiveLook = require(script.Parent.LiveLook)
local MaterialAura = require(script.Parent.MaterialAura)

local MAX_SIZE = 1.6 -- the largest a hammer is drawn (see Hammers.size)

type HammerData = Types.HammerData
type HammerTemplate = Types.HammerTemplate

-- Gears and orbiting bits: parts that turn about `center`'s X axis.
export type Spinner = {
	center: CFrame,
	speed: number, -- radians per second
	indices: { number }, -- into Built.parts
	locals: { CFrame }, -- each part relative to the centre
}

-- The head's main block.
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
	-- the lighter chamfer pieces of faceted blocks, which keep their
	-- highlight
	edges: { [BasePart]: boolean },
	-- the design paints its own highlights and wear, so weather() leaves it
	painted: boolean,
	-- the radius a sleeve round the handle must clear (grips, coils), and
	-- the first z down the handle that is clear of the head and its collar
	hold: number?,
	clear: number?,
	-- where a grip sleeve down the handle has to stop (a band or a pommel)
	gripEnd: number?,
	-- where along the head a band can go round the body clear of the studs
	-- and gears on its sides
	bandAt: number?,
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

-- With the library switched off (HammerAssets.ENABLED) nothing is tracked,
-- so every hammer is drawn with its built-in design.
if HammerAssets.ENABLED then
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
end

---------------------------------------------------------------------------
-- Painted meshes (tools/hammers): every hammer's head and handle as
-- MeshParts in hammer space at size 1, which Server.Systems.HammerMeshes
-- puts in ReplicatedStorage[MESH_FOLDER], wearing its atlas's
-- SurfaceAppearance from ReplicatedStorage[LOOK_FOLDER] (Rojo builds those).
-- Until they arrive, or if they never do, hammers keep their part-built
-- designs.
---------------------------------------------------------------------------
local MESH_FOLDER = "HammerMeshes"
local LOOK_FOLDER = "HammerLooks"
local SOCKET_FOLDER = "SocketMeshes"
local SOCKET_LOOKS = "SocketLooks"

type MeshSource = {
	id: string,
	head: MeshPart,
	handle: MeshPart,
	look: SurfaceAppearance?,
	colorMap: string?,
	info: HammerMesh.Hammer,
}

local function meshSource(templateId: string): MeshSource?
	local info = HammerMesh.hammers[templateId]
	local folder = ReplicatedStorage:FindFirstChild(MESH_FOLDER)
	if not info or not folder then
		return nil
	end
	local head = folder:FindFirstChild(info.head)
	local handle = folder:FindFirstChild(info.handle)
	if not (head and head:IsA("MeshPart") and handle and handle:IsA("MeshPart")) then
		return nil
	end
	local looks = ReplicatedStorage:FindFirstChild(LOOK_FOLDER)
	local found = looks and looks:FindFirstChild(info.atlas)
	local look = if found and found:IsA("SurfaceAppearance") then found else nil
	local colorMap = HammerMesh.colorMaps[info.atlas]
	if not look and not colorMap then
		return nil
	end
	return {
		id = templateId,
		head = head,
		handle = handle,
		look = look,
		colorMap = colorMap,
		info = info,
	}
end

-- The meshes arrive as one folder; once all of it is here, redraw.
local function watchMeshes(folder: Instance)
	task.spawn(function()
		for _ = 1, 150 do
			if not folder.Parent then
				return
			end
			if #folder:GetChildren() >= #HammerMesh.parts then
				break
			end
			task.wait(0.1)
		end
		HammerModel.LibraryChanged:Fire("*")
	end)
end

-- The socket meshes and the slab meshes (which bring the basic hammer's)
-- are parented once filled on the server (Server.SocketMeshes, Server.
-- SlabMeshes), but on a client a folder's parts can replicate a moment
-- after the folder itself. So the folder arriving redraws, and so does
-- every part that arrives after it (once per burst): a bench built while
-- the basic hammer's meshes were still on their way kept the old design
-- until something else redrew it.
local redrawQueued = false
local function redrawSoon()
	if redrawQueued then
		return
	end
	redrawQueued = true
	task.defer(function()
		redrawQueued = false
		HammerModel.LibraryChanged:Fire("*")
	end)
end

local function watchWhole(folder: Instance)
	folder.ChildAdded:Connect(redrawSoon)
	redrawSoon()
end

-- The materials' looks (Rojo builds them into SlabSkin.LOOKS and
-- SlabSkin.PART_LOOKS: about 1,400 SurfaceAppearances) replicate a moment
-- after you join too. A hammer built before its looks were in wears a
-- fallback (Shared.Logic.HammerDress), and its key says so, so each burst
-- of looks arriving redraws: the hammers whose looks came in are built
-- again, the rest keep their key and stay.
local WATCHED = { SOCKET_FOLDER, SlabSkin.MESHES, SlabSkin.LOOKS, SlabSkin.PART_LOOKS }

ReplicatedStorage.ChildAdded:Connect(function(child)
	if child.Name == MESH_FOLDER then
		watchMeshes(child)
	elseif table.find(WATCHED, child.Name) then
		watchWhole(child)
	end
end)
-- already here (in part, perhaps) before this module was
for _, name in WATCHED do
	local folder = ReplicatedStorage:FindFirstChild(name)
	if folder then
		watchWhole(folder)
	end
end

-- The Creator Store model a template is drawn with, if any.
local function librarySource(templateId: string): Model?
	return if HammerAssets.ENABLED then library[templateId] else nil
end

-- Whether a template is drawn with its Creator Store model.
function HammerModel.hasLibrary(templateId: string): boolean
	return librarySource(templateId) ~= nil
end

local HANDLE_ROT = CFrame.Angles(0, math.pi / 2, 0) -- part X -> hammer -Z (handles, rings)
local SIDE_ROT = CFrame.Angles(0, 0, math.pi / 2) -- part X -> hammer +Y (side discs)
-- WedgePart frames: the thin edge points along base +X.
local TAPER = CFrame.fromMatrix(Vector3.zero, Vector3.yAxis, -Vector3.zAxis) -- thins in Z
local TAPER_FLAT = CFrame.fromMatrix(Vector3.zero, Vector3.zAxis, Vector3.yAxis) -- narrows in Y

local SPARKLE = "rbxasset://textures/particles/sparkles_main.dds"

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
-- and a striking face polished by use (see weather()).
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

-- Switched off with the materials' own effects (request: "remove all
-- particle effects from all materials"); the auras keep their glow light.
local AURA_PARTICLES = false

local function particles(b: Builder, props: { [string]: any })
	if not AURA_PARTICLES then
		return
	end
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
-- Sheet-style parts: chunky faceted blocks whose chamfers are drawn a shade
-- lighter than their faces, so the facets read even at icon size.
---------------------------------------------------------------------------
-- A face look and a lighter chamfer look.
type Tone = { flat: Look, edge: Look }

local function tone(material: string, flat: string, edge: string, transparency: number?): Tone
	return { flat = look(material, flat, transparency), edge = look(material, edge, transparency) }
end

-- How much more a chamfer cuts when all of a block's faces move out by one
-- stud (the diagonal faces of an octagon sit further out than its sides).
local GROW = 2 - math.sqrt(2)

-- A box with the edges along `axis` chamfered by `c` (see Shared.Bevel): its
-- faces in `t.flat` and its chamfers in `t.edge`. `skin` notes its flat
-- sides for close-up wear (see detail()). Returns the core.
local function facet(
	b: Builder,
	cf: CFrame,
	size: Vector3,
	axis: Bevel.Axis,
	c: number,
	t: Tone,
	role: Role?,
	skin: boolean?
): BasePart
	local pieces = Bevel.pieces(size, axis, c)
	local core: BasePart? = nil
	for _, piece in pieces do
		local edge = piece.kind == "edge"
		local part =
			add(b, newPiece(piece), cf * piece.offset, if edge then t.edge else t.flat, role)
		b.worn[part] = true
		if edge then
			b.edges[part] = true
		end
		if skin then
			noteSkin(b, part, piece, axis, #pieces > 1)
		end
		core = core or part
	end
	return core :: BasePart
end

-- An octagonal block along the head axis from x0 to x1, 2hy wide, 2hz tall.
local function octX(
	b: Builder,
	x0: number,
	x1: number,
	hy: number,
	hz: number,
	c: number,
	t: Tone,
	role: Role?,
	skin: boolean?
): BasePart
	local size = Vector3.new(math.abs(x1 - x0), 2 * hy, 2 * hz)
	return facet(b, CFrame.new((x0 + x1) / 2, 0, 0), size, "X", c, t, role, skin)
end

-- An octagonal block down the handle from z0 to z1, 2h across.
local function octZ(
	b: Builder,
	z0: number,
	z1: number,
	h: number,
	c: number,
	t: Tone,
	role: Role?
): BasePart
	local size = Vector3.new(2 * h, 2 * h, math.abs(z1 - z0))
	return facet(b, CFrame.new(0, 0, (z0 + z1) / 2), size, "Z", c, t, role)
end

-- A raised diamond on each side of the head at (x, ±y): a square plate
-- turned corner-up, with a smaller one standing on it. The body just beside
-- it on the striking side is left clear for a band.
local function diamond(b: Builder, x: number, y: number, size: number, base: Look, top: Look)
	local t = 0.08 * b.R
	b.bandAt = x - (size / math.sqrt(2) + 0.12 * b.R)
	for _, side in { -1, 1 } do
		local turn = CFrame.new(x, side * y, 0) * CFrame.Angles(0, math.pi / 4, 0)
		box(
			b,
			turn * CFrame.new(0, side * (t / 2 - 0.02 * b.R), 0),
			Vector3.new(size, t, size),
			base,
			"accent"
		)
		box(
			b,
			turn * CFrame.new(0, side * (1.5 * t - 0.04 * b.R), 0),
			Vector3.new(0.55 * size, t, 0.55 * size),
			top,
			"accent"
		)
	end
end

-- The end of the handle showing through the top of the head (at z = -top).
local function knob(b: Builder, top: number, l: Look)
	if b.preview then
		return
	end
	local cf = CFrame.new(0, 0, -top - 0.025 * b.R) * HANDLE_ROT
	cylinder(b, cf, 0.13 * b.R, 1.2 * b.hr, l)
end

-- Spikes standing out of a cap (half-width `half`, chamfer `c`) at x, at
-- the given angles round the head axis in degrees (0 is +Y, 90 is down the
-- handle; multiples of 45 land on a flat side or a chamfer). Each is a
-- wedge, square on its inner side, its point leaning out toward `lean`.
local function spikes(
	b: Builder,
	x: number,
	half: number,
	c: number,
	lean: number,
	angles: { number },
	length: number,
	l: Look
)
	local R = b.R
	for _, degrees in angles do
		local a = math.rad(degrees)
		local out = Vector3.new(0, math.cos(a), math.sin(a))
		local onChamfer = degrees % 90 ~= 0
		local reach = if onChamfer then (2 * half - c) / math.sqrt(2) else half
		local root = Vector3.new(x, 0, 0) + out * (reach - 0.1 * R)
		local across = out:Cross(Vector3.xAxis) * -lean
		taper(
			b,
			CFrame.fromMatrix(root, out, across),
			length + 0.1 * R,
			0.22 * R,
			0.4 * R,
			l,
			"metal"
		)
	end
end

-- Every built-in handle ends this far down from the head centre.
local GRIP_END = 6.7

-- The sheet's handles: a chamfered stick (`round` of its half-width cut
-- off each edge) with, as a design asks, a collar under the head (faceted,
-- or a glowing ring), a band near the grip, a crossed wrap or thin rings
-- between them, and a faceted pommel on the end.
type Shaft = {
	stick: Tone,
	round: number,
	collar: Tone?,
	glow: Look?,
	band: Tone?,
	rivet: Look?,
	wrap: Look?,
	rings: Look?,
	pommel: Tone?,
}

-- `top` is the underside of the head; the stick starts hidden inside it.
local function shaft(b: Builder, top: number, s: Shaft)
	local fine = not b.preview
	local hw = 1.4 * b.hr
	local c = s.round * hw
	-- a block round the stick, its faces `d` out from the stick's
	local function around(z0: number, z1: number, d: number, t: Tone, role: Role?)
		octZ(b, z0, z1, hw + d, c + GROW * d, t, role)
	end
	local stop = if s.pommel then GRIP_END - 0.45 else GRIP_END
	octZ(b, top - 0.12, stop, hw, c, s.stick, "handle")
	local corner = hw * math.sqrt(1 + (1 - s.round) ^ 2) -- out to the stick's corners
	local hold = corner
	local below = top
	if s.collar then
		-- seated right against the head, not sunk into it, so its sides
		-- never meet the head's own inner faces (they show through crystal)
		around(top, top + 0.32, 0.07, s.collar)
		below = top + 0.32
	elseif s.glow then
		sleeve(b, top, top + 0.28, corner + 0.05, s.glow, "accent")
		below = top + 0.28
	end
	local band = 5.3
	if s.band then
		around(band, band + 0.34, 0.06, s.band)
		if s.rivet and fine then
			for _, side in { -1, 1 } do
				ball(b, Vector3.new(0, side * (hw + 0.07), band + 0.17), 0.11, s.rivet)
			end
		end
	end
	if s.wrap and fine then
		-- rings tilted both ways across the side axis cross in an X on
		-- each side of the stick
		local tilt = math.rad(28)
		local radius = corner / math.cos(tilt) + 0.012
		local z0, z1, n = below + 0.75, band - 0.3, 3
		for i = 1, n do
			local z = z0 + (z1 - z0) * (i - 0.5) / n
			for _, sign in { -1, 1 } do
				local normal = Vector3.new(sign * math.sin(tilt), 0, math.cos(tilt))
				local cf = CFrame.fromMatrix(Vector3.new(0, 0, z), normal, Vector3.yAxis)
				cylinder(b, cf, 0.04, radius, s.wrap)
			end
		end
		hold = radius
	end
	if s.rings then
		for _, z in { below + 1.1, below + 2.3, band - 0.4 } do
			sleeve(b, z, z + 0.06, corner + 0.015, s.rings, "accent")
		end
		hold = corner + 0.015
	end
	if s.pommel then
		around(GRIP_END - 0.55, GRIP_END, 0.55 * hw, s.pommel, "accent")
	end
	b.hold = hold + 0.01
	b.clear = below + 0.12
	b.gripEnd = if s.band then band elseif s.pommel then GRIP_END - 0.55 else nil
end

---------------------------------------------------------------------------
-- Palettes, one per rarity, after the hammer sheet
---------------------------------------------------------------------------
-- Common: light wood, end grain and dark iron.
local WOOD = {
	head = tone("Wood", "#D3874E", "#EBA468"),
	grain = tone("Wood", "#E6AA70", "#F0BE86"),
	ring = look("Wood", "#AD6435"),
	stick = tone("Wood", "#C47943", "#DC955A"),
	iron = tone("Metal", "#57505E", "#8A8292"),
	rivet = look("Metal", "#A39CAA"),
}

-- Uncommon: pale grey iron with darker rims, a leather-wrapped handle.
local IRON = {
	cap = tone("Metal", "#9C96B0", "#D4CDE3"),
	plate = tone("Metal", "#ADA8C0", "#DED9EA"),
	rim = tone("Metal", "#625A72", "#8A8299"),
	mid = tone("Metal", "#948EA8", "#CBC4DA"),
	mark = look("Metal", "#746D88"),
	markTop = look("Metal", "#BAB4CC"),
	stick = tone("Leather", "#8F625A", "#A87A70"),
	wrap = look("Leather", "#54352F"),
	collar = tone("Leather", "#96603F", "#B27B55"),
	pommel = tone("Metal", "#968FAA", "#CDC6DB"),
}

-- Rare: bright gold with raised studs, a light wooden handle.
local GOLD = {
	cap = tone("Foil", "#FFC23F", "#FFE68C"),
	plate = tone("Foil", "#FFCC55", "#FFEEB0"),
	mid = tone("Foil", "#F7B535", "#FFE07E"),
	neck = look("Foil", "#C47F22"),
	stud = look("Foil", "#F0A72C"),
	studTop = look("Metal", "#FFF0B0"),
	stick = tone("Wood", "#D98A4C", "#EFA466"),
	iron = tone("Metal", "#4E3F3C", "#7E6B65"),
	rivet = look("Metal", "#FFDA75"),
}

-- Epic: see-through blue crystal with glowing edges and a light inside,
-- a purple cross-wrapped handle.
local CRYSTAL = {
	cap = { flat = look("Glass", "#3C7CFF", 0.3), edge = look("Neon", "#7DB7FF") },
	plate = { flat = look("Glass", "#5C97FF", 0.25), edge = look("Neon", "#A9D0FF") },
	mid = { flat = look("Glass", "#356FF5", 0.3), edge = look("Neon", "#73AEFF") },
	glow = look("Neon", "#2E66F2"),
	neck = look("Glass", "#2147C4", 0.15),
	stud = look("Neon", "#4F8DFF"),
	studTop = look("Neon", "#CFE6FF"),
	plume = look("Glass", "#8CC4FF", 0.15),
	stick = tone("Fabric", "#8E4A9E", "#A563B2"),
	wrap = look("Fabric", "#52215F"),
	band = tone("Metal", "#4A4A5E", "#7C7C92"),
}

-- Legendary: charred black rock, spikes, and lava glowing through.
local INFERNAL = {
	char = { flat = look("Basalt", "#2E2629"), edge = look("Slate", "#5E4D5A") },
	plate = { flat = look("Basalt", "#3A2F34"), edge = look("Slate", "#6A5866") },
	lava = look("Neon", "#FF6A1C"),
	spike = look("Slate", "#5C4B57"),
	stud = look("Basalt", "#3A2F34"),
	gear = look("Slate", "#4A3D45"),
	stick = { flat = look("Basalt", "#2B2326"), edge = look("Slate", "#4E404A") },
	band = tone("Slate", "#3A3036", "#625360"),
	pommel = tone("Neon", "#FF5A14", "#FF9A4A"),
}

-- Mythic, starforged: white celestial crystal with glowing cyan edges and
-- a cyan light inside, set in pale gold with a star on each side.
local STAR = {
	cap = { flat = look("Glass", "#F4F6FF", 0.2), edge = look("Neon", "#8CF2FF") },
	plate = { flat = look("Glass", "#E6FBFF", 0.15), edge = look("Neon", "#C8FAFF") },
	gold = tone("Foil", "#F2CF6A", "#FFF0BE"),
	rim = tone("Foil", "#C9983A", "#E8C26A"),
	glow = look("Neon", "#7EEBFF"),
	star = look("Neon", "#A6F7FF"),
	moon = look("Neon", "#FFFFFF"),
	stick = tone("Metal", "#2D1B4E", "#56408A"),
}

-- Mythic, void: black glass outlined in violet light, violet shards.
local VOID = {
	cap = { flat = look("Glass", "#170C26"), edge = look("Neon", "#9446F5") },
	plate = { flat = look("Glass", "#21103A"), edge = look("Neon", "#C08CFF") },
	eye = look("Neon", "#B57BFF"),
	neck = look("Neon", "#7B2FE0"),
	shard = look("Glass", "#4B1A85", 0.08),
	stud = look("Glass", "#21103A"),
	studTop = look("Neon", "#C08CFF"),
	stick = { flat = look("Basalt", "#121018"), edge = look("Slate", "#2E2640") },
	ring = look("Neon", "#9B4DFF"),
}

---------------------------------------------------------------------------
-- Designs. Every design sets b.faceOffset and b.body; most set b.core.
-- Each rarity follows the hammer sheet: the first template of a rarity is
-- its big model, the second one of its small variants.
---------------------------------------------------------------------------
local DESIGNS: { [string]: (b: Builder, t: HammerTemplate) -> () } = {}

-- The big head shape most rarities share: an octagonal cap at each end, a
-- squarer centre block between them (the handle goes through it), and a
-- plate on the striking face. Lengths in R.
local CAP_IN, CAP_OUT = 0.78, 1.58 -- each cap, out from the centre
local MID_HALF = 0.62 -- the centre block's half-length
local CAP_CHAMFER = 0.42
local PLATE_INSET = 0.2 -- how much smaller the face plate is than the cap

-- The striking-face plate on the end of a cap of half-width `half` (in R)
-- ending at x = -x0.
local function facePlate(b: Builder, x0: number, half: number, chamfer: number, t: Tone): BasePart
	local R = b.R
	local inset = PLATE_INSET * R
	return octX(
		b,
		-(x0 + 0.1) * R,
		-x0 * R,
		half * R - inset,
		half * R - inset,
		chamfer * R - GROW * inset,
		t,
		"face"
	)
end

-- Common, the sheet's big wooden mallet: a chunky barrel of light wood with
-- rings of end grain on both faces, an iron hoop near the back, a plain
-- wooden handle with an iron band near the grip.
DESIGNS.rusty = function(b)
	local R = b.R
	local half, c = R, 0.45 * R
	b.core = octX(b, -1.5 * R, 1.5 * R, half, half, c, WOOD.head, "metal")
	local inset = 0.1 * R
	for _, sx in { -1, 1 } do
		local role: Role = if sx < 0 then "face" else "metal"
		octX(
			b,
			sx * 1.5 * R,
			sx * 1.56 * R,
			half - inset,
			half - inset,
			c - GROW * inset,
			WOOD.grain,
			role
		)
		-- growth rings, each standing a little proud of the one round it
		local rings = if sx < 0 then { 0.62, 0.53, 0.3, 0.22 } else { 0.62, 0.53 }
		for k, r in rings do
			local l = if k % 2 == 1 then WOOD.ring else WOOD.grain.flat
			rod(b, sx * (1.55 - 0.01 * k) * R, sx * (1.56 + 0.012 * k) * R, r * R, l, role)
		end
	end
	local d = 0.05 * R
	octX(b, 0.78 * R, 0.98 * R, half + d, half + d, c + GROW * d, WOOD.iron, "accent")
	b.bandAt = -0.6 * R
	knob(b, half, WOOD.stick.flat)
	shaft(b, half, { stick = WOOD.stick, round = 0.3, band = WOOD.iron, rivet = WOOD.rivet })
	b.faceOffset = 1.608 * R
	b.body = { x0 = -1.5 * R, x1 = 1.5 * R, hy = half, hz = half }
end

-- Common, a wooden claw hammer: a shorter barrel with an iron face and
-- hoop, and a curved iron claw, split in two, on the back.
DESIGNS.claw = function(b)
	local R = b.R
	local half, c = 0.92 * R, 0.4 * R
	b.core = octX(b, -1.1 * R, 0.5 * R, half, half, c, WOOD.head, "metal")
	local small = 0.06 * R
	octX(b, -1.3 * R, -1.1 * R, half - small, half - small, c - GROW * small, WOOD.iron, "face")
	local d = 0.05 * R
	octX(b, -0.8 * R, -0.62 * R, half + d, half + d, c + GROW * d, WOOD.iron, "accent")
	local plate = 0.12 * R
	octX(b, 0.5 * R, 0.64 * R, half - plate, half - plate, c - GROW * plate, WOOD.iron, "metal")
	for _, side in { -1, 1 } do
		-- each tine curls round from the top of the back toward the handle:
		-- segments turning a little more each time, each reaching back into
		-- the one before so the outside of every bend stays closed
		local at = CFrame.new(0.56 * R, side * 0.2 * R, -0.3 * R)
			* CFrame.Angles(0, 0, side * math.rad(5))
		for k, seg in { { 15, 0.55, 0.5 }, { 30, 0.45, 0.44 }, { 30, 0.4, 0.38 } } do
			at *= CFrame.Angles(0, -math.rad(seg[1]), 0)
			local back = if k == 1 then 0 else 0.12 * R
			local length = seg[2] * R
			box(
				b,
				at * CFrame.new((length - back) / 2, 0, 0),
				Vector3.new(length + back, 0.3 * R, seg[3] * R),
				WOOD.iron.flat,
				"metal"
			)
			at *= CFrame.new(length, 0, 0)
		end
		at *= CFrame.Angles(0, -math.rad(25), 0)
		taper(
			b,
			at * CFrame.new(-0.1 * R, 0, 0),
			0.5 * R,
			0.28 * R,
			0.36 * R,
			WOOD.iron.flat,
			"metal"
		)
	end
	b.bandAt = -0.45 * R
	knob(b, half, WOOD.stick.flat)
	shaft(b, half, { stick = WOOD.stick, round = 0.3, band = WOOD.iron, rivet = WOOD.rivet })
	b.faceOffset = 1.3 * R
	b.body = { x0 = -1.1 * R, x1 = 0.5 * R, hy = half, hz = half }
end

-- Uncommon, the sheet's big iron hammer: pale faceted caps behind darker
-- rim plates, a centre block with a diamond worked into each side, and a
-- leather handle with a crossed wrap, leather collars and an iron pommel.
DESIGNS.mallet = function(b)
	local R = b.R
	local hy, hz = 0.9 * R, 0.94 * R
	b.core = octX(b, -0.7 * R, 0.7 * R, hy, hz, 0.2 * R, IRON.mid, "metal", true)
	local d = 0.03 * R
	for _, sx in { -1, 1 } do
		local rim = CAP_CHAMFER * R + GROW * d
		octX(b, sx * 0.7 * R, sx * 0.96 * R, R + d, R + d, rim, IRON.rim, "metal")
		octX(b, sx * 0.96 * R, sx * CAP_OUT * R, R, R, CAP_CHAMFER * R, IRON.cap, "metal", true)
	end
	local face = facePlate(b, CAP_OUT, 1, CAP_CHAMFER, IRON.plate)
	b.strike = { part = face, normal = -Vector3.xAxis }
	diamond(b, 0, hy, 0.5 * R, IRON.mark, IRON.markTop)
	knob(b, hz, IRON.collar.flat)
	shaft(b, hz, {
		stick = IRON.stick,
		round = 0.5,
		collar = IRON.collar,
		band = IRON.collar,
		wrap = IRON.wrap,
		pommel = IRON.pommel,
	})
	b.faceOffset = (CAP_OUT + 0.1) * R
	b.body = { x0 = -0.7 * R, x1 = 0.7 * R, hy = hy, hz = hz }
end

-- Uncommon, an iron ball-peen: a faceted cap and rim on the striking side,
-- and on the back a dark collar, a short neck and a round peen.
DESIGNS.peen = function(b)
	local R = b.R
	local hy, hz = 0.86 * R, 0.9 * R
	b.core = octX(b, -0.62 * R, 0.5 * R, hy, hz, 0.2 * R, IRON.mid, "metal", true)
	local d = 0.03 * R
	octX(b, -0.86 * R, -0.62 * R, R + d, R + d, CAP_CHAMFER * R + GROW * d, IRON.rim, "metal")
	octX(b, -1.42 * R, -0.86 * R, R, R, CAP_CHAMFER * R, IRON.cap, "metal", true)
	local face = facePlate(b, 1.42, 1, CAP_CHAMFER, IRON.plate)
	b.strike = { part = face, normal = -Vector3.xAxis }
	octX(b, 0.5 * R, 0.68 * R, 0.72 * R, 0.72 * R, 0.3 * R, IRON.rim, "metal")
	rod(b, 0.64 * R, 1.0 * R, 0.5 * R, IRON.cap.flat, "metal")
	ball(b, Vector3.new(1.22 * R, 0, 0), 1.1 * R, IRON.plate.flat, "metal")
	diamond(b, -0.06 * R, hy, 0.44 * R, IRON.mark, IRON.markTop)
	knob(b, hz, IRON.collar.flat)
	shaft(b, hz, {
		stick = IRON.stick,
		round = 0.5,
		collar = IRON.collar,
		band = IRON.collar,
		wrap = IRON.wrap,
		pommel = IRON.pommel,
	})
	b.faceOffset = 1.52 * R
	b.body = { x0 = -0.62 * R, x1 = 0.5 * R, hy = hy, hz = hz }
end

-- Rare, the sheet's big golden hammer: bright faceted caps with plates on
-- both ends, deep-gold necks, raised studs on the centre block, a light
-- wooden handle with dark iron bands and a golden pommel.
DESIGNS.sledge = function(b)
	local R = b.R
	local hy, hz = 0.9 * R, 0.92 * R
	b.core = octX(b, -MID_HALF * R, MID_HALF * R, hy, hz, 0.2 * R, GOLD.mid, "metal")
	for _, sx in { -1, 1 } do
		rod(b, sx * 0.6 * R, sx * 0.8 * R, 0.78 * R, GOLD.neck, "metal")
		octX(b, sx * CAP_IN * R, sx * CAP_OUT * R, R, R, CAP_CHAMFER * R, GOLD.cap, "metal")
	end
	facePlate(b, CAP_OUT, 1, CAP_CHAMFER, GOLD.plate)
	local inset = PLATE_INSET * R
	local back = CAP_CHAMFER * R - GROW * inset
	octX(b, CAP_OUT * R, (CAP_OUT + 0.1) * R, R - inset, R - inset, back, GOLD.plate, "metal")
	diamond(b, 0, hy, 0.52 * R, GOLD.stud, GOLD.studTop)
	knob(b, hz, GOLD.cap.flat)
	shaft(b, hz, {
		stick = GOLD.stick,
		round = 0.28,
		collar = GOLD.iron,
		band = GOLD.iron,
		rivet = GOLD.rivet,
		pommel = GOLD.cap,
	})
	b.faceOffset = (CAP_OUT + 0.1) * R
	b.body = { x0 = -MID_HALF * R, x1 = MID_HALF * R, hy = hy, hz = hz }
end

-- Rare, a golden framing hammer: a faceted cap on the striking side, a
-- taller centre block, a straight rip claw on the back, gold bands on the
-- handle.
DESIGNS.framer = function(b)
	local R = b.R
	local hy, hz = 0.88 * R, 0.98 * R
	b.core = octX(b, -MID_HALF * R, MID_HALF * R, hy, hz, 0.16 * R, GOLD.mid, "metal")
	rod(b, -0.8 * R, -0.6 * R, 0.76 * R, GOLD.neck, "metal")
	octX(b, -1.4 * R, -CAP_IN * R, R, R, CAP_CHAMFER * R, GOLD.cap, "metal")
	facePlate(b, 1.4, 1, CAP_CHAMFER, GOLD.plate)
	for _, side in { -1, 1 } do
		local root = CFrame.new(0.5 * R, side * 0.25 * R, -0.12 * R)
			* CFrame.Angles(0, -math.rad(9), side * math.rad(4))
		local size = Vector3.new(1.1 * R, 0.34 * R, 0.6 * R)
		facet(b, root * CFrame.new(0.55 * R, 0, 0), size, "X", 0.06 * R, GOLD.cap, "metal")
		taper(
			b,
			root * CFrame.new(1.08 * R, 0, 0),
			0.7 * R,
			0.3 * R,
			0.52 * R,
			GOLD.cap.edge,
			"metal"
		)
	end
	diamond(b, 0, hy, 0.5 * R, GOLD.stud, GOLD.studTop)
	knob(b, hz, GOLD.cap.flat)
	shaft(b, hz, {
		stick = GOLD.stick,
		round = 0.28,
		collar = GOLD.cap,
		band = GOLD.cap,
		pommel = GOLD.cap,
	})
	b.faceOffset = 1.5 * R
	b.body = { x0 = -MID_HALF * R, x1 = MID_HALF * R, hy = hy, hz = hz }
end

-- Epic, the sheet's big crystal hammer: see-through blue facets with
-- glowing edges and a light inside, glowing studs, a purple cross-wrapped
-- handle with dark metal collars and a crystal pommel.
DESIGNS.thunder = function(b)
	local R = b.R
	local hy, hz = 0.9 * R, 0.92 * R
	b.core = octX(b, -MID_HALF * R, MID_HALF * R, hy, hz, 0.2 * R, CRYSTAL.mid, "metal")
	for _, sx in { -1, 1 } do
		rod(b, sx * 0.6 * R, sx * 0.8 * R, 0.78 * R, CRYSTAL.neck, "metal")
		octX(b, sx * CAP_IN * R, sx * CAP_OUT * R, R, R, CAP_CHAMFER * R, CRYSTAL.cap, "metal")
	end
	facePlate(b, CAP_OUT, 1, CAP_CHAMFER, CRYSTAL.plate)
	box(b, CFrame.identity, Vector3.new(2.9 * R, R, R), CRYSTAL.glow)
	diamond(b, 0, hy, 0.5 * R, CRYSTAL.stud, CRYSTAL.studTop)
	knob(b, hz, CRYSTAL.band.flat)
	shaft(b, hz, {
		stick = CRYSTAL.stick,
		round = 0.5,
		collar = CRYSTAL.band,
		band = CRYSTAL.band,
		wrap = CRYSTAL.wrap,
		pommel = CRYSTAL.cap,
	})
	b.faceOffset = (CAP_OUT + 0.1) * R
	b.body = { x0 = -MID_HALF * R, x1 = MID_HALF * R, hy = hy, hz = hz }
end

-- Epic, a light crystal hammer: rounder, slimmer facets, a small cap on
-- the back and a fan of crystal feathers swept up from it.
DESIGNS.feather = function(b)
	local R = b.R
	local hy, hz = 0.76 * R, 0.8 * R
	b.core = octX(b, -0.56 * R, 0.5 * R, hy, hz, 0.3 * R, CRYSTAL.mid, "metal")
	rod(b, -0.78 * R, -0.54 * R, 0.62 * R, CRYSTAL.neck, "metal")
	octX(b, -1.34 * R, -0.76 * R, 0.9 * R, 0.9 * R, 0.5 * R, CRYSTAL.cap, "metal")
	facePlate(b, 1.34, 0.9, 0.5, CRYSTAL.plate)
	rod(b, 0.48 * R, 0.7 * R, 0.55 * R, CRYSTAL.neck, "metal")
	octX(b, 0.68 * R, 1.06 * R, 0.7 * R, 0.7 * R, 0.38 * R, CRYSTAL.cap, "metal")
	box(b, CFrame.new(-0.15 * R, 0, 0), Vector3.new(2.2 * R, 0.7 * R, 0.7 * R), CRYSTAL.glow)
	-- (each a hair to one side of the last, so their faces never coincide)
	for k, f in { { 18, 1.3 }, { 42, 1.05 }, { 66, 0.8 } } do
		local a = math.rad(f[1])
		local along = Vector3.new(math.cos(a), 0, -math.sin(a))
		local root = Vector3.new(0.8 * R, (k - 2) * 0.008 * R, -0.3 * R)
		local base = CFrame.fromMatrix(root, along, Vector3.yAxis:Cross(along))
		blade(b, base, f[2] * R, 0.4 * R, 0.12 * R, CRYSTAL.plume, "accent")
	end
	diamond(b, -0.03 * R, hy, 0.42 * R, CRYSTAL.stud, CRYSTAL.studTop)
	knob(b, hz, CRYSTAL.band.flat)
	shaft(b, hz, {
		stick = CRYSTAL.stick,
		round = 0.5,
		collar = CRYSTAL.band,
		wrap = CRYSTAL.wrap,
		pommel = CRYSTAL.cap,
	})
	b.faceOffset = 1.44 * R
	b.body = { x0 = -0.56 * R, x1 = 0.5 * R, hy = hy, hz = hz }
end

-- Legendary, the sheet's big infernal hammer: charred black caps ringed
-- with spikes, lava glowing from their ends and from the necks, a lava
-- diamond on each side, and a dark handle with a glowing collar and a
-- molten pommel.
DESIGNS.titan = function(b)
	local R = b.R
	local hy, hz = 0.9 * R, 0.92 * R
	b.core = octX(b, -MID_HALF * R, MID_HALF * R, hy, hz, 0.2 * R, INFERNAL.char, "metal")
	for _, sx in { -1, 1 } do
		local role: Role = if sx < 0 then "face" else "metal"
		rod(b, sx * 0.6 * R, sx * 0.8 * R, 0.8 * R, INFERNAL.lava, "accent")
		octX(b, sx * CAP_IN * R, sx * CAP_OUT * R, R, R, CAP_CHAMFER * R, INFERNAL.char, "metal")
		spikes(
			b,
			sx * 1.25 * R,
			R,
			CAP_CHAMFER * R,
			sx,
			{ 45, 90, 135, 225, 270, 315 },
			0.5 * R,
			INFERNAL.spike
		)
		local x = sx * (if sx < 0 then CAP_OUT + 0.08 else CAP_OUT) * R
		rod(b, x - sx * 0.02 * R, x + sx * 0.04 * R, 0.48 * R, INFERNAL.lava, role)
	end
	facePlate(b, CAP_OUT, 1, CAP_CHAMFER, INFERNAL.plate)
	diamond(b, 0, hy, 0.52 * R, INFERNAL.stud, INFERNAL.lava)
	knob(b, hz, INFERNAL.lava)
	shaft(b, hz, {
		stick = INFERNAL.stick,
		round = 0.35,
		glow = INFERNAL.lava,
		band = INFERNAL.band,
		pommel = INFERNAL.pommel,
	})
	b.faceOffset = (CAP_OUT + 0.12) * R
	b.body = { x0 = -MID_HALF * R, x1 = MID_HALF * R, hy = hy, hz = hz }
end

-- Legendary, an infernal clockwork hammer: a squarer charred block with
-- spiked caps, lava glowing from its ends and necks, and a gear turning on
-- each side over a ring of lava.
DESIGNS.clockwork = function(b)
	local R = b.R
	local hy, hz = 0.88 * R, 0.96 * R
	b.core = octX(b, -0.88 * R, 0.88 * R, hy, hz, 0.14 * R, INFERNAL.char, "metal")
	for _, sx in { -1, 1 } do
		local role: Role = if sx < 0 then "face" else "metal"
		rod(b, sx * 0.86 * R, sx * 1.02 * R, 0.76 * R, INFERNAL.lava, "accent")
		octX(b, sx * R, sx * 1.5 * R, 0.96 * R, 0.96 * R, 0.3 * R, INFERNAL.char, "metal")
		rod(b, sx * 1.48 * R, sx * 1.54 * R, 0.5 * R, INFERNAL.lava, role)
		spikes(b, sx * 1.25 * R, 0.96 * R, 0.3 * R, sx, { 225, 270, 315 }, 0.42 * R, INFERNAL.spike)
	end
	for _, side in { -1, 1 } do
		cylinder(b, CFrame.new(0, side * hy, 0) * SIDE_ROT, 0.03 * R, 0.54 * R, INFERNAL.lava)
		gear(
			b,
			CFrame.new(0, side * (hy + 0.08 * R), 0) * SIDE_ROT,
			0.46 * R,
			6,
			0.1 * R,
			INFERNAL.gear,
			side * 0.9
		)
	end
	b.bandAt = -0.68 * R
	knob(b, hz, INFERNAL.lava)
	shaft(b, hz, {
		stick = INFERNAL.stick,
		round = 0.35,
		glow = INFERNAL.lava,
		band = INFERNAL.band,
		pommel = INFERNAL.pommel,
	})
	b.faceOffset = 1.54 * R
	b.body = { x0 = -0.88 * R, x1 = 0.88 * R, hy = hy, hz = hz }
end

-- Mythic, a starforged hammer: caps of white celestial crystal with
-- glowing cyan edges and a cyan light inside, a pale gold centre with an
-- eight-pointed star of light on each side, and two little stars circling
-- the back.
DESIGNS.starforged = function(b)
	local R = b.R
	local hy, hz = 0.92 * R, 0.95 * R
	b.core = octX(b, -0.72 * R, 0.72 * R, hy, hz, 0.24 * R, STAR.gold, "metal")
	local d = 0.04 * R
	for _, sx in { -1, 1 } do
		local rim = CAP_CHAMFER * R + GROW * d
		octX(b, sx * 0.72 * R, sx * R, R + d, R + d, rim, STAR.rim, "accent")
		octX(b, sx * R, sx * 1.6 * R, R, R, CAP_CHAMFER * R, STAR.cap, "metal")
	end
	facePlate(b, 1.6, 1, CAP_CHAMFER, STAR.plate)
	box(b, CFrame.identity, Vector3.new(3.0 * R, R, R), STAR.glow)
	for _, side in { -1, 1 } do
		for k, turn in { 0, math.pi / 4 } do
			local cf = CFrame.new(0, side * (hy + (0.005 + 0.006 * k) * R), 0)
				* CFrame.Angles(0, turn, 0)
			box(b, cf, Vector3.new(0.56 * R, 0.04 * R, 0.56 * R), STAR.star, "accent")
		end
	end
	local orbit: Spinner =
		{ center = CFrame.new(1.3 * R, 0, 0), speed = 1.6, indices = {}, locals = {} }
	for _, angle in { 0.5, 0.5 + math.pi } do
		local localCF = CFrame.Angles(angle, 0, 0) * CFrame.new(0, 1.42 * R, 0)
		ball(b, (orbit.center * localCF).Position, 0.18 * R, STAR.moon)
		table.insert(orbit.indices, #b.parts)
		table.insert(orbit.locals, localCF)
	end
	table.insert(b.spinners, orbit)
	b.bandAt = -0.52 * R
	knob(b, hz, STAR.gold.flat)
	shaft(b, hz, {
		stick = STAR.stick,
		round = 0.4,
		collar = STAR.gold,
		band = STAR.gold,
		pommel = STAR.plate,
	})
	b.faceOffset = 1.7 * R
	b.body = { x0 = -0.72 * R, x1 = 0.72 * R, hy = hy, hz = hz }
end

-- Mythic, the void breaker: blocky black glass outlined in violet light, a
-- violet eye on the striking face, and a crown of void shards at the back.
DESIGNS.void = function(b)
	local R = b.R
	local hy, hz = 0.9 * R, 0.98 * R
	b.core = octX(b, -0.72 * R, 0.6 * R, hy, hz, 0.14 * R, VOID.cap, "metal")
	rod(b, -0.92 * R, -0.7 * R, 0.74 * R, VOID.neck, "accent")
	octX(b, -1.46 * R, -0.9 * R, 0.96 * R, 0.96 * R, 0.3 * R, VOID.cap, "metal")
	facePlate(b, 1.46, 0.96, 0.3, VOID.plate)
	rod(b, -1.6 * R, -1.54 * R, 0.4 * R, VOID.eye, "face")
	rod(b, 0.58 * R, 0.78 * R, 0.66 * R, VOID.neck, "accent")
	octX(b, 0.76 * R, 1.16 * R, 0.84 * R, 0.84 * R, 0.28 * R, VOID.cap, "metal")
	for k, s in { { -28, 0.85 }, { 0, 1.15 }, { 28, 0.85 } } do
		local a = math.rad(s[1])
		local along = Vector3.new(math.cos(a), 0, math.sin(a))
		local root = Vector3.new(1.0 * R, (k - 2) * 0.01 * R, 0)
		local base = CFrame.fromMatrix(root, along, Vector3.yAxis:Cross(along))
		blade(b, base, s[2] * R, 0.55 * R, 0.4 * R, VOID.shard, "metal")
	end
	diamond(b, -0.06 * R, hy, 0.5 * R, VOID.stud, VOID.studTop)
	knob(b, hz, VOID.ring)
	shaft(b, hz, {
		stick = VOID.stick,
		round = 0.35,
		collar = VOID.cap,
		rings = VOID.ring,
		pommel = VOID.cap,
	})
	b.faceOffset = 1.6 * R
	b.body = { x0 = -0.72 * R, x1 = 0.6 * R, hy = hy, hz = hz }
end

-- Anything without a design of its own: a plain hammer in its colours.
local function generic(b: Builder, t: HammerTemplate)
	local R, hr = b.R, b.hr
	local material = if t.material then Config.MATERIAL_BY_ID[t.material] else nil
	local head = look(if material then material.robloxMaterial else "Metal", t.headColor)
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

-- Gold: a soft warm glow and the odd glint.
local function goldGlow(b: Builder)
	particles(b, {
		Color = ColorSequence.new(Color3.fromHex("#FFE7A0")),
		Rate = 2.5,
		Lifetime = NumberRange.new(0.3, 0.6),
		Speed = NumberRange.new(0, 0.3),
		Name = "Glints",
	})
	glowLight(b, "#FFC85A", 6, 0.5)
end
AURAS.sledge = goldGlow
AURAS.framer = goldGlow

-- Crackling blue sparks and a crystal-blue glow.
AURAS.thunder = function(b)
	particles(b, {
		Color = ColorSequence.new(Color3.fromHex("#9CC2FF")),
		Rate = 10,
		Lifetime = NumberRange.new(0.08, 0.2),
		Speed = NumberRange.new(2, 5),
	})
	glowLight(b, "#5C8DFF", 8, 1.1)
end

-- Drifting frost and a cold blue light.
AURAS.feather = function(b)
	particles(b, {
		Color = ColorSequence.new(Color3.fromHex("#D6EBFF")),
		Rate = 4,
		Lifetime = NumberRange.new(1, 1.6),
		Speed = NumberRange.new(0.2, 0.6),
		LightEmission = 0.6,
	})
	glowLight(b, "#7FB4FF", 7, 0.9)
end

-- Lava: embers rising and an orange glow.
local function embers(b: Builder)
	particles(b, {
		Color = ColorSequence.new(Color3.fromHex("#FFB15B"), Color3.fromHex("#FF4A1C")),
		Rate = 5,
		Lifetime = NumberRange.new(0.8, 1.5),
		Speed = NumberRange.new(0.4, 1.2),
		Acceleration = Vector3.new(0, 2.5, 0),
		Size = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.12 * b.s),
			NumberSequenceKeypoint.new(1, 0),
		}),
		Name = "Embers",
	})
	glowLight(b, "#FF7A30", 8, 1)
end
AURAS.titan = embers
AURAS.clockwork = embers

-- Starlight sparkles and a cool cyan glow.
AURAS.starforged = function(b)
	particles(b, {
		Color = ColorSequence.new(Color3.fromHex("#FFF3B0"), Color3.fromHex("#8CF2FF")),
		Rate = 9,
		Lifetime = NumberRange.new(0.6, 1.2),
		Speed = NumberRange.new(0.6, 1.6),
	})
	glowLight(b, "#BFF6FF", 10, 1.5)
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
-- sorted into roles by where they sit.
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

-- A painted mesh: the head grows with the hammer's size, as the built-in
-- designs' heads do, and the handle keeps its length.
local PAINTED: Look =
	{ material = Enum.Material.SmoothPlastic, color = Color3.new(1, 1, 1), transparency = 0 }

local function wear(part: MeshPart, m: MeshSource)
	-- dimmed on the bench by how bright its paint is (Client.Controllers.BenchTone)
	part:SetAttribute("ToneHammer", m.id)
	if m.look then
		m.look:Clone().Parent = part
	elseif m.colorMap then
		part.TextureID = m.colorMap
	end
end

-- While its paint loads a mesh shows bare: in the hammer's own colours
-- then, not white (the paint covers them once in).
local function unpainted(hex: string?): Look
	if not hex then
		return PAINTED
	end
	return {
		material = PAINTED.material,
		color = Color3.fromHex(hex),
		transparency = PAINTED.transparency,
	}
end

local function fromMesh(b: Builder, m: MeshSource)
	local s, info = b.s, m.info
	local template = Config.HAMMER_BY_ID[m.id]
	local painted = m.look ~= nil
	local head = m.head:Clone()
	head.Size = m.head.Size * s
	wear(head, m)
	add(
		b,
		head,
		CFrame.new(m.head.Position * s) * m.head.CFrame.Rotation,
		unpainted(if painted and template then template.headColor else nil),
		"face"
	)
	local grip = m.handle:Clone()
	wear(grip, m)
	add(
		b,
		grip,
		m.handle.CFrame,
		unpainted(if painted and template then template.handleColor else nil),
		"handle"
	)
	b.R = info.radius * s
	b.faceOffset = -info.face * s
	b.body = {
		x0 = info.body.x0 * s,
		x1 = info.body.x1 * s,
		hy = info.body.hy * s,
		hz = info.body.hz * s,
	}
	b.core = head
end

---------------------------------------------------------------------------
-- Built hammers (Logic/Build): the head of the head material's hammer, the
-- handle of the handle material's (cut short if it reached up into its own
-- head) and, where they meet, the socket of the sheet hammer the socket
-- material's hammer was made from (Meshy's socket on it), all from
-- Shared.SocketMesh's measurements. The socket's fitting is metal of
-- the socket material's rarity; its core wears the material's slab, and
-- its round glowing pieces the slab's glow.
---------------------------------------------------------------------------
type BuildSource = {
	parts: Types.BuildParts,
	head: MeshSource,
	handle: MeshSource,
}

local function buildSource(templateId: string): BuildSource?
	local parts = Build.fromId(templateId)
	if not parts then
		return nil
	end
	local headMat = Parts.parse(parts.head)
	local handleMat = Parts.parse(parts.handle)
	if not headMat or not handleMat then
		return nil
	end
	local headSrc = meshSource(headMat.hammer)
	local handleSrc = meshSource(handleMat.hammer)
	if not headSrc or not handleSrc then
		return nil
	end
	return { parts = parts, head = headSrc, handle = handleSrc }
end

local function socketPart(name: string): MeshPart?
	local folder = ReplicatedStorage:FindFirstChild(SOCKET_FOLDER)
	local part = folder and folder:FindFirstChild(name)
	return if part and part:IsA("MeshPart") then part else nil
end

local function socketLook(name: string): SurfaceAppearance?
	local folder = ReplicatedStorage:FindFirstChild(SOCKET_LOOKS)
	local appearance = folder and folder:FindFirstChild(name)
	return if appearance and appearance:IsA("SurfaceAppearance") then appearance else nil
end

-- The material's own small effects (flames, mist, motes...; see
-- Shared.MaterialFx) off a part made of it.
local function materialFx(b: Builder, part: BasePart, material: Types.MaterialDef?)
	if not material or b.preview then
		return
	end
	MaterialAura.onPart(part, material.id)
end

local function fromBuild(b: Builder, src: BuildSource)
	local s = b.s
	local hm, gm = src.head, src.handle
	local headMat = Parts.parse(src.parts.head)
	local handleMat = Parts.parse(src.parts.handle)
	local socketMat = Parts.parse(src.parts.socket)
	local headLook = Config.HAMMER_BY_ID[hm.id]
	local handleLook = Config.HAMMER_BY_ID[gm.id]

	-- the head, as its own hammer draws it
	local head = hm.head:Clone()
	head.Size = hm.head.Size * s
	wear(head, hm)
	add(
		b,
		head,
		CFrame.new(hm.head.Position * s) * hm.head.CFrame.Rotation,
		unpainted(if hm.look and headLook then headLook.headColor else nil),
		"face"
	)
	materialFx(b, head, headMat)
	local info = hm.info
	b.R = info.radius * s
	b.faceOffset = -info.face * s
	b.body = {
		x0 = info.body.x0 * s,
		x1 = info.body.x1 * s,
		hy = info.body.hy * s,
		hz = info.body.hz * s,
	}
	b.core = head

	-- the handle, moved so its centre line and top meet the head's
	local fh = SocketMesh.hammers[hm.id]
	local fg = SocketMesh.hammers[gm.id]
	local gripSource: MeshPart = gm.handle
	if fg and fg.trim and hm.id ~= gm.id then
		gripSource = socketPart(`HammerTrim_{gm.id}`) or gm.handle
	end
	local shift = Vector3.zero
	if fh and fg then
		shift =
			Vector3.new(fh.axis.X * s - fg.axis.X, fh.axis.Y * s - fg.axis.Y, fh.seat * s - fg.seat)
	end
	local grip = gripSource:Clone()
	wear(grip, gm)
	add(
		b,
		grip,
		CFrame.new(shift) * gripSource.CFrame,
		unpainted(if gm.look and handleLook then handleLook.handleColor else nil),
		"handle"
	)
	materialFx(b, grip, handleMat)

	-- the socket where they meet
	if not (socketMat and fh and fg) then
		return
	end
	local k = math.clamp(
		SocketMesh.grow * fg.collar / SocketMesh.c0,
		SocketMesh.scale[1],
		SocketMesh.scale[2]
	)
	local at = Vector3.new(fh.axis.X * s, fh.axis.Y * s, fh.socket * s)
	local fs = SocketMesh.hammers[socketMat.hammer]
	local kind = if fs and fs.base ~= "" then fs.base else SocketMesh.types[1]
	local order = Materials.rarity(socketMat).order
	local tier = SocketMesh.tiers[math.clamp(order, 1, #SocketMesh.tiers)]
	local slab = SlabSkin.look(socketMat.id)
	-- a material that glows though its slab look has no glow mask (a
	-- 70-sheet top glows only as drawn): its round Glow pieces glow in its tint
	local glowTint = if slab then SlabAsset.glows[socketMat.base or socketMat.id] else nil
	local base = Color3.fromHex(socketMat.color)
	for _, group in { "Fit", "Core", "Glow" } do
		local piece = socketPart(`Socket_{kind}_{group}`)
		if not piece then
			continue
		end
		local part = piece:Clone()
		part.Size = piece.Size * k
		local skin: Look
		if group == "Fit" then
			local fit = socketLook(`SocketFit{tier}`)
			if fit then
				fit:Clone().Parent = part
			end
			skin = { material = Enum.Material.Metal, color = Color3.new(1, 1, 1), transparency = 0 }
		else
			local glowing = group == "Glow" and glowTint ~= nil
			if slab and not glowing then
				local worn = slab:Clone()
				if group == "Core" then
					pcall(function()
						(worn :: any).EmissiveStrength = 0
					end)
				end
				worn.Parent = part
			end
			skin = {
				material = if slab
					then Enum.Material.SmoothPlastic
					else materialOf(socketMat.robloxMaterial),
				color = if slab then Color3.new(1, 1, 1) else base,
				transparency = 0,
			}
			if glowing then
				skin.material = Enum.Material.Neon
				skin.color = Color3.fromHex(glowTint :: string)
			elseif group == "Glow" and not slab then
				skin.material = Enum.Material.Neon
				skin.color = Color3.fromHex(socketMat.accent or socketMat.color)
			end
		end
		add(b, part, CFrame.new(at + piece.Position * k) * piece.CFrame.Rotation, skin, "accent")
		if group == "Core" then
			materialFx(b, part, socketMat)
		end
	end
end

---------------------------------------------------------------------------
-- The basic hammer (Config.BASIC_HAMMER; tools/slabs/basichammer.py): every
-- hammer is drawn with the same five meshes, which the server loads with
-- the block's (Server.Systems.SlabMeshes) into ReplicatedStorage[SlabSkin.
-- MESHES], on the slab's UV layout. Its head wears the head material's
-- slab look, its shaft the handle material's, and its cup, collar and grip
-- (the gold of the basic hammer) the socket material's. A material with a
-- look of the hammer's own (SlabSkin.partLook: zoomed out further than its
-- slab, worn at the hammer's edges) wears it instead, on the worn mesh of
-- that part (the same shape, its UVs on the hammer's own layout). A hammer that
-- isn't a build is its material's in all three (Build.fromTemplate). The
-- head and the cup grow with the hammer; the shaft and the grip keep
-- their size, and the collar moves down with the cup's foot.
--
-- Each part takes the shape its material picks (Shared.Logic.HammerForms:
-- a peened head, a hex handle, a crown socket...), uploaded with the rest
-- as `<part><form>` (HammerHeadPeen, WornHeadPeen); the basic part while
-- that mesh isn't in. Every shape keeps the striking face, the head's
-- middle, the cup's foot and the handle where the basic hammer has them.
---------------------------------------------------------------------------
local BASIC_PARTS = { "HammerHead", "HammerCup", "HammerShaft", "HammerCollar", "HammerGrip" }
-- at size 1 (basichammer.measure): the striking face's x and half size,
-- the middle block, and where the cup's foot is
local BASIC = {
	face = -1.2,
	radius = 0.56,
	body = { x0 = -0.56, x1 = 0.56, hy = 0.6144, hz = 0.64 },
	cupFoot = 1.2,
}

type BasicSource = {
	parts: Types.BuildParts,
	-- by mesh name: the basic parts, and each form of them that is in
	meshes: { [string]: MeshPart },
	-- the same parts on the hammer's own layout, by the plain mesh's name
	-- (missing until the meshes uploaded with them are loaded)
	worn: { [string]: MeshPart },
}

-- Which slot's material each part of the basic hammer is in.
local BASIC_SLOTS: { [string]: HammerForms.Slot } = {
	HammerHead = "head",
	HammerCup = "socket",
	HammerShaft = "handle",
	HammerCollar = "socket",
	HammerGrip = "socket",
}

-- Every shape a part comes in, the basic one ("") first.
local FORMS_OF: { [HammerForms.Slot]: { string } } = {
	head = HammerForms.HEAD,
	handle = HammerForms.HANDLE,
	socket = HammerForms.SOCKET,
}

local function basicSource(templateId: string): BasicSource?
	if not Config.BASIC_HAMMER then
		return nil
	end
	local folder = ReplicatedStorage:FindFirstChild(SlabSkin.MESHES)
	if not folder then
		return nil
	end
	local meshes: { [string]: MeshPart } = {}
	for _, name in BASIC_PARTS do
		local part = folder:FindFirstChild(name)
		if not (part and part:IsA("MeshPart")) then
			return nil
		end
		meshes[name] = part
	end
	local worn: { [string]: MeshPart } = {}
	for _, name in BASIC_PARTS do
		for _, form in FORMS_OF[BASIC_SLOTS[name]] do
			local plain = folder:FindFirstChild(name .. form)
			if form ~= "" and plain and plain:IsA("MeshPart") then
				meshes[name .. form] = plain
			end
			local part = folder:FindFirstChild("Worn" .. string.sub(name, #"Hammer" + 1) .. form)
			if part and part:IsA("MeshPart") then
				worn[name .. form] = part
			end
		end
	end
	return {
		parts = Build.fromId(templateId) or Build.fromTemplate(templateId),
		meshes = meshes,
		worn = worn,
	}
end

local function colorMapOf(material: Types.MaterialDef): string?
	return SlabAsset.colorMaps[string.match(material.id, "^([^+]+)") or material.id]
end

-- What part `name` of the basic hammer wears in `material`
-- (Shared.Logic.HammerDress), with the hammer's own look when that is it.
local function paintOf(
	src: BasicSource,
	name: string,
	material: Types.MaterialDef?
): (HammerDress.Paint, SurfaceAppearance?)
	local own = if material and src.worn[name] then SlabSkin.partLook(material.id) else nil
	local paint = HammerDress.paint({
		material = material ~= nil,
		own = own ~= nil,
		slab = material ~= nil and SlabSkin.look(material.id) ~= nil,
		map = material ~= nil and colorMapOf(material) ~= nil,
	})
	return paint, own
end

-- What every part of a basic hammer wears, as a key: it changes once a
-- look a part was waiting for arrives.
local function basicKey(src: BasicSource): string
	local paints: { HammerDress.Paint } = {}
	for _, name in BASIC_PARTS do
		local material = Parts.parse((src.parts :: any)[BASIC_SLOTS[name]])
		table.insert(paints, (paintOf(src, name, material)))
	end
	return HammerDress.key(paints)
end

-- A part of the basic hammer in a material, as `paint` says: its own look
-- (`own`, on a worn mesh), its slab look, its slab colour map as a plain
-- texture, or the material's own colour.
local function dress(
	part: MeshPart,
	material: Types.MaterialDef?,
	paint: HammerDress.Paint,
	own: SurfaceAppearance?
): Look
	if not material then
		return PAINTED
	end
	-- dimmed on the bench by how bright the slab's paint is (Client.Controllers.BenchTone)
	part:SetAttribute("ToneSlab", material.id)
	if paint == "own" and own then
		-- its paint is the hammer's own look, not the slab's (Client.Controllers.TexturePreload)
		part:SetAttribute("OwnLook", true)
		own:Clone().Parent = part
		return PAINTED
	end
	local slab = if paint == "slab" then SlabSkin.look(material.id) else nil
	if slab then
		slab:Clone().Parent = part
		return PAINTED
	end
	local colorMap = if paint == "map" then colorMapOf(material) else nil
	if colorMap then
		part.TextureID = colorMap
		return PAINTED
	end
	return {
		material = materialOf(material.robloxMaterial),
		color = Color3.fromHex(material.color),
		transparency = 0,
	}
end

local function fromBasic(b: Builder, src: BasicSource)
	local s = b.s
	local headMat = Parts.parse(src.parts.head)
	local handleMat = Parts.parse(src.parts.handle)
	local socketMat = Parts.parse(src.parts.socket)
	local drop = (s - 1) * BASIC.cupFoot

	local function piece(
		name: string,
		material: Types.MaterialDef?,
		grow: number,
		shift: number,
		role: Role
	): BasePart
		-- the material's shape of the part, on the worn mesh where the
		-- material has a look of the hammer's own; the basic shape while
		-- the form's mesh isn't in
		local paint, own = paintOf(src, name, material)
		local form = if material then HammerForms.form(material, BASIC_SLOTS[name]) else ""
		local template = if own
			then src.worn[name .. form] or src.worn[name]
			else src.meshes[name .. form] or src.meshes[name]
		local part = template:Clone()
		for _, child in part:GetChildren() do
			child:Destroy()
		end
		-- which basic piece it is, whichever mesh it was cut from (part previews)
		part:SetAttribute("Piece", name)
		part.Size = template.Size * grow
		local skin = dress(part, material, paint, own)
		local at = template.Position * grow + Vector3.new(0, 0, shift)
		local cf = CFrame.new(at) * template.CFrame.Rotation
		add(b, part, cf, skin, role)
		-- a glowing material's film (Client.LiveLook), posed with the rest
		local shell = if material then LiveLook.shell(part, material.id) else nil
		if shell then
			add(
				b,
				shell,
				cf,
				{ material = Enum.Material.Neon, color = shell.Color, transparency = 1 }
			)
			shell.Parent = part
		end
		return part
	end

	local head = piece("HammerHead", headMat, s, 0, "face")
	local cup = piece("HammerCup", socketMat, s, 0, "accent")
	local grip = piece("HammerShaft", handleMat, 1, 0, "handle")
	piece("HammerCollar", socketMat, 1, drop, "accent")
	piece("HammerGrip", socketMat, 1, 0, "accent")
	materialFx(b, head, headMat)
	materialFx(b, grip, handleMat)
	materialFx(b, cup, socketMat)

	b.R = BASIC.radius * s
	b.faceOffset = -BASIC.face * s
	b.body = {
		x0 = BASIC.body.x0 * s,
		x1 = BASIC.body.x1 * s,
		hy = BASIC.body.hy * s,
		hz = BASIC.body.hz * s,
	}
	b.core = head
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
-- Runs last, after any aura.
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
function HammerModel.key(templateId: string, size: number): string
	local basic = basicSource(templateId)
	local source = if basic
		then "|basic|" .. basicKey(basic)
		elseif buildSource(templateId) then (if socketPart(`Socket_{SocketMesh.types[1]}_Fit`)
			then "|built"
			else "|bare")
		elseif meshSource(templateId) then "|mesh"
		elseif librarySource(templateId) then "|lib"
		else ""
	return templateId .. "|" .. tostring(math.floor(size * 100 + 0.5)) .. source
end

-- Builds a hammer with its parts in hammer space (head centre at the origin).
-- `preview` leaves out lights and particles, for ViewportFrames; `detailed`
-- adds close-up wear to a built-in design's head (your own bench's hammer).
function HammerModel.build(
	templateId: string,
	size: number,
	preview: boolean?,
	detailed: boolean?
): Built
	local basic = basicSource(templateId)
	local built = if basic then nil else buildSource(templateId)
	local parts = Build.fromId(templateId)
	local template: HammerTemplate
	if parts and (basic or built) then
		template = Build.template(parts)
	elseif parts then
		-- the meshes aren't here yet: the head material's own hammer for now
		local headMat = Parts.parse(parts.head)
		template = (headMat and Config.HAMMER_BY_ID[headMat.hammer])
			or Config.HAMMER_BY_ID[Config.STARTER_HAMMER]
	else
		template = Config.HAMMER_BY_ID[templateId] or Config.HAMMER_BY_ID[Config.STARTER_HAMMER]
	end
	local s = math.clamp(size, 0.5, MAX_SIZE)
	local mesh = if basic then nil elseif built then built.head else meshSource(template.id)
	local source = if basic or mesh then nil else librarySource(template.id)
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
		edges = {},
		painted = false,
		hold = nil,
		clear = nil,
		gripEnd = nil,
		bandAt = nil,
	}
	if basic then
		fromBasic(b, basic)
		b.painted = true
	elseif built then
		fromBuild(b, built)
		b.painted = true
	elseif mesh then
		fromMesh(b, mesh)
		b.painted = true
	elseif source then
		fromLibrary(b, source)
	else
		local design = DESIGNS[template.id]
		if design then
			design(b, template)
			b.painted = true
		else
			generic(b, template)
		end
	end
	local aura = if built or basic then nil else AURAS[template.id]
	if aura then
		aura(b)
	end
	if not source and not b.painted then
		weather(b)
	end
	if not source and not mesh and not basic and detailed and not b.preview then
		detail(b)
	end

	local core = b.core or b.parts[1]
	local coreIndex = table.find(b.parts, core) or 1
	for _, inst in b.effects do
		inst.Parent = core
	end
	local cframes = table.create(#b.parts, CFrame.identity)
	local basicHandle = if basic then Parts.parse(basic.parts.handle) else nil
	local handleColor = if basicHandle
		then Color3.fromHex(basicHandle.color)
		elseif built then Color3.fromHex(
			(Config.HAMMER_BY_ID[built.handle.id] or template).handleColor
		)
		elseif mesh then Color3.fromHex(template.handleColor)
		else Color3.fromHex("#8A6A4A")
	for i, part in b.parts do
		if mesh or basic then
			break
		end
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
	return HammerModel.build(Hammers.template(hammer).id, Hammers.size(hammer), preview)
end

-- A template's drawn size (Hammers.size, from its rarity).
function HammerModel.sizeOf(templateId: string): number
	local parts = Build.fromId(templateId)
	local template = if parts then Build.template(parts) else Config.HAMMER_BY_ID[templateId]
	local rarity = template and Config.RARITY_BY_ID[template.rarity]
	-- a loop's rarity (Config.LOOP_*) draws as large as the base track's rarest
	return 1 + 0.05 * (math.min(if rarity then rarity.order else 1, #Config.RARITIES) - 1)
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

local function frame(built: Built, camera: Camera, aspect: number, pose: CFrame?): (Vector3, number)
	local turn = pose or ICON_POSE
	local minV = Vector3.one * math.huge
	local maxV = -minV
	for i, part in built.parts do
		local cf = turn * built.offsets[i]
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

local function newViewport(): (ViewportFrame, Camera)
	local viewport = Instance.new("ViewportFrame")
	viewport.BackgroundTransparency = 1
	viewport.Ambient = Color3.fromRGB(128, 120, 114)
	viewport.LightColor = Color3.fromRGB(255, 243, 226)
	viewport.LightDirection = Vector3.new(-0.55, -1, -0.75)
	local camera = Instance.new("Camera")
	camera.Parent = viewport
	viewport.CurrentCamera = camera
	return viewport, camera
end

-- A ViewportFrame showing the hammer. `aspect` is the frame's width / height.
function HammerModel.preview(hammer: HammerData, aspect: number): (ViewportFrame, Preview)
	local viewport, camera = newViewport()
	local built = HammerModel.fromData(hammer, true)
	built.model.Parent = viewport
	local center, distance = frame(built, camera, aspect)
	-- its materials' glow, overlays and drifting colour (Client.LiveLook)
	LiveLook.scan(viewport)
	return viewport, { built = built, camera = camera, center = center, distance = distance }
end

-- The basic hammer's pieces that show each slot on its own, and how they
-- are turned (the Hammer page's part pictures, after its reference: the
-- head a block seen from the front left and a little above, the handle a
-- rod with its two end rings leaning to the right, the socket a cup seen
-- from a little above).
local SLOT_PIECES: { [string]: { [string]: boolean } } = {
	head = { HammerHead = true },
	handle = { HammerShaft = true, HammerCollar = true, HammerGrip = true },
	socket = { HammerCup = true },
}
local PIECE_POSES: { [string]: CFrame } = {
	head = CFrame.Angles(math.rad(16), math.rad(-28), 0),
	handle = CFrame.Angles(math.rad(14), 0, 0) * CFrame.Angles(0, 0, math.rad(-42)),
	socket = CFrame.Angles(math.rad(24), math.rad(-18), 0),
}

-- A ViewportFrame showing only `slot`'s piece of `hammer`, in that slot's
-- material (no pieces for hammers that aren't the basic hammer: then the
-- whole hammer).
function HammerModel.partPreview(
	hammer: HammerData,
	slot: string,
	aspect: number
): (ViewportFrame, Preview)
	local viewport, camera = newViewport()
	local built = HammerModel.fromData(hammer, true)
	local keep = SLOT_PIECES[slot] or {}
	local parts: { BasePart } = {}
	local offsets: { CFrame } = {}
	for i, part in built.parts do
		local holder = part.Parent
		local piece = part:GetAttribute("Piece")
			or (if holder and holder:IsA("BasePart") then holder:GetAttribute("Piece") else nil)
		if typeof(piece) == "string" and keep[piece] then
			table.insert(parts, part)
			table.insert(offsets, built.offsets[i])
		end
	end
	if #parts > 0 then
		for _, part in built.parts do
			if not table.find(parts, part) and part.Parent then
				part:Destroy()
			end
		end
		built.parts = parts
		built.offsets = offsets
		built.cframes = table.create(#parts, CFrame.identity)
		built.spinners = {}
		built.rainbow = {}
		if not table.find(parts, built.core) then
			built.core = parts[1]
		end
	end
	built.model.Parent = viewport
	local center, distance =
		frame(built, camera, aspect, if #parts > 0 then PIECE_POSES[slot] else nil)
	LiveLook.scan(viewport)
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
