--!strict
-- Everything outside the strike itself: the sidebar down the left edge
-- (Work, Hammer, Materials, Potions, Market, Wheel), the screens behind
-- each tab, and notices. Every tab but Work blurs and darkens the yard and
-- puts its page straight on it, with no box round the page, as the
-- references do. A red "!" on the Materials tab marks parts found since you
-- last looked, and one on the Wheel tab a Daily Wheel spin still to use.

local Lighting = game:GetService("Lighting")
local ContentProvider = game:GetService("ContentProvider")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local Shared = ReplicatedStorage.Shared
local Types = require(Shared.Types)
local TextureIds = require(Shared.TextureIds)
local MenuBox = require(Shared.Logic.MenuBox)

local Client = script.Parent.Parent
local State = require(Client.State)
local UI = require(Client.UI)
local Forge = require(Client.Forge)
local Sounds = require(Client.Sounds)
local HammerModel = require(Client.HammerModel)
local Screens = Client.Screens
local Inventory = require(Screens.Inventory)
local MarketPage = require(Screens.MarketPage)
local PotionsPage = require(Screens.PotionsPage)
local WheelPage = require(Screens.WheelPage)

type Tab = State.Tab
type TabButton = { button: TextButton, label: TextLabel, icon: Frame }

-- each tab a pill: its icon, then its word
local TABS: { { id: Tab, label: string, icon: string } } = {
	{ id = "work", label = "Work", icon = "nail" },
	{ id = "hammer", label = "Hammer", icon = "hammer" },
	{ id = "materials", label = "Materials", icon = "cubes" },
	{ id = "potions", label = "Potions", icon = "potion" },
	{ id = "market", label = "Market", icon = "stall" },
	{ id = "wheel", label = "Wheel", icon = "wheel" },
}
local BLUR_SIZE = 18
-- How dark the yard goes behind a page: see-through this much at the left
-- edge (behind the sidebar), at a quarter across, and at the right.
local DIM_COLOR = Color3.fromHex("#140A07")
local DIM = { left = 0.35, quarter = 0.58, right = 0.62 }
-- One big soft dark box behind the whole menu, sidebar and page together,
-- on top of that wash: it covers everything the menu draws and `pad`
-- reference px more each side, and fades out over `feather` from its rim,
-- so the menu's outermost edge is still about half as dark as the middle.
-- `strength` is how dark its middle is (0..1); `native` is the fade's
-- corner in UiShade's own pixels.
local BACKDROP =
	{ color = Color3.fromHex("#0B0503"), strength = 0.55, pad = 48, feather = 96, native = 128 }
-- The sidebar, after the references: the tabs stacked down the left edge
-- as rounded pills with no panel round them, each its icon then its word;
-- the open pill yellow with a dark icon and word (the yellow slides from
-- tab to tab, easing in and out: Forge.slider), the rest dark and
-- see-through with a gold rim and cream ones. In reference pixels on a
-- screen 941 high; it stands at the middle of the left edge, clear of the
-- top bar's corner and a touch screen's thumbstick, and of the luck pill.
local REF = Forge.SCREEN
local TAB_HEIGHT = 66
local TAB_GAP = 12
local NAV_PAD = 0
local TAB_TEXT = 27 -- the lettering's height
local TAB_ICON = 44 -- the icon's size
local OPEN_INK = Color3.fromHex("#3A2208")
local NAV_HEIGHT = 2 * NAV_PAD + #TABS * TAB_HEIGHT + (#TABS - 1) * TAB_GAP
-- The pages' content stops above where the references' tab bar was (this
-- far down the reference): that part of the stage is centred on screen.
local CONTENT_BOTTOM = 834

local Menu = {}

local gui: ScreenGui
local menuGui: ScreenGui
local stageArea: Frame
local stage: Frame
local nav: Frame
local notice: TextLabel
local newBadge: Frame
local wheelBadge: Frame
local badgeSecond = -1
local seenKinds: { [string]: boolean }? = nil -- marks() when the Materials tab last opened
local blur: BlurEffect
local dim: Frame
local dimGui: ScreenGui
local backdrop: ImageLabel
-- where the pages draw: the union of every page's sheet, as fractions of
-- the stage (x0, y0, x1, y1)
local pagesSpan = { 0, 0, 1, 1 }
local pages: { [string]: Frame } = {}
local tabButtons: { [string]: TabButton } = {}
local tabSlider: Forge.Slider
local noticeToken = 0
local libraryPending = false

