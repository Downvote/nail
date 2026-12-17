--!strict
-- The shape each part of the basic hammer takes in a material: "make
-- different materials have different hammer part models, modify to make
-- more from the base hammer". tools/slabs/basichammer.py makes the shapes
-- from the basic hammer's parts (HEAD_FORMS, HANDLE_FORMS, SOCKET_FORMS);
-- "" is the basic part itself. Every shape keeps its part's place on the
-- texture, so any material's look fits any shape.
--
-- A material picks from its family's list (wood leans to rounded heads and
-- tapered handles, metal to peens and spikes, gems to faceted crowns...) by
-- a stable hash of its id, salted per slot, so one family shares a feel and
-- neighbours in it still differ. Client.HammerModel draws the slot's mesh
-- as `<part><form>` (HammerHeadPeen, WornShaftHex, ...), the basic part
-- while that mesh isn't in.
--
-- Pure: a material in, a shape name out.

local Types = require(script.Parent.Parent.Types)

export type Slot = "head" | "handle" | "socket"

local HammerForms = {}

-- Every shape there is, the basic part first (basichammer.py's order).
HammerForms.HEAD = { "", "Round", "Peen", "Cross", "Taper", "Stepped" }
HammerForms.HANDLE = { "", "Hex", "Taper", "Grooved", "Waist" }
HammerForms.SOCKET = { "", "Bell", "Ring", "Crown", "Spike" }

-- Which shapes a family draws from, per slot (a *call*: what reads as
-- that family's tool).
HammerForms.FAMILY = {
	wood = {
		head = { "Round", "Stepped", "" },
		handle = { "", "Taper", "Waist" },
		socket = { "Ring", "", "Bell" },
	},
	stone = {
		head = { "Stepped", "", "Cross" },
		handle = { "Hex", "", "Grooved" },
		socket = { "", "Crown", "Ring" },
	},
	metal = {
		head = { "Peen", "Cross", "" },
		handle = { "Grooved", "Hex", "" },
		socket = { "Spike", "", "Crown" },
	},
	gem = {
		head = { "Taper", "Round", "Peen" },
		handle = { "Hex", "Waist" },
		socket = { "Crown", "Bell" },
	},
	elemental = {
		head = { "Cross", "Taper", "Stepped" },
		handle = { "Waist", "Grooved" },
		socket = { "Spike", "Bell" },
	},
	organic = {
		head = { "Round", "Peen", "" },
		handle = { "Taper", "Waist", "" },
		socket = { "Bell", "Ring" },
	},
	cosmic = {
		head = { "Taper", "Peen", "Stepped" },
		handle = { "Grooved", "Hex", "Waist" },
		socket = { "Crown", "Spike", "Bell" },
	},
} :: { [string]: { [Slot]: { string } } }

local SALT: { [Slot]: string } = { head = "h", handle = "s", socket = "c" }

-- A stable number from a string (FNV-1a, 32 bits). The prime is 2^24 +
-- 403, multiplied in two halves so every step stays exact in a double.
local function hash(text: string): number
	local h = 2166136261
	for i = 1, #text do
		h = bit32.bxor(h, string.byte(text, i))
		h = ((h % 256) * 16777216 + h * 403) % 4294967296
	end
	return h
end

-- The material's own id, without anything after a "+".
local function baseId(id: string): string
	return string.match(id, "^([^+]+)") or id
end

-- The shape slot `slot` of the basic hammer takes in `material`.
function HammerForms.form(material: Types.MaterialDef, slot: Slot): string
	local family = HammerForms.FAMILY[material.family]
	local choices = if family then family[slot] else nil
	if not choices or #choices == 0 then
		return ""
	end
	local h = hash(SALT[slot] .. ":" .. baseId(material.id))
	return choices[h % #choices + 1]
end

function HammerForms.head(material: Types.MaterialDef): string
	return HammerForms.form(material, "head")
end

function HammerForms.handle(material: Types.MaterialDef): string
	return HammerForms.form(material, "handle")
end

function HammerForms.socket(material: Types.MaterialDef): string
	return HammerForms.form(material, "socket")
end

return HammerForms
