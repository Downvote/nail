--!strict
-- The Profile tab, after the mockup: one card with your avatar in a gold
-- ring and six tiles of your record at the bench.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Shared
local Config = require(Shared.Config)
local Format = require(Shared.Logic.Format)

local Client = script.Parent.Parent
local State = require(Client.State)
local UI = require(Client.UI)
local Forge = require(Client.Forge)

local C = Forge.C

local CREAM = Color3.fromHex("#FFF4EE")
local LINE_GOLD = Color3.fromHex("#E8B45A")

local STATS: { { key: string, label: string } } = {
	{ key = "depth", label = "Best Depth" },
	{ key = "level", label = "Furthest Nail" },
	{ key = "rarest", label = "Rarest Find" },
	{ key = "hammers", label = "Hammer Rack" },
	{ key = "collection", label = "Collection" },
	{ key = "coins", label = "Coins" },
}

local ProfileCard = {}

local values: { [string]: TextLabel } = {}

-- A fine gold line ending in an arrowhead at x = `tip`, pointing `dir`.
local function arrow(parent: GuiObject, tip: number, y: number, length: number, dir: number)
	local line = UI.new("Frame", {
		AnchorPoint = Vector2.new(if dir > 0 then 1 else 0, 0.5),
		Position = UDim2.fromScale(tip, y),
		Size = UDim2.new(length, 0, 0, 2),
		BackgroundColor3 = LINE_GOLD,
		BorderSizePixel = 0,
		Parent = parent,
	}, {
		UI.new("UIGradient", {
			Transparency = if dir > 0 then NumberSequence.new(1, 0) else NumberSequence.new(0, 1),
		}),
	})
	UI.new("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(if dir > 0 then 1 else 0, 0.5),
		Size = UDim2.fromOffset(7, 7),
		Rotation = 45,
		BackgroundColor3 = LINE_GOLD,
		BorderSizePixel = 0,
		Parent = line,
	})
end

function ProfileCard.build(parent: Frame)
	local player = Players.LocalPlayer
	local panel = Forge.panel({
		Name = "Profile",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, 0.02),
		Size = UDim2.fromScale(0.6, 0.96),
		Parent = parent,
	})
	UI.new("UIAspectRatioConstraint", { AspectRatio = 1.22, Parent = panel })
	Forge.rim(panel, Forge.RIM_GOLD, 2, 24, 0.15)

	-- the title, "Profile", over a fine line
	Forge.text({
		Position = UDim2.fromScale(0.05, 0.035),
		Size = UDim2.fromScale(0.5, 0.1),
		FontFace = Forge.Fonts.display,
		TextColor3 = CREAM,
		TextStrokeTransparency = 0.3,
		Text = "Profile",
		Parent = panel,
	})
	UI.new("Frame", {
		Position = UDim2.fromScale(0.05, 0.155),
		Size = UDim2.new(0.9, 0, 0, 1),
		BackgroundColor3 = Color3.fromHex("#8A6E5C"),
		BackgroundTransparency = 0.4,
		BorderSizePixel = 0,
		Parent = panel,
	})

	-- the avatar in a gold ring, a gold arrow either side, the name by it
	local avatar = UI.new("ImageLabel", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.34, 0.31),
		Size = UDim2.fromScale(0.23, 0.23),
		SizeConstraint = Enum.SizeConstraint.RelativeYY,
		BackgroundColor3 = Color3.fromHex("#4A3A3C"),
		Image = "",
		Parent = panel,
	}, { UI.corner(1) }) :: ImageLabel
	Forge.rim(avatar, Forge.RIM_GOLD, 3.5, 40)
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
	arrow(panel, 0.225, 0.31, 0.07, 1)
	arrow(panel, 0.455, 0.31, 0.07, -1)
	Forge.text({
		Position = UDim2.fromScale(0.56, 0.225),
		Size = UDim2.fromScale(0.4, 0.09),
		FontFace = Forge.Fonts.display,
		TextColor3 = CREAM,
		TextStrokeTransparency = 0.3,
		Text = player.DisplayName,
		Parent = panel,
	})
	Forge.text({
		Position = UDim2.fromScale(0.56, 0.315),
		Size = UDim2.fromScale(0.4, 0.05),
		FontFace = Forge.Fonts.body,
		TextColor3 = C.dim,
		TextStrokeTransparency = 1,
		Text = `@{player.Name}`,
		Parent = panel,
	})

	-- six tiles, two to a row
	local grid = UI.new("Frame", {
		Position = UDim2.fromScale(0.05, 0.47),
		Size = UDim2.fromScale(0.9, 0.5),
		BackgroundTransparency = 1,
		Parent = panel,
	}, {
		UI.new("UIGridLayout", {
			CellSize = UDim2.fromScale(0.485, 0.29),
			CellPadding = UDim2.fromScale(0.03, 0.065),
			SortOrder = Enum.SortOrder.LayoutOrder,
		}),
	})
	for i, stat in STATS do
		local tile = UI.new("Frame", {
			Name = stat.key,
			LayoutOrder = i,
			BackgroundColor3 = Color3.fromHex("#140E11"),
			BackgroundTransparency = 0.4,
			BorderSizePixel = 0,
			Parent = grid,
		}, { UI.cornerPx(10) })
		Forge.text({
			Position = UDim2.fromScale(0.07, 0.1),
			Size = UDim2.fromScale(0.86, 0.32),
			FontFace = Forge.Fonts.body,
			TextColor3 = Color3.fromHex("#D9CCC4"),
			TextStrokeTransparency = 1,
			Text = stat.label,
			Parent = tile,
		})
		values[stat.key] = Forge.text({
			Position = UDim2.fromScale(0.07, 0.42),
			Size = UDim2.fromScale(0.86, 0.46),
			FontFace = Forge.Fonts.title,
			TextColor3 = CREAM,
			Text = "-",
			Parent = tile,
		})
	end
end

function ProfileCard.refresh()
	local profile = State.profile
	if not profile or not values.depth then
		return
	end
	-- every kind ever found: selling a hammer doesn't take it out
	local found = 0
	for _, template in Config.HAMMERS do
		if profile.found[template.id] then
			found += 1
		end
	end
	values.depth.Text = Format.depth(profile.bestDepth)
	values.level.Text = `Nail {Format.number(profile.bestLevel)}`
	values.rarest.Text = if profile.rarest > 0 then Format.chance(profile.rarest) else "-"
	values.hammers.Text = `{#profile.hammers} / {Config.MAX_HAMMERS}`
	values.collection.Text = `{found} / {#Config.HAMMERS}`
	values.coins.Text = Format.number(State.coins)
end

function ProfileCard.opened()
	ProfileCard.refresh()
end

return ProfileCard
