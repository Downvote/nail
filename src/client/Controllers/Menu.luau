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
local Motion = require(Client.Motion)
local HammerModel = require(Client.HammerModel)
local Screens = Client.Screens
local Inventory = require(Screens.Inventory)
local MarketPage = require(Screens.MarketPage)
local PotionsPage = require(Screens.PotionsPage)
local WheelPage = require(Screens.WheelPage)

type Tab = State.Tab
type TabParts = {
	-- what takes the mouse: an empty button over the row, with nothing in
	-- it (request: "hovering over or pressing area where the tab will be
	-- after extended is counted as being over the button")
	hit: TextButton,
	content: Frame, -- the row: its light under the mouse, icon and word
	icon: Frame,
	label: TextLabel,
	labelRim: UIStroke?,
	ink: Color3Value, -- the icon's colour, eased
	wash: Frame, -- the light over the row under the mouse
	divider: Frame?, -- the faint line under the row
	peek: Frame, -- the word's tag beside the narrow banner
	peekLabel: TextLabel,
	-- the word's own outline: a UIStroke still draws with its text at
	-- TextTransparency 1, so it fades with the tag (request: "remove the
	-- text while in work")
	peekLabelRim: UIStroke?,
	peekRim: UIStroke?,
	top: number, -- reference px from the first row's top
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
local BLUR_SIZE = 12
-- How dark the yard goes behind a page: see-through this much at the left
-- edge (behind the sidebar), at a quarter across, and at the right.
local DIM_COLOR = Color3.fromHex("#140A07")
local DIM = { left = 0.6, quarter = 0.72, right = 0.74 }
-- One big soft dark box behind the whole menu, sidebar and page together,
-- on top of that wash: it runs the screen's whole width (its fade pushed
-- past both edges), and top to bottom covers everything the menu draws and
-- `pad` reference px more, fading out over `feather` from its rim.
-- `strength` is how dark its middle is (0..1); `native` is the fade's
-- corner in UiShade's own pixels.
local BACKDROP =
	{ color = Color3.fromHex("#0B0503"), strength = 0.4, pad = 48, feather = 96, native = 128 }
-- Foreground props at the screen's corners, after the references (cut
-- from them: tools/ui_art): each page has its own, faded in with it.
-- Boxes are in the references' whole-screen pixels (1672 x 941), scaled
-- by the screen's height; a box with `right` keeps its distance from the
-- screen's right edge instead of its left.
type PropSpec = { image: string, x0: number, y0: number, x1: number, y1: number, right: boolean? }
local PROPS: { [string]: { PropSpec } } = {
	potions = {
		{ image = "RefPropCrate", x0 = 0, y0 = 752, x1 = 418, y1 = 941 },
		{ image = "RefPropAnvilStump", x0 = 1170, y0 = 712, x1 = 1620, y1 = 941, right = true },
	},
	materials = { { image = "RefPropHotAnvil", x0 = 0, y0 = 748, x1 = 500, y1 = 941 } },
	hammer = { { image = "RefPropHotAnvil", x0 = -20, y0 = 790, x1 = 480, y1 = 983 } },
	["market:potions"] = {
		{ image = "RefPropStumpAnvil", x0 = 1205, y0 = 745, x1 = 1672, y1 = 941, right = true },
	},
	["market:robux"] = { { image = "RefPropAnvilHammer", x0 = 0, y0 = 766, x1 = 440, y1 = 941 } },
	wheel = {
		{ image = "RefPropStumpAnvil", x0 = 1400, y0 = 780, x1 = 1867, y1 = 976, right = true },
	},
}
local SCREEN_REF = { w = 1672, h = 941 }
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
-- The sidebar, after the reference screens: a navy cloth banner hanging
-- from a rod with gold knobs (ropes run up from the knobs past the top of
-- the screen), its rows one per tab, icon then word, with faint lines
-- between them, and a swallowtail foot over a gold band. The open tab's row
-- wears a gold ribbon tag that sticks out past both sides of the banner,
-- its right end cut flat (request: "make the yellow highlight's right edge
-- a flat edge instead"); the ribbon slides from row to row,
-- easing in and out. On the menu pages the banner is wide and every row
-- shows its word; on the bench it is narrow and shows icons only, and a
-- row under the mouse shows its word on a small tag beside the banner.
-- In reference pixels on a screen 941 high.
local REF = Forge.SCREEN
local ROW_HEIGHT = 80
local TAB_TEXT = 34 -- the lettering's height
local TAB_ICON = 50 -- the icon's size
local BANNER_LEFT = 16 -- the banner's left edge, from the screen's
local BANNER_OPEN = 212 -- its width on the menu pages
local BANNER_NARROW = 104 -- and on the bench
local BANNER_HEAD = 57 -- cloth above the first row
local BANNER_FOOT = 160 -- the swallowtail's picture
local FOOT_OVER = 40 -- which starts this far above the last row's bottom
local BANNER_TOP = 93 -- the cloth's top on a reference-shaped screen
local ROD_OVER = 12 -- how far the rod runs past the banner each side
local ROD_THICK = 12
local KNOB = 25 -- the gold knobs the ropes tie to
local KNOB_IN = 26 -- a knob's centre from the banner's edge
local KNOB_DOWN = 19 -- and below the cloth's top
local ROPE = 9
local RIBBON_HEIGHT = 78
local RIBBON_OUT = 8 -- how far the ribbon starts left of the banner
local RIBBON_PAST = 12 -- how far its flat end runs past the banner's right edge
local ICON_LEFT = 25 -- from the banner's left edge
local LABEL_LEFT = 89
local PEEK_GAP = 10 -- the word tag beside the narrow banner
-- the cloth's nine-slice: 256 px wide painted for the open banner
local CLOTH_SLICE = 210 / 256
local OPEN_INK = Color3.fromHex("#451A06")
local NAV_HEIGHT = BANNER_HEAD + #TABS * ROW_HEIGHT + BANNER_FOOT - FOOT_OVER
local NAV_WIDTH = BANNER_LEFT + BANNER_OPEN + RIBBON_PAST + 8
type Look = { ink: Color3, outline: Color3, wash: number }
local LOOKS: { [string]: Look } = {
	rest = { ink = Forge.REF_C.cream, outline = Color3.fromHex("#101423"), wash = 1 },
	open = { ink = OPEN_INK, outline = Color3.fromHex("#FFD86A"), wash = 1 },
	hover = { ink = Color3.new(1, 1, 1), outline = Color3.fromHex("#101423"), wash = 0.88 },
}
local HOVER_TWEEN = TweenInfo.new(0.18, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
-- a tab's icon rocks this far (degrees) under the mouse; it keeps its size
-- as its page opens (request: "the sidebar when first opening compresses
-- the icons": it sprang from bigger and shrank back)
local ICON_WIGGLE = 12
-- a "!" breathes: this much bigger at its fullest, this many times a second
local BADGE_BREATH = 0.09
local BADGE_RATE = 0.8
-- The pages' content stops above where the references' tab bar was (this
-- far down the reference): that part of the stage is centred on screen.
local CONTENT_BOTTOM = Forge.CONTENT_BOTTOM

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
local propLayer: Frame -- the corner props, over the warm layer
local propImages: { [string]: { { label: ImageLabel, spec: PropSpec } } } = {}
local shownProps = "" -- the PROPS key showing
-- where the pages draw: the union of every page's sheet, as fractions of
-- the stage (x0, y0, x1, y1)
local pagesSpan = { 0, 0, 1, 1 }
local pages: { [string]: Frame } = {}
local tabs: { [string]: TabParts } = {}
local hovered: { [string]: boolean } = {}
local highlight: ImageLabel -- the open tab's gold ribbon, sliding from row to row
type BannerParts = {
	cloth: ImageLabel,
	foot: ImageLabel,
	rod: Frame,
	knobs: { Frame },
	ropes: { Frame },
}
local banner: BannerParts
local navK = 1 -- screen px per reference px
local noticeToken = 0
local libraryPending = false

---------------------------------------------------------------------------
-- Building
---------------------------------------------------------------------------
-- The ease each sidebar part is moving by. A newer setting stops it
-- first: a running tween keeps writing its goal every frame, so without
-- this the sidebar placed afresh for the screen's settled size (placeNav,
-- moments after join) was pulled back to the size the opening slide had
-- set out for, and the icons stood crowded in a banner and ribbon too
-- small for them until a click restyled it. Every part is always set
-- with the same properties, so the newer setting covers all of the ease
-- it stops.
local easing: { [Instance]: Tween } = {}

-- Sets `object`'s props to `goal`, eased by `info`, or at once without it.
local function set(object: Instance, info: TweenInfo?, goal: { [string]: any })
	local running = easing[object]
	if running then
		easing[object] = nil
		running:Cancel()
	end
	if info then
		local tween = TweenService:Create(object, info, goal)
		easing[object] = tween
		tween.Completed:Connect(function()
			if easing[object] == tween then
				easing[object] = nil
			end
		end)
		tween:Play()
	else
		for key, value in goal do
			(object :: any)[key] = value
		end
	end
end

-- A tab's look: dark ink on the open tab's gold, white under the mouse,
-- cream otherwise.
local function lookOf(id: string): Look
	if State.tab == id then
		return LOOKS.open
	elseif hovered[id] then
		return LOOKS.hover
	end
	return LOOKS.rest
end

-- Whether the banner is wide (the menu pages, on a screen wide enough)
-- or narrow (the bench).
local function wideBanner(): boolean
	return State.tab ~= "work" and menuGui.AbsoluteSize.X > menuGui.AbsoluteSize.Y * 1.42
end

local function bannerWidth(): number
	return if wideBanner() then BANNER_OPEN else BANNER_NARROW
end

-- Lays out and colours one tab's row for what it is now (open, under the
-- mouse), eased by `info` or at once; and the ribbon, if it is the open
-- tab's.
local function applyTab(id: string, info: TweenInfo?)
	local tab = tabs[id]
	local k = navK
	local width = bannerWidth()
	local worded = wideBanner()
	local look = lookOf(id)
	local top = (BANNER_HEAD + tab.top) * k
	tab.hit.Position = UDim2.fromOffset(BANNER_LEFT * k, top)
	tab.hit.Size = UDim2.fromOffset(width * k, ROW_HEIGHT * k)
	set(tab.content, info, {
		Position = UDim2.fromOffset(BANNER_LEFT * k, top),
		Size = UDim2.fromOffset(width * k, ROW_HEIGHT * k),
	})
	-- icon-only rows centre their icon on the narrow banner
	set(tab.icon, info, {
		Position = if worded
			then UDim2.new(0, ICON_LEFT * k, 0.5, 0)
			else UDim2.new(0.5, -TAB_ICON * k / 2, 0.5, 0),
	})
	set(tab.label, info, {
		TextColor3 = look.ink,
		TextTransparency = if worded then 0 else 1,
	})
	if tab.labelRim then
		set(tab.labelRim, info, { Color = look.outline, Transparency = if worded then 0 else 1 })
	end
	set(tab.ink, info, { Value = look.ink })
	set(tab.wash, info, { BackgroundTransparency = look.wash })
	if tab.divider then
		set(tab.divider, info, {
			Position = UDim2.fromOffset((BANNER_LEFT + 16) * k, top + ROW_HEIGHT * k),
			Size = UDim2.fromOffset((width - 32) * k, math.max(1, 2 * k)),
		})
	end
	-- the word on its tag beside the narrow banner, under the mouse
	local peek = hovered[id] == true and not worded
	tab.peek.Position =
		UDim2.fromOffset((BANNER_LEFT + width + PEEK_GAP) * k, top + ROW_HEIGHT * k / 2)
	set(tab.peek, info, { BackgroundTransparency = if peek then 0.08 else 1 })
	set(tab.peekLabel, info, { TextTransparency = if peek then 0 else 1 })
	if tab.peekLabelRim then
		set(tab.peekLabelRim, info, { Transparency = if peek then 0 else 1 })
	end
	if tab.peekRim then
		set(tab.peekRim, info, { Transparency = if peek then 0 else 1 })
	end
	if State.tab == id then
		local first = not highlight.Visible
		highlight.Visible = true
		set(highlight, if first then nil else info, {
			Position = UDim2.fromOffset(
				(BANNER_LEFT - RIBBON_OUT) * k,
				top + (ROW_HEIGHT - RIBBON_HEIGHT) * k / 2
			),
			Size = UDim2.fromOffset((width + RIBBON_OUT + RIBBON_PAST) * k, RIBBON_HEIGHT * k),
		})
		highlight.SliceScale = RIBBON_HEIGHT * k / 160
	end
end

-- The banner's cloth, rod, knobs, ropes and foot, to its width now.
local function applyBanner(info: TweenInfo?)
	local k = navK
	local width = bannerWidth()
	local clothBottom = (NAV_HEIGHT - BANNER_FOOT + 30) * k
	set(banner.cloth, info, {
		Position = UDim2.fromOffset(BANNER_LEFT * k, 0),
		Size = UDim2.fromOffset(width * k, clothBottom),
	})
	banner.cloth.SliceScale = CLOTH_SLICE * k
	set(banner.foot, info, {
		Position = UDim2.fromOffset(BANNER_LEFT * k, (NAV_HEIGHT - BANNER_FOOT) * k),
		Size = UDim2.fromOffset(width * k, BANNER_FOOT * k),
	})
	set(banner.rod, info, {
		Position = UDim2.fromOffset((BANNER_LEFT - ROD_OVER) * k, -ROD_THICK * k / 2),
		Size = UDim2.fromOffset((width + 2 * ROD_OVER) * k, ROD_THICK * k),
	})
	for i, knob in banner.knobs do
		local x = if i == 1 then BANNER_LEFT + KNOB_IN else BANNER_LEFT + width - KNOB_IN
		local y = KNOB_DOWN * k
		set(knob, info, {
			Position = UDim2.fromOffset(x * k, y),
			Size = UDim2.fromOffset(KNOB * k, KNOB * k),
		})
		set(banner.ropes[i], info, {
			Position = UDim2.fromOffset(x * k, y),
			Size = UDim2.fromOffset(math.max(1, ROPE * k), 600 * k),
		})
	end
end

local function buildNav()
	nav = UI.new("Frame", {
		Name = "Sidebar",
		BackgroundTransparency = 1,
		Parent = menuGui,
	}) :: Frame
	-- the ropes (behind everything), the cloth, its foot, the rod and knobs
	local ropes, knobs = {}, {}
	for i = 1, 2 do
		ropes[i] = UI.new("Frame", {
			Name = `Rope{i}`,
			AnchorPoint = Vector2.new(0.5, 1),
			BackgroundColor3 = Color3.fromHex("#6A3F34"),
			BorderSizePixel = 0,
			ZIndex = 0,
			Parent = nav,
		}, {
			UI.new("UIGradient", {
				Color = ColorSequence.new(Color3.fromHex("#8A5A44"), Color3.fromHex("#4A2A20")),
				Rotation = 0,
			}),
		}) :: Frame
	end
	local cloth = UI.new("ImageLabel", {
		Name = "Cloth",
		BackgroundTransparency = 1,
		Image = TextureIds.RefBanner or "",
		ScaleType = Enum.ScaleType.Slice,
		-- selene: allow(undefined_variable) -- Roblox's Rect, missing from selene's std
		SliceCenter = Rect.new(40, 120, 216, 440),
		ZIndex = 1,
		Parent = nav,
	}) :: ImageLabel
	local foot = UI.new("ImageLabel", {
		Name = "Foot",
		BackgroundTransparency = 1,
		Image = TextureIds.RefBannerFoot or "",
		ScaleType = Enum.ScaleType.Stretch,
		ZIndex = 2,
		Parent = nav,
	}) :: ImageLabel
	local rod = UI.new("Frame", {
		Name = "Rod",
		BackgroundColor3 = Color3.new(1, 1, 1),
		BorderSizePixel = 0,
		ZIndex = 3,
		-- the references' banner hangs from its knobs, its rod behind it
		Visible = false,
		Parent = nav,
	}, {
		UI.corner(1),
		UI.new("UIGradient", {
			Color = ColorSequence.new({
				ColorSequenceKeypoint.new(0, Color3.fromHex("#A8724E")),
				ColorSequenceKeypoint.new(0.45, Color3.fromHex("#7A4A30")),
				ColorSequenceKeypoint.new(1, Color3.fromHex("#40231A")),
			}),
			Rotation = 90,
		}),
		UI.stroke(Color3.fromHex("#2A140C"), 1, 0.2),
	}) :: Frame
	for i = 1, 2 do
		knobs[i] = UI.new("Frame", {
			Name = `Knob{i}`,
			AnchorPoint = Vector2.new(0.5, 0.5),
			BackgroundColor3 = Color3.new(1, 1, 1),
			BorderSizePixel = 0,
			ZIndex = 4,
			Parent = nav,
		}, {
			UI.corner(1),
			UI.new("UIGradient", {
				Color = ColorSequence.new({
					ColorSequenceKeypoint.new(0, Color3.fromHex("#FFF0A8")),
					ColorSequenceKeypoint.new(0.35, Color3.fromHex("#F6C858")),
					ColorSequenceKeypoint.new(1, Color3.fromHex("#B8761E")),
				}),
				Rotation = 60,
			}),
			UI.stroke(Color3.fromHex("#5A3208"), 1.5, 0),
		}) :: Frame
	end
	banner = { cloth = cloth, foot = foot, rod = rod, knobs = knobs, ropes = ropes }

	-- the open tab's gold ribbon, under the rows' icons and words
	highlight = UI.new("ImageLabel", {
		Name = "Ribbon",
		BackgroundTransparency = 1,
		Image = TextureIds.RefRibbon or "",
		ScaleType = Enum.ScaleType.Slice,
		-- selene: allow(undefined_variable) -- Roblox's Rect, missing from selene's std
		SliceCenter = Rect.new(48, 40, 420, 120),
		Visible = false,
		ZIndex = 5,
		Parent = nav,
	}) :: ImageLabel

	local touchOnly = UserInputService.TouchEnabled and not UserInputService.MouseEnabled
	for i, tab in TABS do
		local top = (i - 1) * ROW_HEIGHT
		local wash = UI.new("Frame", {
			Name = `{tab.id}Wash`,
			BackgroundColor3 = Color3.fromHex("#9AA8D8"),
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			Size = UDim2.fromScale(1, 1),
			ZIndex = 3,
		}) :: Frame
		local content = UI.new("Frame", {
			Name = tab.id,
			BackgroundTransparency = 1,
			ZIndex = 6,
			Parent = nav,
		}) :: Frame
		wash.Parent = content
		local glyph = Forge.icon(tab.icon, {
			Name = "Icon",
			AnchorPoint = Vector2.new(0, 0.5),
			Size = UDim2.fromScale(TAB_ICON / ROW_HEIGHT, TAB_ICON / ROW_HEIGHT),
			SizeConstraint = Enum.SizeConstraint.RelativeYY,
			Color = LOOKS.rest.ink,
			ZIndex = 7,
			Parent = content,
		})
		local label = Forge.label({
			Name = "Label",
			AnchorPoint = Vector2.new(0, 0.5),
			TextXAlignment = Enum.TextXAlignment.Left,
			TextColor3 = LOOKS.rest.ink,
			Text = tab.label,
			ZIndex = 7,
			Parent = content,
		}, 2, LOOKS.rest.outline)
		-- no rule between rows (the references have none)
		local divider: Frame? = nil
		-- the word on a small navy tag beside the narrow banner
		local peek = UI.new("Frame", {
			Name = `{tab.id}Peek`,
			AnchorPoint = Vector2.new(0, 0.5),
			AutomaticSize = Enum.AutomaticSize.X,
			BackgroundColor3 = Color3.fromHex("#1F2539"),
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			Size = UDim2.new(0, 0, 0, 0),
			ZIndex = 8,
			Parent = nav,
		}, { UI.corner(0.3) }) :: Frame
		local peekRim = UI.stroke(Color3.fromHex("#4A5274"), 2, 1)
		peekRim.Parent = peek
		local peekLabel = Forge.label({
			Name = "Word",
			AutomaticSize = Enum.AutomaticSize.X,
			TextScaled = false,
			TextTransparency = 1,
			Text = ` {tab.label} `,
			ZIndex = 9,
			Parent = peek,
		}, 2, LOOKS.rest.outline)
		local peekLabelRim = peekLabel:FindFirstChildOfClass("UIStroke")
		if peekLabelRim then
			peekLabelRim.Transparency = 1
		end
		local hit = UI.new("TextButton", {
			Name = `{tab.id}Hit`,
			AutoButtonColor = false,
			BackgroundTransparency = 1,
			Text = "",
			ZIndex = 10,
			Parent = nav,
		}) :: TextButton
		local ink = UI.new(
			"Color3Value",
			{ Name = "Ink", Value = LOOKS.rest.ink, Parent = content }
		) :: Color3Value
		ink:GetPropertyChangedSignal("Value"):Connect(function()
			Forge.recolorIcon(glyph, ink.Value)
		end)
		hit.MouseEnter:Connect(function()
			if not touchOnly and not hovered[tab.id] then
				hovered[tab.id] = true
				applyTab(tab.id, HOVER_TWEEN)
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
			if State.tab ~= tab.id then
				State.setTab(tab.id)
			elseif tab.id ~= "work" then
				State.setTab("work")
			end
		end)
		tabs[tab.id] = {
			hit = hit,
			content = content,
			icon = glyph,
			label = label,
			labelRim = label:FindFirstChildOfClass("UIStroke"),
			ink = ink,
			wash = wash,
			divider = divider,
			peek = peek,
			peekLabel = peekLabel,
			peekLabelRim = peekLabelRim,
			peekRim = peekRim,
			top = top,
		}
	end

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
			ZIndex = 8,
			Parent = icon,
		}, { UI.corner(1), UI.stroke(Color3.new(1, 1, 1), 2, 0), UI.new("UIScale") }) :: Frame
		Forge.text({
			Size = UDim2.fromScale(1, 1),
			TextXAlignment = Enum.TextXAlignment.Center,
			FontFace = Forge.Fonts.display,
			Text = "!",
			ZIndex = 9,
			Parent = frame,
		})
		return frame
	end
	newBadge = badge(tabs.materials.icon)
	wheelBadge = badge(tabs.wheel.icon)
