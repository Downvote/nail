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
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage.Shared
local Types = require(Shared.Types)
local TextureIds = require(Shared.TextureIds)
local MenuBox = require(Shared.Logic.MenuBox)
local Flourish = require(Shared.Logic.Flourish)

local Client = script.Parent.Parent
local State = require(Client.State)
local UI = require(Client.UI)
local Forge = require(Client.Forge)
local Sounds = require(Client.Sounds)
local Motion = require(Client.Motion)
local Skin = require(Client.Skin)
local HammerModel = require(Client.HammerModel)
local Screens = Client.Screens
local Inventory = require(Screens.Inventory)
local MarketPage = require(Screens.MarketPage)
local PotionsPage = require(Screens.PotionsPage)
local WheelPage = require(Screens.WheelPage)

type Tab = State.Tab
type TabParts = {
	back: Frame, -- its fill, running on past the left edge
	face: Frame, -- holds what shows: from the edge to its end, eased
	-- what takes the mouse: an empty button exactly as big as the tab is
	-- (or is growing to), with nothing in it, so the tab's hidden word
	-- (out to the open width) can't catch the mouse (request: "hovering
	-- over or pressing area where the tab will be after extended is
	-- counted as being over the button")
	hit: TextButton,
	content: Frame, -- its icon and word, clipped to the tab
	icon: Frame,
	label: TextLabel,
	labelRim: UIStroke?,
	ink: Color3Value, -- the icon's colour, eased
	top: number, -- reference px from the sidebar's top
}

-- each tab a pill: its icon, then its word
local TABS: { { id: Tab, label: string, icon: string } } = {
	{ id = "work", label = "Work", icon = "nail" },
	{ id = "hammer", label = "Hammer", icon = "hammer" },
	{ id = "materials", label = "Materials", icon = "cubes" },
	{ id = "potions", label = "Potions", icon = "potion" },
	{ id = "market", label = "Market", icon = "stall" },
	{ id = "wheel", label = "Wheel", icon = "wheel" },
}
local BLUR_SIZE = 24
-- How dark the yard goes behind a page: see-through this much at the left
-- edge (behind the sidebar), at a quarter across, and at the right.
local DIM_COLOR = Color3.fromHex("#140A07")
local DIM = { left = 0.25, quarter = 0.45, right = 0.48 }
-- One big soft dark box behind the whole menu, sidebar and page together,
-- on top of that wash: it runs the screen's whole width (its fade pushed
-- past both edges), and top to bottom covers everything the menu draws and
-- `pad` reference px more, fading out over `feather` from its rim.
-- `strength` is how dark its middle is (0..1); `native` is the fade's
-- corner in UiShade's own pixels.
local BACKDROP =
	{ color = Color3.fromHex("#0B0503"), strength = 0.65, pad = 48, feather = 96, native = 128 }
