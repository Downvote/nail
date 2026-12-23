--!strict
-- What the workshop made while the player was away (Systems/Upgrades,
-- Logic/Offline). With the Strongbox (offline coins) or the Apprentice
-- (offline materials) the server works the bench for the time away when
-- the player joins and sends a report; this shows it in the middle of the
-- screen over a darkened screen, like the wheel's prize: how long counted,
-- the nails worked, the coins and the rarest materials found, on a soft
-- featherbox rather than a box with a border. A tap anywhere, or Collect,
-- closes it. It waits for the loading screen to go first.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Shared = ReplicatedStorage.Shared
local Config = require(Shared.Config)
local Types = require(Shared.Types)
local Format = require(Shared.Logic.Format)
local Materials = require(Shared.Logic.Materials)

local Client = script.Parent.Parent
local State = require(Client.State)
local UI = require(Client.UI)
local Forge = require(Client.Forge)
local Sounds = require(Client.Sounds)
local Flourish = require(Client.Flourish)
local Kit = require(Client.Screens.Kit)

type OfflineReport = Types.OfflineReport

local WelcomeBack = {}

local player = Players.LocalPlayer
local rect = Forge.rect
local CREAM, GOLD, PEACH, MUTED = Kit.CREAM, Kit.GOLD, Kit.PEACH, Kit.MUTED

