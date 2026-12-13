#!/usr/bin/env node
// Draws the find banner's ornaments, after the "Rarity Banner Designs"
// reference: the pill at the top of the bench that shows the material on
// the block ("[slab] Pine | ✦ 1 in 10"), dressed by its rarity:
//   Common        a plain tan rim
//   Uncommon      green, with leaves at both top corners
//   Rare          ice blue, with crystals at both ends
//   Epic          purple, with a gem at both ends
//   Legendary     gold, with laurels round both ends, a star on top and a
//                 small diamond under it
//   Mythic        pink to lilac, with wings, a gem at both ends (pink and
//                 lilac), a big star on top and a diamond under it
//   Cosmic        (not in the reference) violet to cyan, star clusters at
//                 the ends and a ringed planet on top
//   Transcendent  (not in the reference) a rainbow rim, white and gold
//                 wings, pearls at the ends and a halo on top
// Glows are round only (no streaks).
//
// The pill itself (fill, rim, text) is built in the game from frames; this
// draws only the ornaments, in full colour, into
//   assets/textures/BannerAtlas.png   1024 x 1024
// and writes src/client/BannerAtlas.luau: where each ornament sits in the
// image, the pill's layout numbers, and each rarity's colours and
// ornaments (which end or edge each hangs from, where, and whether it is in
// front of the pill or behind it). Everything is in "banner pixels", a
// pill 64 tall; the image holds them at SCALE times that.
//
// Usage (from the repo root):
//   node tools/banner/banner.cjs [--sheet out.png] [--fonts dir]
// --sheet also writes a check sheet: every rarity's banner composed the way
// the game composes it (BannerAtlas's layout), using the atlas image.
// --fonts names a folder holding Fredoka.ttf for the sheet's lettering.
// Needs Playwright with Chromium (require('playwright')).

const fs = require("fs");
const path = require("path");
const { chromium } = require("playwright");

const ROOT = path.resolve(__dirname, "..", "..");
const ATLAS = 1024;
const SCALE = 2; // image pixels per banner pixel
const GAP = 4;

// ---------------------------------------------------------------------------
// The pill's layout, in banner pixels (the game and the sheet both use it)
// ---------------------------------------------------------------------------
const LAYOUT = {
	height: 64,
	edge: 1.5, // the dark line round the outside of the rim
	padLeft: 24, // pill's left end to the slab
	slabW: 54,
	slabH: 38,
	slabGap: 12, // slab to name
	nameSize: 27,
	nameGap: 16, // name to divider
	dividerW: 2,
	dividerH: 32,
	dividerGap: 12, // divider to the chance pill
	chanceH: 46,
	chancePadLeft: 12,
	sparkSize: 24,
	sparkGap: 6,
	chanceSize: 29,
	chancePadRight: 18,
	padRight: 9, // chance pill to the pill's right end
	textStroke: 2, // the lettering's dark outline
	textShadow: 2, // and its shadow, this far below
	inset: 4.5, // the inner line, this far inside the fill
};

// ---------------------------------------------------------------------------
// Drawing helpers: each returns SVG; gradients are registered on `D`
// ---------------------------------------------------------------------------
let uid = 0;
function defsBag() {
	const defs = [];
	return {
		defs,
		// a linear gradient across the shape's own box (x1,y1 -> x2,y2)
		lin(stops, x1 = 0, y1 = 0, x2 = 0, y2 = 1) {
			const id = `g${++uid}`;
			defs.push(`<linearGradient id="${id}" x1="${x1}" y1="${y1}" x2="${x2}" y2="${y2}">` +
				stops.map(([o, c, a]) => `<stop offset="${o}" stop-color="${c}" stop-opacity="${a ?? 1}"/>`).join("") +
				`</linearGradient>`);
			return `url(#${id})`;
		},
		rad(stops) {
			const id = `g${++uid}`;
			defs.push(`<radialGradient id="${id}">` +
				stops.map(([o, c, a]) => `<stop offset="${o}" stop-color="${c}" stop-opacity="${a ?? 1}"/>`).join("") +
				`</radialGradient>`);
			return `url(#${id})`;
		},
	};
}

const f = (n) => Number(n.toFixed(2));

// A soft round glow.
function glow(D, cx, cy, r, color, alpha) {
	const fill = D.rad([[0, color, alpha], [0.45, color, alpha * 0.55], [1, color, 0]]);
	return `<circle cx="${f(cx)}" cy="${f(cy)}" r="${f(r)}" fill="${fill}"/>`;
}

// A leaf from its base, pointing along `angle` (degrees, y down): lighter
// on top, a darker midrib, a thin dark edge.
function leaf(D, bx, by, angle, L, W, c) {
	const body = D.lin([[0, c.light], [0.5, c.mid], [1, c.dark]]);
	return `<g transform="translate(${f(bx)} ${f(by)}) rotate(${angle})">` +
		`<path d="M0,0 C${f(L * 0.3)},${f(-W)} ${f(L * 0.72)},${f(-W * 0.95)} ${f(L)},0 C${f(L * 0.72)},${f(W * 0.8)} ${f(L * 0.3)},${f(W * 0.85)} 0,0Z" fill="${body}" stroke="${c.edge}" stroke-width="1.1" stroke-linejoin="round"/>` +
		`<path d="M${f(L * 0.12)},${f(-W * 0.18)} C${f(L * 0.35)},${f(-W * 0.78)} ${f(L * 0.68)},${f(-W * 0.72)} ${f(L * 0.9)},${f(-W * 0.12)} C${f(L * 0.62)},${f(-W * 0.38)} ${f(L * 0.36)},${f(-W * 0.4)} ${f(L * 0.12)},${f(-W * 0.18)}Z" fill="${c.light}" opacity="0.75"/>` +
		`<path d="M${f(L * 0.05)},0 Q${f(L * 0.5)},${f(-W * 0.1)} ${f(L * 0.9)},${f(-W * 0.02)}" fill="none" stroke="${c.rib}" stroke-width="1" stroke-linecap="round" opacity="0.8"/>` +
		`</g>`;
}

