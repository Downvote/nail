--!strict
-- The Christmas set in your courtyard: which copy of it shows, how bright
-- its lights are, and what stays out when a picture didn't load. Pure
-- (Client.Controllers.Christmas).

local Decorations = {}

export type State = {
	christmas: boolean, -- Logic/Season
	outside: boolean, -- out in the plaza
	courtyard: boolean, -- the courtyard's meshes are up (not the stand-in)
	even: boolean, -- CourtyardMesh's even light is on (Lighting's EvenLight)
}

-- `live` for the place's own light, `baked` for the even light, or nil for
-- no decorations.
function Decorations.copy(state: State): string?
	if not state.christmas or state.outside or not state.courtyard then
		return nil
	end
	return if state.even then "baked" else "live"
end

-- What a glowing part's colour is multiplied by under an exposure this many
-- times brighter, so it comes out as bright as without it.
function Decorations.glow(exposure: number): number
	return exposure ^ (-1 / 2.2)
end

-- Whether the parts painted from `sheet` show, given the pictures that
-- failed to load. Snow without its picture is plain white snow; the
-- decorations without theirs would be grey.
function Decorations.shows(sheet: string, failed: { [string]: boolean }): boolean
	return sheet == "Snow" or not failed[sheet]
end

return Decorations
