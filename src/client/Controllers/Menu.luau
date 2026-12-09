--!strict
-- Everything outside the strike itself: the bottom tab bar (Work, Hammers,
-- Materials, Train, Profile), the coin pill, the screens behind each tab,
-- the run summary and chest reveals, and notices. Leaving the Work tab (or
-- opening a summary or reveal) blurs the workshop behind the panels.

local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local Shared = ReplicatedStorage.Shared
local Format = require(Shared.Logic.Format)

local Client = script.Parent.Parent
local State = require(Client.State)
local UI = require(Client.UI)
local Forge = require(Client.Forge)
local Sounds = require(Client.Sounds)
local HammerModel = require(Client.HammerModel)
local Screens = Client.Screens
local Collection = require(Screens.Collection)
local MaterialPicker = require(Screens.MaterialPicker)
local TrainingCard = require(Screens.TrainingCard)
local ProfileCard = require(Screens.ProfileCard)
local Summary = require(Screens.Summary)
local Reveal = require(Screens.Reveal)

local C = Forge.C

type Tab = State.Tab
type TabButton = { button: TextButton, label: TextLabel, icon: Frame }

local TABS: { { id: Tab, label: string, icon: string } } = {
	{ id = "work", label = "Work", icon = "hammers" },
	{ id = "hammers", label = "Hammers", icon = "hammer" },
	{ id = "materials", label = "Materials", icon = "material" },
	{ id = "train", label = "Train", icon = "train" },
	{ id = "profile", label = "Profile", icon = "profile" },
}
local BLUR_SIZE = 18
-- The mockup's tab bar: cream on the amber active tab, mauve-grey elsewhere.
local ACTIVE_TEXT = Color3.fromHex("#FFF8EC")
local IDLE_TEXT = Color3.fromHex("#CDB7B8")
local IDLE_ICON = Color3.fromHex("#B9A3A5")

local Menu = {}

local gui: ScreenGui
local nav: Frame
local coinPill: Frame
local coinLabel: TextLabel
local notice: TextLabel
local chestBadge: Frame
local chestBadgeText: TextLabel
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
	nav = Forge.panel({
		Name = "Tabs",
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.fromScale(0.5, 0.985),
		Size = UDim2.fromScale(0.8, 0.085),
		Parent = gui,
	})
	UI.new("UISizeConstraint", { MaxSize = Vector2.new(1240, 92), Parent = nav })
	UI.new("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		HorizontalAlignment = Enum.HorizontalAlignment.Center,
		VerticalAlignment = Enum.VerticalAlignment.Center,
		Padding = UDim.new(0.006, 0),
		SortOrder = Enum.SortOrder.LayoutOrder,
		Parent = nav,
	})
	for i, tab in TABS do
		if i > 1 then
			-- a thin divider between tabs
			UI.new("Frame", {
				Name = "Divider",
				Size = UDim2.new(0, 2, 0.56, 0),
				BackgroundColor3 = C.line,
				BackgroundTransparency = 0.35,
				BorderSizePixel = 0,
				LayoutOrder = 2 * i - 1,
				Parent = nav,
			})
		end
		local scale = UI.new("UIScale") :: UIScale
		local button = UI.new("TextButton", {
			Name = tab.id,
			Size = UDim2.fromScale(0.188, 0.86),
			AutoButtonColor = false,
			BackgroundColor3 = Color3.new(1, 1, 1),
			BackgroundTransparency = 1,
			Text = "",
			LayoutOrder = 2 * i,
			Parent = nav,
		}, {
			UI.cornerPx(12),
			UI.new(
				"UIGradient",
				{ Color = ColorSequence.new(C.goldLight, C.goldDark), Rotation = 90 }
			),
			UI.new("UIStroke", {
				Name = "Edge",
				Color = C.select,
				Thickness = 2,
				Transparency = 1,
				ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
			}),
			scale,
		}) :: TextButton
		-- the icon beside the label, the pair roughly centred
		local icon = Forge.icon(tab.icon, {
			AnchorPoint = Vector2.new(1, 0.5),
			Position = UDim2.fromScale(0.4, 0.5),
			Size = UDim2.fromScale(0.6, 0.6),
			SizeConstraint = Enum.SizeConstraint.RelativeYY,
			Color = IDLE_ICON,
			Accent = IDLE_TEXT,
			Parent = button,
		})
		local label = Forge.text({
			AnchorPoint = Vector2.new(0, 0.5),
			Position = UDim2.fromScale(0.45, 0.5),
			Size = UDim2.fromScale(0.53, 0.42),
			TextXAlignment = Enum.TextXAlignment.Left,
			TextColor3 = IDLE_TEXT,
			Text = tab.label,
			Parent = button,
		})
		button.MouseButton1Down:Connect(function()
			TweenService:Create(scale, UI.Tweens.fast, { Scale = 0.92 }):Play()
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
		tabButtons[tab.id] = { button = button, label = label, icon = icon }
	end

	-- unopened chests, on the Hammers tab
	chestBadge = UI.new("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.84, 0.12),
		Size = UDim2.fromScale(0.3, 0.3),
		SizeConstraint = Enum.SizeConstraint.RelativeYY,
		BackgroundColor3 = C.red,
		Visible = false,
		ZIndex = 3,
		Parent = tabButtons.hammers.button,
	}, { UI.corner(1), UI.stroke(C.ink, 1.5, 0.2) })
	chestBadgeText = Forge.text({
		Size = UDim2.fromScale(1, 1),
		TextXAlignment = Enum.TextXAlignment.Center,
		FontFace = Forge.Fonts.body,
		Text = "",
		ZIndex = 4,
		Parent = chestBadge,
	})
