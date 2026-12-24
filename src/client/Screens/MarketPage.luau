--!strict
-- The Market page, after its reference: standing straight on the blurred,
-- darkened scene (no box round it), with no title (the sidebar's tab says
-- where you are). Its views, by the pills along the top:
--   Potions: a stall after the reference (a teal and cream awning, one
--   long shelf), the clock to new stock beside the view pills, the
--   market's four offers along the shelf (Logic/Market: the same in
--   every server, new stock every Config.MARKET.rotation seconds), each its
--   bottle standing on the shelf and under it its name in its tier's
--   colour, what it does, how many are left to you and its price in coins.
--   What you hold is on the Potions page
--   (Screens/PotionsPage).
--   Augments: the tokens you hold and what they are exchanged for
--   (Screens/AugmentsView).
--   Upgrades: the workshop's permanent upgrades (Screens/UpgradesView).
--   (There was a Cauldron view for brewing; it went with the Cauldron:
--   request "Remove cauldron. Instead, put the upgrade that lets you auto
--   up to the socket rarity in its place".)
--   Robux Shop, after its own reference: the two bundles (starter packs,
--   each bought once) side by side and the game passes in a row of
--   columns. (Potion packs are gone: request "Remove potion packs and the
--   ability to buy them"; so is the line with your retry credits and how
--   a retry works: request "remove this".)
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
local Augments = require(Shared.Logic.Augments)
local Float = require(Shared.Logic.Flourish)
local TextureIds = require(Shared.TextureIds)

local Client = script.Parent.Parent
local UI = require(Client.UI)
local Forge = require(Client.Forge)
local Sounds = require(Client.Sounds)
local Motion = require(Client.Motion)
local Actions = require(Client.Actions)
local ShopModels = require(Client.ShopModels)
local StallModels = require(Client.StallModels)
local Flourish = require(Client.Flourish)
local Tooltip = require(Client.Tooltip)
local Kit = require(script.Parent.Kit)
local AugmentsView = require(script.Parent.AugmentsView)
local UpgradesView = require(script.Parent.UpgradesView)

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

-- The Potions view after its reference, in the reference's whole-screen
-- pixels (Kit.fromScreen): the view pills and the clock beside them, a
-- teal and cream awning, one long shelf, and along it the offers (request:
-- "Make a ui with 4 slots for the shop as well, with 4 potions in a row and
-- descriptions/buy below them"), each its bottle standing on the shelf and
-- under it its name, what it does, how many are left and its price.
local function onScreen(x0: number, y0: number, x1: number, y1: number): Rect
	return Kit.fromScreen(PLACE, SHEET, x0, y0, x1, y1)
end
-- the offers' columns, centred on the middle of the stage (right of the
-- sidebar), as the stall over them is (request: "it isnt centered")
local COLUMN_MIDDLE = (Forge.SIDEBAR_WIDTH + Kit.SCREEN.x1) / 2
local COLUMN_GAP, COLUMN_HALF = 300, 150
local OFFER_Y0, OFFER_Y1 = 256, 772
local CENTRES: { number } = {}
local OFFERS: { Rect } = {}
for i = 1, Config.MARKET.slots do
	CENTRES[i] = COLUMN_MIDDLE + (i - (Config.MARKET.slots + 1) / 2) * COLUMN_GAP
	OFFERS[i] = onScreen(CENTRES[i] - COLUMN_HALF, OFFER_Y0, CENTRES[i] + COLUMN_HALF, OFFER_Y1)
end

export type View = "potions" | "augments" | "upgrades" | "robux"
local VIEWS: { View } = { "potions", "augments", "upgrades", "robux" }
local view: View = "potions"

local profileNow: Profile? = nil
local refs: { [string]: any } = {}
local offerCards: { { [string]: any } } = {}
local shownOffers: { [number]: string } = {} -- slot -> the potion its card shows
local starterCards: { [string]: { [string]: any } } = {}
local passRows: { [string]: { [string]: any } } = {}
local shownRotation = -1
local shownClock = ""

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

-- The augments that could be exchanged for when this view was last looked
-- at: only one that can be since then puts the "!" on its pill (and on the
-- Market's tab: Controllers/Menu), so one you don't want doesn't nag.
local seenReady: { [string]: boolean } = {}

local function markSeen()
	local profile = profileNow
	if profile then
		seenReady = Augments.ready(profile, Workspace:GetServerTimeNow())
	end
	if refs.augmentDot then
		refs.augmentDot.Visible = false
	end
end

-- Whether an augment can be exchanged for that couldn't be when the
-- Augments view was last looked at.
function MarketPage.hasNew(profile: Profile): boolean
	for id in Augments.ready(profile, Workspace:GetServerTimeNow()) do
		if not seenReady[id] then
			return true
		end
	end
	return false
end

-- a view switched to deals in a little quicker than a page opening
local SWITCH: Motion.ShowOptions = { maxDelay = 0.26, duration = 0.34 }

local function viewFrame(id: View): Frame
	return refs[id .. "View"]
end

local function setView(id: View)
	if view == id or not refs.views[id] then
		return
	end
	Motion.unhover(viewFrame(view))
	view = id
	styleViews()
	for _, other in VIEWS do
		viewFrame(other).Visible = other == id
	end
	if profileNow then
		MarketPage.refresh(profileNow)
	end
	if id == "upgrades" then
		UpgradesView.opened()
	elseif id == "augments" then
		AugmentsView.opened()
		markSeen()
	end
	-- the view it switched to deals its blocks in
	Motion.cascade(viewFrame(id), SWITCH)
end

-- Opens the Market on view `id` (the page itself is opened by the caller).
function MarketPage.showView(id: View)
	setView(id)
end

-- The view pills where the Market reference has them, the open one gold
-- and a little bigger.
-- (Upgrades between them: request "in market, make an upgrades tab"; the
-- Cauldron's pill after it went with the Cauldron, and Robux Shop took its
-- place, *call*)
type ViewPill = {
	id: View,
	text: string,
	icon: string,
	at: { number },
	iconAt: { number },
	textAt: { number },
}
local function viewPill(id: View, text: string, icon: string, x0: number, x1: number): ViewPill
	return {
		id = id,
		text = text,
		icon = icon,
		at = { x0, 108, x1, 166 },
		iconAt = { x0 + 18, 117, x0 + 58, 157 },
		textAt = { x0 + 64, 119, x1 - 12, 155 },
	}
end
-- (Augments after the potions: request "seen in a market sub tab". While
-- the upgrades are off, Config.UPGRADES_ENABLED, there's no Upgrades pill
-- and Robux Shop moves into its place.)
local PILL_GAP = 13
local VIEW_PILLS: { ViewPill } = {}
local PILLS_END = 317 - PILL_GAP
local function addPill(id: View, text: string, icon: string, width: number)
	local x0 = PILLS_END + PILL_GAP
	PILLS_END = x0 + width
	table.insert(VIEW_PILLS, viewPill(id, text, icon, x0, PILLS_END))
end
addPill("potions", "Potions", "potion", 210)
addPill("augments", "Augments", "bolt", 238)
if Config.UPGRADES_ENABLED then
	addPill("upgrades", "Upgrades", "home", 232)
end
addPill("robux", "Robux Shop", "star", 242)

-- The time to new stock beside the view pills, on the menus' soft dark
-- box (Forge.shade), the time in gold (request: "the chalkboard can be
-- removed, just put a timer next to Robux Shop with a featherbox behind
-- it"). It shows with the potions, whose stock it counts down (*call*: not
-- over the Robux Shop). It springs when new stock comes in, as the bell
-- rings. (It sits after the last pill, VIEW_PILLS.)
local CLOCK_W = 274
local CLOCK_SHADE = { pad = 0.32, feather = 0.62, strength = 0.6 }

local function picture(parent: GuiObject, name: string, at: Rect, z: number): ImageLabel
	return UI.new(
		"ImageLabel",
		Forge.box(SHEET, at.x0, at.y0, at.x1, at.y1, {
			Name = name,
			BackgroundTransparency = 1,
			Image = TextureIds[name] or "",
			ScaleType = Enum.ScaleType.Stretch,
			ZIndex = z,
			Parent = parent,
		})
	) :: ImageLabel
end

-- Thing `key`'s 3D model (Client.StallModels: the stall, the packs and the
-- passes, modelled and painted for the game) at `at` in `rect`'s pixels,
-- the box of the picture `flat` it takes the place of once it is in.
local function model3D(
	parent: GuiObject,
	rect: Rect,
	key: string,
	at: Rect,
	z: number,
	flat: GuiObject?
)
	local holder = Kit.box(parent, rect, at.x0, at.y0, at.x1, at.y1, {
		Name = key,
		ZIndex = z,
	})
	StallModels.show(holder, key, flat)
end

local function stockClock(parent: Frame): Frame
	local at = onScreen(PILLS_END + 16, 113, PILLS_END + 16 + CLOCK_W, 161)
	local box = Kit.box(parent, SHEET, at.x0, at.y0, at.x1, at.y1, {
		Name = "StockClock",
		ZIndex = 3,
	})
	Forge.shade(box, CLOCK_SHADE.pad, CLOCK_SHADE.feather, CLOCK_SHADE.strength)
	refs.clock = Kit.word(box, at, at.x0 + 6, at.y0 + 6, at.x1 - 6, at.y1 - 6, {
		Name = "Clock",
		Text = "",
		RichText = true,
		TextColor3 = CREAM,
		TextXAlignment = Enum.TextXAlignment.Center,
		ZIndex = 4,
	}, 1.6)
	return box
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
	-- the "!" the sidebar's tabs have, on the Augments pill's corner
	refs.augmentDot = Forge.dot(refs.views.augments.button, UDim2.fromScale(0.95, 0.12), 0.5)
	refs.viewSlider = Forge.slider(buttons, "chip", "yolk", 40)
	styleViews()
end

---------------------------------------------------------------------------
-- Potions: the stall and the offers
---------------------------------------------------------------------------
-- The stall (RefAwning, RefShelf: cut from the reference), and the dark
-- shop behind it, fading out at its sides: each as wide as the reference
-- has it, centred over the offers.
local function centred(half: number, y0: number, y1: number): { number }
	return { COLUMN_MIDDLE - half, y0, COLUMN_MIDDLE + half, y1 }
end
local AWNING_AT = centred(624, 172, 272)
local SHELF_AT = centred(650, 486, 650)
local SHOP_AT = centred(655, 240, 560)
local SHOP = { color = Color3.fromHex("#120E14"), see = 0.38 }
-- a bottle's box about its column's centre, its foot on the shelf's top
-- (request: "the potions float instead of resting on the shelf"): the
-- shelf model's top shows from 489.5 (its back edge, 2% down the shelf's
-- box) to 520.6 (its front edge, 21% down; tools/stall/models.py's shelf
-- view), and a foot stands 60% of the way forward, at 508
local BOTTLE_HALF, BOTTLE_Y0, BOTTLE_Y1 = 112, 274, 522
local FOOT_DROP = 16 -- how much lower that is than the bottles stood before
-- each bottle's shadow on the shelf's top (request: "they dont have any
-- shadows"): the bottle and the shelf are drawn apart, so neither casts
-- one; a broad soft one about its foot and a darker one right under it
local SHADOW = Color3.fromHex("#0B0604")
local SHADOW_SOFT = { box = { -82, 492, 82, 516 }, strength = 0.55 }
local SHADOW_CORE = { box = { -52, 500, 52, 512 }, strength = 0.6 }
-- how far down its box a bottle's foot stands (Client.ShopModels frames
-- every bottle the same way)
local BOTTLE_FOOT = 0.944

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

