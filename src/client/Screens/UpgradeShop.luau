--!strict
-- The Upgrades tab: workshop upgrades bought with coins and kept forever.
-- Each row shows what it does, its level, the next level's price and a "+"
-- to buy it. The server prices and applies them.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Shared
local Config = require(Shared.Config)
local Upgrades = require(Shared.Logic.Upgrades)
local Format = require(Shared.Logic.Format)

local Client = script.Parent.Parent
local State = require(Client.State)
local UI = require(Client.UI)
local Forge = require(Client.Forge)
local Actions = require(Client.Actions)
local Sounds = require(Client.Sounds)

local C = Forge.C

type Row = {
	level: TextLabel,
	description: TextLabel,
	cost: TextLabel,
	plus: TextButton,
	setBuy: (boolean) -> (),
}

local UpgradeShop = {}

local refs: { [string]: any } = {}
local rows: { [string]: Row } = {}
local shownLevels: { [string]: number } = {}

function UpgradeShop.build(parent: Frame)
	local panel = Forge.panel({
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, 0),
		Size = UDim2.fromScale(0.62, 1),
		Parent = parent,
	})
	local _, right = Forge.header(panel, {
		title = "Upgrades",
		icon = "⬆️",
		onBack = function()
			State.setTab("work")
		end,
	})
	refs.coins = Forge.text({
		Size = UDim2.fromScale(1, 1),
		TextXAlignment = Enum.TextXAlignment.Right,
		TextColor3 = C.goldLight,
		Text = "",
		Parent = right,
	})

	local list = UI.new("Frame", {
		Position = UDim2.fromScale(0.03, 0.135),
		Size = UDim2.fromScale(0.94, 0.845),
		BackgroundTransparency = 1,
		Parent = panel,
	}, {
		UI.new("UIListLayout", {
			SortOrder = Enum.SortOrder.LayoutOrder,
			Padding = UDim.new(0.022, 0),
		}),
	})
	for i, def in Config.UPGRADES do
		local row = Forge.card({
			Name = def.id,
			Size = UDim2.fromScale(1, 0.18),
			LayoutOrder = i,
			Parent = list,
		})
		local box = UI.new("Frame", {
			AnchorPoint = Vector2.new(0, 0.5),
			Position = UDim2.fromScale(0.02, 0.5),
			Size = UDim2.fromScale(0.76, 0.76),
			SizeConstraint = Enum.SizeConstraint.RelativeYY,
			BackgroundColor3 = C.cardDeep,
			Parent = row,
		}, { UI.cornerPx(8), UI.stroke(C.line, 1.5, 0.3) })
		Forge.icon(def.icon, {
			Position = UDim2.fromScale(0.14, 0.14),
			Size = UDim2.fromScale(0.72, 0.72),
			Parent = box,
		})
		Forge.text({
			Position = UDim2.fromScale(0.15, 0.12),
			Size = UDim2.fromScale(0.4, 0.38),
			Text = def.name,
			Parent = row,
		})
		local description = Forge.text({
			Position = UDim2.fromScale(0.15, 0.55),
			Size = UDim2.fromScale(0.44, 0.3),
			Font = Forge.Fonts.light,
			TextColor3 = C.muted,
			TextStrokeTransparency = 1,
			RichText = true,
			Text = def.description,
			Parent = row,
		})
		local level = Forge.badge({
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.64, 0.5),
			Size = UDim2.fromScale(0.1, 0.4),
			Text = "Lv. 0",
			Parent = row,
		}, C.gold)
		local cost = Forge.text({
			AnchorPoint = Vector2.new(1, 0.5),
			Position = UDim2.fromScale(0.865, 0.5),
			Size = UDim2.fromScale(0.16, 0.36),
			TextXAlignment = Enum.TextXAlignment.Right,
			TextColor3 = C.goldLight,
			Text = "",
			Parent = row,
		})
		local plus, setBuy = Forge.button(
			{
				AnchorPoint = Vector2.new(1, 0.5),
				Position = UDim2.fromScale(0.98, 0.5),
				Size = UDim2.fromScale(0.1, 0.7),
				Text = "+",
				Parent = row,
			},
			"gold",
			function()
				Actions.buyUpgrade(def.id)
			end
		)
		UI.new("UIAspectRatioConstraint", { AspectRatio = 1, Parent = plus })
		rows[def.id] =
			{ level = level, description = description, cost = cost, plus = plus, setBuy = setBuy }
	end
end

function UpgradeShop.refresh()
	if not refs.coins then
		return
	end
	local profile = State.profile
	local levels = if profile then profile.upgrades else nil
	for _, def in Config.UPGRADES do
		local row = rows[def.id]
		local level = Upgrades.level(levels, def.id)
		local cost = Upgrades.cost(def.id, level)
		local bonus = math.floor(Upgrades.bonus(def.id, level) * 100 + 0.5)
		row.level.Text = if cost then `Lv. {level}` else "MAX"
		row.description.Text = if level > 0
			then `{def.description} <font color="#9BE07A">+{bonus}%</font>`
			else def.description
		row.cost.Text = if cost then `{Forge.COIN} {Format.number(cost)}` else ""
		row.plus.Text = if cost then "+" else "✓"
		row.setBuy(cost ~= nil and State.coins >= cost)
		-- a level just bought: pop the badge (not when the profile first loads)
		if profile then
			local before = shownLevels[def.id]
			if before and level > before then
				UI.pop(row.level, 1.35)
				Sounds.play("reward", 1.1 + 0.02 * level)
			end
			shownLevels[def.id] = level
		end
	end
	refs.coins.Text = `{Forge.COIN} {Format.number(State.coins)}`
end

function UpgradeShop.opened()
	UpgradeShop.refresh()
end

return UpgradeShop