// A feather from its base: darker at the root, lighter to the tip, a pale
// upper half.
function feather(D, bx, by, angle, L, W, c) {
	const body = D.lin([[0, c.root], [0.55, c.mid], [1, c.tip]], 0, 0, 1, 0);
	return `<g transform="translate(${f(bx)} ${f(by)}) rotate(${angle})">` +
		`<path d="M0,${f(-W * 0.3)} C${f(L * 0.35)},${f(-W * 0.75)} ${f(L * 0.75)},${f(-W * 0.95)} ${f(L * 0.93)},${f(-W * 0.6)} C${f(L * 1.04)},${f(-W * 0.35)} ${f(L * 1.02)},${f(W * 0.3)} ${f(L * 0.88)},${f(W * 0.5)} C${f(L * 0.6)},${f(W * 0.75)} ${f(L * 0.25)},${f(W * 0.55)} 0,${f(W * 0.3)}Z" fill="${body}" stroke="${c.edge}" stroke-width="1.2" stroke-linejoin="round"/>` +
		`<path d="M${f(L * 0.1)},${f(-W * 0.25)} C${f(L * 0.4)},${f(-W * 0.62)} ${f(L * 0.75)},${f(-W * 0.8)} ${f(L * 0.9)},${f(-W * 0.5)} C${f(L * 0.96)},${f(-W * 0.3)} ${f(L * 0.92)},${f(-W * 0.05)} ${f(L * 0.86)},${f(W * 0.05)} C${f(L * 0.6)},${f(-W * 0.2)} ${f(L * 0.35)},${f(-W * 0.15)} ${f(L * 0.1)},${f(-W * 0.25)}Z" fill="${c.light}" opacity="0.65"/>` +
		`</g>`;
}

// A wing rising from behind the pill's upper left, as a cartoon angel's
// wing: a smooth leading edge from the shoulder (hidden behind the pill)
// up and out to the tip, a trailing edge of round feather tips coming back
// down to the pill, and two smaller copies of that shape inside it (the
// inner rows of feathers), each lighter than the last.
function wing(D, k, c) {
	const S = [24, -14];
	const tip = [-32, -52];
	const valleys = [tip, [-30, -36], [-21, -24], [-9, -15], [5, -10], [20, -8]];
	const shape = (s) => {
		const P = ([x, y]) => [k * (S[0] + s * (x - S[0])), k * (S[1] + s * (y - S[1]))];
		const pt = (q) => `${f(q[0])},${f(q[1])}`;
		const [c1, c2] = [P([14, -46]), P([-8, -60])];
		let d = `M${pt(P(S))} C${pt(c1)} ${pt(c2)} ${pt(P(tip))}`;
		for (let i = 1; i < valleys.length; i++) {
			const a = P(valleys[i - 1]), b = P(valleys[i]);
			const r = 0.62 * Math.hypot(b[0] - a[0], b[1] - a[1]);
			d += ` A${f(r)},${f(r)} 0 0 0 ${pt(b)}`;
		}
		return d + "Z";
	};
	const outer = D.lin([[0, c.tip], [0.5, c.mid], [1, c.root]], 0, 0, 0.6, 1);
	const middle = D.lin([[0, c.light], [1, c.mid]], 0, 0, 0.6, 1);
	const inner = D.lin([[0, "#FFFFFF"], [1, c.tip]], 0, 0, 0.6, 1);
	return `<path d="${shape(1)}" fill="${outer}" stroke="${c.edge}" stroke-width="${f(1.3 * k)}" stroke-linejoin="round"/>` +
		`<path d="${shape(0.7)}" fill="${middle}" stroke="${c.root}" stroke-width="${f(1 * k)}" stroke-linejoin="round" stroke-opacity="0.55"/>` +
		`<path d="${shape(0.42)}" fill="${inner}" stroke="${c.root}" stroke-width="${f(0.9 * k)}" stroke-linejoin="round" stroke-opacity="0.45"/>`;
}

// A four-point star (concave sides), faceted: light top-left, dark
// bottom-right, a small round shine.
function star4(D, cx, cy, rx, ry, c, k = 0.2, edgeWidth = 1.2) {
	const T = [cx, cy - ry], R = [cx + rx, cy], B = [cx, cy + ry], Lp = [cx - rx, cy];
	const q = (sx, sy) => `${f(cx + sx * k * rx)},${f(cy + sy * k * ry)}`;
	const P = (p) => `${f(p[0])},${f(p[1])}`;
	const whole = `M${P(T)} Q${q(1, -1)} ${P(R)} Q${q(1, 1)} ${P(B)} Q${q(-1, 1)} ${P(Lp)} Q${q(-1, -1)} ${P(T)}Z`;
	const facet = (a, ctrl, b, fill) => `<path d="M${f(cx)},${f(cy)} L${P(a)} Q${ctrl} ${P(b)}Z" fill="${fill}"/>`;
	return `<path d="${whole}" fill="${c.mid}" stroke="${c.edge}" stroke-width="${edgeWidth}" stroke-linejoin="round"/>` +
		facet(T, q(-1, -1), Lp, c.light) +
		facet(T, q(1, -1), R, c.mid) +
		facet(B, q(-1, 1), Lp, c.midDark || c.mid) +
		facet(B, q(1, 1), R, c.dark) +
		`<ellipse cx="${f(cx - rx * 0.16)}" cy="${f(cy - ry * 0.16)}" rx="${f(Math.max(1, rx * 0.12))}" ry="${f(Math.max(1, ry * 0.12))}" fill="#FFFFFF" opacity="0.85"/>`;
}

