--!strict
-- The Daily Wheel, server side. The client asks to spin (SpinWheel); the
-- server checks the player has a spin left today, decides where the wheel
-- stops (Logic/Wheel: by the weights, or the 1% Blessing on a player's
-- first spin ever), puts the prize's potions in their inventory and tells
-- the client where to stop the wheel (WheelSpun). The client only shows it.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage.Shared
local Config = require(Shared.Config)
local Net = require(Shared.Net)
local Potions = require(Shared.Logic.Potions)
local WheelLogic = require(Shared.Logic.Wheel)
local Upgrades = require(Shared.Logic.Upgrades)

local ServerUtil = script.Parent.Parent.Util
local RateLimit = require(ServerUtil.RateLimit)

local PlayerData = require(script.Parent.PlayerData)

local Wheel = {}

local draws = Random.new()

local function onSpinWheel(player: Player)
	if not RateLimit.allow(player, "SpinWheel", 0.5, 2) then
		return
	end
	local profile = PlayerData.get(player)
	if not profile then
		return
	end
	local now = Workspace:GetServerTimeNow()
	-- the Fortune Wheel stand adds a spin a day
	local index = WheelLogic.spin(
		profile.wheel,
		now,
		profile.passes,
		draws:NextNumber(),
		Upgrades.perks(profile).spins
	)
	if not index then
		-- the client is waiting to turn the wheel: tell it there's no spin
		Net.event("WheelSpun"):FireClient(player, 0, "", 0)
		Net.event("Notice"):FireClient(
			player,
			`No spins left today: the wheel turns again in {Potions.clock(
				WheelLogic.nextDay(now) - now
			)}`
		)
		return
	end
	local segment = Config.WHEEL.segments[index]
	WheelLogic.give(profile.potions, index)
	PlayerData.pushProfile(player)
	Net.event("WheelSpun"):FireClient(player, index, segment.potion, segment.count)
end

function Wheel.init()
	Net.event("SpinWheel").OnServerEvent:Connect(onSpinWheel)
end

return Wheel
