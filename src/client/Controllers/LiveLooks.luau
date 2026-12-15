--!strict
-- Brings the materials in the world to life (Shared.MaterialLive, drawn by
-- Client.LiveLook): every slab wearing a material's paint (a MeshPart with a
-- SkinMaterial attribute: the server's blocks, this client's stand-ins and
-- halves) and every part of a hammer made of one (a ToneSlab attribute,
-- Client.HammerModel), as they come into the Workspace. The drifting
-- colour of their looks is Client.Controllers.BenchTone's.

local ContentProvider = game:GetService("ContentProvider")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local LiveLook = require(script.Parent.Parent.LiveLook)
local TextureIds = require(ReplicatedStorage.Shared.TextureIds)

local LiveLooks = {}

local function consider(inst: Instance)
	if not inst:IsA("BasePart") or inst.Name == LiveLook.SHELL then
		return
	end
	local id, kind = LiveLook.materialOf(inst)
	if id then
		LiveLook.track(inst, id, kind)
	end
end

function LiveLooks.start()
	-- the drifting overlays, fetched before the first slab wants them
	task.spawn(function()
		local ids = {}
		for _, name in { "LiveCloud", "LiveBlobs", "LiveSpecks" } do
			local id = TextureIds[name]
			if id then
				table.insert(ids, id)
			end
		end
		pcall(function()
			ContentProvider:PreloadAsync(ids)
		end)
	end)
	Workspace.DescendantAdded:Connect(consider)
	for _, inst in Workspace:GetDescendants() do
		consider(inst)
	end
end

return LiveLooks
