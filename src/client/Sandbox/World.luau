--!strict
-- The sandbox's plots as this client sees them: a copy of each plot's grid
-- (Shared.Logic.Plot), kept up by the server ("PlotSync" whole, "PlotEdit"
-- what changed), and the parts drawn from it. The server makes no blocks.
--
-- A block is one plain cube wearing its material's tile (Shared.SandboxSkin)
-- and lies the same way round everywhere, so neighbours' tiles run on into
-- each other. A block shut in on every side isn't drawn. Everything else is
-- a small model (Shared.SandboxModels). Plots are drawn a few milliseconds'
-- worth a frame, what the server changes in them too: the one you stand at
-- first, then yours, then the nearest, up to a number of parts this device
-- can carry. Nothing is drawn while you are at the bench.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage.Shared
local Rules = require(Shared.SandboxRules)
local Items = require(Shared.SandboxItems)
local Models = require(Shared.SandboxModels)
local Skin = require(Shared.SandboxSkin)
local Signal = require(Shared.Signal)
local Plot = require(Shared.Logic.Plot)

export type Mover = { part: BasePart, role: string, base: CFrame, size: Vector3, nth: number }
export type Drawn = {
	root: Instance, -- the one part or the model
	cell: Plot.Cell,
	foot: CFrame, -- the middle of its floor, turned its way
	count: number, -- parts
	movers: { Mover }?, -- pieces with a role (Shared.SandboxModels)
	light: PointLight?, -- on only near you (Works)
}
export type Site = {
	slot: number,
	owner: number,
	level: number,
	plot: Plot.Plot,
	centre: Vector3,
	folder: Folder?, -- nil while it isn't drawn
	drawn: { [number]: Drawn },
	queue: { number }, -- cells still to draw
	stale: { [number]: boolean }, -- of those, the ones to draw again
	head: number,
	count: number, -- parts drawn
	need: number?, -- parts it takes whole, as far as we know
	best: string?, -- the find its display stands show
	-- the machines on it, by item id: { [its cell]: true }
	things: { [string]: { [number]: boolean } },
}

local CELL = Rules.CELL
local touchOnly = UserInputService.TouchEnabled and not UserInputService.MouseEnabled
-- parts drawn at once: a phone's and a computer's (*calls*)
local LIMIT = if touchOnly then 7000 else 22000
local MOST = LIMIT * 2 -- parts of one plot, whatever is on it
local FRAME = 0.003 -- seconds of drawing a frame
local BESIDE = 40 -- studs off a plot's edge that still count as being at it
local GUESS = 2 -- seconds a guess of ours is held against the server's older news

local World = {
	sites = {} :: { [number]: Site },
	-- a plot came, went or was sent whole again
	Changed = Signal.new() :: Signal.Signal<Site>,
	-- one thing in it changed: (site, its cell)
	Edited = Signal.new() :: Signal.Signal<Site, number>,
	-- lights further than this from here start off (Works lights the nearest)
	lit = math.huge,
	litFrom = Vector3.zero,
}

local localPlayer = Players.LocalPlayer
local view: Folder
-- which thing a part belongs to
local homes: { [Instance]: number } = {}
local siteOfPart: { [Instance]: Site } = {}
-- cells of our own plot changed here and not yet answered by the server
local guesses: { [number]: { count: number, at: number } } = {}

---------------------------------------------------------------------------
-- Finding things
---------------------------------------------------------------------------
function World.own(): Site?
	local slot = localPlayer:GetAttribute("Plot")
	local site = if type(slot) == "number" then World.sites[slot] else nil
	return if site and site.owner == localPlayer.UserId then site else nil
end

-- The thing a part belongs to.
function World.thing(part: Instance?): (Site?, number?)
	if not part then
		return nil, nil
	end
	return siteOfPart[part], homes[part]
end

