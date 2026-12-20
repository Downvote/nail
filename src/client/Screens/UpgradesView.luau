--!strict
-- The Market's Upgrades view (request: "in market, make an upgrades tab.
-- this tab allows you to buy permanent upgrades in your workshop"): a
-- row for every workshop upgrade (Config.UPGRADES), the ones still to buy
-- first, by stage, then the ones you have. A row shows its icon, its name
-- and stage, what it does, its price (coins, and lots of materials with
-- how many of each you have) and a button: Buy, or once bought the switch
-- or choice it gives (the Chute and the Lens on or off, a shrine's forge
-- shown or not, the Dowsing Rod's recipe on the Cauldron view).
-- Every button only asks (Actions); the server decides (Systems/Upgrades).

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Shared
local Config = require(Shared.Config)
local Types = require(Shared.Types)
local Format = require(Shared.Logic.Format)
local Upgrades = require(Shared.Logic.Upgrades)

local Client = script.Parent.Parent
local UI = require(Client.UI)
local Forge = require(Client.Forge)
local Sounds = require(Client.Sounds)
local Motion = require(Client.Motion)
local Actions = require(Client.Actions)
local Flourish = require(Client.Flourish)
local Kit = require(script.Parent.Kit)

type Profile = Types.Profile
type UpgradeDef = Types.UpgradeDef
type Rect = Forge.Rect

local UpgradesView = {}

local rect = Forge.rect
local CREAM, MUTED, GOLD = Kit.CREAM, Kit.MUTED, Kit.GOLD
local SHORT = Color3.fromHex("#FF8A7A") -- what you don't have enough of yet

-- a row, in its own pixels (the grid scales it to its width)
local ROW = rect(0, 0, 1540, 136)

local profileNow: Profile? = nil
local grid: Kit.Grid
local refs: { [string]: any } = {}
local openCauldron: () -> () = function() end

-- The icon an upgrade goes by: what it does.
local function iconOf(def: UpgradeDef): string
	local e = def.effect
	if def.theme then
		return "clover"
	elseif e.oneBlow then
		return "impact"
	elseif e.quickSwap then
		return "next"
	elseif e.offlineCoins then
		return "chest"
	elseif e.offlineMaterials then
		return "cubes"
	elseif e.brewing or e.brewSlots then
		return "potion"
	elseif e.brewSpeed or e.offlineRate then
		return "bolt"
	elseif e.offlineHours or e.potionMinutes then
		return "clock"
	elseif e.dowsing then
		return "target"
	elseif e.discount then
		return "stall"
	elseif e.pity then
		return "shield"
	elseif e.spins then
		return "wheel"
	elseif e.twin then
		return "layers"
	elseif e.autoSocket then
		return "search"
	elseif e.luck then
		return "crown"
	end
	return "coin"
end

local function title(s: string): string
	return (string.gsub(s, "^%l", string.upper))
end

-- "12 Common Stone" (any family: "10 Uncommon"), "or rarer" being the rule
local function lotName(lot: Types.UpgradeLot): string
	local family = if lot.family then " " .. title(lot.family) else ""
	return `{Format.grouped(lot.count)} {lot.rarity}{family}`
end

local function rarityHex(id: string): string
	local def = Config.RARITY_BY_ID[id]
	return if def then def.color else Kit.hex(CREAM)
end

-- The upgrades in the order the list shows them: still to buy (by stage),
-- then bought.
local function keys(profile: Profile): { string }
	local todo, have = {}, {}
	for _, def in Upgrades.list() do
		table.insert(if Upgrades.owned(profile, def.id) then have else todo, def.id)
	end
	for _, id in have do
		table.insert(todo, id)
	end
	return todo
end

---------------------------------------------------------------------------
-- What a bought upgrade's button does
---------------------------------------------------------------------------
type Control = { text: string, on: boolean, act: (() -> ())? }

local function control(profile: Profile, def: UpgradeDef): Control?
	local options = profile.options or {}
	if def.effect.quickSwap then
		local on = Upgrades.switch(options, "quickSwap")
		return {
			text = if on then "On" else "Off",
			on = on,
			act = function()
				Actions.setOption("quickSwap", not on)
			end,
		}
	elseif def.effect.autoSocket then
		local on = Upgrades.switch(options, "autoSocket")
		return {
			text = if on then "On" else "Off",
			on = on,
			act = function()
				Actions.setOption("autoSocket", not on)
			end,
		}
	elseif def.theme then
		local showing = Upgrades.theme(profile) == def.theme
		return {
			text = if showing then "Showing" else "Show",
			on = showing,
			act = function()
				Actions.setOption("theme", if showing then "" else def.theme :: string)
			end,
		}
	elseif def.effect.dowsing or def.effect.brewing then
		return {
			text = if def.effect.dowsing then "Choose" else "Brew",
			on = true,
			act = function()
				openCauldron()
			end,
		}
	end
	return nil
end

-- What a bought switch or choice is set to, in a line.
local function setting(profile: Profile, def: UpgradeDef): string
	local options = profile.options or {}
	if def.effect.quickSwap then
		return if Upgrades.switch(options, "quickSwap")
			then "AUTO breaks swap slabs at once."
			else "Switched off: slabs fall as usual."
	elseif def.effect.autoSocket then
		return if Upgrades.switch(options, "autoSocket")
			then "AUTO reaches your socket's rarity."
			else "Switched off: AUTO keeps its own reach."
	elseif def.theme then
		local theme = Config.THEME_BY_ID[def.theme]
		return `{if theme then theme.name else "Its"} forge: tap Show to see it.`
	elseif def.effect.dowsing then
		local recipe = options.dowse
		local potion = recipe and Config.POTION_BY_ID[recipe]
		return if potion
			then `Dowsing for {Kit.shortName(potion)} ingredients.`
			else "Pick a recipe on the Cauldron view."
	end
	return "In your workshop."
end

---------------------------------------------------------------------------
-- A row
---------------------------------------------------------------------------
local function makeRow(scroll: ScrollingFrame, index: number): Kit.Card
	local holder = UI.new("Frame", {
		Name = `Upgrade{index}`,
		BackgroundTransparency = 1,
		Visible = false,
		ZIndex = 2,
		Parent = scroll,
	}) :: Frame
	local glow = Kit.glow(holder, ROW, rect(24, 12, 136, 124), CREAM, 0.3, 3)
	local icon = Forge.refIcon("coin", ROW, 46, 34, 114, 102, {
		Color = CREAM,
		ZIndex = 4,
		Parent = holder,
	})
	local name = Kit.word(holder, ROW, 156, 12, 800, 52, {
		Name = "Name",
		Text = "",
		RichText = true,
		ZIndex = 4,
	}, 1.8)
	local does = Kit.soft(holder, ROW, rect(156, 56, 790, 130), 22, {
		Name = "Does",
		Text = "",
		TextXAlignment = Enum.TextXAlignment.Left,
		TextYAlignment = Enum.TextYAlignment.Top,
	})
	local coin = Forge.refIcon("coin", ROW, 820, 16, 856, 52, {
		Name = "Coin",
		ZIndex = 4,
		Parent = holder,
	})
	local price = Kit.word(holder, ROW, 866, 14, 1290, 52, {
		Name = "Price",
		Text = "",
		RichText = true,
		ZIndex = 4,
	}, 1.6)
	local lots = Kit.soft(holder, ROW, rect(820, 58, 1300, 130), 21, {
		Name = "Lots",
		Text = "",
		RichText = true,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextYAlignment = Enum.TextYAlignment.Top,
	})
	Kit.fade(holder, ROW, 10, 1530, 135, 2)
	local card: Kit.Card
	local button, _, setEnabled = Kit.pill(
		holder,
		ROW,
		rect(1318, 36, 1516, 100),
		"Buy",
		"yolk",
		function()
			local id = card.index and grid.keys[card.index]
			local profile = profileNow
			local def = id and Config.UPGRADE_BY_ID[id]
			if not def or not profile then
				return
			end
			if Upgrades.owned(profile, def.id) then
				local c = control(profile, def)
				if c and c.act then
					Sounds.play("click")
					c.act()
				end
				return
			end
			if Upgrades.blocker(profile, def) == nil then
				Sounds.play("stamp")
				Motion.bounce(card.holder, 1.03)
				Actions.buyUpgrade(def.id)
			end
		end,
		24
	)
	Motion.row(holder, nil, { icon = icon })
	card = {
		holder = holder,
		glow = glow,
		icon = icon,
		name = name,
		does = does,
		coin = coin,
		price = price,
		lots = lots,
		button = button,
		setEnabled = setEnabled,
	}
	return card
end

local function fillRow(card: Kit.Card, key: string)
	local profile = profileNow
	local def = Config.UPGRADE_BY_ID[key]
	if not profile or not def then
		return
	end
	local owned = Upgrades.owned(profile, def.id)
	local stage = Config.UPGRADE_STAGES[def.stage]
	local stageName = if stage then stage.name else ""
	Forge.setIcon(card.icon, iconOf(def))
	Forge.recolorIcon(card.icon, if owned then GOLD else CREAM)
	card.glow.BackgroundColor3 = if owned then GOLD else CREAM
	card.name.Text = `{def.name}  <font color="{Kit.hex(MUTED)}">· {stageName}</font>`
	card.name.TextColor3 = if owned then GOLD else CREAM
	card.does.Text = def.blurb
	local button: TextButton = card.button
	if owned then
		card.coin.Visible = false
		card.price.Text = `<font color="{Kit.hex(GOLD)}">Owned</font>`
		card.lots.Text = setting(profile, def)
		local c = control(profile, def)
		if c then
			button.Text = c.text
			Kit.restyle(button, nil, if c.on then "yolk" else "chip")
			card.setEnabled(true)
		else
			button.Text = "Owned"
			Kit.restyle(button, nil, "beige")
			card.setEnabled(false)
		end
		return
	end
	card.coin.Visible = true
	local why = Upgrades.blocker(profile, def)
	local coinsHex = Kit.hex(if profile.coins >= def.coins then GOLD else SHORT)
	card.price.Text = `<font color="{coinsHex}">{Format.grouped(def.coins)}</font>`
	-- each lot with how many of it you have toward it (Upgrades.plan
	-- shares a stash between lots as paying would)
	local plan = Upgrades.plan(profile, def)
	local lines: { string } = {}
	if why == "locked" then
		local names = {}
		for _, need in def.needs or {} do
			local other = Config.UPGRADE_BY_ID[need]
			if other and not Upgrades.owned(profile, need) then
				table.insert(names, other.name)
			end
		end
		table.insert(
			lines,
			`<font color="{Kit.hex(SHORT)}">Needs {table.concat(names, ", ")}</font>`
		)
	end
	for i, lot in def.lots do
		local have = lot.count - (plan.short[i] or 0)
		local tone = if have >= lot.count then GOLD else SHORT
		table.insert(
			lines,
			`<font color="{rarityHex(lot.rarity)}">{lotName(lot)}</font>`
				.. ` <font color="{Kit.hex(tone)}">{Format.grouped(have)}/{Format.grouped(lot.count)}</font>`
		)
	end
	card.lots.Text = table.concat(lines, "\n")
	button.Text = if why == "locked" then "Locked" else "Buy"
	Kit.restyle(button, nil, if why == nil then "yolk" else "beige")
	card.setEnabled(why == nil)
end

---------------------------------------------------------------------------
-- Building and refreshing
---------------------------------------------------------------------------
-- Builds the view in `parent` (the Market's sheet, `sheet` its pixels);
-- the list fills `at` there. `cauldron` opens the Cauldron view.
function UpgradesView.build(parent: Frame, sheet: Rect, at: Rect, cauldron: () -> ())
	openCauldron = cauldron
	local width = at.x1 - at.x0 - 12
	grid = Kit.grid(parent, sheet, at, {
		columns = 1,
		cardW = width,
		cardH = width * (ROW.y1 - ROW.y0) / (ROW.x1 - ROW.x0),
		gapX = 0,
		gapY = 0,
		top = 0,
		make = makeRow,
		fill = fillRow,
	})
	refs.grid = grid
end

function UpgradesView.refresh(profile: Profile)
	profileNow = profile
	grid.keys = keys(profile)
	Kit.layout(grid)
end

-- The list from the top (the view opens).
function UpgradesView.opened()
	grid.scroll.CanvasPosition = Vector2.zero
end

-- An upgrade was just bought: the list rings gold and fanfares.
function UpgradesView.bought(id: string)
	local def = Config.UPGRADE_BY_ID[id]
	if not def then
		return
	end
	Sounds.play("fanfare")
	Flourish.ring(grid.scroll, GOLD, 40)
	Flourish.burst(Flourish.point(grid.scroll, 0.5, 0.2), { count = 18, scale = 0.6, color = GOLD })
end

return UpgradesView
