--!strict
-- Everything outside the strike itself: the sidebar down the left edge
-- (Work, Hammers, Build, Materials, Profile), the coin pill, the screens
-- behind each tab, and notices. Every tab but Work blurs the yard behind its
-- panels, as the references do. A red "!" on the Materials tab marks parts
-- found since you last looked.

local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local Shared = ReplicatedStorage.Shared
local Types = require(Shared.Types)
local Format = require(Shared.Logic.Format)

local Client = script.Parent.Parent
local State = require(Client.State)
local UI = require(Client.UI)
local Forge = require(Client.Forge)
local Sounds = require(Client.Sounds)
local HammerModel = require(Client.HammerModel)
local Screens = Client.Screens
local Inventory = require(Screens.Inventory)
local ProfileCard = require(Screens.ProfileCard)

type Tab = State.Tab
type TabButton = { button: TextButton, label: TextLabel, icon: Frame }

-- each tab a tile: its icon over its word
local TABS: { { id: Tab, label: string, icon: string } } = {
	{ id = "work", label = "Work", icon = "nail" },
	{ id = "hammers", label = "Hammers", icon = "hammer" },
	{ id = "build", label = "Build", icon = "anvil" },
	{ id = "materials", label = "Materials", icon = "cubes" },
	{ id = "profile", label = "Profile", icon = "profile" },
}
local BLUR_SIZE = 18
-- The sidebar, after its reference: a dark panel with a gold rim down the
-- left edge, the tabs stacked in it as rounded tiles, each an icon over its
-- word; the open tile yellow with a dark icon and word, the rest dark with
-- white ones. In reference pixels on a screen 941 high; it stands at the
-- middle of the left edge, clear of the top bar's corner and a touch
-- screen's thumbstick. Five tiles a little smaller than the three were, so
-- the column still clears the luck pill above it.
local REF = Forge.SCREEN
local TAB_HEIGHT = 96
local TAB_GAP = 9
local NAV_PAD = 10
local TAB_TEXT = 23 -- the lettering's height
local TAB_ICON = 50 -- the icon's size
local OPEN_INK = Color3.fromHex("#3A2208")
local TILE_FILL = ColorSequence.new(Color3.fromHex("#3A2729"), Color3.fromHex("#2A1B1D"))
local NAV_HEIGHT = 2 * NAV_PAD + #TABS * TAB_HEIGHT + (#TABS - 1) * TAB_GAP
-- The pages' content stops above where the references' tab bar was (this
-- far down the reference): that part of the stage is centred on screen.
local CONTENT_BOTTOM = 834
-- the coin pill as each reference has it (x0, y0, x1, y1), and whether its
-- rim is the bright gold of Profile
local COINS: { [string]: { box: { number }, hot: boolean } } = {
	work = { box = { 1433, 34, 1647, 88 }, hot = true },
	profile = { box = { 1414, 37, 1643, 92 }, hot = true },
	hammers = { box = { 1400, 22, 1660, 88 }, hot = false },
	build = { box = { 1400, 22, 1660, 88 }, hot = false },
	collection = { box = { 1470, 39, 1648, 83 }, hot = false },
	missing = { box = { 1470, 39, 1648, 83 }, hot = false },
	materials = { box = { 1467, 40, 1648, 84 }, hot = false },
}

local Menu = {}

local gui: ScreenGui
local menuGui: ScreenGui
local stageArea: Frame
local stage: Frame
local nav: Frame
local coinPill: Frame
local coinLabel: TextLabel
local coinIcon: Frame
local notice: TextLabel
local newBadge: Frame
local seenKinds: { [string]: boolean }? = nil -- marks() when the Materials tab last opened
local blur: BlurEffect
local pages: { [string]: Frame } = {}
local tabButtons: { [string]: TabButton } = {}
local shownCoins = -1 -- -1 until the profile's coins arrive (no pop on join)
local noticeToken = 0
local libraryPending = false

