--!strict
-- A small box of words over what the mouse is on (request: "Do 1-8"; the
-- potion chips at the bench and the bottles in the Robux Shop's bundles):
-- a title in its own colour and a line under it (or either alone), kept up
-- to date while it shows (a potion's time left ticks). On a touch screen a
-- tap shows it for a few seconds.
--
-- It draws on a layer of its own over every menu, placed over what it
-- tells of (under it when there is no room above), kept on the screen.
-- A plain dark rounded box with no rim (request: "for boxes like
-- these, remove the borders").

local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local Client = script.Parent
local UI = require(Client.UI)
local Forge = require(Client.Forge)

local Tooltip = {}

export type Content = {
	title: string?,
	color: Color3?,
	line: string?,
}

-- its size, as shares of the screen's height, and at least so many pixels
local WIDTH, HEIGHT, GAP = 0.34, 0.1, 0.012
local WIDTH_MIN, HEIGHT_MIN = 230, 44
-- where its title and its line stand in it, as shares of HEIGHT
local PAD, TITLE_H, LINE_Y, LINE_H = 0.1, 0.34, 0.48, 0.42
-- the line's lettering: as small as it gets (a share of the screen's height,
-- and pixels) before the box grows by a row (request: "increase the font
-- size of this"; it was 0.0168 and 11), how tall a row is and how wide a
-- character, in lettering sizes
local LETTER, LETTER_MIN = 0.025, 16
local ROW, CHAR = 1.25, 0.54
-- the box may be so many times as wide where that saves the line a row
local WIDE = 1.35
-- how often what it says is read again while it shows (seconds)
local REFRESH = 0.2
-- how long a tap shows it for on a touch screen (seconds): at least this,
-- longer for a long line, so many seconds a character
local TAP_TIME, TAP_READ = 3, 0.075
local FILL = Color3.fromHex("#24140E")
local CREAM = Color3.fromHex("#FFF1DC")

local layer: Frame? = nil
local box: Frame
local title: TextLabel
local line: TextLabel
local scale: UIScale
local target: GuiObject? = nil
local source: (() -> Content?)? = nil
local hideAt = math.huge
local nextRead = 0
local driver: RBXScriptConnection? = nil

local function surface(): Frame
	local existing = layer
	if existing and existing.Parent then
		return existing
	end
	local gui = UI.screen("Tooltip", 16)
	gui.IgnoreGuiInset = true
	gui.ScreenInsets = Enum.ScreenInsets.None
	local frame = UI.new("Frame", {
		Name = "Layer",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Parent = gui,
	}) :: Frame
	box = UI.new("Frame", {
		Name = "Tip",
		BackgroundColor3 = FILL,
		BackgroundTransparency = 0.06,
		BorderSizePixel = 0,
		Visible = false,
		ZIndex = 10,
		Parent = frame,
	}, {
		UI.corner(0.18),
	}) :: Frame
	scale = UI.new("UIScale", { Parent = box }) :: UIScale
	title = Forge.label({
		Name = "Title",
		Position = UDim2.fromScale(0.06, 0.1),
		Size = UDim2.fromScale(0.88, 0.34),
		ZIndex = 11,
		Parent = box,
	}, 0)
	line = Forge.label({
		Name = "Line",
		Position = UDim2.fromScale(0.06, 0.48),
		Size = UDim2.fromScale(0.88, 0.42),
		FontFace = Forge.Fonts.soft,
		TextColor3 = CREAM,
		TextWrapped = true,
		TextYAlignment = Enum.TextYAlignment.Top,
		ZIndex = 11,
		Parent = box,
	}, 0)
	layer = frame
	return frame
end

-- Whether `gui` and everything it stands in are showing.
local function showing(gui: GuiObject): boolean
	local at: Instance? = gui
	while at do
		if at:IsA("GuiObject") and not at.Visible then
			return false
		elseif at:IsA("LayerCollector") then
			return at.Enabled
		end
		at = at.Parent
	end
	return false
end

local function hide()
	target = nil
	source = nil
	hideAt = math.huge
	if layer then
		box.Visible = false
	end
	if driver then
		driver:Disconnect()
		driver = nil
	end
end

-- Says what the source says now and stands the box over the target;
-- false when there is nothing to say (or nothing to say it of).
local function update(): boolean
	local gui, read = target, source
	if not gui or not read or not showing(gui) then
		return false
	end
	local content = read()
	if not content then
		return false
	end
	local frame = surface()
	title.Text = content.title or ""
	title.Visible = content.title ~= nil
	title.TextColor3 = content.color or CREAM
	line.Text = content.line or ""
	line.Visible = content.line ~= nil
	local screen = frame.AbsoluteSize
	local w, gap = math.max(WIDTH_MIN, screen.Y * WIDTH), screen.Y * GAP
	local base = math.max(HEIGHT_MIN, screen.Y * HEIGHT)
	local h
	if content.line then
		-- a line of more rows than fit makes the box taller
		local letter = math.max(LETTER_MIN, screen.Y * LETTER)
		local long = #content.line * CHAR * letter / 0.88
		local widest = math.min(w * WIDE, math.max(w, screen.X - gap * 2))
		if math.ceil(long / widest) < math.ceil(long / w) then
			w = math.max(w, math.min(widest, long * 1.04))
		end
		local rows = math.ceil(long / w)
		local lineH = math.max(base * LINE_H, rows * letter * ROW)
		local lineY = if content.title then LINE_Y else PAD
		h = base * (lineY + PAD) + lineH
		title.Position = UDim2.fromScale(0.06, base * PAD / h)
		title.Size = UDim2.fromScale(0.88, base * TITLE_H / h)
		line.Position = UDim2.fromScale(0.06, base * lineY / h)
		line.Size = UDim2.fromScale(0.88, lineH / h)
	else
		-- the title alone fills the box's middle
		h = base * 0.55
		title.Position = UDim2.fromScale(0.06, 0.25)
		title.Size = UDim2.fromScale(0.88, 0.5)
	end
	local at = gui.AbsolutePosition - frame.AbsolutePosition
	local size = gui.AbsoluteSize
	local x = at.X + size.X / 2 - w / 2
	local y = at.Y - gap - h
	if y < gap then
		y = at.Y + size.Y + gap
	end
	x = math.clamp(x, gap, math.max(gap, screen.X - w - gap))
	box.Size = UDim2.fromOffset(w, h)
	box.Position = UDim2.fromOffset(x, y)
	return true
end

local function step()
	local now = os.clock()
	if now >= hideAt then
		hide()
		return
	end
	if now >= nextRead then
		nextRead = now + REFRESH
		if not update() then
			hide()
		end
	end
end

local function show(gui: GuiObject, read: () -> Content?, forSeconds: number?)
	surface()
	target = gui
	source = read
	hideAt = if forSeconds then os.clock() + forSeconds else math.huge
	nextRead = os.clock() + REFRESH
	if not update() then
		hide()
		return
	end
	if not box.Visible then
		box.Visible = true
		scale.Scale = 0.9
		TweenService:Create(scale, UI.Tweens.fast, { Scale = 1 }):Play()
	end
	if not driver then
		driver = RunService.Heartbeat:Connect(step)
	end
end

-- Shows what `read` says over `gui` while the mouse is on it (or a tap
-- has just shown it); `read` is asked again while it shows, and nil from
-- it hides the box.
function Tooltip.attach(gui: GuiObject, read: () -> Content?)
	gui.MouseEnter:Connect(function()
		show(gui, read)
	end)
	gui.MouseLeave:Connect(function()
		if target == gui then
			hide()
		end
	end)
	gui.InputBegan:Connect(function(input: InputObject)
		if input.UserInputType == Enum.UserInputType.Touch then
			local content = read()
			local long = if content and content.line then #content.line * TAP_READ else 0
			show(gui, read, math.max(TAP_TIME, long))
		end
	end)
end

-- Hides the box whatever it shows (a page closing under it).
function Tooltip.hide()
	hide()
end

-- The box (for the offline previews to find it).
function Tooltip.box(): Frame?
	if layer then
		return box
	end
	return nil
end

return Tooltip
