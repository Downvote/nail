--!strict
-- The shop's things in 3D (Shared.ShopAsset, tools/shop/models.py): the
-- potion, and the Starter Pack's crate and the Forger's Bundle's chest with
-- their potions standing in them, each shown live in a ViewportFrame like
-- the material cubes and the hammer previews. Server.Systems.ShopMeshes
-- puts the meshes in ReplicatedStorage.ShopMeshes; until every one of them
-- is in, or if they never come, the flat drawings stay.
--
-- tools/shop/preview.py draws the same views offline (the same light,
-- colours, view directions and framing); keep the two in step.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared.Config)
local ShopAsset = require(Shared.ShopAsset)

local ShopModels = {}

export type Pack = "StarterPack" | "ForgerBundle"

local FOLDER = "ShopMeshes"
local ERROR_ATTRIBUTE = "ShopMeshesError"
local FOV = 30
-- lit from the upper left, in front
local AMBIENT = Color3.fromRGB(150, 140, 134)
local LIGHT_COLOR = Color3.fromRGB(255, 243, 226)
local LIGHT_DIRECTION = Vector3.new(0.55, -1, -0.7)
-- from where each is seen (toward its middle)
local POTION_VIEW = Vector3.new(0, 0.3, 1)
local PACK_VIEW = Vector3.new(-0.32, 0.62, 1)
-- the glass last, so the liquid shows through it
local POTION_PARTS = { "PotionLiquid", "PotionCork", "PotionGlass", "PotionShine" }
local LIQUID = "PotionLiquid"
local MARGIN = 1.08
-- A potion's view reaches this far past its box (a drawn flask filled its
-- box; the framed model, with room round its corners, would look small).
local POTION_ZOOM = 1.3

-- The meshes' folder once every part is in it.
local function meshes(): Folder?
	local folder = ReplicatedStorage:FindFirstChild(FOLDER)
	if not folder or not folder:IsA("Folder") then
		return nil
	end
	for _, spec in ShopAsset.parts do
		if not folder:FindFirstChild(spec.name) then
			return nil
		end
	end
	return folder
end

-- Icons asked for before the meshes were in, shown once they are.
local waiting: { (Folder) -> () } = {}

local function flush()
	local folder = meshes()
	if not folder or #waiting == 0 then
		return
	end
	local jobs = waiting
	waiting = {}
	for _, job in jobs do
		task.spawn(job, folder)
	end
end

local function whenReady(job: (Folder) -> ())
	local folder = meshes()
	if folder then
		job(folder)
	elseif ReplicatedStorage:GetAttribute(ERROR_ATTRIBUTE) == nil then
		table.insert(waiting, job)
	end
end

local function watch(folder: Instance)
	folder.ChildAdded:Connect(flush)
	flush()
end

ReplicatedStorage.ChildAdded:Connect(function(child)
	if child.Name == FOLDER then
		watch(child)
	end
end)
ReplicatedStorage:GetAttributeChangedSignal(ERROR_ATTRIBUTE):Connect(function()
	-- they won't come: the flat drawings stay
	table.clear(waiting)
end)
do
	local folder = ReplicatedStorage:FindFirstChild(FOLDER)
	if folder then
		watch(folder)
	end
end

-- Points `camera` along -`toward` at the box lo..hi, close enough that the
-- box fills a frame of `aspect` (width / height).
function ShopModels.frame(camera: Camera, lo: Vector3, hi: Vector3, toward: Vector3, aspect: number)
	local look = -toward.Unit
	local right = look:Cross(Vector3.yAxis).Unit
	local up = right:Cross(look)
	local centre = (lo + hi) / 2
	local halfW, halfH, deep = 0, 0, 0
	for _, x in { lo.X, hi.X } do
		for _, y in { lo.Y, hi.Y } do
			for _, z in { lo.Z, hi.Z } do
				local corner = Vector3.new(x, y, z) - centre
				halfW = math.max(halfW, math.abs(corner:Dot(right)))
				halfH = math.max(halfH, math.abs(corner:Dot(up)))
				deep = math.max(deep, math.abs(corner:Dot(look)))
			end
		end
	end
	local tanHalf = math.tan(math.rad(FOV / 2))
	local distance = math.max(halfH / tanHalf, halfW / (tanHalf * math.max(aspect, 0.1))) * MARGIN
		+ deep
	camera.FieldOfView = FOV
	camera.CFrame = CFrame.lookAt(centre - look * distance, centre)
end

