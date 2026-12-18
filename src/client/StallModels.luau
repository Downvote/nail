--!strict
-- The market stall and the Robux Shop's packs and passes in 3D
-- (Shared.StallAsset, tools/stall/models.py), each shown live in a
-- ViewportFrame over the picture it stands in for: the awning and the
-- shelf on the Potions page; the Starter Pack's crate and the Forger's
-- Bundle's chest, with the shop's own bottles standing in them
-- (Client.ShopModels), and the four passes in the Robux Shop.
-- Server.Systems.StallMeshes puts the meshes in ReplicatedStorage.StallMeshes;
-- until every one of them is in, or if they never come, the pictures stay.
--
-- Each thing is seen from its stored camera (StallAsset.views), which
-- tools/stall/models.py fitted to its picture's box on the page, in the
-- shop's light (tools/stall/models.py --preview draws the same).

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local ShopAsset = require(Shared.ShopAsset)
local StallAsset = require(Shared.StallAsset)

local ShopModels = require(script.Parent.ShopModels)

local StallModels = {}

local FOLDER = "StallMeshes"
local ERROR_ATTRIBUTE = "StallMeshesError"

-- The meshes' folder once every part is in it.
local function meshes(): Folder?
	local folder = ReplicatedStorage:FindFirstChild(FOLDER)
	if not folder or not folder:IsA("Folder") then
		return nil
	end
	for _, spec in StallAsset.parts do
		if not folder:FindFirstChild(spec.name) then
			return nil
		end
	end
	return folder
end

-- Things asked for before the meshes were in, shown once they are.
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
	-- they won't come: the pictures stay
	table.clear(waiting)
end)
do
	local folder = ReplicatedStorage:FindFirstChild(FOLDER)
	if folder then
		watch(folder)
	end
end

-- Whether `key` names a thing there is a model of.
function StallModels.has(key: string): boolean
	return StallAsset.views[key] ~= nil
end

-- Shows thing `key` (a StallAsset view: StallAwning, StallShelf,
-- PackStarter, PackBundle, PassVip, PassMoney, PassBrew, PassStock) filling
-- `box`, which is its picture's box, once its meshes are in, a pack once
-- the shop's bottles are in too; `flat` (the picture standing in for it
-- until then) is hidden then. A pack whose bottles never come keeps its
-- picture (*call*: an empty crate would say less than the drawing).
function StallModels.show(box: GuiObject, key: string, flat: GuiObject?)
	local view = StallAsset.views[key]
	if not view then
		return
	end
	local potions = StallAsset.potions[key]
	whenReady(function(folder: Folder)
		local function build(bottles: Folder?)
			if not box.Parent or box:FindFirstChild("Model3D") then
				return
			end
			local frame, camera = ShopModels.viewport(box, view.aspect, 1)
			camera.FieldOfView = view.fov
			camera.CFrame = CFrame.lookAt(view.eye, view.look)
			-- the glass after what it holds, so that shows through it
			for _, name in view.parts do
				local part = folder:FindFirstChild(name)
				if part then
					part:Clone().Parent = frame
				end
			end
			if potions and bottles then
				for _, p in potions do
					if ShopAsset.kinds[p.kind] then
						local turn = p.turn * (math.pi / 180)
						local at = CFrame.new(p.at)
							* CFrame.fromEulerAnglesXYZ(turn.X, turn.Y, turn.Z)
						ShopModels.stand(bottles, frame, p.kind, at, p.scale)
					end
				end
			end
			frame.Parent = box
			if flat then
				flat.Visible = false
			end
		end
		if potions and #potions > 0 then
			ShopModels.whenReady(build)
		else
			build(nil)
		end
	end)
end

return StallModels
