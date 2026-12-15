--!strict
-- How long things on your bench wait, unseen, for their paint
-- (Client.Controllers.TexturePreload) before they show
-- (Client.Controllers.StationRenderer). Drawn before its images are in, a
-- painted part shows bare white, and under the yard's light on the bench
-- that blooms.

local PaintWait = {}

-- The latest moment a block waiting for its paint may start to fall. The
-- block there when you join waits until `openingUntil` (0: it isn't that
-- block); the next block after a split only as long as it can still land,
-- `dropTime` seconds after it starts, before the hammer swings, `swayIn`
-- seconds from `now`.
function PaintWait.latestDrop(
	now: number,
	openingUntil: number,
	swayIn: number,
	dropTime: number
): number
	if openingUntil > 0 then
		return openingUntil
	end
	return now + swayIn - dropTime
end

-- Whether a new hammer waiting for its paint goes on the bench now: once it
-- is the final one (not a stand-in while the basic hammer's meshes come)
-- and its paint is in, or at its deadline whatever.
function PaintWait.hammerGoes(
	final: boolean,
	painted: boolean,
	now: number,
	deadline: number
): boolean
	return (final and painted) or now >= deadline
end

-- What the client knows of a material's paint (Client.Controllers.
-- TexturePreload).
export type Paint = {
	fetched: boolean, -- its images are in (or failed for good)
	look: boolean, -- its SurfaceAppearance has replicated (SlabLooks)
	loaded: boolean, -- the place has finished replicating (game:IsLoaded)
	meshes: boolean, -- the slab meshes are here (SlabMeshes)
	meshesFailed: boolean, -- the server couldn't load them (and won't)
	warmed: boolean, -- worn on a drawn speck long enough
}

-- Whether a material's paint is in. A look or the meshes still on their
-- way are waited for: at join the place's ~1,400 looks are still
-- replicating and the server is still loading the meshes, and counting
-- those as "nothing to wear" let the first block show bare. Once the place
-- has loaded, a missing look is never coming, and nor are meshes the
-- server failed to load: the images are all there is then.
function PaintWait.paintIn(p: Paint): boolean
	if not p.fetched then
		return false
	end
	if not p.look then
		return p.loaded
	end
	if not p.meshes then
		return p.meshesFailed
	end
	return p.warmed
end

local function base(materialId: string): string
	return string.match(materialId, "^([^+]+)") or materialId
end

-- Whether the block on your bench can show: its paint is in and, when it
-- will wear a skin (`skinned`: the meshes and its look are here), the
-- server's block wears it in this material (`worn`: the skin's material,
-- nil while it is part-built). At join the server's block is still the
-- bench's idle material until your run starts, or part-built while the
-- meshes load.
function PaintWait.benchShows(
	painted: boolean,
	worn: string?,
	material: string,
	skinned: boolean
): boolean
	if not painted then
		return false
	end
	if not skinned then
		return true
	end
	return worn ~= nil and base(worn) == base(material)
end

return PaintWait