// A crystal: a long rhombus from its tip to its base, four facets.
function crystal(D, tx, ty, bx, by, hw, c, at = 0.62) {
	const dx = bx - tx, dy = by - ty, len = Math.hypot(dx, dy);
	const nx = -dy / len, ny = dx / len;
	const mx = tx + dx * at, my = ty + dy * at;
	const tip = [tx, ty], base = [bx, by], s1 = [mx + nx * hw, my + ny * hw], s2 = [mx - nx * hw, my - ny * hw];
	const ctr = [mx, my];
	const P = (p) => `${f(p[0])},${f(p[1])}`;
	const tri = (a, b, fill) => `<path d="M${P(ctr)} L${P(a)} L${P(b)}Z" fill="${fill}"/>`;
	// which side is "up" (lighter): the side point with the smaller y
	const [up, down] = s1[1] <= s2[1] ? [s1, s2] : [s2, s1];
	return `<path d="M${P(tip)} L${P(up)} L${P(base)} L${P(down)}Z" fill="${c.mid}" stroke="${c.edge}" stroke-width="1.2" stroke-linejoin="round"/>` +
		tri(tip, up, c.light) + tri(up, base, c.midLight || c.mid) + tri(base, down, c.dark) + tri(down, tip, c.mid) +
		`<path d="M${P(tip)} L${P(up)} L${P(base)} L${P(down)}Z" fill="none" stroke="${c.edge}" stroke-width="1.2" stroke-linejoin="round"/>`;
}

// A small rhombus.
function diamond(D, cx, cy, rx, ry, c) {
	return crystal(D, cx - rx, cy, cx + rx, cy, ry, c, 0.5);
}

// ---------------------------------------------------------------------------
// Palettes
// ---------------------------------------------------------------------------
const GREEN = { light: "#C4F58A", mid: "#7DCB4A", dark: "#3F8A2A", rib: "#3A7A22", edge: "#25501A" };
const ICE = { light: "#F2FAFF", midLight: "#BFE2FF", mid: "#8CC4FF", dark: "#4F8FE0", edge: "#244E8A" };
const VIOLET = { light: "#F4E2FF", mid: "#C08AFF", midDark: "#A066F0", dark: "#7038C8", edge: "#3E1A66" };
const GOLD = { light: "#FFF3B0", mid: "#FFC83D", midDark: "#F0AE28", dark: "#D08410", edge: "#6E4206", rib: "#B87710" };
const PINK = { light: "#FFE6F8", mid: "#FF86D4", midDark: "#F068C0", dark: "#C03C9C", edge: "#5E1650" };
const LILAC = { light: "#F0F2FF", mid: "#AFBCFF", midDark: "#959FF8", dark: "#6A6CE0", edge: "#2E2C78" };
const STARRY = { light: "#FFFFFF", mid: "#B4F0FF", midDark: "#8ADCF8", dark: "#4FA0E8", edge: "#1E3E7A" };
const WHITE = { light: "#FFFFFF", mid: "#FFF0FA", midDark: "#FFE4F2", dark: "#F0C8E8", edge: "#8A6A86" };
// the tintable sparkle: greys the game multiplies by the rarity's colour
const GREY = { light: "#FFFFFF", mid: "#EDEDED", midDark: "#DADADA", dark: "#BDBDBD", edge: "#9A9A9A" };

const MYTHIC_WING = { root: "#9A4ED8", mid: "#E07ADA", tip: "#FFD0F0", light: "#FFF0FA", edge: "#4E1E6E" };
const HOLY_WING = { root: "#E8AE48", mid: "#FFE2A0", tip: "#FFFFFF", light: "#FFFFFF", edge: "#8A6420" };

