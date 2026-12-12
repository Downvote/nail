--!strict
-- Everything outside the strike itself: the bottom tab bar (Work, Hammers,
-- Training, Profile), the coin pill, the screens behind each tab, the Run
-- Complete screen, and notices. Every tab but Work (and the run summary)
-- blurs the yard behind its panels, as the references do. A red "!" on the
-- Hammers tab marks kinds found, or newly craftable, since you last looked.

local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local Shared = ReplicatedStorage.Shared
local Types = require(Shared.Types)
local Format = require(Shared.Logic.Format)
local Crafting = require(Shared.Logic.Crafting)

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

type Tab = State.Tab
type TabButton = { button: TextButton, label: TextLabel }

-- words only: the tab bar has no icons
local TABS: { { id: Tab, label: string } } = {
	{ id = "work", label = "Work" },
	{ id = "hammers", label = "Hammers" },
	{ id = "train", label = "Training" },
	{ id = "profile", label = "Profile" },
}
local BLUR_SIZE = 18
-- The references' tab bar: a full-width dark bar with a gold rim, white
-- lettering with a dark outline, and the open tab a gold pill.
local REF = Forge.SCREEN
-- the coin pill as each reference has it (x0, y0, x1, y1), and whether its
-- rim is the bright gold of Training and Profile
local COINS: { [string]: { box: { number }, hot: boolean } } = {
	train = { box = { 1433, 34, 1647, 88 }, hot = true },
	profile = { box = { 1414, 37, 1643, 92 }, hot = true },
	hammers = { box = { 1473, 39, 1647, 82 }, hot = false },
	history = { box = { 1470, 35, 1652, 83 }, hot = true },
	collection = { box = { 1470, 39, 1648, 83 }, hot = false },
	materials = { box = { 1467, 40, 1648, 84 }, hot = false },
}

local Menu = {}

local gui: ScreenGui
local menuGui: ScreenGui
local stage: Frame
local nav: Frame
local coinPill: Frame
local coinLabel: TextLabel
local coinIcon: Frame
local notice: TextLabel
local newBadge: Frame
local seenKinds: { [string]: boolean }? = nil -- marks() when the Hammers tab last opened
local blur: BlurEffect
local pages: { [string]: Frame } = {}
local tabButtons: { [string]: TabButton } = {}
local dividers: { Frame } = {}
local shownCoins = -1 -- -1 until the profile's coins arrive (no pop on join)
local noticeToken = 0
local libraryPending = false

---------------------------------------------------------------------------
-- Building
---------------------------------------------------------------------------
-- The tab bar as each reference draws it (they differ a little): the bar's
-- box, the open tab's gold pill, the lettering's height, each tab's centre
-- and the dividers, in reference pixels. Keyed by tab, and for the Hammers
-- tab by its sub-page.
type NavLook = {
	bar: { number },
	pill: { number },
	text: number,
	centers: { number },
	dividers: { number },
	cream: boolean?,
}
local NAV: { [string]: NavLook } = {
	train = {
		bar = { 13, 846, 1658, 923 },
		pill = { 829, 853, 1221, 918 },
		text = 35,
		centers = { 240, 620, 1025, 1437 },
		dividers = { 1251 },
	},
	profile = {
		bar = { 14, 834, 1657, 923 },
		pill = { 1268, 844, 1628, 915 },
		text = 41,
		centers = { 230, 638, 1038, 1447 },
		dividers = { 430, 840, 1228 },
		cream = true,
	},
	hammers = {
		bar = { 13, 855, 1657, 931 },
		pill = { 436, 861, 819, 925 },
		text = 30,
		centers = { 234, 627, 1031, 1443 },
		dividers = { 1233 },
	},
	history = {
		bar = { 17, 841, 1654, 924 },
		pill = { 443, 849, 823, 918 },
		text = 36,
		centers = { 246, 633, 1024, 1434 },
		dividers = { 1230 },
	},
	collection = {
		bar = { 13, 847, 1658, 925 },
		pill = { 444, 856, 815, 918 },
		text = 33,
		centers = { 236, 634, 1021, 1444 },
		dividers = { 1230 },
	},
	materials = {
		bar = { 13, 847, 1658, 925 },
		pill = { 441, 853, 824, 921 },
		text = 33,
		centers = { 235, 632, 1028, 1443 },
		dividers = { 1235 },
	},
}
NAV.work = NAV.train

