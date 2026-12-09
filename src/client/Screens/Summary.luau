--!strict
-- The end-of-run card: how deep you drove, what you earned, and the hammers
-- that came out of the run's chests (they open by themselves), best first,
-- then the duplicates auto-sell sold, each with what it brought.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Shared
local Config = require(Shared.Config)
local Types = require(Shared.Types)
local Hammers = require(Shared.Logic.Hammers)
local Materials = require(Shared.Logic.Materials)
local Format = require(Shared.Logic.Format)

local Client = script.Parent.Parent
local State = require(Client.State)
local UI = require(Client.UI)
local Forge = require(Client.Forge)
local Actions = require(Client.Actions)
local Sounds = require(Client.Sounds)

type ChestReveal = Types.ChestReveal

local C = Forge.C

local ROWS = { "Depth driven", "Nails driven", "Reached", "Coins earned", "Chests found" }
local FOUND_ASPECT = 1.75

local Summary = {}

local panel: Frame
local refs: { [string]: any } = {}
local values: { [string]: TextLabel } = {}
local foundRows: { Frame } = {}
local token = 0

local function rowHeight(list: ScrollingFrame): number
	return math.clamp(math.floor((list.AbsoluteSize.X - 12) / 7), 40, 64)
end

function Summary.build(gui: ScreenGui)
	panel = Forge.panel({
		Name = "Summary",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(0.42, 0.88),
		Visible = false,
		ZIndex = 20,
		Parent = gui,
	})
	UI.new("UISizeConstraint", { MaxSize = Vector2.new(560, 800), Parent = panel })

	refs.title = Forge.text({
		Position = UDim2.fromScale(0.05, 0.025),
		Size = UDim2.fromScale(0.9, 0.08),
		TextXAlignment = Enum.TextXAlignment.Center,
		TextStrokeTransparency = 0.2,
		Text = "RUN OVER",
		Parent = panel,
	})
	refs.best = Forge.badge({
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, 0.11),
		Size = UDim2.fromScale(0.36, 0.045),
		Text = "NEW BEST!",
		Parent = panel,
	}, C.gold)

	local list = UI.new("Frame", {
		Position = UDim2.fromScale(0.06, 0.175),
		Size = UDim2.fromScale(0.88, 0.28),
		BackgroundTransparency = 1,
		Parent = panel,
	}, {
		UI.new(
			"UIListLayout",
			{ SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0.025, 0) }
		),
	})
	for i, key in ROWS do
		local row = UI.new("Frame", {
			Size = UDim2.fromScale(1, 0.18),
			BackgroundColor3 = C.cardDeep,
			BackgroundTransparency = if i % 2 == 1 then 0.5 else 0.8,
			BorderSizePixel = 0,
			LayoutOrder = i,
			Parent = list,
		}, { UI.cornerPx(6) })
		Forge.text({
			Position = UDim2.fromScale(0.03, 0.15),
			Size = UDim2.fromScale(0.45, 0.7),
			FontFace = Forge.Fonts.body,
			TextColor3 = C.muted,
			TextStrokeTransparency = 1,
			Text = key,
			Parent = row,
		})
		values[key] = Forge.text({
			Position = UDim2.fromScale(0.45, 0.1),
			Size = UDim2.fromScale(0.52, 0.8),
			TextXAlignment = Enum.TextXAlignment.Right,
			RichText = true,
			Text = "",
			Parent = row,
		})
	end

	refs.foundTitle = Forge.text({
		Position = UDim2.fromScale(0.07, 0.47),
		Size = UDim2.fromScale(0.5, 0.04),
		TextColor3 = C.goldLight,
		Text = "Hammers Found",
		Parent = panel,
	})
	refs.foundNote = Forge.text({
		Position = UDim2.fromScale(0.5, 0.475),
		Size = UDim2.fromScale(0.43, 0.03),
		TextXAlignment = Enum.TextXAlignment.Right,
		FontFace = Forge.Fonts.body,
		TextColor3 = C.red,
		Text = "",
		Parent = panel,
	})
	local found = UI.new("ScrollingFrame", {
		Position = UDim2.fromScale(0.05, 0.52),
		Size = UDim2.fromScale(0.9, 0.27),
		BackgroundColor3 = C.cardDeep,
		BackgroundTransparency = 0.35,
		BorderSizePixel = 0,
		CanvasSize = UDim2.new(),
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		ScrollBarThickness = 6,
		ScrollBarImageColor3 = C.line,
		Parent = panel,
	}, {
		UI.cornerPx(10),
		UI.new(
			"UIListLayout",
			{ SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 6) }
		),
		UI.new("UIPadding", {
			PaddingTop = UDim.new(0, 6),
			PaddingBottom = UDim.new(0, 6),
			PaddingLeft = UDim.new(0, 6),
		}),
	}) :: ScrollingFrame
	-- Rows are sized in pixels from the list's width.
	found:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
		local height = rowHeight(found)
		for _, row in foundRows do
			row.Size = UDim2.new(1, -12, 0, height)
		end
	end)
	refs.found = found
	refs.empty = Forge.text({
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.655),
		Size = UDim2.fromScale(0.8, 0.04),
		TextXAlignment = Enum.TextXAlignment.Center,
		FontFace = Forge.Fonts.body,
		TextColor3 = C.muted,
		TextStrokeTransparency = 1,
		TextWrapped = true,
		Text = "",
		Parent = panel,
	})

	Forge.button(
		{
			Position = UDim2.fromScale(0.07, 0.81),
			Size = UDim2.fromScale(0.86, 0.08),
			Text = "AGAIN!",
			Parent = panel,
		},
		"gold",
		function()
			-- the summary closes once the mode moves on (Menu.onModeChanged),
			-- so a refused start leaves it up rather than an empty screen
			Actions.startRun()
		end
	)
	local hammersButton = Forge.button(
		{
			Position = UDim2.fromScale(0.07, 0.905),
			Size = UDim2.fromScale(0.42, 0.068),
			Text = "Hammers",
			Parent = panel,
		},
		"dark",
		function()
			State.setTab("hammers")
			State.setMode("menu")
		end
	)
	Forge.buttonIcon(hammersButton, "hammer")
	Forge.button(
		{
			Position = UDim2.fromScale(0.51, 0.905),
			Size = UDim2.fromScale(0.42, 0.068),
			Text = "Continue",
			Parent = panel,
		},
		"dark",
		function()
			State.setTab("work")
			State.setMode("menu")
		end
	)