---------------------------------------------------------------------------
-- Building
---------------------------------------------------------------------------
local function buildNav()
	nav = UI.new("Frame", {
		Name = "Sidebar",
		AnchorPoint = Vector2.new(0, 0.5),
		BackgroundTransparency = 1,
		Parent = menuGui,
	}) :: Frame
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
			BackgroundTransparency = 1,
			Text = "",
			ZIndex = 2,
			Parent = nav,
		}, { scale }) :: TextButton
		local glyph = Forge.icon(tab.icon, {
			Name = "Icon",
			AnchorPoint = Vector2.new(0, 0.5),
			Position = UDim2.fromScale(16 / width, 0.5),
			Size = UDim2.fromScale(TAB_ICON / TAB_HEIGHT, TAB_ICON / TAB_HEIGHT),
			SizeConstraint = Enum.SizeConstraint.RelativeYY,
			Color = Forge.REF_C.cream,
			ZIndex = 3,
			Parent = button,
		})
		local label = Forge.label({
			Name = "Label",
			AnchorPoint = Vector2.new(0, 0.5),
			Position = UDim2.fromScale(72 / width, 0.5),
			Size = UDim2.fromScale((width - 72 - 14) / width, TAB_TEXT / TAB_HEIGHT),
			TextXAlignment = Enum.TextXAlignment.Left,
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
	-- the pills' dark backs, and the yellow that slides between them
	local ordered = {}
	for _, tab in TABS do
		table.insert(ordered, tabButtons[tab.id].button :: GuiObject)
	end
	tabSlider = Forge.slider(ordered, "side", "yolk")

	-- parts found since the Materials tab last opened; a spin of the Daily
	-- Wheel to use
	local function badge(parent: GuiObject): Frame
		local frame = UI.new("Frame", {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.95, 0.12),
			Size = UDim2.fromScale(0.36, 0.36),
			SizeConstraint = Enum.SizeConstraint.RelativeYY,
			BackgroundColor3 = Color3.fromHex("#E23B3B"),
			Visible = false,
			ZIndex = 4,
			Parent = parent,
		}, { UI.corner(1), UI.stroke(Color3.new(1, 1, 1), 2, 0) }) :: Frame
		Forge.text({
			Size = UDim2.fromScale(1, 1),
			TextXAlignment = Enum.TextXAlignment.Center,
			FontFace = Forge.Fonts.display,
			Text = "!",
			ZIndex = 5,
			Parent = frame,
		})
		return frame
	end
	newBadge = badge(tabButtons.materials.button)
	wheelBadge = badge(tabButtons.wheel.button)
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

-- The box `frame` covers as fractions of the stage, from the scale layout
-- of it and every frame between it and the stage (the pages lay out by
-- scale), so a hidden page counts as much as the open one.
local function onStage(frame: GuiObject): (number, number, number, number)
	local x0, y0, x1, y1 = 0, 0, 1, 1
	local node: Instance? = frame
	while node and node ~= stage and node:IsA("GuiObject") do
		local p, size, a = node.Position, node.Size, node.AnchorPoint
		local left = p.X.Scale - a.X * size.X.Scale
		local top = p.Y.Scale - a.Y * size.Y.Scale
		x0, x1 = left + x0 * size.X.Scale, left + x1 * size.X.Scale
		y0, y1 = top + y0 * size.Y.Scale, top + y1 * size.Y.Scale
		node = node.Parent
	end
	return x0, y0, x1, y1
end

-- Notes where the pages draw: every sheet of every page (a page's own,
-- and the picker's in the Hammer page).
local function measurePages()
	local span = { math.huge, math.huge, -math.huge, -math.huge }
	for _, page in pages do
		for _, sheet in page:GetDescendants() do
			if sheet.Name == "Sheet" and sheet:IsA("GuiObject") then
				local x0, y0, x1, y1 = onStage(sheet)
				span = {
					math.min(span[1], x0),
					math.min(span[2], y0),
					math.max(span[3], x1),
					math.max(span[4], y1),
				}
			end
		end
	end
	if span[1] < span[3] and span[2] < span[4] then
		pagesSpan = span
	end
end

-- Fits the backdrop round the sidebar and where the pages draw
-- (Shared.Logic.MenuBox). It lives on the MenuDim screen, under the coins
-- and the banner, so it is placed in that screen's own space. While the
-- screen is still being laid out it waits: it is placed again when
-- anything it covers moves or resizes, and whenever a menu opens.
local function placeBackdrop()
	local navPos, navSize = nav.AbsolutePosition, nav.AbsoluteSize
	local stagePos, stageSize = stage.AbsolutePosition, stage.AbsoluteSize
	local screenPos, screenSize = dimGui.AbsolutePosition, dimGui.AbsoluteSize
	local box = MenuBox.place({
		screen = { x = screenPos.X, y = screenPos.Y, w = screenSize.X, h = screenSize.Y },
		nav = { x0 = navPos.X, y0 = navPos.Y, x1 = navPos.X + navSize.X, y1 = navPos.Y + navSize.Y },
		pages = {
			x0 = stagePos.X + pagesSpan[1] * stageSize.X,
			y0 = stagePos.Y + pagesSpan[2] * stageSize.Y,
			x1 = stagePos.X + pagesSpan[3] * stageSize.X,
			y1 = stagePos.Y + pagesSpan[4] * stageSize.Y,
		},
		stageHeight = stageSize.Y,
		refHeight = REF.y1,
		pad = BACKDROP.pad,
		feather = BACKDROP.feather,
		native = BACKDROP.native,
	})
	if box then
		backdrop.Position = UDim2.fromOffset(box.x, box.y)
		backdrop.Size = UDim2.fromOffset(box.w, box.h)
		backdrop.SliceScale = box.slice
	end
end

local function buildNotice()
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
	Inventory.build({ hammer = pages.hammer, materials = pages.materials })
	PotionsPage.build(pages.potions)
	MarketPage.build(pages.market)
	WheelPage.build(pages.wheel)
end

-- The dark wash over the yard behind a page (with the blur), darkest at
-- the left edge behind the sidebar. Under every other screen.
local function buildDim()
	dimGui = UI.screen("MenuDim", 2)
	dimGui.IgnoreGuiInset = true
	dimGui.ScreenInsets = Enum.ScreenInsets.None
	dim = UI.new("Frame", {
		Name = "Dim",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = DIM_COLOR,
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Parent = dimGui,
	}, {
		UI.new("UIGradient", {
			Transparency = NumberSequence.new({
				NumberSequenceKeypoint.new(0, DIM.left),
				NumberSequenceKeypoint.new(0.25, DIM.quarter),
				NumberSequenceKeypoint.new(1, DIM.right),
			}),
		}),
	}) :: Frame
	-- UiShade: a white disc fading to nothing at its rim, drawn nine-slice
	-- so the middle stays evenly dark and only the edges fade
	backdrop = UI.new("ImageLabel", {
		Name = "Backdrop",
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Image = TextureIds.UiShade or "",
		ImageColor3 = BACKDROP.color,
		ImageTransparency = 1,
		ScaleType = Enum.ScaleType.Slice,
		-- selene: allow(undefined_variable) -- Roblox's Rect, missing from selene's std
		SliceCenter = Rect.new(127, 127, 129, 129),
		ZIndex = 2,
		Parent = dimGui,
	}) :: ImageLabel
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
	if tab == "hammer" or tab == "materials" then
		Inventory.opened(tab :: Inventory.Page)
	elseif tab == "potions" then
		PotionsPage.opened()
		if State.profile then
			PotionsPage.refresh(State.profile)
		end
	elseif tab == "market" then
		if State.profile then
			MarketPage.refresh(State.profile)
		end
	elseif tab == "wheel" then
		if State.profile then
			WheelPage.refresh(State.profile)
		end
	end
end

-- The Wheel tab's "!": a spin left today, and the page not open.
local function markWheel()
	local profile = State.profile
	wheelBadge.Visible = profile ~= nil and State.tab ~= "wheel" and WheelPage.hasSpin(profile)
end

-- A tab's icon and word: dark on the yellow, cream on the rest.
local function inkTab(tab: TabButton, open: boolean)
	local ink = if open then OPEN_INK else Forge.REF_C.cream
	tab.label.TextColor3 = ink
	local stroke = tab.label:FindFirstChildOfClass("UIStroke")
	if stroke then
		stroke.Color = if open then Color3.fromHex("#FFD24A") else Forge.REF_C.outline
	end
	Forge.recolorIcon(tab.icon, ink)
end

-- The yellow slides to the open tab; its icon and word go dark as it
-- arrives, the others' cream at once.
local function styleTabs()
	for id, tab in tabButtons do
		if id ~= State.tab then
			inkTab(tab, false)
		end
	end
	local open = tabButtons[State.tab]
	if open then
		tabSlider.select(open.button, false, function()
			inkTab(open, true)
		end)
	end
end

local function updateBlur()
	local want = State.tab ~= "work"
	if want then
		placeBackdrop()
	end
	TweenService:Create(blur, UI.Tweens.smooth, { Size = if want then BLUR_SIZE else 0 }):Play()
	TweenService:Create(dim, UI.Tweens.smooth, { BackgroundTransparency = if want then 0 else 1 })
		:Play()
	TweenService:Create(backdrop, UI.Tweens.smooth, {
		ImageTransparency = if want then 1 - BACKDROP.strength else 1,
	}):Play()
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
	markWheel()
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
		if pages.market.Visible then
			MarketPage.refresh(profile)
		end
		if pages.potions.Visible then
			PotionsPage.refresh(profile)
		end
		-- the wheel's page keeps its profile even shut: a spin may land there
		WheelPage.refresh(profile)
		markWheel()
	end
	Inventory.refresh()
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
	-- the tabs and the pages lie out as in the references,
	-- over the whole screen (the corners the top bar uses stay clear)
	menuGui = UI.screen("Menus", 9)
	menuGui.ScreenInsets = Enum.ScreenInsets.DeviceSafeInsets
	local existing = Lighting:FindFirstChild("MenuBlur")
	blur = if existing and existing:IsA("BlurEffect")
		then existing
		else UI.new("BlurEffect", { Name = "MenuBlur", Size = 0, Parent = Lighting })
	buildDim()
	buildPages()
	buildNav()
	buildNotice()
	Forge.flatten(gui) -- no borders inside borders
	menuGui:GetPropertyChangedSignal("AbsoluteSize"):Connect(placeNav)
	placeNav()
	measurePages()
	for _, frame: GuiBase2d in { nav, stage, dimGui } do
		frame:GetPropertyChangedSignal("AbsolutePosition"):Connect(placeBackdrop)
		frame:GetPropertyChangedSignal("AbsoluteSize"):Connect(placeBackdrop)
	end
	placeBackdrop()
	-- fetch the box's image now, so it is in by the first time a menu opens
	task.spawn(function()
		pcall(function()
			ContentProvider:PreloadAsync({ backdrop })
		end)
	end)

	State.TabChanged:Connect(layout)
	State.ProfileChanged:Connect(onProfileChanged)
	State.Notice:Connect(onNotice)
	State.PackOpened:Connect(function(_packId: string, potionId: string)
		PotionsPage.packOpened(potionId)
	end)
	State.WheelSpun:Connect(WheelPage.spun)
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
	if State.profile then
		onProfileChanged()
	end
	RunService.Heartbeat:Connect(function()
		local t = os.clock()
		Forge.animate(t)
		Inventory.frame(t)
		MarketPage.frame(pages.market)
		PotionsPage.frame(pages.potions)
		WheelPage.frame(pages.wheel)
		-- a new wheel day brings the "!" back
		local second = math.floor(t)
		if second ~= badgeSecond then
			badgeSecond = second
			markWheel()
		end
	end)
end

return Menu
