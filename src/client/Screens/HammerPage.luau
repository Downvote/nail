--!strict
-- The Hammer page, after the "Build a Hammer" reference (without its
-- Hammers / Build tabs, and with no title): one sheet; on the left the
-- three slots (Head + Handle + Socket) as cards, each with its material's
-- slab and name and under it what it gives, then a line and
-- Combine and Auto Add; on the right (no divider) the hammer the slots
-- make: its name, stars, a turning preview and Power / Control / Luck.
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
local Format = require(Shared.Logic.Format)
local Build = require(Shared.Logic.Build)
local Parts = require(Shared.Logic.Parts)
local Float = require(Shared.Logic.Flourish)

local Client = script.Parent.Parent
local Forge = require(Client.Forge)
local Actions = require(Client.Actions)
local Sounds = require(Client.Sounds)
local Motion = require(Client.Motion)
local Flourish = require(Client.Flourish)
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

-- the Combine moment: when it was pressed, and when the new hammer began
-- to drop into the preview (and whether it has landed yet)
local COMBINE_WAIT = 4 -- seconds a Combine waits for the server's answer
local combinedAt: number? = nil
local dropAt: number? = nil
local dropLanded = false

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
	local holder, body = Kit.raised(sheet, SHEET, cardRect, 30, `{slot}Slot`, Kit.BUILD)
	-- its name on a tab along the top
	local tab = Kit.box(body, cardRect, cx - 60, SLOT_Y0 + 5, cx + 60, SLOT_Y0 + 52, {
		Name = "Tab",
		BackgroundColor3 = Color3.fromHex("#3E2219"),
		BackgroundTransparency = 1,
		ZIndex = 3,
	})
	Forge.corner(tab, 14)

	Kit.word(
		tab,
		rect(cx - 60, SLOT_Y0 + 5, cx + 60, SLOT_Y0 + 52),
		cx - 50,
		SLOT_Y0 + 14,
		cx + 50,
		SLOT_Y0 + 44,
		{
			Text = Parts.SLOT_NAMES[slot],
			TextColor3 = Kit.PEACH,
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
	local hit = Kit.hit(body, function()
		local profile = profileNow
		if profile then
			Sounds.play("click", 1.5)
			Picker.open(slot, profile, draft)
		end
	end)
	-- the card lifts under the mouse, its plus grows (or its cube turns once)
	Motion.card(holder, hit, {
		icon = plus,
		onEnter = function()
			Forge.turnCube(slab)
		end,
	})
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
	{ icon = "hammer", label = "Power", y0 = 405 },
	{ icon = "crosshair", label = "Control", y0 = 468 },
	{ icon = "clover", label = "Luck", y0 = 531 },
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
	refs.aura = Kit.glow(sheet, SHEET, rect(980, 305, 1320, 675), GOLD, 0.32, 2)
	refs.status = Kit.word(sheet, SHEET, 1010, 693, 1620, 735, {
		TextXAlignment = Enum.TextXAlignment.Center,
		TextColor3 = GOLD,
		ZIndex = 4,
	}, 0)
	refs.summary = Kit.word(sheet, SHEET, 1000, 749, 1630, 790, {
		TextXAlignment = Enum.TextXAlignment.Center,
		TextColor3 = Kit.PEACH,
		RichText = true,
		ZIndex = 4,
	}, 0)
	-- the hammer floats over the floor (the mockups' M3b): a warm pool of
	-- light at its foot (the preview's bottom edge) and a soft shadow on it
	-- that shrinks as it rises; the shadow needs the light to show on the
	-- dark backdrop
	refs.warm =
		Kit.glow(sheet, SHEET, rect(1010, 650, 1290, 775), Color3.fromHex("#FF9A3C"), 0.3, 1)
	refs.shadow =
		Kit.glow(sheet, SHEET, rect(1080, 711, 1220, 737), Color3.fromHex("#0B0604"), 0.7, 2)
	for _, glow in { refs.warm, refs.shadow } do
		-- grown and shrunk round its middle
		glow.Position += UDim2.fromScale(glow.Size.X.Scale / 2, glow.Size.Y.Scale / 2)
		glow.AnchorPoint = Vector2.new(0.5, 0.5)
		Instance.new("UIScale").Parent = glow
	end
	refs.preview = Kit.box(sheet, SHEET, 1000, 282, 1300, 716, { Name = "Preview", ZIndex = 3 })
	refs.values = {}
	for i, spec in STAT_ROWS do
		local y0 = spec.y0
		Kit.icon(spec.icon, sheet, SHEET, 1312, y0 + 2, 1356, y0 + 46)
		Kit.word(sheet, SHEET, 1378, y0 + 6, 1500, y0 + 42, { Text = spec.label, ZIndex = 3 }, 1.8)
		refs.values[i] = Kit.word(sheet, SHEET, 1490, y0 + 5, 1608, y0 + 43, {
			Text = "",
			TextColor3 = GOLD,
			TextXAlignment = Enum.TextXAlignment.Right,
			ZIndex = 3,
		}, 1.8)
		Kit.fade(sheet, SHEET, 1312, 1610, y0 + 54)
	end
end

---------------------------------------------------------------------------
-- Building
---------------------------------------------------------------------------
function HammerPage.build(page: Frame, changed: () -> ())
	root = page
	onChange = changed
	local sheet = Kit.sheet(page, SHEET)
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
				Sounds.play("anvil")
				-- the hammer springs as it is forged: a flash and a burst of
				-- sparks off it and a short shake (the new one drops in when
				-- the server answers)
				Motion.bounce(refs.preview, 1.1)
				Flourish.burst(Flourish.point(refs.preview, 0.5, 0.42), { count = 34 })
				Flourish.shake(refs.preview, 7, 0.32)
				combinedAt = Motion.clock()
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
			-- each slot whose part changes springs as it fills
			for _, slot in Parts.SLOTS do
				if (picks :: any)[slot] ~= (draft :: any)[slot] then
					Motion.bounce(slotViews[slot].slab, 1.15)
				end
			end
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
		view.name.Text = if key then Parts.name(key) else "Choose part"
		view.name.TextColor3 = if key then Kit.CREAM else MUTED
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
end

function HammerPage.refresh(profile: Profile)
	profileNow = profile
	-- the hammer changed (or the draft can't be made any more): start over
	local now = hammerKey(profile)
	local _, why = Build.canSet(profile, draft)
	if draftFrom ~= now or why == "short" or why == "invalid" then
		-- a Combine came back: the new hammer drops into the preview
		local pressed = combinedAt
		if
			draftFrom ~= nil
			and draftFrom ~= now
			and pressed
			and Motion.clock() - pressed < COMBINE_WAIT
		then
			combinedAt = nil
			dropAt = Motion.clock()
			dropLanded = false
		end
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
	local old = Hammers.stats(Hammers.equipped(profile))
	local new = Hammers.stats(draftHammer())
	local changes = {}
	for _, name in { "Power", "Control", "Luck" } do
		local key = string.lower(name)
		local delta = ((new :: any)[key] or 1) - ((old :: any)[key] or 1)
		if math.abs(delta) >= 0.005 then
			local color = if delta > 0 then "#9BE06A" else "#F07A62"
			local value = string.format("%+.2f", delta):gsub("%.00$", ""):gsub("(%..-)0$", "%1")
			table.insert(changes, `<font color="{color}">{name} {value}</font>`)
		end
	end
	refs.status.Text = if can then "Preview" else "Equipped"
	refs.summary.Text = if not can
		then "Choose a part to preview changes"
		elseif #changes == 0 then "Same stats"
		else table.concat(changes, "   ")
	refs.aura.BackgroundColor3 = Forge.rarityText(Hammers.template(draftHammer()).rarity)
	refs.setCombine(can)
	Kit.restyle(refs.combine, refs.combineIcon, if can then "yolk" else "beige")
	Forge.recolorIcon(refs.combineIcon, if can then Kit.INK else Color3.fromHex("#F6EADC"))
	local auto = not sameAs(Build.autoPicks(profile), draft)
	refs.setAuto(auto)
	Picker.update(profile, draft)
end

-- The page opens (the draft carries on from last time, if the hammer is
-- the same).
function HammerPage.inspect(slot: Slot, key: string)
	local profile = profileNow
	if profile then
		Picker.open(slot, profile, draft, key)
	end
end

function HammerPage.opened()
	Picker.close(true)
end

-- Turns the preview while the page shows (and the Picker isn't in its
-- place).
function HammerPage.frame(t: number)
	local visible = root ~= nil and root.Visible and not Picker.isOpen()
	Forge.turn(shown, visible, t, 0.6, 0.6)
	local current = shown
	if not (visible and current) then
		return
	end
	-- it floats: up and down on a slow breath, its shadow shrinking and
	-- the warm light under it swelling a little as it rises
	local up, _, shadowScale = Float.float(t)
	local fall = 0
	local started = dropAt
	if started then
		-- a new hammer from Combine drops in from above and settles,
		-- raising dust where it lands
		local since = Motion.clock() - started
		local over, _, done = Float.drop(since)
		fall = over
		if not dropLanded and since >= Float.DROP.time then
			dropLanded = true
			Sounds.play("stoneTap", 0.8)
			local floor = Flourish.point(refs.shadow)
			Flourish.dust(floor, refs.preview.AbsoluteSize.X * 0.9)
		end
		if done then
			dropAt = nil
		end
	end
	current.viewport.Position = UDim2.fromScale(0.5, 0.5 - up - fall)
	local shadow = refs.shadow:FindFirstChildOfClass("UIScale")
	if shadow then
		-- while dropping the shadow is small (the hammer is high) and grows
		-- as it comes down
		shadow.Scale = shadowScale * (1 - 0.45 * math.min(fall, 1))
	end
	local warm = refs.warm:FindFirstChildOfClass("UIScale")
	if warm then
		warm.Scale = 1 + 3 * up
	end
end

return HammerPage
