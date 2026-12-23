--!strict
-- The Rings page (request: "What upgrade system/skill tree that is infinite
-- and customizable that can i add alongside the hammer system?", then "Build
-- it"): Growth Rings (Shared.Logic.Rings), standing straight on the blurred,
-- darkened scene like the other pages, with no title.
--
-- Left, the end of a cut log. Its nodes stand on its growth rings, four
-- rings at a time: Inner and Outer (and the heartwood in the middle, which
-- names the rings inside) move in and out, the rings sliding with them, so
-- the log never ends. A node is a round hole (grain), a square one that
-- takes a material (an inlay) or a big one with a sign on it (a knot). The
-- seven branches lie clockwise from the top, their names and what they give
-- round the bark. Owned nodes are filled in their branch's colour and joined
-- by drops of sap; the ones you can buy wear a rim that breathes.
--
-- Right: the points left, the three layouts, and under them either what the
-- branches add up to or the node tapped (what it does, Grow, Give Back,
-- Add Material), then the knots with a switch each, and Reset.
--
-- Add Material puts your spare materials in the log's place, by branch.
--
-- On a phone (Kit.COMPACT) the log is drawn twice as big and pans under a
-- finger, so its nodes are big enough to tap.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Shared = ReplicatedStorage.Shared
local Config = require(Shared.Config)
local Types = require(Shared.Types)
local Format = require(Shared.Logic.Format)
local Parts = require(Shared.Logic.Parts)
local Rings = require(Shared.Logic.Rings)

local Client = script.Parent.Parent
local Actions = require(Client.Actions)
local UI = require(Client.UI)
local Forge = require(Client.Forge)
local Motion = require(Client.Motion)
local Kit = require(script.Parent.Kit)

type Profile = Types.Profile
type RingLayout = Types.RingLayout
type Rect = Forge.Rect

local RingsPage = {}

local rect = Forge.rect
local CREAM, PEACH, MUTED, GOLD, INK = Kit.CREAM, Kit.PEACH, Kit.MUTED, Kit.GOLD, Kit.INK
local WHITE = Color3.new(1, 1, 1)
local CENTER = Enum.TextXAlignment.Center
local RIGHT = Enum.TextXAlignment.Right

-- the sheet and where it stands on the stage, as the Market's
local SHEET = rect(38, 30, 1635, 898)
local PLACE = rect(38, -55, 1635, 813)

local function onScreen(x0: number, y0: number, x1: number, y1: number): Rect
	return Kit.fromScreen(PLACE, SHEET, x0, y0, x1, y1)
end

---------------------------------------------------------------------------
-- The log
---------------------------------------------------------------------------
-- where it lies (screen px), and its own drawing in pixels of the same size
local BOARD = { 246, 74, 1098, 774 }
local LOG = rect(0, 0, 852, 700)
local CX, CY = 426, 350
local RADIUS = 285 -- of the wood, inside the bark
local SHOWN = 4 -- rings at a time
local ZOOM = 2 -- how much bigger it is drawn on a phone

-- How much of the radius the heartwood in the middle takes, with ring `v`
-- the innermost shown: small at the pith, wide once every ring has 21
-- nodes, so the innermost shown still has room for them.
local function coreOf(v: number): number
	if v <= 1 then
		return 0.15
	elseif v <= 2 then
		return 0.15 + (v - 1) * 0.14
	elseif v <= 3 then
		return 0.29 + (v - 2) * 0.07
	end
	return 0.36
end

local BARK = Color3.fromHex("#3A2417")
local BARK_EDGE = Color3.fromHex("#6B452A")
local HEART = Color3.fromHex("#8A5731")
local GROWTH = Color3.fromHex("#6E4322") -- the growth rings' lines
local HOLE = Color3.fromHex("#2A180D")
local SAP = Color3.fromHex("#F2B24A")

-- the branches' colours, by family
local COLORS: { [string]: Color3 } = {
	wood = Color3.fromHex("#F09A3E"),
	stone = Color3.fromHex("#C9C2B8"),
	metal = Color3.fromHex("#7FB4E8"),
	gem = Color3.fromHex("#E07BE0"),
	elemental = Color3.fromHex("#FF6A48"),
	organic = Color3.fromHex("#86D05E"),
	cosmic = Color3.fromHex("#9A86FF"),
}
local function colorOf(branch: number): Color3
	return COLORS[Rings.branch(branch).family] or CREAM
end

local KNOT_ICON = { follow = "through", glass = "nail", slabs = "layers" }

type Node = {
	button: TextButton,
	scale: UIScale,
	face: Frame,
	corner: UICorner,
	rim: UIStroke,
	dot: Frame,
	icon: Frame?,
	slab: Frame?,
	ring: number,
	slot: number,
}
-- five rings of nodes (four shown, a fifth while they slide), a ring's by
-- its number round the five
local groups: { { Node } } = {}
type Growth = { line: Frame, stroke: UIStroke, from: number }
local growth: { { Growth } } = {}
local sap: { Frame } = {}

local shownAt = 1 -- the innermost ring shown, as it slides
local inner = 1 -- and where it is going
local picked: string? = nil
local choosing: string? = nil -- the inlay the chooser is open on
local family = 0 -- the chooser's branch; 0: all
local owned: { [string]: boolean }? = nil -- nodes owned at the last look, to see new ones
local sureUntil = 0 -- Reset asks once more until then

local profileNow: Profile? = nil
local refs: { [string]: any } = {}
local chooser: Kit.Grid

-- Puts a round thing at (x, y) of the log, `d` across.
local function putRound(frame: GuiObject, x: number, y: number, d: number)
	frame.Position = UDim2.fromScale(x / LOG.x1, y / LOG.y1)
	frame.Size = UDim2.fromScale(d / LOG.x1, d / LOG.y1)
end

local function round(parent: GuiObject, name: string, color: Color3, d: number, z: number): Frame
	local frame = UI.new("Frame", {
		Name = name,
		AnchorPoint = Vector2.new(0.5, 0.5),
		BackgroundColor3 = color,
		BorderSizePixel = 0,
		ZIndex = z,
		Parent = parent,
	}, { UI.corner(0.5) }) :: Frame
	putRound(frame, CX, CY, d)
	return frame
end

-- A ring's nodes as far from the middle as `v` puts them, how big across,
-- and how much of them shows (they fade past either end).
local function ringAt(ring: number, v: number): (number, number, number)
	local core = coreOf(v)
	local thick = (1 - core) / SHOWN
	local at = core + (ring - v + 0.5) * thick
	local around = Rings.around(ring)
	local d = math.min(thick * 0.84, 2 * math.pi * at / around * 0.88)
	local shows = math.clamp(math.min(ring - v + 1, v + SHOWN - ring), 0, 1)
	return at * RADIUS, d * RADIUS, shows
end

local function spot(ring: number, slot: number, v: number): (number, number)
	local r = ringAt(ring, v)
	local a = Rings.turn(ring, slot) * 2 * math.pi
	return CX + r * math.sin(a), CY - r * math.cos(a)
end

local function pick(id: string?)
	if picked == id then
		id = nil
	end
	picked = id
	RingsPage.show()
end

local function makeNode(parent: Frame): Node
	local button = UI.new("TextButton", {
		Name = "Node",
		AnchorPoint = Vector2.new(0.5, 0.5),
		BackgroundTransparency = 1,
		Text = "",
		AutoButtonColor = false,
		Visible = false,
		ZIndex = 6,
		Parent = parent,
	}) :: TextButton
	local scale = UI.new("UIScale", { Parent = button }) :: UIScale
	local face = UI.new("Frame", {
		Name = "Face",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		BackgroundColor3 = HOLE,
		BorderSizePixel = 0,
		ZIndex = 6,
		Parent = button,
	}, {
		UI.new("UIGradient", {
			Color = ColorSequence.new(WHITE, Color3.fromHex("#C4B8AE")),
			Rotation = 90,
		}),
	}) :: Frame
	local corner =
		UI.new("UICorner", { CornerRadius = UDim.new(0.5, 0), Parent = face }) :: UICorner
	local rim = Forge.stroke(face, WHITE, 2, 1)
	local dot = UI.new("Frame", {
		Name = "Dot",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(0.4, 0.4),
		BorderSizePixel = 0,
		ZIndex = 7,
		Parent = face,
	}, { UI.corner(0.5) }) :: Frame
	local node: Node = {
		button = button,
		scale = scale,
		face = face,
		corner = corner,
		rim = rim,
		dot = dot,
		ring = 0,
		slot = 0,
	}
	button.Activated:Connect(function()
		if node.ring > 0 then
			pick(Rings.id(node.ring, node.slot))
		end
	end)
	button.MouseEnter:Connect(function()
		TweenService:Create(scale, UI.Tweens.fast, { Scale = 1.1 }):Play()
	end)
	button.MouseLeave:Connect(function()
		TweenService:Create(scale, UI.Tweens.fast, { Scale = 1 }):Play()
	end)
	return node
end

-- Paints a node for what it is and whether it's owned, or could be.
local function paint(node: Node, layout: RingLayout, left: number)
	local ring, slot = node.ring, node.slot
	local def = Rings.node(ring, slot)
	local color = colorOf(def.branch)
	local has = Rings.has(layout, ring, slot)
	local open = not has and Rings.open(layout, ring, slot)
	local inlaid = if has then layout.inlays[Rings.id(ring, slot)] else nil
	node.corner.CornerRadius = UDim.new(if def.kind == "inlay" then 0.26 else 0.5, 0)
	local on = has and def.knot ~= nil and layout.knots[def.knot] == true

	node.face.BackgroundColor3 = if not has
		then HOLE
		elseif def.kind == "knot" then if on then GOLD else Color3.fromHex("#7A5638")
		elseif def.kind == "inlay" then HOLE
		else color
	node.face.BackgroundTransparency = if has then 0 elseif open then 0.12 else 0.42
	node.rim.Color = if open and left > 0 then color:Lerp(WHITE, 0.35) else color
	Forge.restroke(node.rim, if has and def.kind == "inlay" then 3 else 2)
	node.rim.Transparency = if has and def.kind == "inlay"
		then 0
		elseif open and left > 0 then 0.1
		else 1
	node.button:SetAttribute("Open", open and left > 0)

	-- a grain or an empty socket in its branch's colour, small until owned
	node.dot.Visible = def.kind ~= "knot" and not has
	node.dot.BackgroundColor3 = color
	node.dot.BackgroundTransparency = if open then 0.05 else 0.45
	node.dot.Size = if open then UDim2.fromScale(0.44, 0.44) else UDim2.fromScale(0.32, 0.32)

	local sign = if def.knot
		then (KNOT_ICON :: any)[def.knot]
		elseif def.kind == "inlay" and has and not inlaid then "plus"
		else nil
	if sign then
		local icon = node.icon
		if not icon then
			icon = Forge.icon(sign, {
				Name = "Sign",
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = UDim2.fromScale(0.5, 0.5),
				Size = UDim2.fromScale(0.66, 0.66),
				ZIndex = 8,
				Parent = node.face,
			})
			node.icon = icon
		else
			Forge.setIcon(icon, sign)
		end
		assert(icon)
		icon.Visible = true
		Forge.recolorIcon(
			icon,
			if on
				then INK
				elseif has then CREAM
				elseif open then color:Lerp(WHITE, 0.3)
				else color:Lerp(HOLE, 0.35)
		)
	elseif node.icon then
		node.icon.Visible = false
	end

	if inlaid then
		local slab = node.slab
		if not slab then
			slab = UI.new("Frame", {
				Name = "Slab",
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = UDim2.fromScale(0.5, 0.5),
				Size = UDim2.fromScale(0.94, 0.94),
				BackgroundTransparency = 1,
				ZIndex = 8,
				Parent = node.face,
			}) :: Frame
			node.slab = slab
		end
		assert(slab)
		slab.Visible = true
		Kit.slab(slab, inlaid, 1)
	elseif node.slab then
		node.slab.Visible = false
	end
end

-- Puts everything on the log where `v`, the innermost ring shown, has it.
local function place(v: number)
	shownAt = v
	local core = coreOf(v)
	local thick = (1 - core) / SHOWN
	local first = math.floor(v)
	local layout = Rings.current(profileNow)
	for g, nodes in groups do
		-- the ring of this group in sight
		local ring = first + (g - 1 - (first - 1)) % 5
		local r, d, shows = ringAt(ring, v)
		local around = Rings.around(ring)
		for slot, node in nodes do
			local there = shows > 0.02 and slot <= around
			node.button.Visible = there
			if not there then
				continue
			end
			if node.ring ~= ring then
				node.ring, node.slot = ring, slot
				paint(node, layout, refs.left or 0)
			end
			local a = Rings.turn(ring, slot) * 2 * math.pi
			-- the whole of its share of the ring takes a tap
			local pitch = math.min(thick * RADIUS, 2 * math.pi * r / around)
			putRound(node.button, CX + r * math.sin(a), CY - r * math.cos(a), pitch)
			node.face.Size = UDim2.fromScale(d / pitch * shows, d / pitch * shows)
		end
		for _, line in growth[g] do
			local at = core + (ring - v + line.from) * thick
			local seen = at > core + 0.01 and at < 0.995
			line.line.Visible = seen
			if seen then
				-- wood never grows quite round
				local lean = math.sin(ring * 2.4 + line.from * 5)
				putRound(line.line, CX + lean * 2.4, CY + math.cos(ring * 1.7) * 2, 0)
				local d2 = at * RADIUS * 2
				line.line.Size = UDim2.fromScale(
					d2 * (1 + 0.006 * lean) / LOG.x1,
					d2 * (1 - 0.006 * lean) / LOG.y1
				)
			end
		end
	end
	putRound(refs.core, CX, CY, core * 2 * RADIUS * 0.9)
	refs.coreText.Visible = first > 1
	refs.pith.Visible = first <= 1
	-- the picked node's ring, and the sap
	local ring, slot = Rings.parse(picked)
	refs.picked.Visible = false
	if ring and slot then
		local _, d, shows = ringAt(ring, v)
		if shows > 0.5 then
			local x, y = spot(ring, slot, v)
			putRound(refs.picked, x, y, d + 9)
			refs.pickedCorner.CornerRadius =
				UDim.new(if Rings.node(ring, slot).kind == "inlay" then 0.3 else 0.5, 0)
			refs.picked.Visible = true
		end
	end
	local n = 0
	local function drop(x: number, y: number, d: number, see: number)
		n += 1
		local bead = sap[n]
		if not bead then
			bead = round(refs.log, "Sap", SAP, 10, 5)
			sap[n] = bead
		end
		bead.Visible = true
		bead.BackgroundTransparency = see
		putRound(bead, x, y, d)
	end
	for at = first, first + SHOWN do
		for s = 1, Rings.around(at) do
			if not Rings.has(layout, at, s) then
				continue
			end
			local r, d, shows = ringAt(at, v)
			if shows < 0.3 then
				continue
			end
			local x, y = spot(at, s, v)
			if at == 1 then
				local share = (r - d * 0.72) / r
				drop(CX + (x - CX) * share, CY + (y - CY) * share, d * 0.26, 0.05)
			end
			-- each join once: from the side further round, or further out
			for _, to in Rings.touching(at, s) do
				local before = to[1] < at or (to[1] == at and to[2] == s % Rings.around(at) + 1)
				if before and Rings.has(layout, to[1], to[2]) then
					local r2, d2, shows2 = ringAt(to[1], v)
					if shows2 > 0.3 and r2 > 0 then
						local x2, y2 = spot(to[1], to[2], v)
						drop((x + x2) / 2, (y + y2) / 2, math.min(d, d2) * 0.38, 0.05)
					end
				end
			end
		end
	end
	for i = n + 1, #sap do
		sap[i].Visible = false
	end
end

-- Slides to the rings from `to` on.
local function slide(to: number)
	to = math.clamp(math.floor(to), 1, Config.RINGS.points)
	if to == inner then
		return
	end
	inner = to
	local from = shownAt
	RingsPage.show()
	Motion.over(refs.log, 0.36, function(t)
		place(from + (to - from) * (t * t * (3 - 2 * t)))
	end)
end

-- The furthest ring that is worth being on: the one past the outermost
-- owned, as the outermost but one of those shown.
local function homeRing(): number
	return math.max(1, #Rings.current(profileNow).nodes - SHOWN + 2)
end

local function buildLog(sheet: Frame)
	local at = onScreen(BOARD[1], BOARD[2], BOARD[3], BOARD[4])
	local scroll = UI.new(
		"ScrollingFrame",
		Forge.box(SHEET, at.x0, at.y0, at.x1, at.y1, {
			Name = "Log",
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			ScrollBarThickness = 0,
			ScrollingDirection = Enum.ScrollingDirection.XY,
			CanvasSize = UDim2.new(),
			ClipsDescendants = true,
			ZIndex = 2,
			Parent = sheet,
		})
	) :: ScrollingFrame
	refs.scroll = scroll
	local log = UI.new("Frame", {
		Name = "Wood",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Parent = scroll,
	}) :: Frame
	refs.log = log
	-- a tap on the bare wood lets the picked node go
	local bare = UI.new("TextButton", {
		Name = "Bare",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Text = "",
		AutoButtonColor = false,
		Selectable = false,
		ZIndex = 1,
		Parent = log,
	}) :: TextButton
	bare.Activated:Connect(function()
		pick(nil)
	end)

	-- a soft shadow on the scene, the bark, and the wood, darker to its heart
	local shade = round(log, "LogShade", Color3.fromHex("#0B0503"), RADIUS * 2.5, 1)
	UI.new("UIGradient", {
		Type = Enum.GradientType.Radial,
		Transparency = Forge.softFalloff(0.3),
		Parent = shade,
	})
	round(log, "Bark", BARK, RADIUS * 2.13, 2)
	round(log, "BarkInside", BARK_EDGE, RADIUS * 2.055, 2)
	local wood = round(log, "Sapwood", WHITE, RADIUS * 2.015, 3)
	UI.new("UIGradient", {
		Type = Enum.GradientType.Radial,
		Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, HEART),
			ColorSequenceKeypoint.new(0.35, Color3.fromHex("#A56E3F")),
			ColorSequenceKeypoint.new(0.75, Color3.fromHex("#BC8650")),
			ColorSequenceKeypoint.new(1, Color3.fromHex("#D3A268")),
		}),
		Parent = wood,
	})
	for g = 1, 5 do
		local lines: { Growth } = {}
		for i, from in { 0, 0.36, 0.7 } do
			local line = UI.new("Frame", {
				Name = `Growth{i}`,
				AnchorPoint = Vector2.new(0.5, 0.5),
				BackgroundTransparency = 1,
				ZIndex = 4,
				Parent = log,
			}, { UI.corner(0.5) }) :: Frame
			lines[i] = {
				line = line,
				stroke = Forge.stroke(
					line,
					GROWTH,
					if i == 1 then 2.4 else 1.2,
					if i == 1 then 0.45 else 0.72
				),
				from = from,
			}
		end
		growth[g] = lines
	end

	-- the heartwood: the pith on ring 1, further out a way back in
	local core = UI.new("TextButton", {
		Name = "Heart",
		AnchorPoint = Vector2.new(0.5, 0.5),
		BackgroundColor3 = Color3.fromHex("#7A4A28"),
		BackgroundTransparency = 0.25,
		BorderSizePixel = 0,
		Text = "",
		AutoButtonColor = false,
		ZIndex = 6,
		Parent = log,
	}, { UI.corner(0.5) }) :: TextButton
	refs.core = core
	core.Activated:Connect(function()
		if inner > 1 then
			slide(inner - 1)
		else
			pick(nil)
		end
	end)
	refs.pith = UI.new("Frame", {
		Name = "Pith",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(0.36, 0.36),
		BackgroundColor3 = SAP,
		BorderSizePixel = 0,
		ZIndex = 7,
		Parent = core,
	}, { UI.corner(0.5) })
	refs.coreText = Forge.label({
		Name = "Inside",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(0.8, 0.3),
		Text = "",
		TextColor3 = CREAM,
		TextXAlignment = CENTER,
		FontFace = Forge.Fonts.softHeavy,
		Visible = false,
		ZIndex = 7,
		Parent = core,
	}, 0.8)

	refs.picked = round(log, "Picked", WHITE, 60, 7)
	refs.picked.BackgroundTransparency = 1
	refs.picked.Visible = false
	refs.pickedCorner = refs.picked:FindFirstChildOfClass("UICorner")
	Forge.stroke(refs.picked, Kit.SELECT, 3.5, 0)

	-- the branches round the bark: the name, and what it gives
	refs.branches = {}
	for i = 1, #Config.RINGS.branches do
		local a = (i - 1) / #Config.RINGS.branches * 2 * math.pi
		local x = CX + (RADIUS + 82) * math.sin(a)
		local y = CY - (RADIUS + 32) * math.cos(a) + 4
		local name = Kit.word(log, LOG, x - 62, y - 25, x + 62, y + 1, {
			Name = Rings.branch(i).name,
			Text = Rings.branch(i).name,
			TextColor3 = colorOf(i),
			TextXAlignment = CENTER,
			FontFace = Forge.Fonts.softHeavy,
			ZIndex = 9,
		}, 1.6)
		local gives = Kit.word(log, LOG, x - 62, y + 1, x + 62, y + 25, {
			Name = "Gives",
			Text = "",
			TextXAlignment = CENTER,
			FontFace = Forge.Fonts.softHeavy,
			ZIndex = 9,
		}, 1.4)
		refs.branches[i] = { name = name, gives = gives }
	end

	-- drawn as big as its box, or twice that and panned on a phone
	local zoom = 1
	local function fit()
		local size = scroll.AbsoluteSize
		if size.X <= 0 then
			return
		end
		log.Size = UDim2.fromOffset(size.X * zoom, size.Y * zoom)
		scroll.CanvasSize = UDim2.fromOffset(size.X * zoom, size.Y * zoom)
		scroll.ScrollingEnabled = zoom > 1
		scroll.CanvasPosition = Vector2.new(size.X * (zoom - 1) / 2, size.Y * (zoom - 1) / 2)
	end
	scroll:GetPropertyChangedSignal("AbsoluteSize"):Connect(fit)
	Kit.whenCompact(scroll, function(compact)
		zoom = if compact then ZOOM else 1
		fit()
	end)
	fit()

	-- in and out
	local function step(text: string, x0: number, by: number, icon: string, iconLeft: boolean)
		local P = onScreen(x0, 792, x0 + 156, 848)
		local iconX = if iconLeft then x0 + 16 else x0 + 156 - 46
		local I = onScreen(iconX, 805, iconX + 30, 835)
		local T = if iconLeft
			then onScreen(x0 + 52, 804, x0 + 150, 836)
			else onScreen(x0 + 24, 804, x0 + 106, 836)
		return Kit.pill(sheet, SHEET, P, text, "chip", function()
			slide(inner + by)
		end, 40, icon, I, T)
	end
	local inside, insideIcon, setInside = step("Inner", 424, -1, "back", true)
	refs.inside, refs.insideIcon, refs.setInside = inside, insideIcon, setInside
	step("Outer", 764, 1, "next", false)
	local span = onScreen(590, 802, 754, 838)
	refs.span = Kit.word(sheet, SHEET, span.x0, span.y0, span.x1, span.y1, {
		Name = "Span",
		Text = "",
		TextColor3 = PEACH,
		TextXAlignment = CENTER,
		FontFace = Forge.Fonts.softHeavy,
		ZIndex = 3,
	}, 1.4)