local DIM = 0.3 -- how see-through the dark over the screen is
local FADE = TweenInfo.new(0.25, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
local LOAD_WAIT = 75 -- seconds to wait for the loading screen at most
local SHOWN = 5 -- materials listed by name (the rarest); the rest are counted

local refs: { [string]: any } = {}
local token = 0

-- "3h 12m", "45m", "under a minute"
local function awayText(seconds: number): string
	local minutes = math.floor(seconds / 60)
	if minutes < 1 then
		return "under a minute"
	end
	local hours = minutes // 60
	minutes %= 60
	if hours < 1 then
		return `{minutes}m`
	end
	return if minutes > 0 then `{hours}h {minutes}m` else `{hours}h`
end

local function hide()
	token += 1
	local mine = token
	local screen = refs.gui :: ScreenGui?
	if not screen or not screen.Enabled then
		return
	end
	refs.card.Visible = false
	TweenService:Create(refs.dim, FADE, { BackgroundTransparency = 1 }):Play()
	task.delay(FADE.Time, function()
		if token == mine then
			screen.Enabled = false
		end
	end)
end

local function build()
	local screen = UI.screen("WelcomeBack", 13)
	screen.IgnoreGuiInset = true
	screen.ScreenInsets = Enum.ScreenInsets.None
	screen.Enabled = false
	refs.gui = screen
	local dim = UI.new("TextButton", {
		Name = "Dim",
		Size = UDim2.fromScale(1, 1),
		AutoButtonColor = false,
		BackgroundColor3 = Forge.SHADE_COLOR,
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Text = "",
		ZIndex = 1,
		Parent = screen,
	}) :: TextButton
	dim.Activated:Connect(hide)
	refs.dim = dim
	-- laid out in the references' pixels (1672 x 941) about the middle
	local S = Forge.SCREEN
	local stage = UI.new("Frame", {
		Name = "Stage",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		ZIndex = 2,
		Parent = screen,
	}, {
		UI.new("UIAspectRatioConstraint", { AspectRatio = S.x1 / S.y1 }),
	}) :: Frame
	local card = Kit.box(stage, S, 0, 0, S.x1, S.y1, { Name = "Card", ZIndex = 40 })
	refs.card = card
	refs.scale = UI.new("UIScale", { Parent = card })
	-- a warm light behind and the words on a soft featherbox
	Kit.glow(card, S, rect(536, 150, 1136, 790), Color3.fromHex("#FFB54A"), 0.88, 41)
	local shade = Kit.box(card, S, 506, 196, 1166, 760, { Name = "Words", ZIndex = 42 })
	Forge.shade(shade, 0.16, 0.45, 0.8)
	refs.burst = Kit.box(card, S, 746, 200, 926, 300, { Name = "Burst", ZIndex = 42 })
	Kit.word(card, S, 566, 214, 1106, 282, {
		Text = "Welcome back!",
		TextColor3 = GOLD,
		TextXAlignment = Enum.TextXAlignment.Center,
		ZIndex = 45,
	}, 2.4)
	refs.away = Kit.soft(card, S, rect(566, 288, 1106, 322), 25, {
		Text = "",
		TextColor3 = PEACH,
		TextXAlignment = Enum.TextXAlignment.Center,
		ZIndex = 45,
	})
	-- nails and coins side by side
	local nails = Kit.word(card, S, 586, 344, 826, 392, {
		Text = "",
		TextColor3 = CREAM,
		TextXAlignment = Enum.TextXAlignment.Center,
		ZIndex = 45,
	}, 1.6)
	Forge.textIcon(nails, "nail", { Color = CREAM })
	refs.nails = nails
	local coins = Kit.word(card, S, 846, 344, 1086, 392, {
		Text = "",
		TextColor3 = GOLD,
		TextXAlignment = Enum.TextXAlignment.Center,
		ZIndex = 45,
	}, 1.6)
	Forge.textIcon(coins, "coin", { Color = GOLD })
	refs.coins = coins
	refs.found = Kit.soft(card, S, rect(566, 404, 1106, 434), 23, {
		Text = "",
		TextColor3 = MUTED,
		TextXAlignment = Enum.TextXAlignment.Center,
		ZIndex = 45,
	})
	-- the rarest materials, one a line
	local lines: { TextLabel } = {}
	for i = 1, SHOWN do
		local y = 438 + (i - 1) * 40
		lines[i] = Kit.word(card, S, 586, y, 1086, y + 36, {
			Text = "",
			RichText = true,
			TextColor3 = CREAM,
			TextXAlignment = Enum.TextXAlignment.Center,
			ZIndex = 45,
		}, 1.4)
	end
	refs.lines = lines
	refs.more = Kit.soft(card, S, rect(566, 640, 1106, 668), 22, {
		Text = "",
		TextColor3 = MUTED,
		TextXAlignment = Enum.TextXAlignment.Center,
		ZIndex = 45,
	})
	local collect =
		Kit.pill(card, S, rect(716, 680, 956, 736), "Collect", "yolk", hide, 18, "check")
	collect.ZIndex = 46
	card.Visible = false
end

-- The materials found, rarest first: (name, rarity colour, count)
local function rarest(found: { [string]: number }): ({ { id: string, n: number } }, number)
	local list: { { id: string, n: number } } = {}
	local total = 0
	for id, n in found do
		if Config.MATERIAL_BY_ID[id] and n > 0 then
			table.insert(list, { id = id, n = n })
			total += n
		end
	end
	table.sort(list, function(a, b)
		local ma, mb = Materials.get(a.id), Materials.get(b.id)
		if ma.decades ~= mb.decades then
			return ma.decades > mb.decades
		end
		return a.id < b.id
	end)
	return list, total
end

local function show(report: OfflineReport)
	token += 1
	refs.away.Text = `Your workshop worked for {awayText(report.seconds)} while you were away`
	refs.nails.Text = `{Format.grouped(report.nails)} nails`
	refs.coins.Text = `+{Format.number(report.coins)}`
	refs.coins.Visible = report.coins > 0
	local list, total = rarest(report.materials)
	refs.found.Text = if total > 0
		then `{Format.grouped(total)} materials found`
		else "No materials (the Apprentice gathers them)"
	for i, label in refs.lines :: { TextLabel } do
		local item = list[i]
		if item then
			local def = Materials.get(item.id)
			local rarity = Materials.rarityOf(def.chance, def.decades)
			local color = Kit.hex(Forge.rarityText(rarity.id))
			label.Text = `<font color="{color}">{def.name}</font> ×{Format.grouped(item.n)}`
			label.Visible = true
		else
			label.Visible = false
		end
	end
	refs.more.Text = if #list > SHOWN then `and {#list - SHOWN} more kinds` else ""
	local screen = refs.gui :: ScreenGui
	screen.Enabled = true
	refs.dim.BackgroundTransparency = 1
	TweenService:Create(refs.dim, FADE, { BackgroundTransparency = DIM }):Play()
	refs.card.Visible = true
	refs.scale.Scale = 0.6
	TweenService:Create(refs.scale, UI.Tweens.pop, { Scale = 1 }):Play()
	Sounds.play("jingle")
	task.delay(0.2, function()
		if refs.card.Visible then
			Flourish.burst(
				Flourish.point(refs.burst, 0.5, 0.5),
				{ count = 24, scale = 0.9, color = GOLD }
			)
		end
	end)
end

function WelcomeBack.init()
	build()
	State.WelcomeBack:Connect(function(report: OfflineReport)
		-- after the loading screen (the report comes right after join)
		task.spawn(function()
			local deadline = os.clock() + LOAD_WAIT
			while player:GetAttribute("LoadDone") ~= true and os.clock() < deadline do
				task.wait(0.25)
			end
			show(report)
		end)
	end)
end

return WelcomeBack
