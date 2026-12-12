"""Which slab on which reference sheet each material's texture comes from.

Sheets (the user's reference images, see README.md):
    A  Material Slab Reference              (10 x 5, upright slabs)
    B  Hammering Game - Material Slab Reference (50)   (3/4 view, numbered)
    C  Material Slab Reference (50 Examples)            (grouped)
    D  Hammering Game - Material Reference (50)

A source is (sheet, x, y): the top-left corner of the slab on the sheet,
roughly; the nearest slab found there is used.

Fields:
    src      the slab the texture grows from
    extra    more slabs of the same stuff, colour-matched to src, so the
             texture has more to draw on
    tint     (hex, strength) pull the colours toward this, 0..1
    motif    (fx0, fy0, fx1, fy1) of src's face: a feature (a rune, a
             fossil, a moon) kept whole and placed on the plank a few
             times, never cut up by the stitching
    motifs   extra features from other slabs: ((sheet, x, y), rect)
    grain    "x" to turn the slab so its strokes run along the plank
    patch    stitching patch size, as a fraction of the face (default 0.42)
    bricks   lay the surface out as running-bond bricks
    glow     keep bright, saturated light (cracks, runes) from being
             flattened with the lighting
"""

SPEC = {
    "balsa": {"src": ("B", 189, 66)},
    "pine": {"src": ("A", 141, 89), "grain": "x"},
    "oak": {"src": ("B", 32, 67)},
    "brick": {"src": ("B", 1076, 67), "tint": ("#B0614A", 0.8), "bricks": True},
    "concrete": {"src": ("A", 144, 277), "extra": [("D", 640, 78)]},
    "granite": {"src": ("A", 283, 277), "extra": [("B", 929, 67)]},
    "steel": {"src": ("A", 838, 455)},
    "titanium": {"src": ("A", 978, 454)},
    "obsidian": {"src": ("B", 336, 241), "glow": True},
    "adamantite": {"src": ("B", 784, 415)},
    "marble": {"src": ("D", 935, 76), "extra": [("A", 562, 277)]},
    "silver": {"src": ("A", 561, 455)},
    "quartz": {"src": ("A", 143, 633)},
    "coral": {"src": ("B", 484, 582)},
    "gold": {"src": ("A", 698, 455)},
    "amethyst": {"src": ("A", 283, 633)},
    "fossil": {
        "src": ("B", 186, 240),
        "tint": ("#C9B48E", 0.7),
        "motifs": [(("A", 1257, 277), (0.12, 0.1, 0.9, 0.86)), (("D", 1234, 77), (0.3, 0.05, 0.95, 0.55))],
    },
    "ice": {"src": ("A", 144, 814), "extra": [("B", 782, 581)]},
    "emerald": {"src": ("A", 563, 632)},
    "runestone": {
        "src": ("B", 1223, 68),
        "tint": ("#6E7A8C", 0.5),
        "glow": True,
        "motifs": [
            (("A", 981, 277), (0.25, 0.18, 0.78, 0.8)),
            (("B", 632, 748), (0.2, 0.12, 0.8, 0.8)),
            (("C", 1399, 87), (0.1, 0.08, 0.9, 0.9)),
        ],
    },
    "sapphire": {"src": ("A", 423, 632)},
    "ruby": {"src": ("A", 701, 632)},
    "damascus": {"src": ("A", 1118, 455), "grain": "x"},
    "enchantedbark": {"src": ("A", 563, 84), "patch": 0.6},
    "magma": {"src": ("A", 562, 813), "glow": True, "extra": [("B", 1229, 581)]},
    "topaz": {"src": ("A", 840, 632)},
    "moonwood": {
        "src": ("B", 189, 66),
        "tint": ("#B8C6E8", 0.85),
        "motifs": [(("B", 483, 749), (0.2, 0.12, 0.75, 0.82))],
    },
    "meteorite": {"src": ("D", 1384, 262), "glow": True},
    "cluster": {"src": ("B", 935, 413)},
    "lightning": {"src": ("A", 701, 813), "glow": True},
    "lunar": {"src": ("A", 1396, 632), "motif": (0.15, 0.08, 0.75, 0.6)},
    "mithril": {"src": ("A", 561, 455), "tint": ("#9FD8FF", 0.65)},
    "opal": {"src": ("A", 979, 632)},
    "livingwood": {"src": ("A", 982, 89), "glow": True, "motif": (0.2, 0.15, 0.8, 0.75)},
    "orichalcum": {"src": ("A", 283, 455)},
    "frostheart": {"src": ("A", 283, 813), "motif": (0.12, 0.12, 0.88, 0.88)},
    "prism": {"src": ("A", 1259, 632)},
    "molten": {"src": ("A", 423, 811), "glow": True},
    "soulsteel": {
        "src": ("A", 145, 455),
        "tint": ("#3A4A5A", 0.75),
        "glow": True,
        "motifs": [(("B", 782, 748), (0.2, 0.1, 0.8, 0.85))],
    },
    "aether": {"src": ("D", 36, 792)},
    "celestial": {"src": ("A", 981, 813), "glow": True, "motif": (0.1, 0.15, 0.9, 0.85)},
    "void": {"src": ("A", 1261, 814), "glow": True, "motif": (0.15, 0.2, 0.85, 0.85)},
    "starlight": {"src": ("C", 1276, 449), "glow": True, "motif": (0.2, 0.15, 0.8, 0.8)},
    "nebula": {"src": ("B", 1229, 748), "glow": True},
    "heartwood": {"src": ("A", 701, 84), "patch": 0.6},
    "golemstone": {"src": ("A", 1118, 278), "patch": 0.5},
    "guardianiron": {"src": ("C", 656, 624), "patch": 0.5},
    "serpentcrystal": {"src": ("D", 190, 620), "tint": ("#8A7AFF", 0.7)},
    "dragonscale": {"src": ("A", 1122, 814)},
    "titanobsidian": {"src": ("C", 1401, 449), "glow": True},
}

SHEETS = {
    "A": "50c69efc-image.png",
    "B": "b6386f4f-image.png",
    "C": "ff2fe674-image.png",
    "D": "7b3f5c4f-image.png",
}

# The flat of a slab's face inside its box on each sheet (fractions): the
# bevels, the lit edges and the thickness below are left out.
FACE = {
    "A": (0.1, 0.08, 0.85, 0.84),
    "B": (0.08, 0.08, 0.92, 0.78),
    "C": (0.1, 0.08, 0.86, 0.84),
    "D": (0.1, 0.08, 0.86, 0.84),
}
