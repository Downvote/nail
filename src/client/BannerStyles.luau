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

export type TokenStyle = Style & { order: number }

local BannerStyles = {
	LAYOUT = {
		height = 64,
		padLeft = 24,
		-- the found material's cube (Client.Forge.showCube), about as wide as high
		slabW = 44,
		slabH = 42,
		tokenSide = 52, -- an augment token's picture, in the cube's place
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
		-- the seven past 1 in 3 billion (tools/add_materials4.py)
		Sovereign = {
			rim = { "#FFE0C8", "#FF5A36", "#C8281A", "#FFD27A", "#FF5A36" },
			rimAngle = 0,
			name = "#FFF6F2",
			spark = "#FFD27A",
		},
		Ineffable = {
			rim = { "#E8FCFF", "#36E0FF", "#1E8FC0", "#9AF0FF", "#36E0FF" },
			rimAngle = 0,
			name = "#F4FEFF",
			spark = "#9AF0FF",
		},
		Boundless = {
			rim = { "#FFF4C8", "#FFC21A", "#FF9A1A", "#9AD8FF", "#FFC21A" },
			rimAngle = 0,
			name = "#FFFDF2",
			spark = "#FFE27A",
		},
		Paradox = {
			rim = { "#A6FFE8", "#B8A6FF", "#6A5ACD", "#FFE0A6", "#B8A6FF" },
			rimAngle = 0,
			name = "#FAF8FF",
			spark = "#FFE0A6",
		},
		Unwritten = {
			rim = { "#F3E9C6", "#3D6BFF", "#1E3AA8", "#FFD27A", "#3D6BFF" },
			rimAngle = 0,
			name = "#F4F6FF",
			spark = "#F3E9C6",
		},
		Singular = {
			rim = { "#FFE0F0", "#FF3D9A", "#B0206A", "#FFB8D8", "#FF3D9A" },
			rimAngle = 0,
			name = "#FFF6FA",
			spark = "#FFB8D8",
		},
		Beyond = {
			rim = { "#33FF66", "#36E0FF", "#B8A6FF", "#FF3D9A", "#FFC21A", "#33FF66" },
			rimAngle = 0,
			name = "#FFFFFF",
			spark = "#BFFFD0",
		},
		-- the fourteen past 1 in 100 billion (tools/add_materials5.py)
		Unbound = {
			rim = { "#E8FFC8", "#77FF00", "#3FA800", "#C8FF7A", "#77FF00" },
			rimAngle = 0,
			name = "#F8FFF0",
			spark = "#C8FF7A",
		},
		Timeless = {
			rim = { "#F3E2C0", "#BF9960", "#7A5A2E", "#E8C890", "#BF9960" },
			rimAngle = 0,
			name = "#FFF8EC",
			spark = "#E8C890",
		},
		Skyborne = {
			rim = { "#EAF4FF", "#7FA8D9", "#3E6EA8", "#C8E0FF", "#7FA8D9" },
			rimAngle = 0,
			name = "#F4F9FF",
			spark = "#C8E0FF",
		},
		Abyssal = {
			rim = { "#9AB0FF", "#1F3BBF", "#0E1E6A", "#36E0C8", "#1F3BBF" },
			rimAngle = 0,
			name = "#EEF2FF",
			spark = "#36E0C8",
		},
		Colossal = {
			rim = { "#FFD8A8", "#BF6600", "#7A3A00", "#FFB04A", "#BF6600" },
			rimAngle = 0,
			name = "#FFF6EC",
			spark = "#FFB04A",
		},
		Radiant = {
			rim = { "#FFFFFF", "#FFF200", "#FFC21A", "#FFFBC8", "#FFF200" },
			rimAngle = 0,
			name = "#FFFFF2",
			spark = "#FFFBC8",
		},
		Mirrored = {
			rim = { "#FFFFFF", "#C9D4E3", "#7A8AA0", "#F0F4FA", "#A8B8CC", "#FFFFFF" },
			rimAngle = 0,
			name = "#FFFFFF",
			spark = "#F0F4FA",
		},
		Elder = {
			rim = { "#E8F0B8", "#8FA61C", "#56680E", "#C8D86A", "#8FA61C" },
			rimAngle = 0,
			name = "#FAFCEC",
			spark = "#C8D86A",
		},
		Genesis = {
			rim = { "#FFF0F0", "#FFA6A6", "#E85A6A", "#FFD8C8", "#FFA6A6" },
			rimAngle = 0,
			name = "#FFF8F8",
			spark = "#FFD8C8",
		},
		Worldforged = {
			rim = { "#FFD0A0", "#FF2A00", "#A81800", "#FFA21A", "#FF2A00" },
			rimAngle = 0,
			name = "#FFF4EE",
			spark = "#FFA21A",
		},
		Starforged = {
			rim = { "#EAD0FF", "#A033FF", "#5A14A8", "#FFE27A", "#A033FF" },
			rimAngle = 0,
			name = "#FBF6FF",
			spark = "#FFE27A",
		},
		Eclipse = {
			rim = { "#FFD27A", "#BF00B3", "#1A0A1E", "#FF7AF0", "#FFD27A" },
			rimAngle = 0,
			name = "#FFF4FE",
			spark = "#FFD27A",
		},
		Apex = {
			rim = { "#E0FFF8", "#00FFD0", "#00A88A", "#9AFFEA", "#00FFD0" },
			rimAngle = 0,
			name = "#F0FFFC",
			spark = "#9AFFEA",
		},
		Ultimate = {
			rim = { "#FF1A40", "#FFC21A", "#33FF66", "#36E0FF", "#B8A6FF", "#FF1A40" },
			rimAngle = 0,
			name = "#FFFFFF",
			spark = "#FFD0D8",
		},
		-- the five past 1 in 100 trillion (tools/add_materials6.py)
		Encore = {
			rim = { "#FFF0C0", "#D4AF37", "#7A5E10", "#FFE08A", "#D4AF37" },
			rimAngle = 0,
			name = "#FFFBEE",
			spark = "#FFE08A",
		},
		Afterglow = {
			rim = { "#FFB38A", "#6A4C93", "#2E1A4A", "#FF7A59", "#6A4C93" },
			rimAngle = 0,
			name = "#F6F0FF",
			spark = "#FFB38A",
		},
		Epilogue = {
			rim = { "#D8F0FF", "#0077B6", "#03304E", "#F3E9C6", "#0077B6" },
			rimAngle = 0,
			name = "#F0F8FF",
			spark = "#F3E9C6",
		},
		Evermore = {
			rim = { "#C8FFF4", "#1B998B", "#0B4A42", "#7FE85A", "#1B998B" },
			rimAngle = 0,
			name = "#F0FFFC",
			spark = "#9AF0DC",
		},
		Omega = {
			rim = { "#FFFFFF", "#CDB4DB", "#FFC21A", "#36E0FF", "#FF3D9A", "#FFFFFF" },
			rimAngle = 0,
			name = "#FFFFFF",
			spark = "#F4ECFF",
		},
	} :: { [string]: Style },
	-- the augment tokens (Config.EVERY_TOKEN), by tier: their metal's colours,
	-- light enough to letter in; `order` is the rarity whose sound and glow
	-- a token of that tier lands with (Client.Controllers.RarityBanner)
	tokens = {
		Bronze = {
			rim = { "#F3CFA6", "#B9824F" },
			rimAngle = 90,
			name = "#FFF6EA",
			spark = "#E0A873",
			order = 3,
		},
		Silver = {
			rim = { "#FFFFFF", "#A9B4C2" },
			rimAngle = 90,
			name = "#FFF6EA",
			spark = "#DCE4EC",
			order = 4,
		},
		Gold = {
			rim = { "#FFF0AE", "#E9A92C" },
			rimAngle = 90,
			name = "#FFF6EA",
			spark = "#FFD24A",
			order = 5,
		},
		Prismatic = {
			rim = { "#8FE8F0", "#B9A2FF", "#FFB3D6", "#FFE39A" },
			rimAngle = 0,
			name = "#FFF6EA",
			spark = "#8FE8F0",
			order = 7,
		},
		Snow = {
			rim = { "#FFFFFF", "#7DBDE8" },
			rimAngle = 90,
			name = "#FFF6EA",
			spark = "#BFE4FA",
			order = 4,
		},
	} :: { [string]: TokenStyle },
}

return BannerStyles