-- The plot a point is over, and the cell it is in (nil above or below the
-- grid). `slack`: studs past the edge that still count.
function World.at(point: Vector3, slack: number?): (Site?, number?)
	for _, site in World.sites do
		local from = point - site.centre
		local half = site.plot.side * CELL / 2 + (slack or 0)
		if math.abs(from.X) <= half and math.abs(from.Z) <= half then
			return site, Plot.at(from)
		end
	end
	return nil, nil
end

-- Where a thing's foot is, turned the way it faces.
function World.foot(site: Site, home: number, rot: number): CFrame
	local at = site.centre + Plot.offset(home) - Vector3.new(0, CELL / 2, 0)
	return CFrame.new(at) * CFrame.Angles(0, -rot * math.pi / 2, 0)
end

-- The cells of a site's `id` machines.
function World.things(site: Site, id: string): { [number]: boolean }
	return site.things[id] or {}
end

-- The plot a point is over or beside, and whether it is one's own.
function World.siteNear(point: Vector3): Site?
	return (World.at(point, CELL * 2))
end

-- What rays look at: the plots and the ground.
local rayParams = RaycastParams.new()
rayParams.FilterType = Enum.RaycastFilterType.Include
function World.raycast(from: Vector3, way: Vector3): RaycastResult?
	return Workspace:Raycast(from, way, rayParams)
end

---------------------------------------------------------------------------
-- Drawing one thing
---------------------------------------------------------------------------
-- a block's part per shape and look, ready to clone
local dressed: { [string]: BasePart } = {}

local function blockPart(shape: Skin.Shape, id: string, paint: string?): BasePart
	local look = Skin.look(id, paint)
	local clear = id == "@glass"
	local key = `{shape}|{look}|{clear}`
	local made = dressed[key]
	if not made then
		made = Skin.part(shape, look, clear)
		if touchOnly then
			made.CastShadow = false
		end
		dressed[key] = made
	end
	return made:Clone()
end

-- What joins to its neighbours, so is drawn again when one changes.
local JOINS: { [string]: boolean } =
	{ ["@fence"] = true, ["@wire"] = true, ["@torch"] = true, ["@lever"] = true }
local WAYS = { { 1, 0, 0 }, { -1, 0, 0 }, { 0, 0, 1 }, { 0, 0, -1 } }
-- where a thing's front looks, by its turn: 0 to -Z, then clockwise
local FRONTS = { { 0, 0, -1 }, { 1, 0, 0 }, { 0, 0, 1 }, { -1, 0, 0 } }

local function joins(id: string, other: string): boolean
	if id == "@fence" then
		return other == "@fence" or other == "@gate" or Plot.opaque(other)
	end
	local item = Items.get(other)
	return item ~= nil and (other == "@wire" or item.wired == true or item.switch == true)
end

local function around(site: Site, home: number, cell: Plot.Cell): Models.Around
	if cell.id == "@fence" or cell.id == "@wire" then
		local links = table.create(4, false)
		for i, way in WAYS do
			local near = Plot.step(home, way[1], way[2], way[3])
			local other = if near then Plot.get(site.plot, near) else nil
			links[i] = other ~= nil and joins(cell.id, other.id)
		end
		return { links = links }
	end
	-- a torch or a lever with nothing under it hangs on the wall behind it
	local under = Plot.step(home, 0, -1, 0)
	if under and not site.plot.filled[under] then
		local front = FRONTS[cell.rot % 4 + 1]
		local behind = Plot.step(home, -front[1], 0, -front[3])
		if behind and site.plot.filled[behind] then
			return { wall = 0 }
		end
	end
	return {}
end

-- The slab a display stand shows: the one it is painted as, else its
-- owner's rarest find (the server's "BestFind").
local function shownOn(site: Site, cell: Plot.Cell): string
	if cell.paint then
		return Skin.look("@planks", cell.paint)
	end
	local owner = Players:GetPlayerByUserId(site.owner)
	local best = if owner then owner:GetAttribute("BestFind") else nil
	return Skin.look(if type(best) == "string" then best else "@planks")
