--!strict
-- A sandbox item or a material as a small 3D picture: a material's cube
-- (Screens.Kit's), an item's own model (Shared.SandboxModels) seen from
-- its front, a little to the right and above.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Shared
local Items = require(Shared.SandboxItems)
local Models = require(Shared.SandboxModels)
local Plot = require(Shared.Logic.Plot)
local Client = script.Parent
local UI = require(Client.UI)
local Kit = require(Client.Screens.Kit)

local ItemIcon = {}

local FOV = 24
-- which way the camera looks: from the front right, down
local VIEW = CFrame.lookAlong(Vector3.zero, Vector3.new(-0.62, -0.5, 1).Unit)

-- Puts the camera where the box fills the picture.
local function frame(camera: Camera, middle: CFrame, size: Vector3, aspect: number)
	local right, up, look = VIEW.RightVector, VIEW.UpVector, VIEW.LookVector
	local wide, tall, near = 0, 0, 0
	for x = -0.5, 0.5 do
		for y = -0.5, 0.5 do
			for z = -0.5, 0.5 do
				local corner = middle:VectorToWorldSpace(size * Vector3.new(x, y, z))
				wide = math.max(wide, math.abs(corner:Dot(right)))
				tall = math.max(tall, math.abs(corner:Dot(up)))
				near = math.max(near, -corner:Dot(look))
			end
		end
	end
	local tan = math.tan(math.rad(FOV / 2))
	local far = math.max(tall / tan, wide / (tan * math.max(aspect, 0.1))) * 1.08 + near
	camera.FieldOfView = FOV
	camera.CFrame = VIEW + (middle.Position - look * far)
end

local function showItem(holder: Frame, id: string, aspect: number)
	local viewport = Instance.new("ViewportFrame")
	viewport.Name = "Item"
	viewport.BackgroundTransparency = 1
	viewport.Ambient = Color3.fromRGB(168, 158, 154)
	viewport.LightColor = Color3.fromRGB(255, 243, 226)
	viewport.LightDirection = Vector3.new(-0.5, -1, 0.75)
	viewport.AnchorPoint = Vector2.new(0.5, 0.5)
	viewport.Position = UDim2.fromScale(0.5, 0.5)
	viewport.Size = UDim2.fromScale(1, 1)
	viewport.ZIndex = holder.ZIndex
	local model = Models.build(id, Plot.fresh(id, 0))
	model.Parent = viewport
	local camera = Instance.new("Camera")
	local middle, size = model:GetBoundingBox()
	frame(camera, middle, size, aspect)
	camera.Parent = viewport
	viewport.CurrentCamera = camera
	UI.new("UIAspectRatioConstraint", { AspectRatio = aspect, Parent = viewport })
	viewport.Parent = holder
end

-- Shows `id` in `holder` (nothing for nil or ""), unless it already does.
-- `aspect`: the holder's width over its height.
function ItemIcon.show(holder: Frame, id: string?, aspect: number)
	local item = if id then Items.get(id) else nil
	if not item then
		if holder:GetAttribute("Item") then
			holder:SetAttribute("Item", nil)
			holder:ClearAllChildren()
		end
		Kit.slab(holder, if id ~= "" then id else nil, aspect)
		return
	end
	if holder:GetAttribute("Item") == id then
		return
	end
	holder:SetAttribute("Item", id)
	holder:SetAttribute("Slab", nil)
	holder:ClearAllChildren()
	showItem(holder, item.id, aspect)
end

return ItemIcon
