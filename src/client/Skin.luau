--!strict
-- Lays the menus' forge-made faces (Shared.Logic.SkinLook) on buttons and
-- the backs under sliding highlights: a "Skin" layer under the frame's
-- other children holding a soft drop shadow, the texture cut to the
-- frame's size, and the wash with the bevel's bands over it. It follows
-- the frame's size and corners, and changes face when the frame's look
-- does. The face is opaque, so the frame's own fill no longer shows.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local SkinLook = require(Shared.Logic.SkinLook)
local TextureIds = require(Shared.TextureIds)

local Skin = {}

-- Skin layers carry this attribute: Client.Motion's hover light goes over
-- them, not under.
Skin.UNDERLAY = "Underlay"

-- the drop shadow's image: UiShade, a white disc fading to nothing at its
-- rim, drawn nine-slice from its 128-px corner
local SHADE_NATIVE = 128

type Parts = {
	holder: Frame,
	drop: ImageLabel,
	grain: ImageLabel,
	tint: Frame,
	gradient: UIGradient,
	corners: { UICorner },
	name: SkinLook.Name,
	display: number?,
	seed: number,
	scale: () -> number,
	height: number, -- the height its tint was last built for
	see: number, -- the texture's own see-through-ness
	sized: RBXScriptConnection?,
}

local faced: { [GuiObject]: Parts } = setmetatable({}, { __mode = "k" }) :: any

local function tintOf(skin: SkinLook.Skin, height: number): (ColorSequence, NumberSequence)
	local stops = SkinLook.tint(skin, height)
	local colors, alphas = {}, {}
	for i, s in stops do
		colors[i] = ColorSequenceKeypoint.new(s.t, Color3.fromRGB(s.r, s.g, s.b))
		alphas[i] = NumberSequenceKeypoint.new(s.t, 1 - s.a)
	end
	return ColorSequence.new(colors), NumberSequence.new(alphas)
end

-- The corner radius `frame` is drawn with, in screen px.
local function cornerOf(frame: GuiObject, parts: Parts): number
	local corner = parts.corners[1]
	if not corner then
		return 0
	end
	local size = frame.AbsoluteSize
	local radius = corner.CornerRadius
	return radius.Scale * math.min(size.X, size.Y) + radius.Offset
end

