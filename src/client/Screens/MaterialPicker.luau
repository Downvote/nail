--!strict
-- The Materials tab: pick which material runs start on. Every material you
-- have reached in a run can be picked; the rest stay locked. The server
-- checks the choice again.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Shared
local Config = require(Shared.Config)

local Client = script.Parent.Parent
local State = require(Client.State)
local UI = require(Client.UI)
local Forge = require(Client.Forge)
local Actions = require(Client.Actions)
local Sounds = require(Client.Sounds)

local C = Forge.C

type Cell = { card: Frame, icon: ViewportFrame, lock: Frame, name: TextLabel, current: TextLabel }

local MaterialPicker = {}

local refs: { [string]: any } = {}
local cells: { Cell } = {}
local picked = 1

local function reached(): number
	local profile = State.profile
	return if profile then math.clamp(profile.bestMaterial, 1, #Config.MATERIALS) else 1
end

function MaterialPicker.build(parent: Frame)
	local panel = Forge.panel({
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, 0),
		Size = UDim2.fromScale(0.72, 1),
		Parent = parent,
	})
	local _, right = Forge.header(panel, {
		title = "Select Material",
		icon = "material",
		onBack = function()
			State.setTab("work")
		end,
	})
	refs.best = Forge.text({
		Size = UDim2.fromScale(1, 1),
		TextXAlignment = Enum.TextXAlignment.Right,
		FontFace = Forge.Fonts.body,
		TextColor3 = C.muted,
		Text = "",
		Parent = right,
	})

	-- Two rows of five. The grid never scrolls, so scale cells are safe here.
	local grid = UI.new("Frame", {
		Position = UDim2.fromScale(0.03, 0.135),
		Size = UDim2.fromScale(0.94, 0.52),
		BackgroundTransparency = 1,
		Parent = panel,
	}, {
		UI.new("UIGridLayout", {
			CellSize = UDim2.fromScale(0.184, 0.47),
			CellPadding = UDim2.fromScale(0.02, 0.04),
			SortOrder = Enum.SortOrder.LayoutOrder,
			HorizontalAlignment = Enum.HorizontalAlignment.Center,
		}),
	})
	for i, material in Config.MATERIALS do
		local card = Forge.card({ Name = material.id, LayoutOrder = i, Parent = grid })
		local icon = Forge.materialIcon(material, {
			AnchorPoint = Vector2.new(0.5, 0),
			Position = UDim2.fromScale(0.5, 0.05),
			Size = UDim2.fromScale(0.84, 0.52),
			Parent = card,
		})
		local lock = Forge.icon("lock", {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.31),
			Size = UDim2.fromScale(0.36, 0.22),
			Visible = false,
			ZIndex = 2,
			Color = C.cream,
			Accent = C.muted,
			Parent = card,
		})
		local name = Forge.text({
			Position = UDim2.fromScale(0.05, 0.6),
			Size = UDim2.fromScale(0.9, 0.17),
			TextXAlignment = Enum.TextXAlignment.Center,
			Text = material.name,
			Parent = card,
		})
		local difficulty, color = Forge.difficulty(material)
		Forge.text({
			Position = UDim2.fromScale(0.05, 0.78),
			Size = UDim2.fromScale(0.9, 0.13),
			TextXAlignment = Enum.TextXAlignment.Center,
			FontFace = Forge.Fonts.body,
			TextColor3 = color,
			Text = difficulty,
			Parent = card,
		})
		-- the material runs start on now
		local current = Forge.badge({
			AnchorPoint = Vector2.new(1, 0),
			Position = UDim2.fromScale(0.97, 0.03),
			Size = UDim2.fromScale(0.3, 0.13),
			Text = "",
			Visible = false,
			Parent = card,
		}, C.green)
		Forge.icon("check", {
			Size = UDim2.fromScale(1, 1),
			ZIndex = current.ZIndex + 1,
			Color = C.green,
			Parent = current,
		})
		local hit = UI.new("TextButton", {
			Size = UDim2.fromScale(1, 1),
			BackgroundTransparency = 1,
			Text = "",
			ZIndex = 2,
			Parent = card,
		}) :: TextButton
		hit.Activated:Connect(function()
			if picked ~= i then
				picked = i
				Sounds.play("click", 1.5)
				MaterialPicker.refresh()
			end
		end)
		cells[i] = { card = card, icon = icon, lock = lock, name = name, current = current }
	end

	-- About the picked material
	local about = Forge.card({
		Position = UDim2.fromScale(0.03, 0.685),
		Size = UDim2.fromScale(0.94, 0.19),
		Parent = panel,
	})
	refs.aboutName = Forge.text({
		Position = UDim2.fromScale(0.03, 0.08),
		Size = UDim2.fromScale(0.45, 0.32),
		TextColor3 = C.goldLight,
		Text = "",
		Parent = about,
	})
	refs.aboutStats = Forge.text({
		Position = UDim2.fromScale(0.45, 0.12),
		Size = UDim2.fromScale(0.52, 0.24),
		TextXAlignment = Enum.TextXAlignment.Right,
		FontFace = Forge.Fonts.body,
		TextColor3 = C.muted,
		TextStrokeTransparency = 1,
		Text = "",
		Parent = about,
	})
	refs.aboutText = Forge.text({
		Position = UDim2.fromScale(0.03, 0.46),
		Size = UDim2.fromScale(0.94, 0.42),
		FontFace = Forge.Fonts.light,
		TextStrokeTransparency = 1,
		TextWrapped = true,
		TextYAlignment = Enum.TextYAlignment.Top,
		Text = "",
		Parent = about,
	})
	UI.textLimit(20, 8).Parent = refs.aboutText

	local button, setEnabled = Forge.button(
		{
			AnchorPoint = Vector2.new(0.5, 0),
			Position = UDim2.fromScale(0.5, 0.895),
			Size = UDim2.fromScale(0.36, 0.08),
			Text = "Select",
			Parent = panel,
		},
		"gold",
		function()
			Actions.selectMaterial(picked)
		end
	)
	refs.select = button
	refs.setSelect = setEnabled
