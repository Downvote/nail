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
-- A "?" at the end of the tokens' row, and each token's own spot, tells in
-- a tooltip where tokens come from (request: "make a tooltip in the
-- augument market").
--
-- An augment that isn't yours is dim until you can pay for it; the one
-- you wear glows gold. Every button only asks (Actions); the server
-- decides (Systems/Augments).

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Shared
local Config = require(Shared.Config)
local Types = require(Shared.Types)
local Format = require(Shared.Logic.Format)
local Augments = require(Shared.Logic.Augments)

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
local CARD_TOP, CARD_PITCH = 270, 203
local CARD_W, CARD_H = 176, 194
local PICTURE = 128
-- the "?" after the last token (a thumb's room round it), and what the
-- tooltip says (the user's words)
local HELP = rect(1024, 176, 1112, 264)
local HELP_MARK = 26 -- how far in from HELP's edge its dark spot starts
local TOKENS_LINE = "Augment Tokens appear sometimes with chances not affected by luck or power."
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

local function tierText(tier: string): Color3
	local style = BannerStyles.tokens[tier]
	return if style then Color3.fromHex(style.spark) else CREAM
end

-- What an augment costs, the rarer token first.
local function lots(def: AugmentDef): { { token: MaterialDef, count: number } }
	local out = {}
	for i = #Config.TOKENS, 1, -1 do
		local token = Config.TOKENS[i]
		local count = def.cost[token.id]
		if count then
			table.insert(out, { token = token, count = count })
		end
	end
	return out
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
	local can = Augments.affords(profile, def)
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
	elseif Augments.affords(profile, def) then
		Actions.exchangeAugment(def.id)
	end
end

local function buildPanel(
	view: Frame,
	sheet: Rect,
	onScreen: (number, number, number, number) -> Rect
)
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
		local lit = owned or Augments.affords(profile, def)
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
	onScreen: (number, number, number, number) -> Rect,
	def: AugmentDef,
	x: number,
	y: number
)
	local at = onScreen(x, y, x + CARD_W, y + CARD_H)
	local holder = Kit.box(view, sheet, at.x0, at.y0, at.x1, at.y1, {
		Name = def.id,
		ZIndex = 2,
	})
	local C = rect(0, 0, CARD_W, CARD_H)
	local middle = CARD_W / 2
	local glow = Kit.glow(holder, C, rect(middle - 112, -42, middle + 112, 182), GOLD, 0.75, 2)
	glow.Visible = false
	local picture = Forge.picture(
		def.id,
		Forge.box(
			C,
			middle - PICTURE / 2,
			6,
			middle + PICTURE / 2,
			6 + PICTURE,
			{ ZIndex = 4, Parent = holder }
		)
	)
	local name = Kit.word(holder, C, 5, 143, CARD_W - 5, 171, {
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
local function explain(gui: GuiObject, title: string?, color: Color3?)
	Tooltip.attach(gui, function(): Tooltip.Content?
		return { title = title, color = color, line = TOKENS_LINE }
	end)
end

-- Builds the view in `view` (a frame filling the Market's sheet, `sheet`
-- its pixels); `onScreen` puts a box of the references' whole-screen
-- pixels in the sheet's.
function AugmentsView.build(
	view: Frame,
	sheet: Rect,
	onScreen: (number, number, number, number) -> Rect
)
	for i, token in Config.TOKENS do
		local x = LEFT + (i - 1) * PITCH
		-- the token and how many you hold
		local at = onScreen(x, TOKEN_Y0, x + CARD_W, TOKEN_Y1)
		local head = Kit.box(view, sheet, at.x0, at.y0, at.x1, at.y1, {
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
		explain(head, token.name, tierText(token.token :: string))
		local row = 0
		for _, def in Config.AUGMENTS do
			if def.tier == token.token then
				buildCard(view, sheet, onScreen, def, x, CARD_TOP + row * CARD_PITCH)
				row += 1
			end
		end
	end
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
	explain(help)
	buildPanel(view, sheet, onScreen)
end

function AugmentsView.refresh(profile: Profile)
	profileNow = profile
	fillCards()
	fillPanel()
end

-- The view opens: on the augment you wear, or the first you can pay for.
function AugmentsView.opened()
	local profile = profileNow
	if not profile then
		return
	end
	local worn = Augments.equipped(profile)
	local best = if worn then worn.id else picked
	for _, def in Config.AUGMENTS do
		if not Augments.owned(profile, def.id) and Augments.affords(profile, def) then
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