end

---------------------------------------------------------------------------
-- The right-hand column
---------------------------------------------------------------------------
local COL0, COL1 = 1122, 1636

-- a soft line of lettering at a screen box
local function soft(
	parent: GuiObject,
	name: string,
	x0: number,
	y0: number,
	x1: number,
	y1: number,
	size: number,
	props: { [string]: any }?
): TextLabel
	local p = props or {}
	p.Name = name
	p.Text = p.Text or ""
	if p.RichText == nil then
		p.RichText = true
	end
	return Kit.soft(parent, SHEET, onScreen(x0, y0, x1, y1), size, p)
end

local function ruleAt(parent: GuiObject, y: number)
	local r = onScreen(COL0, y, COL1, y)
	Kit.rule(parent, SHEET, r.x0, r.x1, r.y0)
end

-- A see-through frame over the whole sheet; its parts deal in one by one.
local function wide(parent: GuiObject): Frame
	local frame = UI.new("Frame", {
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		ZIndex = 2,
		Parent = parent,
	}) :: Frame
	Motion.group(frame)
	return frame
end

local function buildTop(sheet: Frame)
	local P = onScreen(COL0, 104, 1400, 156)
	refs.points = Kit.word(sheet, SHEET, P.x0, P.y0, P.x1, P.y1, {
		Name = "Points",
		Text = "",
		RichText = true,
		FontFace = Forge.Fonts.softHeavy,
		ZIndex = 3,
	}, 2)
	refs.nextPoint = soft(sheet, "NextPoint", COL0, 158, COL1 - 206, 188, 24, {
		TextColor3 = MUTED,
		TextWrapped = false,
	})
	refs.free = soft(sheet, "Free", COL1 - 200, 158, COL1, 188, 24, {
		Text = "Resets are free",
		TextColor3 = MUTED,
		TextXAlignment = RIGHT,
		TextWrapped = false,
	})
	ruleAt(sheet, 198)
