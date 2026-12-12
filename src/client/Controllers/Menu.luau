--!strict
-- Everything outside the strike itself: the bottom tab bar (Work, Hammers,
-- Training, Profile), the coin pill, the screens behind each tab, the Run
-- Complete screen, and notices. The Hammers and Profile tabs (and the run
-- summary) blur the yard behind their panels; Training leaves the bench
-- sharp, as in its mockup. A red "!" on the Hammers tab marks kinds found
-- since you last looked.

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
local Inventory = require(Screens.Inventory)
local TrainingCard = require(Screens.TrainingCard)
local ProfileCard = require(Screens.ProfileCard)
local Summary = require(Screens.Summary)

local C = Forge.C

type Tab = State.Tab
type TabButton = { button: TextButton, label: TextLabel, icon: Frame }

local TABS: { { id: Tab, label: string, icon: string } } = {
	{ id = "work", label = "Work", icon = "home" },
	{ id = "hammers", label = "Hammers", icon = "hammer" },
	{ id = "train", label = "Training", icon = "train" },
	{ id = "profile", label = "Profile", icon = "profile" },
}
local BLUR_SIZE = 18
-- The Training mockup's tab bar: a full-width charcoal bar, white lettering,
-- and the active tab in yellow with a dark outline.
local ACTIVE_TEXT = Color3.fromHex("#FFFDF4")
local IDLE_TEXT = Color3.fromHex("#F4EEE8")
local IDLE_ICON = Color3.fromHex("#EFE6E0")
local YELLOW_TOP = Color3.fromHex("#FFE35A")
local YELLOW_BOTTOM = Color3.fromHex("#F7B51E")
local OUTLINE = Color3.fromHex("#2A1E14")

local Menu = {}

local gui: ScreenGui
local nav: Frame
local coinPill: Frame
local coinLabel: TextLabel
local notice: TextLabel
local newBadge: Frame
local seenKinds: { [string]: boolean }? = nil -- kinds found when the Hammers tab last opened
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
		Position = UDim2.fromScale(0.5, 0.99),
		Size = UDim2.fromScale(0.98, 0.085),
		Parent = gui,
	})
	UI.new("UISizeConstraint", { MaxSize = Vector2.new(math.huge, 84), Parent = nav })
	-- the tabs sit in a row of their own: a list layout would also line up
	-- the panel's rim frame
	local row = UI.new("Frame", {
		Name = "Row",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Parent = nav,
	})
	UI.new("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		HorizontalAlignment = Enum.HorizontalAlignment.Center,
		VerticalAlignment = Enum.VerticalAlignment.Center,
		Padding = UDim.new(0.008, 0),
		SortOrder = Enum.SortOrder.LayoutOrder,
		Parent = row,
	})
	for i, tab in TABS do
		if i == #TABS then
			-- a short divider between tabs
			UI.new("Frame", {
				Name = "Divider",
				Size = UDim2.new(0, 3, 0.36, 0),
				BackgroundColor3 = Color3.fromHex("#8A8285"),
				BorderSizePixel = 0,
				LayoutOrder = 2 * i - 1,
				Parent = row,
			}, { UI.corner(1) })
		end
		local scale = UI.new("UIScale") :: UIScale
		local button = UI.new("TextButton", {
			Name = tab.id,
			Size = UDim2.fromScale(0.94 / #TABS, 0.78),
			AutoButtonColor = false,
			BackgroundColor3 = Color3.new(1, 1, 1),
			BackgroundTransparency = 1,
			Text = "",
			LayoutOrder = 2 * i,
			Parent = row,
		}, {
			UI.cornerPx(12),
			UI.new("UIGradient", {
				Name = "Fill",
				Color = ColorSequence.new(YELLOW_TOP, YELLOW_BOTTOM),
				Rotation = 90,
			}),
			UI.new("UIStroke", {
				Name = "Edge",
				Color = OUTLINE,
				Thickness = 3,
				Enabled = false,
				ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
			}),
			scale,
		}) :: TextButton
		-- the icon beside the label, the pair roughly centred
		local icon = Forge.icon(tab.icon, {
			AnchorPoint = Vector2.new(1, 0.5),
			Position = UDim2.fromScale(0.36, 0.5),
			Size = UDim2.fromScale(0.62, 0.62),
			SizeConstraint = Enum.SizeConstraint.RelativeYY,
			Color = IDLE_ICON,
			Accent = IDLE_TEXT,
			Parent = button,
		})
		local label = Forge.text({
			AnchorPoint = Vector2.new(0, 0.5),
			Position = UDim2.fromScale(0.4, 0.5),
			Size = UDim2.fromScale(0.58, 0.46),
			FontFace = Forge.Fonts.display,
			TextXAlignment = Enum.TextXAlignment.Left,
			TextColor3 = IDLE_TEXT,
			Text = tab.label,
			Parent = button,
		})
		UI.textLimit(34, 8).Parent = label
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

	-- kinds found since the Hammers tab last opened
	newBadge = UI.new("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.72, 0.12),
		Size = UDim2.fromScale(0.5, 0.5),
		SizeConstraint = Enum.SizeConstraint.RelativeYY,
		BackgroundColor3 = Color3.fromHex("#E23B3B"),
		Visible = false,
		ZIndex = 3,
		Parent = tabButtons.hammers.button,
	}, { UI.corner(1), UI.stroke(Color3.new(1, 1, 1), 2, 0) })
	Forge.text({
		Size = UDim2.fromScale(1, 1),
		TextXAlignment = Enum.TextXAlignment.Center,
		FontFace = Forge.Fonts.display,
		Text = "!",
		ZIndex = 4,
		Parent = newBadge,
	})
