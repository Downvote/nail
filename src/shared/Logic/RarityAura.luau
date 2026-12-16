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
--     drifts (Ethereal's stays put but still brightens).
--
-- Request: "The glowing outlines on material tabs are good."

local RIM_COLORS = {
	Cosmic = { "#A66BFF", "#6E8BFF", "#D39BFF" },
	Ethereal = { "#7FE8D8", "#F2FFFC", "#7FC8E8" },
	Divine = { "#FFE27A", "#FFF8D8", "#FFB347" },
	Transcendent = { "#FFB8F4", "#C9B8FF", "#9FE8FF", "#FFF0A8", "#FFB8F4" },
}

local RarityAura = {}

export type Aura = {
	level: number, -- 0 (Common) .. 9 (Transcendent)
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
	local many = RIM_COLORS[def.id]
	return {
		level = level,
		color = def.color,
		slabGlow = if level >= 2 then 0.1 + level * 0.04 else nil,
		wash = if level >= 3 then 0.16 + 0.02 * level else nil,
		washTop = 0.62,
		outer = if level >= 4 then 0.32 else nil,
		outerSize = 25,
		rimColors = if many then many elseif level >= 2 then { def.color } else nil,
		rimWidth = if many then 2.2 else 1.6,
		rimAlpha = if many then 1 else math.min(1, 0.5 + 0.05 * (level - 2)),
		pulse = level >= 5,
		drift = if level < 6
			then 0
			elseif def.id == "Transcendent" then 26
			elseif def.id == "Ethereal" then 0
			else 12,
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
