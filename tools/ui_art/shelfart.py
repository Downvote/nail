"""Shelf sprite sheet and parchment tag for the Market page (mockup M3a).

Draws assets/textures/UiShelf.png and UiTag.png from the wood and parchment
textures next to this script, the way the mockup drew them in the browser.

Usage: python3 tools/ui_art/shelfart.py [out_dir]   (default assets/textures)
"""
import sys
from pathlib import Path
from PIL import Image, ImageDraw, ImageFilter, ImageChops

ART = Path(__file__).resolve().parent
OUT = sys.argv[1] if len(sys.argv) > 1 else str(ART.parents[1] / "assets" / "textures")
K = 3  # sprite px per mockup px

W, D, IN, FH = 190, 34, 13, 17
PAD = 16
# sprite frame in mockup px, relative to the bottle's foot (footY = 0, cx = 0)
YB = -D * 0.52
YF = D * 0.48
TOP = YB - 2
BOTTOM = YF + 69
LEFT = -W / 2 - PAD
SW, SH = W + 2 * PAD, BOTTOM - TOP


def px(x, y):
    return ((x - LEFT) * K, (y - TOP) * K)


def tex_layer(img, size, ox, oy, w, h):
    """The texture drawn at `size` mockup px wide, offset (ox, oy), over a w x h box (sprite px)."""
    t = img.resize((round(size * K), round(size * K * img.height / img.width)), Image.LANCZOS)
    out = Image.new("RGB", (int(w), int(h)))
    tw, th = t.size
    sx, sy = int(ox * K), int(oy * K)
    for yy in range(sy % th - th, int(h), th):
        for xx in range(sx % tw - tw, int(w), tw):
            out.paste(t, (xx, yy))
    return out


def vgrad(w, h, stops):
    """Vertical RGBA gradient; stops: [(t, (r,g,b,a))]."""
    g = Image.new("RGBA", (w, h))
    p = g.load()
    for y in range(h):
        t = y / max(1, h - 1)
        for i in range(len(stops) - 1):
            t0, c0 = stops[i]
            t1, c1 = stops[i + 1]
            if t0 <= t <= t1:
                u = (t - t0) / max(1e-6, t1 - t0)
                c = tuple(round(c0[j] + (c1[j] - c0[j]) * u) for j in range(4))
                break
        else:
            c = stops[-1][1] if t > stops[-1][0] else stops[0][1]
        for x in range(w):
            p[x, y] = c
    return g


def over(base, layer, pos=(0, 0), mask=None):
    tmp = Image.new("RGBA", base.size, (0, 0, 0, 0))
    if mask is not None:
        a = ImageChops.multiply(layer.getchannel("A"), mask)
        layer = layer.copy()
        layer.putalpha(a)
    tmp.paste(layer, pos)
    return Image.alpha_composite(base, tmp)


