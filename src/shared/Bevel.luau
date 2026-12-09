--!strict
-- Chamfered boxes. A box with the four edges that run along one of its axes
-- cut off at 45 degrees (an octagonal prism), built from parts that fill it
-- exactly, with no two parts overlapping:
--
--   - the core, the full width but short of the full height by the chamfer
--     at each side,
--   - two slabs, on the top and the bottom of the core, short of the full
--     width by the chamfer at each side,
--   - four wedges, one in each corner the slabs leave, with their slopes
--     facing out. These are the worn edges, so callers usually give them a
--     lighter, polished look than the flat faces.
--
-- Used for the hammer heads (HammerModel), the bench top and the plank the
-- nail goes into (Stations, StationRenderer).

export type Axis = "X" | "Y" | "Z"

export type Piece = {
	kind: "core" | "slab" | "edge",
	className: "Part" | "WedgePart",
	size: Vector3,
	offset: CFrame, -- relative to the centre of the whole box
}

local Bevel = {}

-- The axis the edges run along, then the two axes across it, in the order
-- that makes (along, first, second) right-handed.
local FRAMES: { [Axis]: { Vector3 } } = {
	X = { Vector3.xAxis, Vector3.yAxis, Vector3.zAxis },
	Y = { Vector3.yAxis, Vector3.zAxis, Vector3.xAxis },
	Z = { Vector3.zAxis, Vector3.xAxis, Vector3.yAxis },
}

-- What worn edges are lightened toward: bright, slightly warm bare steel.
Bevel.WORN = Color3.fromHex("#E6E1D6")

-- How far the plank's edges are worn toward bare (Stations builds the plank,
-- StationRenderer its split halves and the next one dropping in).
Bevel.PLANK_WEAR = 0.25

-- A colour worn back toward bare, polished metal by `amount` (0..1).
function Bevel.worn(color: Color3, amount: number): Color3
	return color:Lerp(Bevel.WORN, amount)
end

-- A colour darkened by `amount` (0..1): the grime on the flat faces.
function Bevel.grimy(color: Color3, amount: number): Color3
	return color:Lerp(Color3.new(0, 0, 0), amount)
end

local function component(v: Vector3, axis: Vector3): number
	return math.abs(v:Dot(axis))
end

-- A sensible chamfer for a box's cross-section across `axis`: `fraction` of
-- the smaller side, kept between `lo` and `hi`, and always well short of
-- half that side so the faces keep some flat.
function Bevel.chamfer(size: Vector3, axis: Axis, fraction: number, lo: number, hi: number): number
	local frame = FRAMES[axis]
	local smaller = math.min(component(size, frame[2]), component(size, frame[3]))
	return math.min(math.clamp(fraction * smaller, lo, hi), 0.4 * smaller)
end

-- The local axis of `cf` that lies closest to `direction`.
function Bevel.axisNear(cf: CFrame, direction: Vector3): Axis
	local x = math.abs(cf.XVector:Dot(direction))
	local y = math.abs(cf.YVector:Dot(direction))
	local z = math.abs(cf.ZVector:Dot(direction))
	if x >= y and x >= z then
		return "X"
	elseif y >= z then
		return "Y"
	end
	return "Z"
end

-- The pieces of a box of `size` with the edges along `axis` chamfered by
-- `c`. The core comes first. A chamfer of zero or less gives just the core.
function Bevel.pieces(size: Vector3, axis: Axis, c: number): { Piece }
	local frame = FRAMES[axis]
	local A, B, C = frame[1], frame[2], frame[3]
	local L, W, H = component(size, A), component(size, B), component(size, C)
	c = math.min(c, 0.49 * math.min(W, H))
	if c <= 0 then
		return {
			{ kind = "core", className = "Part", size = size, offset = CFrame.identity },
		}
	end

	local pieces: { Piece } = {
		{
			kind = "core",
			className = "Part",
			size = A * L + B * W + C * (H - 2 * c),
			offset = CFrame.identity,
		},
	}
	for _, sc in { -1, 1 } do
		table.insert(pieces, {
			kind = "slab",
			className = "Part",
			size = A * L + B * (W - 2 * c) + C * c,
			offset = CFrame.new(C * sc * (H - c) / 2),
		})
	end
	-- A WedgePart fills the half of its box below the diagonal from its
	-- top-back edge (+Y, +Z) to its bottom-front edge (-Y, -Z): the slope
	-- faces (+Y, -Z), and the square corner is at (-Y, +Z). Turn each one so
	-- the slope faces out of its corner and the square corner points in.
	for _, sb in { -1, 1 } do
		for _, sc in { -1, 1 } do
			local y = C * sc
			local z = -B * sb
			table.insert(pieces, {
				kind = "edge",
				className = "WedgePart",
				size = Vector3.new(L, c, c),
				offset = CFrame.fromMatrix(
					B * sb * (W - c) / 2 + C * sc * (H - c) / 2,
					y:Cross(z),
					y,
					z
				),
			})
		end
	end
	return pieces
end

return Bevel
