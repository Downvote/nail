--!strict
-- The traced courtyard round your own bench, built as real polygon meshes.
--
-- Shared.CourtyardMesh is the reference courtyard cut along every one of
-- its white outlines: each cell a flat polygon coloured corner by corner
-- from the painting, each outline a thin strip lying on the surface under
-- it (see Shared.Mesh.Courtyard). EditableMeshes can only be made on the
-- client, so this builds them here, for your bench only, and then hides
-- that bay's server-built stand-in scenery (its "Courtyard" model) on this
-- client. If anything fails (say the place has the mesh APIs switched off)
-- the stand-in simply stays.
--
-- Needs "Allow Mesh / Image APIs" on (Game Settings > Security in Studio;
-- for a published game, "Enable Mesh / Image APIs" on the Creator
-- Dashboard).

local AssetService = game:GetService("AssetService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage.Shared
local Courtyard = require(Shared.Mesh.Courtyard)
local MeshData = require(Shared.Mesh.MeshData)

local CourtyardMesh = {}

local localPlayer = Players.LocalPlayer
local data: MeshData.MeshData? = nil
local folder: Folder? = nil
local editables: { EditableMesh } = {}
local hidden: { [Instance]: boolean } = {}
local token = 0

-- Yield now and then while building so the game keeps drawing frames.
local TRIANGLES_PER_YIELD = 2500

local function meshData(): MeshData.MeshData
	if not data then
		local packed = require(Shared.CourtyardMesh) :: string
		data = Courtyard.build(Courtyard.decode(packed))
	end
	return data :: MeshData.MeshData
end

local function chunkMesh(
	g: MeshData.Group,
	first: number,
	last: number
): (EditableMesh, Vector3, Vector3)
	local lo, hi = MeshData.bounds(g, first, last)
	local centre = (lo + hi) / 2
	local em = AssetService:CreateEditableMesh()
	local p, uv, c = g.positions, g.uvs, g.colors
	for t = first, last do
		local b = (t - 1) * 3
		local v1 = em:AddVertex(p[b + 1] - centre)
		local v2 = em:AddVertex(p[b + 2] - centre)
		local v3 = em:AddVertex(p[b + 3] - centre)
		local face = em:AddTriangle(v1, v2, v3)
		local n = em:AddNormal(g.normals[t])
		em:SetFaceNormals(face, { n, n, n })
		em:SetFaceUVs(face, { em:AddUV(uv[b + 1]), em:AddUV(uv[b + 2]), em:AddUV(uv[b + 3]) })
		em:SetFaceColors(
			face,
			{ em:AddColor(c[b + 1], 1), em:AddColor(c[b + 2], 1), em:AddColor(c[b + 3], 1) }
		)
		if (t - first) % TRIANGLES_PER_YIELD == TRIANGLES_PER_YIELD - 1 then
			task.wait()
		end
	end
	return em, centre, hi - lo
end

local function clear()
	for inst in hidden do
		if inst:IsA("BasePart") or inst:IsA("Decal") then
			inst.LocalTransparencyModifier = 0
		elseif inst:IsA("SurfaceGui") then
			inst.Enabled = true
		end
	end
	table.clear(hidden)
	if folder then
		folder:Destroy()
		folder = nil
	end
	for _, em in editables do
		em:Destroy()
	end
	table.clear(editables)
end

-- Stand-in parts that stay in sight: the grass beyond the back wall, which
-- the mesh's open sky looks down onto in front of the painted backdrop.
local KEEP = { Field = true }

-- Hides the stand-in scenery on this client only; its collisions stay.
local function hideStandIn(station: Instance)
	local standIn = station:FindFirstChild("Courtyard")
	if not standIn then
		return
	end
	for _, inst in standIn:GetDescendants() do
		if KEEP[inst.Name] then
			continue
		elseif inst:IsA("BasePart") or inst:IsA("Decal") then
			inst.LocalTransparencyModifier = 1
			hidden[inst] = true
		elseif inst:IsA("SurfaceGui") and inst.Enabled then
			inst.Enabled = false
			hidden[inst] = true
		end
	end
end

local function build(station: Instance, mine: number): boolean
	local nail = station:WaitForChild("NailPoint", 30)
	if not nail or not nail:IsA("BasePart") or mine ~= token then
		return false
	end
	local origin = nail.Position - Courtyard.NAIL
	local all = meshData()
	local out = Instance.new("Folder")
	out.Name = "CourtyardMesh"
	local made: { EditableMesh } = {}
	local ok, err = pcall(function()
		for _, key in all.order do
			local g = all.groups[key]
			for _, run in MeshData.chunks(g) do
				local em, centre, size = chunkMesh(g, run[1], run[2])
				table.insert(made, em)
				if mine ~= token then
					return
				end
				local part = AssetService:CreateMeshPartAsync(Content.fromObject(em), {
					CollisionFidelity = Enum.CollisionFidelity.Box,
					RenderFidelity = Enum.RenderFidelity.Precise,
				})
				part.Name = `{key}{run[1]}`
				part.Anchored = true
				part.CanCollide = false
				part.CanQuery = false
				part.CanTouch = false
				part.CastShadow = false
				part.Material = Enum.Material.SmoothPlastic
				part.Color = Color3.new(1, 1, 1)
				part.Size = size
				part.CFrame = CFrame.new(origin + centre)
				part.Parent = out
			end
		end
	end)
	if not ok or mine ~= token then
		if not ok then
			warn(`[CourtyardMesh] kept the stand-in scenery: {err}`)
		end
		out:Destroy()
		for _, em in made do
			em:Destroy()
		end
		return false
	end
	editables = made
	folder = out
	out.Parent = Workspace
	hideStandIn(station)
	return true
end

local function refresh()
	token += 1
	local mine = token
	clear()
	local name = localPlayer:GetAttribute("Station")
	if typeof(name) ~= "string" then
		return
	end
	task.spawn(function()
		local stations = Workspace:WaitForChild("Stations", 30)
		local station = if stations then stations:WaitForChild(name, 30) else nil
		if station and mine == token then
			build(station, mine)
		end
	end)
end

-- True while the mesh stands round this player's bench. It only lines up
-- seen from the bench camera (Client.Controllers.RunController), which
-- therefore stays put while it is shown.
function CourtyardMesh.isShown(): boolean
	return folder ~= nil
end

function CourtyardMesh.start()
	localPlayer:GetAttributeChangedSignal("Station"):Connect(refresh)
	refresh()
end

return CourtyardMesh
