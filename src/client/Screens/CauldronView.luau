--!strict
-- The Market's Cauldron view (request: "one that unlocks potion
-- crafting"): with the Cauldron bought, the brews bubbling in your
-- cauldrons along the top (each its bottle, its name and the time left,
-- or Ready) and a Collect button for the ready ones; under them a row
-- for every recipe (Logic/Brewing: two materials of the potion kind's
-- families and a fee in coins), what you can brew now first. With the
-- Dowsing Rod each row can be chosen for the Rod: its two ingredients
-- turn up twice as often at the bench. Without the Cauldron the view says
-- where to get it.
-- Every button only asks (Actions); the server decides (Systems/Upgrades).

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage.Shared
local Config = require(Shared.Config)
local Types = require(Shared.Types)
local Format = require(Shared.Logic.Format)
local Materials = require(Shared.Logic.Materials)
local Potions = require(Shared.Logic.Potions)
local Upgrades = require(Shared.Logic.Upgrades)
local Brewing = require(Shared.Logic.Brewing)

local Client = script.Parent.Parent
local UI = require(Client.UI)
local Forge = require(Client.Forge)
local Sounds = require(Client.Sounds)
local Motion = require(Client.Motion)
local Actions = require(Client.Actions)
local Flourish = require(Client.Flourish)
local Kit = require(script.Parent.Kit)

type Profile = Types.Profile
type RecipeDef = Types.RecipeDef
type Rect = Forge.Rect

local CauldronView = {}

local rect = Forge.rect
local CREAM, MUTED, GOLD = Kit.CREAM, Kit.MUTED, Kit.GOLD
local SHORT = Color3.fromHex("#FF8A7A")

local ROW = rect(0, 0, 1540, 112) -- a recipe
local SLOT = rect(0, 0, 360, 120) -- a cauldron along the top
local MAX_SLOTS = 3

local profileNow: Profile? = nil
local refs: { [string]: any } = {}
local slots: { { [string]: any } } = {}
local list: Kit.Grid
local shownSecond = -1
local openUpgrades: () -> () = function() end

local function materialLine(id: string, count: number, have: number): string
	local material = Config.MATERIAL_BY_ID[id]
	if not material then
		return ""
	end
	local tone = Kit.hex(if have >= count then GOLD else SHORT)
	local color = Materials.rarity(material).color
	return `<font color="{color}">{count} {material.name}</font> <font color="{tone}">{Format.grouped(
		math.min(have, count)
	)}/{count}</font>`
end

-- Recipes in the order the list shows them: what you can brew now first,
-- then the ones you hold an ingredient of, then the rest; by tier within.
local function keys(profile: Profile): { string }
	local perks = Upgrades.perks(profile)
	local ranked: { { id: string, rank: number, tier: number, at: number } } = {}
	for i, recipe in Brewing.recipes() do
		local potion = Config.POTION_BY_ID[recipe.potion]
		local why = Brewing.blocker(profile, recipe, perks)
		local some = false
		for _, ingredient in recipe.ingredients do
			if (profile.materials[ingredient.material] or 0) > 0 then
				some = true
			end
		end
		local rank = if why == nil or why == "slots" then 0 elseif some then 1 else 2
		table.insert(
			ranked,
			{ id = recipe.id, rank = rank, tier = potion and potion.tier or 0, at = i }
		)
	end
	table.sort(ranked, function(a, b)
		if a.rank ~= b.rank then
			return a.rank < b.rank
		end
		if a.tier ~= b.tier then
			return a.tier < b.tier
		end
		return a.at < b.at
	end)
	local out = {}
	for _, r in ranked do
		table.insert(out, r.id)
	end
	return out
end

