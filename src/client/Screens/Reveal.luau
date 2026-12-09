--!strict
-- Opening a chest: the chest shakes and bursts, then the hammer inside turns
-- on a glowing stage with its rarity, mutations and attributes. Chests opened
-- in a row queue up and play one after another. A duplicate auto-sell took
-- shows what it sold for instead of its mutations, and can't be equipped.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Shared = ReplicatedStorage.Shared
local Config = require(Shared.Config)
local Types = require(Shared.Types)
local Hammers = require(Shared.Logic.Hammers)
local Format = require(Shared.Logic.Format)

local Client = script.Parent.Parent
local State = require(Client.State)
local UI = require(Client.UI)
local Forge = require(Client.Forge)
local Actions = require(Client.Actions)
local Sounds = require(Client.Sounds)

type ChestReveal = Types.ChestReveal

local C = Forge.C
local BRASS = Color3.fromHex("#8A5412") -- the chest's bands

local STAGE_ASPECT = 1.6
-- Where Nice! sits: beside EQUIP, or alone in the middle for a sold duplicate.
local NICE_BESIDE = UDim2.fromScale(0.52, 0.86)
local NICE_ALONE = UDim2.fromScale(0.29, 0.86)

local Reveal = {}

local overlay: Frame
local refs: { [string]: any } = {}
local queue: { ChestReveal } = {}
local playing = false
local current: ChestReveal? = nil
local shown: Forge.Shown? = nil

function Reveal.build(gui: ScreenGui)
	overlay = UI.new("Frame", {
		Name = "Reveal",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = C.ink,
		BackgroundTransparency = 0.35,
		Active = true,
		Visible = false,
		ZIndex = 50,
		Parent = gui,
	})

	-- The chest: a brass-bound box that shakes before it opens.
	local box = UI.new("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(0.22, 0.22),
		SizeConstraint = Enum.SizeConstraint.RelativeYY,
		BackgroundColor3 = C.gold,
		ZIndex = 51,
		Parent = overlay,
	}, { UI.cornerPx(16), UI.stroke(BRASS, 5, 0), UI.new("UIScale") }) :: Frame
	UI.new("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.36),
		Size = UDim2.fromScale(1, 0.09),
		BackgroundColor3 = BRASS,
		BorderSizePixel = 0,
		ZIndex = 52,
		Parent = box,
	})
	Forge.icon("chest", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.55),
		Size = UDim2.fromScale(0.62, 0.62),
		ZIndex = 53,
		Color = Color3.fromHex("#5A3208"),
		Accent = Color3.fromHex("#FFF3D6"),
		Parent = box,
	})
	refs.box = box

	local card = Forge.panel({
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(0.36, 0.8),
		Visible = false,
		ZIndex = 51,
		Parent = overlay,
	})
	UI.new("UISizeConstraint", { MaxSize = Vector2.new(520, 740), Parent = card })
	refs.card = card
	refs.edge = card:FindFirstChildOfClass("UIStroke")

	refs.badge = Forge.badge({
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, 0.03),
		Size = UDim2.fromScale(0.4, 0.055),
		Text = "",
		ZIndex = 52,
		Parent = card,
	}, C.gold)
	refs.name = Forge.text({
		Position = UDim2.fromScale(0.05, 0.1),
		Size = UDim2.fromScale(0.9, 0.085),
		TextXAlignment = Enum.TextXAlignment.Center,
		TextStrokeTransparency = 0.2,
		Text = "",
		ZIndex = 52,
		Parent = card,
	})
	local stage = UI.new("Frame", {
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, 0.2),
		Size = UDim2.fromScale(0.9, 0.36),
		BackgroundTransparency = 1,
		ZIndex = 52,
		Parent = card,
	})
	refs.stage = stage
	refs.glow = Forge.glow(stage, C.gold, 52)
	for _, disc in refs.glow :: { Frame } do
		disc.ZIndex = 52
	end
	refs.mutations = Forge.text({
		Position = UDim2.fromScale(0.05, 0.585),
		Size = UDim2.fromScale(0.9, 0.1),
		TextXAlignment = Enum.TextXAlignment.Center,
		RichText = true,
		TextWrapped = true,
		Text = "",
		ZIndex = 52,
		Parent = card,
	})
	refs.sold = Forge.text({
		Position = UDim2.fromScale(0.05, 0.6),
		Size = UDim2.fromScale(0.9, 0.065),
		TextXAlignment = Enum.TextXAlignment.Center,
		TextColor3 = C.goldText,
		Text = "",
		Visible = false,
		ZIndex = 52,
		Parent = card,
	})
	Forge.textIcon(refs.sold, Forge.COIN, { side = "after", natural = true })
	refs.stats = Forge.text({
		Position = UDim2.fromScale(0.06, 0.7),
		Size = UDim2.fromScale(0.88, 0.13),
		TextXAlignment = Enum.TextXAlignment.Center,
		FontFace = Forge.Fonts.body,
		TextColor3 = C.muted,
		TextStrokeTransparency = 1,
		RichText = true,
		TextWrapped = true,
		Text = "",
		ZIndex = 52,
		Parent = card,
	})
	refs.equip = Forge.button(
		{
			Position = UDim2.fromScale(0.06, 0.86),
			Size = UDim2.fromScale(0.42, 0.1),
			Text = "EQUIP",
			ZIndex = 52,
			Parent = card,
		},
		"gold",
		function()
			-- a sold duplicate's id is a placeholder: nothing to equip
			if current and current.sold == nil then
				Actions.equip(current.hammer.id)
			end
			Reveal.next()
		end
	)
	refs.nice = Forge.button(
		{
			Position = NICE_BESIDE,
			Size = UDim2.fromScale(0.42, 0.1),
			Text = "Nice!",
			ZIndex = 52,
			Parent = card,
		},
		"green",
		function()
			Reveal.next()
		end
	)
