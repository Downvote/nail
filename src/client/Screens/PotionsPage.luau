--!strict
-- The Potions page, after its reference: standing straight on the blurred,
-- darkened scene (no box round it), the title with its gold rule, then
--   Owned Potions: a row for each potion and pack you hold, strongest
--   first: its flask, its name in its tier's colour (a pack's in the
--   pack's), what it does, how many, and a button to drink it (or open the
--   pack).
-- Opening a pack shows what came out. Every button only asks (Actions);
-- the server decides (Systems/Shop).
--
-- Built in the reference's own pixels (1672 x 941), like the other pages.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage.Shared
local Config = require(Shared.Config)
local Types = require(Shared.Types)
local Potions = require(Shared.Logic.Potions)

local Client = script.Parent.Parent
local State = require(Client.State)
local UI = require(Client.UI)
local Forge = require(Client.Forge)
local Sounds = require(Client.Sounds)
local Motion = require(Client.Motion)
local ShopModels = require(Client.ShopModels)
local Actions = require(Client.Actions)
local Kit = require(script.Parent.Kit)

type Profile = Types.Profile
type PotionDef = Types.PotionDef
type Rect = Forge.Rect

local PotionsPage = {}

local rect = Forge.rect
local CREAM, MUTED, GOLD = Kit.CREAM, Kit.MUTED, Kit.GOLD

local SHEET = rect(38, 30, 1635, 898)
local PLACE = rect(38, -17, 1635, 851)
local ROW = rect(0, 0, 1540, 86) -- a row of what you hold

local profileNow: Profile? = nil
local refs: { [string]: any } = {}
local held: Kit.Grid
local shownSecond = -1

---------------------------------------------------------------------------
-- The title
---------------------------------------------------------------------------
local function buildHeader(sheet: Frame)
	Forge.refIcon("potion", SHEET, 70, 50, 150, 128, {
		Color = Color3.fromHex("#FFF3E8"),
		Accent = Color3.fromHex("#FFB52E"),
		ZIndex = 3,
		Parent = sheet,
	})
	Forge.display(
		Forge.box(SHEET, 176, 57, 494, 121, {
			Name = "Title",
			Text = "Potions",
			TextColor3 = CREAM,
			ZIndex = 3,
			Parent = sheet,
		}),
		{ outline = 0, shadow = 3, shadowTransparency = 0.45 }
	)
	Kit.rule(sheet, SHEET, 60, 560, 140)
	-- what's working shows on the HUD's potion chips (Controllers/Wallet)
end

