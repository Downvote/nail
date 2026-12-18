--!strict
-- The loading screen at join. It lives in ReplicatedFirst, so it runs before
-- anything else has arrived, and it uses nothing that has to load: built-in
-- fonts and plain frames only, no uploaded images.
--
-- The main client (Client.Controllers.Loader, Shared.Logic.Loading) says
-- how far loading is through attributes on the local Player:
--   LoadProgress  number 0..1, the bar (already eased, never backwards)
--   LoadStatus    string, the line under the bar
--   LoadDone      true once everything is in
-- Until the first LoadProgress comes, the bar creeps on its own up to
-- CREEP; once LoadDone is set the screen fades and goes. If the main client
-- never says so (an error), it goes after FAILSAFE seconds anyway, and a
-- Skip button shows after SKIP_AFTER.

local Players = game:GetService("Players")
local ReplicatedFirst = game:GetService("ReplicatedFirst")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")

ReplicatedFirst:RemoveDefaultLoadingScreen()

local CREEP = 0.08 -- the bar's own creep before the main client reports
local CREEP_SPEED = 0.02 -- of the bar per second
local FAILSAFE = 60 -- seconds: go whatever, if the main client never says
local SKIP_AFTER = 15 -- seconds before Skip shows
local FADE = 0.6 -- seconds the screen takes to fade out

local DISPLAY = Font.new("rbxasset://fonts/families/FredokaOne.json", Enum.FontWeight.Regular)
local SOFT = Font.new("rbxasset://fonts/families/Nunito.json", Enum.FontWeight.Bold)

-- the menus' palette (Client.Forge)
local BACK_TOP = Color3.fromHex("#2A1D1C")
local BACK_BOTTOM = Color3.fromHex("#130C0B")
local GLOW = Color3.fromHex("#E0963A")
local TRACK = Color3.fromHex("#120A08")
local TRACK_RIM = Color3.fromHex("#5A3A26")
local FILL_LIGHT = Color3.fromHex("#FFD24A")
local FILL_DARK = Color3.fromHex("#E0963A")
local CREAM = Color3.fromHex("#FFF8EE")
local MUTED = Color3.fromHex("#C8B4AC")
local OUTLINE = Color3.fromHex("#22140C")

local gui = Instance.new("ScreenGui")
gui.Name = "Loading"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = true
gui.ScreenInsets = Enum.ScreenInsets.None
gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
gui.DisplayOrder = 1000

-- one group, so the whole screen fades as one
local root = Instance.new("CanvasGroup")
root.Name = "Root"
root.Size = UDim2.fromScale(1, 1)
root.BackgroundTransparency = 1
root.BorderSizePixel = 0
root.Active = true -- nothing behind it takes clicks
root.Parent = gui

-- the backdrop in a frame of its own: a gradient on the group itself would
-- tint everything in it
local back = Instance.new("Frame")
back.Name = "Back"
back.Size = UDim2.fromScale(1, 1)
back.BackgroundColor3 = Color3.new(1, 1, 1)
back.BorderSizePixel = 0
back.ZIndex = 0 -- under the glow and the bar
back.Parent = root
local shade = Instance.new("UIGradient")
shade.Rotation = 90
shade.Color = ColorSequence.new(BACK_TOP, BACK_BOTTOM)
shade.Parent = back

-- a warm glow behind the bar, like the forge's: rings of faint colour,
-- each smaller one on top, so the middle is warmest (no image to load)
local GLOW_RINGS = 9
for ring = 1, GLOW_RINGS do
	local size = 1 - (ring - 1) / GLOW_RINGS
	local blob = Instance.new("Frame")
	blob.Name = "Glow"
	blob.AnchorPoint = Vector2.new(0.5, 0.5)
	blob.Position = UDim2.fromScale(0.5, 0.56)
	blob.Size = UDim2.fromScale(0.95 * size, 0.95 * size)
	blob.BackgroundColor3 = GLOW
	blob.BackgroundTransparency = 0.97
	blob.BorderSizePixel = 0
	blob.Parent = root
	local round = Instance.new("UICorner")
	round.CornerRadius = UDim.new(0.5, 0)
	round.Parent = blob
	local aspect = Instance.new("UIAspectRatioConstraint")
	aspect.AspectRatio = 1.9
	aspect.Parent = blob
end

-- the middle column: status line, bar, percentage
local column = Instance.new("Frame")
column.Name = "Column"
column.AnchorPoint = Vector2.new(0.5, 0.5)
column.Position = UDim2.fromScale(0.5, 0.58)
column.Size = UDim2.new(0.42, 0, 0, 120)
column.BackgroundTransparency = 1
column.Parent = root
local columnWidth = Instance.new("UISizeConstraint")
columnWidth.MinSize = Vector2.new(260, 120)
columnWidth.MaxSize = Vector2.new(620, 120)
columnWidth.Parent = column