local function fit(frame: GuiObject, parts: Parts)
	local skin = SkinLook.SKINS[parts.name]
	local k = math.max(parts.scale(), 1e-3)
	local size = frame.AbsoluteSize
	local w, h = size.X / k, size.Y / k
	if w < 1 or h < 1 then
		return
	end
	if skin.plate then
		-- a painted plate: its round ends become the frame's corners (a
		-- square-cornered frame gets a little rounding of its own)
		local corner = cornerOf(frame, parts)
		if corner < 1 then
			corner = size.Y * 0.3
		end
		parts.grain.SliceScale = SkinLook.plateScale(size.X, size.Y, corner)
	else
		local ox, oy, cw, ch = SkinLook.crop(skin, w, h, parts.seed, parts.display)
		parts.grain.ImageRectOffset = Vector2.new(ox, oy)
		parts.grain.ImageRectSize = Vector2.new(cw, ch)
	end
	-- the bands stay their thickness in px: rebuild the tint when the
	-- height has moved by more than a little
	if not skin.plate and math.abs(h - parts.height) > 1.5 then
		parts.height = h
		parts.gradient.Color, parts.gradient.Transparency = tintOf(skin, h)
	end
	-- the drop shadow hugs the face (request: "the featherboxing behind them
	-- is squarish and too big"): its fade's corners are the face's own
	-- corners grown by the spread, so its edge runs round the face's round
	-- ends instead of squaring them off, and it reaches only `blur` past them
	local drop = skin.drop
	local spread = drop.blur * k
	local round = cornerOf(frame, parts)
	if skin.plate then
		round = math.min(if round < 1 then size.Y * 0.3 else round, size.Y / 2, size.X / 2)
	end
	local reach = math.min(round + spread, math.min(size.X, size.Y) / 2 + spread)
	parts.drop.Size = UDim2.new(1, 2 * spread, 1, 2 * spread)
	parts.drop.Position = UDim2.new(0.5, 0, 0.5, drop.y * k)
	parts.drop.SliceScale = math.max(reach, 1) / SHADE_NATIVE
end

local function copyCorner(from: UICorner?, to: Instance, list: { UICorner })
	local corner = Instance.new("UICorner")
	if from then
		corner.CornerRadius = from.CornerRadius
		from:GetPropertyChangedSignal("CornerRadius"):Connect(function()
			corner.CornerRadius = from.CornerRadius
		end)
	else
		corner.CornerRadius = UDim.new(0, 0)
	end
	corner.Parent = to
	table.insert(list, corner)
end

local function setFace(parts: Parts, name: SkinLook.Name)
	local skin = SkinLook.SKINS[name]
	parts.name = name
	parts.grain.Image = TextureIds[skin.image] or ""
	parts.drop.ImageTransparency = 1 - skin.drop.alpha
	parts.height = -100 -- rebuild the tint at the next fit
	local plate = SkinLook.PLATE
	if skin.plate then
		-- the plate is drawn whole, nine-slice, with no corners cut (its
		-- painted ends are the corners) and no wash over it
		parts.grain.ScaleType = Enum.ScaleType.Slice
		-- selene: allow(undefined_variable) -- Roblox's Rect, missing from selene's std
		parts.grain.SliceCenter = Rect.new(plate.x0, plate.y0, plate.x1, plate.y1)
		parts.grain.ImageRectOffset = Vector2.zero
		parts.grain.ImageRectSize = Vector2.zero
		parts.tint.Visible = false
		for _, corner in parts.corners do
			corner.Parent = nil
		end
	else
		parts.grain.ScaleType = Enum.ScaleType.Stretch
		parts.tint.Visible = true
		parts.corners[1].Parent = parts.grain
		parts.corners[2].Parent = parts.tint
	end
end

-- Faces `frame` with `name`'s surface (again, if it has one: then only the
-- face changes). `display` overrides the texture's size; `seed` picks its
-- part of the texture (default: from the frame's name and its parent's);
-- `scale` gives screen px per reference px (default Forge's, passed in by
-- the caller to keep this module free of Forge). `see` leaves the texture
-- that see-through (0..1).
function Skin.apply(
	frame: GuiObject,
	name: SkinLook.Name,
	scale: () -> number,
	options: { display: number?, seed: string?, see: number? }?
): Frame
	local existing = faced[frame]
	if existing then
		if existing.name ~= name then
			setFace(existing, name)
			fit(frame, existing)
		end
		return existing.holder
	end
	local opts = options or {}
	local z = frame.ZIndex
	local holder = Instance.new("Frame")
	holder.Name = "Skin"
	holder.BackgroundTransparency = 1
	holder.BorderSizePixel = 0
	holder.Size = UDim2.fromScale(1, 1)
	holder.ZIndex = z - 3
	holder:SetAttribute(Skin.UNDERLAY, true)

	local drop = Instance.new("ImageLabel")
	drop.Name = "Drop"
	drop.AnchorPoint = Vector2.new(0.5, 0.5)
	drop.BackgroundTransparency = 1
	drop.Image = TextureIds.UiShade or ""
	drop.ImageColor3 = Color3.new(0, 0, 0)
	drop.ScaleType = Enum.ScaleType.Slice
	-- selene: allow(undefined_variable) -- Roblox's Rect, missing from selene's std
	drop.SliceCenter = Rect.new(127, 127, 129, 129)
	drop.ZIndex = 1
	drop.Parent = holder

	local grain = Instance.new("ImageLabel")
	grain.Name = "Grain"
	grain.BackgroundTransparency = 1
	grain.Size = UDim2.fromScale(1, 1)
	grain.ScaleType = Enum.ScaleType.Stretch
	grain.ImageTransparency = opts.see or 0
	grain.ZIndex = 2
	grain.Parent = holder

	local tint = Instance.new("Frame")
	tint.Name = "Tint"
	tint.BackgroundColor3 = Color3.new(1, 1, 1)
	tint.BorderSizePixel = 0
	tint.Size = UDim2.fromScale(1, 1)
	tint.ZIndex = 1
	tint.Parent = grain
	local gradient = Instance.new("UIGradient")
	gradient.Rotation = 90
	gradient.Parent = tint

	local corners: { UICorner } = {}
	local shape = frame:FindFirstChildOfClass("UICorner")
	copyCorner(shape, grain, corners)
	copyCorner(shape, tint, corners)

	local parentName = if frame.Parent then frame.Parent.Name else ""
	local parts: Parts = {
		holder = holder,
		drop = drop,
		grain = grain,
		tint = tint,
		gradient = gradient,
		corners = corners,
		name = name,
		display = opts.display,
		seed = SkinLook.seed(opts.seed or `{parentName}/{frame.Name}`),
		scale = scale,
		height = -100,
		see = opts.see or 0,
	}
	faced[frame] = parts
	setFace(parts, name)
	holder.Parent = frame
	parts.sized = frame:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
		fit(frame, parts)
	end)
	fit(frame, parts)
	return holder
end

-- Takes `frame`'s face off (a slider's button, whose back wears it).
function Skin.remove(frame: GuiObject)
	local parts = faced[frame]
	if not parts then
		return
	end
	faced[frame] = nil
	if parts.sized then
		parts.sized:Disconnect()
	end
	parts.holder:Destroy()
end

-- The face `frame` wears, if any.
function Skin.of(frame: GuiObject): SkinLook.Name?
	local parts = faced[frame]
	return if parts then parts.name else nil
end

-- Shows or hides `frame`'s face (a sidebar tab turning white under the
-- mouse shows its own fill instead), eased by `info` or at once.
function Skin.show(frame: GuiObject, shown: boolean, info: TweenInfo?)
	local parts = faced[frame]
	if not parts then
		return
	end
	local goals: { [Instance]: { [string]: number } } = {
		[parts.grain] = { ImageTransparency = if shown then parts.see else 1 },
		[parts.tint] = { BackgroundTransparency = if shown then 0 else 1 },
		[parts.drop] = {
			ImageTransparency = if shown then 1 - SkinLook.SKINS[parts.name].drop.alpha else 1,
		},
	}
	for object, goal in goals do
		if info then
			TweenService:Create(object, info, goal):Play()
		else
			for key, value in goal do
				(object :: any)[key] = value
			end
		end
	end
end

return Skin