end

local function buildCoins()
	coinPill = Forge.panel({
		Name = "Coins",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.fromScale(0.985, 0.012),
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
	-- Hammers and Training run edge to edge, as in their mockups.
	local wide = UI.new("Frame", {
		Name = "WidePages",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, 0.075),
		Size = UDim2.fromScale(0.98, 0.8),
		BackgroundTransparency = 1,
		Parent = gui,
	}, {
		UI.new("UISizeConstraint", { MaxSize = Vector2.new(1880, 900) }),
	})
	for _, tab in TABS do
		if tab.id ~= "work" then
			pages[tab.id] = UI.new("Frame", {
				Name = tab.id,
				Size = UDim2.fromScale(1, 1),
				BackgroundTransparency = 1,
				Visible = false,
				Parent = if tab.id == "hammers" or tab.id == "train" then wide else area,
			})
		end
	end
	Inventory.build(pages.hammers)
	TrainingCard.build(pages.train)
	ProfileCard.build(pages.profile)
end

---------------------------------------------------------------------------
-- State
---------------------------------------------------------------------------
local function opened(tab: string)
	if tab == "hammers" then
		local profile = State.profile
		if profile then
			seenKinds = table.clone(profile.found)
		end
		newBadge.Visible = false
		Inventory.opened()
	elseif tab == "train" then
		TrainingCard.opened()
	elseif tab == "profile" then
		ProfileCard.opened()
	end
end

local function styleTabs()
	for id, tab in tabButtons do
		local active = id == State.tab
		-- only the open tab is a pill; the rest are an icon and a word
		tab.button.BackgroundTransparency = if active then 0.05 else 1
		local fill = tab.button:FindFirstChild("Fill")
		if fill and fill:IsA("UIGradient") then
			fill.Color = ColorSequence.new(YELLOW_TOP, YELLOW_BOTTOM)
		end
		local edge = tab.button:FindFirstChild("Edge")
		if edge and edge:IsA("UIStroke") then
			edge.Color = OUTLINE
			edge.Thickness = 3
			edge.Enabled = active
		end
		tab.label.TextColor3 = if active then ACTIVE_TEXT else IDLE_TEXT
		tab.label.TextStrokeColor3 = if active then OUTLINE else C.ink
		tab.label.TextStrokeTransparency = if active then 0 else 0.5
		if active then
			Forge.recolorIcon(tab.icon, OUTLINE, ACTIVE_TEXT)
		else
			Forge.recolorIcon(tab.icon, IDLE_ICON, IDLE_TEXT)
		end
	end
end

local function updateBlur()
	local want = not State.atBench()
		and (
			(State.tab ~= "work" and State.tab ~= "train")
			or State.overlay
			or State.mode == "summary"
		)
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
	ProfileCard.refresh()
end

local function onProfileChanged()
	local profile = State.profile
	if profile then
		if not seenKinds then
			seenKinds = table.clone(profile.found)
		end
		local unseen = false
		for id in profile.found do
			if seenKinds and not seenKinds[id] then
				unseen = true
			end
		end
		newBadge.Visible = unseen and State.tab ~= "hammers"
	end
	Inventory.refresh()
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
	Forge.flatten(gui) -- no borders inside borders

	State.ModeChanged:Connect(onModeChanged)
	State.TabChanged:Connect(layout)
	State.OverlayChanged:Connect(updateBlur)
	State.ProfileChanged:Connect(onProfileChanged)
	State.CoinsChanged:Connect(refreshCoins)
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
				Inventory.refresh()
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
		Forge.animate(t)
		Inventory.frame(t)
		TrainingCard.frame(t)
		Summary.frame(t)
	end)
end

return Menu