---------------------------------------------------------------------------
-- A recipe row
---------------------------------------------------------------------------
local function makeRow(scroll: ScrollingFrame, index: number): Kit.Card
	local holder = UI.new("Frame", {
		Name = `Recipe{index}`,
		BackgroundTransparency = 1,
		Visible = false,
		ZIndex = 2,
		Parent = scroll,
	}) :: Frame
	local glow = Kit.glow(holder, ROW, rect(26, 2, 130, 110), CREAM, 0.3, 3)
	local icon = Kit.potionIcon(holder, ROW, rect(34, 2, 122, 110))
	local name = Kit.word(holder, ROW, 146, 10, 650, 50, {
		Name = "Name",
		Text = "",
		RichText = true,
		ZIndex = 4,
	}, 1.8)
	local does = Kit.soft(holder, ROW, rect(146, 54, 650, 108), 20, {
		Name = "Does",
		Text = "",
		RichText = true,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextYAlignment = Enum.TextYAlignment.Top,
	})
	local needs = Kit.soft(holder, ROW, rect(670, 12, 1090, 104), 21, {
		Name = "Needs",
		Text = "",
		RichText = true,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextYAlignment = Enum.TextYAlignment.Center,
	})
	Forge.refIcon("coin", ROW, 1104, 16, 1136, 48, { Name = "Coin", ZIndex = 4, Parent = holder })
	local price = Kit.word(holder, ROW, 1144, 14, 1300, 50, {
		Name = "Price",
		Text = "",
		RichText = true,
		ZIndex = 4,
	}, 1.6)
	Kit.fade(holder, ROW, 10, 1530, 111, 2)
	local card: Kit.Card
	local function recipeOf(): RecipeDef?
		local id = card.index and list.keys[card.index]
		return if id then Brewing.recipe(id) else nil
	end
	local dowse, _, setDowse = Kit.pill(
		holder,
		ROW,
		rect(1104, 60, 1296, 104),
		"Dowse",
		"chip",
		function()
			local recipe = recipeOf()
			local profile = profileNow
			if recipe and profile then
				Sounds.play("click")
				local chosen = profile.options and profile.options.dowse == recipe.id
				Actions.setOption("dowse", if chosen then "" else recipe.id)
			end
		end,
		18
	)
	local button, _, setEnabled = Kit.pill(
		holder,
		ROW,
		rect(1316, 26, 1516, 86),
		"Brew",
		"yolk",
		function()
			local recipe = recipeOf()
			local profile = profileNow
			if
				recipe
				and profile
				and Brewing.blocker(profile, recipe, Upgrades.perks(profile)) == nil
			then
				Sounds.play("clink")
				Flourish.bubbles(Flourish.point(icon, 0.5, 0.3), Kit.kindColor(card.kind or ""))
				Actions.startBrew(recipe.id)
			end
		end,
		22
	)
	Motion.row(holder, nil, { icon = icon })
	card = {
		holder = holder,
		glow = glow,
		icon = icon,
		name = name,
		does = does,
		needs = needs,
		price = price,
		dowse = dowse,
		setDowse = setDowse,
		button = button,
		setEnabled = setEnabled,
	}
	return card
end

local function fillRow(card: Kit.Card, key: string)
	local profile = profileNow
	local recipe = Brewing.recipe(key)
	local potion = recipe and Config.POTION_BY_ID[recipe.potion]
	if not profile or not recipe or not potion then
		return
	end
	local perks = Upgrades.perks(profile)
	card.kind = potion.kind
	Kit.potionKind(card.icon, potion.kind)
	card.glow.BackgroundColor3 = Kit.kindColor(potion.kind)
	local clock = Potions.clock(Brewing.seconds(recipe, perks))
	card.name.Text = `{Kit.shortName(potion)}  <font color="{Kit.hex(MUTED)}">· {clock}</font>`
	card.name.TextColor3 = Kit.tierColor(potion.tier)
	card.does.Text = Potions.describe(potion, profile.passes)
	local lines = {}
	for _, ingredient in recipe.ingredients do
		table.insert(
			lines,
			materialLine(
				ingredient.material,
				ingredient.count,
				profile.materials[ingredient.material] or 0
			)
		)
	end
	card.needs.Text = table.concat(lines, "\n")
	local coinsHex = Kit.hex(if profile.coins >= recipe.coins then GOLD else SHORT)
	card.price.Text = `<font color="{coinsHex}">{Format.grouped(recipe.coins)}</font>`
	-- the Dowsing Rod's choice
	local dowse: TextButton = card.dowse
	dowse.Visible = perks.dowsing
	local chosen = profile.options and profile.options.dowse == recipe.id
	dowse.Text = if chosen then "Dowsing" else "Dowse"
	Kit.restyle(dowse, nil, if chosen then "yolk" else "chip")
	local why = Brewing.blocker(profile, recipe, perks)
	local button: TextButton = card.button
	button.Text = if why == "slots" then "Busy" else "Brew"
	Kit.restyle(button, nil, if why == nil then "yolk" else "beige")
	card.setEnabled(why == nil)
