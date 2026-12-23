--!strict
-- The Hammer page's chooser for a slot's material, after the picker
-- reference, with no title: a search box and a close button along the top;
-- your materials as cards on
-- the left (best for the slot first, each with its slab, how many are free
-- and its name in its rarity's colour), and on the right the one tapped:
-- its name and chance, its slab, what it gives in this slot, what it is
-- and Select. Select puts it in
-- the draft (the Hammer page's slots); on the draft's own part it reads
-- Remove and empties the slot.
--
-- Not a popup: while it is open it takes the Build sheet's place, on a
-- sheet of the same look and size, and the Build sheet hides; closing it
-- (the cross, or Select) brings the Build sheet back.
--
-- Built in its own pixels (POP: the size of the place it fills, so cards
-- and lettering keep their sizes), then moved to that place.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Shared
local Config = require(Shared.Config)
local Types = require(Shared.Types)
local Format = require(Shared.Logic.Format)
local Build = require(Shared.Logic.Build)
local Parts = require(Shared.Logic.Parts)

local Client = script.Parent.Parent
local UI = require(Client.UI)
local Forge = require(Client.Forge)
local Motion = require(Client.Motion)
local Kit = require(script.Parent.Kit)
local TexturePreload = require(Client.Controllers.TexturePreload)

type Profile = Types.Profile
type Slot = Types.Slot
type Picks = Build.Picks

local Picker = {}

local rect = Forge.rect
local CREAM, MUTED, GOLD = Kit.CREAM, Kit.MUTED, Kit.GOLD

-- the chooser in its own pixels (the Hammer page's sheet as it stands on
-- the stage, 1597 x 762)
local POP = rect(0, 0, 1597, 762)
local CARD = rect(0, 0, 165, 200)

local slot: Slot = "head"
local focused: string? = nil
local pool: { [string]: number } = {}
local draft: Picks = {}
local choose: (slot: Slot, key: string?) -> () = function(_: Slot, _: string?) end

local refs: { [string]: any } = {}
local grid: Kit.Grid
-- On a phone (Kit.COMPACT) the line under the name shows the rarity alone,
-- as the Materials page does, so it fits at the text floor.
local small = false
local root: Frame
local behind: GuiObject? = nil -- the sheet it stands in for while open

-- How many of `key` are free for this slot: what you have (the stash and
-- the hammer) less what the draft's other slots use.
local function free(key: string): number
	local n = pool[key] or 0
	for _, s in Parts.SLOTS do
		if s ~= slot and (draft :: any)[s] == key then
			n -= 1
		end
	end
	return n
end

local function focus(key: string)
	if focused ~= key then
		focused = key
		-- its paint starts in before it can be picked
		TexturePreload.want({ key })
		Picker.show()
	end
end

---------------------------------------------------------------------------
-- Cards
---------------------------------------------------------------------------
local function makeCard(scroll: ScrollingFrame, index: number): Kit.Card
	local holder = UI.new("Frame", {
		Name = `Card{index}`,
		BackgroundTransparency = 1,
		Visible = false,
		ZIndex = 2,
		Parent = scroll,
	}) :: Frame
	local body, rim = Kit.raise(holder, 20, Kit.BUILD)
	local halo = Forge.halo(body, Kit.SELECT_GLOW, 6, 0.6, 20)
	halo.Visible = false
	local slab = Kit.box(body, CARD, 14, 18, 151, 98, { Name = "Slab", ZIndex = 3 })
	local count = Kit.word(body, CARD, 96, 6, 158, 30, {
		Name = "Count",
		Text = "",
		TextColor3 = GOLD,
		TextXAlignment = Enum.TextXAlignment.Right,
		ZIndex = 4,
	}, 1.5)
	local name = Kit.word(body, CARD, 8, 100, 157, 160, {
		Name = "Name",
		Text = "",
		TextWrapped = true,
		TextXAlignment = Enum.TextXAlignment.Center,
		ZIndex = 4,
	}, 1.6)
	Forge.textCap(name, 26)
	local stat = Kit.word(body, CARD, 8, 164, 157, 190, {
		Name = "Stat",
		Text = "",
		TextColor3 = MUTED,
		TextXAlignment = Enum.TextXAlignment.Center,
		FontFace = Forge.Fonts.softHeavy,
		ZIndex = 4,
	}, 1.2)
	local card: Kit.Card
	local hit = Kit.hit(body, function()
		local key = card.index and grid.keys[card.index]
		if key then
			focus(key)
		end
	end)
	-- the card lifts under the mouse, its cube grows a little and turns once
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
		halo = halo,
		slab = slab,
		count = count,
		name = name,
		stat = stat,
	}
	return card
end

local function fillCard(card: Kit.Card, key: string)
	Kit.slab(card.slab, key, 1.7, true)
	local spare = free(key)
	card.count.Text = `×{Format.number(math.max(0, spare))}`
	card.name.Text = Parts.name(key)
	card.name.TextColor3 = Kit.rarityText(key)
	local _, statName, value = Kit.stat(key, slot)
	card.stat.Text = `{statName} {value}`
	local picked = key == focused
	local rim = card.rim :: UIStroke
	local gradient = rim:FindFirstChildOfClass("UIGradient")
	if gradient then
		gradient.Enabled = not picked
	end
	rim.Color = if picked then Kit.SELECT else Color3.new(1, 1, 1)
	rim.Transparency = if picked then 0 else 0.86
	Forge.restroke(rim, if picked then 3 else 1)
	card.halo.Visible = picked
	-- none free: shown, but faded
	card.body.BackgroundTransparency = if spare > 0 or (draft :: any)[slot] == key
		then 0.22
		else 0.64
end

---------------------------------------------------------------------------
-- Building
---------------------------------------------------------------------------
function Picker.build(
	parent: Frame,
	onChoose: (slot: Slot, key: string?) -> (),
	place: Forge.Rect,
	sheetBehind: GuiObject
)
	choose = onChoose
	behind = sheetBehind
	root = UI.new("Frame", {
		Name = "Picker",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Visible = false,
		ZIndex = 50,
		Parent = parent,
	}) :: Frame
	-- open as the page opens, its sheet's blocks deal in with the page's
	Motion.group(root)

	local sheet = Kit.sheet(root, POP)
	sheet.ZIndex = 2
	local search = Kit.box(sheet, POP, 984, 45, 1470, 105, {
		Name = "Search",
		BackgroundColor3 = Color3.fromHex("#2B1714"),
		BackgroundTransparency = 0.16,
		ZIndex = 4,
	})
	Forge.corner(search, 24)
	Kit.icon("search", search, rect(0, 0, 486, 60), 20, 13, 54, 47, Kit.PEACH)
	refs.query = UI.new("TextBox", {
		Position = UDim2.fromScale(0.15, 0.18),
		Size = UDim2.fromScale(0.81, 0.64),
		Text = "",
		PlaceholderText = "Search parts",
		TextScaled = true,
		FontFace = Forge.Fonts.soft,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextColor3 = CREAM,
		PlaceholderColor3 = MUTED,
		ClearTextOnFocus = false,
		BackgroundTransparency = 1,
		ZIndex = 5,
		Parent = search,
	})
	-- a tap anywhere on the box (a finger's height at least) starts typing
	-- (request: "Fix all 3", the second being things too small to tap)
	Forge.reach(refs.query, function()
		refs.query:CaptureFocus()
	end)
	refs.query:GetPropertyChangedSignal("Text"):Connect(function()
		if root.Visible then
			grid.scroll.CanvasPosition = Vector2.zero
			Picker.show()
		end
	end)
	-- close: a small dark square with a cross
	local closeRect = rect(1501, 45, 1561, 105)
	local close = Forge.pill(
		Forge.box(POP, closeRect.x0, closeRect.y0, closeRect.x1, closeRect.y1, {
			Name = "Close",
			Text = "",
			ZIndex = 3,
			Parent = sheet,
		}),
		"chip",
		function()
			Picker.close()
		end,
		16
	)
	Kit.icon("close", close, closeRect, 1513, 57, 1549, 93)
	-- a finger-sized place to tap round it on a phone
	Forge.reach(close, function()
		Picker.close()
	end)

	grid = Kit.grid(sheet, POP, rect(26, 140, 1094, 728), {
		columns = 6,
		cardW = 165,
		cardH = 200,
		gapX = 14,
		gapY = 14,
		top = 6,
		make = makeCard,
		fill = fillCard,
	})
	refs.empty = Kit.word(sheet, POP, 80, 404, 1040, 464, {
		Name = "Empty",
		Text = "Finish a nail at the bench to collect a material.",
		TextColor3 = MUTED,
		TextWrapped = true,
		TextXAlignment = Enum.TextXAlignment.Center,
		Visible = false,
		ZIndex = 4,
	}, 0)
	Forge.textSize(refs.empty, 30)

	-- the tapped material, standing on the scene beside the grid (no box)
	local sideRect = rect(1112, 140, 1564, 728)
	local side = Kit.box(sheet, POP, sideRect.x0, sideRect.y0, sideRect.x1, sideRect.y1, {
		Name = "Side",
		ZIndex = 2,
	})
	refs.side = side
	refs.name = Kit.word(side, sideRect, 1130, 158, 1546, 208, {
		Name = "Name",
		Text = "",
		TextXAlignment = Enum.TextXAlignment.Center,
		ZIndex = 4,
	}, 2)
	refs.rarity = Kit.word(side, sideRect, 1130, 212, 1546, 244, {
		Name = "Rarity",
		Text = "",
		TextXAlignment = Enum.TextXAlignment.Center,
		ZIndex = 4,
	}, 1.6)
	refs.glow = Kit.glow(side, sideRect, rect(1218, 236, 1458, 476), CREAM, 0.3, 2)
	refs.slab = Kit.box(side, sideRect, 1160, 262, 1516, 450, { Name = "Slab", ZIndex = 3 })
	local statRect = rect(1136, 466, 1540, 524)
	local _, stat = Kit.raised(side, sideRect, statRect, 18, "Stat", Kit.BUILD)
	refs.statIcon = Kit.icon("hammer", stat, statRect, 1154, 476, 1192, 514)
	refs.statName = Kit.word(stat, statRect, 1206, 478, 1360, 512, { Text = "", ZIndex = 4 }, 1.8)
	refs.statValue = Kit.word(stat, statRect, 1350, 477, 1522, 513, {
		Text = "",
		TextColor3 = GOLD,
		TextXAlignment = Enum.TextXAlignment.Right,
		ZIndex = 4,
	}, 1.8)
	-- under the stat (no description between them any more)
	refs.compare = Kit.word(side, sideRect, 1124, 641, 1558, 685, {
		TextXAlignment = Enum.TextXAlignment.Center,
		TextColor3 = Kit.PEACH,
		ZIndex = 4,
	}, 0)
	local selectAt = rect(1176, 560, 1500, 616)
	refs.select, refs.selectIcon, refs.setSelect = Kit.pill(
		side,
		sideRect,
		selectAt,
		"Select",
		"yolk",
		function()
			local key = focused
			if not key then
				return
			end
			if (draft :: any)[slot] == key then
				choose(slot, nil)
			elseif free(key) > 0 then
				choose(slot, key)
			else
				return
			end
			Picker.close()
		end,
		24
	)
	Kit.moveTo(sheet, place)
	Kit.whenCompact(side, function(now)
		small = now
		if root and root.Visible then
			Picker.show()
		end
	end)
end

---------------------------------------------------------------------------
-- Showing
---------------------------------------------------------------------------
-- Redraws the chooser for the slot it is open on.
function Picker.show()
	local keys = Parts.sorted(pool, slot)
	local query = string.lower(string.match(refs.query.Text, "^%s*(.-)%s*$") or "")
	if query ~= "" then
		local matches = {}
		for _, key in keys do
			if string.find(string.lower(Parts.name(key)), query, 1, true) then
				table.insert(matches, key)
			end
		end
		keys = matches
	end
	refs.empty.Text = if query ~= ""
		then "No matching parts"
		else "Finish a nail to collect your first material."
	grid.keys = keys
	refs.empty.Visible = #keys == 0
	if not (focused and table.find(keys, focused)) then
		focused = keys[1]
	end
	Kit.layout(grid)

	local key = focused
	refs.side.Visible = key ~= nil
	if not key then
		return
	end
	local tone = Kit.rarityText(key)
	refs.name.Text = Parts.name(key)
	refs.name.TextColor3 = Kit.rarityText(key)
	refs.rarity.Text = if small
		then Kit.rarity(key)
		else `{Kit.rarity(key)} · {Format.chance(Parts.chance(key), Parts.decades(key))}`
	refs.rarity.TextColor3 = tone
	refs.glow.BackgroundColor3 = tone
	Kit.slab(refs.slab, key, 1.8, true)
	local iconName, statName, _, value = Kit.stat(key, slot)
	Forge.setIcon(refs.statIcon, iconName)
	refs.statName.Text = statName
	refs.statValue.Text = value
	local inDraft = (draft :: any)[slot] == key
	local can = inDraft or free(key) > 0
	local current = (draft :: any)[slot] or (Config.STARTER_BUILD :: any)[slot]
	local _, _, _, currentValue = Kit.stat(current, slot)
	refs.compare.Text = if inDraft
		then "In this slot"
		elseif not can then "Used in another slot"
		else `Current {statName}   {currentValue}`
	refs.select.Text = if inDraft then "Remove" elseif can then "Select" else "None Left"
	refs.setSelect(can)
	Kit.restyle(
		refs.select,
		refs.selectIcon,
		if inDraft then "chip" elseif can then "yolk" else "beige"
	)
end

-- Opens the chooser on `which` slot, for a profile and the page's draft,
-- in the Build sheet's place.
function Picker.open(which: Slot, profile: Profile, picks: Picks, preview: string?)
	refs.query.Text = ""
	slot = which
	draft = picks
	pool = Build.pool(profile)
	focused = preview or (draft :: any)[slot]
	grid.scroll.CanvasPosition = Vector2.zero
	if behind then
		Motion.unhover(behind)
		behind.Visible = false
	end
	root.Visible = true
	Picker.show()
	local index = if focused then table.find(grid.keys, focused) else nil
	if index then
		-- (the width gives the scale: a tall screen lengthens the grid)
		local factor = grid.scroll.AbsoluteSize.X / (grid.rect.x1 - grid.rect.x0)
		local columns, _, cardH, _, gapY = Kit.cells(grid.spec, factor)
		local row = (index - 1) // columns
		local last = math.max(0, grid.scroll.CanvasSize.Y.Offset - grid.scroll.AbsoluteSize.Y)
		grid.scroll.CanvasPosition =
			Vector2.new(0, math.clamp(row * (cardH + gapY) * factor, 0, last))
	end
	Motion.cascade(root)
end

-- The profile changed while it is open: what you have may have too.
function Picker.update(profile: Profile, picks: Picks)
	if root.Visible then
		draft = picks
		pool = Build.pool(profile)
		Picker.show()
	end
end

-- Closes it and brings the Build sheet back, dealt in again unless
-- `quiet` (the page is opening, and deals in all of it).
function Picker.close(quiet: boolean?)
	local was = root.Visible
	Motion.unhover(root)
	root.Visible = false
	if behind then
		behind.Visible = true
		if was and not quiet then
			Motion.cascade(behind)
		end
	end
end

function Picker.isOpen(): boolean
	return root ~= nil and root.Visible
end

return Picker
