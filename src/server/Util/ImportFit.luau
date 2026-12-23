--!strict
-- Works out how Roblox's importer turned, scaled and moved meshes we
-- exported, so they can be put back exactly where they were exported.
--
-- The importer may keep a mesh's corners in a frame of its own and turn
-- the part to make up for it, and may scale, turn and move the model as a
-- whole. A MeshPart draws its mesh filling its box, so only the part's
-- rotation and size say which way the corners lie. Pure: numbers in,
-- numbers out (Server.Systems.CourtyardAsset uses it; tests/specs run it).

local ImportFit = {}

export type Exported = { name: string, min: Vector3, max: Vector3 }
export type Imported = { cframe: CFrame, size: Vector3 }
export type Fit = {
	-- each part's rotation once the importer's whole-model turn is undone:
	-- the frame its mesh's corners are in, relative to the export
	turns: { [string]: CFrame },
	whole: CFrame, -- the turn the importer gave the model as a whole
	scale: number, -- imported studs per exported stud
	miss: number, -- how badly the best turn fits, relative to the model's size (0 = exactly)
	square: boolean, -- every imported part was square to the axes
}

-- The 24 turns that take axes onto axes.
ImportFit.TURNS = {} :: { CFrame }
do
	local axes = {
		Vector3.xAxis,
		-Vector3.xAxis,
		Vector3.yAxis,
		-Vector3.yAxis,
		Vector3.zAxis,
		-Vector3.zAxis,
	}
	for _, x in axes do
		for _, y in axes do
			if math.abs(x:Dot(y)) < 0.5 then
				table.insert(ImportFit.TURNS, CFrame.fromMatrix(Vector3.zero, x, y, x:Cross(y)))
			end
		end
	end
end

function ImportFit.absolute(v: Vector3): Vector3
	return Vector3.new(math.abs(v.X), math.abs(v.Y), math.abs(v.Z))
end

-- How far a box of this size, turned by cf, reaches along each world axis.
function ImportFit.extents(cf: CFrame, size: Vector3): Vector3
	local abs = ImportFit.absolute
	return abs(cf:VectorToWorldSpace(Vector3.new(size.X, 0, 0)))
		+ abs(cf:VectorToWorldSpace(Vector3.new(0, size.Y, 0)))
		+ abs(cf:VectorToWorldSpace(Vector3.new(0, 0, size.Z)))
end

-- The axis turn nearest to cf's rotation, and how near it is (1 = exact).
function ImportFit.snap(cf: CFrame): (CFrame, number)
	local best, bestFit = CFrame.identity, -math.huge
	for _, turn in ImportFit.TURNS do
		local fit = turn.RightVector:Dot(cf.RightVector)
			+ turn.UpVector:Dot(cf.UpVector)
			+ turn.LookVector:Dot(cf.LookVector)
		if fit > bestFit then
			best, bestFit = turn, fit
		end
	end
	return best, bestFit / 3
end

-- A box's proportions whichever way it is turned: its reach along each
-- axis, longest first, as a unit vector.
function ImportFit.shape(reach: Vector3): Vector3
	local r = { reach.X, reach.Y, reach.Z }
	table.sort(r, function(x, y)
		return x > y
	end)
	return Vector3.new(r[1], r[2], r[3]).Unit
end

-- Orientation in whole degrees, for logs.
function ImportFit.describe(cf: CFrame): string
	local x, y, z = cf:ToOrientation()
	return `({math.round(math.deg(x))}, {math.round(math.deg(y))}, {math.round(math.deg(z))})`
end

-- For every way the whole model could have been turned, compares where the
-- parts' boxes reach and how the parts sit from one another with the
-- exported bounds, scaled to match, and keeps the turn that fits best.
-- Needs every exported part in `imported`, by name.
--
-- Parts that look the same turned over (the round tokens: a disc's box says
-- nothing about which face is up) leave the choice to rounding. `slack`, a
-- share of the parts' whole size, is how much better a turn must fit to
-- beat one tried before it: the turns that leave up as up are tried before
-- the ones that turn the model over, so those win a draw.
function ImportFit.fit(
	exported: { Exported },
	imported: { [string]: Imported },
	slack: number?
): Fit
	local turns: { [string]: CFrame } = {}
	local square = true
	local ours, theirs = 0, 0
	for _, part in exported do
		local got = imported[part.name]
		local turn, near = ImportFit.snap(got.cframe)
		square = square and near > 0.999
		turns[part.name] = turn
		ours += (part.max - part.min).Magnitude
		theirs += ImportFit.extents(turn, got.size).Magnitude
	end
	local scale = theirs / ours
	local margin = (slack or 0) * theirs
	local first = exported[1]
	local from = (first.min + first.max) / 2
	local at = imported[first.name].cframe.Position
	local whole, miss = CFrame.identity, math.huge
	for _, turn in ImportFit.TURNS do
		local off = 0
		for _, part in exported do
			local got = imported[part.name]
			local reach = ImportFit.extents(turn, (part.max - part.min) * scale)
			off += (reach - ImportFit.extents(turns[part.name], got.size)).Magnitude
			local centre = (part.min + part.max) / 2
			off += (turn:VectorToWorldSpace((centre - from) * scale) - (got.cframe.Position - at)).Magnitude
		end
		if off < miss - margin then
			whole, miss = turn, off
		end
	end
	local out: { [string]: CFrame } = {}
	for _, part in exported do
		out[part.name] = whole:Inverse() * turns[part.name]
	end
	return {
		turns = out,
		whole = whole,
		scale = scale,
		miss = miss / (theirs + 1e-9),
		square = square,
	}
end

-- Where a part goes so its mesh's corners land where they were exported:
-- centred on the exported bounds, turned into its mesh's own frame, and
-- as big along each of its own axes as the bounds are along that axis.
function ImportFit.place(part: Exported, turn: CFrame): (CFrame, Vector3)
	local size = ImportFit.absolute(turn:VectorToObjectSpace(part.max - part.min))
	return CFrame.new((part.min + part.max) / 2) * turn, size
end

return ImportFit