-- A living backdrop (the mockups' M5; request: "Polish everything even
-- further, with more flavour to it"): over the dark box and under the
-- page, a warm glow breathes at the left, bottom and right edges, as if a
-- forge burned just off screen, and embers drift up from the bottom
-- (Logic.Flourish). Each edge reaches `reach` of the way across (or up)
-- and shows at most `strength` at the edge itself.
local WARM_EDGES = {
	{
		name = "Left",
		rotation = 0,
		reach = 0.26,
		strength = 0.3,
		color = Color3.fromHex("#FF7828"),
	},
	{
		name = "Bottom",
		rotation = -90,
		reach = 0.32,
		strength = 0.28,
		color = Color3.fromHex("#FF8C32"),
	},
	{
		name = "Right",
		rotation = 180,
		reach = 0.18,
		strength = 0.17,
		color = Color3.fromHex("#FF7828"),
	},
}
-- The sidebar: the tabs stacked down the middle of the left edge, each
-- joined to the screen's edge (its back runs on past it, so only its
-- rounded right end shows). A tab shows just its icon; the open tab, and
-- a tab the mouse is over, grow to the right and show their word too.
-- The open tab is yellow with a dark icon and word (the yellow slides
-- from tab to tab, easing in and out); the rest dark and a little
-- see-through with cream icons. No tab has a rim. A tab under the
-- mouse turns white, grows and slides out a little, all eased. In
-- reference pixels on a screen 941 high.
local REF = Forge.SCREEN
local TAB_HEIGHT = 80
local TAB_GAP = 9
local TAB_TEXT = 29 -- the lettering's height
local TAB_ICON = 40 -- the icon's size
local TAB_CLOSED = 84 -- an icon-only tab, from the screen's edge
local TAB_OPEN = Forge.SIDEBAR_WIDTH -- a tab showing its word
local TAB_PUSH = 6 -- how far a tab under the mouse slides out
local TAB_TUCK = 160 -- how far each tab's back runs on past the left edge
local ICON_LEFT = 20
local LABEL_LEFT = 76
local OPEN_INK = Color3.fromHex("#3A2208")
local NAV_HEIGHT = #TABS * TAB_HEIGHT + (#TABS - 1) * TAB_GAP
type Look = { fill: Color3, see: number, ink: Color3, outline: Color3 }
local LOOKS: { [string]: Look } = {
	rest = {
		fill = Color3.fromHex("#3A2119"),
		see = 0.26,
		ink = Forge.REF_C.cream,
		outline = Forge.REF_C.outline,
	},
	open = {
		fill = Color3.fromHex("#FFD447"),
		see = 0,
		ink = OPEN_INK,
		outline = Color3.fromHex("#FFD24A"),
	},
	hover = {
		fill = Color3.fromHex("#FFFFFF"),
		see = 0,
		ink = OPEN_INK,
		outline = Color3.fromHex("#FFFFFF"),
	},
}
-- every tab's fill a touch darker at its foot than at its top
local TAB_SHADE = ColorSequence.new(Color3.new(1, 1, 1), Color3.fromRGB(237, 237, 237))
local HOVER_TWEEN = TweenInfo.new(0.18, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
-- a tab's icon rocks this far (degrees) under the mouse, and springs from
-- this much bigger as its page opens
local ICON_WIGGLE = 12
local ICON_BOUNCE = 1.22
-- a "!" breathes: this much bigger at its fullest, this many times a second
local BADGE_BREATH = 0.09
local BADGE_RATE = 0.8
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
local warm: Frame -- the warm edges and the embers
local warmEdges: { Frame } = {}
local embers: { ImageLabel } = {}
local warmth: NumberValue -- how much of the warm layer shows (0..1), eased with the menu
-- where the pages draw: the union of every page's sheet, as fractions of
-- the stage (x0, y0, x1, y1)
local pagesSpan = { 0, 0, 1, 1 }
local pages: { [string]: Frame } = {}
local tabs: { [string]: TabParts } = {}
local hovered: { [string]: boolean } = {}
local highlight: Frame -- the open tab's yellow, sliding from tab to tab
local navK = 1 -- screen px per reference px
local noticeToken = 0
local libraryPending = false
local shownTab = "work" -- the tab layout() last showed

---------------------------------------------------------------------------
-- Building
---------------------------------------------------------------------------
-- Sets `object`'s props to `goal`, eased by `info`, or at once without it.
local function set(object: Instance, info: TweenInfo?, goal: { [string]: any })
	if info then
		TweenService:Create(object, info, goal):Play()
	else
		for key, value in goal do
			(object :: any)[key] = value
		end
	end
end

-- A tab's look: white under the mouse, yellow open, dark otherwise.
local function lookOf(id: string): Look
	if hovered[id] then
		return LOOKS.hover
	elseif State.tab == id then
		return LOOKS.open
	end
	return LOOKS.rest
end

-- Lays out and colours one tab for what it is now (open, under the
-- mouse), eased by `info` or at once: how far out it stands, how wide it
-- is, its fill, word and icon; and the yellow, if it is the open tab.
local function applyTab(id: string, info: TweenInfo?)
	local tab = tabs[id]
	local k = navK
	local open = State.tab == id
	local over = hovered[id] == true
	local x = if over then TAB_PUSH else 0
	local wide = State.tab ~= "work" and menuGui.AbsoluteSize.X > menuGui.AbsoluteSize.Y * 1.42
	local width = if over or wide then TAB_OPEN else TAB_CLOSED
	local look = lookOf(id)
	local backPosition = UDim2.fromOffset((x - TAB_TUCK) * k, tab.top * k)
	local backSize = UDim2.fromOffset((width + TAB_TUCK) * k, TAB_HEIGHT * k)
	-- the open tab's own back gives way to the yellow over it
	set(tab.back, info, {
		Position = backPosition,
		Size = backSize,
		BackgroundColor3 = if open then LOOKS.rest.fill else look.fill,
		BackgroundTransparency = if open then 1 else look.see,
	})
	-- its wood shows at rest; under the mouse it turns white (its own
	-- fill), and the open tab's gives way to the brass over it
	Skin.show(tab.back, not open and not over, info)
	tab.face.Position = UDim2.fromOffset(0, tab.top * k)
	set(tab.face, info, { Size = UDim2.fromOffset((x + width) * k, TAB_HEIGHT * k) })
	-- the mouse's area at once: a closed tab takes it only over its icon,
	-- a tab under the mouse (or open) over all it grows to
	tab.hit.Position = UDim2.fromOffset(0, tab.top * k)
	tab.hit.Size = UDim2.fromOffset((x + width) * k, TAB_HEIGHT * k)
	set(tab.content, info, {
		Position = UDim2.fromOffset(x * k, 0),
		Size = UDim2.new(0, width * k, 1, 0),
	})
	local worded = width == TAB_OPEN
	set(tab.label, info, {
		TextColor3 = look.ink,
		TextTransparency = if worded then 0 else 1,
	})
	if tab.labelRim then
		set(tab.labelRim, info, { Color = look.outline, Transparency = if worded then 0 else 1 })
	end
	set(tab.ink, info, { Value = look.ink })
	if open then
		local first = not highlight.Visible
		highlight.Visible = true
		set(highlight, if first then nil else info, {
			Position = backPosition,
			Size = backSize,
			BackgroundColor3 = look.fill,
		})
	end
end

local function navScale(): number
	return navK
end

local function buildNav()
	nav = UI.new("Frame", {
		Name = "Sidebar",
		AnchorPoint = Vector2.new(0, 0.5),
		BackgroundTransparency = 1,
		Parent = menuGui,
	}) :: Frame
	-- a tab's back, and the yellow: rounded at the right (the left end is
	-- past the screen's edge), a touch darker at the foot, no rim
	local function backing(name: string, z: number): Frame
		return UI.new("Frame", {
			Name = name,
			BackgroundColor3 = LOOKS.rest.fill,
			BackgroundTransparency = LOOKS.rest.see,
			BorderSizePixel = 0,
			ZIndex = z,
			Parent = nav,
		}, {
			UI.corner(0.28),
			UI.new("UIGradient", { Name = "Fill", Color = TAB_SHADE, Rotation = 90 }),
		}) :: Frame
	end
	local touchOnly = UserInputService.TouchEnabled and not UserInputService.MouseEnabled
	for i, tab in TABS do
		local top = (i - 1) * (TAB_HEIGHT + TAB_GAP)
		local back = backing(`{tab.id}Back`, 1)
		-- wood boards (the mockups' M1), no nails
		Skin.apply(back, "wood", navScale, { seed = tab.id, see = 0.05 })
		local face = UI.new("Frame", {
			Name = tab.id,
			BackgroundTransparency = 1,
			ZIndex = 3,
			Parent = nav,
		}) :: Frame
		local hit = UI.new("TextButton", {
			Name = `{tab.id}Hit`,
			AutoButtonColor = false,
			BackgroundTransparency = 1,
			Text = "",
			ZIndex = 6,
			Parent = nav,
		}) :: TextButton
		local content = UI.new("Frame", {
			Name = "Content",
			BackgroundTransparency = 1,
			ClipsDescendants = true,
			ZIndex = 3,
			Parent = face,
		}) :: Frame
		local glyph = Forge.icon(tab.icon, {
			Name = "Icon",
			AnchorPoint = Vector2.new(0, 0.5),
			Size = UDim2.fromScale(TAB_ICON / TAB_HEIGHT, TAB_ICON / TAB_HEIGHT),
			SizeConstraint = Enum.SizeConstraint.RelativeYY,
			Color = LOOKS.rest.ink,
			ZIndex = 3,
			Parent = content,
		})
		local label = Forge.label({
			Name = "Label",
			AnchorPoint = Vector2.new(0, 0.5),
			TextXAlignment = Enum.TextXAlignment.Left,
			TextColor3 = LOOKS.rest.ink,
			TextTransparency = 1,
			Text = tab.label,
			ZIndex = 3,
			Parent = content,
		}, 2)
		local ink =
			UI.new("Color3Value", { Name = "Ink", Value = LOOKS.rest.ink, Parent = face }) :: Color3Value
		ink:GetPropertyChangedSignal("Value"):Connect(function()
			Forge.recolorIcon(glyph, ink.Value)
		end)
		hit.MouseEnter:Connect(function()
			if not touchOnly and not hovered[tab.id] then
				hovered[tab.id] = true
				applyTab(tab.id, HOVER_TWEEN)
				-- the icon rocks as the tab slides out
				Motion.wiggle(glyph, ICON_WIGGLE)
			end
		end)
		hit.MouseLeave:Connect(function()
			if hovered[tab.id] then
				hovered[tab.id] = nil
				applyTab(tab.id, HOVER_TWEEN)
			end
		end)
		hit.Activated:Connect(function()
			-- a wooden knock, then the page's own note (Client.Sounds.tab)
			if State.tab ~= tab.id then
				Sounds.tab(tab.id)
				State.setTab(tab.id)
			elseif tab.id ~= "work" then
				Sounds.tab("work")
				State.setTab("work")
			end
		end)
		tabs[tab.id] = {
			back = back,
			face = face,
			hit = hit,
			content = content,
			icon = glyph,
			label = label,
			labelRim = label:FindFirstChildOfClass("UIStroke"),
			ink = ink,
			top = top,
		}
	end
	highlight = backing("Highlight", 2)
	highlight.Visible = false
	-- the open tab's brass
	Skin.apply(highlight, "brass", navScale, { seed = "SidebarHighlight" })

	-- parts found since the Materials tab last opened; a spin of the Daily
	-- Wheel to use: a red "!" on the icon's top right corner
	local function badge(icon: Frame): Frame
		local frame = UI.new("Frame", {
			Name = "Badge",
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.92, 0.14),
			Size = UDim2.fromScale(0.5, 0.5),
			SizeConstraint = Enum.SizeConstraint.RelativeYY,
			BackgroundColor3 = Color3.fromHex("#E23B3B"),
			Visible = false,
			ZIndex = 4,
			Parent = icon,
		}, { UI.corner(1), UI.stroke(Color3.new(1, 1, 1), 2, 0), UI.new("UIScale") }) :: Frame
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
	newBadge = badge(tabs.materials.icon)
	wheelBadge = badge(tabs.wheel.icon)
end

-- Sizes the sidebar and its tabs to the screen, and the pages' area
-- beside it.
local function placeNav()
	local height = menuGui.AbsoluteSize.Y
	local k = math.min(
		math.max(height / REF.y1, math.min(0.54, height * 0.72 / NAV_HEIGHT)),
		menuGui.AbsoluteSize.X / 980
	)
	navK = k
	nav.Position = UDim2.new(0, 0, 0.5, 0)
	nav.Size = UDim2.fromOffset((TAB_OPEN + TAB_PUSH) * k, NAV_HEIGHT * k)
	for _, tab in tabs do
		tab.icon.Position = UDim2.new(0, ICON_LEFT * k, 0.5, 0)
		tab.label.Position = UDim2.new(0, LABEL_LEFT * k, 0.5, 0)
		tab.label.Size = UDim2.new(0, (TAB_OPEN - LABEL_LEFT - 12) * k, TAB_TEXT / TAB_HEIGHT, 0)
	end
	for id in tabs do
		applyTab(id)
	end
	local right = (if menuGui.AbsoluteSize.X > height * 1.42 then TAB_OPEN else TAB_CLOSED) * k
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
	-- the warm edges and the embers, over the dark box
	warm = UI.new("Frame", {
		Name = "Warm",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Visible = false,
		ZIndex = 3,
		Parent = dimGui,
	}) :: Frame
	for _, spec in WARM_EDGES do
		table.insert(
			warmEdges,
			UI.new("Frame", {
				Name = spec.name,
				Size = UDim2.fromScale(1, 1),
				BackgroundColor3 = spec.color,
				BackgroundTransparency = 1,
				BorderSizePixel = 0,
				ZIndex = 3,
				Parent = warm,
			}, {
				UI.new("UIGradient", {
					Rotation = spec.rotation,
					Transparency = NumberSequence.new({
						NumberSequenceKeypoint.new(0, 0),
						NumberSequenceKeypoint.new(spec.reach * 0.42, 0.6),
						NumberSequenceKeypoint.new(spec.reach, 1),
						NumberSequenceKeypoint.new(1, 1),
					}),
				}),
			}) :: Frame
		)
	end
	for i = 1, Flourish.EMBERS.count do
		embers[i] = UI.new("ImageLabel", {
			Name = `Ember{i}`,
			AnchorPoint = Vector2.new(0.5, 0.5),
			BackgroundTransparency = 1,
			Image = TextureIds.FxEmber or "",
			ImageTransparency = 1,
			ZIndex = 4,
			Parent = warm,
		}) :: ImageLabel
	end
	warmth = UI.new("NumberValue", { Name = "Warmth", Value = 0, Parent = warm }) :: NumberValue
end

-- The warm edges breathe and the embers rise, while a menu shows.
local function drawWarm(t: number)
	local k = warmth.Value
	local shows = k > 0.005
	if warm.Visible ~= shows then
		warm.Visible = shows
	end
	if not shows then
		return
	end
	local left, bottom, right = Flourish.edges(t)
	for i, level in { left, bottom, right } do
		warmEdges[i].BackgroundTransparency = 1 - k * WARM_EDGES[i].strength * level
	end
	local h = dimGui.AbsoluteSize.Y
	for i, label in embers do
		local e = Flourish.ember(i, t)
		label.Position = UDim2.fromScale(e.x, e.y)
		local px = e.size * h
		label.Size = UDim2.fromOffset(px, px)
		label.ImageTransparency = 1 - k * e.alpha
	end
end

---------------------------------------------------------------------------
-- State
---------------------------------------------------------------------------
-- What the "!" compares: every part (stash key) ever found.
local function marks(profile: Types.Profile): { [string]: boolean }
	return table.clone(profile.found)
end

local function opened(tab: string)
	-- parts found since the Materials page last opened (their cards turn
	-- over and wear NEW)
	local found: { [string]: boolean } = {}
	if tab == "materials" then
		local profile = State.profile
		if profile then
			local now = marks(profile)
			local seen = seenKinds
			if seen then
				for id in now do
					if not seen[id] then
						found[id] = true
					end
				end
			end
			seenKinds = now
		end
		newBadge.Visible = false
	end
	if tab == "hammer" or tab == "materials" then
		Inventory.opened(tab :: Inventory.Page, found)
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

-- The open tab grows and the yellow slides to it, easing in and out; the
-- tab it left shrinks back to its icon.
local function styleTabs()
	for id in tabs do
		applyTab(id, UI.Tweens.slide)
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
	TweenService:Create(warmth, UI.Tweens.smooth, { Value = if want then 1 else 0 }):Play()
end

-- The open tab's page deals its blocks in (a row at a time, each fading
-- in as it rises into place) while the page it left fades out; opening
-- the menu from the bench gives a soft whoosh, and the tab's icon springs.
local function layout()
	for id, page in pages do
		local show = State.tab == id
		if show then
			if not page.Visible or Motion.hiding(page) then
				-- a fade out still under way ends at once, all put back
				Motion.settle(page)
				opened(id)
				page.Visible = true
				Motion.cascade(page)
			end
		elseif page.Visible and not Motion.hiding(page) then
			-- nothing under the mouse stays lit for the next time
			Motion.unhover(page)
			Motion.fadeOut(page)
		end
	end
	if State.tab ~= shownTab then
		if shownTab == "work" and State.tab ~= "work" then
			Sounds.play("whoosh", 1.3, 0.35)
		end
		local tab = tabs[State.tab]
		if tab and State.tab ~= "work" then
			Motion.bounce(tab.icon, ICON_BOUNCE)
		end
		shownTab = State.tab
	end
	styleTabs()
	updateBlur()
	markWheel()
end

-- A "!" breathes, so it catches the eye without flashing.
local function breathe(badge: Frame, t: number)
	if badge.Visible then
		local scale = badge:FindFirstChildOfClass("UIScale")
		if scale then
			scale.Scale = 1 + BADGE_BREATH * (0.5 + 0.5 * math.sin(t * BADGE_RATE * 2 * math.pi))
		end
	end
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
	-- the tabs' backs run on to the screen's very edge, past a notch
	menuGui.ClipToDeviceSafeArea = false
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

	UserInputService.InputBegan:Connect(function(input, processed)
		if processed or State.tab == "work" or UserInputService:GetFocusedTextBox() then
			return
		end
		if input.KeyCode == Enum.KeyCode.ButtonB or input.KeyCode == Enum.KeyCode.Backspace then
			local picker = require(Screens.Picker)
			if State.tab == "hammer" and picker.isOpen() then
				picker.close()
			else
				State.setTab("work")
			end
		end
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
		breathe(newBadge, t)
		breathe(wheelBadge, t)
		drawWarm(t)
		-- a new wheel day brings the "!" back
		local second = math.floor(t)
		if second ~= badgeSecond then
			badgeSecond = second
			markWheel()
		end
	end)
end

return Menu
