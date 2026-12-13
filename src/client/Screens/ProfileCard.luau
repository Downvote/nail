--!strict
-- The Profile tab, after its reference: one glowing card with the title and
-- a gold rule, your avatar in a gold ring with your names by it, and six
-- tiles of your record at the bench. Placed in the reference's pixels
-- (Forge.box on the 1672 x 941 screen).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Shared
local Format = require(Shared.Logic.Format)
local Materials = require(Shared.Logic.Materials)
local Hammers = require(Shared.Logic.Hammers)
local Parts = require(Shared.Logic.Parts)

local Client = script.Parent.Parent
local State = require(Client.State)
local UI = require(Client.UI)
local Forge = require(Client.Forge)

local SCREEN = Forge.SCREEN
local CARD = Forge.rect(423, 75, 1248, 768)

-- the six tiles: what each shows and its icon, two to a row
type Stat = { key: string, icon: string, label: string, color: Color3? }
local STATS: { Stat } = {
	{ key = "depth", icon = "arrowDown", label = "Total Depth" },
	{ key = "nails", icon = "starBig", label = "Nails Driven" },
	{ key = "rarest", icon = "sparkleGold", label = "Rarest Find" },
	{ key = "hammer", icon = "hammerGold", label = "Hammer Rarity" },
	{ key = "collection", icon = "chestGold", label = "Collection" },
	{ key = "held", icon = "cubes", label = "Materials Held", color = Forge.ICON_GOLD },
}
local COLUMNS = { 453, 847 }
local TILE_W = 375
local ROWS = { 390, 509, 630 }
local TILE_H = 104

-- the card's rim: near white along the top and bottom, orange down the
-- sides, with a strong orange light inside it
local CARD_LOOK: Forge.PanelLook = {
	rim = ColorSequence.new({
		ColorSequenceKeypoint.new(0, Color3.fromHex("#FFFEF2")),
		ColorSequenceKeypoint.new(0.03, Color3.fromHex("#FFD9A0")),
		ColorSequenceKeypoint.new(0.1, Color3.fromHex("#F78939")),
		ColorSequenceKeypoint.new(0.9, Color3.fromHex("#F48437")),
		ColorSequenceKeypoint.new(0.97, Color3.fromHex("#FFE9A0")),
		ColorSequenceKeypoint.new(1, Color3.fromHex("#FFFFD6")),
	}),
	rimWidth = 4.5,
	inner = 0.9,
	top = Color3.fromHex("#33201C"),
	bottom = Color3.fromHex("#2C1A17"),
}
local TILE_LOOK: Forge.PanelLook = {
	rim = Forge.RIM_HOT,
	rimWidth = 2.5,
	inner = 0.55,
	top = Color3.fromHex("#311D1A"),
	bottom = Color3.fromHex("#2A1816"),
}

local ProfileCard = {}

local values: { [string]: TextLabel } = {}