end

---------------------------------------------------------------------------
-- The cauldrons along the top
---------------------------------------------------------------------------
local function makeSlot(parent: Frame, sheet: Rect, box: Rect, i: number)
	local holder = Kit.box(parent, sheet, box.x0, box.y0, box.x1, box.y1, {
		Name = `Cauldron{i}`,
		ZIndex = 3,
	})
	Forge.shade(holder, 0.18, 0.5, 0.55)
	local icon = Kit.potionIcon(holder, SLOT, rect(10, 8, 104, 112))
	local name =
		Kit.word(holder, SLOT, 116, 16, 350, 58, { Name = "Name", Text = "", ZIndex = 4 }, 1.6)
	local status = Kit.soft(holder, SLOT, rect(116, 62, 350, 106), 22, {
		Name = "Status",
		Text = "",
		RichText = true,
		TextXAlignment = Enum.TextXAlignment.Left,
	})
	slots[i] = { holder = holder, icon = icon, name = name, status = status }
end

local function fillSlots(profile: Profile, now: number)
	local perks = Upgrades.perks(profile)
	local owned = perks.brewing
	local count = if owned then math.min(perks.brewSlots, MAX_SLOTS) else 0
	local ready = 0
	for i, slot in slots do
		local brew = profile.brews[i]
		slot.holder.Visible = i <= count
		if i <= count then
			local recipe = brew and Brewing.recipe(brew.recipe)
			local potion = recipe and Config.POTION_BY_ID[recipe.potion]
			slot.icon.Visible = potion ~= nil
			if brew and potion then
				Kit.potionKind(slot.icon, potion.kind)
				slot.name.Text = Kit.shortName(potion)
				slot.name.TextColor3 = Kit.tierColor(potion.tier)
				if brew.ends <= now then
					ready += 1
					slot.status.Text = `<font color="{Kit.hex(GOLD)}">Ready</font>`
				else
					slot.status.Text = `Brewing · {Potions.clock(brew.ends - now)}`
				end
			else
				slot.name.Text = "Empty"
				slot.name.TextColor3 = MUTED
				slot.status.Text = "Pick a recipe below."
			end
		end
	end
	refs.collect.Visible = owned
	Kit.restyle(refs.collect, nil, if ready > 0 then "yolk" else "beige")
	refs.setCollect(ready > 0)
	refs.collect.Text = if ready > 0 then `Collect {ready}` else "Collect"
	refs.locked.Visible = not owned
	refs.list.Visible = owned
	-- the Dowsing Rod's line
	local dowse = refs.dowse :: TextLabel
	dowse.Visible = owned and perks.dowsing
	if perks.dowsing then
		local id = profile.options and profile.options.dowse
		local recipe = id and Brewing.recipe(id)
		if recipe then
			local names = {}
			for _, ingredient in recipe.ingredients do
				local material = Config.MATERIAL_BY_ID[ingredient.material]
				if material then
					table.insert(names, material.name)
				end
			end
			dowse.Text =
				`Dowsing Rod: <font color="{Kit.hex(GOLD)}">{table.concat(names, " and ")}</font> turn up twice as often at the bench.`
		else
			dowse.Text =
				"Dowsing Rod: press Dowse on a recipe to find its ingredients twice as often."
		end
	end
end