-- An empty ViewportFrame of `aspect` filling the middle of `box`, `zoom`
-- times its size.
local function viewport(box: GuiObject, aspect: number, zoom: number): (ViewportFrame, Camera)
	local view = Instance.new("ViewportFrame")
	view.Name = "Model3D"
	view.BackgroundTransparency = 1
	view.AnchorPoint = Vector2.new(0.5, 0.5)
	view.Position = UDim2.fromScale(0.5, 0.5)
	view.Size = UDim2.fromScale(zoom, zoom)
	view.ZIndex = box.ZIndex
	view.Ambient = AMBIENT
	view.LightColor = LIGHT_COLOR
	view.LightDirection = LIGHT_DIRECTION
	local camera = Instance.new("Camera")
	camera.Parent = view
	view.CurrentCamera = camera
	local ratio = Instance.new("UIAspectRatioConstraint")
	ratio.AspectRatio = aspect
	ratio.Parent = view
	return view, camera
end

-- A copy of the potion standing on its foot at `at`, `scale` times its
-- size, its liquid `liquid`. Returns the liquid.
local function potion(
	folder: Folder,
	into: Instance,
	at: CFrame,
	scale: number,
	liquid: Color3
): MeshPart
	local model = Instance.new("Model")
	model.Name = "Potion"
	local liquidPart: MeshPart? = nil
	for _, name in POTION_PARTS do
		local part = (folder:FindFirstChild(name) :: MeshPart):Clone()
		part.Size *= scale
		part.CFrame = at * CFrame.new(part.Position * scale) * part.CFrame.Rotation
		if name == LIQUID then
			part.Color = liquid
			liquidPart = part
		end
		part.Parent = model
	end
	model.Parent = into
	return liquidPart :: MeshPart
end

local function kindColor(kind: string): Color3
	local def = Config.POTION_KIND_BY_ID[kind]
	return if def then Color3.fromHex(def.color) else Color3.new(1, 1, 1)
end

-- Turns a flat potion (a Forge.icon box drawing "potion") into the 3D
-- potion once the meshes are in: its liquid follows the box's accent
-- colour, so Forge.recolorIcon tints it as it did the drawing.
function ShopModels.potion(box: Frame)
	whenReady(function(folder: Folder)
		if not box.Parent or box:FindFirstChild("Model3D") then
			return
		end
		local view, camera = viewport(box, 1, POTION_ZOOM)
		local bounds = ShopAsset.views.Potion
		ShopModels.frame(camera, bounds.min, bounds.max, POTION_VIEW, 1)
		local accent = box:GetAttribute("IconAccent")
		local liquid = potion(
			folder,
			view,
			CFrame.identity,
			1,
			if typeof(accent) == "Color3" then accent else Color3.new(1, 1, 1)
		)
		box:GetAttributeChangedSignal("IconAccent"):Connect(function()
			local now = box:GetAttribute("IconAccent")
			if typeof(now) == "Color3" then
				liquid.Color = now
			end
		end)
		-- the drawing (and any drawn again later) stays hidden under it
		local function hide(child: Instance)
			if child.Name == "Glyph" and child:IsA("GuiObject") then
				child.Visible = false
			end
		end
		for _, child in box:GetChildren() do
			hide(child)
		end
		box.ChildAdded:Connect(hide)
		view.Parent = box
	end)
end

-- Shows pack `which` (its crate or chest with its potions) in `box`, held
-- to `aspect` (width / height), once the meshes are in; `flat` (the
-- drawing that stands in for it until then) is hidden then.
function ShopModels.pack(box: GuiObject, which: Pack, aspect: number, flat: GuiObject?)
	whenReady(function(folder: Folder)
		if not box.Parent or box:FindFirstChild("Model3D") then
			return
		end
		local view, camera = viewport(box, aspect, 1)
		local bounds = ShopAsset.views[which]
		ShopModels.frame(camera, bounds.min, bounds.max, PACK_VIEW, aspect)
		local base = (folder:FindFirstChild(which) :: MeshPart):Clone()
		base.Parent = view
		for _, p in ShopAsset.potions[which] do
			local turn = p.turn * (math.pi / 180)
			local at = CFrame.new(p.at) * CFrame.fromEulerAnglesXYZ(turn.X, turn.Y, turn.Z)
			potion(folder, view, at, p.scale, kindColor(p.kind))
		end
		view.Parent = box
		if flat then
			flat.Visible = false
		end
	end)
end

return ShopModels
