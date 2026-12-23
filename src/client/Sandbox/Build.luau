--!strict
-- Building on your plot: what you hold (the hotbar), what you point at,
-- and what a press does there.
--
-- A tap or click with the hammer breaks a block; with a block or an item
-- it puts one down against the face you point at; on something that does
-- something (a door, a lever, a bench) it uses it instead, and holding
-- breaks it. On a touch screen holding breaks with anything in hand. Each
-- change is shown at once and sent; the server's answer puts right what it
-- didn't allow (Client.Sandbox.World).
--
-- Keys: 1-9 the hotbar, R turns what you hold, E uses, B the backpack, V
-- the wand on or off, middle click picks up the block pointed at. Gamepad:
-- R2 acts, L1 and R1 the hotbar, X turns, Y the backpack.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage.Shared
local Config = require(Shared.Config)
local Net = require(Shared.Net)
local Rules = require(Shared.SandboxRules)
local Items = require(Shared.SandboxItems)
local Models = require(Shared.SandboxModels)
local Skin = require(Shared.SandboxSkin)
local Signal = require(Shared.Signal)
local Plot = require(Shared.Logic.Plot)
local Aim = require(Shared.Logic.Aim)
local Client = script.Parent.Parent
local State = require(Client.State)
local Sounds = require(Client.Sounds)
local World = require(script.Parent.World)

local CELL = Rules.CELL
local HOLD = 0.32 -- seconds a press lasts before it is a hold
local REPEAT = 0.17 -- between two blocks while held
local TAP_MOVE = 14 -- pixels a finger may slide and still be tapping
-- Requests a second, and saved up: a little under what the server lets
-- through (Systems/Sandbox), so nothing shown here is turned down for speed.
local RATE = 11
local SAVED = 18
local RAY = 400
local OK_COLOR = Color3.fromHex("#FFF3DC")
local NO_COLOR = Color3.fromHex("#E8584A")

export type Aimed = {
	site: World.Site,
	cell: number, -- the cell pointed at (of the thing, or over the ground)
	home: number?, -- the thing there
	next: number?, -- the empty cell against its face
	nx: number,
	ny: number,
	nz: number,
	near: boolean,
}

local Build = {
	place = 0, -- of the hotbar: 0 the hammer, then 1 to Rules.BAR
	extra = 0, -- quarter turns added with R
	wide = false, -- the wand is on
	look = "#red", -- what the painter paints; "" takes paint off
	Changed = Signal.new() :: Signal.Signal<>,
	-- something was used here: (site, its cell). Works and the controller
	-- answer what the server doesn't
	Used = Signal.new() :: Signal.Signal<World.Site, number>,
}

local localPlayer = Players.LocalPlayer
local lastPad = false -- the last input came from a gamepad

---------------------------------------------------------------------------
-- What you have and hold
---------------------------------------------------------------------------
function Build.count(id: string): number
	local profile = State.profile
	if not profile then
		return 0
	end
	local from = if Items.isItem(id) then profile.sandbox.items else profile.materials
	return from[id] or 0
end

function Build.bar(place: number): string
	local profile = State.profile
	return if profile then profile.sandbox.bar[place] or "" else ""
end

-- What is in hand: "" for the hammer or an empty place.
function Build.held(): string
	return if Build.place == 0 then "" else Build.bar(Build.place)
end

function Build.nameOf(id: string): string
	local item = Items.get(id)
	local material = if item then nil else Config.MATERIAL_BY_ID[id]
	return if item then item.name elseif material then material.name else ""
end

local function addStock(id: string, count: number)
	local profile = State.profile
	if profile then
		local into = if Items.isItem(id) then profile.sandbox.items else profile.materials
		local n = (into[id] or 0) + count
		into[id] = if n > 0 then n else nil :: any
	end
end

function Build.select(place: number)
	place = math.clamp(place, 0, Rules.BAR)
	if Build.place ~= place then
		Build.place = place
		Build.extra = 0
		Build.Changed:Fire()
	end
end

