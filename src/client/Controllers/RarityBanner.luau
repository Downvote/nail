--!strict
-- The material on the block, shown at the top of the bench after the
-- "Rarity Banner Designs" reference: a pill holding the slab, the
-- material's name and its odds ("✦ 1 in 2,500"), dressed by its rarity.
-- Common has a plain tan rim; the rarer ones add leaves, crystals, gems,
-- laurels, wings, stars and haloes (BannerAtlas, drawn by
-- tools/banner/banner.cjs, which also writes the pill's layout and each
-- rarity's colours).
--
-- When the next nail brings a new material, the banner drops in from above;
-- the same material again only gives a small pop. A rarer find (Epic and up)
-- lands with a soft round glow behind it, and each rarity keeps the sound
-- the old reveal had. It shows at the bench only, and not for a boss's
-- material (the boss makes its own entrance, BossHud).

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TextService = game:GetService("TextService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage.Shared
local Types = require(Shared.Types)
local Materials = require(Shared.Logic.Materials)
local Format = require(Shared.Logic.Format)
local TextureIds = require(Shared.TextureIds)

local Client = script.Parent.Parent
local State = require(Client.State)
local UI = require(Client.UI)
local Forge = require(Client.Forge)
local Sounds = require(Client.Sounds)
local BannerAtlas = require(Client.BannerAtlas)

type RunState = Types.RunState
type MaterialDef = Types.MaterialDef
type Style = BannerAtlas.Style

local L = BannerAtlas.LAYOUT
local FONT = Forge.Fonts.round
-- The banner is drawn at 1 banner pixel per screen pixel on a screen this
-- tall, and scaled with the screen's height (within limits).
local REF_HEIGHT = 880
local MIN_SCALE, MAX_SCALE = 0.55, 1.6
local TOP = 44 -- banner pixels from the top of the screen to the pill
local OFF = -(TOP + L.height + 90) -- where it waits, out of sight above
local TEXT_INK = Color3.fromHex("#1A0E10")
local TEXT_SHADE = Color3.fromHex("#12080A")
local EDGE = Color3.fromHex("#170C10")

local DROP = TweenInfo.new(0.5, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
local LIFT = TweenInfo.new(0.16, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
local GLOW_IN = TweenInfo.new(0.25, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
local GLOW_OUT = TweenInfo.new(1.1, Enum.EasingStyle.Quad, Enum.EasingDirection.In)

-- What's showing: its frame, the material, the bits that move while it
-- sits there, and the token of the latest change (a stale one gives way).
type Shown = {
	root: Frame,
	scale: UIScale,
	materialId: string,
	order: number,
	offset: NumberValue, -- banner pixels above where it rests
	pop: NumberValue, -- a size on top of the screen's, for a pop
	spark: GuiObject?,
	top: GuiObject?,
	topHome: UDim2?,
}

local RarityBanner = {}

local gui: ScreenGui
local shown: Shown? = nil
local token = 0
local shownKey = "" -- level|material last shown
local widths: { [string]: number } = {}

local function scaleNow(): number
	local camera = Workspace.CurrentCamera
	local height = if camera then camera.ViewportSize.Y else REF_HEIGHT
	return math.clamp(height / REF_HEIGHT, MIN_SCALE, MAX_SCALE)
end

-- How wide `text` is in the banner's lettering at `size` (cached; a guess
-- if TextService can't say).
local function measure(text: string, size: number): number
	local key = `{size}|{text}`
	local known = widths[key]
	if known then
		return known
	end
	local params = Instance.new("GetTextBoundsParams")
	params.Text = text
	params.Font = FONT
	params.Size = size
	params.Width = 4000
	local ok, bounds = pcall(function()
		return TextService:GetTextBoundsAsync(params)
	end)
	local width = if ok and bounds.X > 0 then bounds.X else #text * size * 0.58
	widths[key] = width
	return width
end

local function hex(color: string): Color3
	return Color3.fromHex(color)
end

local function sequence(colors: { string }): ColorSequence
	if #colors == 1 then
		return ColorSequence.new(hex(colors[1]))
	end
	local keys = {}
	for i, color in colors do
		table.insert(keys, ColorSequenceKeypoint.new((i - 1) / (#colors - 1), hex(color)))
	end
	return ColorSequence.new(keys)
end

-- A rounded frame at `x, y` (banner pixels) of size `w, h`.
local function pillFrame(
	parent: GuiObject,
	name: string,
	x: number,
	y: number,
	w: number,
	h: number,
	z: number
): Frame
	return UI.new("Frame", {
		Name = name,
		Position = UDim2.fromOffset(x, y),
		Size = UDim2.fromOffset(w, h),
		BackgroundColor3 = Color3.new(1, 1, 1),
		BorderSizePixel = 0,
		ZIndex = z,
		Parent = parent,
	}, { UI.new("UICorner", { CornerRadius = UDim.new(1, 0) }) })
end

-- Lettering with the banner's dark outline and a shadow under it.
local function letters(
	parent: GuiObject,
	text: string,
	size: number,
	color: Color3,
	x: number,
	width: number
)
	local function label(name: string, dy: number, fill: Color3, alpha: number, z: number)
		UI.new("TextLabel", {
			Name = name,
			Position = UDim2.fromOffset(x, dy),
			Size = UDim2.fromOffset(width + 6, L.height),
			BackgroundTransparency = 1,
			FontFace = FONT,
			Text = text,
			TextSize = size,
			TextColor3 = fill,
			TextTransparency = alpha,
			TextXAlignment = Enum.TextXAlignment.Left,
			TextYAlignment = Enum.TextYAlignment.Center,
			ZIndex = z,
			Parent = parent,
		}, {
			UI.new("UIStroke", {
				Color = TEXT_INK,
				Thickness = L.textStroke,
				Transparency = math.max(alpha, 0.15),
				ApplyStrokeMode = Enum.ApplyStrokeMode.Contextual,
			}),
		})
	end
	label("Shadow", L.textShadow, TEXT_SHADE, 0.45, 8)
	label("Text", 0, color, 0, 9)
end

-- An ornament from the atlas hung from its anchor.
local function ornament(
	parent: GuiObject,
	key: string,
	ax: number,
	ay: number,
	z: number
): ImageLabel?
	local image = (TextureIds :: any).BannerAtlas
	local picture = BannerAtlas.pictures[key]
	if not image or not picture then
		return nil
	end
	local box = picture.box
	return UI.new("ImageLabel", {
		Name = key,
		Position = UDim2.fromOffset(ax + box[1], ay + box[2]),
		Size = UDim2.fromOffset(box[3] - box[1], box[4] - box[2]),
		BackgroundTransparency = 1,
		Image = image,
		ImageRectOffset = Vector2.new(picture.x, picture.y),
		ImageRectSize = Vector2.new(picture.w, picture.h),
		ZIndex = z,
		Parent = parent,
	})
end

-- Builds the banner for `material` (its layout is BannerAtlas.LAYOUT, the
-- same sums the check sheet in tools/banner/banner.cjs makes).
local function build(material: MaterialDef): Shown
	local rarity = Materials.rarity(material)
	local style: Style = BannerAtlas.styles[rarity.id] or BannerAtlas.styles.Common
	local chanceText = Format.chance(material.chance)
	local nameW = measure(material.name, L.nameSize)
	local chanceW = measure(chanceText, L.chanceSize)
	local H = L.height
	local W = L.padLeft
		+ L.slabW
		+ L.slabGap
		+ nameW
		+ L.nameGap
		+ L.dividerW
		+ L.dividerGap
		+ L.chancePadLeft
		+ L.sparkSize
		+ L.sparkGap
		+ chanceW
		+ L.chancePadRight
		+ L.padRight

	local root = UI.new("Frame", {
		Name = "Banner",
		AnchorPoint = Vector2.new(0.5, 0),
		Size = UDim2.fromOffset(W, H),
		BackgroundTransparency = 1,
		Parent = gui,
	}) :: Frame
	local scale = UI.new("UIScale", { Parent = root }) :: UIScale

	-- the pill: shadow, dark edge, rim, fill and the faint inner line
	local rim, edge = style.rimWidth, L.edge
	local shadow = pillFrame(
		root,
		"Shadow",
		-rim - edge,
		-rim - edge + 3,
		W + 2 * (rim + edge),
		H + 2 * (rim + edge),
		2
	)
	shadow.BackgroundColor3 = Color3.new(0.04, 0.016, 0.024)
	shadow.BackgroundTransparency = 0.55
	pillFrame(root, "Edge", -rim - edge, -rim - edge, W + 2 * (rim + edge), H + 2 * (rim + edge), 3).BackgroundColor3 =
		EDGE
	local rimFrame = pillFrame(root, "Rim", -rim, -rim, W + 2 * rim, H + 2 * rim, 4)
	UI.new(
		"UIGradient",
		{ Color = sequence(style.rim), Rotation = style.rimAngle, Parent = rimFrame }
	)
	local fill = pillFrame(root, "Fill", 0, 0, W, H, 5)
	UI.new("UIGradient", { Color = sequence(style.fill), Rotation = 90, Parent = fill })
	if style.inner then
		local inner =
			pillFrame(root, "Inner", L.inset, L.inset, W - 2 * L.inset, H - 2 * L.inset, 6)
		inner.BackgroundTransparency = 1
		UI.new("UIStroke", {
			Color = hex(style.inner),
			Thickness = 1.5,
			Transparency = 0.65,
			Parent = inner,
		})
	end

	-- the slab, the name, the divider
	local x = L.padLeft
	local slab = Forge.showSlab(material, L.slabW / L.slabH, {
		Position = UDim2.fromOffset(x, (H - L.slabH) / 2),
		Size = UDim2.fromOffset(L.slabW, L.slabH),
		ZIndex = 7,
		Parent = root,
	})
	slab.Name = "Slab"
	x += L.slabW + L.slabGap
	letters(root, material.name, L.nameSize, hex(style.name), x, nameW)
	x += nameW + L.nameGap
	UI.new("Frame", {
		Name = "Divider",
		Position = UDim2.fromOffset(x, (H - L.dividerH) / 2),
		Size = UDim2.fromOffset(L.dividerW, L.dividerH),
		BackgroundColor3 = hex(style.divider),
		BorderSizePixel = 0,
		ZIndex = 7,
		Parent = root,
	}, { UI.new("UICorner", { CornerRadius = UDim.new(0.5, 0) }) })
	x += L.dividerW + L.dividerGap

	-- the odds, on their own darker pill
	local chanceW2 = L.chancePadLeft + L.sparkSize + L.sparkGap + chanceW + L.chancePadRight
	local chance = pillFrame(root, "Chance", x, (H - L.chanceH) / 2, chanceW2, L.chanceH, 6)
	chance.BackgroundColor3 = hex(style.chanceFill)
	if style.chanceRim then
		UI.new("UIStroke", {
			Color = hex(style.chanceRim),
			Thickness = 1.5,
			ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
			Parent = chance,
		})
	end
	local sparkX, sparkY = x + L.chancePadLeft, (H - L.sparkSize) / 2
	local spark: GuiObject? =
		ornament(root, "spark", sparkX + L.sparkSize / 2, sparkY + L.sparkSize / 2, 8)
	if spark then
		(spark :: ImageLabel).ImageColor3 = hex(style.spark)
	else
		spark = Forge.icon("sparkle", {
			Position = UDim2.fromOffset(sparkX, sparkY),
			Size = UDim2.fromOffset(L.sparkSize, L.sparkSize),
			Color = hex(style.spark),
			ZIndex = 8,
			Parent = root,
		})
	end
	if spark then
		UI.new("UIScale", { Parent = spark })
	end
	letters(
		root,
		chanceText,
		L.chanceSize,
		hex(style.chance),
		sparkX + L.sparkSize + L.sparkGap,
		chanceW
	)

	-- the ornaments: behind the pill or in front of it
	local top: GuiObject? = nil
	for _, piece in style.pieces do
		local ax = if piece.at == "left" then 0 elseif piece.at == "right" then W else W / 2
		local ay = if piece.at == "top" then 0 elseif piece.at == "bottom" then H else H / 2
		local image = ornament(root, piece.key, ax, ay, if piece.front then 10 else 1)
		if image and piece.at == "top" then
			top = image
		end
	end

	local offset = Instance.new("NumberValue")
	offset.Value = OFF
	local pop = Instance.new("NumberValue")
	pop.Value = 1
	return {
		root = root,
		scale = scale,
		materialId = material.id,
		order = rarity.order,
		offset = offset,
		pop = pop,
		spark = spark,
		top = top,
		topHome = if top then top.Position else nil,
	}
end

local function place(banner: Shown, s: number)
	banner.scale.Scale = s * banner.pop.Value
	banner.root.Position = UDim2.new(0.5, 0, 0, (TOP + banner.offset.Value) * s)
end

-- Sends a banner up out of sight, then away.
local function lift(banner: Shown)
	local tween = TweenService:Create(banner.offset, LIFT, { Value = OFF })
	tween.Completed:Connect(function()
		banner.root:Destroy()
		banner.offset:Destroy()
		banner.pop:Destroy()
	end)
	tween:Play()
	-- it keeps being placed by onFrame until it's gone
	task.spawn(function()
		while banner.root.Parent do
			place(banner, scaleNow())
			RunService.RenderStepped:Wait()
		end
	end)
end

-- A soft round glow behind a rarer find as it lands.
local function burst(banner: Shown, color: Color3)
	local W = banner.root.Size.X.Offset
	local glow = UI.new("Frame", {
		Name = "Burst",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromOffset(W / 2, L.height / 2),
		Size = UDim2.fromOffset(W * 0.7, W * 0.7),
		BackgroundColor3 = color,
		BorderSizePixel = 0,
		BackgroundTransparency = 1,
		ZIndex = 0,
		Parent = banner.root,
	}, {
		UI.new("UICorner", { CornerRadius = UDim.new(1, 0) }),
		UI.new(
			"UIGradient",
			{ Type = Enum.GradientType.Radial, Transparency = Forge.softFalloff(0.35) }
		),
	})
	local grow = TweenService:Create(glow, GLOW_IN, {
		BackgroundTransparency = 0,
		Size = UDim2.fromOffset(W * 1.25, W * 1.25),
	})
	grow.Completed:Connect(function()
		local fade = TweenService:Create(glow, GLOW_OUT, { BackgroundTransparency = 1 })
		fade.Completed:Connect(function()
			glow:Destroy()
		end)
		fade:Play()
	end)
	grow:Play()
end

local function playSound(order: number)
	if order >= 7 then
		Sounds.play("perfect", 0.7)
		Sounds.play("reward", 0.8)
	elseif order >= 5 then
		Sounds.play("reward", 1)
	elseif order >= 3 then
		Sounds.play("perfect", 1.1)
	else
		Sounds.play("click", 1.2)
	end
end

local function hide()
	token += 1
	local old = shown
	shown = nil
	if old then
		lift(old)
	end
end

local function show(material: MaterialDef)
	token += 1
	local mine = token
	local current = shown
	if current and current.materialId == material.id then
		-- the same material again: a small pop to say it's a new nail
		current.pop.Value = 1.08
		TweenService:Create(current.pop, UI.Tweens.pop, { Value = 1 }):Play()
		playSound(current.order)
		return
	end
	-- measuring the lettering can wait on the font: do it before anything
	-- moves, and give way if something newer came meanwhile
	measure(material.name, L.nameSize)
	measure(Format.chance(material.chance), L.chanceSize)
	if mine ~= token then
		return
	end
	if shown then
		lift(shown :: Shown)
	end
	local banner = build(material)
	shown = banner
	place(banner, scaleNow())
	TweenService:Create(banner.offset, DROP, { Value = 0 }):Play()
	playSound(banner.order)
	if banner.order >= 4 then
		burst(banner, Color3.fromHex(Materials.rarity(material).color))
	end
end

local function onRunChanged(run: RunState?)
	if not run or not run.active then
		return
	end
	local key = `{run.level}|{run.material}`
	if key == shownKey then
		return
	end
	shownKey = key
	local material = Materials.get(run.material)
	if material.boss then
		hide()
	else
		task.spawn(show, material)
	end
end

-- Each frame: keep it placed and sized, the sparkle breathing and the top
-- ornament bobbing on the rarer ones.
local function onFrame()
	local banner = shown
	if not banner or not gui.Enabled then
		return
	end
	place(banner, scaleNow())
	local t = os.clock()
	local spark = banner.spark
	if spark and banner.order >= 2 then
		local sparkScale = spark:FindFirstChildOfClass("UIScale")
		if sparkScale then
			sparkScale.Scale = 1 + 0.08 * math.sin(t * 3)
		end
		spark.Rotation = 6 * math.sin(t * 1.5)
	end
	local top, home = banner.top, banner.topHome
	if top and home then
		top.Position = home + UDim2.fromOffset(0, 1.5 * math.sin(t * 2.2))
	end
end

local function onPlaceChanged()
	gui.Enabled = State.atBench()
	if gui.Enabled then
		onRunChanged(State.run)
	end
end

function RarityBanner.init()
	gui = UI.screen("RarityBanner", 6)
	-- the top bar's buttons sit in its corners: the banner may use its middle
	gui.ScreenInsets = Enum.ScreenInsets.DeviceSafeInsets
	State.RunChanged:Connect(function(run)
		if State.atBench() then
			onRunChanged(run)
		end
	end)
	State.TabChanged:Connect(onPlaceChanged)
	State.OutsideChanged:Connect(onPlaceChanged)
end

function RarityBanner.start()
	onPlaceChanged()
	RunService.RenderStepped:Connect(onFrame)
end

return RarityBanner
