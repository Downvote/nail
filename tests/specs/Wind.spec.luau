-- The plaza's wind: its strength stays between the calm and a full gust,
-- gusts roll downwind, a plant never bends past its full-gust bend, moves
-- smoothly, keeps its root where it is, and neighbours lean together.
local roblox = require("@lune/roblox")
local Vector3 = roblox.Vector3
local CFrame = roblox.CFrame

return function(T)
	local describe, it, expect = T.describe, T.it, T.expect
	local Wind = T.requireSrc("shared/Logic/Wind")

	local function each(fn: (t: number, x: number, z: number) -> ())
		for i = 0, 199 do
			local t = i * 0.37
			local x = (i * 37) % 400 - 200
			local z = (i * 61) % 400 - 200
			fn(t, x, z)
		end
	end

	describe("Wind", function()
		it("blows level and one way", function()
			expect(Wind.DIRECTION.Magnitude).toBeNear(1, 1e-6)
			expect(Wind.DIRECTION.Y).toBe(0)
		end)

		it("keeps its strength between the calm and a full gust", function()
			local low, high = math.huge, -math.huge
			each(function(t, x, z)
				local s = Wind.strength(t, x, z)
				low = math.min(low, s)
				high = math.max(high, s)
			end)
			expect(low >= Wind.CALM - 1e-9).toBe(true)
			expect(high <= 1 + 1e-9).toBe(true)
			-- and it really does gust, not sit at one strength
			expect(high - low > 0.4).toBe(true)
		end)

		it("rolls its gusts downwind", function()
			each(function(t, x, z)
				local dt = 0.8
				local ahead = Wind.DIRECTION * (Wind.GUST_SPEED * dt)
				local now = Wind.strength(t, x, z)
				local later = Wind.strength(t + dt, x + ahead.X, z + ahead.Z)
				expect(later).toBeNear(now, 1e-6)
			end)
		end)

		it("gives every plant its own pace", function()
			local seen = {}
			for i = 1, 50 do
				local s = Wind.seed(i * 7.3, i * -3.1)
				expect(s >= 0 and s < 2 * math.pi).toBe(true)
				seen[math.floor(s * 10)] = true
			end
			local kinds = 0
			for _ in seen do
				kinds += 1
			end
			expect(kinds > 20).toBe(true)
		end)

		it("never bends a plant past its full-gust bend", function()
			each(function(t, x, z)
				for _, bend in { 1.6, 3, 4.5 } do
					local lean, across = Wind.tilt(t, x, z, bend, Wind.seed(x, z))
					local most = math.rad(bend)
					expect(lean >= -1e-9 and lean <= most + 1e-9).toBe(true)
					expect(math.abs(across) <= most * 0.3 + 1e-9).toBe(true)
				end
			end)
		end)

		it("moves smoothly from frame to frame", function()
			local bend = 4
			local worst = 0
			each(function(t, x, z)
				local seed = Wind.seed(x, z)
				local a1, b1 = Wind.tilt(t, x, z, bend, seed)
				local a2, b2 = Wind.tilt(t + 1 / 60, x, z, bend, seed)
				worst = math.max(worst, math.abs(a2 - a1), math.abs(b2 - b1))
			end)
			-- well under a tenth of a degree a frame
			expect(worst < math.rad(0.1)).toBe(true)
		end)

		it("keeps a plant's pivot where it is", function()
			local base = CFrame.new(10, 4, -6) * CFrame.Angles(0, 0.7, 0)
			local pivot = Vector3.new(9, 2, -5)
			each(function(t)
				local moved = Wind.sway(base, pivot, 3, 1.2, t)
				-- the point of the part at the pivot stays put
				local local_ = base:PointToObjectSpace(pivot)
				local where = moved:PointToWorldSpace(local_)
				expect((where - pivot).Magnitude < 1e-4).toBe(true)
			end)
		end)

		it("tips a plant's top downwind in a gust", function()
			local base = CFrame.new(0, 10, 0)
			local pivot = Vector3.new(0, 0, 0)
			local leaned = 0
			for i = 0, 99 do
				local moved = Wind.sway(base, pivot, 4, 0.5, i * 0.23)
				local shift = moved.Position - base.Position
				if shift:Dot(Wind.DIRECTION) > 1e-3 then
					leaned += 1
				end
				expect(shift:Dot(Wind.DIRECTION) >= -1e-6).toBe(true)
			end
			expect(leaned > 90).toBe(true)
		end)

		it("leans neighbours together", function()
			-- two plants a few studs apart share the gust they stand in
			each(function(t, x, z)
				local a = Wind.strength(t, x, z)
				local b = Wind.strength(t, x + 3, z - 2)
				expect(math.abs(a - b) < 0.15).toBe(true)
			end)
		end)
	end)
end
