--!strict
-- What each part of the basic hammer wears (Client.HammerModel): its
-- material's own hammer look on the worn mesh, else the material's slab
-- look, else its colour map as a plain texture, else just its colour.
--
-- The looks are SurfaceAppearances in ReplicatedStorage, about 1,400 of
-- them, and they replicate a moment after you join. A hammer built before
-- its looks are in wears a fallback, so its key records what each part
-- wore: once the looks arrive the key changes and the hammer is drawn again.
--
-- Pure: what is available in, what is worn out.

local HammerDress = {}

export type Paint = "own" | "slab" | "map" | "plain" | "none"
export type Has = {
	material: boolean, -- the slot has a material
	own: boolean, -- its hammer look is in, and the part has a worn mesh to wear it on
	slab: boolean, -- its slab look is in
	map: boolean, -- its colour map is known
}

function HammerDress.paint(has: Has): Paint
	if not has.material then
		return "none"
	elseif has.own then
		return "own"
	elseif has.slab then
		return "slab"
	elseif has.map then
		return "map"
	end
	return "plain"
end

-- The paints of a hammer's parts, in a fixed order, as one key.
function HammerDress.key(paints: { Paint }): string
	return table.concat(paints, ",")
end

return HammerDress