def shelf(i):
    wood = Image.open(f"{ART}/wood_shelf.png").convert("RGB")
    im = Image.new("RGBA", (round(SW * K), round(SH * K)), (0, 0, 0, 0))
    x0 = -W / 2
    # wall shadow: ellipse 52% x 60% of a (W+32) x 58 box, centred at its top
    bw, bh = (W + 32) * K, 58 * K
    sh = Image.new("RGBA", (int(bw), int(bh)), (0, 0, 0, 0))
    sp = sh.load()
    rx, ry = 0.52 * bw, 0.60 * bh
    for y in range(int(bh)):
        for x in range(int(bw)):
            d = ((x - bw / 2) / rx) ** 2 + (y / ry) ** 2
            d = d ** 0.5
            if d < 1:
                sp[x, y] = (8, 3, 1, round(255 * 0.55 * (1 - d)))
    im = over(im, sh, tuple(int(v) for v in px(x0 - 16, YF + FH - 6)))
    # brackets and their bolts
    for f in (0.19, 0.81):
        bx = x0 + W * f
        bwk, bhk = 10 * K, 34 * K
        br = Image.new("RGBA", (bwk, bhk), (0, 0, 0, 0))
        g = Image.new("RGBA", (bwk, bhk))
        gp = g.load()
        cols = [(0, (0x7A, 0x72, 0x69)), (0.55, (0x43, 0x3D, 0x37)), (1, (0x2A, 0x26, 0x22))]
        for x in range(bwk):
            t = x / (bwk - 1)
            for j in range(2):
                (t0, c0), (t1, c1) = cols[j], cols[j + 1]
                if t0 <= t <= t1:
                    u = (t - t0) / (t1 - t0)
                    c = tuple(round(c0[q] + (c1[q] - c0[q]) * u) for q in range(3))
            for y in range(bhk):
                gp[x, y] = c + (255,)
        m = Image.new("L", (bwk, bhk), 0)
        ImageDraw.Draw(m).polygon([(0, 0), (bwk, 0), (bwk, bhk), (0.3 * bwk, bhk), (0, 0.26 * bhk)], fill=255)
        br.paste(g, (0, 0), m)
        shadow = Image.new("RGBA", br.size, (0, 0, 0, 0))
        shadow.putalpha(br.getchannel("A").point(lambda a: int(a * 0.45)))
        shadow = shadow.filter(ImageFilter.GaussianBlur(K))
        pos = tuple(int(v) for v in px(bx - 5, YF + FH - 3))
        im = over(im, shadow, (pos[0], pos[1] + 2 * K))
        im = over(im, br, pos)
        # bolt
        r = 2 * K
        bolt = Image.new("RGBA", (2 * r + 2, 2 * r + 2), (0, 0, 0, 0))
        bp = bolt.load()
        for y in range(2 * r + 2):
            for x in range(2 * r + 2):
                dx, dy = x - r - 0.5, y - r - 0.5
                if dx * dx + dy * dy <= r * r:
                    t = (((x - 0.72 * r) ** 2 + (y - 0.6 * r) ** 2) ** 0.5) / (2 * r)
                    c = (int(243 - 200 * min(1, t * 1.3)),) * 3
                    bp[x, y] = (c[0], c[1] - 4, c[2] - 10, 255)
        bpos = tuple(int(v) for v in px(bx - 2, YF + FH + 2))
        im = over(im, bolt, bpos)
    # the top: trapezoid, darker toward the wall, lit at the front
    tw, th = int(W * K), int((YF - YB) * K)
    top = tex_layer(wood, 420, -i * 67, -30 - i * 11, tw, th).convert("RGBA")
    top = Image.alpha_composite(top, vgrad(tw, th, [(0, (20, 8, 2, 140)), (0.35, (20, 8, 2, 56)), (0.85, (255, 214, 160, 26)), (1, (255, 230, 190, 56))]))
    m = Image.new("L", (tw, th), 0)
    ImageDraw.Draw(m).polygon([(IN * K, 0), (tw - IN * K, 0), (tw, th), (0, th)], fill=255)
    m = m.filter(ImageFilter.GaussianBlur(0.6))
    top.putalpha(m)
    im = over(im, top, tuple(int(v) for v in px(x0, YB)))
    # the dark seam where the top meets the wall
    seam = Image.new("RGBA", (int((W - 2 * IN) * K), 3 * K), (10, 4, 1, 153)).filter(ImageFilter.GaussianBlur(K * 0.6))
    im = over(im, seam, tuple(int(v) for v in px(x0 + IN, YB - 1)))
    # front face, lit lip, darker ends, rounded bottom corners, small drop shadow
    fw, fh = int(W * K), int(FH * K)
    face = tex_layer(wood, 420, -i * 67 - 40, -150, fw, fh).convert("RGBA")
    lip = 2 / FH
    face = Image.alpha_composite(face, vgrad(fw, fh, [(0, (255, 226, 180, 102)), (lip, (255, 226, 180, 26)), (2 * lip, (0, 0, 0, 26)), (1, (0, 0, 0, 102))]))
    ends = Image.new("RGBA", (fw, fh), (0, 0, 0, 0))
    ep = ends.load()
    e = 7 * K
    for x in range(fw):
        d = min(x, fw - 1 - x)
        if d < e:
            a = round(255 * 0.35 * (1 - d / e))
            for y in range(fh):
                ep[x, y] = (0, 0, 0, a)
    face = Image.alpha_composite(face, ends)
    m = Image.new("L", (fw, fh), 0)
    ImageDraw.Draw(m).rounded_rectangle([0, -6 * K, fw - 1, fh - 1], radius=5 * K, fill=255)
    face.putalpha(m)
    fpos = tuple(int(v) for v in px(x0, YF))
    ds = Image.new("RGBA", face.size, (0, 0, 0, 0))
    ds.putalpha(m.point(lambda a: int(a * 0.4)))
    ds = ds.filter(ImageFilter.GaussianBlur(1.5 * K))
    im = over(im, ds, (fpos[0], fpos[1] + 2 * K))
    im = over(im, face, fpos)
    return im


