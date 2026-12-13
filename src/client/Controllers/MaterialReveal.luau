--!strict
-- Before each nail drops in, its material is announced: its name and its
-- odds ("1 in 2,500") in its rarity's colour. The rarer it is, the bigger
-- the show, and the longer the breather the bench gives it (see
-- Config.REVEAL_EXTRA):
--   Common       the name pops in
--   Uncommon     ...with a glow round the card
--   Rare         a moment of "???" pulsing first, then a burst of rays
--   Epic         ...the card shakes, the screen's edges tint
--   Legendary    ...a gold flash, bigger rays that keep turning
--   Mythic       ...the screen darkens and throbs red
--   Cosmic       ...stars stream past
--   Transcendent ...the lettering cycles through the rainbow, a white flash
-- A boss's material gets the boss's own entrance instead (see BossHud).

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage.Shared
local Config = require(Shared.Config)
local Types = require(Shared.Types)
local Materials = require(Shared.Logic.Materials)
local Format = require(Shared.Logic.Format)

local Client = script.Parent.Parent
local State = require(Client.State)
local UI = require(Client.UI)
local Forge = require(Client.Forge)
local Sounds = require(Client.Sounds)

type RunState = Types.RunState

local C = Forge.C

local RAYS = 12
local STARS = 26
local SUSPENSE_MIN = 0.25 -- "???" shows at least this long when there is any

local MaterialReveal = {}

local gui: ScreenGui
local card: Frame
local cardScale: UIScale
local nameLabel: TextLabel
local oddsLabel: TextLabel
local rarityLabel: TextLabel
local glowStroke: UIStroke
local rays: Frame
local rayParts: { Frame } = {}
local flash: Frame
local shade: Frame
local edge: Frame
local starField: Frame
local stars: { { frame: Frame, speed: number, y: number } } = {}

local shownKey = "" -- level|material last announced
local show = {
	start = 0, -- os.clock() it began (0: nothing showing)
	suspense = 0, -- seconds of "???" first
	hold = 0, -- seconds the reveal stays after the suspense
	order = 1,
	color = Color3.new(1, 1, 1),
	revealed = false,
	text = "",
}

local function rarityColor(material: Types.MaterialDef): Color3
	return Color3.fromHex(Materials.rarity(material).color)
end

