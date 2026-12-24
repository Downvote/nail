--!strict
-- The Market's Augments view (request: "Tokens can be used to be exchanged
-- for equippable auguments, which is seen in a market sub tab. Only 1
-- augument can be equipped at once which provides special effects while
-- equipped."). Four columns, one for each kind of token (Config.TOKENS):
-- the token and how many you hold at the top, under it the augments of
-- that tier (Config.AUGMENTS), each its picture and its name. Beside them
-- the one picked: its picture, what it does, what it costs with what you
-- have toward it, and the button that exchanges the tokens for it, puts it
-- on or takes it off.
--
-- While it is Christmas a row more runs under the columns (request: "a new
-- row of limited auguments"): the Snow Token, how many you hold and how
-- long is left, then its three augments (Config.SNOW_AUGMENTS). Once it is
-- over the row goes, but for the augments of it that are yours; the cards
-- are laid out anew either way (layOut).
--
-- A "?" at the end of the tokens' row, and each token's own spot, tells in
-- a tooltip where tokens come from (request: "make a tooltip in the
-- augument market").
--
-- An augment that isn't yours is dim until you can pay for it; the one
-- you wear glows gold. Every button only asks (Actions); the server
-- decides (Systems/Augments).

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage.Shared
local Config = require(Shared.Config)
local Types = require(Shared.Types)
local Format = require(Shared.Logic.Format)
local Augments = require(Shared.Logic.Augments)
local Season = require(Shared.Logic.Season)

local Client = script.Parent.Parent
local UI = require(Client.UI)
local Forge = require(Client.Forge)
local Sounds = require(Client.Sounds)
local Motion = require(Client.Motion)
local Actions = require(Client.Actions)
local BannerStyles = require(Client.BannerStyles)
local Flourish = require(Client.Flourish)
local Tooltip = require(Client.Tooltip)
local Kit = require(script.Parent.Kit)

type Profile = Types.Profile
type AugmentDef = Types.AugmentDef
type MaterialDef = Types.MaterialDef
type Rect = Forge.Rect
type OnScreen = (number, number, number, number) -> Rect

local AugmentsView = {}

local rect = Forge.rect
local CREAM, MUTED, GOLD = Kit.CREAM, Kit.MUTED, Kit.GOLD
local SHORT = Color3.fromHex("#FF8A7A") -- what you don't have enough of yet
local FULL = Color3.new(1, 1, 1)
local DIM = Color3.fromHex("#6E6660") -- a picture that can't be had yet

-- In whole-screen pixels of the references (1672 x 941; Kit.fromScreen):
-- the columns' left edge, how far apart they are, and what is where in one.
local LEFT, PITCH = 306, 184
local TOKEN_Y0, TOKEN_Y1 = 184, 256
local CARD_W = 176
-- the cards' rows: where the first starts, how far apart they are, how
-- tall a card and its picture are. Closer together with a fourth row.
type Rows = { top: number, pitch: number, height: number, picture: number }
local THREE_ROWS: Rows = { top = 270, pitch = 203, height = 194, picture = 128 }
local FOUR_ROWS: Rows = { top = 258, pitch = 152, height = 146, picture = 100 }
local NAME_H = 28 -- a card's name, under its picture
local SNOW_TOP = 728 -- the Christmas row
-- the "?" after the last token (a thumb's room round it), and what the
-- tooltip says (the user's words)
local HELP = rect(1024, 176, 1112, 264)
local HELP_MARK = 26 -- how far in from HELP's edge its dark spot starts
local TOKENS_LINE = "Augment Tokens appear sometimes with chances not affected by luck or power."
local SNOW_LINE =
	`About 1 slab in {Format.grouped(Config.SNOW_TOKEN.chance)} is a Snow Token until Christmas is over. Luck and power don't change that.`
-- the panel of the one picked
local PANEL = rect(1086, 214, 1612, 846)

-- A card: its holder and what in it changes.
type Card = { id: string, holder: Frame, glow: Frame, picture: ImageLabel, name: TextLabel }
type Cost = { holder: Frame, picture: ImageLabel, count: TextLabel }

local cards: { [string]: Card } = {}
local counts: { [string]: TextLabel } = {}
local costs: { Cost } = {}
local refs: { [string]: any } = {}
local profileNow: Profile? = nil
local picked = Config.AUGMENTS[1].id
local place: { view: Frame, sheet: Rect, onScreen: OnScreen }? = nil
local laidOut: string? = nil -- the Christmas row the cards were laid out for

local function tierText(tier: string): Color3
	local style = BannerStyles.tokens[tier]
	return if style then Color3.fromHex(style.spark) else CREAM
end

-- What an augment costs, the rarer token first.
local function lots(def: AugmentDef): { { token: MaterialDef, count: number } }
	local out = {}
	for i = #Config.EVERY_TOKEN, 1, -1 do
		local token = Config.EVERY_TOKEN[i]
		local count = def.cost[token.id]
		if count then
			table.insert(out, { token = token, count = count })
		end
	end
	return out
end

local function now(): number
	return Workspace:GetServerTimeNow()
end

-- Whether you could exchange tokens for an augment right now.
local function payable(profile: Profile, def: AugmentDef): boolean
	return Augments.affords(profile, def) and Augments.open(def, now())
end

---------------------------------------------------------------------------
-- The one picked
---------------------------------------------------------------------------
local function fillPanel()
	local profile = profileNow
	local def = Augments.get(picked)
	if not profile or not def then
		return
	end
	local owned = Augments.owned(profile, def.id)
	local worn = Augments.equipped(profile) == def
	local can = payable(profile, def)
	Forge.showPicture(refs.picture, def.id)
	refs.name.Text = def.name
	refs.name.TextColor3 = tierText(def.tier)
	refs.does.Text = def.blurb
	local list = if owned then {} else lots(def)
	for i, cost in costs do
		local lot = list[i]
		cost.holder.Visible = lot ~= nil
		if lot then
			-- one sits in the middle, two side by side
			local middle = 0.5 + (i - (#list + 1) / 2) * 0.42
			cost.holder.Position = UDim2.fromScale(middle, 0.5)
			local have = profile.tokens[lot.token.id] or 0
			Forge.showPicture(cost.picture, lot.token.id)
			cost.count.Text =
				`<font color="{Kit.hex(if have >= lot.count then GOLD else SHORT)}">{Format.grouped(
					have
				)}</font>/{Format.grouped(lot.count)}`
		end
	end
	refs.owned.Visible = owned
	refs.owned.Text = if worn then "Equipped" else "Yours to keep"
	refs.owned.TextColor3 = if worn then GOLD else MUTED
	local button: TextButton = refs.button
	button.Text = if worn then "Take Off" elseif owned then "Equip" else "Exchange"
	local on = owned or can
	Kit.restyle(button, nil, if worn then "chip" elseif on then "yolk" else "beige")
	refs.setEnabled(on)
end

local function press()
	local profile = profileNow
	local def = Augments.get(picked)
	if not profile or not def then
		return
	end
	if Augments.equipped(profile) == def then
		Actions.equipAugment("")
	elseif Augments.owned(profile, def.id) then
		Motion.bounce(refs.picture, 1.12)
		Actions.equipAugment(def.id)
	elseif payable(profile, def) then
		Actions.exchangeAugment(def.id)
	end
end

local function buildPanel(view: Frame, sheet: Rect, onScreen: OnScreen)
	local at = onScreen(PANEL.x0, PANEL.y0, PANEL.x1, PANEL.y1)
	local panel = Kit.box(view, sheet, at.x0, at.y0, at.x1, at.y1, { Name = "Picked", ZIndex = 2 })
	Motion.still(panel)
	Forge.shade(panel, 0.04, 0.12, 0.62)
	local P = PANEL
	local middle = (P.x0 + P.x1) / 2
	refs.glow = Kit.glow(panel, P, rect(middle - 190, 182, middle + 190, 562), GOLD, 0.4, 3)
	refs.picture = Forge.picture(
		picked,
		Forge.box(P, middle - 108, 264, middle + 108, 480, { ZIndex = 4, Parent = panel })
	)
	refs.name = Kit.word(panel, P, P.x0 + 20, 496, P.x1 - 20, 550, {
		Name = "Name",
		Text = "",
		TextXAlignment = Enum.TextXAlignment.Center,
		ZIndex = 4,
	}, 2)
	refs.does = Kit.soft(panel, P, rect(P.x0 + 30, 552, P.x1 - 30, 676), 33, {
		Name = "Does",
		Text = "",
		TextXAlignment = Enum.TextXAlignment.Center,
		TextYAlignment = Enum.TextYAlignment.Center,
	})
	local row = Kit.box(panel, P, P.x0 + 20, 684, P.x1 - 20, 742, { Name = "Costs", ZIndex = 3 })
	for i = 1, 2 do
		local holder = UI.new("Frame", {
			Name = `Cost{i}`,
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.fromScale(0.4, 1),
			BackgroundTransparency = 1,
			ZIndex = 3,
			Parent = row,
		}) :: Frame
		local picture = Forge.picture(Config.TOKENS[1].id, {
			AnchorPoint = Vector2.new(0, 0.5),
			Position = UDim2.fromScale(0, 0.5),
			Size = UDim2.fromScale(0.32, 1),
			ZIndex = 4,
			Parent = holder,
		})
		local count = Forge.label({
			Name = "Count",
			AnchorPoint = Vector2.new(0, 0.5),
			Position = UDim2.fromScale(0.36, 0.5),
			Size = UDim2.fromScale(0.64, 0.66),
			Text = "",
			RichText = true,
			TextColor3 = CREAM,
			TextXAlignment = Enum.TextXAlignment.Left,
			ZIndex = 4,
			Parent = holder,
		}, 1.6 * 0.42)
		costs[i] = { holder = holder, picture = picture, count = count }
	end
	refs.owned = Kit.word(panel, P, P.x0 + 20, 694, P.x1 - 20, 732, {
		Name = "Owned",
		Text = "",
		TextXAlignment = Enum.TextXAlignment.Center,
		Visible = false,
		ZIndex = 4,
	}, 1.6)
	local button, _, setEnabled = Kit.pill(
		panel,
		P,
		rect(middle - 150, 758, middle + 150, 826),
		"Exchange",
		"yolk",
		press,
		26
	)
	refs.button = button
	refs.setEnabled = setEnabled
end

---------------------------------------------------------------------------
-- The columns
---------------------------------------------------------------------------
local function fillCards()
	local profile = profileNow
	if not profile then
		return
	end
	for id, label in counts do
		label.Text = Format.grouped(profile.tokens[id] or 0)
		label.TextColor3 = if (profile.tokens[id] or 0) > 0 then CREAM else MUTED
	end
	local worn = Augments.equipped(profile)
	for id, card in cards do
		local def = Augments.get(id) :: AugmentDef
		local owned = Augments.owned(profile, id)
		local lit = owned or payable(profile, def)
		card.picture.ImageColor3 = if lit then FULL else DIM
		card.glow.Visible = worn == def or id == picked
		card.glow.BackgroundColor3 = if worn == def then GOLD else CREAM
		card.name.TextColor3 = if worn == def then GOLD elseif owned then CREAM else MUTED
	end
end

local function pick(id: string)
	if picked ~= id then
		picked = id
		Motion.bounce(refs.picture, 1.08)
	end
	fillCards()
	fillPanel()
end

local function buildCard(
	view: Frame,
	sheet: Rect,
	onScreen: OnScreen,
	def: AugmentDef,
	x: number,
	y: number,
	rows: Rows
)
	local at = onScreen(x, y, x + CARD_W, y + rows.height)
	local holder = Kit.box(view, sheet, at.x0, at.y0, at.x1, at.y1, {
		Name = def.id,
		ZIndex = 2,
	})
	local C = rect(0, 0, CARD_W, rows.height)
	local middle = CARD_W / 2
	local half = rows.picture / 2
	local heart, reach = 6 + half, rows.picture * 0.875 -- the picture's middle
	local glow = Kit.glow(
		holder,
		C,
		rect(middle - reach, heart - reach, middle + reach, heart + reach),
		GOLD,
		0.75,
		2
	)
	glow.Visible = false
	local picture = Forge.picture(
		def.id,
		Forge.box(
			C,
			middle - half,
			6,
			middle + half,
			6 + rows.picture,
			{ ZIndex = 4, Parent = holder }
		)
	)
	local under = 6 + rows.picture + (if rows == THREE_ROWS then 9 else 5)
	local name = Kit.word(holder, C, 5, under, CARD_W - 5, under + NAME_H, {
		Name = "Name",
		Text = def.name,
		TextXAlignment = Enum.TextXAlignment.Center,
		ZIndex = 4,
	}, 1.8)
	local hit = Kit.hit(holder, function()
		pick(def.id)
	end)
	Motion.row(holder, hit, { icon = picture })
	cards[def.id] = { id = def.id, holder = holder, glow = glow, picture = picture, name = name }
end

-- The tooltip over `gui`: where tokens come from, under `title` if any.
local function explain(gui: GuiObject, line: string, title: string?, color: Color3?)
	Tooltip.attach(gui, function(): Tooltip.Content?
		return { title = title, color = color, line = line }
	end)
end

-- The start of the Christmas row: the Snow Token, how many you hold and how
-- long is left to exchange them.
local function buildSnow(view: Frame, sheet: Rect, onScreen: OnScreen)
	local token = Config.SNOW_TOKEN
	local color = tierText(token.token :: string)
	local at = onScreen(LEFT, SNOW_TOP, LEFT + CARD_W, SNOW_TOP + FOUR_ROWS.height)
	local head = Kit.box(view, sheet, at.x0, at.y0, at.x1, at.y1, { Name = token.id, ZIndex = 2 })
	local H = rect(0, 0, CARD_W, FOUR_ROWS.height)
	Forge.picture(token.id, Forge.box(H, 14, 20, 86, 92, { ZIndex = 4, Parent = head }))
	counts[token.id] = Kit.word(head, H, 94, 34, CARD_W + 6, 78, {
		Name = "Count",
		Text = "0",
		ZIndex = 4,
	}, 2)
	refs.left = Kit.word(head, H, 0, 111, CARD_W, 111 + NAME_H, {
		Name = "Left",
		Text = "",
		TextColor3 = color,
		TextXAlignment = Enum.TextXAlignment.Center,
		ZIndex = 4,
	}, 1.8)
	explain(head, SNOW_LINE, token.name, color)
end

local function fillLeft()
	local label: TextLabel? = refs.left
	if label then
		label.Text = `{Season.clock(Season.left(now()))} left`
	end
end

-- The tokens and the cards, with the Christmas row there is now. Built once
-- and again when that row changes: Christmas ends (or a test turns it on).
local function layOut()
	local at, profile = place, profileNow
	if not at or not profile then
		return
	end
	local limited = Augments.limited(profile, now())
	local on = Season.christmas(now())
	local key = if on then "on" else ""
	for _, def in limited do
		key ..= ` {def.id}`
	end
	if key == laidOut then
		return
	end
	laidOut = key
	local old: Frame? = refs.columns
	if old then
		old:Destroy()
	end
	table.clear(cards)
	table.clear(counts)
	refs.left = nil
	local view = Kit.box(at.view, at.sheet, at.sheet.x0, at.sheet.y0, at.sheet.x1, at.sheet.y1, {
		Name = "Columns",
		ZIndex = 2,
	})
	refs.columns = view
	local sheet, onScreen = at.sheet, at.onScreen
	local rows = if #limited > 0 then FOUR_ROWS else THREE_ROWS
	for i, token in Config.TOKENS do
		local x = LEFT + (i - 1) * PITCH
		-- the token and how many you hold
		local top = onScreen(x, TOKEN_Y0, x + CARD_W, TOKEN_Y1)
		local head = Kit.box(view, sheet, top.x0, top.y0, top.x1, top.y1, {
			Name = token.id,
			ZIndex = 2,
		})
		local H = rect(0, 0, CARD_W, TOKEN_Y1 - TOKEN_Y0)
		Forge.picture(token.id, Forge.box(H, 14, 0, 86, 72, { ZIndex = 4, Parent = head }))
		counts[token.id] = Kit.word(head, H, 94, 14, CARD_W + 6, 58, {
			Name = "Count",
			Text = "0",
			ZIndex = 4,
		}, 2)
		explain(head, TOKENS_LINE, token.name, tierText(token.token :: string))
		local row = 0
		for _, def in Config.AUGMENTS do
			if def.tier == token.token then
				buildCard(view, sheet, onScreen, def, x, rows.top + row * rows.pitch, rows)
				row += 1
			end
		end
	end
	if on then
		buildSnow(view, sheet, onScreen)
		fillLeft()
	end
	-- after the token's place, or from the left once it is over
	for i, def in limited do
		local x = LEFT + (if on then i else i - 1) * PITCH
		buildCard(view, sheet, onScreen, def, x, SNOW_TOP, rows)
	end
	if not cards[picked] then
		picked = Config.AUGMENTS[1].id
	end
end

-- Builds the view in `view` (a frame filling the Market's sheet, `sheet`
-- its pixels); `onScreen` puts a box of the references' whole-screen
-- pixels in the sheet's.
function AugmentsView.build(view: Frame, sheet: Rect, onScreen: OnScreen)
	place = { view = view, sheet = sheet, onScreen = onScreen }
	local at = onScreen(HELP.x0, HELP.y0, HELP.x1, HELP.y1)
	local help = Kit.box(view, sheet, at.x0, at.y0, at.x1, at.y1, { Name = "Help", ZIndex = 3 })
	local spot = Kit.box(
		help,
		HELP,
		HELP.x0 + HELP_MARK,
		HELP.y0 + HELP_MARK,
		HELP.x1 - HELP_MARK,
		HELP.y1 - HELP_MARK,
		{ Name = "Spot", ZIndex = 3 }
	)
	Forge.shade(spot, 0.35, 0.5, 0.62)
	Kit.word(help, HELP, HELP.x0, HELP.y0 + 24, HELP.x1, HELP.y1 - 24, {
		Name = "Mark",
		Text = "?",
		TextColor3 = GOLD,
		TextXAlignment = Enum.TextXAlignment.Center,
		ZIndex = 4,
	}, 2)
	explain(help, TOKENS_LINE)
	buildPanel(view, sheet, onScreen)
end

function AugmentsView.refresh(profile: Profile)
	profileNow = profile
	layOut()
	fillCards()
	fillPanel()
end

-- Every frame while the Market shows this view: the time left.
function AugmentsView.frame()
	fillLeft()
end

-- The view opens: on the augment you wear, or the first you can pay for.
function AugmentsView.opened()
	local profile = profileNow
	if not profile then
		return
	end
	local worn = Augments.equipped(profile)
	local best = if worn then worn.id else picked
	for _, def in Config.EVERY_AUGMENT do
		if not Augments.owned(profile, def.id) and payable(profile, def) then
			best = def.id
			break
		end
	end
	picked = best
	fillCards()
	fillPanel()
end

-- Tokens were just exchanged for an augment ("AugmentExchanged"): its
-- picture springs and sparks gold.
function AugmentsView.exchanged(id: string)
	local def = Augments.get(id)
	if not def then
		return
	end
	pick(id)
	Sounds.play("fanfare")
	Motion.bounce(refs.picture, 1.3)
	Flourish.burst(
		Flourish.point(refs.picture, 0.5, 0.5),
		{ count = 22, scale = 0.7, color = tierText(def.tier) }
	)
end

return AugmentsView
