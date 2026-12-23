--!strict
-- How strongly a material card shows its rarity (the mockups' M2): the
-- rarer, the more it glows. Pure numbers per rarity, so the specs can
-- check them; Screens.MaterialsPage draws them.
--
--   level 2+ (Rare up): a soft glow of the rarity's colour behind the slab
--     and a thin rim of it just inside the card's edge;
--   level 3+ (Epic up): a wash of the colour rising from the card's foot;
--   level 4+ (Legendary up): a soft glow round the whole card;
--   level 5+ (Mythic up): the glows breathe;
--   level 6+ (Cosmic up): a thicker rim of several colours whose hue
--     drifts (Ethereal's, Celestial's and Eternal's stay put but still
--     brighten).
--
-- The glows stop growing at level 9 (Celestial): past it, with 25
-- rarities (request: "make more rarities in between the materials"), they
-- would pass 0.5 and wash out the card (39 since 1 in 100 trillion, 44 since
-- 1 in a quadrillion); the rarer ones show it in their
-- rims and how far those drift instead.
--
-- Request: "The glowing outlines on material tabs are good."

local RIM_COLORS = {
	Cosmic = { "#A66BFF", "#6E8BFF", "#D39BFF" },
	Astral = { "#7C8CFF", "#C8D0FF", "#5A6AE0" },
	Ethereal = { "#7FE8D8", "#F2FFFC", "#7FC8E8" },
	Celestial = { "#8FD8FF", "#F0FAFF", "#6AA8F0" },
	Divine = { "#FFE27A", "#FFF8D8", "#FFB347" },
	Exalted = { "#FF9466", "#FFE0C8", "#FFD27A" },
	Transcendent = { "#FFB8F4", "#C9B8FF", "#9FE8FF", "#FFF0A8", "#FFB8F4" },
	Eternal = { "#F3E9C6", "#FFFFFF", "#D8C08A", "#FFFFFF", "#F3E9C6" },
	Primordial = { "#5EE08A", "#D8FFE0", "#2FA860", "#A8F0C0" },
	Infinite = { "#FF6FD8", "#B070FF", "#6FB8FF", "#FFD0F2", "#FF6FD8" },
	Absolute = { "#C6FF4F", "#FFE27A", "#7FE85A", "#F0FFD0", "#C6FF4F" },
	Omnipotent = { "#FFFFFF", "#FFB8F4", "#A8D8FF", "#BFFFD8", "#FFE7A0", "#FFFFFF" },
	-- the seven past 1 in 3 billion (tools/add_materials4.py)
	Sovereign = { "#FF5A36", "#FFD27A", "#C8281A", "#FFE0C8", "#FF5A36" },
	Ineffable = { "#36E0FF", "#E8FCFF", "#1E8FC0", "#9AF0FF", "#36E0FF" },
	Boundless = { "#FFC21A", "#FFF4C8", "#FF9A1A", "#9AD8FF", "#FFC21A" },
	Paradox = { "#B8A6FF", "#FFE0A6", "#6A5ACD", "#A6FFE8", "#B8A6FF" },
	Unwritten = { "#3D6BFF", "#F3E9C6", "#1E3AA8", "#FFD27A", "#3D6BFF" },
	Singular = { "#FF3D9A", "#FFE0F0", "#B0206A", "#FFB8D8", "#FF3D9A" },
	Beyond = { "#33FF66", "#36E0FF", "#B8A6FF", "#FF3D9A", "#FFC21A", "#33FF66" },
	-- the fourteen past 1 in 100 billion (tools/add_materials5.py)
	Unbound = { "#77FF00", "#E8FFC8", "#3FA800", "#C8FF7A", "#77FF00" },
	Timeless = { "#BF9960", "#F3E2C0", "#7A5A2E", "#E8C890", "#BF9960" },
	Skyborne = { "#7FA8D9", "#EAF4FF", "#3E6EA8", "#C8E0FF", "#7FA8D9" },
	Abyssal = { "#1F3BBF", "#9AB0FF", "#0E1E6A", "#36E0C8", "#1F3BBF" },
	Colossal = { "#BF6600", "#FFD8A8", "#7A3A00", "#FFB04A", "#BF6600" },
	Radiant = { "#FFF200", "#FFFFFF", "#FFC21A", "#FFFBC8", "#FFF200" },
	Mirrored = { "#FFFFFF", "#C9D4E3", "#7A8AA0", "#F0F4FA", "#A8B8CC", "#FFFFFF" },
	Elder = { "#8FA61C", "#E8F0B8", "#56680E", "#C8D86A", "#8FA61C" },
	Genesis = { "#FFA6A6", "#FFF0F0", "#E85A6A", "#FFD8C8", "#FFA6A6" },
	Worldforged = { "#FF2A00", "#FFD0A0", "#A81800", "#FFA21A", "#FF2A00" },
	Starforged = { "#A033FF", "#EAD0FF", "#5A14A8", "#FFE27A", "#A033FF" },
	Eclipse = { "#FFD27A", "#BF00B3", "#1A0A1E", "#FF7AF0", "#FFD27A" },
	Apex = { "#00FFD0", "#E0FFF8", "#00A88A", "#9AFFEA", "#00FFD0" },
	Ultimate = { "#FF1A40", "#FFC21A", "#33FF66", "#36E0FF", "#B8A6FF", "#FF1A40" },
	-- the five past 1 in 100 trillion (tools/add_materials6.py)
	Encore = { "#D4AF37", "#FFF0C0", "#7A5E10", "#FFE08A", "#D4AF37" },
	Afterglow = { "#6A4C93", "#FFB38A", "#2E1A4A", "#FF7A59", "#6A4C93" },
	Epilogue = { "#0077B6", "#D8F0FF", "#03304E", "#F3E9C6", "#0077B6" },
	Evermore = { "#1B998B", "#C8FFF4", "#0B4A42", "#7FE85A", "#1B998B" },
	Omega = { "#FFFFFF", "#CDB4DB", "#FFC21A", "#36E0FF", "#FF3D9A", "#FFFFFF" },
}

-- How far each rim's hue sways (degrees), from Cosmic up; 12 if not named.
local DRIFT = {
	Ethereal = 0,
	Celestial = 0,
	Eternal = 0,
	Transcendent = 26,
	Absolute = 18,
	Infinite = 26,
	Omnipotent = 30,
	Sovereign = 14,
	Ineffable = 22,
	Boundless = 18,
	Paradox = 34,
	Unwritten = 10,
	Singular = 26,
	Beyond = 36,
	Unbound = 16,
	Timeless = 8,
	Skyborne = 14,
	Abyssal = 20,
	Colossal = 10,
	Radiant = 12,
	Mirrored = 6,
	Elder = 8,
	Genesis = 18,
	Worldforged = 14,
	Starforged = 24,
	Eclipse = 20,
	Apex = 16,
	Ultimate = 40,
	Encore = 12,
	Afterglow = 16,
	Epilogue = 10,
	Evermore = 14,
	Omega = 44,
}

-- The level the glows stop growing at (Celestial's).
local GLOW_CAP = 9

local RarityAura = {}

export type Aura = {
	level: number, -- 0 (Common) .. 43 (Omega)
	color: string, -- the rarity's own colour
	slabGlow: number?, -- the glow behind the slab: its middle's opacity
	wash: number?, -- the wash at the card's foot: its opacity there
	washTop: number, -- how far up (0..1 of the card) the wash fades out
	outer: number?, -- the glow round the card: its opacity
	outerSize: number, -- how far it reaches past the card (reference px)
	rimColors: { string }?, -- the rim's colours, top-left to bottom-right
	rimWidth: number, -- reference px
	rimAlpha: number, -- 0..1
	pulse: boolean, -- the glows breathe
	drift: number, -- how far the rim's hue sways (degrees)
	period: number, -- one breath (s)
	driftPeriod: number, -- one sway of the hue (s)
}

RarityAura.PERIOD = 2.4
RarityAura.DRIFT_PERIOD = 4.8
RarityAura.BRIGHTEN = 0.18 -- the rim's extra brightness at a breath's top

-- `rarities`: Config.RARITIES (ordered, each with an id, an order from 1
-- and a colour); `id`: the card's rarity.
function RarityAura.of(rarities: { { id: string, order: number, color: string } }, id: string): Aura
	local def = rarities[1]
	for _, r in rarities do
		if r.id == id then
			def = r
		end
	end
	local level = def.order - 1
	local glow = math.min(level, GLOW_CAP)
	local many = RIM_COLORS[def.id]
	return {
		level = level,
		color = def.color,
		slabGlow = if level >= 2 then 0.1 + glow * 0.04 else nil,
		wash = if level >= 3 then 0.16 + 0.02 * glow else nil,
		washTop = 0.62,
		outer = if level >= 4 then 0.32 else nil,
		outerSize = 25,
		rimColors = if many then many elseif level >= 2 then { def.color } else nil,
		rimWidth = if many then 2.2 else 1.6,
		rimAlpha = if many then 1 else math.min(1, 0.5 + 0.05 * (glow - 2)),
		pulse = level >= 5,
		drift = if level < 6 then 0 else DRIFT[def.id] or 12,
		period = RarityAura.PERIOD,
		driftPeriod = RarityAura.DRIFT_PERIOD,
	}
end

-- A breath at time `t` (s), shifted by `phase` (radians): 0..1.
function RarityAura.breath(aura: Aura, t: number, phase: number): number
	if not aura.pulse then
		return 1
	end
	return 0.5 + 0.5 * math.sin(2 * math.pi * t / aura.period + phase)
end

-- The glows' strength (times their own opacity) at breath `p`: the glow
-- round the card from 0.55 to 1, the slab's from 0.7 to 1.
function RarityAura.glows(aura: Aura, p: number): (number, number)
	if not aura.pulse then
		return 1, 1
	end
	return 0.55 + 0.45 * p, 0.7 + 0.3 * p
end

-- The rim's hue shift (degrees) and brightness (times) at time `t`.
function RarityAura.tone(aura: Aura, t: number, phase: number, p: number): (number, number)
	if aura.level < 6 then
		return 0, 1
	end
	local shift = aura.drift * math.sin(2 * math.pi * t / aura.driftPeriod + phase)
	return shift, 1 + RarityAura.BRIGHTEN * p
end

return RarityAura