local function stamp(body: Frame, R: Rect, at: Rect): Frame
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

-- The stall, then each offer as a column over it: the bottle standing on
-- the shelf in a soft glow of its colour; under the shelf its name (in
-- its tier's colour) and what it does; at the bottom how many are left and
-- its price, with how many coins you're short under them.
local function buildOffers(parent: Frame)
	local function at(b: { number }): Rect
		return onScreen(b[1], b[2], b[3], b[4])
	end
	local shop = at(SHOP_AT)
	local back = Kit.box(parent, SHEET, shop.x0, shop.y0, shop.x1, shop.y1, {
		Name = "Shop",
		BackgroundTransparency = SHOP.see,
		BackgroundColor3 = SHOP.color,
		ZIndex = 1,
	})
	UI.new("UIGradient", {
		Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 1),
			NumberSequenceKeypoint.new(0.08, 0),
			NumberSequenceKeypoint.new(0.92, 0),
			NumberSequenceKeypoint.new(1, 1),
		}),
		Parent = back,
	})
	refs.board = stockClock(parent)
	-- the awning and the shelf modelled (request: "model the bunting and the
	-- shelf yourself, with appropriate textures"), the pictures until then
	model3D(
		parent,
		SHEET,
		"StallAwning",
		at(AWNING_AT),
		3,
		picture(parent, "RefAwning", at(AWNING_AT), 3)
	)
	model3D(
		parent,
		SHEET,
		"StallShelf",
		at(SHELF_AT),
		3,
		picture(parent, "RefShelf", at(SHELF_AT), 3)
	)
	for slot, R in OFFERS do
		local c = CENTRES[slot]
		local function col(dx0: number, y0: number, dx1: number, y1: number): Rect
			return onScreen(c + dx0, y0, c + dx1, y1)
		end
		local body =
			Kit.box(parent, SHEET, R.x0, R.y0, R.x1, R.y1, { Name = `Offer{slot}`, ZIndex = 4 })
		local card: { [string]: any } = {}
		card.glow =
			Kit.glow(body, R, col(-122, 262 + FOOT_DROP, 122, 490 + FOOT_DROP), CREAM, 0.2, 3)
		for _, shade in { SHADOW_SOFT, SHADOW_CORE } do
			local b = shade.box
			Kit.glow(body, R, col(b[1], b[2], b[3], b[4]), SHADOW, shade.strength, 3).Name =
				"Shadow"
		end
		card.icon = Kit.potionIcon(body, R, col(-BOTTLE_HALF, BOTTLE_Y0, BOTTLE_HALF, BOTTLE_Y1))
		standOnFoot(card.icon)
		card.home = card.icon.Position
		card.icon.ChildAdded:Connect(function()
			dimBottle(card.icon, card.icon:GetAttribute("Dimmed") == true)
		end)
		card.stamp = stamp(body, R, col(-104, 330 + FOOT_DROP, 104, 392 + FOOT_DROP))
		local name = col(-COLUMN_HALF, 562, COLUMN_HALF, 608)
		card.name = Kit.word(body, R, name.x0, name.y0, name.x1, name.y1, {
			Name = "Name",
			Text = "",
			TextXAlignment = Enum.TextXAlignment.Center,
			ZIndex = 4,
		}, 2)
		card.does = soft(body, R, col(-COLUMN_HALF, 620, COLUMN_HALF, 690), 28, {
			Name = "Does",
			Text = "",
			TextXAlignment = Enum.TextXAlignment.Center,
			TextYAlignment = Enum.TextYAlignment.Top,
		})
		local short = col(-COLUMN_HALF, 748, COLUMN_HALF, 772)
		card.short = Kit.word(body, R, short.x0, short.y0, short.x1, short.y1, {
			TextColor3 = Color3.fromHex("#FFBC9C"),
			TextXAlignment = Enum.TextXAlignment.Center,
			ZIndex = 4,
		}, 0)
		local left = col(-COLUMN_HALF, 698, -50, 734)
		card.left = Kit.word(body, R, left.x0, left.y0, left.x1, left.y1, {
			Name = "Left",
			Text = "",
			TextColor3 = PEACH,
			TextXAlignment = Enum.TextXAlignment.Right,
			ZIndex = 4,
		}, 1.2)
		local button, _, setEnabled = Kit.pill(
			body,
			R,
			col(-34, 689, 124, 743),
			"0",
			"yolk",
			function()
				local shown = shownOffers[slot]
				if shown then
					Actions.buyPotion(slot, shown)
				end
			end,
			30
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
	-- the shop bell rings and the clock springs
	Sounds.play("bell")
	Motion.bounce(refs.board, 1.12)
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
			card.does.Text = Potions.describe(
				potion,
				profile.passes,
				Potions.longer(profile.active, now, potion.kind)
			)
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
			-- a Merchant Potion takes half off (Market.discount)
			local price = Market.price(offer, Market.discount(profile, now))
			local afford = profile.coins >= price
			local can = left > 0 and afford
			card.short.Text = if left > 0 and not afford
				then `Need {Format.number(price - profile.coins)} more`
				else ""
			card.glow.Visible = left > 0
			card.left.TextColor3 = if left == 1 then GOLD elseif left == 0 then MUTED else PEACH
			card.buy.Text = Format.number(price)
			Kit.restyle(card.buy, nil, if can then "yolk" else "beige")
			card.setBuy(can)
		end
	end
end

---------------------------------------------------------------------------
-- Robux: starter packs and passes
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

-- The Robux Shop after its reference, in the reference's whole-screen
-- pixels (onScreen), standing straight on the backdrop like the potion
-- stall (no box behind the bundles, as in the reference): the two bundles
-- side by side, each its picture (cut from the reference, RefPack*) and
-- right of it its name, its coins, its potions and its price; "Game
-- Passes" between gold lines; the passes in four columns, each its picture
-- (RefPass*), name, what it does and price, gold dividers between.
local PACK_PICTURE = { "RefPackStarter", "RefPackBundle" }
-- their 3D models (Client.StallModels; request: "do the same with the
-- packs and gamepasses, modelling them with appropriate textures and edge
-- weathering"), in the pictures' places once they are in
local PACK_MODEL = { "PackStarter", "PackBundle" }
local PACK_AT = { { 282, 160, 548, 404 }, { 926, 155, 1218, 400 } }
-- each bundle: its picture's left edge, the middle of its words and its
-- right edge
local PACK_SPAN = { { 282, 720, 890 }, { 926, 1405, 1610 } }
-- the passes' pictures, where the reference has them (*call*: as drawn,
-- the hourglass over 2x Money too)
local PASS_PICTURE: { [string]: string } = {
	vip = "RefPassCrown",
	money = "RefPassHourglass",
	brew = "RefPassPotion",
	stock = "RefPassStall",
}
local PASS_MODEL: { [string]: string } = {
	vip = "PassVip",
	money = "PassMoney",
	brew = "PassBrew",
	stock = "PassStock",
}
-- On a phone (Kit.COMPACT) a pass's line, held at the text floor
-- (Forge.TEXT_FLOOR), can take two lines: the price drops PASS_DROP
-- reference px to make room (request "Fix all 3"; a call). VIP's
-- shorter phone line is gone: every line is short now.
local PASS_DROP = 26

local PASS_AT: { [string]: { number } } = {
	vip = { 372, 452, 524, 564 },
	money = { 716, 452, 822, 568 },
	brew = { 1034, 450, 1142, 568 },
	stock = { 1326, 436, 1530, 572 },
}
local PASS_MIDDLE = { 448, 772, 1094, 1430 }
local PASS_LEFT, PASS_RIGHT = 290, 1610
local CELL_W = 88

-- A picture cut from the reference at a box in its pixels.
local function refPicture(parent: GuiObject, name: string, box: { number }, z: number): ImageLabel
	return picture(parent, name, onScreen(box[1], box[2], box[3], box[4]), z)
end

-- What a bundle holds (request: "Do 1-8", the first: its contents as
-- bottles with counts, not a line of words that wraps): its coins on a
-- line with the coin before them, and under it each potion's bottle with
-- how many beside it, centred on `middle`. Under the mouse (or a tap) a
-- bottle turns and says what it is and does.
local function bundleContents(body: Frame, R: Rect, def: Types.StarterPackDef, middle: number)
	local at = onScreen(middle - 140, 236, middle + 140, 270)
	local coins = Kit.word(body, R, at.x0, at.y0, at.x1, at.y1, {
		Name = "Coins",
		Text = `{Format.grouped(def.coins)} coins`,
		TextColor3 = Color3.fromHex("#FFD45C"),
		TextXAlignment = Enum.TextXAlignment.Center,
		ZIndex = 4,
	}, 1.2)
	Forge.textIcon(coins, "coin", { Color = Forge.ICON_GOLD })
	local potions = bundlePotions(def)
	local left = middle - #potions * CELL_W / 2
	for i, potion in potions do
		local x0 = left + (i - 1) * CELL_W
		local n = def.potions[potion.id]
		local C = onScreen(x0, 276, x0 + CELL_W, 326)
		local cell = Kit.box(body, R, C.x0, C.y0, C.x1, C.y1, {
			Name = `Holds{potion.id}`,
			ZIndex = 4,
		})
		local icon = Kit.potionIcon(cell, C, onScreen(x0 - 2, 276, x0 + 40, 326), potion.kind)
		local count = onScreen(x0 + 38, 284, x0 + CELL_W, 318)
		Kit.word(cell, C, count.x0, count.y0, count.x1, count.y1, {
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
-- between the passes.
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

-- An upright divider at reference-screen x from y0 to y1.
local function uprightOnScreen(parent: GuiObject, x: number, y0: number, y1: number)
	local at = onScreen(x, y0, x, y1)
	upright(parent, SHEET, at.x0, at.y0, at.y1)
end

-- A faded gold rule at reference-screen height y from x0 to x1.
-- (bolder than Kit.fade's own: the reference's lines here are bright)
local function ruleOnScreen(parent: GuiObject, x0: number, x1: number, y: number)
	local at = onScreen(x0, y, x1, y)
	Kit.fade(parent, SHEET, at.x0, at.x1, at.y0).BackgroundTransparency = 0.12
end

-- A bundle's picture: the reference's own (RefPack*), and in its place
-- once it is in, the pack's 3D model with its potions standing in it.
local function bundlePicture(body: Frame, R: Rect, index: number)
	local name = PACK_PICTURE[index]
	local box = PACK_AT[index]
	local at = onScreen(box[1], box[2], box[3], box[4])
	local flat: ImageLabel? = nil
	if TextureIds[name] then
		flat = UI.new(
			"ImageLabel",
			Forge.box(R, at.x0, at.y0, at.x1, at.y1, {
				Name = "PackPicture",
				BackgroundTransparency = 1,
				Image = TextureIds[name],
				ScaleType = Enum.ScaleType.Fit,
				ZIndex = 4,
				Parent = body,
			})
		) :: ImageLabel
	end
	model3D(body, R, PACK_MODEL[index], at, 4, flat)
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

-- Where pass `i` of `n` stands: the reference's four columns, or as many
-- spread evenly over the same width.
local function passMiddle(i: number, n: number): number
	if n == #PASS_MIDDLE then
		return PASS_MIDDLE[i]
	end
	return PASS_LEFT + (i - 0.5) * (PASS_RIGHT - PASS_LEFT) / n
end

local function buildMain(parent: Frame)
	for i, def in Config.STARTER_PACKS do
		local span = PACK_SPAN[math.min(i, #PACK_SPAN)]
		local middle = span[2]
		local R = onScreen(span[1], 150, span[3], 400)
		-- see-through: the bundle lifts under the mouse (Motion.card moves
		-- its Body)
		local holder =
			Kit.box(parent, SHEET, R.x0, R.y0, R.x1, R.y1, { Name = `Starter{def.id}`, ZIndex = 3 })
		local body = UI.new("Frame", {
			Name = "Body",
			Size = UDim2.fromScale(1, 1),
			BackgroundTransparency = 1,
			ZIndex = 3,
			Parent = holder,
		}) :: Frame
		bundlePicture(body, R, i)
		Motion.card(holder)
		local name = onScreen(middle - 210, 170, middle + 210, 230)
		Forge.display(
			Forge.box(R, name.x0, name.y0, name.x1, name.y1, {
				Name = "PackName",
				Text = def.name,
				TextColor3 = CREAM,
				TextXAlignment = Enum.TextXAlignment.Center,
				ZIndex = 4,
				Parent = body,
			}),
			{ outline = 2, depth = 3, shadow = 3, shadowTransparency = 0.45 }
		)
		bundleContents(body, R, def, middle)
		local button, _, setEnabled = Kit.pill(
			body,
			R,
			onScreen(middle - 120, 332, middle + 120, 384),
			robux(def.robux),
			"green",
			function()
				Actions.buyRobux("starter", def.id)
			end,
			26
		)
		priceButton(button, robux(def.robux), true)
		starterCards[def.id] = { button = button, setEnabled = setEnabled }
	end

	local heading = onScreen(540, 400, 825, 446)
	Kit.word(parent, SHEET, heading.x0, heading.y0, heading.x1, heading.y1, {
		Text = "Game Passes",
		TextColor3 = CREAM,
		TextXAlignment = Enum.TextXAlignment.Center,
		ZIndex = 4,
	}, 2)
	ruleOnScreen(parent, 250, 530, 424)
	ruleOnScreen(parent, 835, 1610, 424)

	local passes = passesInOrder()
	for i, def in passes do
		local cx = passMiddle(i, #passes)
		if i > 1 then
			uprightOnScreen(parent, (cx + passMiddle(i - 1, #passes)) / 2, 466, 706)
		end
		local pictureName = PASS_PICTURE[def.id]
		local box, key = PASS_AT[def.id], PASS_MODEL[def.id]
		if pictureName and TextureIds[pictureName] then
			local flat = refPicture(parent, pictureName, box, 3)
			if key then
				model3D(parent, SHEET, key, onScreen(box[1], box[2], box[3], box[4]), 3, flat)
			end
		else
			local at = onScreen(cx - 48, 462, cx + 48, 558)
			Forge.refIcon(def.icon, SHEET, at.x0, at.y0, at.x1, at.y1, {
				Color = Forge.ICON_GOLD,
				ZIndex = 3,
				Parent = parent,
			})
		end
		local nameAt = onScreen(cx - 160, 560, cx + 160, 604)
		Forge.display(
			Forge.box(SHEET, nameAt.x0, nameAt.y0, nameAt.x1, nameAt.y1, {
				Name = "PassName",
				Text = def.name,
				TextColor3 = CREAM,
				TextXAlignment = Enum.TextXAlignment.Center,
				ZIndex = 4,
				Parent = parent,
			}),
			{ outline = 2, depth = 3, shadow = 3, shadowTransparency = 0.45 }
		)
		local blurb = soft(parent, SHEET, onScreen(cx - 160, 601, cx + 160, 650), 22, {
			Text = def.description,
			TextColor3 = CREAM,
			TextXAlignment = Enum.TextXAlignment.Center,
			TextYAlignment = Enum.TextYAlignment.Top,
		})
		local button, _, setEnabled = Kit.pill(
			parent,
			SHEET,
			onScreen(cx - 105, 657, cx + 105, 707),
			robux(def.robux),
			"green",
			function()
				Actions.buyRobux("pass", def.id)
			end,
			25
		)
		priceButton(button, robux(def.robux), true)
		passRows[def.id] = { button = button, setEnabled = setEnabled }

		local blurbAt, blurbSize, buttonAt = blurb.Position, blurb.Size, button.Position
		local tall = onScreen(cx - 160, 601, cx + 160, 650 + PASS_DROP)
		local tallAt, tallSize = Forge.at(SHEET, tall.x0, tall.y0, tall.x1, tall.y1)
		local low = onScreen(cx - 105, 657 + PASS_DROP, cx + 105, 707 + PASS_DROP)
		local lowAt = Forge.at(SHEET, low.x0, low.y0, low.x1, low.y1)
		Kit.whenCompact(parent, function(small)
			blurb.Position = if small then tallAt else blurbAt
			blurb.Size = if small then tallSize else blurbSize
			button.Position = if small then lowAt else buttonAt
		end)
	end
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
	refs.augmentsView = UI.new("Frame", {
		Name = "AugmentsView",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Visible = false,
		ZIndex = 2,
		Parent = sheet,
	})
	refs.upgradesView = UI.new("Frame", {
		Name = "UpgradesView",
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
	Motion.group(refs.augmentsView)
	Motion.group(refs.upgradesView)
	buildOffers(refs.potionsView)
	buildRobux(refs.robuxView)
	AugmentsView.build(refs.augmentsView, SHEET, onScreen)
	-- the upgrades list fills the stage under the pills (none while the
	-- upgrades are off)
	if Config.UPGRADES_ENABLED then
		local listAt = onScreen(COLUMN_MIDDLE - 700, 194, COLUMN_MIDDLE + 700, 905)
		UpgradesView.build(refs.upgradesView, SHEET, listAt)
	end
	Motion.group(refs.robuxMain)
	Kit.moveTo(sheet, PLACE)
end

function MarketPage.refresh(profile: Profile)
	profileNow = profile
	local now = Workspace:GetServerTimeNow()
	shownRotation = Market.rotation(now)
	refs.augmentDot.Visible = view ~= "augments" and MarketPage.hasNew(profile)
	if view == "potions" then
		fillOffers(profile, now)
	elseif view == "augments" then
		AugmentsView.refresh(profile)
		markSeen()
	elseif view == "upgrades" then
		UpgradesView.refresh(profile)
	else
		fillRobux(profile)
	end
end

-- An upgrade was just bought (Systems/Upgrades: "UpgradeBought").
function MarketPage.bought(id: string)
	if view == "upgrades" then
		UpgradesView.bought(id)
	end
end

-- Tokens were just exchanged for an augment (Systems/Augments).
function MarketPage.exchanged(id: string)
	if view == "augments" then
		AugmentsView.exchanged(id)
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
	if view == "augments" then
		AugmentsView.frame()
	end
	if clock ~= shownClock then
		shownClock = clock
		refs.clock.Text = `New stock in <font color="{Kit.hex(GOLD)}">{clock}</font>`
	end
end

return MarketPage
