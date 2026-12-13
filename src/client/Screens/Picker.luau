--!strict
-- The Hammer page's popup for choosing a slot's material, after its
-- reference: the slot's icon, "Select Head Material" and what the slot
-- decides, a close button; your materials as cards on the left (best for
-- the slot first, each with its slab, how many are free and its name in
-- its rarity's colour), and on the right the one tapped: its name and
-- chance, its slab, what it gives in this slot, what it is (or, for a
-- socket, what its ability does) and Select. Select puts it in the draft
-- (the Hammer page's slots); on the draft's own part it reads Remove and
-- empties the slot. The screen behind dims; tapping it closes the popup.
--
-- Built in its own pixels (POP), placed in the middle of the stage.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Shared
local Types = require(Shared.Types)
local Format = require(Shared.Logic.Format)
local Build = require(Shared.Logic.Build)
local Parts = require(Shared.Logic.Parts)

local Client = script.Parent.Parent
local UI = require(Client.UI)
local Forge = require(Client.Forge)
local Sounds = require(Client.Sounds)
local Kit = require(script.Parent.Kit)

type Profile = Types.Profile
type Slot = Types.Slot
type Picks = Build.Picks

local Picker = {}

local rect = Forge.rect
local CREAM, PEACH, MUTED, GOLD = Kit.CREAM, Kit.PEACH, Kit.MUTED, Kit.GOLD

-- the popup in its own pixels, and where it stands on the stage
local POP = rect(0, 0, 1140, 626)
local PLACE = rect(266, 104, 1406, 730)
local CARD = rect(0, 0, 165, 200)

local SUBTITLES: { [Slot]: string } = {
	head = "Determines Power (depth per hit).",
	handle = "Determines Control (timing window size).",
	socket = "Determines Luck and the hammer's ability.",
}

local slot: Slot = "head"
local focused: string? = nil
local pool: { [string]: number } = {}
local draft: Picks = {}
local choose: (slot: Slot, key: string?) -> () = function(_: Slot, _: string?) end

local refs: { [string]: any } = {}
local grid: Kit.Grid
local root: Frame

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
		Sounds.play("click", 1.5)
		focused = key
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
	local body, rim = Kit.raise(holder, 20)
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
	Kit.hit(body, function()
		local key = card.index and grid.keys[card.index]
		if key then
			focus(key)
		end
	end)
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
	Kit.slab(card.slab, key, 1.7)
	local spare = free(key)
	card.count.Text = `×{Format.number(math.max(0, spare))}`
	card.name.Text = Parts.name(key)
	card.name.TextColor3 = Kit.titleColor(key)
	local _, statName, value = Kit.stat(key, slot)
	card.stat.Text = `{statName} {value}`
	local picked = key == focused
	local rim = card.rim :: UIStroke
	local gradient = rim:FindFirstChildOfClass("UIGradient")
	if gradient then
		gradient.Enabled = not picked
	end
	rim.Color = if picked then Kit.SELECT else Color3.new(1, 1, 1)
	Forge.restroke(rim, if picked then 3.5 else 2)
	card.halo.Visible = picked
	-- none free: shown, but faded
	card.body.BackgroundTransparency = if spare > 0 or (draft :: any)[slot] == key then 0 else 0.5
end

---------------------------------------------------------------------------
-- Building
---------------------------------------------------------------------------
function Picker.build(parent: Frame, onChoose: (slot: Slot, key: string?) -> ())
	choose = onChoose
	root = UI.new("Frame", {
		Name = "Picker",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Visible = false,
		ZIndex = 50,
		Parent = parent,
	}) :: Frame
	-- the dim over the whole screen; tapping it closes the popup
	local dim = UI.new("TextButton", {
		Name = "Dim",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(4, 4),
		AutoButtonColor = false,
		BackgroundColor3 = Color3.fromHex("#0C0504"),
		BackgroundTransparency = 0.4,
		BorderSizePixel = 0,
		Text = "",
		ZIndex = 1,
		Parent = root,
	}) :: TextButton
	dim.Activated:Connect(function()
		Picker.close()
	end)

	local sheet = Kit.sheet(root, POP, "materials", 40)
	sheet.ZIndex = 2
	refs.icon = Kit.icon("hammer", sheet, POP, 34, 26, 96, 88)
	refs.title = Forge.display(
		Forge.box(POP, 112, 22, 900, 74, {
			Name = "Title",
			Text = "",
			TextColor3 = CREAM,
			ZIndex = 3,
			Parent = sheet,
		}),
		{ outline = 0, shadow = 3, shadowTransparency = 0.45 }
	)
	refs.subtitle = Kit.word(sheet, POP, 113, 76, 900, 105, {
		Name = "Subtitle",
		Text = "",
		TextColor3 = PEACH,
		ZIndex = 3,
	}, 0)
	-- close: a small dark square with a cross
	local closeRect = rect(1066, 26, 1114, 74)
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
		14
	)
	Kit.icon("close", close, closeRect, 1076, 36, 1104, 64)

	grid = Kit.grid(sheet, POP, rect(22, 118, 746, 604), {
		columns = 4,
		cardW = 165,
		cardH = 200,
		gapX = 14,
		gapY = 14,
		top = 6,
		make = makeCard,
		fill = fillCard,
	})
	refs.empty = Kit.word(sheet, POP, 60, 320, 708, 380, {
		Name = "Empty",
		Text = "No materials yet: break some at the bench.",
		TextColor3 = MUTED,
		TextWrapped = true,
		TextXAlignment = Enum.TextXAlignment.Center,
		Visible = false,
		ZIndex = 4,
	}, 0)
	Forge.textSize(refs.empty, 28)

	-- the tapped material
	local sideRect = rect(764, 118, 1116, 604)
	local side = Kit.well(sheet, POP, sideRect, 26, "Side")
	refs.side = side
	refs.name = Kit.word(side, sideRect, 780, 132, 1100, 176, {
		Name = "Name",
		Text = "",
		TextXAlignment = Enum.TextXAlignment.Center,
		ZIndex = 4,
	}, 2)
	refs.rarity = Kit.word(side, sideRect, 780, 178, 1100, 206, {
		Name = "Rarity",
		Text = "",
		TextXAlignment = Enum.TextXAlignment.Center,
		ZIndex = 4,
	}, 1.6)
	refs.glow = Kit.glow(side, sideRect, rect(850, 206, 1030, 386), CREAM, 0.3, 2)
	refs.slab = Kit.box(side, sideRect, 794, 214, 1086, 376, { Name = "Slab", ZIndex = 3 })
	local statRect = rect(782, 384, 1098, 436)
	local _, stat = Kit.raised(side, sideRect, statRect, 16, "Stat")
	refs.statIcon = Kit.icon("hammer", stat, statRect, 798, 392, 834, 428)
	refs.statName = Kit.word(stat, statRect, 846, 394, 970, 426, { Text = "", ZIndex = 4 }, 1.8)
	refs.statValue = Kit.word(stat, statRect, 960, 393, 1084, 427, {
		Text = "",
		TextColor3 = GOLD,
		TextXAlignment = Enum.TextXAlignment.Right,
		ZIndex = 4,
	}, 1.8)
	refs.about = Kit.word(side, sideRect, 786, 446, 1094, 534, {
		Name = "About",
		Text = "",
		TextColor3 = PEACH,
		TextWrapped = true,
		TextXAlignment = Enum.TextXAlignment.Center,
		TextYAlignment = Enum.TextYAlignment.Top,
		FontFace = Forge.Fonts.soft,
		ZIndex = 4,
	}, 0)
	Forge.textSize(refs.about, 22)
	local selectAt = rect(796, 544, 1084, 594)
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
				Sounds.play("click", 1.1)
				choose(slot, nil)
			elseif free(key) > 0 then
				Sounds.play("click", 1.6)
				choose(slot, key)
			else
				Sounds.play("click", 0.8)
				return
			end
			Picker.close()
		end,
		22
	)
	Kit.moveTo(sheet, PLACE)
