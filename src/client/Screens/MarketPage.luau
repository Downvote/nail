--!strict
-- The Market page, on the Materials page's sheet. Two views, by the pills
-- under the title:
--   Potions: the market's six offers (Logic/Market: the same in every
--   server, new stock every Config.MARKET.rotation seconds, with a clock to
--   the next), each with its tier, what it does, how many are left to you
--   and its price in coins; on the right the potions and packs you hold,
--   to drink or open.
--   Robux Shop: the starter packs (each bought once), the potion pack
--   packages, and on the right the game passes, your retry credits and
--   every pack's odds, shown before anything random is bought.
-- Every button only asks (Actions); the server decides (Systems/Shop,
-- Systems/Store).
--
-- Built in the reference's own pixels (1672 x 941), like the other pages.

local Players = game:GetService("Players")
local PolicyService = game:GetService("PolicyService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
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
type PotionDef = Types.PotionDef
type Rect = Forge.Rect

local MarketPage = {}

local rect = Forge.rect
local CREAM, PEACH, MUTED, GOLD = Kit.CREAM, Kit.PEACH, Kit.MUTED, Kit.GOLD

local SHEET = rect(38, 30, 1635, 898)
local PLACE = rect(38, -17, 1635, 851)
local SIDE = rect(1036, 153, 1620, 880) -- the right-hand panel
local ROW = rect(0, 0, 540, 86) -- a row of the potions held

-- the offers, three by two
local OFFERS: { Rect } = {}
for i = 1, Config.MARKET.slots do
	local column, row = (i - 1) % 3, (i - 1) // 3
	local x0, y0 = 60 + column * 323, 226 + row * 336
	OFFERS[i] = rect(x0, y0, x0 + 306, y0 + 322)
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
local held: Kit.Grid
local shownRotation = -1
local shownClock = ""
local randomItemsBlocked = false -- PolicyService: no paid random items here

-- A box inside another, in the other's own pixels.
local function sub(r: Rect, x0: number, y0: number, x1: number, y1: number): Rect
	return rect(r.x0 + x0, r.y0 + y0, r.x0 + x1, r.y0 + y1)
end

local function tierColor(tier: number): Color3
	return Color3.fromHex(Config.POTION_TIERS[tier].color)
end

local function kindColor(kind: string): Color3
	local def = Config.POTION_KIND_BY_ID[kind]
	return if def then Color3.fromHex(def.color) else CREAM
end

-- "Luck Potion" (the tier shows apart)
local function shortName(potion: PotionDef): string
	local kind = Config.POTION_KIND_BY_ID[potion.kind]
	return `{if kind then kind.name else potion.kind} Potion`
end

local function potionIcon(parent: GuiObject, r: Rect, at: Rect, accent: Color3): Frame
	return Forge.refIcon("potion", r, at.x0, at.y0, at.x1, at.y1, {
		Color = Color3.fromHex("#F4E9F0"),
		Accent = accent,
		ZIndex = 4,
		Parent = parent,
	})
end

local function soft(
	parent: GuiObject,
	r: Rect,
	at: Rect,
	size: number,
	props: { [string]: any }
): TextLabel
	props.FontFace = Forge.Fonts.soft
	props.TextWrapped = true
	props.TextColor3 = props.TextColor3 or PEACH
	props.ZIndex = props.ZIndex or 4
	local label = Kit.word(parent, r, at.x0, at.y0, at.x1, at.y1, props, 0)
	Forge.textSize(label, size)
	return label
end

local function robux(n: number): string
	return `R$ {Format.grouped(n)}`
end

---------------------------------------------------------------------------
-- The header and the view pills
---------------------------------------------------------------------------
local function styleViews()
	for id, pill in refs.views do
		Kit.restyle(pill.button, pill.glyph, if id == view then "yolk" else "chip")
	end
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
	if profileNow then
		MarketPage.refresh(profileNow)
	end
end

local function buildHeader(sheet: Frame)
	Forge.refIcon("potion", SHEET, 70, 50, 150, 128, {
		Color = Color3.fromHex("#FFF3E8"),
		Accent = Color3.fromHex("#C77DFF"),
		ZIndex = 3,
		Parent = sheet,
	})
	Forge.display(
		Forge.box(SHEET, 176, 57, 494, 121, {
			Name = "Title",
			Text = "Market",
			TextColor3 = CREAM,
			ZIndex = 3,
			Parent = sheet,
		}),
		{ outline = 0, shadow = 3, shadowTransparency = 0.45 }
	)
	Kit.line(sheet, SHEET, 560, 92, 1260, 94)

	-- your coins: a dark pill with a peach rim
	local coinsRect = rect(1290, 64, 1598, 126)
	local coins = Forge.inset(
		Forge.box(SHEET, coinsRect.x0, coinsRect.y0, coinsRect.x1, coinsRect.y1, {
			Name = "Coins",
			BackgroundColor3 = Color3.new(1, 1, 1),
			ZIndex = 3,
			Parent = sheet,
		}),
		Color3.new(1, 1, 1),
		Color3.fromHex("#8F5E50"),
		31,
		2
	)
	UI.new("UIGradient", {
		Color = ColorSequence.new(Color3.fromHex("#33201B"), Color3.fromHex("#2A1714")),
		Rotation = 90,
		Parent = coins,
	})
	Kit.icon("coin", coins, coinsRect, 1312, 72, 1358, 118, Forge.ICON_GOLD)
	refs.coins = Kit.word(coins, coinsRect, 1370, 76, 1582, 114, {
		Name = "Count",
		Text = "0",
		TextColor3 = GOLD,
		ZIndex = 4,
	}, 1.6)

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
	styleViews()
	refs.clock = Kit.word(sheet, SHEET, 548, 166, 1012, 206, {
		Name = "Clock",
		Text = "",
		TextColor3 = PEACH,
		ZIndex = 4,
	}, 1.4)
end

---------------------------------------------------------------------------
-- Potions: the offers
---------------------------------------------------------------------------
local function buildOffers(parent: Frame)
	for slot, R in OFFERS do
		local _, body, rim = Kit.raised(parent, SHEET, R, 26, `Offer{slot}`)
		local card: { [string]: any } = { rim = rim }
		card.tier = Kit.word(body, R, R.x0 + 16, R.y0 + 12, R.x1 - 16, R.y0 + 44, {
			Name = "Tier",
			Text = "",
			TextXAlignment = Enum.TextXAlignment.Center,
			ZIndex = 4,
		}, 1.6)
		card.glow = Kit.glow(body, R, sub(R, 78, 40, 228, 190), CREAM, 0.45, 3)
		card.icon = potionIcon(body, R, sub(R, 103, 58, 203, 158), CREAM)
		card.name = Kit.word(body, R, R.x0 + 12, R.y0 + 164, R.x1 - 12, R.y0 + 200, {
			Name = "Name",
			Text = "",
			TextXAlignment = Enum.TextXAlignment.Center,
			ZIndex = 4,
		}, 1.8)
		card.does = soft(body, R, sub(R, 18, 202, 288, 258), 21, {
			Name = "Does",
			Text = "",
			TextXAlignment = Enum.TextXAlignment.Center,
			TextYAlignment = Enum.TextYAlignment.Top,
		})
		card.left = Kit.word(body, R, R.x0 + 18, R.y0 + 272, R.x0 + 128, R.y0 + 304, {
			Name = "Left",
			Text = "",
			TextColor3 = MUTED,
			ZIndex = 4,
		}, 1.2)
		local button, _, setEnabled = Kit.pill(
			body,
			R,
			sub(R, 132, 264, 292, 310),
			"0",
			"yolk",
			function()
				local shown = shownOffers[slot]
				if shown then
					Actions.buyPotion(slot, shown)
				end
			end,
			22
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
			local tone = tierColor(potion.tier)
			card.tier.Text = Config.POTION_TIERS[potion.tier].id
			card.tier.TextColor3 = tone
			card.glow.BackgroundColor3 = kindColor(potion.kind)
			Forge.recolorIcon(card.icon, Color3.fromHex("#F4E9F0"), kindColor(potion.kind))
			card.name.Text = shortName(potion)
			card.does.Text = Potions.describe(potion, profile.passes)
			local left = Market.left(profile, rotation, offer)
			card.left.Text = if left > 0 then `{left} left` else "Sold out"
			local afford = profile.coins >= offer.price
			local can = left > 0 and afford
			card.buy.Text = if left > 0 then Format.number(offer.price) else "Sold out"
			Kit.restyle(card.buy, nil, if can then "yolk" else "beige")
			card.setBuy(can)
			card.rim.Color = if potion.tier >= 5 then tone else Color3.new(1, 1, 1)
			local gradient = (card.rim :: UIStroke):FindFirstChildOfClass("UIGradient")
			if gradient then
				gradient.Enabled = potion.tier < 5
			end
		end
	end
end

---------------------------------------------------------------------------
-- Potions: what you hold
---------------------------------------------------------------------------
local function makeRow(scroll: ScrollingFrame, index: number): Kit.Card
	local holder = UI.new("Frame", {
		Name = `Row{index}`,
		BackgroundTransparency = 1,
		Visible = false,
		ZIndex = 2,
		Parent = scroll,
	}) :: Frame
	local body = Kit.raise(holder, 20)
	local glow = Kit.glow(body, ROW, rect(2, -6, 86, 92), CREAM, 0.35, 3)
	local icon = potionIcon(body, ROW, rect(14, 13, 74, 73), CREAM)
	local chest = Kit.icon("chest", body, ROW, 14, 13, 74, 73)
	local name = Kit.word(body, ROW, 88, 10, 402, 44, { Name = "Name", Text = "", ZIndex = 4 }, 1.6)
	local info = soft(body, ROW, rect(88, 46, 402, 76), 20, {
		Name = "Info",
		Text = "",
		TextWrapped = false,
	})
	local card: Kit.Card
	local button, _, setEnabled = Kit.pill(
		body,
		ROW,
		rect(410, 16, 528, 70),
		"Use",
		"yolk",
		function()
			local key = card.index and held.keys[card.index]
			if not key then
				return
			end
			local kind, id = string.match(key, "^(%a+):(.+)$")
			if kind == "potion" and id then
				Actions.drinkPotion(id)
			elseif kind == "pack" and id then
				Actions.openPack(id)
			end
		end,
		22
	)
	card = {
		holder = holder,
		glow = glow,
		icon = icon,
		chest = chest,
		name = name,
		info = info,
		button = button,
		setEnabled = setEnabled,
	}
	return card
end

local function fillRow(card: Kit.Card, key: string)
	local profile = profileNow
	if not profile then
		return
	end
	local now = Workspace:GetServerTimeNow()
	local kind, id = string.match(key, "^(%a+):(.+)$")
	if kind == "pack" and id then
		local pack = Config.PACK_BY_ID[id]
		local tone = Color3.fromHex(pack.color)
		card.icon.Visible = false
		card.chest.Visible = true
		Forge.recolorIcon(card.chest, tone)
		card.glow.BackgroundColor3 = tone
		card.name.Text = pack.name
		card.name.TextColor3 = tone
		card.info.Text = `×{profile.packs[id] or 0} · a random potion`
		card.button.Text = "Open"
		Kit.restyle(card.button, nil, "yolk")
		card.setEnabled(true)
		return
	end
	local potion = id and Config.POTION_BY_ID[id]
	if not potion then
		return
	end
	card.icon.Visible = true
	card.chest.Visible = false
	Forge.recolorIcon(card.icon, Color3.fromHex("#F4E9F0"), kindColor(potion.kind))
	card.glow.BackgroundColor3 = kindColor(potion.kind)
	card.name.Text = potion.name
	card.name.TextColor3 = tierColor(potion.tier)
	local count = profile.potions[potion.id] or 0
	local working = Potions.working(profile.active, potion.kind, now)
	local usable = true
	-- potions that work at once are always usable (the server says if one
	-- can't be drunk now); a timed one shows how its kind is going
	local note = Potions.brief(potion, profile.passes)
	if not Potions.atOnce(potion) and working then
		if working.tier > potion.tier then
			note = "a stronger one is working"
			usable = false
		else
			note = `working · {Potions.clock(working.ends - now)}`
		end
	end
	card.info.Text = `×{count} · {note}`
	card.button.Text = "Use"
	Kit.restyle(card.button, nil, if usable then "yolk" else "beige")
	card.setEnabled(usable)
end

-- The keys of what you hold: potions, strongest first, then packs.
local function heldKeys(profile: Profile): { string }
	local potions: { PotionDef } = {}
	for id, n in profile.potions do
		local potion = Config.POTION_BY_ID[id]
		if potion and n > 0 then
			table.insert(potions, potion)
		end
	end
	table.sort(potions, function(a, b)
		if a.tier ~= b.tier then
			return a.tier > b.tier
		end
		return a.id < b.id
	end)
	local keys: { string } = {}
	for _, potion in potions do
		table.insert(keys, `potion:{potion.id}`)
	end
	for _, pack in Config.PACKS do
		if (profile.packs[pack.id] or 0) > 0 then
			table.insert(keys, `pack:{pack.id}`)
		end
	end
	return keys
end

local function buildHeld(parent: Frame)
	local _, panel = Kit.raised(parent, SHEET, SIDE, 34, "Held", Kit.PANEL)
	Kit.word(panel, SIDE, 1066, 172, 1600, 214, {
		Name = "Heading",
		Text = "Your Potions",
		TextColor3 = CREAM,
		ZIndex = 4,
	}, 2)
	held = Kit.grid(panel, SIDE, rect(1050, 226, 1606, 866), {
		columns = 1,
		cardW = ROW.x1,
		cardH = ROW.y1,
		gapX = 0,
		gapY = 10,
		top = 4,
		make = makeRow,
		fill = fillRow,
	})
	refs.heldEmpty = soft(panel, SIDE, rect(1080, 420, 1580, 560), 26, {
		Name = "Empty",
		Text = "No potions yet. Buy them from the market, or open potion packs.",
		TextColor3 = MUTED,
		TextXAlignment = Enum.TextXAlignment.Center,
		Visible = false,
	})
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

local function buildRobux(parent: Frame)
	Kit.word(parent, SHEET, 64, 228, 600, 262, {
		Text = "Starter Packs · one of each per player",
		TextColor3 = MUTED,
		ZIndex = 4,
	}, 1.2)
	for i, def in Config.STARTER_PACKS do
		local x0 = 60 + (i - 1) * 484
		local R = rect(x0, 270, x0 + 468, 520)
		local _, body = Kit.raised(parent, SHEET, R, 26, `Starter{def.id}`)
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

	Kit.word(parent, SHEET, 64, 540, 600, 574, {
		Text = "Potion Packs · each opens to one random potion",
		TextColor3 = MUTED,
		ZIndex = 4,
	}, 1.2)
	for i, def in Config.PACK_PRODUCTS do
		local pack = Config.PACK_BY_ID[def.pack]
		local tone = Color3.fromHex(pack.color)
		local x0 = 60 + (i - 1) * 193
		local R = rect(x0, 582, x0 + 180, 872)
		local _, body = Kit.raised(parent, SHEET, R, 22, `Pack{def.id}`)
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
			TextColor3 = tierColor(#odds),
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

	local _, panel = Kit.raised(parent, SHEET, SIDE, 34, "Passes", Kit.PANEL)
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
			TextColor3 = tierColor(t),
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
-- A pack opening
---------------------------------------------------------------------------
local revealToken = 0

local function buildReveal(sheet: Frame)
	local R = rect(560, 330, 1112, 620)
	local holder, body = Kit.raised(sheet, SHEET, R, 30, "Reveal", Kit.PANEL)
	holder.ZIndex = 40 -- over everything else on the sheet
	refs.reveal = holder
	refs.revealScale = UI.new("UIScale", { Parent = holder })
	refs.revealGlow = Kit.glow(body, R, sub(R, 176, 10, 376, 190), CREAM, 0.5, 42)
	refs.revealIcon = potionIcon(body, R, sub(R, 216, 40, 336, 160), CREAM)
	refs.revealTier = Kit.word(body, R, R.x0 + 20, R.y0 + 170, R.x1 - 20, R.y0 + 206, {
		Text = "",
		TextXAlignment = Enum.TextXAlignment.Center,
		ZIndex = 44,
	}, 1.6)
	refs.revealName = Kit.word(body, R, R.x0 + 20, R.y0 + 208, R.x1 - 20, R.y0 + 256, {
		Text = "",
		TextXAlignment = Enum.TextXAlignment.Center,
		ZIndex = 44,
	}, 2)
	holder.Visible = false
	Kit.hit(body, function()
		holder.Visible = false
	end).ZIndex = 60
end

local function reveal(potionId: string)
	local potion = Config.POTION_BY_ID[potionId]
	if not potion then
		return
	end
	revealToken += 1
	local mine = revealToken
	local tone = tierColor(potion.tier)
	refs.revealGlow.BackgroundColor3 = kindColor(potion.kind)
	Forge.recolorIcon(refs.revealIcon, Color3.fromHex("#F4E9F0"), kindColor(potion.kind))
	refs.revealTier.Text = Config.POTION_TIERS[potion.tier].id
	refs.revealTier.TextColor3 = tone
	refs.revealName.Text = shortName(potion)
	refs.revealName.TextColor3 = CREAM
	refs.reveal.Visible = true
	refs.revealScale.Scale = 0.6
	TweenService:Create(refs.revealScale, UI.Tweens.pop, { Scale = 1 }):Play()
	Sounds.play(if potion.tier >= 5 then "reward" else "coin", 1)
	task.delay(2.6, function()
		if revealToken == mine then
			refs.reveal.Visible = false
		end
	end)
end

---------------------------------------------------------------------------
-- Building and refreshing
---------------------------------------------------------------------------
function MarketPage.build(root: Frame)
	local sheet = Kit.sheet(root, SHEET, "materials")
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
	buildOffers(refs.potionsView)
	buildHeld(refs.potionsView)
	buildRobux(refs.robuxView)
	buildReveal(sheet)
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
	refs.coins.Text = Format.number(profile.coins)
	local now = Workspace:GetServerTimeNow()
	shownRotation = Market.rotation(now)
	if view == "potions" then
		fillOffers(profile, now)
		held.keys = heldKeys(profile)
		refs.heldEmpty.Visible = #held.keys == 0
		Kit.layout(held)
	else
		fillRobux(profile)
	end
end

-- The page opens.
function MarketPage.opened()
	held.scroll.CanvasPosition = Vector2.zero
end

-- A pack was opened: show what came out.
function MarketPage.packOpened(potionId: string)
	if refs.reveal then
		reveal(potionId)
	end
end

-- Every frame while the page shows: the clock to new stock, and new stock
-- when it comes; the timers of potions working tick down once a second.
function MarketPage.frame(root: Frame)
	if not root.Visible or not profileNow then
		return
	end
	local now = Workspace:GetServerTimeNow()
	local rotation = Market.rotation(now)
	local clock = Potions.clock(Market.endsAt(rotation) - now)
	if rotation ~= shownRotation then
		MarketPage.refresh(profileNow)
	elseif clock ~= shownClock and view == "potions" then
		Kit.layout(held) -- the working potions' clocks
	end
	if clock ~= shownClock then
		shownClock = clock
		refs.clock.Text = `New stock in {clock}`
	end
end

return MarketPage