// ---------------------------------------------------------------------------
// The ornaments. Each is drawn round its anchor (the origin): for a left
// one, the pill's left end (its rim's outermost point, half way down), x
// growing into the pill; a right one is the left one mirrored. Top and
// bottom ones hang from the middle of the pill's top or bottom edge.
// `box` is [x0, y0, x1, y1] round the anchor.
// ---------------------------------------------------------------------------
const ART = {
	leaves: {
		box: [-38, -52, 26, 10],
		draw: (D) => leaf(D, 8, -14, -188, 30, 9.5, GREEN) + leaf(D, 9, -17, -152, 34, 11, GREEN) + leaf(D, 12, -20, -116, 24, 8.5, GREEN),
	},
	crystals: {
		box: [-44, -36, 14, 36],
		draw: (D) => glow(D, -10, 0, 32, "#8FCBFF", 0.6) +
			crystal(D, -18, -26, -2, -8, 4.5, ICE) +
			crystal(D, -18, 26, -2, 8, 4.5, ICE) +
			crystal(D, -32, 0, 7, 0, 12.5, ICE),
	},
	gemEpic: {
		box: [-42, -36, 22, 36],
		draw: (D) => glow(D, -6, 0, 30, "#C08AFF", 0.55) +
			star4(D, -6, 0, 22, 17, VIOLET) +
			star4(D, -27, -17, 5, 6, { ...VIOLET, mid: "#F4E2FF", dark: "#C8A0FF" }, 0.22, 0.9),
	},
	laurel: {
		box: [-36, -56, 30, 52],
		draw: (D) => {
			const cx = 32, R = 42;
			const at = (deg) => [cx + R * Math.cos((deg * Math.PI) / 180), R * Math.sin((deg * Math.PI) / 180)];
			const a0 = 116, a1 = 244;
			const [sx, sy] = at(a0), [ex, ey] = at(a1);
			// the stem: one smooth arc
			let svg = `<path d="M${f(sx)},${f(sy)} A${R},${R} 0 0 1 ${f(ex)},${f(ey)}" fill="none" stroke="${GOLD.edge}" stroke-width="3.6" stroke-linecap="round"/>` +
				`<path d="M${f(sx)},${f(sy)} A${R},${R} 0 0 1 ${f(ex)},${f(ey)}" fill="none" stroke="${GOLD.rib}" stroke-width="2" stroke-linecap="round"/>`;
			for (let deg = a0 + 10; deg <= a1 - 4; deg += 17) {
				const [px, py] = at(deg);
				const r = (deg * Math.PI) / 180;
				const tan = [-Math.sin(r), Math.cos(r)]; // up the stem
				const out = [Math.cos(r), Math.sin(r)];
				const dir = (a, b) => (Math.atan2(tan[1] * a + out[1] * b, tan[0] * a + out[0] * b) * 180) / Math.PI;
				svg += leaf(D, px, py, dir(0.75, 0.66), 16, 5.6, { ...GOLD, rib: GOLD.dark });
				if (deg < a1 - 20) svg += leaf(D, px, py, dir(0.85, -0.45), 10, 4, { ...GOLD, rib: GOLD.dark });
			}
			// the tip leaf, curling in toward the top of the pill
			const r1 = (a1 * Math.PI) / 180;
			svg += leaf(D, ex, ey, (Math.atan2(Math.cos(r1), -Math.sin(r1)) * 180) / Math.PI, 15, 5.4, { ...GOLD, rib: GOLD.dark });
			// round berries
			svg += `<circle cx="${f(sx + 3)}" cy="${f(sy + 2)}" r="2.6" fill="${GOLD.mid}" stroke="${GOLD.edge}" stroke-width="1"/>`;
			return svg;
		},
	},
	starGold: {
		box: [-22, -24, 22, 14],
		draw: (D) => glow(D, 0, -4, 20, "#FFD24A", 0.5) + star4(D, 0, -4, 10, 13, GOLD),
	},
	diamondGold: {
		box: [-10, -8, 10, 13],
		draw: (D) => diamond(D, 0, 3, 6.5, 8.5, GOLD),
	},
	wingMythic: {
		box: [-48, -62, 32, 4],
		draw: (D) => wing(D, 1, MYTHIC_WING),
	},
	gemPink: {
		box: [-42, -36, 22, 36],
		draw: (D) => glow(D, -6, 0, 30, "#FF8AD8", 0.55) + star4(D, -6, 0, 21, 16, PINK) +
			star4(D, -26, -17, 4.5, 5.5, { ...PINK, mid: "#FFE6F8", dark: "#FFB0E0" }, 0.22, 0.9),
	},
	gemLilac: {
		box: [-42, -36, 22, 36],
		draw: (D) => glow(D, -6, 0, 30, "#B4C2FF", 0.55) + star4(D, -6, 0, 21, 16, LILAC) +
			star4(D, -26, -17, 4.5, 5.5, { ...LILAC, mid: "#F0F2FF", dark: "#C8D0FF" }, 0.22, 0.9),
	},
	starMythic: {
		box: [-36, -52, 36, 14],
		draw: (D) => glow(D, 0, -16, 32, "#FF9AE0", 0.6) +
			star4(D, -21, -22, 4, 5, { ...PINK, mid: "#FFE6F8", dark: "#FFB0E0" }, 0.22, 0.8) +
			star4(D, 20, -10, 3.5, 4.5, { ...LILAC, mid: "#F0F2FF", dark: "#C8D0FF" }, 0.22, 0.8) +
			star4(D, 0, -16, 13, 22, { ...PINK, light: "#FFFFFF" }, 0.18),
	},
	diamondPink: {
		box: [-10, -8, 10, 13],
		draw: (D) => diamond(D, 0, 3, 6.5, 8.5, PINK),
	},
	starsCosmic: {
		box: [-44, -36, 14, 36],
		draw: (D) => glow(D, -12, 0, 32, "#7FD8FF", 0.5) +
			[[-34, -12, 1.6], [-20, 24, 1.4], [-38, 10, 1.2], [-4, -24, 1.3]].map(([x, y, r]) =>
				`<circle cx="${x}" cy="${y}" r="${r}" fill="#FFFFFF"/>`).join("") +
			star4(D, -26, -16, 6, 7.5, STARRY, 0.22, 0.9) +
			star4(D, -24, 15, 5, 6, STARRY, 0.22, 0.9) +
			star4(D, -10, -1, 15, 17, STARRY),
	},
	planet: {
		box: [-30, -38, 30, 8],
		draw: (D) => {
			const body = D.lin([[0, "#D8C8FF"], [0.5, "#9A7CF0"], [1, "#4C30B0"]], 0.2, 0, 0.8, 1);
			return glow(D, 0, -15, 26, "#9F8CFF", 0.5) +
				`<path d="M-21,0 A21,5.5 0 0 1 21,0" transform="translate(0 -15) rotate(-14)" fill="none" stroke="#6AB0D8" stroke-width="2.8"/>` +
				`<circle cx="0" cy="-15" r="11" fill="${body}" stroke="#2A1A6A" stroke-width="1.2"/>` +
				`<ellipse cx="-3.5" cy="-19" rx="3" ry="2" fill="#FFFFFF" opacity="0.8"/>` +
				`<path d="M-21,0 A21,5.5 0 0 0 21,0" transform="translate(0 -15) rotate(-14)" fill="none" stroke="#BDF2FF" stroke-width="2.8" stroke-linecap="round"/>`;
		},
	},
	diamondCyan: {
		box: [-10, -8, 10, 13],
		draw: (D) => diamond(D, 0, 3, 6.5, 8.5, STARRY),
	},
	wingHoly: {
		box: [-54, -70, 34, 4],
		draw: (D) => wing(D, 1.12, HOLY_WING),
	},
	pearl: {
		box: [-38, -32, 20, 32],
		draw: (D) => {
			const body = D.rad([[0, "#FFFFFF"], [0.55, "#FFEAF8"], [1, "#E2B4EC"]]);
			return glow(D, -6, 0, 28, "#FFE6FA", 0.6) +
				`<circle cx="-6" cy="0" r="12" fill="${body}" stroke="#8A6A86" stroke-width="1.2"/>` +
				`<ellipse cx="-10" cy="-4.5" rx="3.6" ry="2.6" fill="#FFFFFF"/>` +
				star4(D, -26, -16, 4.5, 5.5, { ...GOLD, mid: "#FFF3B0" }, 0.22, 0.8);
		},
	},
	halo: {
		box: [-32, -42, 32, 12],
		draw: (D) => {
			const ring = D.lin([[0, "#FFF6C8"], [0.5, "#FFD24A"], [1, "#E8A020"]]);
			return glow(D, 0, -14, 28, "#FFF0C0", 0.55) +
				`<ellipse cx="0" cy="-26" rx="18" ry="5.5" fill="none" stroke="#7A5208" stroke-width="5.2"/>` +
				`<ellipse cx="0" cy="-26" rx="18" ry="5.5" fill="none" stroke="${ring}" stroke-width="3.2"/>` +
				star4(D, 0, -8, 9, 13, WHITE);
		},
	},
	diamondWhite: {
		box: [-10, -8, 10, 13],
		draw: (D) => diamond(D, 0, 3, 6.5, 8.5, WHITE),
	},
	// the chance pill's sparkle, in greys for the game to tint
	spark: {
		box: [-12, -12, 12, 12],
		draw: (D) => star4(D, 0, 0, 10.5, 11.5, GREY, 0.2, 0),
	},
};

