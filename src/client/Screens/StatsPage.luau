--!strict
-- The Stats page (request: "Make a new tab, stats, with a subtab for
-- leaderboard for Slabs Broken, Best Material, Best Hammer"), standing
-- straight on the blurred, darkened scene like the other pages, with no
-- title. Two views, by the pills along the top (the Market's way):
--   Stats: three cards side by side: the slabs you have broken (and how
--   many of the catalogue's materials among them), the rarest material
--   you have broken (its cube, its name in its rarity's colour, its 1 in
--   X) and the rarest hammer you have built (the same, with the hammer);
--   under each, your place on its board.
--   Leaderboard: a pill for each board, then its rows, best first: the
--   place, the player, and the score (slabs; or the material or hammer
--   with its picture, name and 1 in X). Your own row is gold. Under the
--   list, your place on it.
-- The boards come from the server (Systems/Leaderboards: every server's
-- best, a minute or two old, with this server's players as they are now);
-- your own score is put in as it is now (Logic/Leaderboard.merge), so the
-- page never shows you behind yourself.
--
-- Built in the reference's own pixels (1672 x 941), like the other pages.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Shared
local Config = require(Shared.Config)
local Types = require(Shared.Types)
local Format = require(Shared.Logic.Format)
local Materials = require(Shared.Logic.Materials)
local Parts = require(Shared.Logic.Parts)
local Build = require(Shared.Logic.Build)
local Leaderboard = require(Shared.Logic.Leaderboard)

local Client = script.Parent.Parent
local State = require(Client.State)
local UI = require(Client.UI)
local Forge = require(Client.Forge)
local Motion = require(Client.Motion)
local Kit = require(script.Parent.Kit)

type Profile = Types.Profile
type BuildParts = Types.BuildParts
type HammerData = Types.HammerData
type Rect = Forge.Rect
type BoardId = Leaderboard.BoardId
type Row = Leaderboard.Row

local StatsPage = {}

local rect = Forge.rect
local CREAM, PEACH, MUTED, GOLD = Kit.CREAM, Kit.PEACH, Kit.MUTED, Kit.GOLD

-- the sheet and where it stands on the stage, as the Market's
local SHEET = rect(38, 30, 1635, 898)
local PLACE = rect(38, -55, 1635, 813)

local function onScreen(x0: number, y0: number, x1: number, y1: number): Rect
	return Kit.fromScreen(PLACE, SHEET, x0, y0, x1, y1)
end

-- the middle of the stage, right of the sidebar
local MIDDLE = (Forge.SIDEBAR_WIDTH + Kit.SCREEN.x1) / 2

export type View = "stats" | "board"
local view: View = "stats"
local board: BoardId = "slabs"

local profileNow: Profile? = nil
local refs: { [string]: any } = {}
local rowsNow: { Row } = {}
local list: Kit.Grid

-- the top three places' colours (gold, silver, bronze); the rest cream
local PLACES = {
	Color3.fromHex("#FFCF45"),
	Color3.fromHex("#D9E2EA"),
	Color3.fromHex("#E39A5C"),
}

local function me(): Player
	return Players.LocalPlayer
end

-- A build as a hammer the previews can draw.
local function hammerOf(parts: BuildParts): HammerData
	return { id = "board", head = parts.head, handle = parts.handle, socket = parts.socket }
end

-- A board's rows with your own score as it is now put in.
local function rowsOf(id: BoardId): { Row }
	local stored = State.boards[id] or {}
	local profile = profileNow
	if not profile then
		return Leaderboard.merge(stored, {})
	end
	local player = me()
	return Leaderboard.merge(stored, {
		{ userId = player.UserId, name = player.Name, value = Leaderboard.score(profile, id) },
	})
end

local function placeText(rows: { Row }): string
	local place = Leaderboard.rank(rows, me().UserId)
	if place then
		return `Rank <font color="{Kit.hex(GOLD)}">#{place}</font>`
	end
	return `<font color="{Kit.hex(MUTED)}">Not on the board yet</font>`
end

---------------------------------------------------------------------------
-- The view pills
---------------------------------------------------------------------------
local VIEW_PILLS = {
	{
		id = "stats" :: View,
		text = "Stats",
		icon = "nail",
		at = { 317, 104, 527, 166 },
		iconAt = { 340, 115, 380, 155 },
		textAt = { 390, 117, 515, 153 },
	},
	{
		id = "board" :: View,
		text = "Leaderboard",
		icon = "podium",
		at = { 542, 104, 832, 166 },
		iconAt = { 565, 115, 605, 155 },
		textAt = { 615, 117, 820, 153 },
	},
}

local function styleViews()
	for id, pill in refs.views do
		if id ~= view then
			Kit.restyle(pill.button, pill.glyph, "chip")
		end
	end
	local open = refs.views[view]
	refs.viewSlider.select(open.button, false, function()
		Kit.restyle(open.button, open.glyph, "yolk")
	end)
end

-- a view switched to deals in a little quicker than a page opening
local SWITCH: Motion.ShowOptions = { maxDelay = 0.26, duration = 0.34 }

local function setView(id: View)
	if view == id then
		return
	end
	view = id
	styleViews()
	Motion.unhover(if id == "stats" then refs.boardView else refs.statsView)
	refs.statsView.Visible = id == "stats"
	refs.boardView.Visible = id == "board"
	if profileNow then
		StatsPage.refresh(profileNow)
	end
	Motion.cascade(if id == "stats" then refs.statsView else refs.boardView, SWITCH)
end

local function buildHeader(sheet: Frame)
	refs.views = {}
	local buttons = {}
	for _, spec in VIEW_PILLS do
		local function box(b: { number }): Rect
			return onScreen(b[1], b[2], b[3], b[4])
		end
		local button, glyph = Kit.pill(sheet, SHEET, box(spec.at), spec.text, "chip", function()
			setView(spec.id)
		end, 40, spec.icon, box(spec.iconAt), box(spec.textAt))
		refs.views[spec.id] = { button = button, glyph = glyph }
		table.insert(buttons, button)
	end
	refs.viewSlider = Forge.slider(buttons, "chip", "yolk", 40)
	styleViews()
end

---------------------------------------------------------------------------
-- Stats: the three cards
---------------------------------------------------------------------------
local CARD_HALF, CARD_GAP = 190, 420
local CARD_Y0, CARD_Y1 = 200, 650
-- the picture box in a card (screen px about the card's middle)
local PIC_HALF, PIC_Y0, PIC_Y1 = 125, 270, 470

type StatCard = {
	pic: Frame,
	big: TextLabel?,
	name: TextLabel,
	line: TextLabel,
	place: TextLabel,
	shown: any?,
}
local cards: { [string]: StatCard } = {}

local function buildCard(parent: Frame, id: BoardId, label: string, i: number)
	local cx = MIDDLE + (i - 2) * CARD_GAP
	local C = onScreen(cx - CARD_HALF, CARD_Y0, cx + CARD_HALF, CARD_Y1)
	local holder, body = Kit.raised(parent, SHEET, C, 18, `Card{label}`)
	local function at(x0: number, y0: number, x1: number, y1: number): Rect
		return onScreen(cx + x0, y0, cx + x1, y1)
	end
	local caption = at(-170, 218, 170, 254)
	Kit.word(body, C, caption.x0, caption.y0, caption.x1, caption.y1, {
		Name = "Caption",
		Text = label,
		TextColor3 = CREAM,
		TextXAlignment = Enum.TextXAlignment.Center,
		ZIndex = 4,
	}, 1.6)
	local rule = at(-150, 262, 150, 262)
	Kit.rule(body, C, rule.x0, rule.x1, rule.y0, 4)
	local p = at(-PIC_HALF, PIC_Y0, PIC_HALF, PIC_Y1)
	local pic = Kit.box(body, C, p.x0, p.y0, p.x1, p.y1, { Name = "Picture", ZIndex = 3 })
	local n = at(-180, 482, 180, 518)
	local card: StatCard = {
		pic = pic,
		name = Kit.word(body, C, n.x0, n.y0, n.x1, n.y1, {
			Name = "Name",
			Text = "",
			TextXAlignment = Enum.TextXAlignment.Center,
			ZIndex = 4,
		}, 1.6),
		line = Kit.soft(body, C, at(-180, 522, 180, 556), 24, {
			Name = "Line",
			Text = "",
			RichText = true,
			TextWrapped = false,
			TextXAlignment = Enum.TextXAlignment.Center,
		}),
		place = Kit.soft(body, C, at(-180, 588, 180, 626), 26, {
			Name = "Place",
			Text = "",
			RichText = true,
			TextWrapped = false,
			TextXAlignment = Enum.TextXAlignment.Center,
		}),
	}
	if id == "slabs" then
		-- the count, big and gold, where the others have their picture
		card.big = Kit.word(pic, p, p.x0 - 40, p.y0 + 50, p.x1 + 40, p.y1 - 50, {
			Name = "Count",
			Text = "0",
			TextColor3 = GOLD,
			TextXAlignment = Enum.TextXAlignment.Center,
			FontFace = Forge.Fonts.softHeavy,
			ZIndex = 4,
		}, 2.4)
	end
	-- the card lifts under the mouse, its picture grows
	Motion.card(holder, nil, { icon = pic })
	cards[id] = card
end

local function buildStats(parent: Frame)
	for i, def in Leaderboard.BOARDS do
		buildCard(parent, def.id, def.label, i)
	end
end

-- Shows the rarest material: its cube, name and 1 in X; nothing yet when none.
local function fillMaterial(card: StatCard, id: string?)
	local material = Parts.parse(id)
	Kit.slab(card.pic, if material then material.id else nil, 250 / 200, true)
	if material then
		card.name.Text = material.name
		card.name.TextColor3 = Forge.rarityText(Materials.rarity(material).id)
		card.line.Text = `<font color="{Kit.hex(GOLD)}">{Format.chance(
			material.chance,
			material.decades
		)}</font>`
	else
		card.name.Text = "None yet"
		card.name.TextColor3 = MUTED
		card.line.Text = ""
	end
end

local function fillHammer(card: StatCard, parts: BuildParts)
	card.shown = Forge.reshow(card.shown, hammerOf(parts), 250 / 200, {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(1, 1),
		ZIndex = 3,
		Parent = card.pic,
	})
	local chance, decades = Build.chance(parts), Build.decades(parts)
	card.name.Text = Build.name(parts)
	card.name.TextColor3 = Forge.rarityText(Materials.rarityOf(chance, decades).id)
	card.line.Text = `<font color="{Kit.hex(GOLD)}">{Format.chance(chance, decades)}</font>`
end

local function fillStats(profile: Profile)
	local slabs = cards.slabs
	-- kinds of the base track's broken, and kinds of the loops' (Config.LOOP_*)
	local kinds, looped = 0, 0
	for id, n in profile.broken or {} do
		local material = Parts.parse(id)
		if type(n) == "number" and n > 0 and material then
			if material.loop then
				looped += 1
			else
				kinds += 1
			end
		end
	end
	if slabs.big then
		slabs.big.Text = Format.grouped(Leaderboard.slabs(profile))
	end
	slabs.name.Text = "Slabs"
	slabs.name.TextColor3 = PEACH
	slabs.line.Text = `<font color="{Kit.hex(GOLD)}">{Format.grouped(kinds)}</font> of {Format.grouped(
		#Config.MATERIALS
	)} materials` .. (if looped > 0
		then ` · <font color="{Kit.hex(GOLD)}">{Format.grouped(looped)}</font> in loops`
		else "")
	fillMaterial(cards.material, Leaderboard.bestMaterial(profile))
	fillHammer(cards.hammer, Leaderboard.bestHammer(profile))
	for _, def in Leaderboard.BOARDS do
		cards[def.id].place.Text = placeText(rowsOf(def.id))
	end
end

---------------------------------------------------------------------------
-- Leaderboard: the board pills and the rows
---------------------------------------------------------------------------
local PILL_W, PILL_GAP = 250, 16
local PILL_Y0, PILL_Y1 = 190, 244
local LIST_HALF = 640
local LIST_Y0, LIST_Y1 = 262, 880
local ROW = rect(0, 0, 2 * LIST_HALF, 72)
-- the dark band behind the list: its colour and how see-through
local BAND = { color = Color3.fromHex("#1A1D28"), see = 0.38 }

local function styleBoards()
	for id, button in refs.boards do
		if id ~= board then
			Kit.restyle(button, nil, "chip")
		end
	end
	local open = refs.boards[board]
	refs.boardSlider.select(open, false, function()
		Kit.restyle(open, nil, "yolk")
	end)
end

local function fillList()
	rowsNow = rowsOf(board)
	local keys: { string } = {}
	for i in rowsNow do
		keys[i] = tostring(i)
	end
	list.keys = keys
	Kit.layout(list)
	refs.empty.Visible = #rowsNow == 0
	local place = Leaderboard.rank(rowsNow, me().UserId)
	refs.mine.Text = if place
		then `Your rank: <font color="{Kit.hex(GOLD)}">#{place}</font>`
		else `<font color="{Kit.hex(MUTED)}">You are not on this board yet</font>`
end

local function setBoard(id: BoardId)
	if board == id then
		return
	end
	board = id
	styleBoards()
	list.scroll.CanvasPosition = Vector2.zero
	fillList()
end

local function makeRow(scroll: ScrollingFrame, index: number): Kit.Card
	local holder = UI.new("Frame", {
		Name = `Row{index}`,
		BackgroundTransparency = 1,
		Visible = false,
		ZIndex = 2,
		Parent = scroll,
	}) :: Frame
	local place = Kit.word(holder, ROW, 16, 14, 120, 58, {
		Name = "Place",
		Text = "",
		TextXAlignment = Enum.TextXAlignment.Center,
		ZIndex = 4,
	}, 1.6)
	local name = Kit.word(holder, ROW, 140, 14, 540, 58, {
		Name = "Player",
		Text = "",
		TextXAlignment = Enum.TextXAlignment.Left,
		TextTruncate = Enum.TextTruncate.AtEnd,
		ZIndex = 4,
	}, 1.6)
	-- the picture: a material's cube or a hammer, each in its own box (a
	-- cube's box is cleared whenever its cube changes)
	local pic = Kit.box(holder, ROW, 556, 2, 624, 70, { Name = "Picture", ZIndex = 3 })
	local cube = Kit.box(pic, rect(0, 0, 1, 1), 0, 0, 1, 1, { Name = "Cube", ZIndex = 3 })
	local hammer = Kit.box(pic, rect(0, 0, 1, 1), 0, 0, 1, 1, { Name = "Hammer", ZIndex = 3 })
	local thing = Kit.word(holder, ROW, 640, 14, 946, 58, {
		Name = "Thing",
		Text = "",
		TextXAlignment = Enum.TextXAlignment.Left,
		TextTruncate = Enum.TextTruncate.AtEnd,
		ZIndex = 4,
	}, 1.6)
	local value = Kit.word(holder, ROW, 962, 14, 1256, 58, {
		Name = "Value",
		Text = "",
		TextColor3 = GOLD,
		TextXAlignment = Enum.TextXAlignment.Right,
		ZIndex = 4,
	}, 1.6)
	Kit.fade(holder, ROW, 10, ROW.x1 - 10, 71, 2)
	-- a soft band under the mouse
	Motion.row(holder, nil, { icon = pic })
	return {
		holder = holder,
		place = place,
		name = name,
		pic = pic,
		cube = cube,
		hammer = hammer,
		thing = thing,
		value = value,
		shown = nil,
	}
end

local function fillRow(card: Kit.Card, key: string)
	local row = rowsNow[tonumber(key) or 0]
	if not row then
		return
	end
	local index = tonumber(key) or 0
	card.place.Text = `#{index}`
	card.place.TextColor3 = PLACES[index] or CREAM
	local mine = row.userId == me().UserId
	card.name.Text = if row.name ~= "" then row.name else "Player"
	card.name.TextColor3 = if mine then GOLD else CREAM
	local shown = Leaderboard.shown(board, row.value)
	local cube, hammer = card.cube :: Frame, card.hammer :: Frame
	cube.Visible = board == "material"
	hammer.Visible = board == "hammer" and shown.parts ~= nil
	if board == "slabs" then
		card.thing.Text = ""
		card.value.Text = Format.grouped(shown.value)
		return
	end
	local chance = shown.chance or 1
	local rarity = Materials.rarityOf(chance, shown.decades)
	card.value.Text = Format.chance(chance, shown.decades)
	card.thing.TextColor3 = Forge.rarityText(rarity.id)
	-- a score that no longer names its material or hammer (the catalogue
	-- changed) shows its rarity alone
	card.thing.Text = rarity.id
	if board == "material" then
		Kit.slab(cube, shown.material, 1)
		if shown.material then
			card.thing.Text = Parts.name(shown.material)
		end
	else
		local parts = shown.parts
		if parts then
			card.shown = Forge.reshow(card.shown, hammerOf(parts), 1, {
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = UDim2.fromScale(0.5, 0.5),
				Size = UDim2.fromScale(1, 1),
				ZIndex = 3,
				Parent = hammer,
			})
			card.thing.Text = Build.name(parts)
		end
	end
end

local function buildBoard(parent: Frame)
	refs.boards = {}
	local buttons = {}
	local total = #Leaderboard.BOARDS * PILL_W + (#Leaderboard.BOARDS - 1) * PILL_GAP
	local pillsEnd = MIDDLE - LIST_HALF + total
	for i, def in Leaderboard.BOARDS do
		-- flush with the list's left edge; your rank sits at its right end
		local x0 = MIDDLE - LIST_HALF + (i - 1) * (PILL_W + PILL_GAP)
		local button = Kit.pill(
			parent,
			SHEET,
			onScreen(x0, PILL_Y0, x0 + PILL_W, PILL_Y1),
			def.label,
			"chip",
			function()
				setBoard(def.id)
			end,
			24
		)
		refs.boards[def.id] = button
		table.insert(buttons, button)
	end
	refs.boardSlider = Forge.slider(buttons, "chip", "yolk", 24)
	styleBoards()
	-- the dark band the list stands on, fading out at its ends
	local band =
		onScreen(MIDDLE - LIST_HALF - 60, LIST_Y0 - 6, MIDDLE + LIST_HALF + 60, LIST_Y1 + 6)
	local bandFrame = Kit.box(parent, SHEET, band.x0, band.y0, band.x1, band.y1, {
		Name = "Band",
		BackgroundColor3 = BAND.color,
		BackgroundTransparency = 0,
		ZIndex = 1,
	})
	UI.new("UIGradient", {
		Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 1),
			NumberSequenceKeypoint.new(0.05, BAND.see),
			NumberSequenceKeypoint.new(0.95, BAND.see),
			NumberSequenceKeypoint.new(1, 1),
		}),
		Parent = bandFrame,
	})
	local at = onScreen(MIDDLE - LIST_HALF, LIST_Y0, MIDDLE + LIST_HALF, LIST_Y1)
	list = Kit.grid(parent, SHEET, at, {
		columns = 1,
		cardW = ROW.x1,
		cardH = ROW.y1,
		gapX = 0,
		gapY = 0,
		top = 0,
		make = makeRow,
		fill = fillRow,
	})
	refs.empty = Kit.soft(parent, SHEET, onScreen(MIDDLE - 500, 500, MIDDLE + 500, 556), 28, {
		Name = "Empty",
		Text = "No scores yet",
		TextColor3 = MUTED,
		TextXAlignment = Enum.TextXAlignment.Center,
		Visible = false,
	})
	refs.mine = Kit.soft(
		parent,
		SHEET,
		onScreen(pillsEnd + 20, PILL_Y0 + 6, MIDDLE + LIST_HALF, PILL_Y1 - 6),
		26,
		{
			Name = "Mine",
			Text = "",
			RichText = true,
			TextWrapped = false,
			TextXAlignment = Enum.TextXAlignment.Right,
		}
	)
	-- the band runs down as far as the list does on a tall screen
	local bandSpan = (band.y1 - band.y0) - (at.y1 - at.y0)
	local function follow()
		bandFrame.Size = UDim2.fromScale(
			bandFrame.Size.X.Scale,
			list.scroll.Size.Y.Scale + bandSpan / (SHEET.y1 - SHEET.y0)
		)
	end
	list.scroll:GetPropertyChangedSignal("Size"):Connect(follow)
	follow()
end

---------------------------------------------------------------------------
-- Building and refreshing
---------------------------------------------------------------------------
function StatsPage.build(root: Frame)
	local sheet = Kit.sheet(root, SHEET)
	buildHeader(sheet)
	refs.statsView = UI.new("Frame", {
		Name = "StatsView",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		ZIndex = 2,
		Parent = sheet,
	})
	refs.boardView = UI.new("Frame", {
		Name = "BoardView",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Visible = false,
		ZIndex = 2,
		Parent = sheet,
	})
	-- each view is a group: its blocks deal in one by one
	Motion.group(refs.statsView)
	Motion.group(refs.boardView)
	buildStats(refs.statsView)
	buildBoard(refs.boardView)
	Kit.moveTo(sheet, PLACE)
end

function StatsPage.refresh(profile: Profile)
	profileNow = profile
	if view == "stats" then
		fillStats(profile)
	else
		fillList()
	end
end

-- The page opens: the list from the top.
function StatsPage.opened()
	list.scroll.CanvasPosition = Vector2.zero
end

-- New boards from the server: shown at once if the page is open.
function StatsPage.boardsChanged(root: Frame)
	if root.Visible and profileNow then
		StatsPage.refresh(profileNow)
	end
end

return StatsPage