end

-- One line in the found list: the hammer, its rarity and mutations, and the
-- chest it came out of; for a sold duplicate, what it sold for.
local function foundRow(reveal: ChestReveal, order: number, height: number): Frame
	local hammer = reveal.hammer
	local sold = reveal.sold
	local template = Hammers.template(hammer)
	local color = Forge.rarityColor(template.rarity)
	local chest = Config.CHEST_BY_ID[reveal.chest]
	local rarity = Config.RARITY_BY_ID[template.rarity]
	local details = if rarity
		then `<font color="{rarity.color}">{rarity.id}</font>`
		else template.rarity
	if #hammer.mutations > 0 then
		details ..= `  ·  {Forge.mutationsRich(hammer)}`
	end
	local row = Forge.card({
		Name = hammer.id,
		Size = UDim2.new(1, -12, 0, height),
		LayoutOrder = order,
		BackgroundTransparency = if sold then 0.45 else 0, -- it didn't stay
	})
	local edge = row:FindFirstChild("Edge") :: UIStroke
	edge.Color = color
	Forge.showHammer(hammer, FOUND_ASPECT, {
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.fromScale(0.01, 0.5),
		Size = UDim2.fromScale(FOUND_ASPECT * 0.94, 0.94),
		SizeConstraint = Enum.SizeConstraint.RelativeYY,
		Parent = row,
	})
	Forge.text({
		Position = UDim2.fromScale(0.26, 0.08),
		Size = UDim2.fromScale(0.44, 0.5),
		TextColor3 = color,
		Text = template.name,
		Parent = row,
	})
	Forge.text({
		Position = UDim2.fromScale(0.26, 0.58),
		Size = UDim2.fromScale(if sold then 0.3 else 0.72, 0.32),
		FontFace = Forge.Fonts.body,
		TextColor3 = C.muted,
		TextStrokeTransparency = 1,
		RichText = true,
		Text = details,
		Parent = row,
	})
	if sold then
		local label = Forge.text({
			Position = UDim2.fromScale(0.56, 0.56),
			Size = UDim2.fromScale(0.42, 0.34),
			TextXAlignment = Enum.TextXAlignment.Right,
			FontFace = Forge.Fonts.body,
			TextColor3 = C.goldText,
			Text = `Duplicate sold +{Format.number(sold)}`,
			Parent = row,
		})
		Forge.textIcon(label, Forge.COIN, { side = "after", natural = true })
	end
	Forge.text({
		Position = UDim2.fromScale(0.7, 0.1),
		Size = UDim2.fromScale(0.28, 0.4),
		TextXAlignment = Enum.TextXAlignment.Right,
		FontFace = Forge.Fonts.body,
		TextColor3 = if chest then UI.hex(chest.color) else C.muted,
		Text = if chest then chest.name else reveal.chest,
		Parent = row,
	})
	return row