// ---------------------------------------------------------------------------
// The rarities: colours and ornaments. Gradients run top to bottom
// (rimAngle 90) or left to right (0), as UIGradient's Rotation.
// pieces: { art, at: left|right|top|bottom, front }
// ---------------------------------------------------------------------------
const both = (art, front, rightArt) => [
	{ art, at: "left", front },
	{ art: rightArt || art, at: "right", front },
];
const RARITIES = {
	Common: {
		rim: ["#D8B490", "#A07A5C"], rimAngle: 90, rimWidth: 3, inner: null,
		fill: ["#402B25", "#2D1E1A"], chanceFill: "#2A1B17", chanceRim: null,
		divider: "#6A5246", name: "#FFF6EA", chance: "#F6E8DA", spark: "#A88E7C",
		pieces: [],
	},
	Uncommon: {
		rim: ["#A8EC74", "#4FA032"], rimAngle: 90, rimWidth: 4, inner: "#D2F7AE",
		fill: ["#2E2A1D", "#1F1C13"], chanceFill: "#191A10", chanceRim: "#45632F",
		divider: "#4D6536", name: "#FFF6EA", chance: "#DFF7BE", spark: "#8EDC5E",
		pieces: both("leaves", true),
	},
	Rare: {
		rim: ["#D2ECFF", "#6AA8F0"], rimAngle: 90, rimWidth: 4, inner: "#E6F4FF",
		fill: ["#232A3D", "#181D2C"], chanceFill: "#121726", chanceRim: "#3E5F8E",
		divider: "#41577E", name: "#FFF6EA", chance: "#DDEEFF", spark: "#8CC8FF",
		pieces: both("crystals", true),
	},
	Epic: {
		rim: ["#E2C0FF", "#9A5CE8"], rimAngle: 90, rimWidth: 4, inner: "#F0E0FF",
		fill: ["#2C2040", "#1E152E"], chanceFill: "#170F25", chanceRim: "#5A3E86",
		divider: "#5A4580", name: "#FFF6EA", chance: "#EEDCFF", spark: "#C99BFF",
		pieces: both("gemEpic", true),
	},
	Legendary: {
		rim: ["#FFEB96", "#F2A61E"], rimAngle: 90, rimWidth: 4.5, inner: "#FFF4C0",
		fill: ["#3B2A17", "#28190C"], chanceFill: "#211408", chanceRim: "#7A5A22",
		divider: "#7A5A2A", name: "#FFF6EA", chance: "#FFE59A", spark: "#FFD24A",
		pieces: [...both("laurel", true), { art: "starGold", at: "top", front: true }, { art: "diamondGold", at: "bottom", front: true }],
	},
	Mythic: {
		rim: ["#FF9ADC", "#D08CFF", "#A4B8FF"], rimAngle: 0, rimWidth: 5, inner: "#FFE6FA",
		fill: ["#341D38", "#231226"], chanceFill: "#1B0D1E", chanceRim: "#6E3A72",
		divider: "#6E4574", name: "#FFF6EA", chance: "#FFE3F6", spark: "#E7B0FF",
		pieces: [...both("wingMythic", false), ...both("gemPink", true, "gemLilac"),
			{ art: "starMythic", at: "top", front: true }, { art: "diamondPink", at: "bottom", front: true }],
	},
	Cosmic: {
		rim: ["#8EE8FF", "#9C7CFF", "#6A5CE8"], rimAngle: 0, rimWidth: 5, inner: "#D8F6FF",
		fill: ["#1B1A3C", "#100F28"], chanceFill: "#0B0A1E", chanceRim: "#3E4A8C",
		divider: "#3D4A86", name: "#FFF6EA", chance: "#DDF6FF", spark: "#9FE8FF",
		pieces: [...both("starsCosmic", true), { art: "planet", at: "top", front: true }, { art: "diamondCyan", at: "bottom", front: true }],
	},
	Transcendent: {
		rim: ["#FFB8F4", "#FFE7A0", "#BFFFD8", "#A8D8FF", "#D8B8FF"], rimAngle: 0, rimWidth: 5, inner: "#FFFFFF",
		fill: ["#332438", "#221829"], chanceFill: "#1A1220", chanceRim: "#7A6A86",
		divider: "#7D6A86", name: "#FFFFFF", chance: "#FFFFFF", spark: "#FFE7A0",
		pieces: [...both("wingHoly", false), ...both("pearl", true),
			{ art: "halo", at: "top", front: true }, { art: "diamondWhite", at: "bottom", front: true }],
	},
};

