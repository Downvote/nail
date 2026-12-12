--!strict
-- Where each material's cube icon sits in the slab icon atlas (written by
-- tools/slabs/make_slabs.py; edit through it). The atlas images are in
-- Shared.TextureIds; until they are uploaded every material is missing here
-- and its icon is drawn as a vector cube in its own colours instead.

export type Entry = { atlas: string, x: number, y: number, size: number }

local SlabIcons: { [string]: Entry } = {}

return SlabIcons
