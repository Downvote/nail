--!strict
-- The Hammer page, after the "Build a Hammer" reference (without its
-- Hammers / Build tabs): one sheet, the hammer icon and then the title; on
-- the left the three slots (Head + Handle + Socket) as cards, each with its
-- material's slab and name and under it what it gives, then a line and
-- Combine and Auto Add; on the right (no divider) the hammer the slots
-- make: its name, stars, a turning preview, Power / Control / Luck, and
-- its ability with what it does.
--
-- The slots hold a draft: tapping one opens the Picker on it (in the
-- sheet's place, the sheet hiding until it closes), and Auto Add
-- fills them with the best parts you have (Build.autoPicks). Nothing
-- changes until Combine, which sends the draft to the server (Build.set):
-- the hammer's old parts go back into your materials and the draft's come
-- out. The draft starts as the hammer you have, and starts over whenever
-- that changes (a Combine coming back, say).
--
-- Built in the reference's own pixels, then scaled up evenly to the width
-- the Materials sheet has.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Shared
local Config = require(Shared.Config)
local Types = require(Shared.Types)
local Hammers = require(Shared.Logic.Hammers)
local Effects = require(Shared.Logic.Effects)
local Format = require(Shared.Logic.Format)
local Build = require(Shared.Logic.Build)
local Parts = require(Shared.Logic.Parts)

local Client = script.Parent.Parent
local Forge = require(Client.Forge)
local Actions = require(Client.Actions)
local Sounds = require(Client.Sounds)
local Kit = require(script.Parent.Kit)
local Picker = require(script.Parent.Picker)

type Profile = Types.Profile
type Slot = Types.Slot
type Picks = Build.Picks
type HammerData = Types.HammerData
type Rect = Forge.Rect

local HammerPage = {}

local rect = Forge.rect
local CREAM, MUTED, GOLD = Kit.CREAM, Kit.MUTED, Kit.GOLD
local SUB = Color3.fromHex("#CDAEA3")

-- the sheet where the reference has it, and where it stands on the stage
-- (as wide as the Materials sheet, the same shape as the reference's)
local SHEET = rect(168, 135, 1655, 845)
local SCALE = (1635 - 38) / (SHEET.x1 - SHEET.x0)
local PLACE =
	rect(38, 417 - (SHEET.y1 - SHEET.y0) * SCALE / 2, 1635, 417 + (SHEET.y1 - SHEET.y0) * SCALE / 2)
local STARS_MAX = 10

-- the slot cards' centres
local SLOT_X: { [Slot]: number } = { head = 324, handle = 593, socket = 859 }
local SLOT_W = 200
local SLOT_Y0, SLOT_Y1 = 318, 548

type SlotView = {
	body: Frame,
	slab: Frame,
	plus: Frame,
	name: TextLabel,
	stat: TextLabel,
}

local draft: Picks = {}
local draftFrom: string? = nil -- the hammer the draft started from
local profileNow: Profile? = nil

local refs: { [string]: any } = {}
local slotViews: { [Slot]: SlotView } = {}
local shown: Forge.Shown? = nil
local root: Frame
local onChange: () -> () = function() end

-- The hammer's parts as a key ("" for an empty slot).
local function hammerKey(profile: Profile): string
	local out = {}
	for _, slot in Parts.SLOTS do
		local key = (profile.hammer :: any)[slot]
		table.insert(out, if Parts.valid(key) then key else "")
	end
	return table.concat(out, "|")
end

local function sameAs(a: Picks, b: Picks): boolean
	for _, slot in Parts.SLOTS do
		if (a :: any)[slot] ~= (b :: any)[slot] then
			return false
		end
	end
	return true
end

-- The draft as a hammer, to show (an empty slot works as the starter's).
local function draftHammer(): HammerData
	local parts = Build.parts(draft :: any)
	return { id = Build.MAIN_ID, head = parts.head, handle = parts.handle, socket = parts.socket }
end

local function choose(slot: Slot, key: string?)
	(draft :: any)[slot] = key
	onChange()
end

---------------------------------------------------------------------------
-- The slots
---------------------------------------------------------------------------
local function buildSlot(sheet: Frame, slot: Slot)
	local cx = SLOT_X[slot]
	local x0, x1 = cx - SLOT_W / 2, cx + SLOT_W / 2
	local cardRect = rect(x0, SLOT_Y0, x1, SLOT_Y1)
	local _, body = Kit.raised(sheet, SHEET, cardRect, 30, `{slot}Slot`, Kit.BUILD)
	-- its name on a tab along the top
	local tab = Kit.box(body, cardRect, cx - 60, SLOT_Y0 + 5, cx + 60, SLOT_Y0 + 52, {
		Name = "Tab",
		BackgroundColor3 = Color3.fromHex("#3E2219"),
		BackgroundTransparency = 0.1,
		ZIndex = 3,
	})
	Forge.corner(tab, 14)
	Forge.stroke(tab, Kit.RULE, 2)
	Kit.word(
		tab,
		rect(cx - 60, SLOT_Y0 + 5, cx + 60, SLOT_Y0 + 52),
		cx - 50,
		SLOT_Y0 + 14,
		cx + 50,
		SLOT_Y0 + 44,
		{
			Text = Parts.SLOT_NAMES[slot],
			TextXAlignment = Enum.TextXAlignment.Center,
			ZIndex = 4,
		},
		1.6
	)
	local slab = Kit.box(body, cardRect, cx - 86, 386, cx + 86, 490, { Name = "Slab", ZIndex = 3 })
	local plus = Kit.icon("plus", body, cardRect, cx - 28, 410, cx + 28, 466, MUTED)
	local name = Kit.word(body, cardRect, cx - 94, 500, cx + 94, 532, {
		Name = "Part",
		Text = "",
		TextXAlignment = Enum.TextXAlignment.Center,
		ZIndex = 4,
	}, 1.7)
	Kit.hit(body, function()
		local profile = profileNow
		if profile then
			Sounds.play("click", 1.5)
			Picker.open(slot, profile, draft)
		end
	end)
	-- what it gives, under the card
	local stat = Kit.word(sheet, SHEET, cx - 130, 571, cx + 130, 609, {
		Name = `{slot}Stat`,
		Text = "",
		RichText = true,
		TextXAlignment = Enum.TextXAlignment.Center,
		ZIndex = 3,
	}, 1.8)
	slotViews[slot] = { body = body, slab = slab, plus = plus, name = name, stat = stat }
end

---------------------------------------------------------------------------
-- The hammer the slots make
---------------------------------------------------------------------------
local STAT_ROWS: { { icon: string, label: string, y0: number } } = {
	{ icon = "hammer", label = "Power", y0 = 330 },
	{ icon = "crosshair", label = "Control", y0 = 393 },
	{ icon = "clover", label = "Luck", y0 = 456 },
}

local function buildHammer(sheet: Frame)
	refs.name = Forge.display(
		Forge.box(SHEET, 1020, 186, 1615, 240, {
			Name = "HammerName",
			Text = "",
			TextColor3 = CREAM,
			TextXAlignment = Enum.TextXAlignment.Center,
			ZIndex = 3,
			Parent = sheet,
		}),
		{ outline = 1.5, shadow = 3, shadowTransparency = 0.45 }
	)
	refs.stars = {}
	for i = 1, STARS_MAX do
		refs.stars[i] = Forge.icon("star", {
			Name = `Star{i}`,
			Color = Forge.ICON_GOLD,
			ZIndex = 3,
			Visible = false,
			Parent = sheet,
		})
	end
	refs.preview = Kit.box(sheet, SHEET, 1000, 282, 1300, 716, { Name = "Preview", ZIndex = 3 })
	refs.values = {}
	refs.rows = {}
	for i, spec in STAT_ROWS do
		local y0 = spec.y0
		table.insert(refs.rows, Kit.icon(spec.icon, sheet, SHEET, 1312, y0 + 2, 1356, y0 + 46))
		table.insert(
			refs.rows,
			Kit.word(
				sheet,
				SHEET,
				1378,
				y0 + 6,
				1500,
				y0 + 42,
				{ Text = spec.label, ZIndex = 3 },
				1.8
			)
		)
		refs.values[i] = Kit.word(sheet, SHEET, 1490, y0 + 5, 1608, y0 + 43, {
			Text = "",
			TextColor3 = GOLD,
			TextXAlignment = Enum.TextXAlignment.Right,
			ZIndex = 3,
		}, 1.8)
		table.insert(refs.rows, refs.values[i])
		Kit.fade(sheet, SHEET, 1312, 1610, y0 + 54)
	end
	-- its ability: the name, and under it what it does (no box: a gold rule
	-- over it, as the reference has)
	local abilityRect = rect(1165, 560, 1620, 720)
	Kit.rule(sheet, SHEET, 1170, 1615, 552)
	local ability =
		Kit.box(sheet, SHEET, abilityRect.x0, abilityRect.y0, abilityRect.x1, abilityRect.y1, {
			Name = "Ability",
			ZIndex = 3,
		})
	Kit.icon("spark4", ability, abilityRect, 1190, 578, 1234, 622, Forge.ICON_GOLD)
	refs.ability = Kit.word(ability, abilityRect, 1248, 582, 1600, 620, {
		Text = "",
		RichText = true,
		ZIndex = 4,
	}, 1.8)
	refs.abilityText = Kit.word(ability, abilityRect, 1192, 632, 1598, 706, {
		Name = "Does",
		Text = "",
		TextColor3 = SUB,
		TextWrapped = true,
		TextYAlignment = Enum.TextYAlignment.Top,
		FontFace = Forge.Fonts.soft,
		ZIndex = 4,
	}, 1)
	Forge.textSize(refs.abilityText, 25)
end

---------------------------------------------------------------------------
-- Building
---------------------------------------------------------------------------
function HammerPage.build(page: Frame, changed: () -> ())
	root = page
	onChange = changed
	local sheet = Kit.sheet(page, SHEET)
	-- the hammer icon, then the title
	local titleIcon = Kit.icon("hammer", sheet, SHEET, 206, 172, 272, 238)
	local title = Forge.display(
		Forge.box(SHEET, 288, 168, 842, 242, {
			Name = "Title",
			Text = "Build a Hammer",
			TextColor3 = CREAM,
			ZIndex = 3,
			Parent = sheet,
		}),
		{ outline = 0, shadow = 3, shadowTransparency = 0.45 }
	)
	Kit.rule(sheet, SHEET, 196, 880, 262)

	for _, slot in Parts.SLOTS do
		buildSlot(sheet, slot)
	end
	for _, x in { 459, 726 } do
		Kit.icon("plus", sheet, SHEET, x - 20, 415, x + 20, 455, CREAM)
	end
	Kit.rule(sheet, SHEET, 220, 962, 650)

	refs.combine, refs.combineIcon, refs.setCombine = Kit.pill(
		sheet,
		SHEET,
		rect(220, 694, 713, 800),
		"Combine",
		"yolk",
		function()
			local profile = profileNow
			if profile and Build.canSet(profile, draft) then
				Sounds.play("click", 1.7)
				Actions.combine(table.clone(draft))
			else
				Sounds.play("click", 0.8)
			end
		end,
		32,
		"anvil",
		rect(307, 716, 383, 780),
		rect(401, 714, 621, 782)
	)
	refs.auto, refs.autoIcon, refs.setAuto = Kit.pill(
		sheet,
		SHEET,
		rect(742, 707, 962, 787),
		"Auto Add",
		"chip",
		function()
			local profile = profileNow
			if not profile then
				return
			end
			local picks = Build.autoPicks(profile)
			if sameAs(picks, draft) then
				Sounds.play("click", 0.8)
				return
			end
			Sounds.play("click", 1.6)
			draft = picks
			onChange()
		end,
		26,
		"spark4",
		rect(764.5, 726, 806.5, 768),
		rect(820.5, 729, 942.5, 765)
	)
	Forge.recolorIcon(refs.autoIcon, Forge.ICON_GOLD)
	buildHammer(sheet)
	-- soft dark patches behind the lettering, as the references paint them,
	-- each fitted to what it backs
	Kit.shadeFit(sheet, { titleIcon, title }, 0.7, 48)
	local stats: { GuiObject } = {}
	for _, slot in Parts.SLOTS do
		table.insert(stats, slotViews[slot].stat)
	end
	Kit.shadeFit(sheet, stats, 0.65, 30)
	local column: { GuiObject } = { refs.name, refs.ability, refs.abilityText }
	for _, star in refs.stars do
		table.insert(column, star)
	end
	for _, row in refs.rows do
		table.insert(column, row)
	end
	Kit.shadeFit(sheet, column, 0.7, 56)
	Kit.moveTo(sheet, PLACE)
	Picker.build(page, choose, PLACE, sheet)
end

---------------------------------------------------------------------------
-- Refreshing
---------------------------------------------------------------------------
local function showSlots()
	for _, slot in Parts.SLOTS do
		local view = slotViews[slot]
		local key = (draft :: any)[slot] :: string?
		view.plus.Visible = key == nil
		view.slab.Visible = key ~= nil
		Kit.slab(view.slab, key, 1.65, true)
		view.name.Text = if key then Parts.name(key) else "Empty"
		view.name.TextColor3 = if key then Kit.nameColor(key) else MUTED
		-- an empty slot works as the starter's part: say what that gives
		local part = key or (Config.STARTER_BUILD :: any)[slot] :: string
		local iconName, statName, _, value = Kit.stat(part, slot)
		view.stat.Text =
			`{statName}  <font color="{Kit.hex(if key then GOLD else MUTED)}">{value}</font>`
		Forge.textIcon(view.stat, iconName, { Color = CREAM })
	end
end

local function showHammer()
	local hammer = draftHammer()
	local template = Hammers.template(hammer)
	refs.name.Text = template.name
	local order = math.min(STARS_MAX, Hammers.rarityOrder(hammer))
	local size = if order > 8 then 27 else 32
	local left = 1316 - order * size / 2
	for i, star in refs.stars do
		star.Visible = i <= order
		if i <= order then
			local x = left + (i - 1) * size
			star.Position, star.Size = Forge.at(SHEET, x + 1, 248, x + size - 1, 248 + size - 2)
		end
	end
	shown = Forge.reshow(shown, hammer, 300 / 434, {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(1, 1),
		ZIndex = 3,
		Parent = refs.preview,
	})
	local stats = template.stats
	refs.values[1].Text = Format.number(stats.power)
	refs.values[2].Text = Kit.times(stats.control)
	refs.values[3].Text = Kit.times(stats.luck)
	local title = Effects.title(template.effects, template.effectName)
	refs.ability.Text = if title
		then `Ability: <font color="{Kit.hex(GOLD)}">{title}</font>`
		else "Ability: None"
	refs.abilityText.Text = if title
		then Kit.describe(template.effects)
		else "Put a material with an ability in the Socket to give your hammer one."
end

function HammerPage.refresh(profile: Profile)
	profileNow = profile
	-- the hammer changed (or the draft can't be made any more): start over
	local now = hammerKey(profile)
	local _, why = Build.canSet(profile, draft)
	if draftFrom ~= now or why == "short" or why == "invalid" then
		draftFrom = now
		draft = {}
		for _, slot in Parts.SLOTS do
			local key = (profile.hammer :: any)[slot]
			if Parts.valid(key) then
				(draft :: any)[slot] = key
			end
		end
	end
	showSlots()
	showHammer()
	local can = Build.canSet(profile, draft)
	refs.setCombine(can)
	Kit.restyle(refs.combine, refs.combineIcon, if can then "yolk" else "beige")
	Forge.recolorIcon(refs.combineIcon, if can then Kit.INK else Color3.fromHex("#F6EADC"))
	local auto = not sameAs(Build.autoPicks(profile), draft)
	refs.setAuto(auto)
	Picker.update(profile, draft)
end

-- The page opens (the draft carries on from last time, if the hammer is
-- the same).
function HammerPage.opened()
	Picker.close()
end

-- Turns the preview while the page shows (and the Picker isn't in its
-- place).
function HammerPage.frame(t: number)
	Forge.turn(shown, root ~= nil and root.Visible and not Picker.isOpen(), t, 0.6, 0.6)
end

return HammerPage
