--!strict
-- What each painted texture in assets/textures is, as its manifest
-- (assets/textures/textures.json) records it. Plain data, so the tests can
-- check it against the manifest; Shared.Textures turns it into
-- MaterialVariants and Decals once the images are uploaded.

-- A tiling surface: the built-in material it builds on (an Enum.Material
-- name), how many studs one tile of the image covers, and whether its tiles
-- scatter (Organic) or repeat in a grid (Regular).
export type Surface = { base: string, studs: number, organic: boolean }

local TextureSpecs = {}

TextureSpecs.SURFACES = {
	StoneBrick = { base = "Brick", studs = 4, organic = false },
	StoneBrickLight = { base = "Brick", studs = 6, organic = false },
	Cobble = { base = "Cobblestone", studs = 6, organic = true },
	StoneFace = { base = "Slate", studs = 4, organic = true },
	BenchStone = { base = "Slate", studs = 4, organic = true },
	FloorFlags = { base = "Slate", studs = 8, organic = true },
	FloorTiles = { base = "Slate", studs = 8, organic = false },
	FloorDiamond = { base = "Slate", studs = 6, organic = false },
	WoodGrain = { base = "Wood", studs = 4, organic = false },
	WoodPlanks = { base = "WoodPlanks", studs = 4, organic = false },
	FloorWood = { base = "WoodPlanks", studs = 5, organic = false },
	WoodCrate = { base = "WoodPlanks", studs = 4, organic = false },
	Bark = { base = "Wood", studs = 4, organic = true },
	RoofRed = { base = "RoofShingles", studs = 4, organic = false },
	RoofBlue = { base = "RoofShingles", studs = 4, organic = false },
	RoofDark = { base = "RoofShingles", studs = 4, organic = false },
	MetalIron = { base = "Metal", studs = 4, organic = false },
	MetalDark = { base = "Metal", studs = 4, organic = false },
	MetalGold = { base = "Metal", studs = 4, organic = false },
	MetalSteel = { base = "Metal", studs = 4, organic = false },
	IronForged = { base = "Metal", studs = 4, organic = true },
	Foliage = { base = "Grass", studs = 6, organic = true },
	Grass = { base = "Grass", studs = 4, organic = true },
	ClothRed = { base = "Fabric", studs = 4, organic = true },
	ClothCream = { base = "Fabric", studs = 4, organic = true },
} :: { [string]: Surface }

-- Images laid on one face of a part with a Decal.
TextureSpecs.DECALS = {
	"DecalDirt",
	"DecalMoss",
	"DecalRubble",
	"DecalCracks",
	"DecalSoot",
	"EndGrain",
	"BannerAnvil",
} :: { string }

-- Particle and billboard sprites.
TextureSpecs.SPRITES = {
	"FxGlow",
	"FxSparkle",
	"FxBurst",
	"FxSmokePuff",
	"FxSmokeWisp",
	"FxEmber",
	-- white, tinted per material (Shared.MaterialFx)
	"FxDot",
	"FxTwinkle",
	"FxFlame",
	"FxMist",
	"FxPetal",
	"FxLeaf",
	"FxFlake",
	"FxBubble",
} :: { string }

-- Art for the interface: nine-slice panels and banners, and the menus' icon
-- atlas (tools/icons).
TextureSpecs.UI = {
	"UiBannerCream",
	"UiBannerRed",
	"UiPanelStone",
	"UiPanelWood",
	"UiShade",
	"UiShadeRound",
	"IconAtlas",
	-- the mockups' surfaces (Client.Skin) and the Market's shelves and tags
	"UiWood",
	"UiWoodDark",
	"UiBrass",
	"UiShelf",
	"UiTag",
	"UiGlowRing",
	-- the seven UI references' art (tools/ui_art): plates, banners, props
	"RefPillGold",
	"RefPillWood",
	"RefPillGreen",
	"RefPillGrey",
	"RefBanner",
	"RefBannerFoot",
	"RefRibbon",
	"RefCard",
	"RefRarityBanner",
	"RefStrike",
	"RefAuto",
	"RefPrizeRibbon",
	"RefChalkboard",
	"RefAwning",
	"RefShelf",
	"RefTitlePotion",
	"RefTitleAnvil",
	"RefSwooshPotions",
	"RefSwooshMaterials",
	"RefSwooshWheel",
	"RefPropCrate",
	"RefPropAnvilStump",
	"RefPropHotAnvil",
	"RefPropAnvilHammer",
	"RefPropStumpAnvil",
	"RefPackStarter",
	"RefPackBundle",
	"RefPassCrown",
	"RefPassHourglass",
	"RefPassPotion",
	"RefPassStall",
	"RefIconRetry",
	"RefIconHammerRetry",
	"RefPrizeWings",
	"RefWheelPointer",
	"RefBlueprint",
	"RefComboFlame",
	"RefIconCoin",
	"RefIconMouse",
} :: { string }

-- Wide paintings shown whole on a SurfaceGui (the view over the courtyard wall).
TextureSpecs.BACKDROPS = { "Backdrop" } :: { string }

-- White overlays that drift across live materials as tinted Textures
-- (Shared.MaterialLive, Client.LiveLook).
TextureSpecs.OVERLAYS = { "LiveCloud", "LiveBlobs", "LiveSpecks" } :: { string }

return TextureSpecs
