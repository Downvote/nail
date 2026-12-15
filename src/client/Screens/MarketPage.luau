--!strict
-- The Market page, after its reference: standing straight on the blurred,
-- darkened scene (no box round it), the title with its gold rule, then two
-- views, by the pills under the title:
--   Potions: the market's six offers, three by two (Logic/Market: the same
--   in every server, new stock every Config.MARKET.rotation seconds, with a
--   clock to the next), each its flask, its tier, what it does, how many
--   are left to you and its price in coins. What you hold is on the Potions
--   page (Screens/PotionsPage).
--   Robux Shop: the starter packs (each bought once), the potion pack
--   packages, and on the right the game passes, your retry credits and
--   every pack's odds, shown before anything random is bought.
-- Your coins show at the top right (Controllers/Wallet). Every button only
-- asks (Actions); the server decides (Systems/Shop, Systems/Store).
--
-- Built in the reference's own pixels (1672 x 941), like the other pages.

local Players = game:GetService("Players")
local PolicyService = game:GetService("PolicyService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage.Shared
local Config = require(Shared.Config)
local Types = require(Shared.Types)
local Format = require(Shared.Logic.Format)
local Market = require(Shared.Logic.Market)
local Potions = require(Shared.Logic.Potions)

local Client = script.Parent.Parent
local UI = require(Client.UI)
local Forge = require(Client.Forge)
local Sounds = require(Client.Sounds)
local Actions = require(Client.Actions)
local Kit = require(script.Parent.Kit)

type Profile = Types.Profile
type Rect = Forge.Rect

local MarketPage = {}

local rect = Forge.rect
local CREAM, PEACH, MUTED, GOLD = Kit.CREAM, Kit.PEACH, Kit.MUTED, Kit.GOLD

local SHEET = rect(38, 30, 1635, 898)
local PLACE = rect(38, -17, 1635, 851)
local SIDE = rect(1036, 153, 1620, 880) -- the Robux Shop's right-hand column

-- the offers, three by two, each a flask with its words to the right
local OFFER_W, OFFER_H = 510, 300
local OFFERS: { Rect } = {}
for i = 1, Config.MARKET.slots do
	local column, row = (i - 1) % 3, (i - 1) // 3
	local x0, y0 = 58 + column * 524, 252 + row * 314
	OFFERS[i] = rect(x0, y0, x0 + OFFER_W, y0 + OFFER_H)
end

export type View = "potions" | "robux"
local view: View = "potions"

local profileNow: Profile? = nil
local refs: { [string]: any } = {}
local offerCards: { { [string]: any } } = {}
local shownOffers: { [number]: string } = {} -- slot -> the potion its card shows
local starterCards: { [string]: { [string]: any } } = {}
local packCards: { [string]: { [string]: any } } = {}
local passRows: { [string]: { [string]: any } } = {}
local shownRotation = -1
local shownClock = ""
local randomItemsBlocked = false -- PolicyService: no paid random items here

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

local function setView(id: View)
	if view == id then
		return
	end
	view = id
	Sounds.play("click", 1.4)
	styleViews()
	refs.potionsView.Visible = id == "potions"
	refs.robuxView.Visible = id == "robux"
	refs.clock.Visible = id == "potions"
	refs.clockIcon.Visible = id == "potions"
	if profileNow then
		MarketPage.refresh(profileNow)
	end
end

local function buildHeader(sheet: Frame)
	refs.titleIcon = Forge.refIcon("stall", SHEET, 70, 50, 150, 128, {
		Color = Color3.fromHex("#FFE3A8"),
		Accent = Color3.fromHex("#E8553F"),
		ZIndex = 3,
		Parent = sheet,
	})
	refs.title = Forge.display(
		Forge.box(SHEET, 176, 57, 494, 121, {
			Name = "Title",
			Text = "Market",
			TextColor3 = CREAM,
			ZIndex = 3,
			Parent = sheet,
		}),
		{ outline = 0, shadow = 3, shadowTransparency = 0.45 }
	)
	Kit.rule(sheet, SHEET, 60, 560, 140)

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
	refs.clockIcon = Kit.icon("clock", sheet, SHEET, 552, 167, 588, 203, PEACH)
	refs.clock = Kit.word(sheet, SHEET, 600, 166, 1012, 206, {
		Name = "Clock",
		Text = "",
		RichText = true,
		TextColor3 = CREAM,
		ZIndex = 4,
	}, 1.4)
end

---------------------------------------------------------------------------
-- Potions: the offers
---------------------------------------------------------------------------
-- Each offer stands on the scene as the reference's do: the flask in a
-- soft glow of its colour on the left; its tier, name and what it does on
-- the right, over a gold rule; under it how many are left and its price.
local function buildOffers(parent: Frame)
	Kit.fade(parent, SHEET, 60, 1610, 234)
	for slot, R in OFFERS do
		local body =
			Kit.box(parent, SHEET, R.x0, R.y0, R.x1, R.y1, { Name = `Offer{slot}`, ZIndex = 3 })
		local card: { [string]: any } = {}
		card.glow = Kit.glow(body, R, sub(R, -14, 26, 176, 216), CREAM, 0.45, 3)
		card.icon = Kit.potionIcon(body, R, sub(R, 14, 54, 148, 188), CREAM)
		card.tag, card.tagWord = Kit.tierTag(body, R, sub(R, 172, 30, 322, 68))
		card.name = Kit.word(body, R, R.x0 + 172, R.y0 + 76, R.x1 - 6, R.y0 + 118, {
			Name = "Name",
			Text = "",
			ZIndex = 4,
		}, 2)
		card.does = soft(body, R, sub(R, 172, 124, 504, 196), 23, {
			Name = "Does",
			Text = "",
			TextYAlignment = Enum.TextYAlignment.Top,
		})
		Kit.rule(body, R, R.x0 + 172, R.x1 - 4, R.y0 + 210)
		card.left = Kit.word(body, R, R.x0 + 172, R.y0 + 230, R.x0 + 300, R.y0 + 264, {
			Name = "Left",
			Text = "",
			TextColor3 = PEACH,
			ZIndex = 4,
		}, 1.2)
		local button, _, setEnabled = Kit.pill(
			body,
			R,
			sub(R, 310, 222, 500, 272),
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
		Forge.textIcon(
			button:FindFirstChild("Label") :: TextLabel,
			"coin",
			{ Color = Forge.ICON_GOLD }
		)
		offerCards[slot] = card
	end
end

local function fillOffers(profile: Profile, now: number)
	local rotation = Market.rotation(now)
	for slot, offer in Market.offers(rotation) do
		local card = offerCards[slot]
		local potion = Config.POTION_BY_ID[offer.potion]
		shownOffers[slot] = offer.potion
		if card and potion then
			Kit.paintTag(
				card.tag,
				card.tagWord,
				Config.POTION_TIERS[potion.tier].id,
				Kit.tierColor(potion.tier)
			)
			card.glow.BackgroundColor3 = Kit.kindColor(potion.kind)
			Forge.recolorIcon(card.icon, Kit.GLASS, Kit.kindColor(potion.kind))
			card.name.Text = Kit.shortName(potion)
			card.does.Text = Potions.describe(potion, profile.passes)
			local left = Market.left(profile, rotation, offer)
			card.left.Text = if left > 0 then `{left} left` else "Sold out"
			card.left.TextColor3 = if left > 0 then PEACH else MUTED
			local afford = profile.coins >= offer.price
			local can = left > 0 and afford
			card.buy.Text = if left > 0 then Format.number(offer.price) else "Sold out"
			Kit.restyle(card.buy, nil, if can then "yolk" else "beige")
			card.setBuy(can)
		end
	end
end

---------------------------------------------------------------------------
-- Robux: starter packs, pack packages, passes and the odds
---------------------------------------------------------------------------
local function starterText(def: Types.StarterPackDef): string
	local parts = { `{Format.grouped(def.coins)} coins` }
	local potions = {}
	for id in def.potions do
		table.insert(potions, id)
	end
	table.sort(potions)
	for _, id in potions do
		table.insert(parts, `{def.potions[id]} {Config.POTION_BY_ID[id].name}`)
	end
	for _, pack in Config.PACKS do
		local n = def.packs[pack.id]
		if n then
			table.insert(parts, `{n} {pack.name}s`)
		end
	end
	return table.concat(parts, " · ")
end

-- A pack's chance of a tier as a percentage: "60%", "0.9%", "–" for none.
local function pctText(p: number): string
	if p <= 0 then
		return "–"
	end
	local pct = p * 100
	return if pct >= 10 or pct == math.floor(pct)
		then string.format("%d%%", math.floor(pct + 0.5))
		else string.format("%.1f%%", pct)
end

-- Returns what the view's dark patch backs.
local function buildRobux(parent: Frame): { GuiObject }
	local backed: { GuiObject } = {}
	backed[1] = Kit.word(parent, SHEET, 64, 228, 600, 262, {
		Text = "Starter Packs · one of each per player",
		TextColor3 = MUTED,
		ZIndex = 4,
	}, 1.2)
	for i, def in Config.STARTER_PACKS do
		local x0 = 60 + (i - 1) * 484
		local R = rect(x0, 270, x0 + 468, 520)
		local holder, body = Kit.raised(parent, SHEET, R, 26, `Starter{def.id}`)
		table.insert(backed, holder)
		Kit.word(body, R, R.x0 + 22, R.y0 + 16, R.x1 - 22, R.y0 + 58, {
			Text = def.name,
			TextColor3 = GOLD,
			ZIndex = 4,
		}, 2)
		soft(body, R, sub(R, 22, 64, 446, 182), 22, {
			Text = starterText(def),
			TextColor3 = CREAM,
			TextYAlignment = Enum.TextYAlignment.Top,
		})
		local button, _, setEnabled = Kit.pill(
			body,
			R,
			sub(R, 262, 188, 446, 238),
			robux(def.robux),
			"green",
			function()
				Actions.buyRobux("starter", def.id)
			end,
			22
		)
		starterCards[def.id] = { button = button, setEnabled = setEnabled }
	end

	table.insert(
		backed,
		Kit.word(parent, SHEET, 64, 540, 600, 574, {
			Text = "Potion Packs · each opens to one random potion",
			TextColor3 = MUTED,
			ZIndex = 4,
		}, 1.2)
	)
	for i, def in Config.PACK_PRODUCTS do
		local pack = Config.PACK_BY_ID[def.pack]
		local tone = Color3.fromHex(pack.color)
		local x0 = 60 + (i - 1) * 193
		local R = rect(x0, 582, x0 + 180, 872)
		local holder, body = Kit.raised(parent, SHEET, R, 22, `Pack{def.id}`)
		table.insert(backed, holder)
		Kit.glow(body, R, sub(R, 40, 4, 140, 104), tone, 0.35, 3)
		Kit.icon("chest", body, R, R.x0 + 55, R.y0 + 18, R.x0 + 125, R.y0 + 88, tone)
		Kit.word(body, R, R.x0 + 8, R.y0 + 96, R.x1 - 8, R.y0 + 136, {
			Text = `×{def.count}`,
			TextColor3 = CREAM,
			TextXAlignment = Enum.TextXAlignment.Center,
			ZIndex = 4,
		}, 2)
		Kit.word(body, R, R.x0 + 8, R.y0 + 138, R.x1 - 8, R.y0 + 170, {
			Text = (string.gsub(pack.name, " Potion Pack$", "")),
			TextColor3 = tone,
			TextXAlignment = Enum.TextXAlignment.Center,
			ZIndex = 4,
		}, 1.6)
		local odds = Potions.packOdds(pack)
		soft(body, R, sub(R, 8, 174, 172, 220), 19, {
			Text = `Mythic {string.format("%g", odds[#odds] * 100)}%`,
			TextColor3 = Kit.tierColor(#odds),
			TextXAlignment = Enum.TextXAlignment.Center,
		})
		local button, _, setEnabled = Kit.pill(
			body,
			R,
			sub(R, 14, 228, 166, 276),
			robux(def.robux),
			"green",
			function()
				Actions.buyRobux("pack", def.id)
			end,
			20
		)
		packCards[def.id] = { button = button, setEnabled = setEnabled }
	end

	-- the right-hand column stands on the scene (no panel round it)
	local panel =
		Kit.box(parent, SHEET, SIDE.x0, SIDE.y0, SIDE.x1, SIDE.y1, { Name = "Passes", ZIndex = 2 })
	table.insert(backed, panel)
	Kit.word(panel, SIDE, 1066, 172, 1600, 214, {
		Text = "Game Passes",
		TextColor3 = CREAM,
		ZIndex = 4,
	}, 2)
	for i, def in Config.PASSES do
		local y0 = 226 + (i - 1) * 112
		local R = rect(1056, y0, 1600, y0 + 102)
		local _, row = Kit.raised(panel, SIDE, R, 20, `Pass{def.id}`)
		Kit.icon(def.icon, row, R, R.x0 + 16, R.y0 + 18, R.x0 + 82, R.y0 + 84, Forge.ICON_GOLD)
		Kit.word(row, R, R.x0 + 98, R.y0 + 10, R.x0 + 382, R.y0 + 46, {
			Text = def.name,
			TextColor3 = GOLD,
			ZIndex = 4,
		}, 1.6)
		soft(row, R, sub(R, 98, 48, 382, 96), 19, {
			Text = def.description,
			TextYAlignment = Enum.TextYAlignment.Top,
		})
		local button, _, setEnabled = Kit.pill(
			row,
			R,
			sub(R, 392, 24, 532, 78),
			robux(def.robux),
			"green",
			function()
				Actions.buyRobux("pass", def.id)
			end,
			20
		)
		passRows[def.id] = { button = button, setEnabled = setEnabled }
	end
	refs.retries = Kit.word(panel, SIDE, 1066, 682, 1600, 714, {
		Text = "",
		TextColor3 = PEACH,
		ZIndex = 4,
	}, 1.2)
	Kit.word(panel, SIDE, 1066, 722, 1600, 752, {
		Text = "Potion pack odds",
		TextColor3 = MUTED,
		ZIndex = 4,
	}, 1.2)
	-- a table: the tiers across, in their colours, a row for each pack
	local NAME_W, COL_W = 100, 73
	for t, tier in Config.POTION_TIERS do
		local x0 = 1066 + NAME_W + (t - 1) * COL_W
		soft(panel, SIDE, rect(x0, 756, x0 + COL_W, 780), 15, {
			Text = tier.id,
			TextColor3 = Kit.tierColor(t),
			TextWrapped = false,
			TextXAlignment = Enum.TextXAlignment.Center,
		})
	end
	for i, pack in Config.PACKS do
		local y0 = 784 + (i - 1) * 28
		soft(panel, SIDE, rect(1066, y0, 1066 + NAME_W, y0 + 26), 18, {
			Text = (string.gsub(pack.name, " Potion Pack$", "")),
			TextColor3 = Color3.fromHex(pack.color),
			TextWrapped = false,
		})
		for t, p in Potions.packOdds(pack) do
			local x0 = 1066 + NAME_W + (t - 1) * COL_W
			soft(panel, SIDE, rect(x0, y0, x0 + COL_W, y0 + 26), 18, {
				Text = pctText(p),
				TextColor3 = if p > 0 then CREAM else MUTED,
				TextWrapped = false,
				TextXAlignment = Enum.TextXAlignment.Center,
			})
		end
	end
	return backed
end

local function fillRobux(profile: Profile)
	for id, card in starterCards do
		local bought = profile.starters[id] == true
		local def = Config.STARTER_PACK_BY_ID[id]
		card.button.Text = if bought
			then "Bought"
			elseif randomItemsBlocked then "Unavailable"
			else robux(def.robux)
		local can = not bought and not randomItemsBlocked
		Kit.restyle(card.button, nil, if can then "green" else "beige")
		card.setEnabled(can)
	end
	for id, card in packCards do
		local def = Config.PACK_PRODUCT_BY_ID[id]
		card.button.Text = if randomItemsBlocked then "Unavailable" else robux(def.robux)
		Kit.restyle(card.button, nil, if randomItemsBlocked then "beige" else "green")
		card.setEnabled(not randomItemsBlocked)
	end
	for id, row in passRows do
		local owned = profile.passes[id] == true
		row.button.Text = if owned then "Owned" else robux(Config.PASS_BY_ID[id].robux)
		Kit.restyle(row.button, nil, if owned then "beige" else "green")
		row.setEnabled(not owned)
	end
	local credits = 0
	for _, n in profile.retries do
		credits += n
	end
	refs.retries.Text = `Retry credits: {credits} (a lost nail can come back)`
end

---------------------------------------------------------------------------
-- Building and refreshing
---------------------------------------------------------------------------
function MarketPage.build(root: Frame)
	local sheet = Kit.sheet(root, SHEET)
	buildHeader(sheet)
	-- soft dark patches behind the lettering, as the references paint them,
	-- each fitted to what it backs (the clock drops out on the Robux view)
	Kit.shadeFit(sheet, { refs.titleIcon, refs.title }, 0.7, 48)
	Kit.shadeFit(
		sheet,
		{ refs.views.potions.button, refs.views.robux.button, refs.clockIcon, refs.clock },
		0.6,
		24
	)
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
	buildOffers(refs.potionsView)
	local backed = buildRobux(refs.robuxView)
	-- the views' patches lie in the sheet, under everything on the page (a
	-- patch inside a view would draw over the view pills); each hides with
	-- its view
	for _, card in offerCards do
		Kit.shadeFit(
			sheet,
			{ card.icon, card.tag, card.name, card.does, card.left, card.buy },
			0.65,
			30
		)
	end
	Kit.shadeFit(sheet, backed, 0.6, 40)
	Kit.moveTo(sheet, PLACE)

	task.spawn(function()
		local ok, info = pcall(function()
			return PolicyService:GetPolicyInfoForPlayerAsync(Players.LocalPlayer)
		end)
		-- a failed look counts as restricted, as Roblox advises
		randomItemsBlocked = not ok or (info :: any).ArePaidRandomItemsRestricted == true
		if profileNow then
			fillRobux(profileNow)
		end
	end)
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
	end
	if clock ~= shownClock then
		shownClock = clock
		refs.clock.Text = `New stock in <font color="{Kit.hex(GOLD)}">{clock}</font>`
	end
end

return MarketPage