end

-- Sizes the sidebar and its rows to the screen, and the pages' area
-- beside it.
local function placeNav()
	local height = menuGui.AbsoluteSize.Y
	local k = math.min(
		math.max(height / REF.y1, math.min(0.54, height * 0.74 / NAV_HEIGHT)),
		menuGui.AbsoluteSize.X / 980
	)
	navK = k
	-- the cloth as high as the references hang it, or the banner centred
	-- when the screen is too short for that
	local top = math.min(BANNER_TOP * k, math.max(0, (height - NAV_HEIGHT * k) / 2))
	nav.Position = UDim2.fromOffset(0, top)
	nav.Size = UDim2.fromOffset(NAV_WIDTH * k, NAV_HEIGHT * k)
	for _, tab in tabs do
		tab.label.Position = UDim2.new(0, LABEL_LEFT * k, 0.5, 0)
		tab.label.Size = UDim2.new(0, (BANNER_OPEN - LABEL_LEFT - 8) * k, TAB_TEXT / ROW_HEIGHT, 0)
		tab.peek.Size = UDim2.fromOffset(0, 48 * k)
		tab.peekLabel.Size = UDim2.new(0, 0, 1, 0)
		tab.peekLabel.TextSize = 28 * k
		tab.icon.Size = UDim2.fromOffset(TAB_ICON * k, TAB_ICON * k)
	end
	applyBanner()
	for id in tabs do
		applyTab(id)
	end
	-- the pages stand where they did beside the old sidebar (the references
	-- keep them there; the ribbon's end reaches a little past it)
	local right = (
		if menuGui.AbsoluteSize.X > height * 1.42
			then Forge.SIDEBAR_WIDTH
			else BANNER_LEFT + BANNER_NARROW + 14
	) * k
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
	propLayer = UI.new("Frame", {
		Name = "Props",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		ZIndex = 5,
		Parent = dimGui,
	}) :: Frame
	for key, specs in PROPS do
		local list = {}
		for i, spec in specs do
			local label = UI.new("ImageLabel", {
				Name = `{key}{i}`,
				BackgroundTransparency = 1,
				Image = TextureIds[spec.image] or "",
				ImageTransparency = 1,
				Visible = false,
				ZIndex = 5,
				Parent = propLayer,
			}) :: ImageLabel
			table.insert(list, { label = label, spec = spec })
		end
		propImages[key] = list
	end
end

-- Sizes the corner props to the screen.
local function placeProps()
	local size = dimGui.AbsoluteSize
	local k = size.Y / SCREEN_REF.h
	for _, list in propImages do
		for _, prop in list do
			local spec = prop.spec
			local w, h = (spec.x1 - spec.x0) * k, (spec.y1 - spec.y0) * k
			local x = if spec.right then size.X - (SCREEN_REF.w - spec.x0) * k else spec.x0 * k
			prop.label.Position = UDim2.fromOffset(x, spec.y0 * k)
			prop.label.Size = UDim2.fromOffset(w, h)
		end
	end
end

-- Which page's props show: the open tab's (the Market's by its view).
local function propsKey(): string
	local tab = State.tab
	if tab == "market" then
		return `market:{MarketPage.view()}`
	end
	return if tab == "work" then "" else tab
end

-- Fades the open page's props in and the rest out.
local function showProps()
	local key = propsKey()
	if key == shownProps then
		return
	end
	shownProps = key
	for id, list in propImages do
		local on = id == key
		for _, prop in list do
			if on then
				prop.label.Visible = true
			end
			TweenService
				:Create(prop.label, UI.Tweens.smooth, { ImageTransparency = if on then 0 else 1 })
				:Play()
		end
	end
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
	applyBanner(UI.Tweens.slide)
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
-- in as it rises into place) while the page it left fades out.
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
	dimGui:GetPropertyChangedSignal("AbsoluteSize"):Connect(placeProps)
	placeProps()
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
		showProps()
		-- a new wheel day brings the "!" back
		local second = math.floor(t)
		if second ~= badgeSecond then
			badgeSecond = second
			markWheel()
		end
	end)
end

return Menu
