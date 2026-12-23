--!strict
-- The sandbox (request: "Make a sandbox. Players can put down materials they
-- break as blocks like in minecraft, and craft functional items ... Players
-- can also upgrade plot size with money"): one flat field with a plot for
-- each player (Shared.SandboxRules).
--
-- The server keeps every plot's grid (Logic/Plot) and checks every change;
-- it builds no blocks. Clients draw them from the grid: whole when they
-- first come out ("PlotSync"), then what changes ("PlotEdit"). What needs
-- to be real for everyone is made here: the ground, seats and ships.
--
-- A block comes out of the stash when it goes down and back into it when it
-- is taken up. Only a plot's owner builds on it; anyone may use its doors,
-- switches, chairs and ships.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage.Shared
local Config = require(Shared.Config)
local Net = require(Shared.Net)
local SandboxItems = require(Shared.SandboxItems)
local SandboxModels = require(Shared.SandboxModels)
local Rules = require(Shared.SandboxRules)
local Types = require(Shared.Types)
local Aim = require(Shared.Logic.Aim)
local Crafting = require(Shared.Logic.Crafting)
local Format = require(Shared.Logic.Format)
local Leaderboard = require(Shared.Logic.Leaderboard)
local Plot = require(Shared.Logic.Plot)
local Wiring = require(Shared.Logic.Wiring)
local Guard = require(script.Parent.Parent.Util.Guard)
local RateLimit = require(script.Parent.Parent.Util.RateLimit)
local PlayerData = require(script.Parent.PlayerData)
local Stations = require(script.Parent.Stations)

type Profile = Types.Profile
type Counts = { [string]: number }

type Site = {
	slot: number,
	player: Player,
	profile: Profile,
	plot: Plot.Plot,
	changed: boolean, -- since its text was last written
	-- what its switches may still work (SIGNAL_RATE)
	charge: number,
	chargedAt: number,
}
type Ship = {
	model: Model,
	root: BasePart,
	seat: VehicleSeat,
	slot: number,
	cell: Plot.Cell,
	empty: number,
}

local PLATE_SECONDS = 3
local SHIP_WAIT = 20 -- seconds an empty ship stays out before it goes back
-- Things a plot's switches may work a second, and saved up: every client
-- drawing the plot draws each of them again. (A lever on 300 lamps can be
-- flipped twice at once, then about every other second.)
local SIGNAL_RATE = 160
local SIGNAL_BURST = 600
-- Building turned down for speed is answered this many seconds later, for
-- at most so many cells at once.
local REFUSED_WAIT = 0.4
local REFUSED_MAX = 1000
local WALL = 600 -- studs up the field's unseen edge goes

local Sandbox = {}

local folder: Folder
local sites: { [number]: Site } = {}
local siteOf: { [Player]: Site } = {}
-- players who have been out once: they hold every plot, so they get changes
local watching: { [Player]: boolean } = {}
local ships: { [Plot.Cell]: Ship } = {}
local seats: { [Plot.Cell]: Seat } = {}

local function notice(player: Player, message: string)
	Net.event("Notice"):FireClient(player, message)
end

---------------------------------------------------------------------------
-- The field
---------------------------------------------------------------------------
local function buildField()
	folder = Instance.new("Folder")
	folder.Name = "Sandbox"
	local function part(name: string, size: Vector3, at: Vector3): Part
		local p = Instance.new("Part")
		p.Name = name
		p.Anchored = true
		p.Size = size
		p.Position = Rules.ORIGIN + at
		p.TopSurface = Enum.SurfaceType.Smooth
		p.BottomSurface = Enum.SurfaceType.Smooth
		p.CastShadow = false
		p.CanTouch = false
		p.Parent = folder
		return p
	end
	local ground = part("Ground", Vector3.new(Rules.FIELD, 8, Rules.FIELD), Vector3.new(0, -4, 0))
	ground.Material = Enum.Material.Grass
	ground.MaterialVariant = "Grass"
	ground.Color = Color3.fromHex("#6FA34A")
	-- walls nobody sees, so nobody walks or flies off it
	local half = Rules.FIELD / 2
	for i, side in { Vector3.xAxis, -Vector3.xAxis, Vector3.zAxis, -Vector3.zAxis } do
		local across = if side.X ~= 0
			then Vector3.new(4, WALL, Rules.FIELD)
			else Vector3.new(Rules.FIELD, WALL, 4)
		local wall = part(`Edge{i}`, across, side * half + Vector3.new(0, WALL / 2, 0))
		wall.Transparency = 1
		wall.CanQuery = false
	end
	folder.Parent = Workspace
end

---------------------------------------------------------------------------
-- Telling clients
---------------------------------------------------------------------------
-- The plot's text, brought up to date in the profile: before a save, and
-- before a client is sent it.
local function write(site: Site): string
	if site.changed then
		site.profile.sandbox.plot = Plot.encode(site.plot)
		site.changed = false
	end
	return site.profile.sandbox.plot
end

local function syncTo(player: Player, site: Site)
	Net.event("PlotSync")
		:FireClient(player, site.slot, site.player.UserId, site.profile.sandbox.size, write(site))
end

local function syncAll(site: Site)
	for player in watching do
		syncTo(player, site)
	end
end

-- The cells as they are now, for "PlotEdit": four values each.
local function describe(site: Site, cells: { number }): { number | string }
	local out: { number | string } = {}
	local seen: { [number]: boolean } = {}
	for _, index in cells do
		if not seen[index] then
			seen[index] = true
			local cell = site.plot.cells[index]
			table.insert(out, index)
			table.insert(out, if cell then cell.id else "")
			table.insert(out, if cell then Plot.flags(cell) else 0)
			table.insert(out, if cell and cell.paint then cell.paint else "")
		end
	end
	return out
end

local function announce(site: Site, cells: { number })
	if #cells == 0 then
		return
	end
	site.changed = true
	local list = describe(site, cells)
	for player in watching do
		Net.event("PlotEdit"):FireClient(player, site.slot, list)
	end
end

local function poke(site: Site, cells: { number })
	if #cells > 0 then
		for player in watching do
			Net.event("PlotPoke"):FireClient(player, site.slot, cells)
		end
	end
end

local function sendStock(player: Player, profile: Profile, ids: { [string]: boolean })
	local materials: Counts, items: Counts = {}, {}
	for id in ids do
		if SandboxItems.isItem(id) then
			items[id] = profile.sandbox.items[id] or 0
		else
			materials[id] = profile.materials[id] or 0
		end
	end
	Net.event("PlotStock"):FireClient(player, materials, items)
end

-- Puts a client that guessed wrong right again: the cells it named, the
-- things that stand in them (a door is kept in its lower cell) and how many
-- of those it has. `sure`: whatever else it still waits to hear about them.
local function correct(player: Player, site: Site, cells: { number }, sure: boolean?)
	if #cells == 0 then
		return
	end
	local all = table.clone(cells)
	local ids: { [string]: boolean } = {}
	for _, index in cells do
		local cell, home = Plot.get(site.plot, index)
		if cell and home then
			ids[cell.id] = true
			table.insert(all, home)
		end
	end
	Net.event("PlotEdit"):FireClient(player, site.slot, describe(site, all), sure)
	if next(ids) then
		sendStock(player, site.profile, ids)
	end
end

---------------------------------------------------------------------------
-- Stash
---------------------------------------------------------------------------
local function held(profile: Profile, id: string): number
	local from = if SandboxItems.isItem(id) then profile.sandbox.items else profile.materials
	return from[id] or 0
end

local function add(profile: Profile, id: string, count: number)
	local into = if SandboxItems.isItem(id) then profile.sandbox.items else profile.materials
	local n = (into[id] or 0) + count
	into[id] = if n > 0 then n else nil :: any
end

---------------------------------------------------------------------------
-- Checks
---------------------------------------------------------------------------
-- How many cells one request of a player's may touch: more than one takes
-- a wand.
local function mostCells(profile: Profile): number
	return Aim.batch(Aim.reach(profile.sandbox.items))
end

local function rootOf(player: Player): BasePart?
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

local function humanoidOf(player: Player): Humanoid?
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	return if humanoid and humanoid.Health > 0 then humanoid else nil
end

local function near(player: Player, slot: number, index: number): boolean
	local root = rootOf(player)
	if not root or player:GetAttribute("Where") ~= "plot" then
		return false
	end
	local at = Rules.centre(slot) + Plot.offset(index)
	return (root.Position - at).Magnitude <= Rules.REACH + Rules.SLACK
end

-- The player's own plot, if they are out on the field with a live profile.
local function own(player: Player): Site?
	local site = siteOf[player]
	if not site or PlayerData.get(player) ~= site.profile then
		return nil
	end
	return if player:GetAttribute("Where") == "plot" then site else nil
end

-- A list of cells from a client: whole numbers in the grid, few enough.
local function cellList(raw: unknown): { number }?
	if type(raw) ~= "table" then
		return nil
	end
	local out: { number } = {}
	for i = 1, Rules.BATCH do
		local value = (raw :: any)[i]
		if value == nil then
			break
		end
		local index = Guard.integer(value, Plot.CELLS)
		if not index then
			return nil
		end
		out[i] = index
	end
	return if #out > 0 then out else nil
end

---------------------------------------------------------------------------
-- Ships and seats
---------------------------------------------------------------------------
local function dock(ship: Ship)
	ships[ship.cell] = nil
	ship.model:Destroy()
	local site = sites[ship.slot]
	if site then
		for index, cell in site.plot.cells do
			if cell == ship.cell then
				cell.on = false
				announce(site, { index })
				break
			end
		end
	end
end

-- Things made for a cell that is going.
local function clear(cell: Plot.Cell)
	local ship = ships[cell]
	if ship then
		ships[cell] = nil
		ship.model:Destroy()
	end
	local seat = seats[cell]
	if seat then
		seats[cell] = nil
		seat:Destroy()
	end
end

local function cframeOf(site: Site, index: number, cell: Plot.Cell): CFrame
	local at = Rules.centre(site.slot) + Plot.offset(index) - Vector3.new(0, Rules.CELL / 2, 0)
	return CFrame.new(at) * CFrame.Angles(0, -cell.rot * math.pi / 2, 0)
end

-- A chair or bed seats you on a real seat, made as you sit and gone when
-- you get up.
local function sit(player: Player, site: Site, index: number, cell: Plot.Cell)
	local humanoid = humanoidOf(player)
	if not humanoid or humanoid.SeatPart or seats[cell] then
		return
	end
	local seat = Instance.new("Seat")
	seat.Name = "SandboxSeat"
	seat.Size = Vector3.new(2, 0.4, 2)
	seat.CFrame = cframeOf(site, index, cell) * SandboxModels.seat(cell.id)
	seat.Transparency = 1
	seat.Anchored = true
	seat.CanCollide = false
	seat.CanQuery = false
	seat.Parent = folder
	seats[cell] = seat
	seat:GetPropertyChangedSignal("Occupant"):Connect(function()
		if not seat.Occupant and seats[cell] == seat then
			seats[cell] = nil
			task.defer(seat.Destroy, seat)
		end
	end)
	seat:Sit(humanoid)
	task.delay(1, function()
		if seats[cell] == seat and not seat.Occupant then
			seats[cell] = nil
			seat:Destroy()
		end
	end)
end

-- A ship: the thing on the plot becomes a real one over its berth, which
-- its driver's own client flies (Client.Sandbox.Ships); it holds still while
-- nobody drives.
local function board(player: Player, site: Site, index: number, cell: Plot.Cell)
	local humanoid = humanoidOf(player)
	local spec = SandboxModels.SHIPS[cell.id]
	if not humanoid or humanoid.SeatPart or not spec or ships[cell] then
		return
	end
	local model = SandboxModels.build(cell.id, cell)
	model.Name = "Ship"
	local berth = cframeOf(site, index, cell)
	local root = Instance.new("Part")
	root.Name = "Root"
	root.Size = spec.hull
	root.CFrame = berth * CFrame.new(0, spec.hull.Y / 2, 0)
	root.Transparency = 1
	root.CanCollide = false
	root.CanQuery = false
	root.CustomPhysicalProperties = PhysicalProperties.new(0.4, 0.3, 0)
	root.Anchored = true
	for _, part in model:GetDescendants() do
		if part:IsA("BasePart") then
			part.CFrame = berth * part.CFrame
			if part:GetAttribute("Role") == "prop" then
				-- a propeller: clients turn its weld
				local spin = Instance.new("Weld")
				spin.Name = "Spin"
				spin.Part0 = root
				spin.Part1 = part
				spin.C0 = root.CFrame:ToObjectSpace(part.CFrame)
				spin.Parent = part
			else
				local weld = Instance.new("WeldConstraint")
				weld.Part0 = root
				weld.Part1 = part
				weld.Parent = part
			end
			part.Massless = true
			part.Anchored = false
		end
	end
	root.Parent = model
	model.PrimaryPart = root
	local seat = Instance.new("VehicleSeat")
	seat.Name = "Helm"
	seat.Size = Vector3.new(2, 0.4, 2)
	seat.CFrame = berth * CFrame.new(spec.seat)
	seat.Transparency = 1
	seat.CanCollide = false
	seat.HeadsUpDisplay = false
	seat.Massless = true
	local hold = Instance.new("WeldConstraint")
	hold.Part0 = root
	hold.Part1 = seat
	hold.Parent = seat
	seat.Parent = model
	local attachment = Instance.new("Attachment")
	attachment.Name = "Centre"
	attachment.Parent = root
	local push = Instance.new("LinearVelocity")
	push.Name = "Push"
	push.Attachment0 = attachment
	push.RelativeTo = Enum.ActuatorRelativeTo.World
	-- enough to hold it up and move it smartly, not to ram through a wall
	push.MaxForce = root.Mass * 900 + 20000
	push.VectorVelocity = Vector3.zero
	push.Parent = root
	local turn = Instance.new("AlignOrientation")
	turn.Name = "Turn"
	turn.Mode = Enum.OrientationAlignmentMode.OneAttachment
	turn.Attachment0 = attachment
	turn.CFrame = root.CFrame.Rotation
	turn.MaxTorque = math.huge
	turn.Responsiveness = 12
	turn.Parent = root
	model:SetAttribute("Ship", cell.id)
	model.Parent = folder
	local ship: Ship = {
		model = model,
		root = root,
		seat = seat,
		slot = site.slot,
		cell = cell,
		empty = os.clock(),
	}
	ships[cell] = ship
	cell.on = true -- out: clients stop drawing the one at the berth
	announce(site, { index })
	seat:GetPropertyChangedSignal("Occupant"):Connect(function()
		if not model.Parent then
			return
		end
		local occupant = seat.Occupant
		local driver = if occupant
			then Players:GetPlayerFromCharacter(occupant.Parent :: Model)
			else nil
		ship.empty = os.clock()
		if driver then
			root.Anchored = false
			root:SetNetworkOwner(driver)
			model:SetAttribute("Driver", driver.UserId)
		else
			model:SetAttribute("Driver", nil)
			root.AssemblyLinearVelocity = Vector3.zero
			root.AssemblyAngularVelocity = Vector3.zero
			root.Anchored = true
		end
	end)
	seat:Sit(humanoid)
end

local function shipsHome()
	for _, ship in ships do
		if not ship.seat.Occupant and os.clock() - ship.empty > SHIP_WAIT then
			dock(ship)
		end
	end
end

---------------------------------------------------------------------------
-- Building
---------------------------------------------------------------------------
-- Whether a player may build again so soon. The client keeps under this
-- (Client.Sandbox.Build), so only a bad connection's bunched-up requests or
-- a cheat go over it. All that was turned down is answered together, a
-- moment later, with what is really there.
type Refused = { cells: { number }, ids: { [string]: boolean } }
local refused: { [Player]: Refused } = {}

local function mayBuild(player: Player, rawCells: unknown, rawId: unknown?): boolean
	if RateLimit.allow(player, "PlotBuild", 14, 24) then
		return true
	end
	local list = refused[player]
	if not list then
		local new: Refused = { cells = {}, ids = {} }
		refused[player], list = new, new
		task.delay(REFUSED_WAIT, function()
			refused[player] = nil
			local site = siteOf[player]
			if site then
				correct(player, site, new.cells, true)
				sendStock(player, site.profile, new.ids)
			end
		end)
	end
	local cells = if #list.cells < REFUSED_MAX then cellList(rawCells) else nil
	if cells then
		table.move(cells, 1, #cells, #list.cells + 1, list.cells)
		local id = Guard.id(rawId, 64)
		if id then
			list.ids[id] = true
		end
	end
	return false
end

local function onPlace(player: Player, rawId: unknown, rawTurn: unknown, rawCells: unknown)
	if not mayBuild(player, rawCells, rawId) then
		return
	end
	local id, turn, cells = Guard.id(rawId, 64), Guard.integer(rawTurn, 4), cellList(rawCells)
	local site = own(player)
	if not id or not turn or not cells or not site then
		return
	end
	local profile = site.profile
	-- held first: looking a loop's material up makes a record that stays, so
	-- only ids a player really has may get that far
	if held(profile, id) < 1 then
		correct(player, site, cells)
		sendStock(player, profile, { [id] = true })
		notice(player, "You're out of those")
		return
	elseif not Plot.placeable(id) then
		return
	end
	local cap = Rules.size(profile.sandbox.size).blocks
	if #cells > mostCells(profile) then
		correct(player, site, cells)
		return
	end
	local done: { number }, wrong: { number } = {}, {}
	local why: string? = nil
	for _, index in cells do
		local no = if held(profile, id) < 1
			then "You're out of those"
			elseif not near(player, site.slot, index) then "Too far away"
			else Plot.refusal(site.plot, id, index, turn, cap)
		if not no and Plot.put(site.plot, index, Plot.fresh(id, turn)) then
			add(profile, id, -1)
			table.insert(done, index)
		else
			why = why or no
			table.insert(wrong, index)
		end
	end
	announce(site, done)
	correct(player, site, wrong)
	sendStock(player, profile, { [id] = true })
	if #done == 0 and why then
		notice(player, why)
	end
end

local function onBreak(player: Player, rawCells: unknown)
	if not mayBuild(player, rawCells) then
		return
	end
	local cells = cellList(rawCells)
	local site = own(player)
	if not cells or not site then
		return
	end
	if #cells > mostCells(site.profile) then
		correct(player, site, cells)
		return
	end
	local done: { number }, wrong: { number } = {}, {}
	local ids: { [string]: boolean } = {}
	for _, index in cells do
		if near(player, site.slot, index) then
			local cell, home = Plot.take(site.plot, index)
			if cell and home then
				clear(cell)
				add(site.profile, cell.id, 1)
				ids[cell.id] = true
				table.insert(done, home)
			end
		else
			table.insert(wrong, index)
		end
	end
	announce(site, done)
	correct(player, site, wrong)
	if next(ids) then
		sendStock(player, site.profile, ids)
	end
end

local function onPaint(player: Player, rawLook: unknown, rawCells: unknown)
	if not mayBuild(player, rawCells) or type(rawLook) ~= "string" then
		return
	end
	local cells = cellList(rawCells)
	local site = own(player)
	if not cells or not site or #rawLook > 64 then
		return
	end
	local profile = site.profile
	local look: string? = if rawLook == "" then nil else rawLook
	local allowed = held(profile, "@painter") > 0
		and #cells <= mostCells(profile)
		and (
			look == nil
			or Rules.DYE_BY_ID[look] ~= nil
			or (profile.found[look] == true and Plot.look(look))
		)
	local done: { number }, wrong: { number } = {}, {}
	for _, index in cells do
		local cell, home = Plot.get(site.plot, index)
		if cell and home then
			if allowed and near(player, site.slot, index) and Plot.paintable(cell.id) then
				cell.paint = look
				table.insert(done, home)
			else
				table.insert(wrong, home)
			end
		end
	end
	announce(site, done)
	correct(player, site, wrong)
end

---------------------------------------------------------------------------
-- Using things
---------------------------------------------------------------------------
-- Works everything a switch leads to. False, with nothing done, when the
-- plot's switches have worked too much of late; `must` works it anyway (a
-- plate letting go).
local function signal(
	site: Site,
	home: number,
	on: boolean,
	changed: { number },
	must: boolean?
): boolean
	local now = os.clock()
	site.charge = math.min(SIGNAL_BURST, site.charge + (now - site.chargedAt) * SIGNAL_RATE)
	site.chargedAt = now
	if site.charge <= 0 and not must then
		return false
	end
	local targets, wires = Wiring.targets(site.plot, home)
	site.charge -= #targets + 1
	local pokes: { number } = {}
	for i, at in targets do
		local cell = site.plot.cells[at]
		local item = SandboxItems.get(cell.id)
		if item and item.use == "toggle" then
			if cell.on ~= on then
				cell.on = on
				table.insert(changed, at)
			end
		elseif item and on then
			table.insert(pokes, at)
			table.insert(pokes, wires[i])
		end
	end
	poke(site, pokes)
	return true
end

local function onUse(player: Player, rawSlot: unknown, rawIndex: unknown)
	if not RateLimit.allow(player, "PlotUse", 8, 12) then
		return
	end
	local slot, index =
		Guard.integer(rawSlot, Rules.slots() + 1), Guard.integer(rawIndex, Plot.CELLS)
	local site = if slot then sites[slot] else nil
	if not site or not index or not near(player, site.slot, index) then
		return
	end
	local cell, home = Plot.get(site.plot, index)
	local item = if cell then SandboxItems.get(cell.id) else nil
	if not cell or not home or not item then
		return
	end
	local changed = { home }
	if cell.id == "@plate" then
		if cell.on or not signal(site, home, true, changed) then
			return
		end
		cell.on = true
		announce(site, changed)
		task.delay(PLATE_SECONDS, function()
			if sites[site.slot] == site and site.plot.cells[home] == cell then
				cell.on = false
				local after = { home }
				signal(site, home, false, after, true)
				announce(site, after)
			end
		end)
	elseif item.use == "toggle" then
		if item.switch and not signal(site, home, not cell.on, changed) then
			return
		end
		cell.on = not cell.on
		announce(site, changed)
	elseif item.use == "cycle" then
		if site.player == player then
			cell.var = (cell.var + 1) % (item.states or 1)
			announce(site, changed)
		end
		if item.wired then
			poke(site, { home, 0 }) -- a note block sounds for whoever taps it
		end
	elseif item.use == "poke" then
		poke(site, { home, 0 })
	elseif item.use == "sit" then
		sit(player, site, home, cell)
	elseif item.use == "ship" then
		board(player, site, home, cell)
	end
end

local function onWear(player: Player, rawId: unknown)
	if not RateLimit.allow(player, "PlotWear", 4, 6) then
		return
	end
	local profile = PlayerData.get(player)
	local item = if type(rawId) == "string" then SandboxItems.get(rawId) else nil
	if profile and item and item.kind == "worn" and held(profile, item.id) > 0 then
		player:SetAttribute("Wears", item.id)
	else
		player:SetAttribute("Wears", nil)
	end
end

---------------------------------------------------------------------------
-- Crafting and growing
---------------------------------------------------------------------------
local function onCraft(player: Player, rawId: unknown, rawTimes: unknown)
	if not RateLimit.allow(player, "PlotCraft", 5, 8) then
		return
	end
	local site = siteOf[player]
	local item = if type(rawId) == "string" then SandboxItems.get(rawId) else nil
	local times = Guard.integer(rawTimes, Rules.CRAFT_MAX + 1)
	if not site or PlayerData.get(player) ~= site.profile or not item or not times or times < 1 then
		return
	end
	local profile = site.profile
	local why, lines = Crafting.make(
		item,
		times,
		profile.materials,
		profile.sandbox.items,
		Crafting.benches(site.plot.cells)
	)
	if why or not lines then
		notice(player, why or "That can't be made")
		return
	end
	local ids: { [string]: boolean } = { [item.id] = true }
	for _, line in lines do
		for id in line.uses do
			ids[id] = true
		end
	end
	sendStock(player, profile, ids)
end

local function onGrow(player: Player)
	if not RateLimit.allow(player, "PlotGrow", 2, 3) then
		return
	end
	local site = siteOf[player]
	if not site or PlayerData.get(player) ~= site.profile then
		return
	end
	local sandbox = site.profile.sandbox
	local next = Rules.SIZES[sandbox.size + 1]
	if not next then
		return
	end
	if site.profile.coins < next.price then
		notice(player, `You need {Format.number(next.price)} coins`)
		return
	end
	site.profile.coins -= next.price
	sandbox.size += 1
	site.plot.side = next.side
	PlayerData.pushProfile(player)
	syncAll(site)
	notice(player, `Your plot is {next.side} x {next.side} now`)
end

local function onBar(player: Player, rawPlace: unknown, rawId: unknown)
	if not RateLimit.allow(player, "PlotBar", 10, 20) then
		return
	end
	local profile = PlayerData.get(player)
	local place = Guard.integer(rawPlace, Rules.BAR + 1)
	if not profile or not place or place < 1 or type(rawId) ~= "string" or #rawId > 64 then
		return
	end
	-- a material the player has or had: any other name is nothing to remember
	if
		rawId == ""
		or SandboxItems.get(rawId)
		or profile.materials[rawId] ~= nil
		or profile.found[rawId] == true
	then
		profile.sandbox.bar[place] = rawId
	end
end

---------------------------------------------------------------------------
-- Coming and going
---------------------------------------------------------------------------
-- In front of a plot, facing it.
local function arrival(slot: number, side: number): CFrame
	local at = Rules.centre(slot) + Vector3.new(0, 0, side * Rules.CELL / 2 + 7)
	return CFrame.lookAt(at, at - Vector3.zAxis)
end

-- Lets go of a seat, and gives it a moment to, so it doesn't come along.
local function standUp(player: Player)
	local humanoid = humanoidOf(player)
	if humanoid and humanoid.SeatPart then
		humanoid.Sit = false
		task.wait()
	end
end

-- The first time out: every plot, the ones that matter to begin with now
-- and the rest a frame apart. What changes meanwhile is in what is sent.
local function watch(player: Player, first: Site)
	if watching[player] then
		return
	end
	watching[player] = true
	local mine = siteOf[player]
	syncTo(player, first)
	if mine and mine ~= first then
		syncTo(player, mine)
	end
	task.spawn(function()
		for slot = 1, Rules.slots() do
			local other = sites[slot]
			if other and other ~= first and other ~= mine then
				task.wait()
				if not watching[player] then
					return
				elseif sites[slot] == other then
					syncTo(player, other)
				end
			end
		end
	end)
end

-- What an unpainted Display Stand on this player's plot shows.
local function tellBest(player: Player)
	local profile = PlayerData.get(player)
	player:SetAttribute("BestFind", if profile then Leaderboard.bestMaterial(profile) else nil)
end

local function goOut(player: Player, slot: number?)
	standUp(player)
	local mine = siteOf[player]
	local site = if slot then sites[slot] else mine
	local character = player.Character
	local root = rootOf(player)
	local humanoid = humanoidOf(player)
	if not site or not character or not root or not humanoid then
		return
	end
	tellBest(player)
	watch(player, site)
	local height = if humanoid.RigType == Enum.HumanoidRigType.R6
		then 3
		else humanoid.HipHeight + root.Size.Y / 2
	character:PivotTo(arrival(site.slot, site.plot.side) + Vector3.new(0, height + 0.1, 0))
	root.AssemblyLinearVelocity = Vector3.zero
	root.Anchored = false
	player:SetAttribute("Where", "plot")
end

local function onTravel(player: Player, to: unknown, rawSlot: unknown)
	if to == "plot" then
		if RateLimit.allow(player, "TravelPlot", 1, 3) then
			goOut(player, Guard.integer(rawSlot, Rules.slots() + 1))
		end
	elseif to == "bench" and player:GetAttribute("Where") == "plot" then
		if RateLimit.allow(player, "TravelPlot", 1, 3) then
			standUp(player)
			player:SetAttribute("Wears", nil)
			Stations.placeAtBench(player)
		end
	end
end

local function open(player: Player, profile: Profile)
	if siteOf[player] or not player.Parent then
		return
	end
	local slot = 1
	while sites[slot] do
		slot += 1
	end
	if slot > Rules.slots() then
		warn("[Sandbox] no plot left on the field")
		return
	end
	local plot, spilled, readable =
		Plot.decode(profile.sandbox.plot, Rules.size(profile.sandbox.size).side)
	if not readable then
		-- better no plot this time than an empty one saved over it
		warn(`[Sandbox] {player.UserId}'s plot can't be read; left as it is`)
		return
	end
	local changed = next(spilled) ~= nil
	for id, count in spilled do
		add(profile, id, count)
	end
	for _, cell in plot.cells do
		if cell.on and (SandboxModels.SHIPS[cell.id] or cell.id == "@plate") then
			cell.on = false -- docked, and let go
			changed = true
		end
	end
	local site: Site = {
		slot = slot,
		player = player,
		profile = profile,
		plot = plot,
		changed = changed,
		charge = SIGNAL_BURST,
		chargedAt = os.clock(),
	}
	sites[slot] = site
	siteOf[player] = site
	player:SetAttribute("Plot", slot)
	tellBest(player)
	syncAll(site)
	if next(spilled) then
		PlayerData.pushProfile(player)
	end
end

local function close(player: Player)
	watching[player] = nil
	local site = siteOf[player]
	if not site then
		return
	end
	write(site) -- into the profile, whichever of us hears of it first
	siteOf[player] = nil
	sites[site.slot] = nil
	for _, cell in site.plot.cells do
		clear(cell)
	end
	for other in watching do
		Net.event("PlotSync"):FireClient(other, site.slot, 0, 1, "")
	end
end

---------------------------------------------------------------------------
-- QA (Systems/Cheats)
---------------------------------------------------------------------------
-- After the profile was wiped: a fresh plot on the same spot.
function Sandbox.debugReset(player: Player)
	if not Config.SANDBOX_ENABLED then
		return
	end
	local profile = PlayerData.get(player)
	local out = watching[player]
	close(player)
	if profile then
		watching[player] = out
		open(player, profile)
	end
end

function Sandbox.debugSize(player: Player, level: number): boolean
	local site = siteOf[player]
	if not site or level ~= math.clamp(math.floor(level), 1, #Rules.SIZES) then
		return false
	end
	write(site)
	site.profile.sandbox.size = level
	local plot, spilled = Plot.decode(site.profile.sandbox.plot, Rules.size(level).side)
	for _, cell in site.plot.cells do
		clear(cell)
	end
	site.plot = plot
	site.changed = true
	for id, count in spilled do
		add(site.profile, id, count)
	end
	PlayerData.pushProfile(player)
	syncAll(site)
	return true
end

---------------------------------------------------------------------------
-- Lifecycle
---------------------------------------------------------------------------
function Sandbox.init()
	if not Config.SANDBOX_ENABLED then
		return
	end
	buildField()
	Net.event("PlotPlace").OnServerEvent:Connect(onPlace)
	Net.event("PlotBreak").OnServerEvent:Connect(onBreak)
	Net.event("PlotPaint").OnServerEvent:Connect(onPaint)
	Net.event("PlotUse").OnServerEvent:Connect(onUse)
	Net.event("PlotWear").OnServerEvent:Connect(onWear)
	Net.event("PlotCraft").OnServerEvent:Connect(onCraft)
	Net.event("PlotGrow").OnServerEvent:Connect(onGrow)
	Net.event("PlotBar").OnServerEvent:Connect(onBar)
	Net.event("Travel").OnServerEvent:Connect(onTravel)
	PlayerData.onSave(function(player, profile)
		local site = siteOf[player]
		if site and site.profile == profile then
			write(site)
		end
	end)
	PlayerData.Loaded:Connect(open)
	Players.PlayerRemoving:Connect(close)
end

function Sandbox.start()
	if not Config.SANDBOX_ENABLED then
		return
	end
	for _, player in Players:GetPlayers() do
		local profile = PlayerData.get(player)
		if profile then
			open(player, profile)
		end
	end
	while true do
		task.wait(2)
		shipsHome()
	end
end

return Sandbox