---------------------------------------------------------------------------
-- Building
---------------------------------------------------------------------------
local function buildNav()
	nav = Forge.goldPanel(
		{
			Name = "Sidebar",
			AnchorPoint = Vector2.new(0, 0.5),
			Parent = menuGui,
		},
		22,
		{
			rimWidth = 2.5,
			inner = 0.12,
			top = Color3.fromHex("#3E2A30"),
			bottom = Color3.fromHex("#2B1D21"),
		}
	)
	local width = Forge.SIDEBAR_WIDTH
	local function box(x0: number, y0: number, x1: number, y1: number): (UDim2, UDim2)
		return Forge.at(Forge.rect(0, 0, width, NAV_HEIGHT), x0, y0, x1, y1)
	end
	for i, tab in TABS do
		local y0 = NAV_PAD + (i - 1) * (TAB_HEIGHT + TAB_GAP)
		local position, size = box(NAV_PAD, y0, width - NAV_PAD, y0 + TAB_HEIGHT)
		local scale = UI.new("UIScale") :: UIScale
		local button = UI.new("TextButton", {
			Name = tab.id,
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = position + UDim2.fromScale(size.X.Scale / 2, size.Y.Scale / 2),
			Size = size,
			AutoButtonColor = false,
			BackgroundColor3 = Color3.new(1, 1, 1),
			BackgroundTransparency = 0,
			Text = "",
			ZIndex = 2,
			Parent = nav,
		}, { scale }) :: TextButton
		UI.new("UIGradient", { Name = "Fill", Rotation = 90, Parent = button })
		Forge.corner(button, 18)
		Forge.goldRim(button, Forge.RIM_BRIGHT, 2.5)
		local glyph = Forge.icon(tab.icon, {
			Name = "Icon",
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.4),
			Size = UDim2.fromScale(TAB_ICON / TAB_HEIGHT, TAB_ICON / TAB_HEIGHT),
			SizeConstraint = Enum.SizeConstraint.RelativeYY,
			Color = Forge.REF_C.cream,
			ZIndex = 3,
			Parent = button,
		})
		local label = Forge.label({
			Name = "Label",
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.8),
			Size = UDim2.fromScale(0.92, TAB_TEXT / TAB_HEIGHT),
			TextXAlignment = Enum.TextXAlignment.Center,
			TextColor3 = Forge.REF_C.cream,
			Text = tab.label,
			ZIndex = 3,
			Parent = button,
		}, 2)
		button.MouseButton1Down:Connect(function()
			TweenService:Create(scale, UI.Tweens.fast, { Scale = 0.94 }):Play()
		end)
		button.MouseButton1Up:Connect(function()
			TweenService:Create(scale, UI.Tweens.pop, { Scale = 1 }):Play()
		end)
		button.MouseLeave:Connect(function()
			TweenService:Create(scale, UI.Tweens.fast, { Scale = 1 }):Play()
		end)
		button.Activated:Connect(function()
			if State.tab ~= tab.id then
				Sounds.play("click", 1.2)
				State.setTab(tab.id)
			end
		end)
		tabButtons[tab.id] = { button = button, label = label, icon = glyph }
	end

	-- parts found since the Materials tab last opened
	newBadge = UI.new("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.9, 0.1),
		Size = UDim2.fromScale(0.26, 0.26),
		SizeConstraint = Enum.SizeConstraint.RelativeYY,
		BackgroundColor3 = Color3.fromHex("#E23B3B"),
		Visible = false,
		ZIndex = 4,
		Parent = tabButtons.materials.button,
	}, { UI.corner(1), UI.stroke(Color3.new(1, 1, 1), 2, 0) })
	Forge.text({
		Size = UDim2.fromScale(1, 1),
		TextXAlignment = Enum.TextXAlignment.Center,
		FontFace = Forge.Fonts.display,
		Text = "!",
		ZIndex = 5,
		Parent = newBadge,
	})
end

-- Sizes the sidebar to the screen, and the pages' area beside it.
local function placeNav()
	local height = menuGui.AbsoluteSize.Y
	local k = height / REF.y1
	nav.Position = UDim2.new(0, Forge.SIDEBAR_MARGIN * k, 0.5, 0)
	nav.Size = UDim2.fromOffset(Forge.SIDEBAR_WIDTH * k, NAV_HEIGHT * k)
	local right = Forge.sidebarRight(height)
	stageArea.Position = UDim2.fromOffset(right, 0)
	stageArea.Size = UDim2.new(1, -right, 1, 0)
end

local coinRim: UIGradient? = nil