local function label(
	name: string,
	font: Font,
	size: number,
	color: Color3,
	y: number,
	height: number
): TextLabel
	local text = Instance.new("TextLabel")
	text.Name = name
	text.BackgroundTransparency = 1
	text.Position = UDim2.new(0, 0, 0, y)
	text.Size = UDim2.new(1, 0, 0, height)
	text.FontFace = font
	text.TextSize = size
	text.TextColor3 = color
	text.Text = ""
	text.Parent = column
	local stroke = Instance.new("UIStroke")
	stroke.Color = OUTLINE
	stroke.Thickness = 2
	stroke.Transparency = 0.2
	stroke.Parent = text
	return text
end

local status = label("Status", DISPLAY, 30, CREAM, 0, 40)
status.Text = "Loading"

local track = Instance.new("Frame")
track.Name = "Track"
track.Position = UDim2.new(0, 0, 0, 54)
track.Size = UDim2.new(1, 0, 0, 18)
track.BackgroundColor3 = TRACK
track.BackgroundTransparency = 0.15
track.BorderSizePixel = 0
track.Parent = column
local trackRound = Instance.new("UICorner")
trackRound.CornerRadius = UDim.new(1, 0)
trackRound.Parent = track
local trackRim = Instance.new("UIStroke")
trackRim.Color = TRACK_RIM
trackRim.Thickness = 2
trackRim.Parent = track

local fill = Instance.new("Frame")
fill.Name = "Fill"
fill.Position = UDim2.fromOffset(3, 3)
fill.Size = UDim2.new(0, 0, 1, -6)
fill.BackgroundColor3 = Color3.new(1, 1, 1)
fill.BorderSizePixel = 0
fill.Parent = track
local fillRound = Instance.new("UICorner")
fillRound.CornerRadius = UDim.new(1, 0)
fillRound.Parent = fill
local fillShade = Instance.new("UIGradient")
fillShade.Rotation = 90
fillShade.Color = ColorSequence.new(FILL_LIGHT, FILL_DARK)
fillShade.Parent = fill

local percent = label("Percent", SOFT, 20, MUTED, 82, 28)
percent.Text = "0%"

local skip = Instance.new("TextButton")
skip.Name = "Skip"
skip.AnchorPoint = Vector2.new(1, 1)
skip.Position = UDim2.new(1, -28, 1, -24)
skip.Size = UDim2.fromOffset(110, 40)
skip.BackgroundColor3 = TRACK
skip.BackgroundTransparency = 0.25
skip.BorderSizePixel = 0
skip.AutoButtonColor = true
skip.FontFace = SOFT
skip.TextSize = 20
skip.TextColor3 = CREAM
skip.Text = "Skip"
skip.Visible = false
skip.Parent = root
local skipRound = Instance.new("UICorner")
skipRound.CornerRadius = UDim.new(1, 0)
skipRound.Parent = skip
local skipRim = Instance.new("UIStroke")
skipRim.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
skipRim.Color = TRACK_RIM
skipRim.Thickness = 2
skipRim.Parent = skip

gui.Parent = playerGui

---------------------------------------------------------------------------

local started = os.clock()
local shown = 0
local creep = 0
local leaving = false
local beat: RBXScriptConnection? = nil

local function show(at: number)
	shown = math.max(shown, math.clamp(at, 0, 1))
	-- the fill keeps its rounded ends inside the track
	fill.Size = UDim2.new(shown, -6 * shown, 1, -6)
	local p = math.floor(shown * 100)
	if p >= 100 and shown < 1 then
		p = 99
	end
	percent.Text = `{p}%`
end

local function leave()
	if leaving then
		return
	end
	leaving = true
	show(1)
	if beat then
		beat:Disconnect()
		beat = nil
	end
	local tween = TweenService:Create(
		root,
		TweenInfo.new(FADE, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		{ GroupTransparency = 1 }
	)
	tween.Completed:Connect(function()
		gui:Destroy()
	end)
	tween:Play()
end

local function report()
	local text = player:GetAttribute("LoadStatus")
	if type(text) == "string" and text ~= "" then
		status.Text = text
	end
	local at = player:GetAttribute("LoadProgress")
	if type(at) == "number" and at == at then
		show(at)
	end
	if player:GetAttribute("LoadDone") == true then
		leave()
	end
end

player:GetAttributeChangedSignal("LoadStatus"):Connect(report)
player:GetAttributeChangedSignal("LoadProgress"):Connect(report)
player:GetAttributeChangedSignal("LoadDone"):Connect(report)
skip.Activated:Connect(leave)

beat = RunService.Heartbeat:Connect(function(dt)
	local age = os.clock() - started
	if player:GetAttribute("LoadProgress") == nil then
		creep = math.min(CREEP, creep + CREEP_SPEED * dt)
		show(creep)
	end
	if age >= SKIP_AFTER and not skip.Visible then
		skip.Visible = true
	end
	if age >= FAILSAFE then
		leave()
	end
end)

report()