---------------------------------------------------------------------------
-- Building and refreshing
---------------------------------------------------------------------------
-- Builds the view in `parent` (the Market's sheet, `sheet` its pixels),
-- filling `at` there. `upgrades` opens the Upgrades view.
function CauldronView.build(parent: Frame, sheet: Rect, at: Rect, upgrades: () -> ())
	openUpgrades = upgrades
	local w = at.x1 - at.x0
	local function y(f: number): number
		return at.y0 + (at.y1 - at.y0) * f
	end
	-- the cauldrons: three boxes along the top, Collect at their right
	for i = 1, MAX_SLOTS do
		local x0 = at.x0 + w * (0.01 + (i - 1) * 0.245)
		makeSlot(parent, sheet, rect(x0, y(0), x0 + w * 0.23, y(0.16)), i)
	end
	local collectAt = rect(at.x0 + w * 0.79, y(0.035), at.x0 + w * 0.985, y(0.125))
	local collect, _, setCollect = Kit.pill(parent, sheet, collectAt, "Collect", "yolk", function()
		local profile = profileNow
		if profile and Brewing.ready(profile, Workspace:GetServerTimeNow()) > 0 then
			Sounds.play("clink")
			Actions.collectBrews()
		end
	end, 22)
	refs.collect, refs.setCollect = collect, setCollect
	refs.dowse = Kit.soft(parent, sheet, rect(at.x0 + w * 0.01, y(0.175), at.x1, y(0.235)), 22, {
		Name = "Dowse",
		Text = "",
		RichText = true,
		TextXAlignment = Enum.TextXAlignment.Left,
	})
	local listAt = rect(at.x0, y(0.25), at.x1, at.y1)
	local width = listAt.x1 - listAt.x0 - 12
	list = Kit.grid(parent, sheet, listAt, {
		columns = 1,
		cardW = width,
		cardH = width * (ROW.y1 - ROW.y0) / (ROW.x1 - ROW.x0),
		gapX = 0,
		gapY = 0,
		top = 0,
		make = makeRow,
		fill = fillRow,
	})
	refs.list = list.scroll
	-- without the Cauldron: where to get it
	local lockedAt = rect(at.x0 + w * 0.15, y(0.3), at.x1 - w * 0.15, y(0.62))
	local locked = Kit.box(parent, sheet, lockedAt.x0, lockedAt.y0, lockedAt.x1, lockedAt.y1, {
		Name = "Locked",
		ZIndex = 3,
	})
	refs.locked = locked
	local L = rect(0, 0, 1000, 220)
	Kit.soft(locked, L, rect(0, 0, 1000, 120), 28, {
		Text = "Build the Cauldron in Upgrades to brew potions from your materials.",
		TextColor3 = CREAM,
		TextXAlignment = Enum.TextXAlignment.Center,
	})
	Kit.pill(locked, L, rect(350, 140, 650, 210), "See Upgrades", "yolk", function()
		openUpgrades()
	end, 22)
end

function CauldronView.refresh(profile: Profile)
	profileNow = profile
	list.keys = keys(profile)
	Kit.layout(list)
	fillSlots(profile, Workspace:GetServerTimeNow())
end

function CauldronView.opened()
	list.scroll.CanvasPosition = Vector2.zero
end

-- Every frame while the view shows: the brews' clocks once a second.
function CauldronView.frame()
	local profile = profileNow
	if not profile then
		return
	end
	local now = Workspace:GetServerTimeNow()
	local second = math.floor(now)
	if second ~= shownSecond then
		shownSecond = second
		fillSlots(profile, now)
	end
end

-- Finished brews were just bottled: the cauldrons ring in their colours.
function CauldronView.bottled(potions: { [string]: number })
	Sounds.play("chime")
	for id in potions do
		local potion = Config.POTION_BY_ID[id]
		if potion then
			for _, slot in slots do
				if slot.holder.Visible then
					Flourish.ring(slot.holder, Kit.kindColor(potion.kind), 18)
				end
			end
			break
		end
	end
end

return CauldronView