local function buildCoins()
	-- a dark pill with a thin gold rim, the coin and the count in pale gold
	coinPill = UI.new("Frame", {
		Name = "Coins",
		AnchorPoint = Vector2.new(1, 0),
		BackgroundColor3 = Color3.new(1, 1, 1),
		BackgroundTransparency = 0.04,
		BorderSizePixel = 0,
		Parent = menuGui,
	}) :: Frame
	UI.new("UIGradient", {
		Color = ColorSequence.new(Color3.fromHex("#4A2B28"), Color3.fromHex("#2A1A1A")),
		Rotation = 90,
		Parent = coinPill,
	})
	Forge.corner(coinPill, 14)
	coinRim = Forge.goldRim(coinPill, Forge.RIM_HOT, 2.5):FindFirstChildOfClass("UIGradient")
	UI.new("UIScale", { Parent = coinPill })
	coinIcon = Forge.icon(Forge.COIN, {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Parent = coinPill,
	})
	coinLabel = Forge.label({
		AnchorPoint = Vector2.new(1, 0.5),
		TextXAlignment = Enum.TextXAlignment.Right,
		TextColor3 = Forge.REF_C.coinText,
		Text = "0",
		Parent = coinPill,
	}, 2)

	notice = Forge.text({
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, 0.08),
		Size = UDim2.fromScale(0.5, 0.042),
		TextXAlignment = Enum.TextXAlignment.Center,
		TextColor3 = Color3.fromHex("#FFB347"),
		TextStrokeTransparency = 0.2,
		TextTransparency = 1,
		ZIndex = 30,
		Parent = gui,
	})
end

-- Puts the coin pill where the open screen's reference has it: measured
-- from the screen's top right, in reference pixels.
local function placeCoins()
	local look = COINS[State.tab] or COINS.work
	local b = look.box
	local k = Forge.k
	local w, h = (b[3] - b[1]) * k, (b[4] - b[2]) * k
	coinPill.Position = UDim2.new(1, -(REF.x1 - b[3]) * k, 0, b[2] * k)
	coinPill.Size = UDim2.fromOffset(w, h)
	coinIcon.Position = UDim2.fromOffset(0.575 * h, h / 2)
	coinIcon.Size = UDim2.fromOffset(0.58 * h, 0.58 * h)
	coinLabel.Position = UDim2.new(1, -0.28 * h, 0.5, 0)
	coinLabel.Size = UDim2.new(1, -1.3 * h, 0.68, 0)
	if coinRim then
		coinRim.Color = if look.hot then Forge.RIM_HOT else Forge.RIM_PANEL
	end
end

-- The pages sit on a stage of the references' shape, as big as fits right
-- of the sidebar, their content (the stage above where the references' tab
-- bar was) centred on the screen.
local function buildPages()
	stageArea = UI.new("Frame", {
		Name = "StageArea",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Parent = menuGui,
	})
	stage = UI.new("Frame", {
		Name = "Stage",
		AnchorPoint = Vector2.new(0.5, CONTENT_BOTTOM / 2 / REF.y1),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Parent = stageArea,
	}, {
		UI.new("UIAspectRatioConstraint", { AspectRatio = REF.x1 / REF.y1 }),
	})
	-- strokes, corners and glows follow the stage's size
	local function rescale()
		local h = stage.AbsoluteSize.Y
		if h > 0 then
			Forge.setScale(h / REF.y1)
		end
		if coinPill then
			placeCoins()
		end
	end
	stage:GetPropertyChangedSignal("AbsoluteSize"):Connect(rescale)
	rescale()
	for _, tab in TABS do
		if tab.id ~= "work" then
			pages[tab.id] = UI.new("Frame", {
				Name = tab.id,
				Size = UDim2.fromScale(1, 1),
				BackgroundTransparency = 1,
				Visible = false,
				Parent = stage,
			})
		end
	end
	Inventory.build({ hammers = pages.hammers, build = pages.build, materials = pages.materials })
	ProfileCard.build(pages.profile)
end

---------------------------------------------------------------------------
-- State
---------------------------------------------------------------------------
-- What the "!" compares: every part (stash key) ever found.
local function marks(profile: Types.Profile): { [string]: boolean }
	return table.clone(profile.found)
end

local function opened(tab: string)
	if tab == "materials" then
		local profile = State.profile
		if profile then
			seenKinds = marks(profile)
		end
		newBadge.Visible = false
	end
	if tab == "hammers" or tab == "build" or tab == "materials" then
		Inventory.opened(tab :: Inventory.Page)
	elseif tab == "profile" then
		ProfileCard.opened()
	end
end

local ACTIVE_FILL = ColorSequence.new({
	ColorSequenceKeypoint.new(0, Color3.fromHex("#FED33C")),
	ColorSequenceKeypoint.new(0.45, Color3.fromHex("#FCC432")),
	ColorSequenceKeypoint.new(1, Color3.fromHex("#E68E0F")),
})