// ---------------------------------------------------------------------------
// Pictures
// ---------------------------------------------------------------------------
// Every ornament the rarities use, a right one mirrored: [{key, art, mirror}]
function pictures() {
	const out = [];
	const seen = new Set();
	const add = (art, mirror) => {
		const key = mirror ? `${art}_R` : art;
		if (seen.has(key)) return key;
		seen.add(key);
		out.push({ key, art, mirror });
		return key;
	};
	add("spark", false);
	for (const style of Object.values(RARITIES)) {
		for (const piece of style.pieces) piece.key = add(piece.art, piece.at === "right");
	}
	return out;
}

// The picture's box round its anchor, in banner pixels.
function boxOf(pic) {
	const [x0, y0, x1, y1] = ART[pic.art].box;
	return pic.mirror ? [-x1, y0, -x0, y1] : [x0, y0, x1, y1];
}

function svgOf(pic) {
	const D = defsBag();
	const body = ART[pic.art].draw(D);
	const [x0, y0, x1, y1] = ART[pic.art].box;
	const w = x1 - x0, h = y1 - y0;
	const g = pic.mirror ? `<g transform="scale(-1 1)">${body}</g>` : body;
	const [bx0] = boxOf(pic);
	return `<svg xmlns="http://www.w3.org/2000/svg" width="${w * SCALE}" height="${h * SCALE}" viewBox="${bx0} ${y0} ${w} ${h}">` +
		`<defs>${D.defs.join("")}</defs>${g}</svg>`;
}

// Shelf packing, tallest first.
function pack(items) {
	const order = items.map((_, i) => i).sort((a, b) => items[b].h - items[a].h || a - b);
	const at = new Array(items.length);
	let x = 0, y = 0, shelf = 0;
	for (const i of order) {
		const { w, h } = items[i];
		if (x + w > ATLAS) {
			x = 0;
			y += shelf + GAP;
			shelf = 0;
		}
		if (y + h > ATLAS) throw new Error("the ornaments don't fit in the atlas");
		at[i] = { x, y };
		x += w + GAP;
		shelf = Math.max(shelf, h);
	}
	return at;
}

async function shoot(browser, html, w, h, file, transparent) {
	const p = await browser.newPage({ viewport: { width: w, height: h }, deviceScaleFactor: 1 });
	await p.setContent(html);
	await p.waitForTimeout(150);
	await p.screenshot({ path: file, omitBackground: transparent, clip: { x: 0, y: 0, width: w, height: h } });
	await p.close();
}

// ---------------------------------------------------------------------------
// The check sheet: banners composed as the game composes them
// ---------------------------------------------------------------------------
function gradientCss(colors, angle) {
	const css = angle === 0 ? 90 : 180;
	return `linear-gradient(${css}deg, ${colors.map((c, i) => `${c} ${((100 * i) / Math.max(1, colors.length - 1)).toFixed(1)}%`).join(", ")})`;
}

// Mirrors the game's width sum (RarityBanner.layout).
function widthFor(nameW, chanceW) {
	const L = LAYOUT;
	return L.padLeft + L.slabW + L.slabGap + nameW + L.nameGap + L.dividerW + L.dividerGap +
		L.chancePadLeft + L.sparkSize + L.sparkGap + chanceW + L.chancePadRight + L.padRight;
}

function plankSvg(w, h) {
	return `<svg width="${w}" height="${h}" viewBox="0 0 54 38"><g stroke="#5A2C0E" stroke-width="1.2" stroke-linejoin="round">` +
		`<path d="M4,20 L30,8 L50,15 L24,28Z" fill="#F7A54A"/><path d="M4,20 L24,28 L24,32 L4,24Z" fill="#C46A22"/>` +
		`<path d="M24,28 L50,15 L50,19 L24,32Z" fill="#E08A34"/></g>` +
		`<path d="M12,18 L34,9 M18,21 L40,12" stroke="#E88E36" stroke-width="1.2"/></svg>`;
}

