--!strict
-- The sandbox's hotbar, along the bottom while you are out building: the
-- hammer and eight places, what is in hand written over them, and the few
-- buttons that apply just now (the backpack, turning, the wand, the
-- painter's colour, a lift up or down). Dark see-through squares on a
-- featherbox, no borders; the one in hand is gold and a little bigger.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage.Shared
local Config = require(Shared.Config)
local Rules = require(Shared.SandboxRules)
local Items = require(Shared.SandboxItems)
local Format = require(Shared.Logic.Format)
local Client = script.Parent.Parent
local State = require(Client.State)
local UI = require(Client.UI)
local Forge = require(Client.Forge)
local ItemIcon = require(Client.ItemIcon)
local Kit = require(Client.Screens.Kit)
local Build = require(script.Parent.Build)
local Works = require(script.Parent.Works)

local Bar = {
	-- set by Controllers.Sandbox: opens the backpack at a section
	openPage = nil :: ((section: string) -> ())?,
}

local PLACES = Rules.BAR + 1
local DARK = Color3.fromHex("#1A1D28")
local GOLD = Color3.fromHex("#FFCF45")
-- What Roblox's jump button takes from the bottom of a touch screen, up to
-- 500 points across and over it, with a little air.
local JUMP_SMALL = 98
local JUMP_BIG = 222
local TOOL_GAP = 5
local TOOLS_SHOWN = 5 -- the most at once (turning never goes with painting)
local HELP_SECONDS = 14 -- how long the first line on how to build stays

type Place = {
	button: TextButton,
	icon: Frame,
	count: TextLabel,
	key: TextLabel,
	shown: string,
}
type Tool = { button: TextButton, text: string, wanted: () -> (boolean, string) }

local gui: ScreenGui
local row: Frame
local tools: Frame
local flow: UIListLayout
local label: TextLabel
local dot: Frame
local places: { Place } = {}
local buttons: { Tool } = {}
local helpUntil = 0
local dirty = true

local function touch(): boolean
	return UserInputService.TouchEnabled and not UserInputService.MouseEnabled
end

-- " [R]" after a button's word, for a keyboard.
local function key(name: string): string
	return if UserInputService.KeyboardEnabled and not touch() then ` [{name}]` else ""
end

---------------------------------------------------------------------------
-- Building
---------------------------------------------------------------------------
local function buildPlace(i: number): Place
	local button = UI.new("TextButton", {
		Name = `Place{i}`,
		AutoButtonColor = false,
		BackgroundColor3 = DARK,
		BackgroundTransparency = 0.35,
		BorderSizePixel = 0,
		Text = "",
		Parent = row,
	}, { UI.corner(0.2) }) :: TextButton
	local icon = UI.new("Frame", {
		Name = "Icon",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.48),
		Size = UDim2.fromScale(0.78, 0.78),
		BackgroundTransparency = 1,
		ZIndex = 2,
		Parent = button,
	}) :: Frame
	local count = Forge.label({
		Name = "Count",
		AnchorPoint = Vector2.new(1, 1),
		Position = UDim2.fromScale(0.95, 0.98),
		Size = UDim2.fromScale(0.86, 0.32),
		Text = "",
		TextXAlignment = Enum.TextXAlignment.Right,
		ZIndex = 4,
		Parent = button,
	}, 1.4)
	local number = Forge.label({
		Name = "Key",
		Position = UDim2.fromScale(0.08, 0.04),
		Size = UDim2.fromScale(0.3, 0.26),
		Text = tostring(i),
		TextColor3 = Kit.MUTED,
		TextXAlignment = Enum.TextXAlignment.Left,
		ZIndex = 4,
		Parent = button,
	}, 1)
	if i == 1 then
		Forge.icon("hammer", {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.fromScale(0.86, 0.86),
			Color = Kit.CREAM,
			ZIndex = 3,
			Parent = icon,
		})
	end
	button.Activated:Connect(function()
		local place = i - 1
		if place > 0 and Build.bar(place) == "" and Bar.openPage then
			-- an empty place: choose something for it
			Build.select(place)
			Bar.openPage("blocks")
		else
			Build.select(place)
		end
	end)
	return { button = button, icon = icon, count = count, key = number, shown = "" }
end

local function addTool(name: string, onClick: () -> (), wanted: () -> (boolean, string))
	local button = Forge.pill({
		Name = name,
		Text = name,
		LayoutOrder = #buttons + 1,
		Visible = false,
		Parent = tools,
	}, "side", onClick, 16)
	local word = button:FindFirstChild("Label")
	if word and word:IsA("TextLabel") then
		word.Size = UDim2.fromScale(0.86, 0.5)
	end
	table.insert(buttons, { button = button, text = name, wanted = wanted })
