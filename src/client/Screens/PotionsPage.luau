--!strict
-- The Potions page, after its reference: standing straight on the blurred,
-- darkened scene (no box round it), under its title (a flask, "Potions"
-- and an orange swoosh):
--   Owned Potions: a row for each potion you hold, strongest first: its
--   flask, its name in its tier's colour, what it does, how many, and a
--   button to drink it.
-- Every button only asks (Actions); the server decides (Systems/Shop).
--
-- Built in the reference's own pixels (1672 x 941), like the other pages.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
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
local Flourish = require(Client.Flourish)
local Kit = require(script.Parent.Kit)

type Profile = Types.Profile
type PotionDef = Types.PotionDef
type Rect = Forge.Rect

local PotionsPage = {}

local rect = Forge.rect
local CREAM, MUTED, GOLD = Kit.CREAM, Kit.MUTED, Kit.GOLD

local SHEET = rect(38, 30, 1635, 898)
-- where it stands on the stage: lifted so the list sits in the middle of
-- the screen, its title above it
local PLACE = rect(38, -82, 1635, 786)
local ROW = rect(0, 0, 1540, 86) -- a row of what you hold
-- the dark band behind the list: its colour and how see-through
local BAND = { color = Color3.fromHex("#1A1D28"), see = 0.38 }

local profileNow: Profile? = nil
local refs: { [string]: any } = {}
local held: Kit.Grid
local shownSecond = -1
-- Potions asked to be drunk, by id, with how things stood when asked: the
-- end of their kind's working time and how many were held (the server's
-- answer moves one or the other). Kept a few seconds.
type Drinking = { kind: string, ends: number, count: number, at: number }
local drinking: { [string]: Drinking } = {}
local DRINK_WAIT = 5