function Build.assign(place: number, id: string)
	local profile = State.profile
	if not profile or place < 1 or place > Rules.BAR then
		return
	end
	-- one place each: it leaves the place it was in
	for i = 1, Rules.BAR do
		if i ~= place and id ~= "" and profile.sandbox.bar[i] == id then
			profile.sandbox.bar[i] = ""
			Net.event("PlotBar"):FireServer(i, "")
		end
	end
	profile.sandbox.bar[place] = id
	Net.event("PlotBar"):FireServer(place, id)
	Build.Changed:Fire()
end

-- Whether something can go in the hotbar.
function Build.holdable(id: string): boolean
	return id == "@painter" or Plot.placeable(id)
end

-- Puts something in your hand: where it already is in the hotbar, else an
-- empty place, else the place you hold.
function Build.give(id: string)
	if not Build.holdable(id) then
		return
	end
	local empty: number? = nil
	for i = 1, Rules.BAR do
		local there = Build.bar(i)
		if there == id then
			Build.select(i)
			Build.Changed:Fire()
			return
		elseif there == "" then
			empty = empty or i
		end
	end
	local place = if Build.place > 0 and Build.bar(Build.place) == ""
		then Build.place
		else empty or math.max(Build.place, 1)
	Build.assign(place, id)
	Build.select(place)
end