end

local function buildTools()
	addTool("Backpack", function()
		if Bar.openPage then
			Bar.openPage("blocks")
		end
	end, function()
		return true, "Backpack" .. key("B")
	end)
	addTool("Turn", Build.turn, function()
		local item = Items.get(Build.held())
		return item ~= nil and item.kind ~= "block" and item.kind ~= "tool", "Turn" .. key("R")
	end)
	addTool("Wand", function()
		Build.setWide(not Build.wide)
	end, function()
		local held = Build.held()
		local item = Items.get(held)
		local works = Build.place == 0
			or held == "@painter"
			or (held ~= "" and (item == nil or item.size == Vector3.one))
		if not Build.hasWand() or not works then
			return false, ""
		end
		local reach = Build.reach()
		local size = if reach > 3
			then `{reach} by {reach}`
			elseif reach > 1 then "3 in a row"
			else "1"
		return true, `Wand: {size}` .. key("V")
	end)
	addTool("Paint", function()
		if Bar.openPage then
			Bar.openPage("paint")
		end
	end, function()
		if Build.held() ~= "@painter" then
			return false, ""
		end
		local dye, material = Rules.DYE_BY_ID[Build.look], Config.MATERIAL_BY_ID[Build.look]
		local name = if dye then dye.name elseif material then material.name else "Take paint off"
		return true, `Paint: {name}`
	end)
	addTool("Up", function()
		Works.ride(1)
	end, function()
		return Works.lift.up, "Up" .. key("Space")
	end)
	addTool("Down", function()
		Works.ride(-1)
	end, function()
		return Works.lift.down, "Down" .. key("C")
	end)
end

---------------------------------------------------------------------------
-- Drawing
---------------------------------------------------------------------------
-- Sizes in points: big enough for a finger on a phone, in proportion to
-- the screen elsewhere.
local function place()
	local size = gui.AbsoluteSize
	if size.X <= 0 or size.Y <= 0 then
		return
	end
	local small = touch()
	local side = math.clamp(size.Y * 0.078, if small then Forge.TAP_MIN else 40, 78)
	local gap = math.max(4, math.floor(side * 0.1))
	local wide = PLACES * side + (PLACES - 1) * gap
	if wide > size.X - 16 then
		side = (size.X - 16 - (PLACES - 1) * gap) / PLACES
		wide = size.X - 16
	end
	side = math.floor(side)
	row.Size = UDim2.fromOffset(wide, side)
	row.Position = UDim2.new(0.5, 0, 1, -math.max(6, math.floor(side * 0.16)))
	for i, one in places do
		-- the one in hand stands a little over the rest
		local big = if i - 1 == Build.place then math.floor(side * 0.12) else 0
		one.button.Size = UDim2.fromOffset(side + big, side + big)
		one.button.Position = UDim2.fromOffset((i - 1) * (side + gap) - big / 2, -big)
	end
	local tall = math.max(math.floor(side * 0.6), if small then Forge.TAP_MIN else 32)
	local over = row.Position.Y.Offset - math.floor(side * 1.12) - 8 -- just above the squares
	flow.FillDirection = if small
		then Enum.FillDirection.Vertical
		else Enum.FillDirection.Horizontal
	flow.HorizontalAlignment = if small
		then Enum.HorizontalAlignment.Right
		else Enum.HorizontalAlignment.Center
	flow.VerticalAlignment = if small
		then Enum.VerticalAlignment.Bottom
		else Enum.VerticalAlignment.Center
	if small then
		-- a column over the jump button: a row would lie under the thumb
		-- that walks. On a short phone each is a little lower, so all fit.
		local camera = Workspace.CurrentCamera
		local screen = if camera then camera.ViewportSize else size
		local jump = if math.min(screen.X, screen.Y) <= 500 then JUMP_SMALL else JUMP_BIG
		local room = size.Y - jump
		tall = math.min(tall, math.floor((room + TOOL_GAP) / TOOLS_SHOWN) - TOOL_GAP)
		tools.AnchorPoint = Vector2.one
		tools.Size = UDim2.fromOffset(math.floor(size.X * 0.5), room)
		tools.Position = UDim2.new(1, -12, 1, -jump)
	else
		tools.AnchorPoint = Vector2.new(0.5, 1)
		tools.Size = UDim2.fromOffset(size.X - 16, tall)
		tools.Position = UDim2.new(0.5, 0, 1, over)
		over -= tall + 4
	end
	label.Size = UDim2.fromOffset(math.min(size.X - 16, 760), math.max(18, math.floor(side * 0.4)))
	label.Position = UDim2.new(0.5, 0, 1, over)
	for _, tool in buttons do
		local chars = math.max(utf8.len(tool.text) or 0, 4)
		tool.button.Size = UDim2.fromOffset(math.floor(tall * (0.9 + chars * 0.27)), tall)
	end
