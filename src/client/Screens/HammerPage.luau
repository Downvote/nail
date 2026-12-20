--!strict
-- The Hammer page, after the "Build a Hammer" reference: on the left the
-- three slots (Head, Handle, Socket) standing on the scene with no boxes,
-- each its word over a picture of the part itself in its material, its
-- material's name and what it gives under it, then a gold line and
-- Combine and Auto Add; on the right the hammer the slots make: its big
-- name, stars, and the hammer leaning over a teal blueprint, Equipped (or
-- Preview) and what changes under it.
--
-- The slots hold a draft: tapping one opens the Picker on it (in the
-- sheet's place, the sheet hiding until it closes), and Auto Add
-- fills them with the best parts you have (Build.autoPicks). Nothing
-- changes until Combine, which sends the draft to the server (Build.set):
-- the hammer's old parts go back into your materials and the draft's come
-- out. The draft starts as the hammer you have, and starts over whenever
-- that changes (a Combine coming back, say).
--
-- Placed in the reference's own whole-screen pixels (Kit.fromScreen).

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Shared
local Config = require(Shared.Config)
local Types = require(Shared.Types)
local Hammers = require(Shared.Logic.Hammers)
local Build = require(Shared.Logic.Build)
local Parts = require(Shared.Logic.Parts)
local Float = require(Shared.Logic.Flourish)

local Client = script.Parent.Parent
local Forge = require(Client.Forge)
local UI = require(Client.UI)
local Actions = require(Client.Actions)
local Motion = require(Client.Motion)
local Flourish = require(Client.Flourish)
local Kit = require(script.Parent.Kit)
local Picker = require(script.Parent.Picker)
local TexturePreload = require(Client.Controllers.TexturePreload)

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
local STARS_MAX = 18 -- one a rarity (Config.RARITIES)

-- a box in the reference's whole-screen pixels, in the sheet's
local function onScreen(x0: number, y0: number, x1: number, y1: number): Rect
	return Kit.fromScreen(PLACE, SHEET, x0, y0, x1, y1)
end

-- the slots' middles across the reference, and their parts' pictures
local SLOT_X: { [Slot]: number } = { head = 400, handle = 670, socket = 944 }
local PICTURE_W, PICTURE_Y0, PICTURE_Y1 = 230, 322, 512
local PICTURE_ASPECT = PICTURE_W / (PICTURE_Y1 - PICTURE_Y0)
-- a round soft dark patch (Forge.shade) behind each slot's part, centred
-- on its picture: DISC across, reaching pad of that past it, its fade the
-- whole radius (request: "add round featherboxing behind each of the parts")
local DISC, DISC_Y = 190, (PICTURE_Y0 + PICTURE_Y1) / 2
local PART_SHADE = { pad = 0.22, feather = 1, strength = 0.55 }

type SlotView = {
	body: Frame,
	picture: Frame,
	plus: Frame,
	name: TextLabel,
	stat: TextLabel,
	shownKey: string?,
	viewport: ViewportFrame?,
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
	if key then
		TexturePreload.want({ key })
	end
	onChange()
end

---------------------------------------------------------------------------
-- The slots
---------------------------------------------------------------------------
local function buildSlot(sheet: Frame, slot: Slot)
	local cx = SLOT_X[slot]
	-- the whole slot (word, picture, name) is what you tap; nothing frames it
	local area = onScreen(cx - 128, 268, cx + 128, 548)
	local body = Kit.box(sheet, SHEET, area.x0, area.y0, area.x1, area.y1, {
		Name = `{slot}Slot`,
		ZIndex = 3,
	})
	local function at(x0: number, y0: number, x1: number, y1: number): Rect
		return onScreen(x0, y0, x1, y1)
	end
	local word = at(cx - 100, 274, cx + 100, 312)
	Kit.word(body, area, word.x0, word.y0, word.x1, word.y1, {
		Name = "Slot",
		Text = Parts.SLOT_NAMES[slot],
		TextColor3 = CREAM,
		TextXAlignment = Enum.TextXAlignment.Center,
		ZIndex = 4,
	}, 1.8)
	local disc = at(cx - DISC / 2, DISC_Y - DISC / 2, cx + DISC / 2, DISC_Y + DISC / 2)
	local back = Kit.box(body, area, disc.x0, disc.y0, disc.x1, disc.y1, {
		Name = "Back",
		ZIndex = 3,
	})
	UI.new("UIAspectRatioConstraint", { AspectRatio = 1, Parent = back })
	Forge.shade(back, PART_SHADE.pad, PART_SHADE.feather, PART_SHADE.strength)
	local pic = at(cx - PICTURE_W / 2, PICTURE_Y0, cx + PICTURE_W / 2, PICTURE_Y1)
	local picture = Kit.box(body, area, pic.x0, pic.y0, pic.x1, pic.y1, {
		Name = "Picture",
		ZIndex = 4,
	})
	local mark = at(cx - 34, 383, cx + 34, 451)
	local plus = Kit.icon("plus", body, area, mark.x0, mark.y0, mark.x1, mark.y1, MUTED)
	local nameAt = at(cx - 140, 509, cx + 140, 547)
	local name = Kit.word(body, area, nameAt.x0, nameAt.y0, nameAt.x1, nameAt.y1, {
		Name = "Part",
		Text = "",
		TextXAlignment = Enum.TextXAlignment.Center,
		ZIndex = 4,
	}, 1.8)
	local hit = Kit.hit(body, function()
		local profile = profileNow
		if profile then
			Picker.open(slot, profile, draft)
		end
	end)
	-- the slot lifts under the mouse, its plus grows
	Motion.card(body, hit, { icon = plus })
	-- what it gives, under its name
	local statAt = at(cx - 150, 560, cx + 150, 602)
	local stat = Kit.word(sheet, SHEET, statAt.x0, statAt.y0, statAt.x1, statAt.y1, {
		Name = `{slot}Stat`,
		Text = "",
		RichText = true,
		TextXAlignment = Enum.TextXAlignment.Center,
		ZIndex = 3,
	}, 1.8)
	slotViews[slot] = {
		body = body,
		picture = picture,
		plus = plus,
		name = name,
		stat = stat,
		shownKey = nil,
		viewport = nil,
	}
end

---------------------------------------------------------------------------
-- The hammer the slots make
---------------------------------------------------------------------------
-- the hammer over its blueprint, as the reference has it
local PREVIEW_AT = { 1110, 196, 1510, 726 }

local function buildHammer(sheet: Frame)
	local nameAt = onScreen(1040, 96, 1630, 172)
	refs.name = Forge.display(
		Forge.box(SHEET, nameAt.x0, nameAt.y0, nameAt.x1, nameAt.y1, {
			Name = "HammerName",
			Text = "",
			TextColor3 = CREAM,
			TextXAlignment = Enum.TextXAlignment.Center,
			ZIndex = 3,
			Parent = sheet,
		}),
		{ outline = 2, depth = 4, shadow = 4, shadowTransparency = 0.45 }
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
	-- (no teal blueprint behind it: request "remove the blueprint marking")
	local statusAt = onScreen(1100, 686, 1580, 740)
	refs.status = Kit.word(sheet, SHEET, statusAt.x0, statusAt.y0, statusAt.x1, statusAt.y1, {
		TextXAlignment = Enum.TextXAlignment.Center,
		TextColor3 = GOLD,
		ZIndex = 4,
	}, 2)
	local summaryAt = onScreen(1050, 746, 1640, 788)
	refs.summary = Kit.word(sheet, SHEET, summaryAt.x0, summaryAt.y0, summaryAt.x1, summaryAt.y1, {
		TextXAlignment = Enum.TextXAlignment.Center,
		TextColor3 = CREAM,
		RichText = true,
		ZIndex = 4,
	}, 1.6)
	-- the hammer floats; these mark its foot (where a Combine's hammer
	-- lands in dust) and keep its breath's shadow, unseen: the reference
	-- has no pool of light or shadow under it
	local foot = onScreen(1230, 700, 1390, 724)
	refs.warm = Kit.glow(
		sheet,
		SHEET,
		rect(foot.x0 - 40, foot.y0 - 30, foot.x1 + 40, foot.y1 + 30),
		Color3.fromHex("#FF9A3C"),
		0.3,
		1
	)
	refs.shadow = Kit.glow(sheet, SHEET, foot, Color3.fromHex("#0B0604"), 0.7, 2)
	for _, glow in { refs.warm, refs.shadow } do
		glow.Visible = false
		-- grown and shrunk round its middle
		glow.Position += UDim2.fromScale(glow.Size.X.Scale / 2, glow.Size.Y.Scale / 2)
		glow.AnchorPoint = Vector2.new(0.5, 0.5)
		Instance.new("UIScale").Parent = glow
	end
	local box = onScreen(table.unpack(PREVIEW_AT))
	refs.preview =
		Kit.box(sheet, SHEET, box.x0, box.y0, box.x1, box.y1, { Name = "Preview", ZIndex = 3 })
	refs.previewAspect = (box.x1 - box.x0) / (box.y1 - box.y0)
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
	-- no plus between the slots (request: "remove the + inbetween the parts")
	local line = onScreen(258, 632, 1040, 632)
	Kit.rule(sheet, SHEET, line.x0, line.x1, line.y0)

	refs.combine, refs.combineIcon, refs.setCombine = Kit.pill(
		sheet,
		SHEET,
		onScreen(283, 677, 755, 783),
		"Combine",
		"yolk",
		function()
			local profile = profileNow
			if profile and Build.canSet(profile, draft) then
				-- the hammer springs as it is forged: a flash and a burst of
				-- sparks off it and a short shake (the new one drops in when
				-- the server answers). No sound (request: "Remove the sound
				-- when combining hammer").
				Motion.bounce(refs.preview, 1.1)
				Flourish.burst(Flourish.point(refs.preview, 0.5, 0.42), { count = 34 })
				Flourish.shake(refs.preview, 7, 0.32)
				combinedAt = Motion.clock()
				Actions.combine(table.clone(draft))
			end
		end,
		30,
		"anvil",
		onScreen(362, 698, 438, 762),
		onScreen(456, 696, 686, 764)
	)
	refs.auto, refs.autoIcon, refs.setAuto = Kit.pill(
		sheet,
		SHEET,
		onScreen(790, 691, 1015, 768),
		"Auto Add",
		"chip",
		function()
			local profile = profileNow
			if not profile then
				return
			end
			local picks = Build.autoPicks(profile)
			if sameAs(picks, draft) then
				return
			end
			-- each slot whose part changes springs as it fills
			for _, slot in Parts.SLOTS do
				if (picks :: any)[slot] ~= (draft :: any)[slot] then
					Motion.bounce(slotViews[slot].picture, 1.15)
				end
			end
			draft = picks
			local keys: { string } = {}
			for _, slot in Parts.SLOTS do
				local key = (picks :: any)[slot]
				if type(key) == "string" then
					table.insert(keys, key)
				end
			end
			TexturePreload.want(keys)
			onChange()
		end,
		18,
		"spark4",
		onScreen(806, 708, 850, 752),
		onScreen(860, 710, 998, 748)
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
	local hammer = draftHammer()
	for _, slot in Parts.SLOTS do
		local view = slotViews[slot]
		local key = (draft :: any)[slot] :: string?
		view.plus.Visible = key == nil
		view.picture.Visible = key ~= nil
		-- the part itself in its material, made again only when it changes
		if key and view.shownKey ~= key then
			local old = view.viewport
			if old then
				old:Destroy()
			end
			view.viewport = Forge.showPart(hammer, slot, PICTURE_ASPECT, {
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = UDim2.fromScale(0.5, 0.5),
				Size = UDim2.fromScale(1, 1),
				ZIndex = 4,
				Parent = view.picture,
			})
			view.shownKey = key
		end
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
	-- the stars in a row under the name, centred as the reference's
	local order = math.min(STARS_MAX, Hammers.rarityOrder(hammer))
	-- smaller stars for the rarest, so a row of 18 (Omnipotent) is no wider
	-- than about 432 px of the reference
	local size = if order > 8 then math.min(34, math.floor(432 / order)) else 40
	local left = 1330 - order * size / 2
	for i, star in refs.stars do
		star.Visible = i <= order
		if i <= order then
			local x = left + (i - 1) * size
			local box = onScreen(x + 2, 170, x + size - 2, 170 + size - 4)
			star.Position, star.Size = Forge.at(SHEET, box.x0, box.y0, box.x1, box.y1)
		end
	end
	shown = Forge.reshow(shown, hammer, refs.previewAspect, {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(1, 1),
		ZIndex = 3,
		Parent = refs.preview,
	})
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