local function build()
	gui = UI.screen("MaterialReveal", 6)
	gui.IgnoreGuiInset = true

	shade = UI.new("Frame", {
		Name = "Shade",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Color3.new(0, 0, 0),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Parent = gui,
	})

	-- the screen's edges tinted in the rarity's colour (a soft frame)
	edge = UI.new("Frame", {
		Name = "Edge",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Color3.new(1, 1, 1),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Parent = gui,
	})
	UI.new("UIGradient", {
		Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0),
			NumberSequenceKeypoint.new(0.18, 1),
			NumberSequenceKeypoint.new(0.82, 1),
			NumberSequenceKeypoint.new(1, 0),
		}),
		Parent = edge,
	})

	starField = UI.new("Frame", {
		Name = "Stars",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		ClipsDescendants = true,
		Visible = false,
		Parent = gui,
	})
	local rng = Random.new(77)
	for i = 1, STARS do
		local size = rng:NextNumber(0.004, 0.011)
		local star = UI.new("Frame", {
			Name = `Star{i}`,
			AnchorPoint = Vector2.new(0.5, 0.5),
			Size = UDim2.fromScale(size, size),
			SizeConstraint = Enum.SizeConstraint.RelativeXX,
			BackgroundColor3 = Color3.new(1, 1, 1),
			BorderSizePixel = 0,
			Rotation = 45,
			Parent = starField,
		})
		table.insert(
			stars,
			{ frame = star, speed = rng:NextNumber(0.25, 0.9), y = rng:NextNumber(0.05, 0.95) }
		)
	end

	-- the burst of rays behind the card
	rays = UI.new("Frame", {
		Name = "Rays",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.3),
		Size = UDim2.fromScale(0.9, 0.9),
		SizeConstraint = Enum.SizeConstraint.RelativeYY,
		BackgroundTransparency = 1,
		Visible = false,
		Parent = gui,
	})
	for i = 1, RAYS do
		local holder = UI.new("Frame", {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.fromScale(1, 1),
			BackgroundTransparency = 1,
			Rotation = (i - 1) * 360 / RAYS,
			Parent = rays,
		})
		local ray = UI.new("Frame", {
			AnchorPoint = Vector2.new(0.5, 1),
			Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.fromScale(0.05, 0.5),
			BackgroundColor3 = Color3.new(1, 1, 1),
			BorderSizePixel = 0,
			Parent = holder,
		}, {
			UI.new("UIGradient", {
				Rotation = 90,
				Transparency = NumberSequence.new({
					NumberSequenceKeypoint.new(0, 1),
					NumberSequenceKeypoint.new(0.6, 0.55),
					NumberSequenceKeypoint.new(1, 0.25),
				}),
			}),
			UI.corner(0.5),
		})
		table.insert(rayParts, ray)
	end

	card = UI.new("Frame", {
		Name = "Card",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.3),
		Size = UDim2.fromScale(0.42, 0.16),
		BackgroundColor3 = C.panelBottom,
		BackgroundTransparency = 0.18,
		Visible = false,
		Parent = gui,
	}, {
		UI.new("UIAspectRatioConstraint", { AspectRatio = 3.2 }),
		UI.new("UISizeConstraint", { MaxSize = Vector2.new(560, 175) }),
		UI.corner(0.18),
	})
	cardScale = UI.new("UIScale", { Parent = card })
	glowStroke = UI.stroke(C.goldText, 3, 0)
	glowStroke.Parent = card
	rarityLabel = Forge.text({
		Name = "Rarity",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, 0.06),
		Size = UDim2.fromScale(0.9, 0.2),
		TextXAlignment = Enum.TextXAlignment.Center,
		TextScaled = true,
		Text = "",
		Parent = card,
	})
	nameLabel = Forge.fancyText({
		Name = "Name",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(0.92, 0.38),
		TextXAlignment = Enum.TextXAlignment.Center,
		Parent = card,
	}, {
		fill = Forge.fancyFill(C.goldText),
		outline = Forge.FANCY_INK,
		shadow = Forge.FANCY_SHADE,
	})
	oddsLabel = Forge.text({
		Name = "Odds",
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.fromScale(0.5, 0.95),
		Size = UDim2.fromScale(0.9, 0.22),
		TextXAlignment = Enum.TextXAlignment.Center,
		TextScaled = true,
		Text = "",
		Parent = card,
	})

	flash = UI.new("Frame", {
		Name = "Flash",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Color3.new(1, 1, 1),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ZIndex = 10,
		Parent = gui,
	})
end

local function hideAll()
	show.start = 0
	card.Visible = false
	rays.Visible = false
	starField.Visible = false
	shade.BackgroundTransparency = 1
	edge.BackgroundTransparency = 1
	flash.BackgroundTransparency = 1
end

local function setNameFill(color: Color3)
	Forge.setFancyFill(nameLabel, Forge.fancyFill(color))
end

-- The moment the material shows (after any suspense).
local function reveal()
	show.revealed = true
	local order, color = show.order, show.color
	nameLabel.Text = show.text
	setNameFill(color)
	cardScale.Scale = if order >= 3 then 1.6 else 1.3
	TweenService
		:Create(cardScale, TweenInfo.new(0.35, Enum.EasingStyle.Back, Enum.EasingDirection.Out), {
			Scale = 1,
		})
		:Play()
	rays.Visible = order >= 3
	for _, ray in rayParts do
		ray.BackgroundColor3 = color:Lerp(Color3.new(1, 1, 1), 0.3)
	end
	if order >= 5 then
		flash.BackgroundColor3 = if order >= 8
			then Color3.new(1, 1, 1)
			else color:Lerp(Color3.new(1, 1, 1), 0.5)
		flash.BackgroundTransparency = 0.15
		TweenService:Create(flash, TweenInfo.new(0.6), { BackgroundTransparency = 1 }):Play()
	end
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

local function announce(run: RunState)
	local material = Materials.get(run.material)
	if material.boss then
		hideAll() -- the boss makes its own entrance
		return
	end
	local rarity = Materials.rarity(material)
	local order = rarity.order
	local extra = Config.REVEAL_EXTRA[order] or 0
	show.order = order
	show.color = rarityColor(material)
	show.text = material.name
	show.suspense = if extra > 0 then math.max(SUSPENSE_MIN, extra * 0.8) else 0
	-- the reveal stays until the hammer starts swinging, then a moment more
	local untilSwing = math.max(0.8, run.swayStart - Workspace:GetServerTimeNow())
	show.hold = math.max(0.9, untilSwing - show.suspense + 0.35)
	show.start = os.clock()
	show.revealed = false

	card.Visible = true
	rarityLabel.Text = string.upper(rarity.id)
	rarityLabel.TextColor3 = show.color:Lerp(Color3.new(1, 1, 1), 0.25)
	oddsLabel.Text = Format.chance(material.chance)
	oddsLabel.TextColor3 = C.cream
	glowStroke.Color = show.color
	glowStroke.Transparency = if order >= 2 then 0 else 0.6
	glowStroke.Thickness = 2 + order
	starField.Visible = order >= 7
	if show.suspense > 0 then
		nameLabel.Text = "???"
		setNameFill(show.color)
		cardScale.Scale = 0.8
		rays.Visible = false
		Sounds.play("whoosh", 0.7)
	else
		reveal()
	end