sheets = [shelf(i) for i in (1, 2, 3)]
w, h = sheets[0].size
sheet = Image.new("RGBA", (w, h * 3), (0, 0, 0, 0))
for i, s in enumerate(sheets):
    sheet.paste(s, (0, h * i))
sheet.save(f"{OUT}/UiShelf.png")
print("UiShelf", sheet.size, "cell", (w, h), "foot row", (0 - TOP) * K, "mockup units", (SW, SH), "K", K)

# the parchment tag: string, clipped card, hole; text drawn by the game
PADT = 4
TW, TH = 112 + 2 * PADT, 66 + 2 * PADT
tag = Image.new("RGBA", (TW * K, TH * K), (0, 0, 0, 0))
parch = Image.open(f"{ART}/parchment.png").convert("RGB")
cw, ch = 112 * K, 50 * K
card = tex_layer(parch, 220, 0, 0, cw, ch).convert("RGBA")
card = Image.alpha_composite(card, vgrad(cw, ch, [(0, (255, 255, 255, 26)), (1, (120, 70, 20, 56))]))
m = Image.new("L", (cw, ch), 0)
ImageDraw.Draw(m).polygon([(16 * K, 0), (96 * K, 0), (cw, 14 * K), (cw, ch), (0, ch), (0, 14 * K)], fill=255)
m = m.filter(ImageFilter.GaussianBlur(0.6))
card.putalpha(m)
# hole
hd = ImageDraw.Draw(card)
hx, hy = (51 - 0) * K, (20 - 16) * K
hd.ellipse([hx, hy, hx + 9 * K, hy + 9 * K], fill=(0x5A, 0x3A, 0x22, 255))
hd.ellipse([hx + K, hy + 1.6 * K, hx + 8 * K, hy + 9 * K], fill=(0x6E, 0x4A, 0x2E, 255))
ds = Image.new("RGBA", card.size, (0, 0, 0, 0))
ds.putalpha(m.point(lambda a: int(a * 0.5)))
ds = ds.filter(ImageFilter.GaussianBlur(1.2 * K))
cpos = (PADT * K, (PADT + 16) * K)
tag = over(tag, ds, (cpos[0], cpos[1] + 2 * K))
tag = over(tag, card, cpos)
# string
st = Image.new("RGBA", (int(1.8 * K) + 1, 18 * K), (0xD9, 0xC7, 0xA4, 255))
sts = Image.new("RGBA", st.size, (0, 0, 0, 102)).filter(ImageFilter.GaussianBlur(K * 0.5))
tag = over(tag, sts, ((PADT + 55) * K, (PADT + 1) * K))
tag = over(tag, st, ((PADT + 55) * K, PADT * K))
tag.save(f"{OUT}/UiTag.png")
print("UiTag", tag.size, "pivot", ((PADT + 56) * K, PADT * K), "text box", (PADT * K, (PADT + 29) * K, 112 * K, 36 * K))