---------------------------------------------------------------------------
-- Owned Potions
---------------------------------------------------------------------------
local function makeRow(scroll: ScrollingFrame, index: number): Kit.Card
	local holder = UI.new("Frame", {
		Name = `Row{index}`,
		BackgroundTransparency = 1,
		Visible = false,
		ZIndex = 2,
		Parent = scroll,
	}) :: Frame
	local glow = Kit.glow(holder, ROW, rect(8, -2, 96, 88), CREAM, 0.35, 3)
	local icon = Kit.potionIcon(holder, ROW, rect(20, 10, 86, 76))
	local chest = Kit.icon("chest", holder, ROW, 20, 12, 84, 76)
	-- the name stands where a rarity pill once did, in its tier's colour
	local name =
		Kit.word(holder, ROW, 112, 22, 670, 64, { Name = "Name", Text = "", ZIndex = 4 }, 1.8)
	-- a sparkle, not a 45-degree box: rotated frames ignore the scroll's clipping

	local does = Kit.soft(holder, ROW, rect(700, 10, 1210, 76), 23, {
		Name = "Does",
		Text = "",
		RichText = true,
		TextYAlignment = Enum.TextYAlignment.Center,
	})
	local countBox = Forge.inset(
		Forge.box(ROW, 1236, 24, 1336, 62, {
			Name = "Count",
			BackgroundColor3 = Color3.fromHex("#2A1611"),
			ZIndex = 4,
			Parent = holder,
		}),
		Color3.fromHex("#2A1611"),
		Kit.RULE,
		19,
		2
	)
	countBox.BackgroundTransparency = 1
	local edge = countBox:FindFirstChildOfClass("UIStroke")
	if edge then
		edge.Enabled = false
	end
	local count = Kit.word(countBox, rect(1236, 24, 1336, 62), 1246, 29, 1326, 57, {
		Text = "",
		TextXAlignment = Enum.TextXAlignment.Center,
		ZIndex = 5,
	}, 1.4)
	Kit.fade(holder, ROW, 10, 1530, 85, 2)
	local card: Kit.Card
	local button, _, setEnabled = Kit.pill(
		holder,
		ROW,
		rect(1372, 16, 1530, 70),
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
		24
	)
	-- a soft band under the mouse; the bottle (or chest) grows, a bottle
	-- turns once
	Motion.row(holder, nil, {
		icon = icon,
		onEnter = function()
			if icon.Visible then
				ShopModels.twirl(icon)
			elseif chest.Visible then
				Motion.bounce(chest, 1.12)
			end
		end,
	})
	card = {
		holder = holder,
		glow = glow,
		icon = icon,
		chest = chest,
		name = name,
		does = does,
		count = count,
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
		card.does.Text = "Opens to one random potion."
		card.count.Text = `×{profile.packs[id] or 0}`
		card.button.Text = "Open"
		Kit.restyle(card.button, nil, "yolk")
		card.setEnabled(true)
		return
	end
	local potion = id and Config.POTION_BY_ID[id]
	if not potion then
		return
	end
	local tone = Kit.tierColor(potion.tier)
	card.icon.Visible = true
	card.chest.Visible = false
	Kit.potionKind(card.icon, potion.kind)
	card.glow.BackgroundColor3 = Kit.kindColor(potion.kind)
	card.name.Text = Kit.shortName(potion)
	card.name.TextColor3 = tone
	card.count.Text = `×{profile.potions[potion.id] or 0}`
	-- potions that work at once are always usable (the server says if one
	-- can't be drunk now); a timed one shows how its kind is going
	local text = Potions.describe(potion, profile.passes)
	local working = Potions.working(profile.active, potion.kind, now)
	local usable = true
	if not Potions.atOnce(potion) and working then
		if working.tier > potion.tier then
			text ..= ` <font color="{Kit.hex(MUTED)}">A stronger one is working.</font>`
			usable = false
		else
			text ..= ` <font color="{Kit.hex(GOLD)}">Working · {Potions.clock(working.ends - now)}</font>`
		end
	end
	card.does.Text = text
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

local function buildHeld(sheet: Frame)
	refs.market = Kit.pill(
		sheet,
		SHEET,
		rect(650, 534, 1020, 608),
		"Visit Market",
		"yolk",
		function()
			State.setTab("market")
		end,
		22
	)
	Forge.refIcon("potion", SHEET, 64, 176, 100, 214, {
		Color = CREAM,
		Accent = Color3.fromHex("#C77DFF"),
		ZIndex = 3,
		Parent = sheet,
	})
	Kit.word(sheet, SHEET, 114, 178, 420, 214, {
		Name = "OwnedCaption",
		Text = "Owned Potions",
		ZIndex = 4,
	}, 1.6)
	Kit.rule(sheet, SHEET, 440, 1610, 196, 1030)
	held = Kit.grid(sheet, SHEET, rect(50, 220, 1620, 882), {
		columns = 1,
		cardW = ROW.x1,
		cardH = ROW.y1,
		gapX = 0,
		gapY = 0,
		top = 0,
		make = makeRow,
		fill = fillRow,
	})
	refs.heldEmpty = Kit.soft(sheet, SHEET, rect(200, 437, 1500, 517), 28, {
		Name = "Empty",
		Text = "Your potion shelf is empty. New stock rotates in the Market.",
		TextColor3 = MUTED,
		TextXAlignment = Enum.TextXAlignment.Center,
		Visible = false,
	})
end

---------------------------------------------------------------------------
-- A pack opening
---------------------------------------------------------------------------
local revealToken = 0

local function buildReveal(sheet: Frame)
	local R = rect(560, 330, 1112, 620)
	local holder, body = Kit.raised(sheet, SHEET, R, 30, "Reveal")
	body.BackgroundTransparency = 0 -- a card over the list: solid
	holder.ZIndex = 40 -- over everything else on the page
	refs.reveal = holder
	refs.revealScale = UI.new("UIScale", { Parent = holder })
	refs.revealGlow = Kit.glow(body, R, rect(736, 340, 936, 540), CREAM, 0.5, 42)
	refs.revealIcon = Kit.potionIcon(body, R, rect(776, 370, 896, 490))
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
	refs.revealGlow.BackgroundColor3 = Kit.kindColor(potion.kind)
	Kit.potionKind(refs.revealIcon, potion.kind)
	refs.revealTier.Text = Config.POTION_TIERS[potion.tier].id
	refs.revealTier.TextColor3 = Kit.tierColor(potion.tier)
	refs.revealName.Text = Kit.shortName(potion)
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
function PotionsPage.build(root: Frame)
	local sheet = Kit.sheet(root, SHEET)
	buildHeader(sheet)
	buildHeld(sheet)
	buildReveal(sheet)
	Kit.moveTo(sheet, PLACE)
end

function PotionsPage.refresh(profile: Profile)
	profileNow = profile
	held.keys = heldKeys(profile)
	refs.heldEmpty.Visible = #held.keys == 0
	refs.market.Visible = refs.heldEmpty.Visible
	Kit.layout(held)
end

-- The page opens: the list from the top.
function PotionsPage.opened()
	held.scroll.CanvasPosition = Vector2.zero
end

-- A pack was opened: show what came out.
function PotionsPage.packOpened(potionId: string)
	if refs.reveal then
		reveal(potionId)
	end
end

-- Every frame while the page shows: a working potion's time left ticks
-- down once a second.
function PotionsPage.frame(root: Frame)
	local profile = profileNow
	if not root.Visible or not profile then
		return
	end
	local now = Workspace:GetServerTimeNow()
	local second = math.floor(now)
	if second ~= shownSecond then
		shownSecond = second
		Kit.layout(held)
	end
end

return PotionsPage