end

-- What the branches add up to.
local function buildEffects(parent: Frame)
	local view = wide(parent)
	view.Name = "Effects"
	refs.effects = view
	refs.effectRows = {}
	for i = 1, #Config.RINGS.branches do
		local y = 206 + (i - 1) * 50
		local dot = onScreen(COL0 + 4, y + 16, COL0 + 22, y + 34)
		local mark = Kit.box(view, SHEET, dot.x0, dot.y0, dot.x1, dot.y1, {
			Name = "Mark",
			BackgroundTransparency = 0,
			BackgroundColor3 = colorOf(i),
			ZIndex = 3,
		})
		UI.corner(0.5).Parent = mark
		soft(view, "Does", COL0 + 38, y + 6, COL1 - 110, y + 44, 27, {
			Text = Rings.branch(i).does,
			TextWrapped = false,
		})
		refs.effectRows[i] = soft(view, "Value", COL1 - 108, y + 6, COL1, y + 44, 28, {
			TextColor3 = GOLD,
			TextXAlignment = RIGHT,
			TextWrapped = false,
		})
	end
end

-- The node tapped.
local function buildDetail(parent: Frame)
	local view = wide(parent)
	view.Name = "Detail"
	view.Visible = false
	refs.detail = view
	local T = onScreen(COL0 + 96, 208, COL1 - 64, 248)
	refs.title = Kit.word(view, SHEET, T.x0, T.y0, T.x1, T.y1, {
		Name = "Title",
		Text = "",
		FontFace = Forge.Fonts.softHeavy,
		ZIndex = 4,
	}, 2)
	refs.where = soft(view, "Where", COL0 + 96, 252, COL1, 284, 25, {
		TextColor3 = MUTED,
		TextWrapped = false,
	})
	local face = onScreen(COL0, 206, COL0 + 80, 286)
	refs.badge = Kit.box(view, SHEET, face.x0, face.y0, face.x1, face.y1, {
		Name = "Badge",
		BackgroundColor3 = HOLE,
		BackgroundTransparency = 0,
		ZIndex = 3,
	})
	refs.badgeCorner = UI.corner(0.5)
	refs.badgeCorner.Parent = refs.badge
	refs.badgeSlab = UI.new("Frame", {
		Name = "Slab",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(0.92, 0.92),
		BackgroundTransparency = 1,
		ZIndex = 4,
		Parent = refs.badge,
	})
	refs.badgeIcon = Forge.icon("plus", {
		Name = "Sign",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(0.62, 0.62),
		Color = CREAM,
		ZIndex = 4,
		Parent = refs.badge,
	})
	local C = onScreen(COL1 - 50, 202, COL1, 252)
	local close = Kit.pill(view, SHEET, C, "", "chip", function()
		pick(nil)
	end, 16)
	close.Name = "CloseDetail"
	Kit.icon("close", close, C, C.x0 + 14, C.y0 + 14, C.x1 - 14, C.y1 - 14)
	Forge.reach(close, function()
		pick(nil)
	end)
	refs.does = soft(view, "Does", COL0, 300, COL1, 390, 28, {
		TextYAlignment = Enum.TextYAlignment.Top,
	})
	refs.now = soft(view, "Now", COL0, 392, COL1, 432, 29, { TextColor3 = GOLD })
	local M = onScreen(COL0, 444, COL1, 502)
	refs.main, refs.mainIcon, refs.setMain = Kit.pill(view, SHEET, M, "Grow", "yolk", function()
		RingsPage.press("main")
	end, 40)
	local mid = (COL0 + COL1) / 2
	refs.second, refs.secondIcon, refs.setSecond = Kit.pill(
		view,
		SHEET,
		onScreen(COL0, 512, mid - 6, 562),
		"Take Out",
		"chip",
		function()
			RingsPage.press("second")
		end,
		40
	)
	refs.give, refs.giveIcon, refs.setGive = Kit.pill(
		view,
		SHEET,
		onScreen(mid + 6, 512, COL1, 562),
		"Give Back",
		"chip",
		function()
			RingsPage.press("give")
		end,
		40
	)
