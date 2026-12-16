--!strict
-- The shop's things in 3D (Shared.ShopAsset, tools/shop/models.py): each
-- potion kind's own bottle (tools/shop/potions.py), and the Starter Pack's
-- crate and the Forger's Bundle's chest with their potions standing in
-- them, each shown live in a ViewportFrame like the material cubes and the
-- hammer previews. Server.Systems.ShopMeshes
-- puts the meshes in ReplicatedStorage.ShopMeshes; until every one of them
-- is in, or if they never come, the flat drawings stay.
--
-- tools/shop/preview.py draws the same views offline (the same light,
-- colours, view directions and framing); keep the two in step.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared.Config)
local ShopAsset = require(Shared.ShopAsset)

local Motion = require(script.Parent.Motion)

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
local MARGIN = 1.08
-- A potion's view reaches this far past its box (a drawn flask filled its
-- box; the framed model, with room round its corners, would look small).
local POTION_ZOOM = 1.3
-- Which kind a potion icon shows (ShopModels.setKind), else its accent
-- colour's kind.
local KIND_ATTRIBUTE = "PotionKind"

local function colourKey(c: Color3): number
	return math.round(c.R * 255) * 65536 + math.round(c.G * 255) * 256 + math.round(c.B * 255)
end

-- Each kind's colour -> the kind (every kind's colour is its own).
local kindByColour: { [number]: string } = {}
for _, def in Config.POTION_KINDS do
	kindByColour[colourKey(Color3.fromHex(def.color))] = def.id
end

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

-- A copy of kind `kind`'s potion standing on its foot at `at`, `scale`
-- times its size (the glass after the body, so the body shows through).
local function potion(
	folder: Folder,
	into: Instance,
	kind: string,
	at: CFrame,
	scale: number
): Model
	local model = Instance.new("Model")
	model.Name = "Potion"
	for _, name in ShopAsset.kinds[kind].parts do
		local part = (folder:FindFirstChild(name) :: MeshPart):Clone()
		part.Size *= scale
		part.CFrame = at * CFrame.new(part.Position * scale) * part.CFrame.Rotation
		part.Parent = model
	end
	model.Parent = into
	return model
end

-- The kind a potion icon shows: the one set on it, else the one whose
-- colour its accent is, else none yet.
local function kindOf(box: GuiObject): string?
	local kind = box:GetAttribute(KIND_ATTRIBUTE)
	if typeof(kind) == "string" and ShopAsset.kinds[kind] then
		return kind
	end
	local accent = box:GetAttribute("IconAccent")
	if typeof(accent) == "Color3" then
		return kindByColour[colourKey(accent)]
	end
	return nil
end

-- Says which kind's bottle the potion icon `box` shows.
function ShopModels.setKind(box: GuiObject, kind: string)
	box:SetAttribute(KIND_ATTRIBUTE, kind)
end

-- Turns a flat potion (a Forge.icon box drawing "potion") into its kind's
-- 3D bottle once the meshes are in, and into another kind's whenever its
-- kind (ShopModels.setKind) or its accent colour (Forge.recolorIcon)
-- changes. Until it has a kind the drawing stays.
function ShopModels.potion(box: Frame, kind: string?)
	if kind then
		ShopModels.setKind(box, kind)
	end
	whenReady(function(folder: Folder)
		if not box.Parent or box:FindFirstChild("Model3D") then
			return
		end
		local view, camera = viewport(box, 1, POTION_ZOOM)
		local shown: string? = nil
		local model: Model? = nil
		-- the drawing (and any drawn again later) hides while a bottle shows
		local function glyph(child: Instance)
			if child.Name == "Glyph" and child:IsA("GuiObject") then
				child.Visible = shown == nil
			end
		end
		local function update()
			local now = kindOf(box)
			if now == shown then
				return
			end
			shown = now
			if model then
				model:Destroy()
				model = nil
			end
			if now then
				local bounds = ShopAsset.kinds[now]
				ShopModels.frame(camera, bounds.min, bounds.max, POTION_VIEW, 1)
				local made = potion(folder, view, now, CFrame.identity, 1)
				-- it turns about its own upright (ShopModels.twirl)
				local middle = (bounds.min + bounds.max) / 2
				made.WorldPivot = CFrame.new(middle.X, 0, middle.Z)
				model = made
			end
			for _, child in box:GetChildren() do
				glyph(child)
			end
		end
		box:GetAttributeChangedSignal(KIND_ATTRIBUTE):Connect(update)
		box:GetAttributeChangedSignal("IconAccent"):Connect(update)
		box.ChildAdded:Connect(glyph)
		update()
		view.Parent = box
	end)
end

-- The potion icon `box` turns its bottle once round, easing in and out
-- (under the mouse); nothing while it still shows the drawing.
function ShopModels.twirl(box: GuiObject)
	local view = box:FindFirstChild("Model3D")
	local found = if view then view:FindFirstChild("Potion") else nil
	if not (view and found and found:IsA("Model")) then
		return
	end
	local model: Model = found
	local rest = model.WorldPivot
	Motion.spin(view, function(angle: number)
		if model.Parent then
			model:PivotTo(rest * CFrame.Angles(0, angle, 0))
		end
	end)
end

-- The potion icon `box` tips its bottle over as if poured out and rights
-- it again (a potion being drunk): over to `degrees` quickly, a moment
-- held there with a little shake, back upright easing in. False while it
-- still shows the drawing (nothing tips).
local TIP_TIME = 0.8
function ShopModels.tip(box: GuiObject, degrees: number?): boolean
	local view = box:FindFirstChild("Model3D")
	local found = if view then view:FindFirstChild("Potion") else nil
	local kind = kindOf(box)
	local bounds = if kind then ShopAsset.kinds[kind] else nil
	if not (view and found and found:IsA("Model") and bounds) then
		return false
	end
	local model: Model = found
	local rest = model.WorldPivot
	-- it turns about its middle, so it stays in its box
	local lift = CFrame.new(0, (bounds.min.Y + bounds.max.Y) / 2 - rest.Position.Y, 0)
	local over = math.rad(degrees or 48)
	Motion.over(view, TIP_TIME, function(t: number)
		if not model.Parent then
			return
		end
		local amount: number
		if t < 0.3 then
			amount = 1 - (1 - t / 0.3) ^ 3
		elseif t < 0.55 then
			amount = 1 + 0.06 * math.sin((t - 0.3) / 0.25 * math.pi * 3)
		else
			local u = (t - 0.55) / 0.45
			amount = 1 - (if u < 0.5 then 2 * u * u else 1 - (-2 * u + 2) ^ 2 / 2)
		end
		if t >= 1 then
			amount = 0
		end
		model:PivotTo(rest * lift * CFrame.Angles(0, 0, over * amount) * lift:Inverse())
	end)
	return true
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
			if ShopAsset.kinds[p.kind] then
				local turn = p.turn * (math.pi / 180)
				local at = CFrame.new(p.at) * CFrame.fromEulerAnglesXYZ(turn.X, turn.Y, turn.Z)
				potion(folder, view, p.kind, at, p.scale)
			end
		end
		view.Parent = box
		if flat then
			flat.Visible = false
		end
	end)
end

return ShopModels
