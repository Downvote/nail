-- Boss poses: every clip but `leave` starts and ends at rest (so clips
-- chain into idle without a jump), idle loops, numbers stay finite, and a
-- beaten boss's pieces fly up and out.
local roblox = require("@lune/roblox")
local Vector3 = roblox.Vector3

return function(T)
	local describe, it, expect = T.describe, T.it, T.expect
	local BossAnim = T.requireSrc("shared/BossAnim")
	local IDS = { "golem", "treant", "guardian", "titan", "serpent", "dragon" }

	local function size(p): number
		local m = p.root.Magnitude + p.tilt.Magnitude
		for _, turn in p.bones do
			m += turn.Magnitude
		end
		return m
	end

	local function finite(p): boolean
		local function ok(x: Vector3): boolean
			return x.X == x.X and x.Y == x.Y and x.Z == x.Z and math.abs(x.Magnitude) < 1e6
		end
		if not ok(p.root) or not ok(p.tilt) then
			return false
		end
		for _, turn in p.bones do
			if not ok(turn) then
				return false
			end
		end
		return true
	end

	describe("clips", function()
		it("start and end at rest, except leave", function()
			for _, id in IDS do
				for _, clip in { "drop", "signature", "hit" } do
					local length = BossAnim.LENGTH[clip]
					expect(size(BossAnim.pose(id, clip, length)) < 1e-6).toBe(true)
					if clip ~= "drop" then
						expect(size(BossAnim.pose(id, clip, 0)) < 1e-6).toBe(true)
					end
				end
			end
		end)

		it("drop starts high above the boss's spot", function()
			for _, id in IDS do
				local p = BossAnim.pose(id, "drop", 0)
				expect(p.root.Y > BossAnim.DROP_HEIGHT * 0.6).toBe(true)
			end
		end)

		it("idle starts at rest and loops", function()
			for _, id in IDS do
				local L = BossAnim.LENGTH.idle
				expect(size(BossAnim.pose(id, "idle", 0)) < 1e-6).toBe(true)
				local a, b = BossAnim.pose(id, "idle", 0.3), BossAnim.pose(id, "idle", L + 0.3)
				expect(math.abs(size(a) - size(b)) < 1e-9).toBe(true)
				expect(size(a) > 0).toBe(true)
			end
		end)

		it("stay finite and moderate throughout", function()
			for _, id in IDS do
				for clip, length in BossAnim.LENGTH do
					for k = 0, 60 do
						local p = BossAnim.pose(id, clip, length * k / 60)
						expect(finite(p)).toBe(true)
						for _, turn in p.bones do
							expect(turn.Magnitude < 2.5).toBe(true) -- radians
						end
					end
				end
			end
		end)

		it("have their events inside them", function()
			for _, id in IDS do
				for clip, length in BossAnim.LENGTH do
					for _, e in BossAnim.events(id, clip) do
						expect(e.at > 0 and e.at < length).toBe(true)
					end
				end
				expect(#BossAnim.events(id, "drop")).toBe(1)
				expect(#BossAnim.events(id, "signature")).toBe(1)
			end
		end)

		it("land when the fall ends", function()
			for _, id in IDS do
				local land = BossAnim.events(id, "drop")[1].at
				local p = BossAnim.pose(id, "drop", land + 0.02)
				expect(math.abs(p.root.Y) < 1.0).toBe(true)
			end
		end)
	end)

	describe("add", function()
		it("sums roots, tilts and the union of bones", function()
			local a = {
				root = Vector3.new(1, 0, 0),
				tilt = Vector3.zero,
				bones = { head = Vector3.new(0.1, 0, 0) },
			}
			local b = {
				root = Vector3.new(0, 2, 0),
				tilt = Vector3.zero,
				bones = { head = Vector3.new(0.1, 0, 0), arm_r = Vector3.new(0, 0, 1) },
			}
			local c = BossAnim.add(a, b)
			expect((c.root - Vector3.new(1, 2, 0)).Magnitude < 1e-9).toBe(true)
			expect((c.bones.head - Vector3.new(0.2, 0, 0)).Magnitude < 1e-9).toBe(true)
			expect(c.bones.arm_r.Z).toBe(1)
		end)
	end)

	describe("burst", function()
		it("throws every piece up and out, the same way every time", function()
			local centre = Vector3.new(0, 5, 0)
			for i = 1, 40 do
				local at = Vector3.new(math.sin(i) * 3, 2 + (i % 7), math.cos(i) * 2)
				local vel, spin = BossAnim.burst(i, centre, at)
				local vel2, spin2 = BossAnim.burst(i, centre, at)
				expect(vel.Y > 0).toBe(true)
				local out = Vector3.new(at.X - centre.X, 0, at.Z - centre.Z)
				expect(Vector3.new(vel.X, 0, vel.Z):Dot(out) >= 0).toBe(true)
				expect((vel - vel2).Magnitude).toBe(0)
				expect((spin - spin2).Magnitude).toBe(0)
			end
			-- a piece right at the middle still goes somewhere
			local vel = BossAnim.burst(3, centre, centre)
			expect(vel.Magnitude > 1).toBe(true)
		end)
	end)
end