end

---------------------------------------------------------------------------
-- Showing
---------------------------------------------------------------------------
-- Redraws the popup for the slot it is open on.
function Picker.show()
	refs.title.Text = `Select {Parts.SLOT_NAMES[slot]} Material`
	refs.subtitle.Text = SUBTITLES[slot]
	Forge.setIcon(refs.icon, Kit.SLOT_ICON[slot])
	local keys = Parts.sorted(pool, slot)
	grid.keys = keys
	refs.empty.Visible = #keys == 0
	if not (focused and table.find(keys, focused)) then
		focused = (draft :: any)[slot] or keys[1]
	end
	Kit.layout(grid)

	local key = focused
	refs.side.Visible = key ~= nil
	if not key then
		return
	end
	local tone = Kit.rarityText(key)
	refs.name.Text = Parts.name(key)
	refs.name.TextColor3 = Kit.titleColor(key)
	refs.rarity.Text = `{Kit.rarity(key)} · {Format.chance(Parts.chance(key))}`
	refs.rarity.TextColor3 = tone
	refs.glow.BackgroundColor3 = tone
	Kit.slab(refs.slab, key, 1.8)
	local iconName, statName, _, value = Kit.stat(key, slot)
	Forge.setIcon(refs.statIcon, iconName)
	refs.statName.Text = statName
	refs.statValue.Text = value
	local material = Parts.parse(key)
	local ability = Kit.ability(key)
	refs.about.Text = if slot == "socket" and ability
		then `{ability}: {Kit.describe(Parts.effects(key))}`
		elseif material then material.description
		else ""
	local inDraft = (draft :: any)[slot] == key
	local can = inDraft or free(key) > 0
	refs.select.Text = if inDraft then "Remove" elseif can then "Select" else "None Left"
	refs.setSelect(can)
	Kit.restyle(
		refs.select,
		refs.selectIcon,
		if inDraft then "chip" elseif can then "yolk" else "beige"
	)
end

-- Opens the popup on `which` slot, for a profile and the page's draft.
function Picker.open(which: Slot, profile: Profile, picks: Picks)
	slot = which
	draft = picks
	pool = Build.pool(profile)
	focused = (draft :: any)[slot]
	grid.scroll.CanvasPosition = Vector2.zero
	root.Visible = true
	Picker.show()
end

-- The profile changed while it is open: what you have may have too.
function Picker.update(profile: Profile, picks: Picks)
	if root.Visible then
		draft = picks
		pool = Build.pool(profile)
		Picker.show()
	end
end

function Picker.close()
	root.Visible = false
end

function Picker.isOpen(): boolean
	return root ~= nil and root.Visible
end

return Picker
