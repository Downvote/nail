--!strict
-- The plot's page (the backpack), opened from the hotbar out on your plot.
-- In the other pages' dress, standing on the blurred scene, with filter
-- pills for its sections:
--   Blocks   the materials you hold, most first; pick one to hold it
--   Items    what you have crafted: hold it, wear it, or turn a wand on
--   Craft    every recipe, what it takes and just which slabs it would use
--   Paint    the painter's colours, and every material you've found
--   Plot     how big your plot is, the next size, and whose plots to visit
-- The server decides everything (Systems/Sandbox); this only asks.
--
-- Built in the references' own pixels (1672 x 941), like the other pages.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Shared
local Config = require(Shared.Config)
local Net = require(Shared.Net)
local Rules = require(Shared.SandboxRules)
local Items = require(Shared.SandboxItems)
local Format = require(Shared.Logic.Format)
local Crafting = require(Shared.Logic.Crafting)

local Client = script.Parent.Parent
local State = require(Client.State)
local Actions = require(Client.Actions)
local UI = require(Client.UI)
local Forge = require(Client.Forge)
local Motion = require(Client.Motion)
local Flourish = require(Client.Flourish)
local Sounds = require(Client.Sounds)
local ItemIcon = require(Client.ItemIcon)
local World = require(Client.Sandbox.World)
local Build = require(Client.Sandbox.Build)
local Works = require(Client.Sandbox.Works)
local Kit = require(script.Parent.Kit)

local SandboxPage = {}

local rect = Forge.rect
local CREAM, PEACH, MUTED, GOLD = Kit.CREAM, Kit.PEACH, Kit.MUTED, Kit.GOLD
local SHORT = Color3.fromHex("#E8786A") -- what is missing

local SHEET = rect(38, 30, 1635, 898)
local PLACE = rect(38, -87, 1635, 781)
local CARD = rect(0, 0, 226, 190)
local DETAIL = rect(1036, 222, 1620, 892)
local ROW = rect(0, 0, 760, 84)

export type Section = "blocks" | "items" | "craft" | "paint" | "plot"
local SECTIONS: { { id: Section, text: string, x0: number, x1: number } } = {
	{ id = "blocks", text = "Blocks", x0 = 67, x1 = 213 },
	{ id = "items", text = "Items", x0 = 227, x1 = 361 },
	{ id = "craft", text = "Craft", x0 = 375, x1 = 509 },
	{ id = "paint", text = "Paint", x0 = 523, x1 = 657 },
	{ id = "plot", text = "Plot", x0 = 671, x1 = 793 },
}
local FAMILIES: { [string]: string } = {
	wood = "wood",
	stone = "stone",
	metal = "metal",
	gem = "gem",
	organic = "organic",
	elemental = "elemental",
	cosmic = "cosmic",
}
local CLEAN = "clean" -- the paint card that takes paint off

local section: Section = "blocks"
local query = ""
local picked: { [string]: string } = {} -- in each section
local dirty = false
local shownAt = 0
-- the waystone the page was opened at, while it is: its plot and cell
local gate: { site: World.Site, home: number }? = nil

local refs: { [string]: any } = {}
local pills: { [Section]: TextButton } = {}
local slider: Forge.Slider
local grid: Kit.Grid
local plots: Kit.Grid
-- worked out once a refresh: the stash by family, and the benches standing
local sorted: { [string]: { string } } = {}
local benches: { [string]: boolean } = {}

local REDEAL: Motion.ShowOptions = { maxDelay = 0.2, duration = 0.3 }
local RESHOW: Motion.ShowOptions = { rise = 0.012, maxDelay = 0.1, duration = 0.26 }

local refresh: () -> ()

---------------------------------------------------------------------------
-- What shows
---------------------------------------------------------------------------
local function matches(name: string): boolean
	return query == "" or string.find(string.lower(name), query, 1, true) ~= nil
end

local function nameOf(key: string): string
	if key == CLEAN then
		return "No paint"
	end
	local dye = Rules.DYE_BY_ID[key]
	return if dye then dye.name else Build.nameOf(key)
end

