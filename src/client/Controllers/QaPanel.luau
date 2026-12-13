--!strict
-- The QA panel: buttons for the QA commands (Server.Systems.Cheats), so a
-- boss can be summoned without the chat. Shown only to players the server
-- marks with the QA attribute (everyone in Studio, allowlisted UserIds in a
-- live server); the server checks again on every request, so the panel
-- itself grants nothing.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Net = require(ReplicatedStorage.Shared.Net)
local UI = require(script.Parent.Parent.UI)

local QaPanel = {}

local built = false

local function send(command: string, arg: string?)
	Net.event("Cheat"):FireServer(command, arg or "")
end

local function build()
	if built then
		return
	end
	built = true
	local screen = UI.screen("QaPanel", 60)

	local panel = UI.new("Frame", {
		Name = "Panel",
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, 8, 0.45, 0),
		Size = UDim2.fromScale(0.2, 0.52),
		BackgroundColor3 = UI.Colors.panel,
		BackgroundTransparency = 0.08,
		Visible = false,
		Parent = screen,
	}) :: Frame
	UI.cornerPx(12).Parent = panel
	UI.stroke(UI.Colors.gold, 2, 0.3).Parent = panel
	UI.padding(0.04).Parent = panel
	UI.new("UISizeConstraint", {
		MinSize = Vector2.new(200, 260),
		MaxSize = Vector2.new(320, 420),
		Parent = panel,
	})
	UI.new("UIListLayout", {
		SortOrder = Enum.SortOrder.LayoutOrder,
		Padding = UDim.new(0.02, 0),
		Parent = panel,
	})

	local function heading(text: string, order: number)
		local label = UI.label({
			Text = text,
			LayoutOrder = order,
			Size = UDim2.fromScale(1, 0.08),
			TextColor3 = UI.Colors.gold,
			TextXAlignment = Enum.TextXAlignment.Left,
			FontFace = UI.Fonts.title,
			Parent = panel,
		})
		UI.textLimit(20).Parent = label
	end

	-- (no boss buttons while bosses are switched off: Config.BOSSES_ENABLED)
	if Config.BOSSES_ENABLED then
		heading("Summon a boss", 1)
	end
	local grid = UI.new("Frame", {
		LayoutOrder = 2,
		Size = UDim2.fromScale(1, 0.5),
		BackgroundTransparency = 1,
		Visible = Config.BOSSES_ENABLED,
		Parent = panel,
	})
	UI.new("UIGridLayout", {
		CellSize = UDim2.fromScale(0.48, 0.3),
		CellPadding = UDim2.fromScale(0.04, 0.04),
		SortOrder = Enum.SortOrder.LayoutOrder,
		Parent = grid,
	})
	for i, boss in Config.BOSSES do
		local button = UI.button({
			Text = boss.name,
			LayoutOrder = i,
			BackgroundColor3 = UI.hex(boss.color),
			Parent = grid,
		}, function()
			send("boss", boss.id)
			panel.Visible = false
		end)
		UI.textLimit(16).Parent = button
	end

	heading("Give", 3)
	local row = UI.new("Frame", {
		LayoutOrder = 4,
		Size = UDim2.fromScale(1, 0.14),
		BackgroundTransparency = 1,
		Parent = panel,
	})
	UI.new("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		Padding = UDim.new(0.04, 0),
		Parent = row,
	})
	local coins = UI.button({
		Text = "+10,000 coins",
		Size = UDim2.fromScale(0.22, 1),
		BackgroundColor3 = UI.Colors.orange,
		Parent = row,
	}, function()
		send("coins", "10000")
	end)
	UI.textLimit(16).Parent = coins
	local hammers = UI.button({
		Text = "Every hammer",
		Size = UDim2.fromScale(0.22, 1),
		BackgroundColor3 = UI.Colors.blue,
		Parent = row,
	}, function()
		send("hammers")
	end)
	UI.textLimit(16).Parent = hammers
	local stash = UI.button({
		Text = "+20 materials",
		Size = UDim2.fromScale(0.22, 1),
		BackgroundColor3 = UI.Colors.green,
		Parent = row,
	}, function()
		send("materials", "20")
	end)
	UI.textLimit(16).Parent = stash
	local mutated = UI.button({
		Text = "+mutated",
		Size = UDim2.fromScale(0.22, 1),
		BackgroundColor3 = UI.Colors.orange,
		Parent = row,
	}, function()
		send("mutated", "2")
	end)
	UI.textLimit(16).Parent = mutated

	local toggle = UI.button({
		Name = "Toggle",
		Text = "QA",
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, 8, 0.12, 0),
		Size = UDim2.fromScale(0.05, 0.05),
		BackgroundColor3 = UI.Colors.panelLight,
		Parent = screen,
	}, function()
		UI.show(panel, not panel.Visible)
	end)
	UI.new("UIAspectRatioConstraint", { AspectRatio = 1.6, Parent = toggle })
	UI.new("UISizeConstraint", { MinSize = Vector2.new(44, 28), Parent = toggle })
	UI.textLimit(18).Parent = toggle
end

function QaPanel.start()
	local player = Players.LocalPlayer
	local function check()
		if player:GetAttribute("QA") == true then
			build()
		end
	end
	player:GetAttributeChangedSignal("QA"):Connect(check)
	check()
end

return QaPanel