local function styleTabs()
	for id, tab in tabButtons do
		local active = id == State.tab
		-- the open tile yellow with dark ink; the rest dark with white
		local fill = tab.button:FindFirstChild("Fill")
		if fill and fill:IsA("UIGradient") then
			fill.Color = if active then ACTIVE_FILL else TILE_FILL
		end
		local rim = tab.button:FindFirstChild("Rim")
		if rim and rim:IsA("UIStroke") then
			rim.Enabled = active
		end
		local ink = if active then OPEN_INK else Forge.REF_C.cream
		tab.label.TextColor3 = ink
		local stroke = tab.label:FindFirstChildOfClass("UIStroke")
		if stroke then
			stroke.Color = if active then Color3.fromHex("#FFD24A") else Forge.REF_C.outline
		end
		Forge.recolorIcon(tab.icon, ink)
	end
	if coinPill then
		placeCoins()
	end
end

local function updateBlur()
	local want = State.tab ~= "work"
	TweenService:Create(blur, UI.Tweens.smooth, { Size = if want then BLUR_SIZE else 0 }):Play()
end

local function layout()
	for id, page in pages do
		local show = State.tab == id
		if show and not page.Visible then
			opened(id)
			UI.show(page, true)
		elseif not show then
			page.Visible = false
		end
	end
	styleTabs()
	updateBlur()
end

local function refreshCoins()
	local coins = State.coins
	if shownCoins >= 0 and coins > shownCoins then
		UI.pop(coinPill, 1.12)
	end
	if State.profile then
		shownCoins = coins
	end
	coinLabel.Text = Format.number(coins)
	ProfileCard.refresh()
end

local function onProfileChanged()
	local profile = State.profile
	if profile then
		local now = marks(profile)
		if not seenKinds then
			seenKinds = now
		end
		local unseen = false
		for id in now do
			if seenKinds and not seenKinds[id] then
				unseen = true
			end
		end
		newBadge.Visible = unseen and State.tab ~= "materials"
	end
	Inventory.refresh()
	ProfileCard.refresh()
end

local function onNotice(message: string)
	if State.atBench() then
		return -- the HUD shows notices at the bench
	end
	noticeToken += 1
	local mine = noticeToken
	notice.Text = message
	notice.TextTransparency = 0
	notice.TextStrokeTransparency = 0.2
	UI.pop(notice, 1.2)
	task.delay(2.5, function()
		if noticeToken == mine then
			TweenService
				:Create(
					notice,
					UI.Tweens.smooth,
					{ TextTransparency = 1, TextStrokeTransparency = 1 }
				)
				:Play()
		end
	end)
end

function Menu.init()
	gui = UI.screen("Menu", 10)
	-- the tabs, the coin pill and the pages lie out as in the references,
	-- over the whole screen (the corners the top bar uses stay clear)
	menuGui = UI.screen("Menus", 9)
	menuGui.ScreenInsets = Enum.ScreenInsets.DeviceSafeInsets
	local existing = Lighting:FindFirstChild("MenuBlur")
	blur = if existing and existing:IsA("BlurEffect")
		then existing
		else UI.new("BlurEffect", { Name = "MenuBlur", Size = 0, Parent = Lighting })
	buildPages()
	buildNav()
	buildCoins()
	Forge.flatten(gui) -- no borders inside borders
	menuGui:GetPropertyChangedSignal("AbsoluteSize"):Connect(placeNav)
	placeNav()

	State.TabChanged:Connect(layout)
	State.ProfileChanged:Connect(onProfileChanged)
	State.CoinsChanged:Connect(refreshCoins)
	State.Notice:Connect(onNotice)
	-- A hammer's Creator Store model has arrived: redraw the previews. They
	-- arrive one by one on join, so redraw once for a burst of them.
	HammerModel.LibraryChanged:Connect(function()
		if libraryPending then
			return
		end
		libraryPending = true
		task.delay(0.4, function()
			libraryPending = false
			if State.profile then
				Inventory.refresh()
			end
		end)
	end)
end

function Menu.start()
	layout()
	refreshCoins()
	if State.profile then
		onProfileChanged()
	end
	RunService.Heartbeat:Connect(function()
		local t = os.clock()
		Forge.animate(t)
		Inventory.frame(t)
	end)
end

return Menu