local function buildNav()
	-- the bar spans the screen's width, whatever its shape
	nav = Forge.goldPanel(
		{
			Name = "Tabs",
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
	for _ = 1, 3 do
		table.insert(
			dividers,
			UI.new("Frame", {
				Name = "Divider",
				AnchorPoint = Vector2.new(0.5, 0.5),
				BackgroundColor3 = Color3.fromHex("#8E7C78"),
				BorderSizePixel = 0,
				Parent = nav,
			}, { UI.corner(1) }) :: Frame
		)
	end
	for _, tab in TABS do
		local scale = UI.new("UIScale") :: UIScale
		local button = UI.new("TextButton", {
			Name = tab.id,
			AnchorPoint = Vector2.new(0.5, 0.5),
			AutoButtonColor = false,
			BackgroundColor3 = Color3.new(1, 1, 1),
			BackgroundTransparency = 1,
			Text = "",
			ZIndex = 2,
			Parent = nav,
		}, { scale }) :: TextButton
		UI.new("UIGradient", { Name = "Fill", Rotation = 90, Parent = button })
		Forge.corner(button, 14)
		Forge.goldRim(button, Forge.RIM_BRIGHT, 2.5).Enabled = false
		local label = Forge.label({
			Name = "Label",
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.fromScale(1, 0.6),
			TextXAlignment = Enum.TextXAlignment.Center,
			Text = tab.label,
			ZIndex = 3,
			Parent = button,
		}, 2.5)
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
		tabButtons[tab.id] = { button = button, label = label }
	end

	-- kinds found, or newly craftable, since the Hammers tab last opened
	newBadge = UI.new("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.72, 0.12),
		Size = UDim2.fromScale(0.5, 0.5),
		SizeConstraint = Enum.SizeConstraint.RelativeYY,
		BackgroundColor3 = Color3.fromHex("#E23B3B"),
		Visible = false,
		ZIndex = 4,
		Parent = tabButtons.hammers.button,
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

-- Lays the bar out as the open screen's reference has it.
local function placeNav()
	local key = if State.tab == "hammers" then Inventory.sub() else State.tab
	local look = NAV[key] or NAV.train
	local b = look.bar
	nav.Position, nav.Size = Forge.at(REF, b[1], b[2], b[3], b[4])
	local bar = Forge.rect(b[1], b[2], b[3], b[4])
	local p = look.pill
	local w, h = p[3] - p[1], p[4] - p[2]
	local cy = (p[2] + p[4]) / 2
	for i, tab in TABS do
		local entry = tabButtons[tab.id]
		local cx = look.centers[i]
		local position, size = Forge.at(bar, cx - w / 2, cy - h / 2, cx + w / 2, cy + h / 2)
		entry.button.Position = position + UDim2.fromScale(size.X.Scale / 2, size.Y.Scale / 2)
		entry.button.Size = size
		entry.label.Size = UDim2.fromScale(1, look.text / h)
		entry.label.TextColor3 = if look.cream then Color3.fromHex("#FFF2DE") else Forge.REF_C.cream
	end
	for i, divider in dividers do
		local x = look.dividers[i]
		divider.Visible = x ~= nil
		if x then
			local mid = (b[2] + b[4]) / 2
			local position, size = Forge.at(bar, x - 1.5, mid - 17, x + 1.5, mid + 17)
			divider.Position = position + UDim2.fromScale(size.X.Scale / 2, size.Y.Scale / 2)
			divider.Size = size
		end
	end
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
	local key = if State.mode ~= "menu"
		then "train"
		elseif State.tab == "hammers" then Inventory.sub()
		else State.tab
	local look = COINS[key] or COINS.train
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

-- The pages sit on a stage of the references' shape, as big as fits and
-- standing on the bottom of the screen.
local function buildPages()
	stage = UI.new("Frame", {
		Name = "Stage",
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.fromScale(0.5, 1),
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Parent = menuGui,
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
	Inventory.build(pages.hammers)
	TrainingCard.build(pages.train)
	ProfileCard.build(pages.profile)
end

---------------------------------------------------------------------------
-- State
---------------------------------------------------------------------------
-- What the "!" compares: every kind found, and every kind craftable now.
local function marks(profile: Types.Profile): { [string]: boolean }
	local set = table.clone(profile.found)
	for id in Crafting.craftable(profile) do
		set[`craft:{id}`] = true
	end
	return set
end

local function opened(tab: string)
	if tab == "hammers" then
		local profile = State.profile
		if profile then
			seenKinds = marks(profile)
		end
		newBadge.Visible = false
		Inventory.opened()
	elseif tab == "train" then
		TrainingCard.opened()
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
		-- only the open tab is a pill; the rest are just a word
		tab.button.BackgroundTransparency = if active then 0 else 1
		local fill = tab.button:FindFirstChild("Fill")
		if fill and fill:IsA("UIGradient") then
			fill.Color = ACTIVE_FILL
		end
		local rim = tab.button:FindFirstChild("Rim")
		if rim and rim:IsA("UIStroke") then
			rim.Enabled = active
		end
		local stroke = tab.label:FindFirstChildOfClass("UIStroke")
		if stroke then
			stroke.Color = if active then Color3.fromHex("#3A2208") else Forge.REF_C.outline
		end
	end
	placeNav()
	if coinPill then
		placeCoins()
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
	Summary.build(gui)
	Forge.flatten(gui) -- no borders inside borders

	State.ModeChanged:Connect(onModeChanged)
	State.TabChanged:Connect(layout)
	Inventory.onSubChanged(styleTabs)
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
