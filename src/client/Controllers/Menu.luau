--!strict
-- Everything outside the strike itself: the sidebar down the left edge
-- (Work, Hammer, Materials, Potions, Market), the screens behind each tab,
-- and notices. Every tab but Work blurs and darkens the yard and puts its
-- page straight on it, with no box round the page, as the references do. A
-- red "!" on the Materials tab marks parts found since you last looked.

local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local Shared = ReplicatedStorage.Shared
local Types = require(Shared.Types)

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

type Tab = State.Tab
type TabButton = { button: TextButton, label: TextLabel, icon: Frame }

-- each tab a pill: its icon, then its word
local TABS: { { id: Tab, label: string, icon: string } } = {
	{ id = "work", label = "Work", icon = "nail" },
	{ id = "hammer", label = "Hammer", icon = "hammer" },
	{ id = "materials", label = "Materials", icon = "cubes" },
	{ id = "potions", label = "Potions", icon = "potion" },
	{ id = "market", label = "Market", icon = "stall" },
}
local BLUR_SIZE = 18
-- How dark the yard goes behind a page: see-through this much at the left
-- edge (behind the sidebar), at a quarter across, and at the right.
local DIM_COLOR = Color3.fromHex("#140A07")
local DIM = { left = 0.35, quarter = 0.58, right = 0.62 }
-- The sidebar, after the references: the tabs stacked down the left edge
-- as rounded pills with no panel round them, each its icon then its word;
-- the open pill yellow with a dark icon and word (the yellow slides from
-- tab to tab, easing in and out: Forge.slider), the rest dark and
-- see-through with a gold rim and cream ones. In reference pixels on a
-- screen 941 high; it stands at the middle of the left edge, clear of the
-- top bar's corner and a touch screen's thumbstick, and of the luck pill.
local REF = Forge.SCREEN
local TAB_HEIGHT = 68
local TAB_GAP = 14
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
local seenKinds: { [string]: boolean }? = nil -- marks() when the Materials tab last opened
local blur: BlurEffect
local dim: Frame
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

	-- parts found since the Materials tab last opened
	newBadge = UI.new("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.95, 0.12),
		Size = UDim2.fromScale(0.36, 0.36),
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
end

-- The dark wash over the yard behind a page (with the blur), darkest at
-- the left edge behind the sidebar. Under every other screen.
local function buildDim()
	local dimGui = UI.screen("MenuDim", 2)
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
	end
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
	TweenService:Create(blur, UI.Tweens.smooth, { Size = if want then BLUR_SIZE else 0 }):Play()
	TweenService:Create(dim, UI.Tweens.smooth, { BackgroundTransparency = if want then 0 else 1 })
		:Play()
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

	State.TabChanged:Connect(layout)
	State.ProfileChanged:Connect(onProfileChanged)
	State.Notice:Connect(onNotice)
	State.PackOpened:Connect(function(_packId: string, potionId: string)
		PotionsPage.packOpened(potionId)
	end)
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
	end)
end

return Menu