function banner(rarity, name, chanceText, atlasUrl, where, measure) {
	const L = LAYOUT, s = RARITIES[rarity];
	const nameW = measure(name, L.nameSize), chanceW = measure(chanceText, L.chanceSize);
	const W = widthFor(nameW, chanceW), H = L.height;
	const rim = s.rimWidth, edge = L.edge;
	const pieceHtml = (front) => s.pieces.filter((p) => p.front === front).map((p) => {
		const pic = where[p.key];
		const [x0, y0, x1, y1] = pic.box;
		const ax = p.at === "left" ? 0 : p.at === "right" ? W : W / 2;
		const ay = p.at === "top" ? 0 : p.at === "bottom" ? H : H / 2;
		return `<div style="position:absolute;left:${ax + x0}px;top:${ay + y0}px;width:${x1 - x0}px;height:${y1 - y0}px;` +
			`background:url(${atlasUrl}) -${pic.x / SCALE}px -${pic.y / SCALE}px / ${ATLAS / SCALE}px ${ATLAS / SCALE}px no-repeat"></div>`;
	}).join("");
	const spark = where.spark;
	const text = (t, size, color) =>
		`<span style="position:relative;font:400 ${size}px/1 BannerFont;color:${color};white-space:nowrap;` +
		`-webkit-text-stroke:${2 * L.textStroke}px #1A0E10;paint-order:stroke fill;` +
		`text-shadow:0 ${L.textShadow}px 0 rgba(18,8,10,0.55)">${t}</span>`;
	let x = L.padLeft;
	const slabX = x; x += L.slabW + L.slabGap;
	const nameX = x; x += nameW + L.nameGap;
	const divX = x; x += L.dividerW + L.dividerGap;
	const chanceX = x;
	const chancePillW = L.chancePadLeft + L.sparkSize + L.sparkGap + chanceW + L.chancePadRight;
	return `<div style="position:relative;width:${W}px;height:${H}px">` +
		pieceHtml(false) +
		`<div style="position:absolute;left:${-rim - edge}px;top:${-rim - edge + 3}px;width:${W + 2 * (rim + edge)}px;height:${H + 2 * (rim + edge)}px;border-radius:999px;background:rgba(10,4,6,0.45)"></div>` +
		`<div style="position:absolute;left:${-rim - edge}px;top:${-rim - edge}px;width:${W + 2 * (rim + edge)}px;height:${H + 2 * (rim + edge)}px;border-radius:999px;background:#170C10"></div>` +
		`<div style="position:absolute;left:${-rim}px;top:${-rim}px;width:${W + 2 * rim}px;height:${H + 2 * rim}px;border-radius:999px;background:${gradientCss(s.rim, s.rimAngle)}"></div>` +
		`<div style="position:absolute;left:0;top:0;width:${W}px;height:${H}px;border-radius:999px;background:${gradientCss(s.fill, 90)}"></div>` +
		(s.inner ? `<div style="position:absolute;left:${L.inset - 1.5}px;top:${L.inset - 1.5}px;width:${W - 2 * (L.inset - 1.5)}px;height:${H - 2 * (L.inset - 1.5)}px;border-radius:999px;box-sizing:border-box;border:1.5px solid ${s.inner};opacity:0.35"></div>` : "") +
		`<div style="position:absolute;left:${slabX}px;top:${(H - L.slabH) / 2}px">${plankSvg(L.slabW, L.slabH)}</div>` +
		`<div style="position:absolute;left:${nameX}px;top:0;height:${H}px;display:flex;align-items:center">${text(name, L.nameSize, s.name)}</div>` +
		`<div style="position:absolute;left:${divX}px;top:${(H - L.dividerH) / 2}px;width:${L.dividerW}px;height:${L.dividerH}px;background:${s.divider};border-radius:1px"></div>` +
		`<div style="position:absolute;left:${chanceX}px;top:${(H - L.chanceH) / 2}px;width:${chancePillW}px;height:${L.chanceH}px;border-radius:999px;background:${s.chanceFill};box-sizing:border-box;${s.chanceRim ? `border:1.5px solid ${s.chanceRim}` : ""}"></div>` +
		`<div style="position:absolute;left:${chanceX + L.chancePadLeft}px;top:${(H - L.sparkSize) / 2}px;width:${L.sparkSize}px;height:${L.sparkSize}px;` +
		`background:${s.spark};-webkit-mask:url(${atlasUrl}) -${spark.x / SCALE}px -${spark.y / SCALE}px / ${ATLAS / SCALE}px ${ATLAS / SCALE}px no-repeat"></div>` +
		`<div style="position:absolute;left:${chanceX + L.chancePadLeft + L.sparkSize + L.sparkGap}px;top:0;height:${H}px;display:flex;align-items:center">${text(chanceText, L.chanceSize, s.chance)}</div>` +
		pieceHtml(true) +
		`</div>`;
}

async function sheetOf(browser, atlasFile, where, fontsDir, out) {
	const atlasUrl = `data:image/png;base64,${fs.readFileSync(atlasFile).toString("base64")}`;
	const font = fontsDir && fs.existsSync(path.join(fontsDir, "Fredoka.ttf"))
		? `@font-face{font-family:BannerFont;src:url(data:font/ttf;base64,${fs.readFileSync(path.join(fontsDir, "Fredoka.ttf")).toString("base64")});font-weight:400;font-variation-settings:"wght" 600}`
		: "@font-face{font-family:BannerFont;src:local('DejaVu Sans Bold')}";
	const p = await browser.newPage({ viewport: { width: 1700, height: 900 }, deviceScaleFactor: 1 });
	await p.setContent(`<html><head><style>${font} body{margin:0} span{font-variation-settings:"wght" 600}</style></head><body><span style="font:400 20px BannerFont">x</span></body></html>`);
	await p.evaluate(() => document.fonts.ready);
	// measure the lettering in the page (the game asks TextService)
	const names = [["Common", "Pine", "1 in 10"], ["Uncommon", "Moss Oak", "1 in 200"], ["Rare", "Frostwood", "1 in 1,000"],
		["Epic", "Void Birch", "1 in 5,000"], ["Legendary", "Solar Teak", "1 in 20,000"], ["Mythic", "Astral Obsidian", "1 in 100,000"],
		["Cosmic", "Nebula Glass", "1 in 2,500,000"], ["Transcendent", "Dawn Pearl", "1 in 40,000,000"]];
	const texts = [];
	for (const [, n, c] of names) texts.push([n, LAYOUT.nameSize], [c, LAYOUT.chanceSize]);
	const widths = await p.evaluate((texts) => {
		const out = {};
		const span = document.createElement("span");
		span.style.cssText = "position:absolute;white-space:nowrap;font-variation-settings:'wght' 600";
		document.body.appendChild(span);
		for (const [t, size] of texts) {
			span.style.font = `400 ${size}px BannerFont`;
			span.textContent = t;
			out[`${t}|${size}`] = span.getBoundingClientRect().width;
		}
		return out;
	}, texts);
	const measure = (t, size) => widths[`${t}|${size}`];
	const cells = names.map(([r, n, c]) =>
		`<div style="display:flex;flex-direction:column;align-items:center;gap:22px;padding:62px 40px 18px">` +
		banner(r, n, c, atlasUrl, where, measure) +
		`<div style="font:400 22px BannerFont;color:${RARITIES[r].spark}">${r}</div></div>`).join("");
	const big = banner("Mythic", "Astral Obsidian", "1 in 100,000", atlasUrl, where, measure);
	await p.setContent(`<html><head><style>${font} body{margin:0} span,div{font-variation-settings:"wght" 600}</style></head><body>` +
		`<div style="width:1700px;height:250px;background:linear-gradient(180deg,#7EC8F4,#F0B080);display:flex;justify-content:center;padding-top:60px;box-sizing:border-box">` +
		`<div style="transform:scale(1.15);transform-origin:top center">${big}</div></div>` +
		`<div style="width:1700px;background:#2E1F1B;display:flex;flex-wrap:wrap;justify-content:center;padding:10px 0 30px">${cells}</div></body></html>`);
	await p.evaluate(() => document.fonts.ready);
	await p.waitForTimeout(200);
	const h = await p.evaluate(() => document.body.scrollHeight);
	await p.setViewportSize({ width: 1700, height: h });
	await p.screenshot({ path: out, fullPage: true });
	await p.close();
}