-- The drinking moment (request: "Do 1-8", the fourth), in place, nothing
-- flying anywhere: the bottle tips over as if poured, bubbles rise in its
-- colour and a few sparks fly from its mouth.
local function drinkMoment(icon: Frame, color: Color3)
	Sounds.play("clink")
	if not ShopModels.tip(icon) then
		Motion.wiggle(icon, 14)
	end
	Flourish.bubbles(Flourish.point(icon, 0.5, 0.3), color)
	task.delay(0.22, function()
		if icon.Parent then
			Flourish.burst(
				Flourish.point(icon, 0.38, 0.2),
				{ count = 12, scale = 0.45, color = color }
			)
		end
	end)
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
	local glow = Kit.glow(holder, ROW, rect(48, -4, 164, 90), CREAM, 0.35, 3)
	local icon = Kit.potionIcon(holder, ROW, rect(54, -4, 158, 90))
	-- the name stands where a rarity pill once did, in its tier's colour
	local name =
		Kit.word(holder, ROW, 182, 15, 800, 64, { Name = "Name", Text = "", ZIndex = 4 }, 1.8)
	-- a sparkle, not a 45-degree box: rotated frames ignore the scroll's clipping

	local does = Kit.soft(holder, ROW, rect(660, 4, 1222, 82), 26, {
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
	local count = Kit.word(countBox, rect(1236, 24, 1336, 62), 1206, 24, 1290, 60, {
		Text = "",
		TextXAlignment = Enum.TextXAlignment.Center,
		ZIndex = 5,
	}, 1.4)
	Kit.fade(holder, ROW, 10, 1530, 85, 2)
	local card: Kit.Card
	local button, _, setEnabled = Kit.pill(
		holder,
		ROW,
		rect(1330, 10, 1512, 80),
		"Use",
		"yolk",
		function()
			local key = card.index and held.keys[card.index]
			if not key then
				return
			end
			local potion = Config.POTION_BY_ID[key]
			local profile = profileNow
			if potion and profile then
				local working = profile.active[potion.kind]
				drinking[potion.id] = {
					kind = potion.kind,
					ends = if working then working.ends else 0,
					count = profile.potions[potion.id] or 0,
					at = os.clock(),
				}
				drinkMoment(icon, Kit.kindColor(potion.kind))
				Actions.drinkPotion(potion.id)
			end
		end,
		24
	)
	-- a soft band under the mouse; the bottle grows and turns once
	Motion.row(holder, nil, {
		icon = icon,
		onEnter = function()
			ShopModels.twirl(icon)
		end,
	})
	card = {
		holder = holder,
		glow = glow,
		icon = icon,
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
	local potion = Config.POTION_BY_ID[key]
	if not potion then
		return
	end
	local tone = Kit.tierColor(potion.tier)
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
	Kit.restyle(card.button, nil, if usable then "yolk" else "beige")
	card.setEnabled(usable)
end

-- The potions you hold (their ids), strongest first.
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
		table.insert(keys, potion.id)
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
	-- the title, and the caption over the list, where the reference has them
	Kit.title(sheet, SHEET, PLACE, {
		text = "Potions",
		at = { 440, 16, 790, 112 },
		swoosh = "RefSwooshPotions",
		swooshAt = { 446, 104, 742, 132 },
		picture = "RefTitlePotion",
		pictureAt = { 316, 3, 438, 137 },
	})
	local flask = Kit.fromScreen(PLACE, SHEET, 296, 140, 328, 180)
	Forge.refIcon("potion", SHEET, flask.x0, flask.y0, flask.x1, flask.y1, {
		Color = CREAM,
		ZIndex = 3,
		Parent = sheet,
	})
	local caption = Kit.fromScreen(PLACE, SHEET, 340, 140, 640, 178)
	Kit.word(sheet, SHEET, caption.x0, caption.y0, caption.x1, caption.y1, {
		Name = "OwnedCaption",
		Text = "Owned Potions",
		ZIndex = 4,
	}, 1.6)
	-- the dark band the list stands on (the reference's), fading out to the
	-- left behind the bottles
	local band = Kit.fromScreen(PLACE, SHEET, 380, 188, 1672, 760)
	local bandFrame = Kit.box(sheet, SHEET, band.x0, band.y0, band.x1, band.y1, {
		Name = "Band",
		BackgroundColor3 = BAND.color,
		BackgroundTransparency = 0,
		ZIndex = 1,
	})
	UI.new("UIGradient", {
		Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 1),
			NumberSequenceKeypoint.new(0.06, BAND.see),
			NumberSequenceKeypoint.new(0.93, BAND.see),
			NumberSequenceKeypoint.new(1, 1),
		}),
		Parent = bandFrame,
	})
	held = Kit.grid(sheet, SHEET, rect(50, 213, 1620, 882), {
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
-- Building and refreshing
---------------------------------------------------------------------------
function PotionsPage.build(root: Frame)
	local sheet = Kit.sheet(root, SHEET)
	buildHeld(sheet)
	Kit.moveTo(sheet, PLACE)
end

-- The server took a potion asked to be drunk: its row (if any are left)
-- rings in its colour and its "Working" line springs.
local function drunk(profile: Profile)
	local clock = os.clock()
	for id, ask in drinking do
		local working = profile.active[ask.kind]
		local took = (working ~= nil and working.ends > ask.ends)
			or (profile.potions[id] or 0) < ask.count
		if took or clock - ask.at > DRINK_WAIT then
			drinking[id] = nil
		end
		if took then
			for _, card in held.cards do
				if card.index and held.keys[card.index] == id and card.holder.Visible then
					Flourish.ring(card.holder, Kit.kindColor(ask.kind), 18)
					Motion.bounce(card.does, 1.06)
				end
			end
		end
	end
end

function PotionsPage.refresh(profile: Profile)
	profileNow = profile
	held.keys = heldKeys(profile)
	refs.heldEmpty.Visible = #held.keys == 0
	refs.market.Visible = refs.heldEmpty.Visible
	Kit.layout(held)
	drunk(profile)
end

-- The page opens: the list from the top.
function PotionsPage.opened()
	held.scroll.CanvasPosition = Vector2.zero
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
