--!strict
-- Growth Rings, server side (Logic/Rings): buying nodes and giving them
-- back, inlays, knots, layouts. The client only asks; the points, what
-- touches what and what the stash holds are read from the server's profile.
-- (The slab swap of Two Slabs is the bench's: Systems/Runs.)

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Shared
local Config = require(Shared.Config)
local Net = require(Shared.Net)
local Types = require(Shared.Types)
local RingLogic = require(Shared.Logic.Rings)

local ServerUtil = script.Parent.Parent.Util
local Guard = require(ServerUtil.Guard)
local RateLimit = require(ServerUtil.RateLimit)

local PlayerData = require(script.Parent.PlayerData)
local Runs = require(script.Parent.Runs)

type Profile = Types.Profile

local Rings = {}

-- Why something wasn't done, for the ones a player can meet (the page
-- doesn't offer the rest, so those pass without a word).
local WHY_NOT: { [string]: string } = {
	apart = "That one doesn't touch a node you own",
	points = "No ring points left. Break a rarer slab for more",
	holds = "Other nodes hang on that one",
	short = "You don't have that material any more",
	full = `Only {Config.RINGS.active} knots can be on at once`,
}

-- Runs one change on the player's profile, then tells the bench and the
-- client. All share one budget: a full reset and rebuild is many clicks.
local function change(player: Player, act: (profile: Profile) -> (boolean, string?))
	if not RateLimit.allow(player, "Rings", 8, 24) then
		return
	end
	local profile = PlayerData.get(player)
	if not profile then
		return
	end
	local ok, why = act(profile)
	if ok then
		Runs.refresh(player)
	elseif why and WHY_NOT[why] then
		Net.event("Notice"):FireClient(player, WHY_NOT[why])
	end
	-- (sent either way: a page that asked for the impossible is out of date)
	PlayerData.pushProfile(player)
end

local function onNode(act: (Profile, number, number) -> (boolean, string?))
	return function(player: Player, rawId: unknown)
		local ring, slot = RingLogic.parse(rawId)
		if ring and slot then
			change(player, function(profile)
				return act(profile, ring, slot)
			end)
		end
	end
end

-- (id, material): "" takes the inlay out.
local function onInlay(player: Player, rawId: unknown, rawMaterial: unknown)
	local ring, slot = RingLogic.parse(rawId)
	local material = if rawMaterial == "" then nil else Guard.id(rawMaterial, 64)
	if not ring or not slot or (rawMaterial ~= "" and not material) then
		return
	end
	change(player, function(profile)
		return RingLogic.inlay(profile, ring, slot, material)
	end)
end

local function onKnot(player: Player, rawId: unknown, rawOn: unknown)
	local id = Guard.id(rawId, 16)
	if not id or typeof(rawOn) ~= "boolean" then
		return
	end
	change(player, function(profile)
		return RingLogic.setKnot(profile, id, rawOn :: boolean)
	end)
end

local function onLayout(player: Player, rawAt: unknown)
	local at = Guard.integer(rawAt, Config.RINGS.layouts + 1)
	if not at or at < 1 then
		return
	end
	change(player, function(profile)
		return RingLogic.switch(profile, at), nil
	end)
end

local function onReset(player: Player)
	change(player, function(profile)
		return RingLogic.reset(profile), nil
	end)
end

function Rings.init()
	Net.event("RingBuy").OnServerEvent:Connect(onNode(RingLogic.buy))
	Net.event("RingTake").OnServerEvent:Connect(onNode(RingLogic.take))
	Net.event("RingInlay").OnServerEvent:Connect(onInlay)
	Net.event("RingKnot").OnServerEvent:Connect(onKnot)
	Net.event("RingLayout").OnServerEvent:Connect(onLayout)
	Net.event("RingReset").OnServerEvent:Connect(onReset)
end

return Rings
