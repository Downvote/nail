--!strict
-- Flying a sandbox ship. The server makes it and seats you at its helm
-- (Systems/Sandbox); while you are there your own client flies it, as
-- Roblox has it for whoever drives: forward goes where the camera looks,
-- up and down too, and the bow comes round after. Let go and it hangs in
-- the air.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage.Shared
local Rules = require(Shared.SandboxRules)
local Models = require(Shared.SandboxModels)

local EDGE = 70 -- studs short of the field's edge a ship stops
local HIGH = 420 -- studs up it goes at most
local GATHER = 1.6 -- how fast it gathers and loses way
local BANK = math.rad(16)
local PITCH = math.rad(14)

local Ships = {}

local localPlayer = Players.LocalPlayer
local velocity = Vector3.zero
local heading = 0
local flying: Model? = nil

-- The ship you are at the helm of.
local function helm(): (Model?, VehicleSeat?)
	local character = localPlayer.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local seat = if humanoid then humanoid.SeatPart else nil
	if seat and seat:IsA("VehicleSeat") and seat.Name == "Helm" then
		local model = seat.Parent
		if model and model:IsA("Model") and model:GetAttribute("Ship") then
			return model, seat
		end
	end
	return nil, nil
end

function Ships.driving(): boolean
	return flying ~= nil
end

local function wrap(angle: number): number
	return (angle + math.pi) % (2 * math.pi) - math.pi
end

local function spinProps(dt: number)
	local folder = Workspace:FindFirstChild("Sandbox")
	if not folder then
		return
	end
	for _, model in folder:GetChildren() do
		if model.Name == "Ship" and model:GetAttribute("Driver") then
			for _, weld in model:GetDescendants() do
				if weld:IsA("Weld") and weld.Name == "Spin" then
					weld.C0 *= CFrame.Angles(0, 0, dt * 11)
				end
			end
		end
	end
end

function Ships.step(dt: number)
	spinProps(dt)
	local model, seat = helm()
	local root = model and model:FindFirstChild("Root")
	local push = root and root:FindFirstChild("Push")
	local turn = root and root:FindFirstChild("Turn")
	local camera = Workspace.CurrentCamera
	if
		not model
		or not seat
		or not root
		or not root:IsA("BasePart")
		or not push
		or not push:IsA("LinearVelocity")
		or not turn
		or not turn:IsA("AlignOrientation")
		or not camera
	then
		flying = nil
		return
	end
	local spec = Models.SHIPS[model:GetAttribute("Ship") :: any]
	if not spec then
		return
	end
	if flying ~= model then
		flying = model
		velocity = Vector3.zero
		local way = root.CFrame.LookVector
		heading = math.atan2(-way.X, -way.Z)
	end
	local look = camera.CFrame.LookVector
	local ahead, aside = seat.ThrottleFloat, seat.SteerFloat
	local want = look * ahead * spec.speed + camera.CFrame.RightVector * aside * spec.speed * 0.35
	velocity = velocity:Lerp(want, 1 - math.exp(-GATHER * dt))
	-- kept over the field and between the ground and the clouds
	local at = root.Position - Rules.ORIGIN
	local far = Rules.FIELD / 2 - EDGE
	local x, y, z = velocity.X, velocity.Y, velocity.Z
	if at.X * x > 0 and math.abs(at.X) > far then
		x = 0
	end
	if at.Z * z > 0 and math.abs(at.Z) > far then
		z = 0
	end
	local low = spec.hull.Y / 2 + 0.4
	if at.Y < low then
		y = math.max(y, (low - at.Y) * 4)
	elseif at.Y < low + 4 and y < 0 then
		y *= (at.Y - low) / 4
	elseif at.Y > HIGH then
		y = math.min(y, 0)
	end
	velocity = Vector3.new(x, y, z)
	push.VectorVelocity = velocity
	-- the bow follows the camera under way; at rest you may look round
	local off = 0
	if math.abs(ahead) > 0.05 then
		off = wrap(math.atan2(-look.X, -look.Z) - heading)
		heading = wrap(heading + off * (1 - math.exp(-spec.turn * dt)))
	end
	local bank = math.clamp(off * 1.2 - aside * 0.5, -1, 1) * BANK
	local pitch = math.clamp(velocity.Y / spec.speed, -1, 1) * PITCH
	turn.CFrame = CFrame.Angles(0, heading, 0) * CFrame.Angles(pitch, 0, bank)
end

return Ships