end

local function register(site: Site, home: number, root: Instance)
	if root:IsA("BasePart") then
		homes[root], siteOfPart[root] = home, site
	end
	for _, inst in root:GetDescendants() do
		if inst:IsA("BasePart") then
			homes[inst], siteOfPart[inst] = home, site
		end
	end
end

local function forget(root: Instance)
	homes[root], siteOfPart[root] = nil, nil
	for _, inst in root:GetDescendants() do
		homes[inst], siteOfPart[inst] = nil, nil
	end
end

local function erase(site: Site, home: number)
	local drawn = site.drawn[home]
	if drawn then
		site.drawn[home] = nil
		site.count -= drawn.count
		forget(drawn.root)
		drawn.root:Destroy()
	end
end

-- A ladder's own shape is thin rungs: the climbing is done on an unseen
-- truss, which every avatar can climb.
local function truss(foot: CFrame): BasePart
	local part = Instance.new("TrussPart")
	part.Name = "Climb"
	part.Size = Vector3.new(2, CELL, 2)
	part.CFrame = foot * CFrame.new(0, CELL / 2, 1)
	part.Transparency = 1
	part.Anchored = true
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	return part
end

local BELT_SPEED = 14 -- studs a second

local function model(site: Site, home: number, cell: Plot.Cell, foot: CFrame): Drawn
	local built = Instance.new("Model")
	built.Name = cell.id
	local movers: { Mover } = {}
	local light: PointLight? = nil
	local pieces = Models.pieces(cell.id, cell, around(site, home, cell))
	local count = #pieces
	for i, piece in pieces do
		local part: BasePart
		if cell.id == "@fence" and i == 1 then
			-- the post wears the planks' tile like the blocks beside it
			part = blockPart("Bar", cell.id, cell.paint)
			part.CFrame = foot * CFrame.new(0, CELL / 2, 0) * part.CFrame
		elseif piece.role == "show" then
			part = Skin.part("Cube", shownOn(site, cell))
			part.Size = piece.size
			part.CFrame = foot * piece.cf * part.CFrame.Rotation
			part.CanCollide = false
		else
			part = Models.part(piece, cell.paint)
			part.CFrame = foot * part.CFrame
		end
		if cell.id == "@ladder" then
			part.CanCollide = false
		elseif cell.id == "@belt" then
			part.AssemblyLinearVelocity = foot.LookVector * BELT_SPEED
		end
		if touchOnly then
			part.CastShadow = false
		end
		if piece.light then
			light = part:FindFirstChildOfClass("PointLight")
			if light then
				light.Enabled = (foot.Position - World.litFrom).Magnitude <= World.lit
			end
		end
		if piece.role then
			table.insert(
				movers,
				{ part = part, role = piece.role, base = part.CFrame, size = part.Size, nth = i }
			)
		end
		part.Parent = built
	end
	if cell.id == "@ladder" then
		truss(foot).Parent = built
		count += 1
	end
	return {
		root = built,
		cell = cell,
		foot = foot,
		count = count,
		movers = if #movers > 0 then movers else nil,
		light = light,
	}
end

local function draw(site: Site, home: number)
	erase(site, home)
	local folder = site.folder
	local cell = site.plot.cells[home]
	if not folder or not cell then
		return
	end
	if cell.on and Models.SHIPS[cell.id] then
		return -- out sailing
	end
	local shape = Skin.shape(cell.id)
	local drawn: Drawn
	if shape and shape ~= "Bar" then
		if shape == "Cube" and Plot.opaque(cell.id) and Plot.buried(site.plot, home) then
			return
		end
		-- blocks lie one way whichever way you faced; stairs turn
		local foot = World.foot(site, home, if shape == "Stairs" then cell.rot else 0)
		local middle = foot * CFrame.new(0, CELL / 2, 0)
		local part = blockPart(shape, cell.id, cell.paint)
		part.CFrame = middle * part.CFrame
		local ramp = part:FindFirstChild("Ramp")
		if ramp and ramp:IsA("BasePart") then
			ramp.CFrame = middle
		end
		drawn = { root = part, cell = cell, foot = foot, count = 1 }
	else
		-- fences and wires join along the grid, so they never turn
		local still = cell.id == "@fence" or cell.id == "@wire"
		drawn = model(site, home, cell, World.foot(site, home, if still then 0 else cell.rot))
	end
	site.drawn[home] = drawn
	site.count += drawn.count
	register(site, home, drawn.root)
	drawn.root.Parent = folder