end

local function statsRich(hammer: Types.HammerData): string
	local lines = {}
	for _, attribute in Forge.attributes(Hammers.stats(hammer)) do
		local color = if attribute.mult > 1.001
			then "#9BE07A"
			elseif attribute.mult < 0.999 then "#FF8A6A"
			else "#FFF4EE"
		table.insert(lines, `{attribute.label} <font color="{color}">{attribute.value}</font>`)
	end
	return `{lines[1]}   ·   {lines[2]}   ·   {lines[3]}\n{lines[4]}   ·   {lines[5]}   ·   {lines[6]}`
end

local function play(reveal: ChestReveal)
	playing = true
	current = reveal
	State.setOverlay(true)
	local chest = Config.CHEST_BY_ID[reveal.chest]
	local hammer = reveal.hammer
	local template = Hammers.template(hammer)
	local color = Forge.rarityColor(template.rarity)

	overlay.Visible = true
	local box: Frame = refs.box
	local card: Frame = refs.card
	card.Visible = false
	box.Visible = true
	box.BackgroundColor3 = if chest then UI.hex(chest.color) else C.gold
	box.Rotation = 0
	local scale = box:FindFirstChildOfClass("UIScale") :: UIScale
	scale.Scale = 0.6

	-- Anticipation: grow and shake, then burst open
	TweenService:Create(
		scale,
		TweenInfo.new(0.8, Enum.EasingStyle.Quad, Enum.EasingDirection.In),
		{ Scale = 1.15 }
	):Play()
	for i = 1, 8 do
		box.Rotation = if i % 2 == 0 then -8 - i else 8 + i
		task.wait(0.1)
	end
	box.Rotation = 0
	box.Visible = false

	local badge: TextLabel = refs.badge
	badge.Text = string.upper(template.rarity)
	Forge.styleBadge(badge, color)
	refs.name.Text = template.name
	refs.name.TextColor3 = color
	if refs.edge then
		refs.edge.Color = color
	end
	for _, disc in refs.glow :: { Frame } do
		disc.BackgroundColor3 = color
	end
	refs.mutations.Text = if #hammer.mutations > 0
		then `<font color="#F9D266">MUTATED!</font>\n{Forge.mutationsRich(hammer)}`
		else `<font color="#AE9A9D">No mutations</font>`
	-- A duplicate auto-sell took: say what it brought, and offer no EQUIP.
	local sold = reveal.sold
	refs.mutations.Visible = sold == nil
	refs.sold.Visible = sold ~= nil
	refs.sold.Text = if sold then `Duplicate sold +{Format.number(sold)}` else ""
	refs.equip.Visible = sold == nil
	refs.nice.Position = if sold then NICE_ALONE else NICE_BESIDE
	refs.stats.Text = statsRich(hammer)
	if shown then
		shown.viewport:Destroy()
	end
	shown = Forge.showHammer(hammer, STAGE_ASPECT, {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(1, 1),
		ZIndex = 53,
		Parent = refs.stage,
	})
	card.Visible = true
	UI.pop(card, 0.5)
	Sounds.play("reward", 0.8 + 0.1 * Hammers.rarityOrder(hammer))
	if #hammer.mutations > 0 then
		Sounds.play("perfect", 1.5)
	end
	if sold then
		Sounds.play("coin", 1.1)
	end
end

function Reveal.next()
	local reveal = table.remove(queue, 1)
	if reveal then
		task.spawn(play, reveal)
		return
	end
	playing = false
	current = nil
	overlay.Visible = false
	if shown then
		shown.viewport:Destroy()
		shown = nil
	end
	State.setOverlay(false)
end

function Reveal.push(reveal: ChestReveal)
	table.insert(queue, reveal)
	if not playing then
		Reveal.next()
	end
end

function Reveal.frame(t: number)
	Forge.turn(shown, overlay ~= nil and overlay.Visible, t, 0.8, 0.7)
end

return Reveal