end

local function buildCoins()
	coinPill = Forge.panel({
		Name = "Coins",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, 0.012),
		Size = UDim2.fromScale(0.13, 0.055),
		Parent = gui,
	})
	UI.new("UISizeConstraint", { MaxSize = Vector2.new(210, 46), Parent = coinPill })
	UI.new("UIScale", { Parent = coinPill })
	Forge.icon(Forge.COIN, {
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.fromScale(0.05, 0.5),
		Size = UDim2.fromScale(0.72, 0.72),
		SizeConstraint = Enum.SizeConstraint.RelativeYY,
		Parent = coinPill,
	})
	coinLabel = Forge.text({
		Position = UDim2.fromScale(0.3, 0.14),
		Size = UDim2.fromScale(0.64, 0.72),
		TextXAlignment = Enum.TextXAlignment.Right,
		TextColor3 = C.goldText,
		Text = "0",
		Parent = coinPill,
	})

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

-- The space above the tab bar where each tab's panels sit.
local function buildPages()
	local area = UI.new("Frame", {
		Name = "Pages",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, 0.08),
		Size = UDim2.fromScale(0.94, 0.79),
		BackgroundTransparency = 1,
		Parent = gui,
	}, {
		UI.new("UISizeConstraint", { MaxSize = Vector2.new(1180, 700) }),
	})
	for _, tab in TABS do
		if tab.id ~= "work" then
			pages[tab.id] = UI.new("Frame", {
				Name = tab.id,
				Size = UDim2.fromScale(1, 1),
				BackgroundTransparency = 1,
				Visible = false,
				Parent = area,
			})
		end
	end
	Collection.build(pages.hammers)
	MaterialPicker.build(pages.materials)
	TrainingCard.build(pages.train)
	ProfileCard.build(pages.profile)
end

---------------------------------------------------------------------------
-- State
---------------------------------------------------------------------------
local function opened(tab: string)
	if tab == "hammers" then
		Collection.opened()
	elseif tab == "materials" then
		MaterialPicker.opened()
	elseif tab == "train" then
		TrainingCard.opened()
	elseif tab == "profile" then
		ProfileCard.opened()
	end
end

local function styleTabs()
	for id, tab in tabButtons do
		local active = id == State.tab
		tab.button.BackgroundTransparency = if active then 0 else 1
		Forge.select(tab.button, active)
		local edge = tab.button:FindFirstChild("Edge")
		if edge and edge:IsA("UIStroke") then
			edge.Transparency = if active then 0 else 1
		end
		tab.label.TextColor3 = if active then ACTIVE_TEXT else IDLE_TEXT
		tab.label.TextStrokeColor3 = if active then Color3.fromHex("#6A3A0E") else C.ink
		tab.label.TextStrokeTransparency = if active then 0.5 else 0.75
		if active then
			Forge.recolorIcon(tab.icon, ACTIVE_TEXT, C.goldText)
		else
			Forge.recolorIcon(tab.icon, IDLE_ICON, IDLE_TEXT)
		end
	end
end

local function updateBlur()
	local want = not State.atBench()
		and (State.tab ~= "work" or State.overlay or State.mode == "summary")
	TweenService:Create(blur, UI.Tweens.smooth, { Size = if want then BLUR_SIZE else 0 }):Play()
end

local function layout()
	local mode = State.mode
	local inRun = mode == "run" or mode == "starting"
	local menu = mode == "menu"
	nav.Visible = menu
	coinPill.Visible = not inRun
	for id, page in pages do
		local show = menu and State.tab == id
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
	Collection.refreshCoins()
	ProfileCard.refresh()
end

local function onProfileChanged()
	local unopened = State.unopenedChests()
	chestBadge.Visible = unopened > 0
	chestBadgeText.Text = if unopened > 99 then "99+" else tostring(unopened)
	Collection.refresh()
	MaterialPicker.refresh()
	TrainingCard.refresh()
	ProfileCard.refresh()
end

local function onModeChanged(mode: State.Mode)
	if mode == "run" or mode == "starting" then
		-- runs happen on the bench; come back to it afterwards
		State.setTab("work")
	end
	if mode == "summary" and State.lastSummary then
		Summary.show(State.lastSummary)
	else
		Summary.hide()
	end
	layout()
end

local function onNotice(message: string)
	if State.mode == "run" then
		return -- the HUD shows notices during a run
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
	local existing = Lighting:FindFirstChild("MenuBlur")
	blur = if existing and existing:IsA("BlurEffect")
		then existing
		else UI.new("BlurEffect", { Name = "MenuBlur", Size = 0, Parent = Lighting })
	buildPages()
	buildNav()
	buildCoins()
	Summary.build(gui)
	Reveal.build(gui)

	State.ModeChanged:Connect(onModeChanged)
	State.TabChanged:Connect(layout)
	State.OverlayChanged:Connect(updateBlur)
	State.ProfileChanged:Connect(onProfileChanged)
	State.CoinsChanged:Connect(refreshCoins)
	State.ChestRevealed:Connect(Reveal.push)
	State.Notice:Connect(onNotice)
	State.PowerChanged:Connect(function()
		TrainingCard.refresh()
		ProfileCard.refresh()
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
				Collection.refresh()
			end
		end)
	end)
end

function Menu.start()
	onModeChanged(State.mode)
	refreshCoins()
	if State.profile then
		onProfileChanged()
	end
	RunService.Heartbeat:Connect(function()
		local t = os.clock()
		Collection.frame(t)
		Reveal.frame(t)
		TrainingCard.frame(t)
	end)
end

return Menu