// ---------------------------------------------------------------------------
// Output
// ---------------------------------------------------------------------------
const lua = (v) => (typeof v === "string" ? `"${v}"` : v === null ? "nil" : String(Number(v.toFixed ? v.toFixed(3) : v)));

async function main() {
	const args = process.argv.slice(2);
	const opt = (name) => (args.indexOf(name) >= 0 ? args[args.indexOf(name) + 1] : null);
	const sheet = opt("--sheet");
	const fontsDir = opt("--fonts");

	const pics = pictures();
	const items = pics.map((pic) => {
		const [x0, y0, x1, y1] = boxOf(pic);
		return { w: Math.ceil((x1 - x0) * SCALE), h: Math.ceil((y1 - y0) * SCALE), svg: svgOf(pic) };
	});
	const at = pack(items);
	const where = {};
	pics.forEach((pic, i) => {
		where[pic.key] = { x: at[i].x, y: at[i].y, w: items[i].w, h: items[i].h, box: boxOf(pic) };
	});

	const browser = await chromium.launch();
	const html = `<html><body style="margin:0;background:transparent"><div style="position:relative;width:${ATLAS}px;height:${ATLAS}px">` +
		items.map((it, i) => `<div style="position:absolute;left:${at[i].x}px;top:${at[i].y}px;width:${it.w}px;height:${it.h}px">${it.svg}</div>`).join("") +
		`</div></body></html>`;
	const atlasFile = path.join(ROOT, "assets", "textures", "BannerAtlas.png");
	await shoot(browser, html, ATLAS, ATLAS, atlasFile, true);
	if (sheet) await sheetOf(browser, atlasFile, where, fontsDir, sheet);
	await browser.close();

	const lines = [
		"--!strict",
		"-- The find banner's ornaments and layout (written by tools/banner/banner.cjs;",
		"-- edit through it). Everything is in banner pixels, the pill being",
		`-- LAYOUT.height tall; the image (Shared.TextureIds.BannerAtlas, ${ATLAS} x ${ATLAS})`,
		"-- holds each ornament at SCALE times that, at `x, y` (its pixels) with",
		"-- size `w, h`. `box` is the ornament's box round its anchor: a left",
		"-- one's anchor is the pill's left end half way down, a right one's the",
		"-- right end, a top or bottom one's the middle of that edge.",
		"",
		"export type Picture = { x: number, y: number, w: number, h: number, box: { number } }",
		"export type Piece = { key: string, at: string, front: boolean }",
		"export type Style = {",
		"\trim: { string },",
		"\trimAngle: number,",
		"\trimWidth: number,",
		"\tinner: string?,",
		"\tfill: { string },",
		"\tchanceFill: string,",
		"\tchanceRim: string?,",
		"\tdivider: string,",
		"\tname: string,",
		"\tchance: string,",
		"\tspark: string,",
		"\tpieces: { Piece },",
		"}",
		"",
		"local BannerAtlas = {",
		`\tSIZE = ${ATLAS},`,
		`\tSCALE = ${SCALE},`,
		"\tLAYOUT = {",
		...Object.entries(LAYOUT).map(([k, v]) => `\t\t${k} = ${lua(v)},`),
		"\t},",
		"\tpictures = {",
		...pics.map((pic) => {
			const w = where[pic.key];
			return `\t\t${pic.key} = { x = ${w.x}, y = ${w.y}, w = ${w.w}, h = ${w.h}, box = { ${w.box.join(", ")} } },`;
		}),
		"\t} :: { [string]: Picture },",
		"\tstyles = {",
		...Object.entries(RARITIES).map(([r, s]) => [
			`\t\t${r} = {`,
			`\t\t\trim = { ${s.rim.map(lua).join(", ")} },`,
			`\t\t\trimAngle = ${s.rimAngle},`,
			`\t\t\trimWidth = ${s.rimWidth},`,
			s.inner ? `\t\t\tinner = ${lua(s.inner)},` : null,
			`\t\t\tfill = { ${s.fill.map(lua).join(", ")} },`,
			`\t\t\tchanceFill = ${lua(s.chanceFill)},`,
			s.chanceRim ? `\t\t\tchanceRim = ${lua(s.chanceRim)},` : null,
			`\t\t\tdivider = ${lua(s.divider)},`,
			`\t\t\tname = ${lua(s.name)},`,
			`\t\t\tchance = ${lua(s.chance)},`,
			`\t\t\tspark = ${lua(s.spark)},`,
			`\t\t\tpieces = {`,
			...s.pieces.map((p) => `\t\t\t\t{ key = "${p.key}", at = "${p.at}", front = ${p.front} },`),
			`\t\t\t},`,
			`\t\t},`,
		].filter((l) => l !== null).join("\n")),
		"\t} :: { [string]: Style },",
		"}",
		"",
		"return BannerAtlas",
		"",
	];
	fs.writeFileSync(path.join(ROOT, "src", "client", "BannerAtlas.luau"), lines.join("\n"));
	console.log(`banner: ${pics.length} ornaments`);
}

main().catch((e) => {
	console.error(e);
	process.exit(1);
});
