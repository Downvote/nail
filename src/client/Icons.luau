--!strict
-- Vector icons: Path2D strokes plus Frame fills, built from the geometry in
-- IconData (a 24x24 grid). No images and no emoji.
--
--   local icon = Icons.new("coin", { Size = UDim2.fromScale(1, 1), Parent = pill })
--   Icons.recolor(icon, Forge.C.cream)
--
-- Icons.new returns a transparent Frame, kept square by a UIAspectRatioConstraint,
-- holding the icon's Path2Ds and fills. props may set any Frame property (Name,
-- Size, Position, AnchorPoint, Parent, ZIndex, LayoutOrder, Visible...) plus:
--   Color: Color3   line colour (and "main" fills)
--   Accent: Color3  accent fills
--   Weight: number  stroke weight multiplier (default 1)
-- Most icons default to cream lines with a gold accent; coin, star, check and
-- lock have their own defaults (see IconData). On a gold button, pass a dark
-- Color such as #5A3208, since cream on gold is low contrast.
--
-- Once the icon atlas (tools/icons/icons.cjs) is uploaded, an icon in it is
-- drawn from it instead, in the style of the reference star: one colour,
-- deeper toward the bottom, with a pale rim round the outside and a soft
-- light across the top. The base image is tinted Color; the rim and light
-- image over it is tinted a lighter shade of Color (Icons.rimOf), worked
-- out here because a tint can only darken. An Accent other than Color
-- tints the rim instead. Icons not in the atlas stay vectors. The atlas
-- also holds icons cut out of the UI references (the coin, tab and header
-- badges, stat icons...): pictures shown in their own colours (a few, like
-- "hammerFind", are tinted with Color). Until the atlas is uploaded those
-- draw their fallback vector instead.
--
-- Path2D draws butt caps and bevel joins, so round caps and joins are small
-- circle Frames, and strokes are sized in pixels: every Path2D's Thickness
-- follows the icon's AbsoluteSize. Children sit at the icon's ZIndex plus their
-- layer, so an icon draws above the button it is placed on, also under
-- ZIndexBehavior.Global.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local IconData = require(script.Parent.IconData)
local IconAtlas = require(script.Parent.IconAtlas)
local TextureIds = require(ReplicatedStorage.Shared.TextureIds)

local Icons = {}

Icons.NAMES = table.clone(IconData.NAMES) :: { string }

local GRID = IconData.GRID
local WHITE = Color3.new(1, 1, 1)
local FALLBACK_PX = 24 -- icon size assumed until the frame has a size

type Built = {
	icon: IconData.Icon,
	points: { [number]: { Path2DControlPoint } }, -- by shape index, paths only
	line: Color3,
	accent: Color3,
}

local built: { [string]: Built } = {}
local warned: { [string]: boolean } = {}