end

local function buildKnots(sheet: Frame)
	ruleAt(sheet, 572)
	refs.knots = {}
	for k, knot in Config.RINGS.knots do
		local y = 582 + (k - 1) * 68
		local face = onScreen(COL0, y + 8, COL0 + 48, y + 56)
		local disc = Kit.box(sheet, SHEET, face.x0, face.y0, face.x1, face.y1, {
			Name = "Knot",
			BackgroundColor3 = HOLE,
			BackgroundTransparency = 0.2,
			ZIndex = 3,
		})
		UI.corner(0.5).Parent = disc
		local icon = Forge.icon((KNOT_ICON :: any)[knot.id], {
			Name = "Sign",
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.fromScale(0.62, 0.62),
			Color = CREAM,
			ZIndex = 4,
			Parent = disc,
		})
		local name = soft(sheet, "Name", COL0 + 62, y + 4, COL1 - 112, y + 36, 28, {
			Text = knot.name,
			TextColor3 = CREAM,
			TextWrapped = false,
		})
		local line = soft(sheet, "Line", COL0 + 62, y + 34, COL1 - 112, y + 62, 22, {
			TextColor3 = MUTED,
			TextWrapped = false,
		})
		-- the row shows its node, owned or not
		local row = onScreen(COL0, y, COL1 - 112, y + 64)
		local tap = UI.new(
			"TextButton",
			Forge.box(SHEET, row.x0, row.y0, row.x1, row.y1, {
				Name = "Find",
				BackgroundTransparency = 1,
				Text = "",
				AutoButtonColor = false,
				ZIndex = 5,
				Parent = sheet,
			})
		) :: TextButton
		tap.Activated:Connect(function()
			RingsPage.find(knot.id)
		end)
		local button, _, setEnabled = Kit.pill(
			sheet,
			SHEET,
			onScreen(COL1 - 100, y + 8, COL1, y + 56),
			"Off",
			"chip",
			function()
				local layout = Rings.current(profileNow)
				Actions.setKnot(knot.id, layout.knots[knot.id] ~= true)
			end,
			40
		)
		refs.knots[knot.id] = {
			disc = disc,
			icon = icon,
			name = name,
			line = line,
			button = button,
			setEnabled = setEnabled,
		}
	end
	local R = onScreen(COL1 - 190, 796, COL1, 848)
	refs.reset, refs.resetIcon, refs.setReset = Kit.pill(
		sheet,
		SHEET,
		R,
		"Reset",
		"chip",
		function()
			if os.clock() < sureUntil then
				sureUntil = 0
				picked = nil
				Actions.resetRings()
			else
				-- every point comes back, but the paths go: ask once more
				sureUntil = os.clock() + 3
				task.delay(3.05, RingsPage.show)
			end
			RingsPage.show()
		end,
		40
	)
	-- the layouts, left of Reset (at the top a phone's coins cover them)
	soft(sheet, "LayoutWord", COL0, 800, COL0 + 90, 844, 24, {
		Text = "Layouts",
		TextColor3 = MUTED,
		TextWrapped = false,
	})
	local buttons = {}
	refs.layouts = {}
	for i = 1, Config.RINGS.layouts do
		local x = COL0 + 96 + (i - 1) * 66
		local button = Kit.pill(
			sheet,
			SHEET,
			onScreen(x, 794, x + 60, 850),
			tostring(i),
			"chip",
			function()
				Actions.useRingLayout(i)
			end,
			40
		)
		button.Name = `Layout{i}`
		Forge.reach(button, function()
			Actions.useRingLayout(i)
		end)
		buttons[i] = button
		refs.layouts[i] = button
	end
	refs.layoutSlider = Forge.slider(buttons, "chip", "yolk", 40)
end

---------------------------------------------------------------------------
-- The chooser: your spare materials, in the log's place
---------------------------------------------------------------------------
local CARD = rect(0, 0, 184, 212)

-- What a material would add in the inlay chosen for: its branch, and how
-- much more that gives than the inlay does now.
local function worthOf(
	layout: RingLayout,
	strengths: { number },
	id: string,
	key: string
): (number?, string)
	local def = Parts.parse(key)
	local branch = if def then Rings.branchOf(def.family) else nil
	if not def or not branch then
		return nil, ""
	end
	local without = strengths[branch]
	local held = Parts.parse(layout.inlays[id])
	if held and Rings.branchOf(held.family) == branch then
		without -= Rings.worth(held.id)
	end
	return branch, Rings.gainText(branch, math.max(without, 0), Rings.worth(key))
end

local function closeChooser()
	choosing = nil
	RingsPage.show()
end

local function makeCard(scroll: ScrollingFrame, index: number): Kit.Card
	local holder = UI.new("Frame", {
		Name = `Card{index}`,
		BackgroundTransparency = 1,
		Visible = false,
		ZIndex = 2,
		Parent = scroll,
	}) :: Frame
	local body, rim = Kit.raise(holder, 20)
	local slab = Kit.box(body, CARD, 24, 16, 160, 100, { Name = "Slab", ZIndex = 3 })
	local count = Kit.word(body, CARD, 104, 6, 176, 32, {
		Name = "Count",
		Text = "",
		TextColor3 = GOLD,
		TextXAlignment = RIGHT,
		ZIndex = 4,
	}, 1.5)
	local name = Kit.word(body, CARD, 8, 102, 176, 160, {
		Name = "Name",
		Text = "",
		TextWrapped = true,
		TextXAlignment = CENTER,
		ZIndex = 4,
	}, 1.6)
	Forge.textCap(name, 26)
	local gain = Kit.word(body, CARD, 6, 168, 178, 200, {
		Name = "Gain",
		Text = "",
		RichText = true,
		TextXAlignment = CENTER,
		FontFace = Forge.Fonts.softHeavy,
		ZIndex = 4,
	}, 1.2)
	local card: Kit.Card
	local hit = Kit.hit(body, function()
		local key = card.index and chooser.keys[card.index]
		if key and choosing then
			Actions.inlayRing(choosing, key)
			closeChooser()
		end
	end)
	Motion.card(holder, hit, {
		icon = slab,
		onEnter = function()
			Forge.turnCube(slab)
		end,
	})
	card = {
		holder = holder,
		body = body,
		rim = rim,
		slab = slab,
		count = count,
		name = name,
		gain = gain,
	}
	return card
end

local function fillCard(card: Kit.Card, key: string)
	Kit.slab(card.slab, key, 1.6, true)
	local profile = profileNow
	card.count.Text = `×{Format.number(profile and profile.materials[key] or 0)}`
	card.name.Text = Parts.name(key)
	card.name.TextColor3 = Kit.rarityText(key)
	local layout = Rings.current(profile)
	local branch, gain = worthOf(layout, refs.strengths, choosing or "", key)
	card.gain.Text = if branch
		then `<font color="{Kit.hex(colorOf(branch))}">{Rings.branch(branch).name}</font> {gain}`
		else ""
end

local function setFamily(i: number)
	family = i
	chooser.scroll.CanvasPosition = Vector2.zero
	RingsPage.show()
end

local function buildChooser(sheet: Frame)
	local view = wide(sheet)
	view.Name = "Chooser"
	view.Visible = false
	refs.chooser = view
	local buttons = {}
	refs.families = {}
	for i = 0, #Config.RINGS.branches do
		local column, row = i % 4, i // 4
		local x = BOARD[1] + column * 194
		local y = BOARD[2] + 4 + row * 58
		local button = Kit.pill(
			view,
			SHEET,
			onScreen(x, y, x + 186, y + 50),
			if i == 0 then "All" else Rings.branch(i).name,
			"chip",
			function()
				setFamily(i)
			end,
			40
		)
		table.insert(buttons, button)
		refs.families[i] = button
	end
	refs.familySlider = Forge.slider(buttons, "chip", "yolk", 40)
	local C = onScreen(BOARD[3] - 66, BOARD[2] + 4, BOARD[3] - 8, BOARD[2] + 62)
	local close = Kit.pill(view, SHEET, C, "", "chip", closeChooser, 16)
	close.Name = "CloseChooser"
	Kit.icon("close", close, C, C.x0 + 16, C.y0 + 16, C.x1 - 16, C.y1 - 16)
	Forge.reach(close, closeChooser)
	chooser = Kit.grid(view, SHEET, onScreen(BOARD[1], BOARD[2] + 122, BOARD[3], BOARD[4] + 70), {
		columns = 5,
		cardW = 184,
		cardH = 212,
		gapX = 13,
		gapY = 13,
		top = 6,
		compactColumns = 4,
		make = makeCard,
		fill = fillCard,
	})
	local E = onScreen(BOARD[1] + 60, 400, BOARD[3] - 60, 470)
	refs.none = Kit.soft(view, SHEET, E, 30, {
		Name = "None",
		Text = "",
		TextColor3 = MUTED,
		TextXAlignment = CENTER,
		Visible = false,
	})
end

---------------------------------------------------------------------------
-- Showing
---------------------------------------------------------------------------
function RingsPage.build(page: Frame)
	local sheet = Kit.sheet(page, SHEET)
	Kit.moveTo(sheet, PLACE)
	refs.logView = wide(sheet)
	refs.logView.Name = "LogView"
	buildLog(refs.logView)
	buildChooser(sheet)
	buildTop(sheet)
	buildEffects(sheet)
	buildDetail(sheet)
	buildKnots(sheet)
end

-- The nodes are made the first time the page opens, not as you join.
local function makeNodes()
	if #groups > 0 then
		return
	end
	for g = 1, 5 do
		local nodes = {}
		for i = 1, Rings.around(SHOWN) do
			nodes[i] = makeNode(refs.log)
		end
		groups[g] = nodes
	end
end

-- What a press on the detail's buttons does.
function RingsPage.press(which: "main" | "second" | "give")
	local profile, id = profileNow, picked
	local ring, slot = Rings.parse(id)
	if not profile or not id or not ring or not slot then
		return
	end
	local layout = Rings.current(profile)
	local def = Rings.node(ring, slot)
	if which == "give" then
		Actions.takeRing(id)
	elseif which == "second" then
		Actions.inlayRing(id, nil)
	elseif not Rings.has(layout, ring, slot) then
		if Rings.canBuy(profile, ring, slot) then
			Actions.buyRing(id)
		end
	elseif def.knot then
		Actions.setKnot(def.knot, layout.knots[def.knot] ~= true)
	elseif def.kind == "inlay" then
		choosing = id
		family = 0
		chooser.scroll.CanvasPosition = Vector2.zero
		RingsPage.show()
		Motion.cascade(refs.chooser, { maxDelay = 0.26, duration = 0.34 })
	end
end

-- Goes to a knot's node: the strongest owned, or the next to grow to.
function RingsPage.find(knot: string)
	local version = Rings.knots(Rings.current(profileNow))[knot] or 1
	local ring = version * Config.RINGS.knotEvery
	for slot = 1, Rings.around(ring) do
		if Rings.node(ring, slot).knot == knot then
			picked = Rings.id(ring, slot)
		end
	end
	choosing = nil
	if ring < inner or ring >= inner + SHOWN then
		slide(math.max(1, ring - 1))
	else
		RingsPage.show()
	end
end

local WHY: { [string]: string } = { apart = "Not Connected", points = "No Points Left" }

local function showDetail(profile: Profile, layout: RingLayout, ring: number, slot: number)
	local def = Rings.node(ring, slot)
	local branch = Rings.branch(def.branch)
	local color = colorOf(def.branch)
	local has = Rings.has(layout, ring, slot)
	local id = Rings.id(ring, slot)
	local inlaid = layout.inlays[id]
	local strength = refs.strengths[def.branch]
	local costs = ""
	refs.where.Text = if def.kind == "grain"
		then `Ring {ring}`
		else `Ring {ring} · <font color="{Kit.hex(color)}">{branch.name}</font>`
	refs.badgeCorner.CornerRadius = UDim.new(if def.kind == "inlay" then 0.26 else 0.5, 0)
	refs.badge.BackgroundColor3 = if def.kind == "grain" then color else HOLE
	refs.badgeIcon.Visible = def.kind ~= "grain" and not inlaid
	Kit.slab(refs.badgeSlab, inlaid, 1, true)
	local main, second = "Grow", false
	if def.kind == "grain" then
		refs.title.Text = branch.name
		refs.does.Text = `{branch.does}.`
		refs.now.Text = if has
			then Rings.effectText(def.branch, strength)
			else `{Rings.effectText(def.branch, strength)}  →  {Rings.effectText(
				def.branch,
				strength + 1
			)}`
	elseif def.knot then
		local knot = Rings.knot(def.knot) :: Rings.Knot
		local does
		does, costs = Rings.knotText(def.knot, def.version or 1)
		refs.title.Text = knot.name
		refs.does.Text = does
		refs.now.Text = `<font color="#FF9A7A">{costs}</font>`
		Forge.setIcon(refs.badgeIcon, (KNOT_ICON :: any)[def.knot])
		Forge.recolorIcon(refs.badgeIcon, CREAM)
		if has then
			main = if layout.knots[def.knot] then "Turn Off" else "Turn On"
		end
	else
		Forge.setIcon(refs.badgeIcon, "plus")
		Forge.recolorIcon(refs.badgeIcon, color)
		refs.title.Text = if inlaid then Parts.name(inlaid) else "Inlay"
		local held = Parts.parse(inlaid)
		local other = if held then Rings.branchOf(held.family) else nil
		if held and other then
			local gives = Rings.worth(held.id)
			refs.does.Text = `{Rings.branch(other).does}.`
			refs.now.Text = `{Rings.branch(other).name} {Rings.gainText(
				other,
				math.max(refs.strengths[other] - gives, 0),
				gives
			)}`
		else
			refs.does.Text =
				"Holds any spare material. Its family picks the effect and its rarity the strength."
			refs.now.Text = ""
		end
		if has then
			main = if inlaid then "Change Material" else "Add Material"
			second = inlaid ~= nil
		end
	end
	refs.title.TextColor3 = if inlaid then Kit.rarityText(inlaid) else CREAM

	local style: Forge.PillStyle = "yolk"
	local can = true
	if not has then
		local ok, why = Rings.canBuy(profile, ring, slot)
		can = ok
		if not ok then
			main = WHY[why or ""] or "Grow"
			style = "beige"
		end
	elseif def.kind == "grain" then
		main = ""
	elseif def.knot and layout.knots[def.knot] then
		style = "chip"
	end
	refs.main.Visible = main ~= ""
	refs.main.Text = main
	refs.setMain(can)
	Kit.restyle(refs.main, refs.mainIcon, style)
	refs.second.Visible = second
	refs.give.Visible = has
	if has then
		local ok = Rings.canTake(layout, ring, slot)
		refs.give.Text = if ok then "Give Back" else "Holds Others"
		refs.setGive(ok)
	end
end

local function showChooser(profile: Profile)
	refs.familySlider.select(refs.families[family], not refs.chooser.Visible)
	for i, button in refs.families do
		Kit.restyle(button, nil, if i == family then "yolk" else "chip")
	end
	local keys = {}
	for key, n in profile.materials do
		if n > 0 then
			local def = Parts.parse(key)
			local branch = if def then Rings.branchOf(def.family) else nil
			if def and branch and (family == 0 or branch == family) then
				table.insert(keys, { key = key, decades = def.decades })
			end
		end
	end
	table.sort(keys, function(a, b)
		if a.decades ~= b.decades then
			return a.decades > b.decades
		end
		return a.key < b.key
	end)
	local list = table.create(#keys)
	for i, entry in keys do
		list[i] = entry.key
	end
	chooser.keys = list
	refs.none.Visible = #list == 0
	refs.none.Text = if family == 0
		then "Break slabs to fill your stash first."
		else `No spare {Rings.branch(family).family} materials.`
	Kit.layout(chooser)
end

-- Redraws the page for the profile it has.
function RingsPage.show()
	local profile = profileNow
	if not profile or #groups == 0 then
		return
	end
	local layout = Rings.current(profile)
	local points = Rings.points(profile)
	local left = math.max(0, points - Rings.spent(layout))
	refs.left = left
	refs.strengths = Rings.strengths(layout)

	-- the log
	for _, nodes in groups do
		for _, node in nodes do
			if node.ring > 0 and node.button.Visible then
				paint(node, layout, left)
			end
		end
	end
	place(shownAt)
	refs.coreText.Text = if inner == 2 then "1" else `1–{inner - 1}`
	refs.span.Text = `Rings {inner}–{inner + SHOWN - 1}`
	refs.setInside(inner > 1)
	for i, at in refs.branches do
		at.gives.Text = Rings.effectText(i, refs.strengths[i])
		at.gives.TextColor3 = if refs.strengths[i] > 0 then CREAM else MUTED
	end

	-- a node just grown springs up
	local now: { [string]: boolean } = {}
	for _, nodes in groups do
		for _, node in nodes do
			if node.button.Visible and Rings.has(layout, node.ring, node.slot) then
				local id = Rings.id(node.ring, node.slot)
				now[id] = true
				if owned and not owned[id] and picked == id then
					Motion.bounce(node.button, 1.35)
				end
			end
		end
	end
	owned = now

	-- the column
	refs.points.Text =
		`<font color="{Kit.hex(GOLD)}">{left}</font> {if left == 1 then "point" else "points"} left`
	refs.nextPoint.Text = `Next point: break a <font color="{Kit.hex(CREAM)}">{Format.chance(
		10 ^ (points + 1),
		points + 1
	)}</font>`
	local rings = profile.rings
	local at = if rings then rings.at else 1
	refs.layoutSlider.select(refs.layouts[at])
	for i, button in refs.layouts do
		Kit.restyle(button, nil, if i == at then "yolk" else "chip")
	end
	for i, value in refs.effectRows do
		value.Text = Rings.effectText(i, refs.strengths[i])
		value.TextColor3 = if refs.strengths[i] > 0 then GOLD else MUTED
	end
	local ring, slot = Rings.parse(picked)
	refs.effects.Visible = ring == nil
	refs.detail.Visible = ring ~= nil
	if ring and slot then
		showDetail(profile, layout, ring, slot)
	end
	local knots = Rings.knots(layout)
	for id, row in refs.knots do
		local version = knots[id]
		local on = version ~= nil and layout.knots[id] == true
		row.name.TextColor3 = if version then CREAM else MUTED
		row.line.Text = if version
			then `Level {version}, next in ring {(version + 1) * Config.RINGS.knotEvery}`
			else `Grow to it in ring {Config.RINGS.knotEvery}`
		row.disc.BackgroundColor3 = if on then GOLD else HOLE
		row.disc.BackgroundTransparency = if on then 0 else 0.2
		Forge.recolorIcon(row.icon, if on then INK elseif version then CREAM else MUTED)
		row.button.Visible = version ~= nil
		row.button.Text = if on then "On" else "Off"
		Kit.restyle(row.button, nil, if on then "yolk" else "chip")
	end
	local sure = os.clock() < sureUntil
	refs.reset.Text = if sure then "Sure?" else "Reset"
	Kit.restyle(refs.reset, refs.resetIcon, if sure then "yolk" else "chip")
	refs.setReset(#layout.nodes > 0)

	-- the chooser, or the log
	local wants = choosing ~= nil
	if wants then
		local r, s = Rings.parse(choosing)
		wants = r ~= nil and s ~= nil and Rings.has(layout, r, s)
	end
	if wants then
		showChooser(profile)
	else
		choosing = nil
	end
	refs.chooser.Visible = wants
	refs.logView.Visible = not wants
end

function RingsPage.refresh(profile: Profile)
	profileNow = profile
	RingsPage.show()
end

-- The page opens: at the rings you're growing, with nothing picked.
function RingsPage.opened()
	makeNodes()
	picked, choosing, owned = nil, nil, nil
	sureUntil = 0
	inner = homeRing()
	place(inner)
end

-- Backs out of the chooser, or lets the picked node go (B, Backspace).
-- False when there was neither.
function RingsPage.back(): boolean
	if choosing then
		closeChooser()
		return true
	elseif picked then
		pick(nil)
		return true
	end
	return false
end

-- Whether a profile has points to spend (the tab's "!").
function RingsPage.hasPoints(profile: Profile): boolean
	return Rings.left(profile) > 0
end

-- The rims of the nodes to buy breathe while the page shows.
function RingsPage.frame(page: Frame, t: number)
	if not page.Visible or not refs.logView or not refs.logView.Visible then
		return
	end
	local see = 0.32 - 0.28 * math.sin(t * 3.2)
	for _, nodes in groups do
		for _, node in nodes do
			if node.button.Visible and node.button:GetAttribute("Open") then
				node.rim.Transparency = see
			end
		end
	end
end

return RingsPage