local function keysOf(): { string }
	local out: { string } = {}
	local profile = State.profile
	if not profile then
		return out
	end
	if section == "blocks" then
		for id, n in profile.materials do
			if n > 0 and Config.MATERIAL_BY_ID[id] and matches(nameOf(id)) then
				table.insert(out, id)
			end
		end
		table.sort(out, function(a, b)
			local x, y = profile.materials[a], profile.materials[b]
			return if x ~= y then x > y else a < b
		end)
	elseif section == "items" then
		for _, item in Items.LIST do
			if (profile.sandbox.items[item.id] or 0) > 0 and matches(item.name) then
				table.insert(out, item.id)
			end
		end
	elseif section == "craft" then
		for _, item in Items.LIST do
			if matches(item.name) then
				table.insert(out, item.id)
			end
		end
	elseif section == "paint" then
		if matches(nameOf(CLEAN)) then
			table.insert(out, CLEAN)
		end
		for _, dye in Rules.DYES do
			if matches(dye.name) then
				table.insert(out, dye.id)
			end
		end
		local found: { string } = {}
		for id in profile.found do
			if Config.MATERIAL_BY_ID[id] and matches(nameOf(id)) then
				table.insert(found, id)
			end
		end
		table.sort(found, function(a, b)
			local x, y = Config.MATERIAL_BY_ID[a], Config.MATERIAL_BY_ID[b]
			if x.chance ~= y.chance then
				return x.chance < y.chance
			end
			return if (x.decades or 0) ~= (y.decades or 0)
				then (x.decades or 0) < (y.decades or 0)
				else a < b
		end)
		table.move(found, 1, #found, #out + 1, out)
	end
	return out
end

local function linesOf(item: Items.Item, times: number): { Crafting.Line }
	local profile = State.profile
	if not profile then
		return {}
	end
	return Crafting.lines(item, times, profile.materials, profile.sandbox.items, sorted)
end

-- How many times over a recipe can be made now, up to the most at once.
local function most(item: Items.Item): number
	local low, high = 0, Rules.CRAFT_MAX
	while low < high do
		local middle = math.ceil((low + high) / 2)
		if Crafting.enough(linesOf(item, middle)) then
			low = middle
		else
			high = middle - 1
		end
	end
	return low
end

local function wearing(): string?
	local worn = Players.LocalPlayer:GetAttribute("Wears")
	return if type(worn) == "string" then worn else nil
end

---------------------------------------------------------------------------
-- The pills and the search box
---------------------------------------------------------------------------
local function styleSections()
	for _, spec in SECTIONS do
		if spec.id ~= section then
			Kit.restyle(pills[spec.id], nil, "chip")
		end
	end
	local button = pills[section]
	slider.select(button, false, function()
		Kit.restyle(button, nil, "yolk")
	end)
end

local function choose(to: Section)
	if section ~= to then
		section = to
		grid.scroll.CanvasPosition = Vector2.zero
		styleSections()
		refresh()
		Motion.cascade(if to == "plot" then plots.scroll else grid.scroll, REDEAL)
	end
end

local function buildPills(sheet: Frame)
	local ordered: { GuiObject } = {}
	for _, spec in SECTIONS do
		local function go()
			choose(spec.id)
		end
		local button =
			Kit.pill(sheet, SHEET, rect(spec.x0, 158, spec.x1, 212), spec.text, "chip", go, 27)
		Forge.reach(button, go)
		pills[spec.id] = button
		table.insert(ordered, button)
	end
	slider = Forge.slider(ordered, "chip", "yolk", 27)
	styleSections()

	local at = rect(1050, 157, 1606, 213)
	local search = Kit.box(sheet, SHEET, at.x0, at.y0, at.x1, at.y1, {
		Name = "Search",
		BackgroundColor3 = Color3.fromHex("#2B1714"),
		BackgroundTransparency = 0.25,
		ZIndex = 3,
	})
	Forge.corner(search, 28)
	refs.search = search
	Kit.icon("search", search, at, 1072, 169, 1106, 203, Color3.fromHex("#EBD6CA"))
	local box = UI.new(
		"TextBox",
		Forge.box(at, 1120, 168, 1590, 202, {
			Name = "Query",
			BackgroundTransparency = 1,
			ClearTextOnFocus = false,
			FontFace = Forge.Fonts.soft,
			PlaceholderText = "Search...",
			PlaceholderColor3 = Color3.fromHex("#C7A597"),
			Text = "",
			TextColor3 = CREAM,
			TextXAlignment = Enum.TextXAlignment.Left,
			ZIndex = 4,
			Parent = search,
		})
	) :: TextBox
	Forge.textSize(box :: any, 26, 18)
	Forge.reach(box, function()
		box:CaptureFocus()
	end)
	box:GetPropertyChangedSignal("Text"):Connect(function()
		local text = string.lower((string.gsub(box.Text, "^%s*(.-)%s*$", "%1")))
		if text ~= query then
			query = text
			grid.scroll.CanvasPosition = Vector2.zero
			refresh()
		end
	end)
	refs.query = box
end

---------------------------------------------------------------------------
-- The cards
---------------------------------------------------------------------------
local showDetail: () -> ()

local function makeCard(scroll: ScrollingFrame, index: number): Kit.Card
	local holder = UI.new("Frame", {
		Name = `Card{index}`,
		BackgroundTransparency = 1,
		Visible = false,
		ZIndex = 2,
		Parent = scroll,
	}) :: Frame
	local body, rim = Kit.raise(holder, 20)
	local halo = Forge.halo(body, Kit.SELECT_GLOW, 9, 0.85, 20)
	halo.Visible = false
	local icon = Kit.box(body, CARD, 44, 12, 182, 118, { Name = "Slab", ZIndex = 3 })
	local swatch = Kit.box(body, CARD, 68, 20, 158, 110, {
		Name = "Swatch",
		BackgroundTransparency = 0,
		Visible = false,
		ZIndex = 3,
	})
	Forge.corner(swatch, 18)
	local name = Kit.word(body, CARD, 6, 118, 220, 150, {
		Name = "Name",
		Text = "",
		TextXAlignment = Enum.TextXAlignment.Center,
		ZIndex = 4,
	}, 1.7)
	local sub = Kit.word(body, CARD, 6, 152, 220, 178, {
		Name = "Sub",
		Text = "",
		TextXAlignment = Enum.TextXAlignment.Center,
		ZIndex = 4,
	}, 1.5)
	local count = Kit.word(body, CARD, 146, 14, 214, 42, {
		Name = "Count",
		Text = "",
		TextColor3 = GOLD,
		TextXAlignment = Enum.TextXAlignment.Right,
		ZIndex = 5,
	}, 1.5)
	local card: Kit.Card
	local hit = Kit.hit(body, function()
		local key = card.index and grid.keys[card.index]
		if not key then
			return
		end
		if picked[section] ~= key then
			picked[section] = key
			Kit.layout(grid)
			showDetail()
			Motion.cascade(refs.detail, RESHOW)
		end
	end)
	Motion.card(holder, hit, {
		icon = icon,
		onEnter = function()
			Forge.turnCube(icon)
		end,
	})
	card = {
		holder = holder,
		rim = rim,
		halo = halo,
		icon = icon,
		swatch = swatch,
		name = name,
		sub = sub,
		count = count,
	}
	return card
end

-- Shows a key's picture: a colour, a cube or a model.
local function picture(icon: Frame, swatch: Frame, key: string, aspect: number)
	local dye = Rules.DYE_BY_ID[key]
	local plain = dye ~= nil or key == CLEAN
	swatch.Visible = plain
	icon.Visible = not plain
	if dye then
		swatch.BackgroundColor3 = Color3.fromHex(dye.color)
	elseif key == CLEAN then
		swatch.BackgroundColor3 = Color3.fromHex("#3A3F4E")
	else
		ItemIcon.show(icon, key, aspect)
	end
end

local function fillCard(card: Kit.Card, key: string)
	picture(card.icon, card.swatch, key, 1.3)
	card.name.Text = nameOf(key)
	card.name.TextColor3 = CREAM
	card.count.Text = ""
	card.sub.Text = ""
	card.sub.TextColor3 = MUTED
	local item = Items.get(key)
	local material = if item then nil else Config.MATERIAL_BY_ID[key]
	if section == "craft" and item then
		local held = Build.count(key)
		card.count.Text = if held > 0 then `×{Format.short(held)}` else ""
		if not Crafting.benchReady(item, benches) then
			local bench = Items.get(item.bench or "")
			card.sub.Text = `Needs {if bench then bench.name else "a bench"}`
		elseif Crafting.enough(linesOf(item, 1)) then
			card.sub.Text = "Ready"
			card.sub.TextColor3 = GOLD
		else
			card.sub.Text = "Missing materials"
		end
	elseif section == "items" and item then
		card.count.Text = `×{Format.short(Build.count(key))}`
		card.sub.Text = if wearing() == key then "Worn" else ""
		card.sub.TextColor3 = GOLD
	elseif material then
		card.sub.Text = Format.chance(material.chance, material.decades)
		card.sub.TextColor3 = Kit.rarityText(key)
		if section == "blocks" then
			card.count.Text = `×{Format.short(Build.count(key))}`
		end
	end
	if section == "paint" and Build.look == (if key == CLEAN then "" else key) then
		card.count.Text = "On"
	end
	local on = picked[section] == key
	local rim = card.rim :: UIStroke
	local gradient = rim:FindFirstChildOfClass("UIGradient")
	if gradient then
		gradient.Enabled = not on
	end
	rim.Color = if on then Color3.fromHex("#FFF2C2") else Color3.new(1, 1, 1)
	rim.Transparency = 0
	Forge.restroke(rim, if on then 3 else 2)
	card.halo.Visible = on
end

---------------------------------------------------------------------------
-- The picked one
---------------------------------------------------------------------------
local NEEDS = 4 -- a recipe's lines at most (tests/SandboxItems)
local NEED_TOP, NEED_STEP = 548, 64

-- "2 metal, 1 in 1M or rarer"
local function needText(need: Items.Need, times: number): string
	local many = need.count * times
	if need.item then
		return `{many} {Build.nameOf(need.item)}`
	end
	local what = if need.family then FAMILIES[need.family] or need.family else "of anything"
	if need.chance <= 1 then
		return `{many} {what}`
	end
	return `{many} {what}, 1 in {Format.short(need.chance)} or rarer`
end

-- "Uses Iron ×2, Copper": which slabs would go.
local function usesText(line: Crafting.Line): string
	if line.need.item then
		return ""
	end
	local ids: { string } = {}
	for id in line.uses do
		table.insert(ids, id)
	end
	table.sort(ids, function(a, b)
		local x, y = line.uses[a], line.uses[b]
		return if x ~= y then x > y else a < b
	end)
	local words: { string } = {}
	for i, id in ids do
		if i > 3 then
			table.insert(words, `{#ids - 3} more`)
			break
		end
		table.insert(words, `{Build.nameOf(id)} ×{line.uses[id]}`)
	end
	return if #words > 0 then "Uses " .. table.concat(words, ", ") else "None yet"
end

local function craft(times: number)
	local item = Items.get(picked.craft or "")
	if item and times > 0 then
		Net.event("PlotCraft"):FireServer(item.id, times)
		Sounds.play("thump", 1.4, 0.6)
		Motion.bounce(refs.icon, 1.12)
		Flourish.burst(Flourish.point(refs.icon, 0.5, 0.5), { count = 14, scale = 0.6 })
	end
end

-- The main button's press, by section.
local function act()
	local key = picked[section]
	if not key then
		return
	end
	if section == "blocks" then
		Build.give(key)
		State.setTab(State.home())
	elseif section == "items" then
		local item = Items.get(key)
		if not item then
			return
		elseif item.kind == "worn" then
			Net.event("PlotWear"):FireServer(if wearing() == key then "" else key)
		elseif item.reach then
			Build.setWide(not Build.wide)
			refresh()
		else
			Build.give(key)
			State.setTab(State.home())
		end
	elseif section == "paint" then
		if Build.count("@painter") > 0 then
			Build.setLook(if key == CLEAN then "" else key)
			Build.give("@painter")
			State.setTab(State.home())
		else
			picked.craft = "@painter"
			choose("craft")
		end
	end
end

local function buildDetail(sheet: Frame)
	local R = DETAIL
	local panel = Kit.box(sheet, SHEET, R.x0, R.y0, R.x1, R.y1, { Name = "Detail", ZIndex = 2 })
	refs.detail = panel
	refs.glow = Kit.glow(panel, R, rect(1036, 226, 1262, 452), CREAM, 0.42, 3)
	refs.icon = Kit.box(panel, R, 1052, 242, 1246, 436, { Name = "Picture", ZIndex = 5 })
	refs.swatch = Kit.box(panel, R, 1084, 272, 1214, 402, {
		Name = "Swatch",
		BackgroundTransparency = 0,
		Visible = false,
		ZIndex = 5,
	})
	Forge.corner(refs.swatch, 26)
	refs.name =
		Kit.word(panel, R, 1280, 262, 1618, 318, { Name = "Name", Text = "", ZIndex = 5 }, 2.2)
	refs.sub =
		Kit.word(panel, R, 1282, 322, 1618, 354, { Name = "Sub", Text = "", ZIndex = 5 }, 1.8)
	refs.does = Kit.soft(panel, R, rect(1282, 362, 1618, 446), 25, {
		Name = "Does",
		Text = "",
		TextYAlignment = Enum.TextYAlignment.Top,
	})
	Kit.rule(panel, R, 1050, 1618, 458)

	-- what a recipe takes
	refs.takes = Kit.word(panel, R, 1064, 478, 1618, 512, {
		Name = "Takes",
		Text = "",
		TextColor3 = MUTED,
		ZIndex = 4,
	}, 1.2)
	refs.needs = {}
	for i = 1, NEEDS do
		local y0 = NEED_TOP - 24 + (i - 1) * NEED_STEP
		local at = rect(1050, y0, 1618, y0 + NEED_STEP - 4)
		local row = Kit.box(panel, R, at.x0, at.y0, at.x1, at.y1, { Name = `Need{i}`, ZIndex = 3 })
		refs.needs[i] = {
			holder = row,
			what = Kit.word(row, at, 1064, y0 + 3, 1490, y0 + 33, { Text = "", ZIndex = 4 }, 1.5),
			uses = Kit.word(row, at, 1064, y0 + 35, 1490, y0 + 58, {
				Text = "",
				TextColor3 = PEACH,
				FontFace = Forge.Fonts.soft,
				TextTruncate = Enum.TextTruncate.AtEnd,
				ZIndex = 4,
			}, 1),
			have = Kit.word(row, at, 1496, y0 + 5, 1612, y0 + 37, {
				Text = "",
				TextXAlignment = Enum.TextXAlignment.Right,
				ZIndex = 4,
			}, 1.6),
		}
	end

	local function make(times: () -> number): () -> ()
		return function()
			craft(times())
		end
	end
	refs.crafts = {}
	for i, spec in
		{
			{ text = "Craft 1", x0 = 1050, x1 = 1232 },
			{ text = "Craft 5", x0 = 1244, x1 = 1426 },
			{ text = "Craft all", x0 = 1438, x1 = 1620 },
		}
	do
		local button, _, setEnabled = Kit.pill(
			panel,
			R,
			rect(spec.x0, 806, spec.x1, 884),
			spec.text,
			"yolk",
			make(function()
				local item = Items.get(picked.craft or "")
				local can = if item and Crafting.benchReady(item, benches) then most(item) else 0
				return if i == 1
					then math.min(can, 1)
					elseif i == 2 then (if can >= 5 then 5 else 0)
					else can
			end),
			30
		)
		refs.crafts[i] = { button = button, setEnabled = setEnabled }
	end
	refs.act, _, refs.setAct =
		Kit.pill(panel, R, rect(1057, 520, 1614, 608), "Hold", "yolk", act, 44)
	refs.empty = Kit.soft(sheet, SHEET, rect(90, 440, 990, 560), 28, {
		Name = "Empty",
		Text = "",
		TextColor3 = MUTED,
		TextXAlignment = Enum.TextXAlignment.Center,
		Visible = false,
	})
end

local function showRecipe(item: Items.Item)
	local bench = Items.get(item.bench or "")
	local ready = Crafting.benchReady(item, benches)
	refs.takes.Text = if bench then `Made at a {bench.name}` else "Made by hand"
	refs.takes.TextColor3 = if ready then MUTED else SHORT
	if not ready and bench then
		refs.takes.Text = `Put a {bench.name} on your plot first`
	end
	local lines = linesOf(item, 1)
	for i, row in refs.needs do
		local line = lines[i]
		row.holder.Visible = line ~= nil
		if line then
			local enough = line.have >= line.want
			row.what.Text = needText(line.need, 1)
			row.uses.Text = usesText(line)
			row.have.Text = `{Format.short(line.have)} / {line.want}`
			row.have.TextColor3 = if enough then GOLD else SHORT
		end
	end
	local can = if ready then most(item) else 0
	for i, one in refs.crafts do
		local on = if i == 1 then can >= 1 elseif i == 2 then can >= 5 else can >= 2
		Kit.restyle(one.button, nil, if on then "yolk" else "beige")
		one.setEnabled(on)
	end
	refs.crafts[3].button.Text = if can >= 2 then `Craft {can}` else "Craft all"
end

function showDetail()
	local key = picked[section]
	local shown = key ~= nil and section ~= "plot"
	refs.detail.Visible = shown
	if not key or not shown then
		return
	end
	local item = Items.get(key)
	local material = if item then nil else Config.MATERIAL_BY_ID[key]
	local recipe = section == "craft" and item ~= nil
	picture(refs.icon, refs.swatch, key, 1)
	refs.name.Text = nameOf(key)
	refs.does.Text = if item then item.does else ""
	refs.glow.BackgroundColor3 = if material then Kit.rarityText(key) else CREAM
	if material then
		refs.sub.Text = Format.chance(material.chance, material.decades)
		refs.sub.TextColor3 = Kit.rarityText(key)
	elseif item then
		local held = Build.count(key)
		refs.sub.Text = if section == "craft" and item.makes > 1
			then `Makes {item.makes} · you have {Format.short(held)}`
			else `You have {Format.short(held)}`
		refs.sub.TextColor3 = GOLD
	else
		refs.sub.Text = ""
	end
	refs.takes.Visible = recipe
	for _, row in refs.needs do
		row.holder.Visible = recipe
	end
	for _, one in refs.crafts do
		one.button.Visible = recipe
	end
	refs.act.Visible = not recipe
	if recipe and item then
		showRecipe(item)
		return
	end
	local on, word = true, "Hold"
	if section == "blocks" then
		refs.does.Text = `You have {Format.grouped(Build.count(key))}`
	elseif section == "items" and item then
		if item.kind == "worn" then
			word = if wearing() == key then "Take off" else "Wear"
		elseif item.reach then
			word = if Build.wide then "Turn off" else "Turn on"
		end
	elseif section == "paint" then
		if Build.count("@painter") > 0 then
			word = if key == CLEAN then "Take paint off" else "Paint with this"
			refs.does.Text = "Free to use, on any block or item that takes paint."
		else
			word = "Craft a Block Painter"
			refs.does.Text = "You need a Block Painter first."
		end
	end
	refs.act.Text = word
	Kit.restyle(refs.act, nil, "yolk")
	refs.setAct(on)
end

---------------------------------------------------------------------------
-- Your plot, and other people's
---------------------------------------------------------------------------
local function makeRow(scroll: ScrollingFrame, index: number): Kit.Card
	local holder = UI.new("Frame", {
		Name = `Row{index}`,
		BackgroundTransparency = 1,
		Visible = false,
		ZIndex = 2,
		Parent = scroll,
	}) :: Frame
	local name =
		Kit.word(holder, ROW, 20, 12, 540, 46, { Name = "Name", Text = "", ZIndex = 4 }, 1.7)
	local sub = Kit.word(holder, ROW, 20, 48, 540, 74, {
		Name = "Sub",
		Text = "",
		TextColor3 = PEACH,
		FontFace = Forge.Fonts.soft,
		ZIndex = 4,
	}, 1)
	Kit.fade(holder, ROW, 10, 750, 83, 2)
	local card: Kit.Card
	local button = Kit.pill(holder, ROW, rect(570, 10, 744, 74), "Visit", "yolk", function()
		local key = card.index and plots.keys[card.index]
		if not key then
			return
		end
		local slot, home = string.match(key, "^(%d+):?(%d*)$")
		local site = World.sites[tonumber(slot) or 0]
		if not site then
			return
		end
		State.setTab(State.home())
		if home ~= "" then
			Works.warp(site, tonumber(home) :: number)
		else
			Actions.goPlot(site.slot)
		end
	end, 26)
	card = { holder = holder, name = name, sub = sub, button = button }
	return card
end

local function ownerOf(site: World.Site): string
	if site.owner == Players.LocalPlayer.UserId then
		return "Your plot"
	end
	local owner = Players:GetPlayerByUserId(site.owner)
	return if owner then `{owner.DisplayName}'s plot` else "A plot"
end

local function fillRow(card: Kit.Card, key: string)
	local slot, home = string.match(key, "^(%d+):?(%d*)$")
	local site = World.sites[tonumber(slot) or 0]
	if not site then
		return
	end
	card.name.Text = ownerOf(site)
	if home ~= "" then
		card.sub.Text = "Waystone"
		card.button.Text = "Travel"
	else
		local side = site.plot.side
		card.sub.Text = `{side} x {side}, {Format.grouped(site.plot.count)} placed`
		card.button.Text = "Visit"
	end
end

-- Where you can go: the waystones when you stand at one, then the plots,
-- your own first.
local function plotKeys(): { string }
	local out: { string } = {}
	local order: { World.Site } = {}
	for _, site in World.sites do
		if site.owner ~= 0 then
			table.insert(order, site)
		end
	end
	local own = World.own()
	table.sort(order, function(a, b)
		if (a == own) ~= (b == own) then
			return a == own
		end
		return a.slot < b.slot
	end)
	local from = gate
	if from then
		for _, site in order do
			local homes: { number } = {}
			for home in World.things(site, "@way") do
				if site ~= from.site or home ~= from.home then
					table.insert(homes, home)
				end
			end
			table.sort(homes)
			for _, home in homes do
				table.insert(out, `{site.slot}:{home}`)
			end
		end
	end
	for _, site in order do
		table.insert(out, tostring(site.slot))
	end
	return out
end

local function buildPlot(sheet: Frame)
	local at = rect(67, 240, 800, 892)
	local panel = Kit.box(sheet, SHEET, at.x0, at.y0, at.x1, at.y1, { Name = "Plot", ZIndex = 2 })
	refs.plot = panel
	Kit.glow(panel, at, rect(120, 236, 480, 596), CREAM, 0.16, 1)
	refs.size =
		Kit.word(panel, at, 90, 262, 790, 342, { Name = "Size", Text = "", ZIndex = 4 }, 2.4)
	refs.placed = Kit.word(panel, at, 92, 352, 790, 388, {
		Name = "Placed",
		Text = "",
		TextColor3 = PEACH,
		ZIndex = 4,
	}, 1.6)
	local bar = Kit.box(panel, at, 92, 404, 760, 424, {
		Name = "Bar",
		BackgroundColor3 = Color3.fromHex("#15181F"),
		BackgroundTransparency = 0.2,
		ZIndex = 3,
	})
	Forge.corner(bar, 10)
	refs.fill = UI.new("Frame", {
		Name = "Fill",
		Size = UDim2.fromScale(0, 1),
		BackgroundColor3 = GOLD,
		BorderSizePixel = 0,
		ZIndex = 4,
		Parent = bar,
	}) :: Frame
	Forge.corner(refs.fill, 10)
	Kit.rule(panel, at, 80, 780, 470)
	refs.next =
		Kit.word(panel, at, 92, 498, 790, 536, { Name = "Next", Text = "", ZIndex = 4 }, 1.8)
	refs.nextDoes =
		Kit.soft(panel, at, rect(92, 544, 780, 620), 26, { Name = "NextDoes", Text = "" })
	refs.grow, _, refs.setGrow = Kit.pill(
		panel,
		at,
		rect(92, 640, 520, 728),
		"Grow",
		"yolk",
		function()
			Net.event("PlotGrow"):FireServer()
		end,
		44
	)

	plots = Kit.grid(sheet, SHEET, rect(850, 236, 1620, 892), {
		columns = 1,
		cardW = ROW.x1,
		cardH = ROW.y1,
		gapX = 0,
		gapY = 0,
		top = 0,
		make = makeRow,
		fill = fillRow,
	})
end

local function showPlot()
	local profile = State.profile
	local own = World.own()
	if not profile then
		return
	end
	local size = Rules.size(profile.sandbox.size)
	local placed = if own then own.plot.count else 0
	refs.size.Text = `Your plot: {size.side} x {size.side}`
	refs.placed.Text = `{Format.grouped(placed)} of {Format.grouped(size.blocks)} blocks placed`
	refs.fill.Size = UDim2.fromScale(math.clamp(placed / size.blocks, 0, 1), 1)
	local next = Rules.SIZES[profile.sandbox.size + 1]
	refs.grow.Visible = next ~= nil
	if next then
		local can = profile.coins >= next.price
		refs.next.Text = `Next: {next.side} x {next.side}`
		refs.nextDoes.Text = `Room for {Format.grouped(next.blocks)} blocks.`
		refs.grow.Text = `Grow for {Format.short(next.price)} coins`
		Kit.restyle(refs.grow, nil, if can then "yolk" else "beige")
		refs.setGrow(can)
	else
		refs.next.Text = "As big as a plot gets"
		refs.nextDoes.Text = ""
	end
	plots.keys = plotKeys()
	Kit.layout(plots)
end

---------------------------------------------------------------------------
-- Building and refreshing
---------------------------------------------------------------------------
local EMPTY: { [string]: string } = {
	blocks = "Break materials at the bench and they show here, ready to build with.",
	items = "Nothing crafted yet. Start with a Crafting Table under Craft.",
	craft = "",
	paint = "",
	plot = "",
}

function refresh()
	local profile = State.profile
	if not profile or not refs.detail then
		return
	end
	dirty = false
	shownAt = os.clock()
	local plot = section == "plot"
	refs.plot.Visible = plot
	plots.scroll.Visible = plot
	grid.scroll.Visible = not plot
	refs.search.Visible = not plot
	refs.empty.Visible = false
	if plot then
		refs.detail.Visible = false
		showPlot()
		return
	end
	if section == "craft" then
		sorted = Crafting.sorted(profile.materials)
		local own = World.own()
		benches = if own then Crafting.benches(own.plot.cells) else {}
	end
	local keys = keysOf()
	grid.keys = keys
	local now = picked[section]
	if not now and section == "paint" then
		now = if Build.look == "" then CLEAN else Build.look -- the colour in use
		picked.paint = now
	end
	if not (now and table.find(keys, now)) then
		picked[section] = keys[1] :: any
	end
	refs.empty.Visible = #keys == 0
	refs.empty.Text = if query ~= "" then "No matches." else EMPTY[section]
	Kit.layout(grid)
	showDetail()
end

-- Opens the page at a section.
function SandboxPage.open(to: string)
	gate = nil
	if section ~= to then
		section = to :: Section
		styleSections()
	end
	if refs.query.Text ~= "" then
		refs.query.Text = ""
	end
	if State.tab == "bag" then
		refresh()
	else
		State.setTab("bag")
	end
end

-- Opens it at a waystone: where it leads.
function SandboxPage.travel(site: World.Site, home: number)
	SandboxPage.open("plot")
	gate = { site = site, home = home }
	refresh()
end

function SandboxPage.build(root: Frame)
	local sheet = Kit.sheet(root, SHEET)
	grid = Kit.grid(sheet, SHEET, rect(44, 226, 1004, 930), {
		columns = 4,
		compactColumns = 3,
		cardW = 226,
		cardH = 190,
		gapX = 15,
		gapY = 17,
		top = 24,
		make = makeCard,
		fill = fillCard,
	})
	buildDetail(sheet)
	buildPlot(sheet)
	buildPills(sheet)
	Kit.moveTo(sheet, PLACE)
	local function soon()
		dirty = true
	end
	State.StockChanged:Connect(soon)
	State.ProfileChanged:Connect(soon)
	World.Changed:Connect(soon)
	World.Edited:Connect(soon)
	Players.LocalPlayer:GetAttributeChangedSignal("Wears"):Connect(soon)
end

-- The page opens: its list from the top.
function SandboxPage.opened()
	grid.scroll.CanvasPosition = Vector2.zero
	refresh()
end

-- Every frame: what changed shows, a few times a second at most.
function SandboxPage.frame(root: Frame)
	if root.Visible and dirty and os.clock() - shownAt > 0.15 then
		refresh()
	end
end

return SandboxPage
