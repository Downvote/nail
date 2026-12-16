--!strict
-- Lays the wooden tray (Shared.TrayAsset, tools/slabs/tray_game.py) on
-- every bench, in place of its top stone: the block lies inside its low
-- rim, the rim level with the block's underside (the stone is as tall as
-- the tray, Server.Systems.Stations STACK).
--
-- The tray is uploaded as a Model with one MeshPart. Whatever turn and
-- scale the importer gave it is worked out and undone (Server.Util.
-- ImportFit). Each bench's top stone is tagged BENCH_TOP (Server.Systems.
-- Stations); the tray goes into that bench's model with its floor's
-- underside on the stone's underside, wearing ReplicatedStorage.TrayLook
-- (its colour, normal and roughness maps). The stone stays as the bench's
-- collider (the block's halves and the next block land on it) but is no
-- longer drawn, and gets an UnderTray attribute so clients draw no plank
-- detail on it (Client.Controllers.StationRenderer). The tray only shows:
-- it collides with nothing and nothing queries it.
--
-- If the model can't be loaded, ReplicatedStorage gets a BenchTrayError
-- attribute saying why, and the benches keep their top stone.

local AssetService = game:GetService("AssetService")
local CollectionService = game:GetService("CollectionService")
local InsertService = game:GetService("InsertService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local TrayAsset = require(ReplicatedStorage.Shared.TrayAsset)
local ImportFit = require(script.Parent.Parent.Util.ImportFit)

local BenchTray = {}

BenchTray.BENCH_TOP = "BenchTop"
BenchTray.UNDER_TRAY = "UnderTray"

local ERROR_ATTRIBUTE = "BenchTrayError"
local ATTEMPTS = 4

local function load(id: number): (Instance?, string?)
	local ok, result = pcall(function()
		return (AssetService :: any):LoadAssetAsync(id)
	end)
	if ok and typeof(result) == "Instance" then
		return result, nil
	end
	local insertOk, inserted = pcall(function()
		return InsertService:LoadAsset(id)
	end)
	if insertOk and typeof(inserted) == "Instance" then
		return inserted, nil
	end
	return nil, `{result} / {inserted}`
end

-- The tray as exported round its own origin (the floor's underside on
-- y = 0), or why not.
local function prepare(root: Instance): (MeshPart?, string?)
	local spec = TrayAsset.part
	local found: MeshPart? = nil
	for _, inst in root:GetDescendants() do
		if inst:IsA("MeshPart") and (inst.Name == spec.name or found == nil) then
			found = inst
		end
	end
	if not found then
		return nil, "the model has no MeshPart"
	end
	local fit = ImportFit.fit(
		{ spec },
		{ [spec.name] = { cframe = found.CFrame, size = found.Size } }
	)
	print(
		`[BenchTray] the import turned the tray {ImportFit.describe(fit.whole)} and scaled it {string.format(
			"%.4f",
			fit.scale
		)} (miss {string.format("%.4f", fit.miss)})`
	)
	if not fit.square or fit.miss > 0.02 then
		return nil, "the imported tray doesn't sit as exported"
	end
	for _, child in found:GetChildren() do
		child:Destroy()
	end
	local cframe, size = ImportFit.place(spec, fit.turns[spec.name])
	found.Name = spec.name
	found.Anchored = true
	found.CanCollide = false
	found.CanQuery = false
	found.CanTouch = false
	found.Massless = true
	found.CastShadow = true
	found.Material = Enum.Material.Wood
	found.Color = Color3.new(1, 1, 1)
	found.Transparency = 0
	found.TextureID = ""
	found.Size = size
	found.CFrame = cframe
	-- the bench tone dims it with the slabs under the courtyard's even light
	found:SetAttribute("ToneTray", true)
	local look = ReplicatedStorage:FindFirstChild("TrayLook")
	if look and look:IsA("SurfaceAppearance") then
		look:Clone().Parent = found
	else
		warn("[BenchTray] ReplicatedStorage.TrayLook is missing; the tray shows untextured")
	end
	return found, nil
end

local template: MeshPart? = nil

-- Lays a tray on one bench's top stone.
local function dress(stone: Instance)
	local tray = template
	if not tray or not stone:IsA("BasePart") or stone:GetAttribute(BenchTray.UNDER_TRAY) then
		return
	end
	local bench = stone.Parent
	if not bench then
		return
	end
	local copy = tray:Clone()
	local base = stone.CFrame * CFrame.new(0, -stone.Size.Y / 2, 0)
	copy.CFrame = base * tray.CFrame
	copy.Parent = bench
	stone.Transparency = 1
	for _, trim in stone:GetDescendants() do
		-- a Texture is a Decal
		if trim:IsA("BasePart") or trim:IsA("Decal") then
			trim.Transparency = 1
		end
	end
	stone:SetAttribute(BenchTray.UNDER_TRAY, true)
end

function BenchTray.start()
	if TrayAsset.assetId == 0 then
		ReplicatedStorage:SetAttribute(ERROR_ATTRIBUTE, "not uploaded")
		return
	end
	local why = "never tried"
	local backoff = 2
	for attempt = 1, ATTEMPTS do
		local root, err = load(TrayAsset.assetId)
		if root then
			local ok, part, bad = pcall(prepare, root)
			if ok and part then
				part.Parent = nil
			end
			root:Destroy()
			if ok and part then
				template = part
				why = ""
			else
				why = if ok then bad or "unreadable" else `preparing it failed: {part}`
			end
			break
		end
		why = err or "nothing came back"
		if attempt < ATTEMPTS then
			task.wait(backoff)
			backoff *= 2
		end
	end
	if why ~= "" then
		warn(`[BenchTray] couldn't load asset {TrayAsset.assetId}: {why}`)
		ReplicatedStorage:SetAttribute(ERROR_ATTRIBUTE, why)
		return
	end
	print("[BenchTray] loaded the bench tray")
	CollectionService:GetInstanceAddedSignal(BenchTray.BENCH_TOP):Connect(dress)
	for _, stone in CollectionService:GetTagged(BenchTray.BENCH_TOP) do
		dress(stone)
	end
end

return BenchTray
