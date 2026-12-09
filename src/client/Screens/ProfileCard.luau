--!strict
-- The Profile tab: your avatar and your record at the bench.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Shared
local Config = require(Shared.Config)
local Materials = require(Shared.Logic.Materials)
local Format = require(Shared.Logic.Format)
local Training = require(Shared.Logic.Training)

local Client = script.Parent.Parent
local State = require(Client.State)
local UI = require(Client.UI)
local Forge = require(Client.Forge)

local C = Forge.C

local STATS: { { key: string, icon: string, label: string } } = {
	{ key = "depth", icon = "ruler", label = "Best Depth" },
	{ key = "material", icon = "material", label = "Furthest Material" },
	{ key = "nails", icon = "nail", label = "Nails Driven" },
	{ key = "runs", icon = "flag", label = "Runs" },
	{ key = "hammers", icon = "hammer", label = "Hammer Rack" },
	{ key = "collection", icon = "star", label = "Collection" },
	{ key = "coins", icon = Forge.COIN, label = "Coins" },
	{ key = "power", icon = "power", label = "Trained Power" },
}

local ProfileCard = {}

local values: { [string]: TextLabel } = {}

function ProfileCard.build(parent: Frame)
	local player = Players.LocalPlayer
	local panel = Forge.panel({
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, 0),
		Size = UDim2.fromScale(0.56, 1),
		Parent = parent,
	})
	Forge.header(panel, {
		title = "Profile",
		icon = "profile",
		onBack = function()
			State.setTab("work")
		end,
	})

	local avatar = UI.new("ImageLabel", {
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, 0.14),
		Size = UDim2.fromScale(0.2, 0.2),
		SizeConstraint = Enum.SizeConstraint.RelativeYY,
		BackgroundColor3 = C.cardDeep,
		Image = "",
		Parent = panel,
	}, { UI.corner(1), UI.stroke(C.gold, 3, 0.1) }) :: ImageLabel
	task.spawn(function()
		local ok, image = pcall(function()
			return Players:GetUserThumbnailAsync(
				player.UserId,
				Enum.ThumbnailType.HeadShot,
				Enum.ThumbnailSize.Size150x150
			)
		end)
		if ok then
			avatar.Image = image
		end
	end)
	Forge.text({
		Position = UDim2.fromScale(0.1, 0.355),
		Size = UDim2.fromScale(0.8, 0.065),
		TextXAlignment = Enum.TextXAlignment.Center,
		Text = player.DisplayName,
		Parent = panel,
	})
	Forge.text({
		Position = UDim2.fromScale(0.1, 0.42),
		Size = UDim2.fromScale(0.8, 0.035),
		TextXAlignment = Enum.TextXAlignment.Center,
		FontFace = Forge.Fonts.body,
		TextColor3 = C.dim,
		TextStrokeTransparency = 1,
		Text = `@{player.Name}`,
		Parent = panel,
	})

	local grid = UI.new("Frame", {
		Position = UDim2.fromScale(0.05, 0.49),
		Size = UDim2.fromScale(0.9, 0.48),
		BackgroundTransparency = 1,
		Parent = panel,
	}, {
		UI.new("UIGridLayout", {
			CellSize = UDim2.fromScale(0.485, 0.22),
			CellPadding = UDim2.fromScale(0.03, 0.04),
			SortOrder = Enum.SortOrder.LayoutOrder,
		}),
	})
	for i, stat in STATS do
		local card = Forge.card({ Name = stat.key, LayoutOrder = i, Parent = grid })
		Forge.icon(stat.icon, {
			AnchorPoint = Vector2.new(0, 0.5),
			Position = UDim2.fromScale(0.04, 0.5),
			Size = UDim2.fromScale(0.6, 0.6),
			SizeConstraint = Enum.SizeConstraint.RelativeYY,
			-- the coin keeps its own gold
			Color = if stat.icon == Forge.COIN then nil else C.cream,
			Accent = if stat.icon == Forge.COIN then nil else C.goldText,
			Parent = card,
		})
		Forge.text({
			Position = UDim2.fromScale(0.24, 0.12),
			Size = UDim2.fromScale(0.72, 0.32),
			FontFace = Forge.Fonts.body,
			TextColor3 = C.muted,
			TextStrokeTransparency = 1,
			Text = stat.label,
			Parent = card,
		})
		values[stat.key] = Forge.text({
			Position = UDim2.fromScale(0.24, 0.46),
			Size = UDim2.fromScale(0.72, 0.42),
			Text = "-",
			Parent = card,
		})
	end
end

function ProfileCard.refresh()
	local profile = State.profile
	if not profile or not values.depth then
		return
	end
	local kinds: { [string]: boolean } = {}
	for _, hammer in profile.hammers do
		kinds[hammer.template] = true
	end
	local found = 0
	for _, template in Config.HAMMERS do
		if kinds[template.id] then
			found += 1
		end
	end
	values.depth.Text = Format.depth(profile.bestDepth)
	values.material.Text = Materials.get(profile.bestMaterial).name
	values.nails.Text = Format.number(profile.totalNails)
	values.runs.Text = Format.number(profile.runs)
	values.hammers.Text = `{#profile.hammers} / {Config.MAX_HAMMERS}`
	values.collection.Text = `{found} / {#Config.HAMMERS}`
	values.coins.Text = Format.number(State.coins)
	values.power.Text =
		`{Format.number(profile.power)}  ({Format.mult(Training.multiplier(profile.power))})`
end

function ProfileCard.opened()
	ProfileCard.refresh()
end

return ProfileCard
