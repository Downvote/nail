-- Chamfered boxes: the pieces must fill the octagonal prism exactly, with
-- nothing outside it and no two pieces overlapping.
local roblox = require("@lune/roblox")
local Vector3 = roblox.Vector3
local CFrame = roblox.CFrame

return function(T)
	local describe, it, expect = T.describe, T.it, T.expect
	local Bevel = T.requireSrc("shared/Bevel")

	local AXES = {
		X = { Vector3.new(1, 0, 0), Vector3.new(0, 1, 0), Vector3.new(0, 0, 1) },
		Y = { Vector3.new(0, 1, 0), Vector3.new(0, 0, 1), Vector3.new(1, 0, 0) },
		Z = { Vector3.new(0, 0, 1), Vector3.new(1, 0, 0), Vector3.new(0, 1, 0) },
	}

	-- A WedgePart fills the half of its box on the (-Y, +Z) side of the
	-- diagonal from (+Y, +Z) to (-Y, -Z).
	local function contains(piece: any, point: any): boolean
		local p = piece.offset:PointToObjectSpace(point)
		local h = piece.size / 2
		if math.abs(p.X) > h.X or math.abs(p.Y) > h.Y or math.abs(p.Z) > h.Z then
			return false
		end
		if piece.className == "WedgePart" then
			return p.Y / h.Y <= p.Z / h.Z
		end
		return true
	end

	-- Inside the prism, and how far from its nearest face (points closer
	-- than a hair to any face or seam are skipped).
	local function octagon(axis: string, size: any, c: number, point: any): (boolean, number)
		local frame = AXES[axis]
		local a = point:Dot(frame[1])
		local b = point:Dot(frame[2])
		local d = point:Dot(frame[3])
		local L = math.abs(size:Dot(frame[1]))
		local W = math.abs(size:Dot(frame[2]))
		local H = math.abs(size:Dot(frame[3]))
		local margins = {
			L / 2 - math.abs(a),
			W / 2 - math.abs(b),
			H / 2 - math.abs(d),
			(W / 2 + H / 2 - c - math.abs(b) - math.abs(d)) / math.sqrt(2),
		}
		local inside, nearest = true, math.huge
		for _, m in margins do
			inside = inside and m >= 0
			nearest = math.min(nearest, math.abs(m))
		end
		-- the seams between pieces
		for _, seam in
			{
				math.abs(math.abs(d) - (H / 2 - c)),
				math.abs(math.abs(b) - (W / 2 - c)),
			}
		do
			nearest = math.min(nearest, seam)
		end
		return inside, nearest
	end

	describe("Bevel.pieces", function()
		for _, case in
			{
				{ axis = "X", size = Vector3.new(15, 1.6, 3.4), c = 0.2 },
				{ axis = "Y", size = Vector3.new(1.2, 3, 2), c = 0.3 },
				{ axis = "Z", size = Vector3.new(2.5, 1, 4), c = 0.25 },
				{ axis = "X", size = Vector3.new(1, 1, 1), c = 0.16 },
			}
		do
			it(`tile a {case.axis}-axis box exactly`, function()
				local pieces = Bevel.pieces(case.size, case.axis, case.c)
				expect(#pieces).toBe(7)
				local rng = T.seededRng(#case.axis * 1000 + math.floor(case.size.X * 10))
				local tested = 0
				for _ = 1, 4000 do
					local point = Vector3.new(
						(rng() - 0.5) * case.size.X,
						(rng() - 0.5) * case.size.Y,
						(rng() - 0.5) * case.size.Z
					)
					local inside, nearest = octagon(case.axis, case.size, case.c, point)
					if nearest > 1e-3 then
						tested += 1
						local count = 0
						for _, piece in pieces do
							if contains(piece, point) then
								count += 1
							end
						end
						expect(count).toBe(if inside then 1 else 0)
					end
				end
				expect(tested).toBeGreaterThan(3000)
			end)
		end

		it("put the core first, with the box's centre", function()
			local pieces = Bevel.pieces(Vector3.new(4, 2, 3), "X", 0.3)
			expect(pieces[1].kind).toBe("core")
			expect(pieces[1].offset.Position.Magnitude).toBeNear(0)
			expect(pieces[1].size.X).toBeNear(4)
			expect(pieces[1].size.Y).toBeNear(2)
			expect(pieces[1].size.Z).toBeNear(2.4)
		end)

		it("keep the top flat at full height", function()
			local size = Vector3.new(15, 1.6, 3.4)
			local top = -math.huge
			for _, piece in Bevel.pieces(size, "X", 0.2) do
				if piece.kind ~= "edge" then
					top = math.max(top, piece.offset.Position.Y + piece.size.Y / 2)
				end
			end
			expect(top).toBeNear(0.8)
		end)

		it("give just the box for no chamfer", function()
			local pieces = Bevel.pieces(Vector3.new(2, 2, 2), "Z", 0)
			expect(#pieces).toBe(1)
			expect(pieces[1].className).toBe("Part")
		end)
	end)

	describe("Bevel.chamfer", function()
		it("scales with the smaller side across the axis, within limits", function()
			expect(Bevel.chamfer(Vector3.new(15, 1.6, 3.4), "X", 0.16, 0.03, 0.2)).toBeNear(0.2)
			expect(Bevel.chamfer(Vector3.new(15, 0.5, 3.4), "X", 0.16, 0.03, 0.2)).toBeNear(0.08)
			expect(Bevel.chamfer(Vector3.new(0.1, 0.1, 9), "Z", 0.16, 0.03, 0.2)).toBeNear(0.03)
			expect(Bevel.chamfer(Vector3.new(0.05, 0.05, 9), "Z", 0.16, 0.03, 0.2)).toBeNear(0.02)
		end)
	end)

	describe("Bevel.axisNear", function()
		it("finds the local axis along a direction", function()
			local x = Vector3.new(1, 0, 0)
			expect(Bevel.axisNear(CFrame.new(), x)).toBe("X")
			expect(Bevel.axisNear(CFrame.Angles(0, 0, math.pi / 2), x)).toBe("Y")
			expect(Bevel.axisNear(CFrame.Angles(0, math.pi / 2, 0), x)).toBe("Z")
		end)
	end)
end