end

function MaterialPicker.refresh()
	local profile = State.profile
	if not profile or not refs.select then
		return
	end
	local top = reached()
	for i, cell in cells do
		local locked = i > top
		cell.lock.Visible = locked
		cell.icon.ImageColor3 = if locked then Color3.fromRGB(70, 60, 52) else Color3.new(1, 1, 1)
		cell.name.TextColor3 = if locked then C.dim else C.cream
		cell.current.Visible = i == profile.startMaterial
		Forge.select(cell.card, i == picked)
	end

	local material = Config.MATERIALS[picked]
	refs.best.Text = `Best: {Config.MATERIALS[top].name}`
	refs.aboutName.Text = material.name
	refs.aboutStats.Text =
		`Hardness {string.format("%g", material.hardness)}  ·  {material.coinsPerMm} coins/mm  ·  {#material.milestones} chests`
	refs.aboutText.Text = material.description
	if picked > top then
		refs.select.Text = "Reach it in a run"
		Forge.buttonIcon(refs.select, "lock")
		refs.setSelect(false)
	elseif picked == profile.startMaterial then
		refs.select.Text = "Selected"
		Forge.buttonIcon(refs.select, "check")
		refs.setSelect(false)
	else
		refs.select.Text = "Select"
		Forge.buttonIcon(refs.select, nil)
		refs.setSelect(true)
	end
end

-- Opening the tab shows the material runs start on now.
function MaterialPicker.opened()
	local profile = State.profile
	picked = if profile then math.clamp(profile.startMaterial, 1, #Config.MATERIALS) else 1
	MaterialPicker.refresh()
end

return MaterialPicker
