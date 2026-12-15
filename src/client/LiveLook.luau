--!strict
-- Draws a material's life (Shared.MaterialLive) on a part made of it:
--   * a faint glow: a Neon film just over the part, breathing, fluttering
--     like a flame or humming with storm flashes, and in the world a dim
--     PointLight of the same colour on what is round it. Even over the whole
--     part, so nothing glows in streaks;
--   * a drifting overlay: soft clouds, round blobs or specks (white images,
--     tinted) on each face as Textures, sliding slowly;
--   * see-through: the part's Transparency (half as much on a hammer's
--     parts, whose insides would show), and a see-through slab in the
--     world casts no shadow;
--   * in the menus, the drifting colour (in the world Client.Controllers.
--     BenchTone drifts it, on top of its dimming).
-- Client.Controllers.LiveLooks finds the slabs and hammer parts in the
-- Workspace; the menus' big previews ask for theirs (LiveLook.scan). One
-- Heartbeat moves them all, 20 times a second, and a storm's glow every
-- frame, so its flashes ease in and out smoothly.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage.Shared
local MaterialLive = require(Shared.MaterialLive)
local TextureIds = require(Shared.TextureIds)

local LiveLook = {}

-- what a part is: a slab (the bench's block, its halves and stand-ins, a
-- menu's cube) or a part of a hammer
export type Kind = "slab" | "part"

LiveLook.SHELL = "LiveShell"
local LIGHT = "LiveLight"
local FLOW = "LiveFlow"

-- the slab on the bench is this long (studs): overlays and lights scale to it
local SLAB_LENGTH = 7.92
-- the glow film's opacity and the light's brightness at full strength
local SHELL_MAX = 0.16
local LIGHT_MAX = 1.1
-- how often the looks move (per second)
local RATE = 20
-- a part in the world further than this from the camera (studs) rests
local NEAR = 90
-- a hammer part's face narrower than this (studs) gets no overlay
local MIN_FACE = 0.25

local SLAB_FACES = {
	Enum.NormalId.Top,
	Enum.NormalId.Front,
	Enum.NormalId.Back,
	Enum.NormalId.Left,
	Enum.NormalId.Right,
}
local ALL_FACES = Enum.NormalId:GetEnumItems()

type Entry = {
	part: BasePart,
	live: MaterialLive.Live,
	phase: number,
	kind: Kind,
	menu: boolean, -- in a menu's ViewportFrame
	shell: BasePart?,
	light: PointLight?,
	textures: { Texture },
	studs: number, -- the overlay's tile, studs
	speed: number, -- and how fast it slides, studs per second
	clear: number, -- the least Transparency it keeps (0: opaque)
	look: SurfaceAppearance?, -- drifting colour (menus only)
	gui: GuiObject?, -- the menu's ViewportFrame
	resting: boolean, -- last drawn unseen: nothing to write until it shows
	seen: number, -- how much of it showed when last drawn, 0..1
}

local entries: { [BasePart]: Entry } = {}
-- the entries whose glow is a storm's: drawn every frame, so a flash eases
-- in and out smoothly (the rest move RATE times a second)
local storms: { [BasePart]: Entry } = {}
local loop: RBXScriptConnection? = nil

-- the part's size relative to a slab's, for overlays and lights
local function scaleOf(part: BasePart): number
	local s = part.Size
	return math.clamp(math.max(s.X, s.Y, s.Z) / SLAB_LENGTH, 0.25, 1)
end

-- A Neon film just over `part` for a glowing material (nil for one that
-- doesn't glow): a copy of its shape a little larger, see-through until the
-- glow fills it in. Client.HammerModel adds it to a hammer's own parts so it
-- moves with them; a slab's is welded on (LiveLook.track).
function LiveLook.shell(part: BasePart, materialId: string): BasePart?
	local live = MaterialLive.get(materialId)
	local glow = live and live.glow
	if not glow then
		return nil
	end
	local shell = part:Clone()
	if not shell then
		return nil
	end
	shell:ClearAllChildren()
	for name in shell:GetAttributes() do
		shell:SetAttribute(name, nil)
	end
	for _, tag in shell:GetTags() do
		shell:RemoveTag(tag)
	end
	shell.Name = LiveLook.SHELL
	shell.Material = Enum.Material.Neon
	shell.Color = Color3.fromHex(glow.color)
	shell.Transparency = 1
	shell.Reflectance = 0
	shell.CastShadow = false
	shell.CanCollide = false
	shell.CanQuery = false
	shell.CanTouch = false
	shell.Massless = true
	if shell:IsA("MeshPart") then
		shell.TextureID = ""
	end
	local s = part.Size
	local grow = math.clamp(math.min(s.X, s.Y, s.Z) * 0.08, 0.015, 0.05)
	shell.Size = s + Vector3.one * grow
	return shell
end

local function child(part: BasePart, name: string, class: string): Instance?
	local found = part:FindFirstChild(name)
	return if found and found:IsA(class) then found else nil
end

-- whether a menu's preview is on screen (each ancestor shown, its
-- ScreenGui on); worked out once a step for each preview
local shownNow: { [GuiObject]: boolean } = {}

local function onScreen(gui: GuiObject): boolean
	local known = shownNow[gui]
	if known ~= nil then
		return known
	end
	local shown = true
	local at: Instance? = gui
	while at do
		if at:IsA("GuiObject") then
			if not at.Visible then
				shown = false
				break
			end
		elseif at:IsA("LayerCollector") then
			shown = at.Enabled
			break
		end
		at = at.Parent
	end
	shownNow[gui] = shown
	return shown
end

-- draws an entry unseen: no glow, no light, no overlay
local function rest(e: Entry)
	if e.shell then
		e.shell.Transparency = 1
	end
	if e.light then
		e.light.Enabled = false
	end
	for _, texture in e.textures do
		texture.Transparency = 1
	end
	e.resting = true
end

-- The glow film and light of an entry showing `seen` (0..1), at time `t`.
local function drawGlow(e: Entry, t: number, seen: number, hide: number)
	local glow = e.live.glow
	if not glow then
		return
	end
	local k = glow.strength * MaterialLive.level(glow, t, e.phase)
	local shell = e.shell
	if shell then
		shell.Transparency = 1 - SHELL_MAX * k * seen
		shell.LocalTransparencyModifier = hide
		if e.menu then
			shell.CFrame = e.part.CFrame
		end
	end
	local light = e.light
	if light then
		light.Brightness = LIGHT_MAX * k * seen
		light.Enabled = true
	end
end

-- Every storm glow on show, each frame.
local function stepStorms()
	if not next(storms) then
		return
	end
	local t = os.clock()
	for _, e in storms do
		if not e.resting and e.seen > 0 and e.part.Parent then
			drawGlow(e, t, e.seen, e.part.LocalTransparencyModifier)
		end
	end
end

local function stepAll()
	local t = os.clock()
	local camera = Workspace.CurrentCamera
	local eye = if camera then camera.CFrame.Position else nil
	table.clear(shownNow)
	-- what is gone first, so nothing below can keep it
	for part in entries do
		if not part.Parent then
			entries[part] = nil
			storms[part] = nil
		end
	end
	for part, e in entries do
		-- see-through: what shows it sets its Transparency to 0 again, what
		-- fades it out takes it on up from there (LiveLook.floor)
		local floor = e.clear
		local tr = part.Transparency
		if tr < floor then
			part.Transparency = floor
			tr = floor
		end
		local fade = math.clamp((tr - floor) / (1 - floor), 0, 1)
		local hide = part.LocalTransparencyModifier
		local seen = (1 - hide) * (1 - fade)
		local away = if e.menu
			then e.gui ~= nil and not onScreen(e.gui :: GuiObject)
			else eye ~= nil and (part.Position - eye).Magnitude > NEAR
		if seen < 0.01 or away then
			seen = 0
		end
		e.seen = seen
		if seen == 0 then
			if not e.resting then
				rest(e)
			end
			continue
		end
		e.resting = false
		local live = e.live
		drawGlow(e, t, seen, hide)
		local flow = live.flow
		if flow and #e.textures > 0 then
			-- from the clock, so the block that takes over from another of
			-- the same material carries on where it was
			local run, studs = e.speed * t, e.studs
			local u = (math.cos(flow.angle) * run + e.phase * studs) % studs
			local v = (math.sin(flow.angle) * run + e.phase * 0.61 * studs) % studs
			local swell = 0.75 + 0.25 * math.sin(t * 0.45 + e.phase * 2 * math.pi)
			local clear = 1 - flow.opacity * swell * seen * (if e.kind == "part" then 0.7 else 1)
			for _, texture in e.textures do
				texture.OffsetStudsU = u
				texture.OffsetStudsV = v
				texture.Transparency = clear
			end
		end
		local shift = live.shift
		local look = e.look
		if shift and look then
			local r, g, b = MaterialLive.tint(shift, t, e.phase)
			look.Color = Color3.new(r, g, b)
		end
	end
end

local function ensureLoop()
	if loop then
		return
	end
	local acc = 0
	loop = RunService.Heartbeat:Connect(function(dt: number)
		acc += dt
		if acc >= 1 / RATE then
			acc = 0
			stepAll()
		end
		stepStorms()
	end)
end

-- Brings `part` (made of `materialId`) to life, once; a material that
-- stays as painted is left alone. Safe to call again for the same part.
-- `menu`: it is in a ViewportFrame (no light reaches there; its colour
-- drifts here, not in Client.Controllers.BenchTone). `gui`: the menu's
-- ViewportFrame, so the look rests while it is off screen.
function LiveLook.track(
	part: BasePart,
	materialId: string,
	kind: Kind,
	menu: boolean?,
	gui: GuiObject?
)
	if entries[part] or part.Name == LiveLook.SHELL then
		return
	end
	local live = MaterialLive.get(materialId)
	if not live then
		return
	end
	local scale = scaleOf(part)
	local e: Entry = {
		part = part,
		live = live,
		phase = MaterialLive.phase(materialId),
		kind = kind,
		menu = menu == true,
		shell = nil,
		light = nil,
		textures = {},
		studs = 1,
		speed = 0,
		clear = 0,
		look = nil,
		gui = gui,
		resting = false,
		seen = 0,
	}

	local glow = live.glow
	if glow then
		-- a hammer's own parts come with theirs (Client.HammerModel)
		local shell = child(part, LiveLook.SHELL, "BasePart") :: BasePart?
		if not shell then
			shell = LiveLook.shell(part, materialId)
			if shell then
				shell.CFrame = part.CFrame
				if menu then
					shell.Anchored = true
				else
					shell.Anchored = false
					local weld = Instance.new("WeldConstraint")
					weld.Part0 = part
					weld.Part1 = shell
					weld.Parent = shell
				end
				shell.Parent = part
			end
		end
		e.shell = shell
		-- a light on what is round it (lights don't reach into menus): off a
		-- slab, and off a hammer's head but not its thin pieces
		local size = part.Size
		if not menu and (kind == "slab" or math.min(size.X, size.Y, size.Z) >= 0.6) then
			local light = child(part, LIGHT, "PointLight") :: PointLight?
			if not light then
				local made = Instance.new("PointLight")
				made.Name = LIGHT
				made.Color = Color3.fromHex(glow.color)
				made.Range = math.clamp(SLAB_LENGTH * scale * 0.9, 2.5, 8)
				made.Shadows = false
				made.Brightness = 0
				made.Parent = part
				light = made
			end
			e.light = light
		end
	end

	local flow = live.flow
	local image = flow and TextureIds[flow.texture]
	if flow and image then
		-- smaller on a smaller part, but never so small that a face shows
		-- the image twice; it slides as fast for its size either way
		local size = part.Size
		e.studs = math.max(flow.studs * scale, flow.span * math.max(size.X, size.Y, size.Z))
		e.speed = flow.speed * e.studs / flow.studs
		local faces = if kind == "slab" then SLAB_FACES else ALL_FACES
		for _, face in faces do
			-- a hammer's thin pieces have faces too narrow to show one
			local across = if face == Enum.NormalId.Top or face == Enum.NormalId.Bottom
				then math.min(size.X, size.Z)
				elseif face == Enum.NormalId.Left or face == Enum.NormalId.Right then math.min(
					size.Z,
					size.Y
				)
				else math.min(size.X, size.Y)
			if kind == "part" and across < MIN_FACE then
				continue
			end
			local name = `{FLOW}{face.Name}`
			local texture = child(part, name, "Texture") :: Texture?
			if not texture then
				local made = Instance.new("Texture")
				made.Name = name
				made.Texture = image
				made.Face = face
				made.Color3 = Color3.fromHex(flow.color)
				made.StudsPerTileU = e.studs
				made.StudsPerTileV = e.studs
				made.Transparency = 1
				made.ZIndex = 2
				made.Parent = part
				texture = made
			end
			table.insert(e.textures, texture :: Texture)
		end
	end

	local clear = live.clear
	if clear then
		e.clear = if kind == "part" then clear * 0.5 else clear
		if part.Transparency < e.clear then
			part.Transparency = e.clear
		end
		-- A see-through slab casts no shadow. Its shadow falls on the plank
		-- right under it, which shows through it, and the bench light's
		-- shadow there shimmers as the camera moves (request: "slabs of
		-- transparent materials sometimes flicker the bottom").
		if kind == "slab" and not e.menu then
			part.CastShadow = false
		end
	end

	if menu and live.shift then
		local look = part:FindFirstChildOfClass("SurfaceAppearance")
		-- its Color is new in the engine: drift it only where it can be set
		if look and pcall(function()
			look.Color = look.Color
		end) then
			e.look = look
		end
	end

	entries[part] = e
	if live.glow and live.glow.pulse == "storm" then
		storms[part] = e
	end
	ensureLoop()
end

-- The material a part is made of, from what Shared.SlabSkin and
-- Client.HammerModel mark it with, and what it is.
function LiveLook.materialOf(part: BasePart): (string?, Kind)
	local slab = part:GetAttribute("SkinMaterial")
	if type(slab) == "string" then
		return slab, "slab"
	end
	local piece = part:GetAttribute("ToneSlab")
	if type(piece) == "string" then
		return piece, "part"
	end
	return nil, "part"
end

-- Every slab, cube and hammer part in a menu preview under `root` (a
-- ViewportFrame) comes alive.
function LiveLook.scan(root: Instance)
	local gui = if root:IsA("GuiObject") then root else root:FindFirstAncestorWhichIsA("GuiObject")
	for _, inst in root:GetDescendants() do
		if inst:IsA("BasePart") and inst.Name ~= LiveLook.SHELL then
			local id, kind = LiveLook.materialOf(inst)
			if id then
				LiveLook.track(inst, id, kind, true, gui)
			end
		end
	end
end

-- The least Transparency `part` keeps for its material (0 for an opaque
-- one). What fades a part out goes from there: floor + (1 - floor) * fade.
function LiveLook.floor(part: BasePart): number
	local e = entries[part]
	return if e then e.clear else 0
end

-- Hides or shows a part's overlays and light at once, with the part
-- (LocalTransparencyModifier reaches neither); the glow film is a part,
-- hidden with the rest by whoever hides them.
function LiveLook.hide(part: BasePart, modifier: number)
	for _, item in part:GetChildren() do
		if item:IsA("Decal") then
			if string.sub(item.Name, 1, #FLOW) == FLOW then
				item.LocalTransparencyModifier = modifier
			end
		elseif item:IsA("PointLight") and item.Name == LIGHT and modifier >= 1 then
			item.Enabled = false
		end
	end
end

-- How many parts are alive now (for checks in Studio).
function LiveLook.count(): number
	local n = 0
	for _ in entries do
		n += 1
	end
	return n
end

return LiveLook