-- A first visit: the hotbar holds the materials you have most of.
function Build.fill()
	local profile = State.profile
	if not profile then
		return
	end
	for i = 1, Rules.BAR do
		if Build.bar(i) ~= "" then
			return
		end
	end
	local ids: { string } = {}
	for id in profile.materials do
		if Plot.placeable(id) then
			table.insert(ids, id)
		end
	end
	table.sort(ids, function(a, b)
		local x, y = profile.materials[a], profile.materials[b]
		return if x ~= y then x > y else a < b
	end)
	for i = 1, math.min(#ids, Rules.BAR) do
		Build.assign(i, ids[i])
	end
end

-- The wand's reach while it is on.
function Build.reach(): number
	local profile = State.profile
	return if Build.wide and profile then Aim.reach(profile.sandbox.items) else 1
end

function Build.hasWand(): boolean
	local profile = State.profile
	return profile ~= nil and Aim.reach(profile.sandbox.items) > 1
end

function Build.setWide(on: boolean)
	Build.wide = on and Build.hasWand()
	Build.Changed:Fire()
end

function Build.setLook(look: string)
	Build.look = look
	Build.Changed:Fire()
end

function Build.turn()
	Build.extra = (Build.extra + 1) % 4
	Build.Changed:Fire()
end

---------------------------------------------------------------------------
-- Pointing
---------------------------------------------------------------------------
local function root(): BasePart?
	local character = localPlayer.Character
	local part = character and character:FindFirstChild("HumanoidRootPart")
	return if part and part:IsA("BasePart") then part else nil
end

-- Pointing from the middle of the screen: first person, shift lock or a
-- gamepad.
function Build.centred(): boolean
	return lastPad or UserInputService.MouseBehavior == Enum.MouseBehavior.LockCenter
end

-- What the ray through a point on the screen meets. `at`: a finger's, in
-- the coordinates input comes in; nil for the mouse.
function Build.aim(at: Vector2?): Aimed?
	local camera = Workspace.CurrentCamera
	local body = root()
	if not camera or not body then
		return nil
	end
	local ray: Ray
	if at then
		ray = camera:ScreenPointToRay(at.X, at.Y)
	elseif Build.centred() then
		local size = camera.ViewportSize
		ray = camera:ViewportPointToRay(size.X / 2, size.Y / 2)
	else
		local mouse = UserInputService:GetMouseLocation()
		ray = camera:ViewportPointToRay(mouse.X, mouse.Y)
	end
	local hit = World.raycast(ray.Origin, ray.Direction * RAY)
	if not hit then
		return nil
	end
	local site, home = World.thing(hit.Instance)
	local cell: number? = nil
	if site and home then
		local thing = site.plot.cells[home]
		if not thing then
			return nil
		end
		-- the cell of the thing the point is in; pieces that stick out past
		-- it count as its own cell
		cell = Plot.at(hit.Position - hit.Normal * 0.1 - site.centre)
		if not cell or site.plot.filled[cell] ~= home then
			cell = home
		end
	else
		-- the ground: the cell standing on it
		site, cell = World.at(hit.Position + Vector3.new(0, 0.5, 0))
		if site and cell then
			home = site.plot.filled[cell]
		end
	end
	if not site or not cell then
		return nil
	end
	local middle = site.centre + Plot.offset(cell)
	local nx, ny, nz = 0, 1, 0
	local next: number? = cell
	if home then
		local half = Vector3.one * (CELL / 2)
		nx, ny, nz = Aim.face(ray.Origin, ray.Direction, middle - half, middle + half)
		-- out through the rest of a big thing
		next = Plot.step(cell, nx, ny, nz)
		while next and site.plot.filled[next] == home do
			next = Plot.step(next, nx, ny, nz)
		end
	end
	return {
		site = site,
		cell = cell,
		home = home,
		next = next,
		nx = nx,
		ny = ny,
		nz = nz,
		near = (body.Position - middle).Magnitude <= Rules.REACH,
	}
end

-- Whether a wand's row runs along x for the way you look.
local function acrossX(): boolean
	local camera = Workspace.CurrentCamera
	local look = if camera then camera.CFrame.LookVector else -Vector3.zAxis
	return math.abs(look.Z) >= math.abs(look.X)
end

local function brush(aimed: Aimed, cell: number): { number }
	return Plot.brush(cell, Build.reach(), aimed.nx, aimed.ny, aimed.nz, acrossX())
end

-- Whether your own body is in a cell (a block there would shut you in).
local function standingIn(site: World.Site, cell: number): boolean
	local body = root()
	if not body then
		return false
	end
	local middle = site.centre + Plot.offset(cell)
	local from = body.Position - middle
	return math.abs(from.X) < CELL / 2 + 0.7
		and math.abs(from.Z) < CELL / 2 + 0.7
		and from.Y < CELL / 2 + 2.4
		and from.Y > -CELL / 2 - 1
end

-- Where what you hold would go: its cells in the order they go down, its
-- turn, and why not if it can't.
local function plan(aimed: Aimed, id: string): ({ number }, number, number?, string?)
	local camera = Workspace.CurrentCamera
	local look = if camera then camera.CFrame.LookVector else -Vector3.zAxis
	local rot = Aim.facing(id, look.X, look.Z, aimed.nx, aimed.nz, Build.extra)
	if not aimed.next then
		return {}, rot, nil, "Outside your plot"
	end
	local home = Aim.home(id, aimed.next, rot, aimed.nx, aimed.ny, aimed.nz)
	if not home then
		return {}, rot, nil, "Outside your plot"
	end
	if aimed.site ~= World.own() then
		return {}, rot, home, "This isn't your plot"
	elseif not aimed.near then
		return {}, rot, home, "Too far away"
	elseif Build.count(id) < 1 then
		return {}, rot, home, "You're out of those"
	end
	local cells = if Plot.sizeOf(id) == Vector3.one then brush(aimed, home) else { home }
	local cap = Rules.size(aimed.site.level).blocks
	local fits, why = Aim.fits(aimed.site.plot, id, cells, rot, cap, Build.count(id))
	if Skin.shape(id) then
		for i = #fits, 1, -1 do
			if standingIn(aimed.site, fits[i]) then
				table.remove(fits, i)
				why = why or "You're standing there"
			end
		end
	end
	return fits, rot, home, why
end

---------------------------------------------------------------------------
-- Doing
---------------------------------------------------------------------------
local debrisFolder: Folder? = nil

-- A few bits of a block flying off as it breaks.
local function burst(site: World.Site, cell: number, thing: Plot.Cell, bits: number)
	local into = debrisFolder
	if not into then
		local made = Instance.new("Folder")
		made.Name = "SandboxBits"
		made.Parent = Workspace
		debrisFolder = made
		into = made
	end
	local middle = site.centre + Plot.offset(cell)
	local color = Skin.color(Skin.look(thing.id, thing.paint))
	for _ = 1, bits do
		local bit = Instance.new("Part")
		bit.Size = Vector3.one * (0.35 + math.random() * 0.35)
		bit.Color = color:Lerp(Color3.new(0, 0, 0), math.random() * 0.25)
		bit.CanCollide = false
		bit.CanQuery = false
		bit.CanTouch = false
		bit.CastShadow = false
		bit.CFrame = CFrame.new(
			middle + Vector3.new(math.random() - 0.5, math.random() - 0.5, math.random() - 0.5) * 3
		)
		bit.AssemblyLinearVelocity = Vector3.new(
			(math.random() - 0.5) * 22,
			10 + math.random() * 14,
			(math.random() - 0.5) * 22
		)
		bit.Parent = into
		task.delay(0.55 + math.random() * 0.2, bit.Destroy, bit)
	end
end

local function soundOf(id: string, down: boolean)
	local material = if Items.isItem(id) then nil else Config.MATERIAL_BY_ID[id]
	if material then
		Sounds.hit(material, if down then 1.15 else 0.95, if down then 0.35 else 0.5)
	else
		Sounds.play("thump", if down then 1.5 else 1.2, 0.35)
	end
end

local function say(why: string?)
	if why then
		State.Notice:Fire(why)
	end
end

local allowance = SAVED
local allowedAt = 0
-- Whether we may build again yet; `spend` once it is sent.
local function rested(): boolean
	local now = os.clock()
	allowance = math.min(SAVED, allowance + (now - allowedAt) * RATE)
	allowedAt = now
	return allowance >= 1
end
local function spend()
	allowance -= 1
end

local function doBreak(aimed: Aimed)
	local site = aimed.site
	if not aimed.home or not rested() then
		return
	elseif site ~= World.own() then
		say("This isn't your plot")
		return
	elseif not aimed.near then
		say("Too far away")
		return
	end
	local sent: { number } = {}
	for _, cell in brush(aimed, aimed.cell) do
		local thing = World.take(site, cell)
		if thing then
			table.insert(sent, cell)
			addStock(thing.id, 1)
			if #sent <= 3 then
				burst(site, cell, thing, 5)
			end
			if #sent == 1 then
				soundOf(thing.id, false)
			end
		end
	end
	if #sent > 0 then
		spend()
		Net.event("PlotBreak"):FireServer(sent)
		State.StockChanged:Fire()
	end
end

local function doPlace(aimed: Aimed, id: string, first: boolean)
	if not rested() then
		return
	end
	local cells, rot, _, why = plan(aimed, id)
	if #cells == 0 then
		if first then
			say(why)
		end
		return
	end
	local sent: { number } = {}
	for _, cell in cells do
		if World.put(aimed.site, cell, Plot.fresh(id, rot)) then
			table.insert(sent, cell)
			addStock(id, -1)
		end
	end
	if #sent > 0 then
		soundOf(id, true)
		spend()
		Net.event("PlotPlace"):FireServer(id, rot, sent)
		State.StockChanged:Fire()
	end
end

local function doPaint(aimed: Aimed, first: boolean)
	local site = aimed.site
	if site ~= World.own() then
		say(if first then "This isn't your plot" else nil)
		return
	elseif not rested() then
		return
	end
	local look: string? = if Build.look == "" then nil else Build.look
	local sent: { number } = {}
	local tried = false
	for _, at in brush(aimed, aimed.cell) do
		local cell, home = Plot.get(site.plot, at)
		if cell and home then
			tried = true
			if Plot.paintable(cell.id) and cell.paint ~= look and aimed.near then
				World.paint(site, home, look)
				table.insert(sent, home)
			end
		end
	end
	if #sent > 0 then
		Sounds.play("tick", 0.8, 0.5)
		spend()
		Net.event("PlotPaint"):FireServer(Build.look, sent)
	elseif first and tried then
		local cell = Plot.get(site.plot, aimed.cell)
		if cell and not Plot.paintable(cell.id) then
			say("That can't be painted")
		end
	end
end

-- What a tap on the thing pointed at would do, if anything.
local function usable(aimed: Aimed?): boolean
	local cell = if aimed and aimed.home then aimed.site.plot.cells[aimed.home] else nil
	local item = if cell then Items.get(cell.id) else nil
	return item ~= nil and item.use ~= nil
end

function Build.use(aimed: Aimed?)
	local home = if aimed then aimed.home else nil
	if not aimed or not home or not usable(aimed) then
		return
	elseif not aimed.near then
		say("Too far away")
		return
	end
	local cell = aimed.site.plot.cells[home]
	local item = Items.get(cell.id)
	if item and item.use == "cycle" and not item.wired and aimed.site ~= World.own() then
		say("Only its owner can change that")
		return
	end
	if item and item.use ~= "bench" and item.use ~= "way" then
		Net.event("PlotUse"):FireServer(aimed.site.slot, home)
	end
	Build.Used:Fire(aimed.site, home)
end

-- What a press does with what is in hand.
local function act(aimed: Aimed, first: boolean)
	local held = Build.held()
	if Build.place == 0 then
		doBreak(aimed)
	elseif held == "@painter" then
		doPaint(aimed, first)
	elseif held ~= "" then
		doPlace(aimed, held, first)
	elseif first then
		Build.use(aimed)
	end
end

-- Puts the block pointed at in your hand.
local function pickUp(aimed: Aimed?)
	local cell = if aimed and aimed.home then aimed.site.plot.cells[aimed.home] else nil
	if cell then
		Build.give(cell.id)
	end
end

---------------------------------------------------------------------------
-- Pressing
---------------------------------------------------------------------------
-- A press under way: where (a finger; nil for the mouse), since when, and
-- what it became.
type Press = {
	touch: InputObject?,
	from: Vector2,
	began: number,
	mode: "wait" | "act" | "break" | "off",
	next: number,
	walking: boolean, -- a finger where the thumbstick is
}
local press: Press? = nil

local function shift(): boolean
	return UserInputService:IsKeyDown(Enum.KeyCode.LeftShift)
end

local function begin()
	local aimed = Build.aim()
	local now = os.clock()
	local mode: "wait" | "act" = "act"
	if usable(aimed) and not shift() and Build.held() ~= "@painter" then
		mode = "wait" -- let go soon: use it; hold with the hammer: break it
	elseif aimed then
		act(aimed, true)
	end
	press = {
		touch = nil,
		from = Vector2.zero,
		began = now,
		mode = mode,
		next = now + HOLD,
		walking = false,
	}
end

local function finish(used: boolean)
	local was = press
	press = nil
	if was and was.mode == "wait" and used and State.building() then
		local aimed = Build.aim(if was.touch then was.from else nil)
		if usable(aimed) and Build.held() ~= "@painter" then
			Build.use(aimed)
		elseif was.touch and aimed then
			act(aimed, true)
		end
	end
end

-- Whether a finger came down on a button (the thumbstick's own area
-- doesn't count, so a tap there still builds).
local function onButton(at: Vector2): boolean
	local gui = localPlayer:FindFirstChildOfClass("PlayerGui")
	if gui then
		for _, object in gui:GetGuiObjectsAtPosition(at.X, at.Y) do
			if object:IsA("GuiButton") and object.Visible then
				return true
			end
		end
	end
	return false
end

-- Whether a finger is where Roblox's thumbstick listens (the left two
-- fifths of the lower two thirds): a thumb resting there is about to walk,
-- so only a quick tap builds, and holding doesn't break.
local function onStick(at: Vector2): boolean
	local camera = Workspace.CurrentCamera
	local size = if camera then camera.ViewportSize else Vector2.zero
	return at.X < size.X * 0.4 and at.Y > size.Y / 3
end

local function step()
	local now = press
	if not now then
		return
	elseif not State.building() then
		press = nil
		return
	end
	local clock = os.clock()
	if clock < now.next or now.mode == "off" then
		return
	end
	if now.mode == "wait" then
		-- held on
		now.mode = if now.walking
			then "off"
			elseif now.touch or Build.place == 0 then "break"
			else "off"
	end
	now.next = clock + REPEAT
	local aimed = Build.aim(if now.touch then now.from else nil)
	if aimed then
		if now.mode == "break" then
			doBreak(aimed)
		elseif now.mode == "act" then
			act(aimed, false)
		end
	end
end

---------------------------------------------------------------------------
-- The ghost: where what you hold would go
---------------------------------------------------------------------------
local box: SelectionBox
local boxPart: Part
local ghost: Model? = nil
local ghostId = ""

local function clearGhost()
	if ghost then
		ghost:Destroy()
		ghost = nil
	end
	ghostId = ""
end

-- Draws the outline round `cells` (first and last corners).
local function outline(site: World.Site, cells: { number }, color: Color3)
	local low, high = Vector3.one * math.huge, Vector3.one * -math.huge
	for _, cell in cells do
		local at = Plot.offset(cell)
		low, high = low:Min(at), high:Max(at)
	end
	boxPart.Size = high - low + Vector3.one * (CELL + 0.06)
	boxPart.Position = site.centre + (low + high) / 2
	box.Color3 = color
	box.Visible = true
end

local function showGhost(site: World.Site, id: string, home: number, rot: number, fine: boolean)
	if ghostId ~= id then
		clearGhost()
		ghostId = id
		local model = Models.build(id, Plot.fresh(id, 0))
		for _, part in model:GetDescendants() do
			if part:IsA("BasePart") then
				part.Transparency = math.max(part.Transparency, 0.55)
				part.CanCollide = false
				part.CanQuery = false
				part.CanTouch = false
				part.CastShadow = false
				part.Anchored = true
			elseif part:IsA("Light") then
				part:Destroy()
			end
		end
		model.WorldPivot = CFrame.identity
		model.Parent = Workspace
		ghost = model
	end
	local model = ghost
	if model then
		model:PivotTo(World.foot(site, home, rot))
		for _, part in model:GetDescendants() do
			if part:IsA("BasePart") then
				part.LocalTransparencyModifier = if fine then 0 else 0.5
			end
		end
	end
end

-- What is pointed at now, for the hotbar's hint (nil on touch screens).
Build.aimed = nil :: Aimed?

local function preview()
	local touch = UserInputService.TouchEnabled
		and not UserInputService.MouseEnabled
		and not lastPad
	local aimed = if State.building() and not touch then Build.aim() else nil
	Build.aimed = aimed
	if not aimed then
		box.Visible = false
		clearGhost()
		return
	end
	local held = Build.held()
	local own = aimed.site == World.own()
	local home = aimed.home
	if (usable(aimed) and not shift()) or Build.place == 0 or held == "@painter" or held == "" then
		clearGhost()
		local cell = if home then aimed.site.plot.cells[home] else nil
		if not cell or not home or not aimed.near then
			box.Visible = false
			return
		end
		local wide = own and Build.reach() > 1 and (Build.place == 0 or held == "@painter")
		if usable(aimed) or not wide then
			outline(aimed.site, Plot.covers(cell.id, home, cell.rot) or { home }, OK_COLOR)
		else
			outline(aimed.site, brush(aimed, aimed.cell), OK_COLOR)
		end
		return
	end
	if not own then
		box.Visible = false
		clearGhost()
		return
	end
	local cells, rot, at = plan(aimed, held)
	if not at then
		box.Visible = false
		clearGhost()
		return
	end
	local fine = #cells > 0
	outline(
		aimed.site,
		if #cells > 1 then cells else Plot.covers(held, at, rot) or { at },
		if fine then OK_COLOR else NO_COLOR
	)
	local item = Items.get(held)
	if item and item.kind ~= "block" then
		showGhost(aimed.site, held, at, rot, fine)
	else
		clearGhost()
	end
end

---------------------------------------------------------------------------
-- Lifecycle
---------------------------------------------------------------------------
-- Opens the backpack (set by Controllers.Sandbox).
Build.openBag = nil :: (() -> ())?

local NUMBERS: { [Enum.KeyCode]: number } = {}
for i, name in { "One", "Two", "Three", "Four", "Five", "Six", "Seven", "Eight", "Nine" } do
	NUMBERS[(Enum.KeyCode :: any)[name]] = i - 1
end

local function onKey(key: Enum.KeyCode)
	local place = NUMBERS[key]
	if place then
		Build.select(place)
	elseif key == Enum.KeyCode.R or key == Enum.KeyCode.ButtonX then
		Build.turn()
	elseif key == Enum.KeyCode.E then
		Build.use(Build.aim())
	elseif key == Enum.KeyCode.V then
		Build.setWide(not Build.wide)
	elseif key == Enum.KeyCode.B or key == Enum.KeyCode.ButtonY then
		if Build.openBag then
			Build.openBag()
		end
	elseif key == Enum.KeyCode.ButtonR1 then
		Build.select((Build.place + 1) % (Rules.BAR + 1))
	elseif key == Enum.KeyCode.ButtonL1 then
		Build.select((Build.place - 1) % (Rules.BAR + 1))
	elseif key == Enum.KeyCode.ButtonR2 then
		begin()
	end
end

function Build.init()
	boxPart = Instance.new("Part")
	boxPart.Name = "SandboxAim"
	boxPart.Anchored = true
	boxPart.CanCollide = false
	boxPart.CanQuery = false
	boxPart.CanTouch = false
	boxPart.Transparency = 1
	boxPart.Parent = Workspace
	box = Instance.new("SelectionBox")
	box.LineThickness = 0.05
	box.SurfaceTransparency = 1
	box.Adornee = boxPart
	box.Visible = false
	box.Parent = boxPart

	UserInputService.LastInputTypeChanged:Connect(function(kind: Enum.UserInputType)
		if kind == Enum.UserInputType.Gamepad1 then
			lastPad = true
		elseif
			kind == Enum.UserInputType.Keyboard
			or kind == Enum.UserInputType.MouseMovement
			or kind == Enum.UserInputType.MouseButton1
			or kind == Enum.UserInputType.Touch
		then
			lastPad = false
		end
	end)
	UserInputService.InputBegan:Connect(function(input: InputObject, processed: boolean)
		if not State.building() or UserInputService:GetFocusedTextBox() then
			return
		end
		local kind = input.UserInputType
		if kind == Enum.UserInputType.Touch then
			local at = Vector2.new(input.Position.X, input.Position.Y)
			if not press and not onButton(at) then
				local now = os.clock()
				press = {
					touch = input,
					from = at,
					began = now,
					mode = "wait",
					next = now + HOLD,
					walking = onStick(at),
				}
			end
		elseif processed then
			return
		elseif kind == Enum.UserInputType.MouseButton1 then
			begin()
		elseif kind == Enum.UserInputType.MouseButton3 then
			pickUp(Build.aim())
		else
			onKey(input.KeyCode)
		end
	end)
	UserInputService.InputChanged:Connect(function(input: InputObject)
		local now = press
		if now and now.touch == input then
			local at = Vector2.new(input.Position.X, input.Position.Y)
			if (at - now.from).Magnitude > TAP_MOVE then
				press = nil -- looking round, not tapping
			end
		end
	end)
	UserInputService.InputEnded:Connect(function(input: InputObject)
		local now = press
		if not now then
			return
		end
		if now.touch then
			if now.touch == input then
				finish(true)
			end
		elseif
			input.UserInputType == Enum.UserInputType.MouseButton1
			or input.KeyCode == Enum.KeyCode.ButtonR2
		then
			finish(true)
		end
	end)
end

-- Every frame while out on the field.
function Build.frame()
	step()
	preview()
end

function Build.stop()
	press = nil
	Build.aimed = nil
	box.Visible = false
	clearGhost()
end

return Build
