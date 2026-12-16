--!strict
-- The Market page, after its reference: standing straight on the blurred,
-- darkened scene (no box round it), with no title (the sidebar's tab says
-- where you are). Two views, by the pills along the top:
--   Potions: the market's four offers in a row (Logic/Market: the same in
--   every server, new stock every Config.MARKET.rotation seconds, with a
--   clock to the next), each its bottle on top and under it its name in
--   its tier's colour, what it does, how many are left to you and its
--   price in coins. What you hold is on the Potions page
--   (Screens/PotionsPage).
--   Robux Shop, after its own reference: the two bundles (starter packs,
--   each bought once) side by side, the game passes in a row of columns,
--   and a bar with your retry credits and how a retry works. (Potion
--   packs are gone: request "Remove potion packs and the ability to buy
--   them".)
-- Your coins show at the top right (Controllers/Wallet). Every button only
-- asks (Actions); the server decides (Systems/Shop, Systems/Store).
--
-- Built in the reference's own pixels (1672 x 941), like the other pages.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage.Shared
local Config = require(Shared.Config)
local Types = require(Shared.Types)
local Format = require(Shared.Logic.Format)
local Market = require(Shared.Logic.Market)
local Potions = require(Shared.Logic.Potions)
local Float = require(Shared.Logic.Flourish)
local TextureIds = require(Shared.TextureIds)

local Client = script.Parent.Parent
local UI = require(Client.UI)
local Forge = require(Client.Forge)
local Sounds = require(Client.Sounds)
local Motion = require(Client.Motion)
local Actions = require(Client.Actions)
local ShopModels = require(Client.ShopModels)
local Flourish = require(Client.Flourish)
local Tooltip = require(Client.Tooltip)
local Kit = require(script.Parent.Kit)

type Profile = Types.Profile
type PotionDef = Types.PotionDef
type Rect = Forge.Rect

local MarketPage = {}

local rect = Forge.rect
local CREAM, PEACH, MUTED, GOLD = Kit.CREAM, Kit.PEACH, Kit.MUTED, Kit.GOLD

local SHEET = rect(38, 30, 1635, 898)
-- where it stands on the stage: with no title over it, lifted so the view
-- pills and offers sit in the middle of the screen
local PLACE = rect(38, -55, 1635, 813)

-- the offers in one row across the page (request: "Make a ui with 4
-- slots for the shop as well, with 4 potions in a row and
-- descriptions/buy below them"), each its bottle with its words under it
local ROW_X0, ROW_X1, OFFER_GAP = 58, 1610, 26
local OFFER_Y0, OFFER_H = 266, 536
local OFFER_W =
	math.min(372, (ROW_X1 - ROW_X0 - (Config.MARKET.slots - 1) * OFFER_GAP) / Config.MARKET.slots)
local OFFERS: { Rect } = {}
do
	local across = Config.MARKET.slots * OFFER_W + (Config.MARKET.slots - 1) * OFFER_GAP
	local left = ROW_X0 + (ROW_X1 - ROW_X0 - across) / 2
	for i = 1, Config.MARKET.slots do
		local x0 = left + (i - 1) * (OFFER_W + OFFER_GAP)
		OFFERS[i] = rect(x0, OFFER_Y0, x0 + OFFER_W, OFFER_Y0 + OFFER_H)
	end
end

export type View = "potions" | "robux"
local view: View = "potions"

local profileNow: Profile? = nil
local refs: { [string]: any } = {}
local offerCards: { { [string]: any } } = {}
local shownOffers: { [number]: string } = {} -- slot -> the potion its card shows
local starterCards: { [string]: { [string]: any } } = {}
local passRows: { [string]: { [string]: any } } = {}
local shownRotation = -1
local shownClock = ""

-- A box inside another, in the other's own pixels.
local function sub(r: Rect, x0: number, y0: number, x1: number, y1: number): Rect
	return rect(r.x0 + x0, r.y0 + y0, r.x0 + x1, r.y0 + y1)
end

local soft = Kit.soft

local function robux(n: number): string
	return `R$ {Format.grouped(n)}`
end

---------------------------------------------------------------------------
-- The header and the view pills
---------------------------------------------------------------------------
-- The yellow slides to the open view (easing in and out); its word goes
-- dark as it arrives, the other's cream at once.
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
	Sounds.play("click", 1.4)
	styleViews()
	Motion.unhover(if id == "potions" then refs.robuxView else refs.potionsView)
	refs.potionsView.Visible = id == "potions"
	refs.robuxView.Visible = id == "robux"
	refs.board.Visible = id == "potions"
	if profileNow then
		MarketPage.refresh(profileNow)
	end
	-- the view it switched to deals its blocks in
	Motion.cascade(if id == "potions" then refs.potionsView else refs.robuxView, SWITCH)
end

-- The time to new stock, chalked on a little slate in a wooden frame
-- (request: "Do 1-8", item 7): chalk-white words, the time in chalk
-- yellow, a stub of chalk on the frame's ledge. It rocks when new stock
-- comes in, as the bell rings.
local CHALK = Color3.fromHex("#F1EEE4")
local CHALK_GOLD = Color3.fromHex("#F6D98C")
local CHALK_FONT = Font.new("rbxasset://fonts/families/PatrickHand.json", Enum.FontWeight.Regular)
local BOARD = rect(552, 146, 902, 226)
local BOARD_TILT = -1.5

local function chalkboard(sheet: Frame): Frame
	local board = Kit.box(sheet, SHEET, BOARD.x0, BOARD.y0, BOARD.x1, BOARD.y1, {
		Name = "Chalkboard",
		BackgroundTransparency = 0,
		BackgroundColor3 = Color3.new(1, 1, 1),
		Rotation = BOARD_TILT,
		ZIndex = 3,
	})
	UI.new("UICorner", { CornerRadius = UDim.new(0.14, 0), Parent = board })
	UI.new("UIGradient", {
		Color = ColorSequence.new(Color3.fromHex("#8C5C34"), Color3.fromHex("#68411F")),
		Rotation = 70,
		Parent = board,
	})
	UI.new("UIStroke", {
		Color = Color3.fromHex("#3A2214"),
		Thickness = 2,
		Transparency = 0.25,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
		Parent = board,
	})
	-- the slate, the frame 7 px round it and 11 px under it (the ledge)
	local slate = Kit.box(board, BOARD, BOARD.x0 + 7, BOARD.y0 + 7, BOARD.x1 - 7, BOARD.y1 - 11, {
		Name = "Slate",
		BackgroundTransparency = 0,
		BackgroundColor3 = Color3.new(1, 1, 1),
		ZIndex = 4,
	})
	UI.new("UICorner", { CornerRadius = UDim.new(0.12, 0), Parent = slate })
	UI.new("UIGradient", {
		Color = ColorSequence.new(Color3.fromHex("#37473E"), Color3.fromHex("#27332D")),
		Rotation = 30,
		Parent = slate,
	})
	-- a stub of chalk lying at the right end of the ledge
	local stub = Kit.box(board, BOARD, BOARD.x1 - 48, BOARD.y1 - 10, BOARD.x1 - 22, BOARD.y1 - 4, {
		Name = "Chalk",
		BackgroundTransparency = 0,
		BackgroundColor3 = CHALK,
		ZIndex = 5,
	})
	UI.new("UICorner", { CornerRadius = UDim.new(0.5, 0), Parent = stub })
	refs.clock =
		Kit.word(board, BOARD, BOARD.x0 + 20, BOARD.y0 + 13, BOARD.x1 - 20, BOARD.y1 - 15, {
			Name = "Clock",
			Text = "",
			RichText = true,
			FontFace = CHALK_FONT,
			TextColor3 = CHALK,
			TextXAlignment = Enum.TextXAlignment.Center,
			ZIndex = 5,
		}, 0)
	return board
end

local function buildHeader(sheet: Frame)
	refs.views = {}
	for _, spec in
		{
			{ id = "potions" :: View, text = "Potions", icon = "potion", x0 = 67, x1 = 262 },
			{ id = "robux" :: View, text = "Robux Shop", icon = "star", x0 = 276, x1 = 520 },
		}
	do
		local at = rect(spec.x0, 158, spec.x1, 212)
		local button, glyph = Kit.pill(
			sheet,
			SHEET,
			at,
			spec.text,
			"chip",
			function()
				setView(spec.id)
			end,
			27,
			spec.icon,
			rect(spec.x0 + 22, 167, spec.x0 + 58, 203),
			rect(spec.x0 + 70, 170, spec.x1 - 14, 201)
		)
		refs.views[spec.id] = { button = button, glyph = glyph }
	end
	refs.viewSlider =
		Forge.slider({ refs.views.potions.button, refs.views.robux.button }, "chip", "yolk", 27)
	styleViews()
	refs.board = chalkboard(sheet)
end

---------------------------------------------------------------------------
-- Potions: the offers
---------------------------------------------------------------------------
-- The shelf a bottle stands on (request: "Add the shelves below them like
-- before", the Market mockup's): the UiShelf sprite (tools/ui_art/
-- shelfart.py), three cells of one wooden wall shelf in different grain,
-- 666 x 315 each, the top 190/222 of a cell's width, the bottle's foot
-- 59 px down a cell (the middle of the shelf's top), with its brackets and
-- its shadow on the wall under it.
local SHELF_CELL = Vector2.new(666, 315)
local SHELF_FOOT = 59 / 315
local SHELF_KINDS = 3
-- how far down its box a bottle's foot stands (Client.ShopModels frames
-- every bottle the same way)
local BOTTLE_FOOT = 0.944

local function shelf(body: Frame, R: Rect, slot: number, cx: number, foot: number, width: number)
	local height = width * SHELF_CELL.Y / SHELF_CELL.X
	local top = foot - height * SHELF_FOOT
	local props = Forge.box(R, cx - width / 2, top, cx + width / 2, top + height, {
		Name = "Shelf",
		BackgroundTransparency = 1,
		Image = TextureIds.UiShelf or "",
		ImageRectOffset = Vector2.new(0, ((slot - 1) % SHELF_KINDS) * SHELF_CELL.Y),
		ImageRectSize = SHELF_CELL,
		ZIndex = 3,
		Parent = body,
	})
	return UI.new("ImageLabel", props)
end

-- A bottle grows from its foot under the mouse (Motion's UIScale scales
-- about the anchor), so it stays standing on its shelf.
local function standOnFoot(icon: GuiObject)
	local p, s = icon.Position, icon.Size
	icon.AnchorPoint = Vector2.new(0.5, BOTTLE_FOOT)
	icon.Position = UDim2.new(
		p.X.Scale + s.X.Scale * 0.5,
		p.X.Offset + s.X.Offset * 0.5,
		p.Y.Scale + s.Y.Scale * BOTTLE_FOOT,
		p.Y.Offset + s.Y.Offset * BOTTLE_FOOT
	)
end

-- Sold out (request: "Do 1-8", the third): the bottle fades back and a
-- stamp lies across it, tilted, in rust red.
local STAMP = Color3.fromHex("#E0644A")
local STAMP_TILT = -11

-- Dims a bottle's 3D view (or brings it back), now and whenever the view
-- comes in later (the meshes load after the page is built).
local function dimBottle(icon: Frame, dim: boolean)
	icon:SetAttribute("Dimmed", dim)
	for _, child in icon:GetChildren() do
		if child:IsA("ViewportFrame") then
			child.ImageTransparency = if dim then 0.55 else 0
			child.ImageColor3 = if dim then Color3.fromHex("#B8AEA6") else Color3.new(1, 1, 1)
		end
	end
end

local function stamp(body: Frame, R: Rect, W: number): Frame
	local at = sub(R, W / 2 - 112, 78, W / 2 + 112, 144)
	local frame = Kit.box(body, R, at.x0, at.y0, at.x1, at.y1, {
		Name = "SoldOut",
		BackgroundColor3 = Color3.fromHex("#2A140E"),
		BackgroundTransparency = 0.35,
		Rotation = STAMP_TILT,
		Visible = false,
		ZIndex = 6,
	})
	UI.new("UICorner", { CornerRadius = UDim.new(0.16, 0), Parent = frame })
	UI.new("UIStroke", {
		Color = STAMP,
		Thickness = 3,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
		Parent = frame,
	})
	Kit.word(frame, at, at.x0 + 10, at.y0 + 8, at.x1 - 10, at.y1 - 8, {
		Text = "SOLD OUT",
		TextColor3 = STAMP,
		TextXAlignment = Enum.TextXAlignment.Center,
		ZIndex = 7,
	}, 0)
	return frame
end

-- Each offer stands on the scene as a column: the bottle big at the top on
-- its wooden shelf, in a soft glow of its colour on the wall; under it its
-- name (in its tier's colour), centred over a gold rule, and what it does;
-- at the bottom how many are left and its price, with how many coins
-- you're short just above.
local function buildOffers(parent: Frame)
	Kit.fade(parent, SHEET, 60, 1610, 234)
	local W = OFFER_W
	for slot, R in OFFERS do
		local body =
			Kit.box(parent, SHEET, R.x0, R.y0, R.x1, R.y1, { Name = `Offer{slot}`, ZIndex = 3 })
		local card: { [string]: any } = {}
		card.glow = Kit.glow(body, R, sub(R, W / 2 - 118, -4, W / 2 + 118, 226), CREAM, 0.45, 3)
		local box = sub(R, W / 2 - 104, 6, W / 2 + 104, 214)
		shelf(
			body,
			R,
			slot,
			R.x0 + W / 2,
			box.y0 + (box.y1 - box.y0) * BOTTLE_FOOT,
			math.min(W - 16, 310)
		)
		card.icon = Kit.potionIcon(body, R, box)
		standOnFoot(card.icon)
		card.home = card.icon.Position
		card.icon.ChildAdded:Connect(function()
			dimBottle(card.icon, card.icon:GetAttribute("Dimmed") == true)
		end)
		card.stamp = stamp(body, R, W)
		card.name = Kit.word(body, R, R.x0 + 8, R.y0 + 302, R.x1 - 8, R.y0 + 348, {
			Name = "Name",
			Text = "",
			TextXAlignment = Enum.TextXAlignment.Center,
			ZIndex = 4,
		}, 2)
		Kit.fade(body, R, R.x0 + 36, R.x1 - 36, R.y0 + 360)
		card.does = soft(body, R, sub(R, 14, 370, W - 14, 438), 26, {
			Name = "Does",
			Text = "",
			TextXAlignment = Enum.TextXAlignment.Center,
			TextYAlignment = Enum.TextYAlignment.Top,
		})
		card.short = Kit.word(body, R, R.x0 + 12, R.y0 + 442, R.x1 - 12, R.y0 + 470, {
			TextColor3 = Color3.fromHex("#FFBC9C"),
			TextXAlignment = Enum.TextXAlignment.Center,
			ZIndex = 4,
		}, 0)
		card.left = Kit.word(body, R, R.x0 + 18, R.y0 + 488, R.x0 + 144, R.y0 + 522, {
			Name = "Left",
			Text = "",
			TextColor3 = PEACH,
			ZIndex = 4,
		}, 1.2)
		local button, _, setEnabled = Kit.pill(
			body,
			R,
			sub(R, 152, 480, W - 18, 530),
			"0",
			"yolk",
			function()
				local shown = shownOffers[slot]
				if shown then
					Actions.buyPotion(slot, shown)
				end
			end,
			24
		)
		card.buy = button
		card.setBuy = setEnabled
		-- a soft band under the mouse; the bottle grows and turns once
		Motion.row(body, nil, {
			icon = card.icon,
			onEnter = function()
				ShopModels.twirl(card.icon)
			end,
		})
		button.Activated:Connect(function()
			if button.Active then
				Motion.bounce(card.icon, 1.14)
			end
		end)
		Forge.textIcon(
			button:FindFirstChild("Label") :: TextLabel,
			"coin",
			{ Color = Forge.ICON_GOLD }
		)
		offerCards[slot] = card
	end
end

-- Moments on the shelves (request: "Polish everything even further, with
-- more flavour to it"): a bought bottle rings and jumps; new stock drops
-- onto the shelves one bottle after another. No coins fly to it (request:
-- "No need for the coins going to the tab animation").
local seenLeft: { [number]: { rotation: number, left: number } } = {}
local drops: { [number]: { at: number, landed: boolean } } = {}
local DROP_GAP = 0.11 -- seconds between one bottle's drop and the next's

-- One of slot's bottles was bought: it jumps, sparks in its colour and its
-- count springs.
local function boughtOne(slot: number, color: Color3)
	local card = offerCards[slot]
	if not card then
		return
	end
	Sounds.play("jingle")
	Motion.bounce(card.icon, 1.16)
	Motion.bounce(card.left, 1.3)
	Flourish.burst(
		Flourish.point(card.icon, 0.5, 0.55),
		{ count = 14, scale = 0.55, color = color }
	)
end

-- New stock: each bottle drops onto its shelf in turn.
local function restock()
	local clock = Motion.clock()
	-- the shop bell rings and the chalkboard rocks
	Sounds.play("bell")
	Motion.wiggle(refs.board, 5)
	for slot in offerCards do
		drops[slot] = { at = clock + (slot - 1) * DROP_GAP, landed = false }
	end
end

-- The bottles dropping in, every frame until they settle.
local function dropBottles()
	local clock = Motion.clock()
	for slot, drop in drops do
		local card = offerCards[slot]
		local since = clock - drop.at
		if card then
			local up, _, done = Float.drop(math.max(since, 0))
			local height = card.icon.Size.Y
			card.icon.Position = card.home - UDim2.new(0, 0, height.Scale * up, height.Offset * up)
			if not drop.landed and since >= Float.DROP.time then
				drop.landed = true
				Sounds.play("clink", 0.95 + 0.06 * slot)
				local foot = Flourish.point(card.icon, 0.5, BOTTLE_FOOT)
				Flourish.dust(foot, card.icon.AbsoluteSize.X * 0.8)
			end
			if done then
				card.icon.Position = card.home
				drops[slot] = nil
			end
		else
			drops[slot] = nil
		end
	end
end

local function fillOffers(profile: Profile, now: number)
	local rotation = Market.rotation(now)
	for slot, offer in Market.offers(rotation) do
		local card = offerCards[slot]
		local potion = Config.POTION_BY_ID[offer.potion]
		shownOffers[slot] = offer.potion
		if card and potion then
			card.glow.BackgroundColor3 = Kit.kindColor(potion.kind)
			Kit.potionKind(card.icon, potion.kind)
			card.name.Text = Kit.shortName(potion)
			card.name.TextColor3 = Kit.tierColor(potion.tier)
			card.does.Text = Potions.describe(potion, profile.passes)
			local left = Market.left(profile, rotation, offer)
			-- fewer left than a moment ago, the same stock: you bought one
			local seen = seenLeft[slot]
			if seen and seen.rotation == rotation and left < seen.left then
				boughtOne(slot, Kit.kindColor(potion.kind))
				if left == 0 then
					-- the last one: the stamp comes down on it
					Motion.bounce(card.stamp, 1.6)
					Sounds.play("stamp")
				end
			end
			card.stamp.Visible = left == 0
			dimBottle(card.icon, left == 0)
			seenLeft[slot] = { rotation = rotation, left = left }
			card.left.Text = if left > 0 then `{left} left` else "Sold out"
			card.left.TextColor3 = if left > 0 then PEACH else MUTED
			local afford = profile.coins >= offer.price
			local can = left > 0 and afford
			card.short.Text = if left > 0 and not afford
				then `Need {Format.number(offer.price - profile.coins)} more`
				else ""
			card.glow.Visible = left > 0
			card.left.TextColor3 = if left == 1 then GOLD elseif left == 0 then MUTED else PEACH
			card.buy.Text = Format.number(offer.price)
			Kit.restyle(card.buy, nil, if can then "yolk" else "beige")
			card.setBuy(can)
		end
	end
end

---------------------------------------------------------------------------
-- Robux: starter packs, passes and retries
---------------------------------------------------------------------------
-- A bundle's potions, strongest first.
local function bundlePotions(def: Types.StarterPackDef): { PotionDef }
	local list: { PotionDef } = {}
	for id in def.potions do
		local potion = Config.POTION_BY_ID[id]
		if potion then
			table.insert(list, potion)
		end
	end
	table.sort(list, function(a, b)
		if a.tier ~= b.tier then
			return a.tier > b.tier
		end
		return a.id < b.id
	end)
	return list
end

-- What a bundle holds (request: "Do 1-8", the first: its contents as
-- bottles with counts, not a line of words that wraps): its coins on a
-- line with the coin before them, and under it each potion's bottle in a
-- glow of its colour with how many beside it. Under the mouse (or a tap) a
-- bottle turns and says what it is and does.
local CELL_W = 100
local function bundleContents(body: Frame, R: Rect, def: Types.StarterPackDef)
	local coins = Kit.word(body, R, R.x0 + 284, R.y0 + 84, R.x0 + 736, R.y0 + 112, {
		Name = "Coins",
		Text = `{Format.grouped(def.coins)} coins`,
		TextColor3 = Color3.fromHex("#FFE27A"),
		TextXAlignment = Enum.TextXAlignment.Center,
		ZIndex = 4,
	}, 1.2)
	Forge.textIcon(coins, "coin", { Color = Forge.ICON_GOLD })
	local potions = bundlePotions(def)
	local left = R.x0 + 510 - #potions * CELL_W / 2
	for i, potion in potions do
		local x0 = left + (i - 1) * CELL_W
		local n = def.potions[potion.id]
		local cell = Kit.box(body, R, x0, R.y0 + 114, x0 + CELL_W, R.y0 + 166, {
			Name = `Holds{potion.id}`,
			ZIndex = 4,
		})
		local C = rect(x0, R.y0 + 114, x0 + CELL_W, R.y0 + 166)
		Kit.glow(cell, C, sub(C, 0, -6, 60, 58), Kit.kindColor(potion.kind), 0.4, 4)
		local icon = Kit.potionIcon(cell, C, sub(C, 6, 2, 54, 50), potion.kind)
		Kit.word(cell, C, C.x0 + 54, C.y0 + 12, C.x1 - 2, C.y0 + 44, {
			Name = "Count",
			Text = `×{n}`,
			TextColor3 = CREAM,
			ZIndex = 5,
		}, 1.2)
		Tooltip.attach(cell, function(): Tooltip.Content?
			local profile = profileNow
			return {
				title = `{n} {potion.name}{if n > 1 then "s" else ""}`,
				color = Kit.tierColor(potion.tier),
				line = Potions.describe(potion, if profile then profile.passes else nil),
			}
		end)
		cell.MouseEnter:Connect(function()
			ShopModels.twirl(icon)
		end)
	end
end

-- A Robux price on a green button, the Robux mark before it; anything else
-- ("Owned", "Bought") on its own.
local function priceButton(button: TextButton, text: string, price: boolean)
	button.Text = text
	Forge.textIcon(button:FindFirstChild("Label") :: TextLabel, if price then "robux" else nil)
end

-- A thin gold line standing upright from y0 to y1 at x, faded at both ends:
-- between the passes, and between the parts of the retry bar.
local function upright(parent: GuiObject, r: Rect, x: number, y0: number, y1: number, z: number?)
	local line = Kit.box(parent, r, x - 1, y0, x + 1, y1, {
		Name = "Divider",
		BackgroundColor3 = Kit.RULE,
		BackgroundTransparency = 0,
		ZIndex = z or 3,
	})
	UI.new("UIGradient", {
		Rotation = 90,
		Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 1),
			NumberSequenceKeypoint.new(0.25, 0.45),
			NumberSequenceKeypoint.new(0.75, 0.45),
			NumberSequenceKeypoint.new(1, 1),
		}),
		Parent = line,
	})
	return line
end

-- A gold coin `size` square, its top left (x, y) inside `r`, over the
-- potions.
local function coin(parent: GuiObject, r: Rect, x: number, y: number, size: number, z: number)
	Forge.refIcon("coin", r, r.x0 + x, r.y0 + y, r.x0 + x + size, r.y0 + y + size, {
		Color = Forge.ICON_GOLD,
		ZIndex = z,
		Parent = parent,
	})
end

-- A small cream sparkle centred at (x, y) inside `r`.
local function sparkle(parent: GuiObject, r: Rect, x: number, y: number, size: number)
	local cx, cy, h = r.x0 + x, r.y0 + y, size / 2
	Kit.icon("sparkle", parent, r, cx - h, cy - h, cx + h, cy + h, Kit.CREAM)
end

-- The bundles' pictures, each in a soft round glow: the pack's 3D model
-- (Client.ShopModels: the Starter Pack's crate of coins and three potions,
-- the Forger's Bundle's open chest of gold with two potions and a hammer)
-- once its meshes are in; until then, drawn from the game's own icons as
-- the reference paints them (three flasks over a heap of coins; a gold
-- chest between two flasks, coins spilling in front).
-- A drawn flask for the stand-in pictures (hidden under the models, so
-- never turned 3D itself).
local function flatPotion(parent: GuiObject, r: Rect, at: Rect, accent: Color3): Frame
	return Forge.refIcon("potion", r, at.x0, at.y0, at.x1, at.y1, {
		Color = Kit.GLASS,
		Accent = accent,
		ZIndex = 4,
		Parent = parent,
	})
end

local PACK_MODEL: { [number]: ShopModels.Pack } = { "StarterPack", "ForgerBundle" }
local PACK_ASPECT = 1.15

local function bundlePicture(body: Frame, R: Rect, index: number)
	Kit.glow(
		body,
		R,
		sub(R, 10, 0, 280, 232),
		Color3.fromHex(if index == 1 then "#FFC45A" else "#C86BFF"),
		if index == 1 then 0.32 else 0.38,
		3
	)
	-- the drawing, in a holder the size of the card so its boxes stay put
	local flat = UI.new("Frame", {
		Name = "Flat",
		BackgroundTransparency = 1,
		Size = UDim2.fromScale(1, 1),
		ZIndex = 4,
		Parent = body,
	}) :: Frame
	if index == 1 then
		flatPotion(flat, R, sub(R, 28, 66, 118, 166), Color3.fromHex("#FF4F7A"))
		flatPotion(flat, R, sub(R, 172, 72, 258, 168), Color3.fromHex("#4DA6FF"))
		local green = flatPotion(flat, R, sub(R, 84, 26, 204, 156), Color3.fromHex("#3FD46B"))
		green.ZIndex = 5
		coin(flat, R, 70, 154, 50, 6)
		coin(flat, R, 112, 162, 54, 7)
		coin(flat, R, 158, 156, 50, 6)
		coin(flat, R, 196, 168, 42, 6)
		sparkle(flat, R, 40, 50, 24)
		sparkle(flat, R, 246, 56, 20)
	else
		Forge.refIcon("chestGold", R, R.x0 + 62, R.y0 + 22, R.x0 + 222, R.y0 + 172, {
			Color = Color3.fromHex("#FFE2A0"),
			Accent = Color3.fromHex("#F0AC4C"),
			ZIndex = 4,
			Parent = flat,
		})
		flatPotion(flat, R, sub(R, 18, 104, 98, 194), Color3.fromHex("#B66BFF")).ZIndex = 5
		flatPotion(flat, R, sub(R, 190, 100, 270, 190), Color3.fromHex("#D58BFF")).ZIndex = 5
		coin(flat, R, 84, 160, 46, 6)
		coin(flat, R, 122, 168, 50, 7)
		coin(flat, R, 164, 160, 46, 6)
		sparkle(flat, R, 36, 72, 22)
		sparkle(flat, R, 252, 44, 24)
	end
	local model = Kit.box(body, R, R.x0 + 10, R.y0 + 2, R.x0 + 280, R.y0 + 232, {
		Name = "PackModel",
		ZIndex = 4,
	})
	ShopModels.pack(model, PACK_MODEL[index], PACK_ASPECT, flat)
end

-- The passes in the reference's order (VIP first), then any others.
local PASS_ORDER = { "vip", "money", "brew", "stock" }
local function passesInOrder(): { Types.PassDef }
	local out: { Types.PassDef } = {}
	local seen: { [string]: boolean } = {}
	for _, id in PASS_ORDER do
		local def = Config.PASS_BY_ID[id]
		if def then
			table.insert(out, def)
			seen[id] = true
		end
	end
	for _, def in Config.PASSES do
		if not seen[def.id] then
			table.insert(out, def)
		end
	end
	return out
end

-- The Robux Shop after its reference: the two bundles side by side, each a
-- picture with its name, what it holds and its price; "Game Passes" between
-- gold lines over the passes, each a column with its icon, name, what it
-- does and its price, gold dividers between; and a bar at the bottom with
-- your retry credits and how a retry works.
local function buildMain(parent: Frame)
	for i, def in Config.STARTER_PACKS do
		local x0 = 60 + (i - 1) * 790
		local R = rect(x0, 236, x0 + 760, 470)
		local holder, body = Kit.raised(parent, SHEET, R, 26, `Starter{def.id}`)
		bundlePicture(body, R, i)
		-- the bundle lifts under the mouse
		Motion.card(holder)
		Kit.word(body, R, R.x0 + 280, R.y0 + 18, R.x1 - 20, R.y0 + 80, {
			Text = def.name,
			TextColor3 = GOLD,
			TextXAlignment = Enum.TextXAlignment.Center,
			ZIndex = 4,
		}, 2.4)
		bundleContents(body, R, def)
		local button, _, setEnabled = Kit.pill(
			body,
			R,
			sub(R, 380, 168, 640, 220),
			robux(def.robux),
			"green",
			function()
				Actions.buyRobux("starter", def.id)
			end,
			22
		)
		priceButton(button, robux(def.robux), true)
		starterCards[def.id] = { button = button, setEnabled = setEnabled }
	end

	Kit.word(parent, SHEET, 640, 482, 1030, 524, {
		Text = "Game Passes",
		TextColor3 = CREAM,
		TextXAlignment = Enum.TextXAlignment.Center,
		ZIndex = 4,
	}, 2)
	Kit.fade(parent, SHEET, 140, 720, 504)
	Kit.fade(parent, SHEET, 950, 1530, 504)

	local passes = passesInOrder()
	local W = 1550 / #passes
	for i, def in passes do
		local cx = 60 + (i - 0.5) * W
		if i > 1 then
			upright(parent, SHEET, 60 + (i - 1) * W, 540, 784)
		end
		Kit.glow(
			parent,
			SHEET,
			rect(cx - 74, 524, cx + 74, 632),
			Color3.fromHex("#FFC45A"),
			0.22,
			2
		)
		Forge.refIcon(def.icon, SHEET, cx - 46, 532, cx + 46, 624, {
			Color = Forge.ICON_GOLD,
			ZIndex = 3,
			Parent = parent,
		})
		Kit.word(parent, SHEET, cx - 180, 630, cx + 180, 672, {
			Text = def.name,
			TextColor3 = GOLD,
			TextXAlignment = Enum.TextXAlignment.Center,
			ZIndex = 4,
		}, 2)
		soft(parent, SHEET, rect(cx - 168, 676, cx + 168, 730), 19, {
			Text = def.description,
			TextColor3 = CREAM,
			TextXAlignment = Enum.TextXAlignment.Center,
			TextYAlignment = Enum.TextYAlignment.Top,
		})
		local button, _, setEnabled = Kit.pill(
			parent,
			SHEET,
			rect(cx - 104, 734, cx + 104, 782),
			robux(def.robux),
			"green",
			function()
				Actions.buyRobux("pass", def.id)
			end,
			20
		)
		priceButton(button, robux(def.robux), true)
		passRows[def.id] = { button = button, setEnabled = setEnabled }
	end

	local B = rect(60, 812, 1610, 890)
	local _, bar = Kit.raised(parent, SHEET, B, 24, "RetryBar")
	Kit.icon("retry", bar, B, B.x0 + 46, B.y0 + 11, B.x0 + 102, B.y0 + 67, Forge.ICON_GOLD)
	upright(bar, B, B.x0 + 134, B.y0 + 10, B.y1 - 10, 4)
	Kit.word(bar, B, B.x0 + 158, B.y0 + 6, B.x0 + 700, B.y0 + 42, {
		Text = "Retry Credits",
		TextColor3 = GOLD,
		ZIndex = 4,
	}, 2)
	refs.retries = Kit.word(bar, B, B.x0 + 158, B.y0 + 44, B.x0 + 720, B.y0 + 72, {
		Text = "",
		TextColor3 = CREAM,
		ZIndex = 4,
	}, 1.4)
	-- where See Packs was (*call*): what a retry is for, its cheapest
	-- price and its window, read from Config
	local cheapest = math.huge
	for _, def in Config.RETRY_PRODUCTS do
		cheapest = math.min(cheapest, def.robux)
	end
	upright(bar, B, B.x0 + 760, B.y0 + 10, B.y1 - 10, 4)
	Kit.icon("nail", bar, B, B.x0 + 784, B.y0 + 11, B.x0 + 840, B.y0 + 67, Forge.ICON_GOLD)
	Kit.word(bar, B, B.x0 + 852, B.y0 + 6, B.x0 + 1500, B.y0 + 42, {
		Text = "Lost a rare nail?",
		TextColor3 = GOLD,
		ZIndex = 4,
	}, 2)
	-- the same size as the credits line on the left
	Kit.word(bar, B, B.x0 + 852, B.y0 + 44, B.x0 + 1528, B.y0 + 72, {
		Text = `Buy it back within {Config.RETRY_WINDOW} s of losing it, from {robux(cheapest)}`,
		TextColor3 = CREAM,
		ZIndex = 4,
	}, 1.4)
end

local function buildRobux(parent: Frame)
	refs.robuxMain = UI.new("Frame", {
		Name = "Main",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		ZIndex = 2,
		Parent = parent,
	})
	buildMain(refs.robuxMain)
end

local function fillRobux(profile: Profile)
	for id, card in starterCards do
		local bought = profile.starters[id] == true
		local def = Config.STARTER_PACK_BY_ID[id]
		local can = not bought
		priceButton(card.button, if bought then "Bought" else robux(def.robux), can)
		Kit.restyle(card.button, nil, if can then "green" else "beige")
		card.setEnabled(can)
	end
	for id, row in passRows do
		local owned = profile.passes[id] == true
		priceButton(
			row.button,
			if owned then "Owned" else robux(Config.PASS_BY_ID[id].robux),
			not owned
		)
		Kit.restyle(row.button, nil, if owned then "beige" else "green")
		row.setEnabled(not owned)
	end
	local credits = 0
	for _, n in profile.retries do
		credits += n
	end
	refs.retries.Text = `{credits} (a lost nail can come back)`
end

---------------------------------------------------------------------------
-- Building and refreshing
---------------------------------------------------------------------------
function MarketPage.build(root: Frame)
	local sheet = Kit.sheet(root, SHEET)
	buildHeader(sheet)
	refs.potionsView = UI.new("Frame", {
		Name = "PotionsView",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		ZIndex = 2,
		Parent = sheet,
	})
	refs.robuxView = UI.new("Frame", {
		Name = "RobuxView",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Visible = false,
		ZIndex = 2,
		Parent = sheet,
	})
	-- the views, and the Robux Shop's main view, are groups: their blocks
	-- deal in one by one
	Motion.group(refs.potionsView)
	Motion.group(refs.robuxView)
	buildOffers(refs.potionsView)
	buildRobux(refs.robuxView)
	Motion.group(refs.robuxMain)
	Kit.moveTo(sheet, PLACE)
end

function MarketPage.refresh(profile: Profile)
	profileNow = profile
	local now = Workspace:GetServerTimeNow()
	shownRotation = Market.rotation(now)
	if view == "potions" then
		fillOffers(profile, now)
	else
		fillRobux(profile)
	end
end

-- Every frame while the page shows: the clock to new stock, and new stock
-- when it comes.
function MarketPage.frame(root: Frame)
	if not root.Visible or not profileNow then
		return
	end
	local now = Workspace:GetServerTimeNow()
	local rotation = Market.rotation(now)
	local clock = Potions.clock(Market.endsAt(rotation) - now)
	if rotation ~= shownRotation then
		MarketPage.refresh(profileNow)
		if view == "potions" then
			restock()
		end
	end
	dropBottles()
	if clock ~= shownClock then
		shownClock = clock
		refs.clock.Text = `New stock in <font color="{Kit.hex(CHALK_GOLD)}">{clock}</font>`
	end
end

return MarketPage
