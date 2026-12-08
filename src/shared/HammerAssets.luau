--!strict
-- The Creator Store models the hammers are drawn with, one per template.
--
-- The server loads each one when it starts (HammerLibrary), strips out
-- everything but its geometry, works out where the head, the striking face
-- and the grip are, and publishes it in hammer space under
-- ReplicatedStorage.HammerModels. Until a model has arrived, or if it can't
-- be loaded at all, the hammer is drawn with its built-in design instead.
--
-- Loading models you don't own needs Game Settings > Security > "Allow
-- Loading Third Party Assets" turned on, in a published place.
--
-- Hints, for when a model turns out to sit the wrong way round:
--   headUp   - the head is the higher end as the model was uploaded (used
--              only when the head can't be found from the shape itself)
--   flip     - swap the head end and the grip end, whatever was found
--   flipFace - swap the striking face and the back of the head

export type Asset = {
	id: number,
	name: string,
	creator: string,
	headUp: boolean?,
	flip: boolean?,
	flipFace: boolean?,
}

local HammerAssets = {}

HammerAssets.FOLDER = "HammerModels"

-- Where a size-1 hammer's handle ends, measured from the head centre along
-- the handle (the built-in designs end theirs at about the same place).
HammerAssets.GRIP_END = 6.6

-- The longest a size-1 head may be from face to back; a bigger head shrinks
-- the whole model to fit rather than dwarfing the nail.
HammerAssets.MAX_HEAD = 4.8

HammerAssets.BY_TEMPLATE = {
	rusty = {
		id = 103052886515964,
		name = "Marreta de 1960",
		creator = "nokia3310tijolo3310",
		headUp = true,
	},
	claw = { id = 10427562702, name = "Hammer", creator = "Megxetrs", headUp = true },
	mallet = { id = 10263835174, name = "Maul", creator = "BuriedInASoupCan", headUp = true },
	peen = { id = 4497270666, name = "Hammer Mesh", creator = "serrated_heart", headUp = true },
	sledge = { id = 12403946556, name = "Sledge Hammer", creator = "1lozer12344" },
	framer = {
		id = 136799520531112,
		name = "Construction hammer",
		creator = "jesperx",
		headUp = true,
	},
	thunder = { id = 12869429367, name = "Thunder Hammer", creator = "Eterno_s", headUp = true },
	feather = { id = 92011445685938, name = "Ice Hammer - Fantasy Weapon", creator = "ItsBigEmis" },
	titan = {
		id = 102590133003688,
		name = "Gavel of justice",
		creator = "Antiro63",
		headUp = false,
	},
	clockwork = {
		id = 71605613882307,
		name = "ClockWork hammer",
		creator = "MARKER0R",
		headUp = true,
	},
	starforged = { id = 12116205339, name = "Cylinder.025", creator = "Orwinlandis7" },
	void = { id = 4583094893, name = "Cyber-Hammer V1", creator = "Fauxia", headUp = true },
} :: { [string]: Asset }

return HammerAssets