-- Control points are immutable, so each icon's are made once and shared.
local function getBuilt(name: string): Built?
	local hit = built[name]
	if hit then
		return hit
	end
	local icon = IconData.get(name)
	if not icon then
		return nil
	end
	local points: { [number]: { Path2DControlPoint } } = {}
	for index, shape in icon.shapes do
		if shape.kind == "path" then
			local list = table.create(#shape.points)
			for _, p in shape.points do
				-- Positions are relative to the icon frame; tangents are offsets
				-- from the point, in the same scale units.
				table.insert(
					list,
					Path2DControlPoint.new(
						UDim2.fromScale(p.x / GRID, p.y / GRID),
						UDim2.fromScale(p.lx / GRID, p.ly / GRID),
						UDim2.fromScale(p.rx / GRID, p.ry / GRID)
					)
				)
			end
			points[index] = list
		end
	end
	local entry: Built = {
		icon = icon,
		points = points,
		line = Color3.fromHex(icon.line),
		accent = Color3.fromHex(icon.accent),
	}
	built[name] = entry
	return entry
end

-- The rim of an atlas glyph: its colour lifted toward white, more for a
-- light colour (a pale cream rim on cream, pale yellow on gold, a soft
-- lighter brown on dark brown).
function Icons.rimOf(color: Color3): Color3
	local lum = 0.299 * color.R + 0.587 * color.G + 0.114 * color.B
	return color:Lerp(WHITE, 0.15 + 0.5 * lum)
end

-- A glyph's rim colour: the accent when one is given that differs from the
-- colour, else the colour's own rim.
local function glyphRim(color: Color3, accent: Color3?): Color3
	if accent and accent ~= color then
		return accent
	end
	return Icons.rimOf(color)
end

local function roleColor(role: IconData.Role, line: Color3, accent: Color3): Color3
	if role == "line" then
		return line
	elseif role == "accent" then
		return accent
	end
	return accent:Lerp(WHITE, IconData.SHINE)
end

local function newFill(frame: Frame, color: Color3, role: string, layer: number): Frame
	local fill = Instance.new("Frame")
	fill.Name = role
	fill.AnchorPoint = Vector2.new(0.5, 0.5)
	fill.BackgroundColor3 = color
	fill.BorderSizePixel = 0
	fill.ZIndex = frame.ZIndex + layer
	fill:SetAttribute("IconRole", role)
	fill:SetAttribute("IconLayer", layer)
	return fill
end

local function round(fill: Frame, scale: number)
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(scale, 0)
	corner.Parent = fill
end

function Icons.new(name: string, props: { [string]: any }?): Frame
	local frame = Instance.new("Frame")
	frame.Name = "Icon"
	frame.BackgroundTransparency = 1
	frame.BorderSizePixel = 0
	frame.Size = UDim2.fromScale(1, 1)

	local aspect = Instance.new("UIAspectRatioConstraint")
	aspect.AspectRatio = 1
	aspect.Parent = frame

	local parent: Instance? = nil
	local color: Color3? = nil
	local accent: Color3? = nil
	local weight = 1
	if props then
		for key, value in props do
			if key == "Parent" then
				parent = value
			elseif key == "Color" then
				color = value
			elseif key == "Accent" then
				accent = value
			elseif key == "Weight" then
				weight = value
			else
				(frame :: any)[key] = value
			end
		end
	end
	frame:SetAttribute("Icon", name)

	local cell = IconAtlas.icons[name]
	local image = TextureIds.IconAtlas
	if cell and image then
		-- the atlas picture (tinted Color, or white for a cut-out's default)
		local line = color or (if cell.glyph then nil else WHITE)
		local entry = if line then nil else getBuilt(name)
		local tint: Color3 = line or (if entry then entry.line else WHITE)
		local acc: Color3 = if cell.glyph
			then glyphRim(tint, accent)
			else accent or (if entry then entry.accent else tint)
		frame:SetAttribute("IconColor", tint)
		frame:SetAttribute("IconAccent", acc)
		frame:SetAttribute("IconGlyph", cell.glyph == true)
		local scale = if cell.glyph then IconAtlas.GLYPH_SCALE else 1
		local function layer(rect: IconAtlas.Rect, role: string, shade: Color3, z: number)
			local label = Instance.new("ImageLabel")
			label.Name = role
			label.AnchorPoint = Vector2.new(0.5, 0.5)
			label.Position = UDim2.fromScale(0.5, 0.5)
			label.Size = UDim2.fromScale(scale, scale)
			label.BackgroundTransparency = 1
			label.Image = image
			label.ImageRectOffset = Vector2.new(rect.x, rect.y)
			label.ImageRectSize = Vector2.new(rect.size, rect.size)
			label.ImageColor3 = shade
			label.ZIndex = frame.ZIndex + z
			label:SetAttribute("IconRole", role)
			label.Parent = frame
		end
		if cell.fixed then
			layer(cell.base, "fixed", WHITE, 1)
		else
			layer(cell.base, "line", tint, 1)
		end
		if cell.accent then
			layer(cell.accent, "accent", acc, 2)
		end
		-- keep the images above whatever the icon sits on
		frame:GetPropertyChangedSignal("ZIndex"):Connect(function()
			for _, child in frame:GetChildren() do
				if child:IsA("ImageLabel") then
					child.ZIndex = frame.ZIndex + (if child.Name == "accent" then 2 else 1)
				end
			end
		end)
		frame.Parent = parent
		return frame
	end

	-- a cut-out icon without the atlas: its vector stand-in, in its colours
	local vectorName = name
	if cell and cell.fallback then
		vectorName = cell.fallback
		if not color and cell.color then
			color = Color3.fromHex(cell.color)
		end
		if not accent and cell.accentColor then
			accent = Color3.fromHex(cell.accentColor)
		end
	end
	local entry = getBuilt(vectorName)
	if not entry then
		if not warned[name] then
			warned[name] = true
			warn(`Icons: unknown icon "{name}"`)
		end
		frame.Parent = parent
		return frame
	end

	local line = color or entry.line
	local acc = accent or entry.accent
	frame:SetAttribute("IconColor", line)
	frame:SetAttribute("IconAccent", acc)

	-- Strokes, with their widths in grid units, for the thickness update.
	local paths: { Path2D } = {}
	local widths: { number } = {}
	local pathLayers: { number } = {}
	local fills: { Frame } = {}
	local fillLayers: { number } = {}

	for index, shape in entry.icon.shapes do
		local col = roleColor(shape.role, line, acc)
		if shape.kind == "path" then
			local path = Instance.new("Path2D")
			path.Name = shape.role
			path.Color3 = col
			path.ZIndex = frame.ZIndex + shape.layer
			path:SetAttribute("IconRole", shape.role)
			path:SetAttribute("IconLayer", shape.layer)
			path:SetControlPoints(entry.points[index])
			path.Parent = frame
			table.insert(paths, path)
			table.insert(widths, shape.width * weight)
			table.insert(pathLayers, shape.layer)
		elseif shape.kind == "dot" then
			-- A round cap or join, as wide as its stroke.
			local d = shape.width * weight / GRID
			local dot = newFill(frame, col, shape.role, shape.layer)
			dot.Position = UDim2.fromScale(shape.x / GRID, shape.y / GRID)
			dot.Size = UDim2.fromScale(d, d)
			round(dot, 0.5)
			dot.Parent = frame
			table.insert(fills, dot)
			table.insert(fillLayers, shape.layer)
		elseif shape.kind == "rect" then
			local fill = newFill(frame, col, shape.role, shape.layer)
			fill.Position = UDim2.fromScale(shape.x / GRID, shape.y / GRID)
			fill.Size = UDim2.fromScale(shape.w / GRID, shape.h / GRID)
			fill.Rotation = shape.rotation
			fill.BackgroundTransparency = shape.alpha
			if shape.radius > 0 then
				-- UICorner scale is relative to the shorter side.
				round(fill, shape.radius / math.min(shape.w, shape.h))
			end
			fill.Parent = frame
			table.insert(fills, fill)
			table.insert(fillLayers, shape.layer)
		end
	end

	-- The icon's size in pixels: its laid-out size, or before layout an
	-- estimate from Size and the parent's size.
	local function sizePx(): number
		local abs = frame.AbsoluteSize
		local px = math.min(abs.X, abs.Y)
		if px > 0 then
			return px
		end
		local size = frame.Size
		local pw, ph = 0, 0
		local container = frame.Parent
		if container and container:IsA("GuiBase2d") then
			local cs = container.AbsoluteSize
			pw, ph = cs.X, cs.Y
		end
		px = math.min(size.X.Scale * pw + size.X.Offset, size.Y.Scale * ph + size.Y.Offset)
		return if px > 0 then px else FALLBACK_PX
	end

	local lastPx = -1
	local function updateThickness()
		local px = sizePx()
		if px == lastPx then
			return
		end
		lastPx = px
		local k = px / GRID
		for i, path in paths do
			path.Thickness = widths[i] * k
		end
	end

	local function updateZIndex()
		local z = frame.ZIndex
		for i, path in paths do
			path.ZIndex = z + pathLayers[i]
		end
		for i, fill in fills do
			fill.ZIndex = z + fillLayers[i]
		end
	end

	-- Signals on the frame itself are disconnected when it is destroyed.
	frame:GetPropertyChangedSignal("AbsoluteSize"):Connect(updateThickness)
	frame:GetPropertyChangedSignal("ZIndex"):Connect(updateZIndex)

	frame.Parent = parent
	updateThickness()
	return frame
end

-- Restyles an icon made by Icons.new. An atlas glyph's rim follows the new
-- colour (or a differing accent); otherwise, without an accent, the current
-- one stays.
function Icons.recolor(icon: Frame, color: Color3, accent: Color3?)
	local stored = icon:GetAttribute("IconAccent")
	local acc: Color3 = if icon:GetAttribute("IconGlyph") == true
		then glyphRim(color, accent)
		else accent or (if typeof(stored) == "Color3" then stored else color)
	icon:SetAttribute("IconColor", color)
	icon:SetAttribute("IconAccent", acc)
	for _, child in icon:GetChildren() do
		local role = child:GetAttribute("IconRole")
		if type(role) ~= "string" then
			continue
		end
		if role == "fixed" then
			continue -- keeps its own colours
		end
		local col = roleColor(role :: IconData.Role, color, acc)
		if child:IsA("ImageLabel") then
			child.ImageColor3 = col
		elseif child:IsA("Path2D") then
			child.Color3 = col
		elseif child:IsA("GuiObject") then
			child.BackgroundColor3 = col
		end
	end
end

function Icons.has(name: string): boolean
	return IconData.has(name) or IconAtlas.icons[name] ~= nil
end

return Icons
