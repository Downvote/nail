"""UiGlowRing: a soft glow round a rounded box, hollow inside (CSS's outer
box-shadow), white, for nine-slicing (SliceCenter 127,127,129,129).

The box's edge is 64 px in from the image's edge with corners of 63 px; the
glow reaches 64 px out from it, a soft (Gaussian) falloff with a little
spread, as the mockups' "0 0 22px 3px" glow round a rarer material's card.
Inside the box it is clear, so a see-through card isn't tinted.

Usage: python3 tools/ui_art/glowring.py [out_dir]   (default assets/textures)
"""
import math
import sys
from pathlib import Path

from PIL import Image

OUT = sys.argv[1] if len(sys.argv) > 1 else str(Path(__file__).resolve().parents[2] / "assets" / "textures")
N = 256
INSET = 64
RADIUS = 63
# the mockup's glow in this image's px (64 px = 25 reference px)
SPREAD = 3 * 64 / 25
SIGMA = 11 * 64 / 25


def outside(x: float, y: float) -> float:
    """Signed distance from the rounded box (positive outside)."""
    cx = min(max(x, INSET + RADIUS), N - INSET - RADIUS)
    cy = min(max(y, INSET + RADIUS), N - INSET - RADIUS)
    return math.hypot(x - cx, y - cy) - RADIUS


img = Image.new("RGBA", (N, N), (255, 255, 255, 0))
px = img.load()
for y in range(N):
    for x in range(N):
        d = outside(x + 0.5, y + 0.5)
        if d <= 0:
            a = 0.0
        else:
            a = 0.5 * math.erfc((d - SPREAD) / (SIGMA * math.sqrt(2)))
            # nothing left at the image's rim
            a *= max(0.0, min(1.0, (INSET - d) / 10))
        px[x, y] = (255, 255, 255, round(255 * a))
img.save(f"{OUT}/UiGlowRing.png")
print("UiGlowRing", img.size)
