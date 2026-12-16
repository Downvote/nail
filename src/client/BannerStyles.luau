--!strict
-- The find banner's look (RarityBanner), after the "Rarity Banner Designs"
-- reference without its ornaments: just the bars. Everything is in banner
-- pixels, the bar being LAYOUT.height tall; the game scales it with the
-- screen. Each rarity has its rim (a gradient, top to bottom when rimAngle
-- is 90, left to right when 0), its fill, the odds' darker backing and
-- the colours of its lettering and sparkle. The rim is the only border:
-- no inner line, no rim round the odds and no divider between the name
-- and the odds (request: "remove the borders within the outer border").

export type Style = {
	rim: { string },
	rimAngle: number,
	rimWidth: number,
	fill: { string },
	chanceFill: string,
	name: string,
	chance: string,
	spark: string,
}

local BannerStyles = {
	LAYOUT = {
		height = 64,
		edge = 1.5,
		padLeft = 24,
		-- the found material's cube (Client.Forge.showCube), about as wide as high
		slabW = 44,
		slabH = 42,
		slabGap = 12,
		nameSize = 27,
		nameGap = 18,
		chanceH = 46,
		chancePadLeft = 12,
		sparkSize = 24,
		sparkGap = 6,
		chanceSize = 29,
		chancePadRight = 18,
		padRight = 9,
		textStroke = 1.25,
		textShadow = 2,
	},
	styles = {
		Common = {
			rim = { "#D8B490", "#A07A5C" },
			rimAngle = 90,
			rimWidth = 1.5,
			fill = { "#402B25", "#2D1E1A" },
			chanceFill = "#2A1B17",
			name = "#FFF6EA",
			chance = "#F6E8DA",
			spark = "#A88E7C",
		},
		Uncommon = {
			rim = { "#A8EC74", "#4FA032" },
			rimAngle = 90,
			rimWidth = 2.5,
			fill = { "#2E2A1D", "#1F1C13" },
			chanceFill = "#191A10",
			name = "#FFF6EA",
			chance = "#DFF7BE",
			spark = "#8EDC5E",
		},
		Rare = {
			rim = { "#D2ECFF", "#6AA8F0" },
			rimAngle = 90,
			rimWidth = 2.5,
			fill = { "#232A3D", "#181D2C" },
			chanceFill = "#121726",
			name = "#FFF6EA",
			chance = "#DDEEFF",
			spark = "#8CC8FF",
		},
		Epic = {
			rim = { "#E2C0FF", "#9A5CE8" },
			rimAngle = 90,
			rimWidth = 2.5,
			fill = { "#2C2040", "#1E152E" },
			chanceFill = "#170F25",
			name = "#FFF6EA",
			chance = "#EEDCFF",
			spark = "#C99BFF",
		},
		Legendary = {
			rim = { "#FFEB96", "#F2A61E" },
			rimAngle = 90,
			rimWidth = 4.5,
			fill = { "#3B2A17", "#28190C" },
			chanceFill = "#211408",
			name = "#FFF6EA",
			chance = "#FFE59A",
			spark = "#FFD24A",
		},
		Mythic = {
			rim = { "#FF9ADC", "#D08CFF", "#A4B8FF" },
			rimAngle = 0,
			rimWidth = 5,
			fill = { "#341D38", "#231226" },
			chanceFill = "#1B0D1E",
			name = "#FFF6EA",
			chance = "#FFE3F6",
			spark = "#E7B0FF",
		},
		Cosmic = {
			rim = { "#8EE8FF", "#9C7CFF", "#6A5CE8" },
			rimAngle = 0,
			rimWidth = 5,
			fill = { "#1B1A3C", "#100F28" },
			chanceFill = "#0B0A1E",
			name = "#FFF6EA",
			chance = "#DDF6FF",
			spark = "#9FE8FF",
		},
		Ethereal = {
			rim = { "#E2FFF6", "#7FE8D8", "#9FB8FF" },
			rimAngle = 0,
			rimWidth = 5,
			fill = { "#173436", "#0E2224" },
			chanceFill = "#0A1A1C",
			name = "#F4FFFC",
			chance = "#DAFFF6",
			spark = "#A8FFEE",
		},
		Divine = {
			rim = { "#FFFFFF", "#FFE27A", "#F2B23A", "#FFE27A", "#FFFFFF" },
			rimAngle = 0,
			rimWidth = 5,
			fill = { "#3A3016", "#28200C" },
			chanceFill = "#201906",
			name = "#FFFDF4",
			chance = "#FFF3C4",
			spark = "#FFF0A0",
		},
		Transcendent = {
			rim = { "#FFB8F4", "#FFE7A0", "#BFFFD8", "#A8D8FF", "#D8B8FF" },
			rimAngle = 0,
			rimWidth = 5,
			fill = { "#332438", "#221829" },
			chanceFill = "#1A1220",
			name = "#FFFFFF",
			chance = "#FFFFFF",
			spark = "#FFE7A0",
		},
	} :: { [string]: Style },
}

return BannerStyles