end

-- Has a thing drawn again when its turn comes (World.frame): a lever can
-- change hundreds at once.
local function later(site: Site, home: number)
	if not site.stale[home] then
		site.stale[home] = true
		table.insert(site.queue, home)
	end
end

-- Draws a thing again, and whatever beside it that its change shows, hides
-- or joins up: right away (`now`: what we did ourselves) or in turn.
-- `cells`: every cell it covers or covered.
local function refresh(site: Site, home: number, cells: { number }, now: boolean?)
	if not site.folder then
		return
	end
	local redraw = if now then draw else later
	redraw(site, home)
	local seen: { [number]: boolean } = { [home] = true }
	for _, at in cells do
		for _, side in Plot.SIDES do
			local near = Plot.step(at, side[1], side[2], side[3])
			local cell, other = nil, nil
			if near then
				cell, other = Plot.get(site.plot, near)
			end
			if cell and other and not seen[other] then
				seen[other] = true
				-- a block now shut in goes, one now open comes
				local shown = site.drawn[other] ~= nil
				if
					JOINS[cell.id]
					or (Plot.opaque(cell.id) and shown == Plot.buried(site.plot, other))
				then
					redraw(site, other)
				end
			end
		end
	end
end

---------------------------------------------------------------------------
-- A plot's ground: lawn, kerb and its owner's name
---------------------------------------------------------------------------
local function buildGround(site: Site, folder: Folder)
	local across = site.plot.side * CELL
	local function slab(name: string, size: Vector3, at: Vector3, color: string): Part
		local part = Instance.new("Part")
		part.Name = name
		part.Anchored = true
		part.CanTouch = false
		part.CanQuery = false
		part.CastShadow = false
		part.Size = size
		part.Position = site.centre + at
		part.TopSurface = Enum.SurfaceType.Smooth
		part.BottomSurface = Enum.SurfaceType.Smooth
		part.Color = Color3.fromHex(color)
		part.Parent = folder
		return part
	end
	local lawn = slab("Lawn", Vector3.new(across, 0.1, across), Vector3.zero, "#8FC065")
	lawn.Material = Enum.Material.Grass
	lawn.MaterialVariant = "Grass"
	lawn.CanCollide = false
	for i, way in { Vector3.xAxis, -Vector3.xAxis, Vector3.zAxis, -Vector3.zAxis } do
		local size = if way.X ~= 0
			then Vector3.new(0.7, 0.8, across + 1.4)
			else Vector3.new(across + 1.4, 0.8, 0.7)
		local kerb = slab(`Kerb{i}`, size, way * (across / 2 + 0.35), "#C9C4CE")
		kerb.Material = Enum.Material.Slate
		kerb.MaterialVariant = "StoneFace"
	end
	local post = Instance.new("Attachment")
	post.Name = "Name"
	local anchor =
		slab("Sign", Vector3.new(1, 0.2, 1), Vector3.new(0, 0, across / 2 + 1), "#FFFFFF")
	anchor.Transparency = 1
	anchor.CanCollide = false
	post.Position = Vector3.new(0, 8, 0)
	post.Parent = anchor
	local gui = Instance.new("BillboardGui")
	gui.Name = "Owner"
	gui.Adornee = post
	gui.Size = UDim2.fromScale(22, 3)
	gui.MaxDistance = 340
	gui.LightInfluence = 0
	gui.ResetOnSpawn = false
	local label = Instance.new("TextLabel")
	label.BackgroundTransparency = 1
	label.Size = UDim2.fromScale(1, 1)
	label.FontFace = Font.new("rbxasset://fonts/families/FredokaOne.json")
	label.TextScaled = true
	label.TextColor3 = Color3.fromHex("#FFF3DC")
	local owner = Players:GetPlayerByUserId(site.owner)
	label.Text = if site.owner == localPlayer.UserId
		then "Your plot"
		elseif owner then `{owner.DisplayName}'s plot`
		else "A plot"
	local rim = Instance.new("UIStroke")
	rim.Color = Color3.fromHex("#2A1B14")
	rim.Thickness = 2
	rim.Parent = label
	label.Parent = gui
	gui.Parent = anchor