local function tile(card: Frame, index: number, stat: Stat)
	local x0 = COLUMNS[(index - 1) % 2 + 1]
	local y0 = ROWS[(index - 1) // 2 + 1]
	local box = Forge.rect(x0, y0, x0 + TILE_W, y0 + TILE_H)
	local frame = Forge.goldPanel(
		Forge.box(CARD, box.x0, box.y0, box.x1, box.y1, {
			Name = stat.key,
			Parent = card,
		}),
		16,
		TILE_LOOK
	)
	Forge.refIcon(
		stat.icon,
		box,
		x0 + 25,
		y0 + 18,
		x0 + 93,
		y0 + 86,
		{ Color = stat.color, Parent = frame }
	)
	UI.new(
		"Frame",
		Forge.box(box, x0 + 111, y0 + 15, x0 + 113, y0 + 89, {
			Name = "Divider",
			BackgroundColor3 = Color3.fromHex("#8C5A30"),
			BorderSizePixel = 0,
			Parent = frame,
		})
	)
	Forge.label(
		Forge.box(box, x0 + 131, y0 + 9, x0 + 362, y0 + 41, {
			Name = "Label",
			TextColor3 = Color3.fromHex("#F6ECDF"),
			Text = stat.label,
			Parent = frame,
		}),
		1
	)
	values[stat.key] = Forge.title(
		Forge.box(box, x0 + 130, y0 + 37, x0 + 362, y0 + 90, {
			Name = "Value",
			Text = "-",
			Parent = frame,
		}),
		1.5,
		2
	)
end

function ProfileCard.build(parent: Frame)
	local player = Players.LocalPlayer
	local card = Forge.goldPanel(
		Forge.box(SCREEN, CARD.x0, CARD.y0, CARD.x1, CARD.y1, {
			Name = "Profile",
			Parent = parent,
		}),
		34,
		CARD_LOOK
	)

	-- the title, a person and "Profile", over the gold rule
	Forge.refIcon("badgeProfile", CARD, 478, 98, 544, 164, { Parent = card })
	Forge.title(
		Forge.box(CARD, 561, 96, 800, 166, {
			Text = "Profile",
			Parent = card,
		}),
		2.5,
		3
	)
	Forge.rule(card, CARD, 462, 1210, 178.5, 835, { icon = 36.5, gap = 36, thick = 4 })

	-- the avatar in a gold ring in a burst of warm light, the names by it
	Forge.glow(
		UI.new(
			"Frame",
			Forge.box(CARD, 588, 165, 838, 415, {
				Name = "Glow",
				BackgroundTransparency = 1,
				Parent = card,
			})
		) :: Frame,
		Color3.fromHex("#F7A12C")
	)
	local ring = UI.new(
		"Frame",
		Forge.box(CARD, 631, 208, 795, 372, {
			Name = "Ring",
			BackgroundColor3 = Color3.new(1, 1, 1),
			BorderSizePixel = 0,
			Parent = card,
		}),
		{ UI.corner(1) }
	) :: Frame
	UI.new("UIGradient", {
		Color = ColorSequence.new(Color3.fromHex("#FFE27A"), Color3.fromHex("#F09A1C")),
		Rotation = 90,
		Parent = ring,
	})
	Forge.halo(ring, Color3.fromHex("#F7A12C"), 16, 0.6, 82)
	local avatar = UI.new("ImageLabel", {
		Name = "Avatar",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(146 / 164, 146 / 164),
		BackgroundColor3 = Color3.fromHex("#4E3A33"),
		BorderSizePixel = 0,
		Image = "",
		Parent = ring,
	}, { UI.corner(1) }) :: ImageLabel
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
	Forge.title(
		Forge.box(CARD, 834, 228, 1200, 298, {
			Text = player.DisplayName,
			Parent = card,
		}),
		2,
		3
	)
	Forge.label(
		Forge.box(CARD, 836, 294, 1200, 334, {
			TextColor3 = Color3.fromHex("#B9AAA8"),
			Text = `@{player.Name}`,
			Parent = card,
		}),
		0
	)

	for i, stat in STATS do
		tile(card, i, stat)
	end
end

function ProfileCard.refresh()
	local profile = State.profile
	if not profile or not values.depth then
		return
	end
	-- every material ever broken: putting it in the hammer doesn't take it out
	-- (a mutated find, "oak:gilded", counts for oak)
	local seen: { [string]: boolean } = {}
	for key in profile.found do
		seen[(string.match(key, "^[^:]+") or key)] = true
	end
	local playable = Materials.playable()
	local found = 0
	for _, material in playable do
		if seen[material.id] then
			found += 1
		end
	end
	values.depth.Text = Format.depth(profile.totalDepth)
	values.nails.Text = Format.number(profile.totalNails)
	values.rarest.Text = if profile.rarest > 0 then Format.chance(profile.rarest) else "-"
	values.hammer.Text = Hammers.template(Hammers.equipped(profile)).rarity
	values.collection.Text = `{found} / {#playable}`
	-- every material you have: the stash and the hammer's own parts
	local held = 0
	for _, count in profile.materials or {} do
		held += count
	end
	for _, slot in Parts.SLOTS do
		if Parts.valid((profile.hammer :: any)[slot]) then
			held += 1
		end
	end
	values.held.Text = Format.number(held)
end

function ProfileCard.opened()
	ProfileCard.refresh()
end

return ProfileCard