end

function Summary.show(summary: Types.RunSummary)
	local snapped = summary.snapped
	refs.title.Text = if snapped then "SNAPPED!" else "RUN OVER"
	refs.title.TextColor3 = if snapped then C.red else C.cream
	refs.best.Visible = summary.newBest

	local counts: { [string]: number } = {}
	for _, chestId in summary.chestsEarned do
		counts[chestId] = (counts[chestId] or 0) + 1
	end
	local chestParts = {}
	for _, chest in Config.CHESTS do
		local n = counts[chest.id]
		if n then
			table.insert(chestParts, `<font color="{chest.color}">{chest.id} x{n}</font>`)
		end
	end
	values["Depth driven"].Text = Format.depth(summary.totalDepth)
	values["Nails driven"].Text = tostring(summary.nailsDriven)
	values["Reached"].Text = Materials.get(summary.materialIndex).name
	values["Coins earned"].Text =
		`<font color="#F9D266">+{Format.number(summary.coinsEarned)}</font>`
	Forge.textIcon(values["Coins earned"], Forge.COIN, { side = "after", natural = true })
	values["Chests found"].Text = if #chestParts > 0 then table.concat(chestParts, "  ") else "none"

	-- Hammers from the run's chests, best first, the ones sold after the rest.
	local found = table.clone(summary.hammersFound or {})
	table.sort(found, function(a, b)
		local aSold, bSold = a.sold ~= nil, b.sold ~= nil
		if aSold ~= bSold then
			return bSold
		end
		return Hammers.compare(a.hammer, b.hammer)
	end)
	local soldCount, soldTotal = 0, 0
	for _, reveal in found do
		local sold = reveal.sold
		if sold then
			soldCount += 1
			soldTotal += sold
		end
	end
	for _, row in foundRows do
		row:Destroy()
	end
	table.clear(foundRows)
	token += 1
	local mine = token
	local kept = summary.chestsKept or 0
	refs.foundTitle.Text = if #found > 0 then `Hammers Found ({#found})` else "Hammers Found"
	-- A full rack matters more than the duplicates sold.
	local note: TextLabel = refs.foundNote
	if kept > 0 then
		note.Text = `Rack full: {kept} chest{if kept == 1 then "" else "s"} kept`
		note.TextColor3 = C.red
		Forge.textIcon(note, nil)
	elseif soldCount > 0 then
		local noun = if soldCount == 1 then "duplicate" else "duplicates"
		note.Text = `{soldCount} {noun} sold +{Format.number(soldTotal)}`
		note.TextColor3 = C.goldText
		Forge.textIcon(note, Forge.COIN, { side = "after", natural = true })
	else
		note.Text = ""
		Forge.textIcon(note, nil)
	end
	refs.empty.Text = if kept > 0
		then "Your hammer rack is full! Sell some to open the rest."
		else "No chests this run. Reach a milestone to find one!"
	refs.empty.Visible = #found == 0

	UI.show(panel, true)
	local list: ScrollingFrame = refs.found
	for i, reveal in found do
		-- rows land one after another, best first
		task.delay(0.25 + (i - 1) * 0.12, function()
			if mine ~= token or not panel.Visible then
				return
			end
			local row = foundRow(reveal, i, rowHeight(list))
			table.insert(foundRows, row)
			row.Parent = list
			UI.pop(row, 1.15)
			if i <= 8 then
				Sounds.play("coin", 1 + i * 0.06)
			end
		end)
	end
	if summary.newBest then
		Sounds.play("reward", 1.3)
	end
end

function Summary.hide()
	token += 1
	if panel then
		panel.Visible = false
	end
end

return Summary
