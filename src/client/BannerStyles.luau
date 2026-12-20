--!strict
-- The find banner's look (RarityBanner), after the "Rarity Banner Designs"
-- reference without its ornaments: just the bars. Everything is in banner
-- pixels, the bar being LAYOUT.height tall; the game scales it with the
-- screen. The bar sits on a soft dark featherbox with no border (request:
-- "Could the top rarity box be featherboxed instead of a bordered box?"),
-- so each rarity's rim colours (a gradient, top to bottom when rimAngle is
-- 90, left to right when 0) now tint the odds' lettering; it also has the
-- colours of the name and the sparkle.

export type Style = {
	rim: { string },
	rimAngle: number,
	name: string,
	spark: string,
}

local BannerStyles = {
	LAYOUT = {
		height = 64,
		padLeft = 24,
		-- the found material's cube (Client.Forge.showCube), about as wide as high
		slabW = 44,
		slabH = 42,
		slabGap = 12,
		nameSize = 27,
		nameGap = 18,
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
			name = "#FFF6EA",
			spark = "#A88E7C",
		},
		Uncommon = {
			rim = { "#A8EC74", "#4FA032" },
			rimAngle = 90,
			name = "#FFF6EA",
			spark = "#8EDC5E",
		},
		Rare = {
			rim = { "#D2ECFF", "#6AA8F0" },
			rimAngle = 90,
			name = "#FFF6EA",
			spark = "#8CC8FF",
		},
		Epic = {
			rim = { "#E2C0FF", "#9A5CE8" },
			rimAngle = 90,
			name = "#FFF6EA",
			spark = "#C99BFF",
		},
		Legendary = {
			rim = { "#FFEB96", "#F2A61E" },
			rimAngle = 90,
			name = "#FFF6EA",
			spark = "#FFD24A",
		},
		Mythic = {
			rim = { "#FF9ADC", "#D08CFF", "#A4B8FF" },
			rimAngle = 0,
			name = "#FFF6EA",
			spark = "#E7B0FF",
		},
		Cosmic = {
			rim = { "#8EE8FF", "#9C7CFF", "#6A5CE8" },
			rimAngle = 0,
			name = "#FFF6EA",
			spark = "#9FE8FF",
		},
		Astral = {
			rim = { "#C8D0FF", "#7C8CFF", "#5A6AE0" },
			rimAngle = 0,
			name = "#F6F7FF",
			spark = "#A8B4FF",
		},
		Ethereal = {
			rim = { "#E2FFF6", "#7FE8D8", "#9FB8FF" },
			rimAngle = 0,
			name = "#F4FFFC",
			spark = "#A8FFEE",
		},
		Celestial = {
			rim = { "#E8F8FF", "#8FD8FF", "#6AA8F0" },
			rimAngle = 0,
			name = "#F6FCFF",
			spark = "#B8E8FF",
		},
		Divine = {
			rim = { "#FFFFFF", "#FFE27A", "#F2B23A", "#FFE27A", "#FFFFFF" },
			rimAngle = 0,
			name = "#FFFDF4",
			spark = "#FFF0A0",
		},
		Exalted = {
			rim = { "#FFE0C8", "#FF9466", "#FFD27A" },
			rimAngle = 0,
			name = "#FFF8F0",
			spark = "#FFC09A",
		},
		Transcendent = {
			rim = { "#FFB8F4", "#FFE7A0", "#BFFFD8", "#A8D8FF", "#D8B8FF" },
			rimAngle = 0,
			name = "#FFFFFF",
			spark = "#FFE7A0",
		},
		Eternal = {
			rim = { "#FFFFFF", "#F3E9C6", "#D8C08A", "#F3E9C6", "#FFFFFF" },
			rimAngle = 0,
			name = "#FFFDF6",
			spark = "#FFF3D0",
		},
		Primordial = {
			rim = { "#D8FFE0", "#5EE08A", "#2FA860", "#A8F0C0" },
			rimAngle = 0,
			name = "#F4FFF6",
			spark = "#9CF0B8",
		},
		Infinite = {
			rim = { "#FFD0F2", "#FF6FD8", "#B070FF", "#6FB8FF", "#FF6FD8" },
			rimAngle = 0,
			name = "#FFF4FC",
			spark = "#FFA8E8",
		},
		Absolute = {
			rim = { "#F0FFD0", "#C6FF4F", "#7FE85A", "#FFE27A", "#C6FF4F" },
			rimAngle = 0,
			name = "#FCFFF2",
			spark = "#E0FF9A",
		},
		Omnipotent = {
			rim = { "#FFFFFF", "#FFB8F4", "#A8D8FF", "#BFFFD8", "#FFE7A0", "#FFFFFF" },
			rimAngle = 0,
			name = "#FFFFFF",
			spark = "#FFFFFF",
		},
	} :: { [string]: Style },
}

return BannerStyles