end

---------------------------------------------------------------------------
-- Which plots are drawn
---------------------------------------------------------------------------
local function hide(site: Site)
	local folder = site.folder
	if not folder then
		return
	end
	site.folder = nil
	for _, drawn in site.drawn do
		forget(drawn.root)
	end
	table.clear(site.drawn)
	table.clear(site.queue)
	table.clear(site.stale)
	site.head, site.count = 1, 0
	folder:Destroy()
end

local function show(site: Site)
	hide(site)
	local folder = Instance.new("Folder")
	folder.Name = `Plot{site.slot}`
	buildGround(site, folder)
	folder.Parent = view
	site.folder = folder
	for home in site.plot.cells do
		table.insert(site.queue, home)
	end
	table.sort(site.queue) -- from the ground up
	site.head = 1
end

-- Parts a thing takes, by its id.
local partsOf: { [string]: number } = {}

-- The parts a plot not drawn yet may take: at most, since what is shut in
-- isn't drawn.
local function estimate(site: Site): number
	local n = 0
	for _, cell in site.plot.cells do
		local each = partsOf[cell.id]
		if not each then
			local shape = Skin.shape(cell.id)
			each = if shape and shape ~= "Bar"
				then 1
				else math.max(1, #Models.pieces(cell.id, cell))
			partsOf[cell.id] = each
		end
		n += each
	end
	return n
end

local function done(site: Site): boolean
	return site.folder ~= nil and site.head > #site.queue
end

-- The plot you stand on or in front of.
local function here(): Site?
	local character = localPlayer.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if not root or not root:IsA("BasePart") then
		return nil
	end
	local best: Site? = nil
	local bestAway = BESIDE
	for _, site in World.sites do
		local from = root.Position - site.centre
		local away = math.max(math.abs(from.X), math.abs(from.Z)) - site.plot.side * CELL / 2
		if away < bestAway then
			best, bestAway = site, away
		end
	end
	return best
end

-- What an owner's display stands show changed.
local function tendStands(site: Site)
	local owner = Players:GetPlayerByUserId(site.owner)
	local best = if owner then owner:GetAttribute("BestFind") else nil
	if type(best) == "string" and best ~= site.best then
		site.best = best
		for home in World.things(site, "@stand") do
			later(site, home)
		end
	end
end

-- The one you are at, yours, then the nearest, as many as fit the budget.
-- The first is drawn whatever it takes (to MOST).
local function choose(from: Vector3)
	local order: { Site } = {}
	for _, site in World.sites do
		table.insert(order, site)
	end
	local at, own = here(), World.own()
	local function rank(site: Site): number
		return if site == at then 0 elseif site == own then 1 else 2
	end
	table.sort(order, function(a, b)
		local ra, rb = rank(a), rank(b)
		if ra ~= rb then
			return ra < rb
		end
		return (a.centre - from).Magnitude < (b.centre - from).Magnitude
	end)
	local left = LIMIT
	for i, site in order do
		-- what it took when it last stood whole, so one that fits stays
		local need = if done(site)
			then site.count
			else math.max(site.count, site.need or estimate(site))
		site.need = need
		if i == 1 or need <= left then
			left -= need
			if not site.folder then
				show(site)
			end
			tendStands(site)
		else
			hide(site)
		end
	end
end

local sinceChoice = math.huge

-- Every frame while you are out on the field: draws what is waiting, for
-- `rush` seconds at most (behind the black, when more time is fine).
function World.frame(dt: number, from: Vector3, rush: number?)
	sinceChoice += dt
	if sinceChoice > (if rush then 0.1 else 1) then
		sinceChoice = 0
		choose(from)
	end
	local stop = os.clock() + (rush or FRAME)
	-- false once the time is up
	local function work(site: Site?): boolean
		if not site or not site.folder then
			return true
		end
		while site.head <= #site.queue do
			local home = site.queue[site.head]
			site.head += 1
			if site.stale[home] or (not site.drawn[home] and site.count < MOST) then
				site.stale[home] = nil
				draw(site, home)
				if os.clock() > stop then
					return false
				end
			end
		end
		table.clear(site.queue)
		site.head = 1
		return true
	end
	if not work(here()) or not work(World.own()) then
		return
	end
	for _, site in World.sites do
		if not work(site) then
			return
		end
	end
end

-- Whether you are there and the plot you came to (`slot`: that one) stands
-- complete.
function World.settled(slot: number?): boolean
	local site = here()
	return site ~= nil and (slot == nil or site.slot == slot) and done(site)
end

-- Back at the bench: the plots are kept up to date but not drawn.
function World.leave()
	for _, site in World.sites do
		hide(site)
	end
	sinceChoice = math.huge
end

---------------------------------------------------------------------------
-- Changes
---------------------------------------------------------------------------
-- Keeps a site's list of machines, so nothing has to look through every
-- cell for them.
local function list(site: Site, home: number)
	for _, homes in site.things do
		homes[home] = nil
	end
	local cell = site.plot.cells[home]
	if cell and Items.isItem(cell.id) and not Plot.opaque(cell.id) then
		local homes = site.things[cell.id]
		if not homes then
			homes = {}
			site.things[cell.id] = homes
		end
		homes[home] = true
	end
	if not site.folder then
		site.need = nil -- to be reckoned again
	end
end

local function changed(site: Site, home: number)
	list(site, home)
	World.Edited:Fire(site, home)
end

local function guessed(home: number)
	local guess = guesses[home]
	if guess then
		guess.count += 1
		guess.at = os.clock()
	else
		guesses[home] = { count = 1, at = os.clock() }
	end
end

-- Puts a thing down on our own plot before the server says so.
function World.put(site: Site, index: number, cell: Plot.Cell): boolean
	if not Plot.put(site.plot, index, cell) then
		return false
	end
	guessed(index)
	refresh(site, index, Plot.covers(cell.id, index, cell.rot) or { index }, true)
	changed(site, index)
	return true
end

-- Takes up whatever covers a cell; what it was.
function World.take(site: Site, index: number): (Plot.Cell?, number?)
	local cell, home = Plot.take(site.plot, index)
	if cell and home then
		guessed(home)
		refresh(site, home, Plot.covers(cell.id, home, cell.rot) or { home }, true)
		changed(site, home)
	end
	return cell, home
end

function World.paint(site: Site, home: number, look: string?)
	local cell = site.plot.cells[home]
	if cell then
		cell.paint = look
		guessed(home)
		refresh(site, home, {}, true)
		changed(site, home)
	end
end

local function onSync(slot: unknown, owner: unknown, level: unknown, text: unknown)
	if type(slot) ~= "number" or type(owner) ~= "number" or type(level) ~= "number" then
		return
	end
	local old = World.sites[slot]
	if old then
		hide(old)
		World.sites[slot] = nil
	end
	if owner == 0 then
		if old then
			old.owner = 0
			World.Changed:Fire(old)
		end
		return
	end
	local site: Site = {
		slot = slot,
		owner = owner,
		level = level,
		plot = (Plot.decode(text, Rules.size(level).side)),
		centre = Rules.centre(slot),
		folder = nil,
		drawn = {},
		queue = {},
		stale = {},
		head = 1,
		count = 0,
		things = {},
	}
	for home in site.plot.cells do
		list(site, home)
	end
	World.sites[slot] = site
	if owner == localPlayer.UserId then
		table.clear(guesses)
	end
	sinceChoice = math.huge
	World.Changed:Fire(site)
end

-- One cell as the server has it now.
local function settle(site: Site, home: number, id: string, flags: number, paint: string?)
	local plot = site.plot
	local was = plot.cells[home]
	if id == "" then
		if was then
			local covers = Plot.covers(was.id, home, was.rot) or { home }
			Plot.take(plot, home)
			refresh(site, home, covers)
			changed(site, home)
		end
		return
	end
	local now = Plot.cell(id, flags, paint)
	if was and was.id == id and was.rot == now.rot then
		if was.on ~= now.on or was.var ~= now.var or was.paint ~= now.paint then
			was.on, was.var, was.paint = now.on, now.var, now.paint
			refresh(site, home, {})
			changed(site, home)
		end
		return
	end
	-- what we had there wrongly goes first
	local covers = Plot.covers(id, home, now.rot) or { home }
	for _, at in covers do
		local wrong, there = Plot.get(plot, at)
		if wrong and there then
			local cells = Plot.covers(wrong.id, there, wrong.rot) or { there }
			Plot.take(plot, at)
			refresh(site, there, cells)
			changed(site, there)
		end
	end
	if Plot.put(plot, home, now) then
		refresh(site, home, covers)
	end
	changed(site, home)
end

-- `sure`: some of our changes to these were turned down together, so this
-- answers them all.
local function onEdit(slot: unknown, list: unknown, sure: unknown)
	local site = if type(slot) == "number" then World.sites[slot] else nil
	if not site or type(list) ~= "table" then
		return
	end
	local values = list :: { any }
	local own = site == World.own()
	for i = 1, #values - 3, 4 do
		local home, id, flags, paint = values[i], values[i + 1], values[i + 2], values[i + 3]
		local guess = if own then guesses[home] else nil
		if guess then
			guess.count -= 1
			if sure == true or guess.count <= 0 or os.clock() - guess.at > GUESS then
				guesses[home] = nil
				guess = nil
			end
		end
		-- an answer to an earlier change of ours, with a later one still to
		-- be answered: what we show is newer
		if not guess then
			settle(site, home, id, flags, if paint ~= "" then paint else nil)
		end
	end
end

---------------------------------------------------------------------------
-- Lifecycle
---------------------------------------------------------------------------
-- Draws everything again (the block shapes came in).
local function redress()
	table.clear(dressed)
	for _, site in World.sites do
		hide(site)
	end
	sinceChoice = math.huge
end

function World.init()
	local Net = require(Shared.Net)
	view = Instance.new("Folder")
	view.Name = "SandboxView"
	view.Parent = Workspace
	Net.event("PlotSync").OnClientEvent:Connect(onSync)
	Net.event("PlotEdit").OnClientEvent:Connect(onEdit)
end

function World.start()
	task.spawn(function()
		local ground = Workspace:WaitForChild("Sandbox", 60)
		rayParams.FilterDescendantsInstances = if ground then { view, ground } else { view }
	end)
	if not Skin.ready() or not ReplicatedStorage:FindFirstChild(Skin.MESHES) then
		task.spawn(function()
			local meshes = ReplicatedStorage:WaitForChild(Skin.MESHES, 120)
			if meshes then
				local expected = meshes:GetAttribute("Expected")
				local waited = 0
				while
					type(expected) == "number"
					and #meshes:GetChildren() < expected
					and waited < 60
				do
					waited += task.wait(0.2)
				end
				redress()
			end
		end)
	end
end

return World