end

local function tellTools()
	local moved = false
	for _, tool in buttons do
		local shown, text = tool.wanted()
		if shown and tool.text ~= text then
			tool.text = text
			tool.button.Text = text
			moved = true
		end
		tool.button.Visible = shown
	end
	if moved then
		place()
	end
end

local function redraw()
	dirty = false
	place()
	for i, one in places do
		local picked = i - 1 == Build.place
		one.button.BackgroundColor3 = if picked then GOLD else DARK
		one.button.BackgroundTransparency = if picked then 0.12 else 0.35
		one.key.Visible = not touch()
		if i > 1 then
			local id = Build.bar(i - 1)
			if one.shown ~= id then
				one.shown = id
				ItemIcon.show(one.icon, id, 1)
			end
			local n = if id == "" then 0 else Build.count(id)
			local tool = id == "@painter"
			one.count.Text = if id == "" or tool then "" else Format.short(n)
			one.count.TextColor3 = if n > 0 then Kit.CREAM else Color3.fromHex("#E8786A")
		end
	end
	tellTools()
end

local VERBS: { [string]: string } = {
	toggle = "use",
	cycle = "change",
	poke = "use",
	bench = "craft",
	way = "travel",
	sit = "sit",
	ship = "board",
}

-- The line over the bar: what a press would use, else what is in hand.
local function line(): string
	if os.clock() < helpUntil then
		return if touch()
			then "Tap to place or use. Hold to break."
			else "Click to place or use. The hammer (1) breaks. B opens your backpack."
	end
	local aimed = Build.aimed
	local home = if aimed then aimed.home else nil
	if aimed and home then
		local cell = aimed.site.plot.cells[home]
		local item = if cell then Items.get(cell.id) else nil
		if item and item.use then
			return `{item.name} · {if touch() then "tap" else "click"} to {VERBS[item.use] or "use"}`
		end
	end
	local id = Build.held()
	if Build.place == 0 then
		return "Hammer"
	end
	return if id == "" then "" else Build.nameOf(id)
end

function Bar.frame()
	local show = State.place == "plot" and State.tab == "sandbox"
	if gui.Enabled ~= show then
		gui.Enabled = show
		dirty = true
	end
	if not show then
		return
	end
	if dirty then
		redraw()
	end
	local text = line()
	if label.Text ~= text then
		label.Text = text
	end
	dot.Visible = Build.centred() and not touch()
end

-- Out on the plot: says how to build, once a session.
function Bar.welcome()
	if helpUntil == 0 then
		helpUntil = os.clock() + HELP_SECONDS
	end
end

function Bar.init()
	gui = UI.screen("SandboxBar", 5)
	gui.Enabled = false
	row = UI.new("Frame", {
		Name = "Row",
		AnchorPoint = Vector2.new(0.5, 1),
		BackgroundTransparency = 1,
		ZIndex = 2,
		Parent = gui,
	}) :: Frame
	local shade = Forge.HUD_SHADE
	Forge.shade(row, shade.pad, shade.feather, shade.strength)
	for i = 1, PLACES do
		places[i] = buildPlace(i)
	end
	tools = UI.new("Frame", {
		Name = "Tools",
		AnchorPoint = Vector2.new(0.5, 1),
		BackgroundTransparency = 1,
		ZIndex = 2,
		Parent = gui,
	}) :: Frame
	flow = UI.new("UIListLayout", {
		SortOrder = Enum.SortOrder.LayoutOrder,
		Padding = UDim.new(0, TOOL_GAP),
		Parent = tools,
	}) :: UIListLayout
	buildTools()
	label = Forge.label({
		Name = "Held",
		AnchorPoint = Vector2.new(0.5, 1),
		Text = "",
		TextXAlignment = Enum.TextXAlignment.Center,
		ZIndex = 2,
		Parent = gui,
	}, 1.8)
	dot = UI.new("Frame", {
		Name = "Dot",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(6, 6),
		BackgroundColor3 = Kit.CREAM,
		BackgroundTransparency = 0.15,
		BorderSizePixel = 0,
		Visible = false,
		Parent = gui,
	}, { UI.corner(0.5) }) :: Frame
	Forge.floorText(gui)
	local function redrawSoon()
		dirty = true
	end
	Build.Changed:Connect(redrawSoon)
	Works.LiftChanged:Connect(redrawSoon)
	State.StockChanged:Connect(redrawSoon)
	State.ProfileChanged:Connect(redrawSoon)
	gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(redrawSoon)
	UserInputService.LastInputTypeChanged:Connect(redrawSoon)
end

return Bar