end

local function onFrame()
	if show.start == 0 then
		return
	end
	local t = os.clock() - show.start
	local order, color = show.order, show.color
	if not show.revealed and t >= show.suspense then
		reveal()
	end
	local total = show.suspense + show.hold
	if t >= total + 0.35 then
		hideAll()
		return
	end
	-- the fade at the end
	local fade = math.clamp((t - total) / 0.35, 0, 1)
	card.BackgroundTransparency = 0.18 + 0.82 * fade
	nameLabel.TextTransparency = fade
	rarityLabel.TextTransparency = fade
	oddsLabel.TextTransparency = fade
	glowStroke.Transparency = if order >= 2 then fade else 0.6 + 0.4 * fade

	if not show.revealed then
		-- suspense: the "???" throbs, faster as it goes
		local pulse = 0.5 + 0.5 * math.sin(t * (10 + 14 * t / math.max(show.suspense, 0.01)))
		cardScale.Scale = 0.85 + 0.1 * pulse
		card.Rotation = (if order >= 4 then 3 * math.sin(t * 40) else 0)
		shade.BackgroundTransparency = if order >= 6 then 1 - 0.45 * math.min(1, t / 0.3) else 1
	else
		local since = t - show.suspense
		card.Rotation = if order >= 4 then 4 * math.exp(-since * 5) * math.sin(since * 45) else 0
		rays.Rotation = since * (if order >= 5 then 40 else 15)
		local raySize = (if order >= 5 then 1.15 else 0.8) * (0.6 + 0.4 * math.min(1, since / 0.25))
		rays.Size = UDim2.fromScale(raySize, raySize)
		for _, ray in rayParts do
			ray.BackgroundTransparency = 0.15 + 0.85 * fade
		end
		if order >= 6 then
			-- the dark screen throbs
			local throb = 0.5 + 0.5 * math.sin(since * 6)
			shade.BackgroundTransparency = 1 - (0.35 + 0.12 * throb) * (1 - fade)
			edge.BackgroundColor3 = Color3.fromHex("#FF2040"):Lerp(color, 0.4)
		else
			shade.BackgroundTransparency = 1
			edge.BackgroundColor3 = color
		end
		edge.BackgroundTransparency = if order >= 4 then 0.45 + 0.55 * fade else 1
		if order >= 8 then
			setNameFill(Color3.fromHSV((since * 0.6) % 1, 0.45, 1))
			for i, ray in rayParts do
				ray.BackgroundColor3 = Color3.fromHSV((since * 0.5 + i / RAYS) % 1, 0.4, 1)
			end
		end
	end
	if order >= 7 then
		for _, star in stars do
			local x = (star.speed * t * 0.6 + star.y * 7.3) % 1.1 - 0.05
			star.frame.Position = UDim2.fromScale(x, star.y)
			star.frame.BackgroundTransparency = 0.2 + 0.8 * fade
			star.frame.BackgroundColor3 = color:Lerp(Color3.new(1, 1, 1), 0.6)
		end
	end
end

local function onRunChanged(run: RunState?)
	if not run or not State.atBench() or not run.active then
		return
	end
	local key = `{run.level}|{run.material}`
	if key == shownKey then
		return
	end
	shownKey = key
	announce(run)
end

function MaterialReveal.init()
	build()
	State.RunChanged:Connect(onRunChanged)
	-- away from the bench nothing is announced; back at it, the nail on it
	-- is (unless it was the last one shown)
	local function onPlaceChanged()
		if State.atBench() then
			onRunChanged(State.run)
		else
			hideAll()
		end
	end
	State.TabChanged:Connect(onPlaceChanged)
	State.OutsideChanged:Connect(onPlaceChanged)
end

function MaterialReveal.start()
	RunService.RenderStepped:Connect(onFrame)
end

return MaterialReveal
