#!/usr/bin/env node
// Packs the game's flat icons into one atlas image:
//
//   assets/textures/IconAtlas.png  1024 x 1024, holding two kinds of icon:
//     - glyphs drawn here after the star reference: vector shapes in one
//       colour, a little deeper toward the bottom, with a pale rim round the
//       outside, a soft light across the top and a soft shadow, in cells of
//       112 px. Each has a base cell (shadow and fill, which the game tints
//       the icon's colour through ImageColor3) and an accent cell (the rim
//       and the light, tinted a lighter shade of it). No line is drawn
//       inside a shape: parts (stacked cubes, a clover's leaves) differ by
//       tone, and holes (a keyhole) and the gaps between separate parts
//       are a deeper tone of the same colour, never the background.
//     - icons cut out of the UI references (tools/icons/crop_refs.py writes
//       them to assets/icons/<name>.png): fixed-colour pictures the game
//       shows as they are, or, for the few marked "tint", white-ish ones it
//       tints. The coin is one of these.
//
// It also writes where each one sits: src/client/IconAtlas.luau. Upload the
// image with tools/textures/upload.py (IconAtlas); until it is uploaded the
// game draws its vector icons (IconData) instead, a cut-out icon its
// FALLBACK vector. Materials have no icons: the menus show the real slab in
// 3D (Forge.showSlab).
//
// Usage (from the repo root):
//   node tools/icons/icons.cjs [--sheet out.png]
// --sheet also writes a check sheet of every icon, tinted, on a dark ground.
// Needs Playwright with Chromium (require('playwright')).

const fs = require("fs");
const path = require("path");
const { chromium } = require("playwright");

const ROOT = path.resolve(__dirname, "..", "..");
const ICON_CELL = 112; // a drawn glyph's cell
const ATLAS = 1024;
const GAP = 2; // clear pixels between cells, so filtering never bleeds
const CROPS = path.join(ROOT, "assets", "icons");

// The vector icon (IconData) each cut-out icon falls back to until the atlas
// is uploaded, with its colours: [name, line, accent].
const FALLBACK = {
	coin: ["coin"],
	tabHammer: ["hammer", "#FFF0C8", "#F0AC4C"],
	tabCubes: ["cubes", "#FFF0C8", "#F0AC4C"],
	tabClock: ["clock", "#FFF0C8", "#F0AC4C"],
	tabChest: ["chest", "#FFF0C8", "#F0AC4C"],
	badgeAnvil: ["hammer", "#FFE2A0", "#F5B93F"],
	badgeClock: ["clock", "#FFE2A0", "#F5B93F"],
	badgeCube: ["cube", "#FFE2A0", "#F5B93F"],
	badgeCubes: ["cubes", "#FFE2A0", "#F5B93F"],
	badgeProfile: ["profile", "#FFE2A0", "#F5B93F"],
	crossedHammers: ["hammers", "#FFF0C8", "#F5B93F"],
	tag: ["flag", "#FFE2A0", "#F5B93F"],
	checkGreen: ["check", "#6CCB3A", "#6CCB3A"],
	starGold: ["star", "#F5B93F", "#F5B93F"],
	clockGold: ["clock", "#FFE2A0", "#C27E1C"],
	layers: ["cubes", "#FFE2A0", "#F5B93F"],
	gemCommon: ["block", "#B6A6AA", "#D8CCD0"],
	gemUncommon: ["block", "#6CCB3A", "#A4E37A"],
	gemRare: ["block", "#3D9BFF", "#8CC4FF"],
	gemEpic: ["block", "#B45CFF", "#D9A8FF"],
	gemLegendary: ["block", "#F5B93F", "#FFE2A0"],
	gemMythic: ["block", "#FF4D6D", "#FF9AAE"],
	gemCosmic: ["block", "#9A5CFF", "#C8A8FF"],
	gemTranscendent: ["block", "#FFA8F0", "#FFD8F8"],
	checkCircle: ["check", "#FFFFFF", "#6CCB3A"],
	search: ["search", "#F7E9D0", "#F7E9D0"],
	chevronDown: ["down", "#E8D8CC", "#E8D8CC"],
	starOutline: ["star", "#8C7A7D", "#4A3B3E"],
	starCard: ["star", "#F5B93F", "#F5B93F"],
	arrowLeft: ["back", "#F5B93F", "#F5B93F"],
	arrowRight: ["next", "#F5B93F", "#F5B93F"],
	material: ["chest", "#FFE2A0", "#F0AC4C"],
	chance: ["clock", "#FFE2A0", "#C27E1C"],
	owned: ["hammers", "#FFE2A0", "#F0AC4C"],
	statPower: ["impact", "#F5B93F", "#FFF0A0"],
	statLuck: ["clover", "#4CC23A", "#2C8A1C"],
	statSpeed: ["bolt", "#F5C93F", "#F5C93F"],
	statGain: ["sparkle", "#F5C93F", "#FFF0A0"],
	effectSparkle: ["sparkle", "#F5C93F", "#FFF0A0"],
	titleHammer: ["hammer", "#FFF6E2", "#FFD43B"],
	statBolt: ["bolt", "#FFD43B", "#FFD43B"],
	statBars: ["bars", "#FFD43B", "#FFD43B"],
	play: ["play", "#2A1E14", "#FFF6D0"],
	arrowDown: ["arrowdown", "#F5B93F", "#F5B93F"],
	starBig: ["star", "#F5B93F", "#F5B93F"],
	sparkleGold: ["sparkle", "#F5C93F", "#FFF0A0"],
	hammerGold: ["hammer", "#FFE2A0", "#F5B93F"],
	chestGold: ["chest", "#FFE2A0", "#F0AC4C"],
	clockRow: ["clock", "#FFE2A0", "#C27E1C"],
	hammerFind: ["hammer"],
	chestWhite: ["chest", "#FFF8EC", "#F0AC4C"],
};
const RIM = 0.78; // half the rim's width (grid units, 24 to the icon): it runs this far out and in
// how much deeper than the fill holes and the gaps between separate parts
// are (a deeper tone of the icon's colour, never the background)
const DEEP = 0.4;
const FIT = 21.5; // a fitted icon's longer side (grid units)
// The cut-out icons the game still shows; the rest stay in assets/icons but
// out of the atlas, leaving room for bigger glyph cells.
const CROPS_USED = new Set([
	"arrowDown", "badgeProfile", "checkGreen", "chestGold", "coin",
	"hammerFind", "hammerGold", "sparkleGold", "starBig",
]);

// ---------------------------------------------------------------------------
// Geometry. Every shape is a list of path commands on Lucide's 24 x 24 grid:
//   ["M", p] ["L", p] ["Q", c, p] ["C", c1, c2, p] ["A", rx, ry, tilt, large,
//   sweep, p] ["Z"], points [x, y]
// so a whole icon can be turned, scaled and fitted before it is written out
// (the lighting is laid over the finished icon, so it always comes from the
// top, however the parts were turned).
// ---------------------------------------------------------------------------
const ID = { f: (p) => p, s: 1, deg: 0, mir: false };
function rot(deg, cx = 12, cy = 12) {
	const a = (deg * Math.PI) / 180, c = Math.cos(a), s = Math.sin(a);
	return { f: ([x, y]) => [cx + (x - cx) * c - (y - cy) * s, cy + (x - cx) * s + (y - cy) * c], s: 1, deg, mir: false };
}
const scale = (k, cx = 12, cy = 12) => ({ f: ([x, y]) => [cx + (x - cx) * k, cy + (y - cy) * k], s: k, deg: 0, mir: false });
const move = (dx, dy) => ({ f: ([x, y]) => [x + dx, y + dy], s: 1, deg: 0, mir: false });
const mirror = (cx = 12) => ({ f: ([x, y]) => [2 * cx - x, y], s: 1, deg: 0, mir: true });
// apply the transforms left to right
const chain = (...ts) => ts.reduce((acc, t) => ({
	f: (p) => t.f(acc.f(p)),
	s: acc.s * t.s,
	deg: (t.mir ? -acc.deg : acc.deg) + t.deg,
	mir: acc.mir !== t.mir,
}), ID);

const dist = (a, b) => Math.hypot(a[0] - b[0], a[1] - b[1]);
const lerp = (a, b, t) => [a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t];

// a closed polygon with rounded corners (r: one radius, or one per corner)
function poly(pts, r = 0) {
	const n = pts.length, cmds = [];
	for (let i = 0; i < n; i++) {
		const p0 = pts[(i - 1 + n) % n], p1 = pts[i], p2 = pts[(i + 1) % n];
		const ri = Array.isArray(r) ? r[i] : r;
		const d1 = dist(p1, p0), d2 = dist(p1, p2);
		const k = Math.min(ri, d1 / 2, d2 / 2);
		if (k <= 0.001) {
			cmds.push([i === 0 ? "M" : "L", p1]);
			continue;
		}
		cmds.push([i === 0 ? "M" : "L", lerp(p1, p0, k / d1)]);
		cmds.push(["Q", p1, lerp(p1, p2, k / d2)]);
	}
	cmds.push(["Z"]);
	return cmds;
}
const box = (x0, y0, x1, y1, r = 0) => poly([[x0, y0], [x1, y0], [x1, y1], [x0, y1]], r);
const ellipse = (cx, cy, rx, ry) => [
	["M", [cx - rx, cy]], ["A", rx, ry, 0, 0, 1, [cx + rx, cy]], ["A", rx, ry, 0, 0, 1, [cx - rx, cy]], ["Z"],
	["B", [cx - rx, cy - ry], [cx + rx, cy + ry]], // bounds only
];
const circle = (cx, cy, r) => ellipse(cx, cy, r, r);
// a path written as SVG (absolute M L H V C Q Z only)
function svgPath(d) {
	const tok = d.match(/[MLHVCQZ]|-?\d*\.?\d+/g);
	const cmds = [];
	let i = 0, cur = [0, 0];
	const num = () => parseFloat(tok[i++]);
	while (i < tok.length) {
		const c = tok[i++];
		if (c === "M" || c === "L") { cur = [num(), num()]; cmds.push([c, cur]); }
		else if (c === "H") { cur = [num(), cur[1]]; cmds.push(["L", cur]); }
		else if (c === "V") { cur = [cur[0], num()]; cmds.push(["L", cur]); }
		else if (c === "C") { const a = [num(), num()], b = [num(), num()]; cur = [num(), num()]; cmds.push(["C", a, b, cur]); }
		else if (c === "Q") { const a = [num(), num()]; cur = [num(), num()]; cmds.push(["Q", a, cur]); }
		else if (c === "Z") cmds.push(["Z"]);
	}
	return cmds;
}
function star(cx, cy, n, r1, r2, rotDeg = -90) {
	const pts = [];
	for (let i = 0; i < 2 * n; i++) {
		const a = ((rotDeg + (i * 180) / n) * Math.PI) / 180;
		const r = i % 2 === 0 ? r1 : r2;
		pts.push([cx + r * Math.cos(a), cy + r * Math.sin(a)]);
	}
	return pts;
}
function sparkle(cx, cy, r) {
	const k = r * 0.16;
	return svgPath(`M ${cx} ${cy - r} C ${cx + k} ${cy - k} ${cx + k} ${cy - k} ${cx + r} ${cy} ` +
		`C ${cx + k} ${cy + k} ${cx + k} ${cy + k} ${cx} ${cy + r} ` +
		`C ${cx - k} ${cy + k} ${cx - k} ${cy + k} ${cx - r} ${cy} ` +
		`C ${cx - k} ${cy - k} ${cx - k} ${cy - k} ${cx} ${cy - r} Z`);
}

// Items: a filled shape, a stroked band (both in the icon's one colour), and
// a `hole` or a `slit` (a stroked hole), drawn in the deep tone (DEEP) with
// no rim round it.
const fill = (cmds) => ({ kind: "fill", cmds, T: ID });
const band = (cmds, w) => ({ kind: "line", cmds, w, T: ID });
const hole = (cmds) => ({ kind: "hole", cmds, T: ID });
const slit = (cmds, w) => ({ kind: "slit", cmds, w, T: ID });
// a face in a deeper (shade) or lighter (glint) tone of the one colour
const shade = (cmds, amount) => ({ kind: "shade", cmds, amount, T: ID });
const glint = (cmds, amount) => ({ kind: "glint", cmds, amount, T: ID });
// A group is a list of items. Every group is one colour and the rim only
// runs round the outside of the whole icon: never a line inside it. A group
// made with `apart(gap, items)` is a separate object, set off from the groups
// before it by a gap in the deep tone (a head above the shoulders). A
// group made with `layer(items)` lies on the groups before it as part of
// the same silhouette, told apart only by its tones (the front hammer of a
// crossed pair, the rings of a target).
const apart = (gap, items) => Object.assign(items, { gap });
const layer = (items) => Object.assign(items, { joined: true });
const turn = (T, groups) => groups.map((g) => Object.assign(g.map((it) => ({ ...it, T: chain(it.T, T) })), { gap: g.gap, joined: g.joined }));

function pathD(cmds, T) {
	const P = (p) => { const q = T.f(p); return `${q[0].toFixed(3)} ${q[1].toFixed(3)}`; };
	const out = [];
	for (const c of cmds) {
		if (c[0] === "M" || c[0] === "L") out.push(`${c[0]} ${P(c[1])}`);
		else if (c[0] === "Q") out.push(`Q ${P(c[1])} ${P(c[2])}`);
		else if (c[0] === "C") out.push(`C ${P(c[1])} ${P(c[2])} ${P(c[3])}`);
		else if (c[0] === "A") {
			const [, rx, ry, tilt, large, sweep, p] = c;
			out.push(`A ${(rx * T.s).toFixed(3)} ${(ry * T.s).toFixed(3)} ${(T.mir ? -tilt : tilt) + T.deg} ${large} ${T.mir ? 1 - sweep : sweep} ${P(p)}`);
		} else if (c[0] === "Z") out.push("Z");
	}
	return out.join(" ");
}
function points(it) {
	const pts = [];
	for (const c of it.cmds) {
		if (c[0] === "A") continue;
		if (c[0] === "B") {
			const [a, b] = [c[1], c[2]];
			pts.push(a, b, [a[0], b[1]], [b[0], a[1]]);
			continue;
		}
		for (const p of c.slice(1)) if (Array.isArray(p)) pts.push(p);
	}
	return pts.map((p) => it.T.f(p));
}
// scales and centres an icon so its longer side (rim included) is `size`
function fitted(groups, size) {
	let x0 = Infinity, y0 = Infinity, x1 = -Infinity, y1 = -Infinity;
	for (const g of groups) for (const it of g) {
		if (it.kind !== "fill" && it.kind !== "line") continue;
		const pad = RIM + 0.5 + (it.kind === "line" ? (it.w * it.T.s) / 2 : 0);
		for (const [x, y] of points(it)) {
			x0 = Math.min(x0, x - pad); y0 = Math.min(y0, y - pad);
			x1 = Math.max(x1, x + pad); y1 = Math.max(y1, y + pad);
		}
	}
	const k = size / Math.max(x1 - x0, y1 - y0);
	const cx = (x0 + x1) / 2, cy = (y0 + y1) / 2;
	return turn(chain(move(12 - cx, 12 - cy), scale(k)), groups);
}

// ---------------------------------------------------------------------------
// The glyphs
// ---------------------------------------------------------------------------
// A sledgehammer standing up: head across the top (`half` each side of the
// handle), handle down to `end`. One group: one silhouette.
function sledge(half = 9.6, end = 25) {
	const l = 12 - half, r = 12 + half;
	const grip = end - 5.6;
	return [
		fill(poly([[10.15, 7.5], [13.85, 7.5], [13.5, end], [10.5, end]], [0.3, 0.3, 1.6, 1.6])),
		fill(poly([[9.9, grip], [14.1, grip], [13.95, end - 0.4], [10.05, end - 0.4]], [0.7, 0.7, 1.7, 1.7])),
		fill(poly([[l + 1.8, 1.4], [r - 1.8, 1.4], [r - 1.8, 8.8], [l + 1.8, 8.8]], 0.6)),
		fill(box(l, 0.6, l + 3.1, 9.6, 1.0)),
		fill(box(r - 3.1, 0.6, r, 9.6, 1.0)),
	];
}

const ICONS = {
	hammer: { groups: turn(rot(45), [sledge()]), fit: 22.5 },
	nail: {
		groups: turn(rot(22), [[
			fill(poly([[10.2, 5.4], [13.8, 5.4], [13.8, 19], [12, 25.4], [10.2, 19]], [0, 0, 0.6, 0.35, 0.6])),
			fill(box(5.8, 1.8, 18.2, 5.8, 1.7)),
		]]),
		fit: 23,
	},
	profile: {
		// the head clear of the shoulders, the gap between them see-through
		// (no shadow under the head: only the shoulders cast the soft one)
		groups: [
			[fill(svgPath("M 3.4 21.4 C 3.4 16.8 7.2 13.8 12 13.8 C 16.8 13.8 20.6 16.8 20.6 21.4 Q 20.6 22.6 19.4 22.6 H 4.6 Q 3.4 22.6 3.4 21.4 Z"))],
			[fill(circle(12, 6.4, 4.4))],
		],
		shadowFrom: [0],
		fit: 21,
	},
	clover: (() => {
		const heart = (cx, cy, s, deg) => {
			const a = (deg * Math.PI) / 180, c = Math.cos(a), sn = Math.sin(a);
			const P = (x, y) => [cx + (x * c - y * sn) * s, cy + (x * sn + y * c) * s];
			return [
				["M", P(0, 1)],
				["C", P(-0.55, 0.62), P(-1.02, 0.25), P(-1.02, -0.2)],
				["C", P(-1.02, -0.64), P(-0.68, -0.95), P(-0.32, -0.95)],
				["C", P(-0.13, -0.95), P(0, -0.83), P(0, -0.66)],
				["C", P(0, -0.83), P(0.13, -0.95), P(0.32, -0.95)],
				["C", P(0.68, -0.95), P(1.02, -0.64), P(1.02, -0.2)],
				["C", P(1.02, 0.25), P(0.55, 0.62), P(0, 1)],
				["Z"],
			];
		};
		// four heart leaves meeting at the middle, the side pair a shade
		// deeper so the leaves read without a line between them
		const d = 4.9, s = 4.55;
		const leaves = [[0, -d, 0], [d, 0, 90], [0, d, 180], [-d, 0, 270]].map(([dx, dy, deg]) => heart(12 + dx, 11.4 + dy, s, deg));
		return {
			groups: [[
				band(svgPath("M 12.4 12.6 C 13 16.4 14.6 19.4 18.2 21.8"), 2.1),
				fill(circle(12, 11.4, 2.2)),
				...leaves.map((cmds) => fill(cmds)),
				shade(leaves[1], 0.17),
				shade(leaves[3], 0.17),
			]],
			fit: 21.5,
		};
	})(),
	// three cubes stacked: one silhouette, each face in its own tone of the
	// colour (top lightest, right deepest), no lines between them
	cubes: (() => {
		const s = 4.7, h = 0.866 * s;
		const faces = (cx, cy) => [
			glint(poly([[cx, cy - s], [cx + h, cy - 0.5 * s], [cx, cy], [cx - h, cy - 0.5 * s]], 0), 0.55),
			shade(poly([[cx - h, cy - 0.5 * s], [cx, cy], [cx, cy + s], [cx - h, cy + 0.5 * s]], 0), 0.1),
			shade(poly([[cx, cy], [cx + h, cy - 0.5 * s], [cx + h, cy + 0.5 * s], [cx, cy + s]], 0), 0.3),
		];
		const o = 12;
		return {
			groups: [[
				fill(poly([
					[o, o - 2 * s], [o + h, o - 1.5 * s], [o + h, o - 0.5 * s], [o + 2 * h, o], [o + 2 * h, o + s],
					[o + h, o + 1.5 * s], [o, o + s], [o - h, o + 1.5 * s], [o - 2 * h, o + s], [o - 2 * h, o],
					[o - h, o - 0.5 * s], [o - h, o - 1.5 * s],
				], [0.6, 0.6, 0, 0.6, 0.6, 0.6, 0, 0.6, 0.6, 0.6, 0, 0.6])),
				...faces(o - h, o + 0.5 * s), ...faces(o + h, o + 0.5 * s), ...faces(o, o - s),
			]],
			fit: 22,
		};
	})(),
	// the Build tab: an anvil, horn to the left, on a splayed foot
	anvil: {
		groups: [[
			fill(svgPath("M 8 6 H 21 Q 21.6 6 21.6 6.6 V 9.6 Q 21.6 10.2 21 10.2 H 17.4 Q 15.8 10.6 15.6 12.4 V 15 Q 15.8 16.6 18 17.6 Q 18.8 18 18.8 18.8 V 20.4 Q 18.8 21 18.2 21 H 5.8 Q 5.2 21 5.2 20.4 V 18.8 Q 5.2 18 6 17.6 Q 8.2 16.6 8.4 15 V 12.4 Q 8.2 10.6 6.6 10.2 C 4.8 9.6 3.4 8.6 2.4 7 Q 2.2 6.6 2.7 6.4 C 4.4 6.1 6.2 6 8 6 Z")),
			shade(svgPath("M 8.4 12.4 Q 8.2 10.6 6.6 10.2 H 17.4 Q 15.8 10.6 15.6 12.4 V 15 Q 15.8 16.6 18 17.6 Q 18.8 18 18.8 18.8 V 20.4 Q 18.8 21 18.2 21 H 5.8 Q 5.2 21 5.2 20.4 V 18.8 Q 5.2 18 6 17.6 Q 8.2 16.6 8.4 15 Z"), 0.16),
		]],
		fit: 22,
	},
	partHead: {
		groups: [[
			fill(box(9.3, 14.4, 14.7, 18.4, [0, 0, 1.2, 1.2])),
			fill(poly([[3.6, 6.2], [20.4, 6.2], [20.4, 15.8], [3.6, 15.8]], 0.8)),
			fill(box(1.8, 5.2, 4.9, 16.8, 1.1)),
			fill(box(19.1, 5.2, 22.2, 16.8, 1.1)),
			shade(box(1.8, 5.2, 4.9, 16.8, 1.1), 0.16),
			shade(box(19.1, 5.2, 22.2, 16.8, 1.1), 0.16),
		]],
		fit: 21.5,
	},
	partHandle: {
		groups: turn(rot(40), [[
			fill(poly([[10.4, 4.2], [13.6, 4.2], [13.3, 21.2], [10.7, 21.2]], [0.5, 0.5, 1.5, 1.5])),
			fill(poly([[10.1, 15.6], [13.9, 15.6], [13.7, 21.6], [10.3, 21.6]], [0.6, 0.6, 1.6, 1.6])),
			fill(box(9.8, 2.4, 14.2, 5.2, 0.7)),
		]]),
		fit: 22.5,
	},
	partSocket: {
		groups: [[
			fill(svgPath("M 2.8 9 L 2.8 14.6 C 2.8 17 7 18.8 12 18.8 C 17 18.8 21.2 17 21.2 14.6 L 21.2 9 Z")),
			fill(ellipse(12, 9, 9.2, 4.1)),
			shade(svgPath("M 2.8 9 C 2.8 11.3 7 13.1 12 13.1 C 17 13.1 21.2 11.3 21.2 9 L 21.2 14.6 C 21.2 17 17 18.8 12 18.8 C 7 18.8 2.8 17 2.8 14.6 Z"), 0.22),
			hole(ellipse(12, 9.1, 4.7, 2.0)),
		]],
		fit: 21.5,
	},
	crosshair: {
		groups: [[
			band(circle(12, 12, 6.7).slice(0, 4), 2.2),
			band(svgPath("M 12 1.7 V 6.1 M 12 17.9 V 22.3 M 1.7 12 H 6.1 M 17.9 12 H 22.3"), 2.2),
			fill(circle(12, 12, 1.75)),
		]],
	},
	spark4: { groups: [[fill(sparkle(12, 12, 10.4))]] },
	star: { groups: [[fill(poly(star(12, 12.8, 5, 10.6, 5.1), 1.1))]] },
	lock: {
		groups: [[
			band(svgPath("M 8 11 V 8.2 C 8 5.6 9.8 3.8 12 3.8 C 14.2 3.8 16 5.6 16 8.2 V 11"), 2.6),
			fill(box(4.4, 10, 19.6, 21.8, 2.6)),
			hole(circle(12, 14.6, 1.75)),
			hole(poly([[11.25, 15.2], [12.75, 15.2], [13.2, 18.7], [10.8, 18.7]], 0.4)),
		]],
	},
	close: { groups: [[band(svgPath("M 6.4 6.4 L 17.6 17.6 M 17.6 6.4 L 6.4 17.6"), 3.6)]] },
	back: { groups: [[band(svgPath("M 15.4 4.6 L 8 12 L 15.4 19.4"), 3.6)]] },
	down: { groups: [[band(svgPath("M 4.6 8.8 L 12 16.2 L 19.4 8.8"), 3.6)]] },
	plus: { groups: [[band(svgPath("M 12 4.6 V 19.4 M 4.6 12 H 19.4"), 3.6)]] },
	arrowBack: { groups: [[band(svgPath("M 19.4 12 H 5.6 M 11.6 5.4 L 5 12 L 11.6 18.6"), 3.6)]] },
	mouse: { groups: [[fill(box(6.2, 2.6, 17.8, 21.4, 5.8)), hole(box(10.9, 5.0, 13.1, 9.6, 1.1))]] },
	tap: {
		groups: [[
			fill(svgPath("M 9 11.6 V 4.9 C 9 3.8 9.8 3 10.8 3 C 11.8 3 12.6 3.8 12.6 4.9 V 9.6 L 16.9 10.4 C 18.5 10.7 19.5 12.1 19.3 13.7 L 18.7 18 C 18.4 20.1 16.7 21.6 14.6 21.6 H 11.9 C 10.6 21.6 9.5 21 8.8 19.9 L 5.6 15.4 C 5 14.6 5.2 13.5 6 12.9 C 6.8 12.3 7.9 12.5 8.4 13.3 L 9 14.2 Z")),
		]],
	},
	flag: {
		groups: [[
			band(svgPath("M 5.4 2.6 V 21.8"), 2.4),
			fill(svgPath("M 6.4 3.6 C 10 2 13.6 5.4 20 3.6 L 17.4 8.4 L 20 13 C 13.6 14.8 10 11.4 6.4 12.8 Z")),
		]],
	},
	home: {
		groups: [[
			fill(box(15.4, 3.8, 18.4, 9.4, 0.5)),
			fill(svgPath("M 2.8 11.6 L 12 3.4 L 21.2 11.6 C 21.7 12.1 21.3 13 20.6 13 H 19 V 19.8 C 19 20.6 18.4 21.2 17.6 21.2 H 6.4 C 5.6 21.2 5 20.6 5 19.8 V 13 H 3.4 C 2.7 13 2.3 12.1 2.8 11.6 Z")),
			hole(box(9.8, 14.2, 14.2, 21.4, [1.2, 1.2, 0, 0])),
		]],
	},
	impact: { groups: [[fill(poly(star(12, 12, 8, 10.8, 6, -90 + 11.25), 0.5))]] },
	target: {
		groups: [[
			fill(circle(12, 12, 9.8)),
		], layer([
			fill(circle(12, 12, 6.7)),
			shade(circle(12, 12, 6.7), 0.26),
		]), layer([
			fill(circle(12, 12, 4.3)),
		]), layer([
			fill(circle(12, 12, 2.0)),
			shade(circle(12, 12, 2.0), 0.26),
		])],
	},
	sparkle: {
		groups: [
			[fill(sparkle(10.6, 13.2, 8.8))],
			apart(1.0, [fill(sparkle(18.8, 5.2, 4.3))]),
		],
	},
	// the Materials kinds pill: three slabs stacked, each lower one a shade
	// deeper and set off from the one above by a gap
	layers: (() => {
		const slab = (dy) => poly([[12, 2.6 + dy], [21.4, 7.6 + dy], [12, 12.6 + dy], [2.6, 7.6 + dy]], 1.3);
		return {
			groups: [
				[fill(slab(9)), shade(slab(9), 0.26)],
				apart(0.9, [fill(slab(4.5)), shade(slab(4.5), 0.13)]),
				apart(0.9, [fill(slab(0))]),
			],
			fit: 21.5,
		};
	})(),
	// the Materials title's sprig: a curved stem with three leaves
	sprig: (() => {
		// an almond leaf from base (x0, y0) to tip (x1, y1), `w` wide
		const leaf = (x0, y0, x1, y1, w) => {
			const dx = x1 - x0, dy = y1 - y0, len = Math.hypot(dx, dy);
			const nx = (-dy / len) * w, ny = (dx / len) * w;
			const a = [x0 + dx * 0.3, y0 + dy * 0.3], b = [x0 + dx * 0.7, y0 + dy * 0.7];
			return svgPath(`M ${x0} ${y0} C ${a[0] + nx} ${a[1] + ny} ${b[0] + nx} ${b[1] + ny} ${x1} ${y1} ` +
				`C ${b[0] - nx} ${b[1] - ny} ${a[0] - nx} ${a[1] - ny} ${x0} ${y0} Z`);
		};
		const leaves = [leaf(9.4, 15.4, 3.2, 9.6, 3.0), leaf(12.6, 11.6, 13.4, 3.0, 3.0), leaf(14.2, 15.8, 21.2, 12.6, 2.8)];
		return {
			groups: [[
				band(svgPath("M 5 21.6 C 8.6 18.2 11.6 14.4 13 9.6"), 1.8),
				...leaves.map((cmds) => fill(cmds)),
				shade(leaves[0], 0.14),
				shade(leaves[2], 0.22),
			]],
			fit: 21.5,
		};
	})(),
	// The sidebar's Potions tab: a round flask with a cork, its liquid a
	// deeper tone below a wavy surface, the cork deeper still, a small round
	// glint on the glass.
	potion: (() => {
		const cx = 12, cy = 15.3, r = 6.6, level = 14.4;
		const half = Math.sqrt(r * r - (level - cy) ** 2);
		const liquid = [
			["M", [cx - half, level]],
			["C", [cx - half + 2.2, level - 1.1], [cx - 1.8, level + 1.0], [cx, level]],
			["C", [cx + 1.8, level - 1.0], [cx + half - 2.2, level + 1.1], [cx + half, level]],
			["A", r, r, 0, 1, 1, [cx - half, level]],
			["Z"],
		];
		return {
			groups: [[
				fill(circle(cx, cy, r)),
				fill(box(10.1, 4.6, 13.9, 10.6, 0.4)),
				fill(box(9.2, 1.6, 14.8, 5.4, 1.1)),
				shade(liquid, 0.2),
				shade(box(9.2, 1.6, 14.8, 5.4, 1.1), 0.3),
				glint(ellipse(9.2, 12.4, 1.2, 1.7), 0.45),
			]],
			fit: 22,
		};
	})(),
	// The Market tab: a stall, its awning striped by tone with a scalloped
	// edge, two posts and a counter a shade deeper than the awning.
	stall: (() => {
		const xs = [4.8, 8.4, 12, 15.6, 19.2];
		const stripe = (x0, x1, cx) => [shade(box(x0, 3.4, x1, 9.2), 0.2), shade(circle(cx, 9.2, 1.8), 0.2)];
		return {
			groups: [[
				fill(box(3, 3.4, 21, 9.2, [1.4, 1.4, 0, 0])),
				...xs.map((x) => fill(circle(x, 9.2, 1.8))),
				band(svgPath("M 5 10.6 V 15.4"), 1.7),
				band(svgPath("M 19 10.6 V 15.4"), 1.7),
				fill(box(3, 14.6, 21, 21, 1.2)),
				...stripe(6.6, 10.2, 8.4),
				...stripe(13.8, 17.4, 15.6),
				shade(box(3, 14.6, 21, 21, 1.2), 0.14),
			]],
			fit: 22,
		};
	})(),
	// The Wheel tab: a prize wheel on a stand, every other slice a deeper
	// tone, a pale hub, and the pointer over its top; the wheel and the
	// pointer are each set apart from what lies behind them by a gap.
	wheel: (() => {
		const cx = 12, cy = 11.4, r = 7.9;
		const at = (deg) => [cx + r * Math.cos((deg * Math.PI) / 180), cy + r * Math.sin((deg * Math.PI) / 180)];
		const slice = (a) => [["M", [cx, cy]], ["L", at(a)], ["A", r, r, 0, 0, 1, at(a + 45)], ["Z"]];
		return {
			groups: [
				[fill(poly([[9.6, 16.4], [14.4, 16.4], [17.2, 22.6], [6.8, 22.6]], [0.6, 0.6, 1.2, 1.2])), shade(box(6.8, 20.6, 17.2, 22.6, [0, 0, 1.2, 1.2]), 0.16)],
				apart(0.8, [
					fill(circle(cx, cy, r)),
					...[0, 90, 180, 270].map((a) => shade(slice(a - 112.5), 0.22)),
					glint(circle(cx, cy, 2.1), 0.5),
				]),
				apart(0.8, [fill(poly([[8.9, 1.2], [15.1, 1.2], [12, 7.4]], [1.1, 1.1, 0.8]))]),
			],
			fit: 22,
		};
	})(),
	// The Stats tab: a winners' podium, the middle step tallest and the
	// two beside it a shade and two shades deeper, a star over the middle
	// one set apart from it by a gap.
	podium: {
		groups: [
			[
				fill(box(1.8, 14.4, 8.6, 22.2, [1.2, 0, 0, 1.2])),
				fill(box(8.4, 10.6, 15.6, 22.2, [1.2, 1.2, 0, 0])),
				fill(box(15.4, 16.6, 22.2, 22.2, [0, 1.2, 1.2, 0])),
				shade(box(1.8, 14.4, 8.6, 22.2, [1.2, 0, 0, 1.2]), 0.16),
				shade(box(15.4, 16.6, 22.2, 22.2, [0, 1.2, 1.2, 0]), 0.28),
			],
			apart(0.8, [fill(poly(star(12, 4.9, 5, 4.8, 2.2), 0.5))]),
		],
		fit: 22,
	},
	// the Materials search box's magnifier
	search: {
		groups: [[
			band(circle(10.2, 10.2, 6.2).slice(0, 4), 2.6),
			band(svgPath("M 14.9 14.9 L 20.6 20.6"), 3.4),
		]],
	},
};

// ---------------------------------------------------------------------------
// Drawing one icon, after the star reference: one colour, a little deeper
// toward the bottom, a pale rim round the outside, a soft light across the
// top and a soft shadow under it; nothing drawn inside the shape. Two cells:
//   base    the shadow and the fill (the game tints it the icon's colour)
//   accent  the rim and the top light (tinted a lighter shade of it)
// Holes and gaps are a deeper tone of the fill. The rim is worked out from
// the finished silhouette (how far each pixel is from its outside edge), so
// it follows only the outside: never the seams between the parts an icon
// is built from, nor the edges of its holes.
// ---------------------------------------------------------------------------
const DEFS = `
<filter id="soft" x="-20%" y="-20%" width="140%" height="140%"><feGaussianBlur stdDeviation="0.6"/></filter>
<linearGradient id="deep" gradientUnits="userSpaceOnUse" x1="0" y1="1" x2="0" y2="23">
	<stop offset="0" stop-color="#FFFFFF"/><stop offset="0.45" stop-color="#F2F2F2"/><stop offset="1" stop-color="#C4C4C4"/>
</linearGradient>
<linearGradient id="light" gradientUnits="userSpaceOnUse" x1="0" y1="1" x2="0" y2="23">
	<stop offset="0" stop-color="#FFFFFF" stop-opacity="0.75"/><stop offset="0.5" stop-color="#FFFFFF" stop-opacity="0"/>
</linearGradient>`;
const FULL = `x="-2" y="-2" width="28" height="28"`;

// `paint` fills (or strokes, for a band) the item; `widen` grows it by a
// stroke that wide
function shapeSvg(it, paint, widen = 0) {
	const d = pathD(it.cmds, it.T);
	if (it.kind === "line" || it.kind === "slit") {
		return `<path d="${d}" fill="none" stroke="${paint}" stroke-width="${Math.max(0, it.w * it.T.s + widen).toFixed(3)}" stroke-linecap="round" stroke-linejoin="round"/>`;
	}
	if (widen > 0) {
		return `<path d="${d}" fill="${paint}" stroke="${paint}" stroke-width="${widen.toFixed(3)}" stroke-linejoin="round"/>`;
	}
	return `<path d="${d}" fill="${paint}"/>`;
}
// the band round an item's edge, `w` wide (half outside, half in)
function edgeSvg(it, w, paint) {
	const d = pathD(it.cmds, it.T);
	const core = it.kind === "line" ? it.w * it.T.s : 0;
	return `<path d="${d}" fill="none" stroke="${paint}" stroke-width="${(core + w).toFixed(3)}" stroke-linecap="round" stroke-linejoin="round"/>`;
}

function iconSvgs(icon) {
	const groups = icon.fit ? fitted(icon.groups, icon.fit === true ? FIT : icon.fit) : icon.groups;
	const shapes = (g) => g.filter((it) => it.kind === "fill" || it.kind === "line");
	const cuts = (g) => g.filter((it) => it.kind === "hole" || it.kind === "slit");
	const all = groups.flatMap(shapes);
	// the groups whose soft shadow is drawn (all, unless the icon says)
	const casters = icon.shadowFrom ? icon.shadowFrom.flatMap((i) => shapes(groups[i])) : all;
	const n = (iconSvgs.n = (iconSvgs.n || 0) + 1);
	const masks = [];
	// the gap round a group made with `apart`, where it lies over the groups
	// before it
	const gapSvg = (g, i, paint) => {
		if (!g.gap || i === 0) return "";
		const under = `u${n}_${i}`;
		if (!masks.some((m) => m.startsWith(`<mask id="${under}"`))) {
			masks.push(`<mask id="${under}" maskUnits="userSpaceOnUse" ${FULL}>` +
				groups.slice(0, i).flatMap(shapes).map((it) => shapeSvg(it, "#FFFFFF", 2 * RIM)).join("") + `</mask>`);
		}
		return `<g mask="url(#${under})">${shapes(g).map((it) => edgeSvg({ ...it, kind: it.kind === "line" ? "line" : "fill" }, 2 * (g.gap + RIM), paint)).join("")}</g>`;
	};

	// the silhouette the rim is worked out from: every shape, grown to the
	// rim's outer edge (gaps and holes are inside it, so they get no rim)
	masks.push(`<mask id="h${n}" maskUnits="userSpaceOnUse" ${FULL}><rect ${FULL} fill="#000000"/>${all.map((it) => shapeSvg(it, "#FFFFFF", 2 * RIM)).join("")}</mask>`);
	// where the top light falls: the shapes, less the deep gaps and holes
	const sil = `s${n}`;
	masks.push(`<mask id="${sil}" maskUnits="userSpaceOnUse" ${FULL}>${all.map((it) => shapeSvg(it, "#FFFFFF")).join("")}` +
		groups.map((g, i) => gapSvg(g, i, "#000000") + cuts(g).map((it) => shapeSvg(it, "#000000")).join("")).join("") + `</mask>`);

	const wrap = (inner, px = ICON_CELL, mask = null) => `<svg xmlns="http://www.w3.org/2000/svg" viewBox="-2 -2 28 28" width="${px}" height="${px}" style="display:block">` +
		`<defs>${DEFS}${masks.join("")}</defs>${mask ? `<g mask="url(#${mask})">${inner}</g>` : inner}</svg>`;
	const tones = (g, kind, paint) => g.filter((it) => it.kind === kind)
		.map((it) => `<path d="${pathD(it.cmds, it.T)}" fill="${paint}" fill-opacity="${it.amount}"/>`).join("");
	const deep = (inner) => (inner ? `<g opacity="${DEEP}">${inner}</g>` : "");
	// each group painted over the ones before it: the gap round it in the
	// deep tone, its fill (out to the rim, so no seam shows between parts; a
	// layer only just past its own edge, so it keeps the tones under it),
	// its shades, then its holes in the deep tone
	const base = wrap(
		`<g transform="translate(0 1.1)" opacity="0.45" filter="url(#soft)">${casters.map((it) => shapeSvg(it, "#0E0604", 2 * RIM + 0.4)).join("")}</g>` +
		groups.map((g, i) => deep(gapSvg(g, i, "#000000")) +
			shapes(g).map((it) => shapeSvg(it, "url(#deep)", g.joined ? 0.2 : 2 * RIM)).join("") +
			tones(g, "shade", "#000000") +
			deep(cuts(g).map((it) => shapeSvg(it, "#000000")).join(""))).join(""),
	);
	// the accent cell, given the rim as a picture (see rimPictures)
	const accent = (rim) => wrap(groups.map((g) => tones(g, "glint", "#FFFFFF")).join("") +
		`<rect ${FULL} fill="url(#light)" mask="url(#${sil})"/>` +
		`<image href="${rim}" ${FULL} preserveAspectRatio="none"/>`);
	return { base, accent, hull: wrap(`<rect ${FULL} fill="#FFFFFF"/>`, RIM_SS * ICON_CELL, `h${n}`) };
}

// ---------------------------------------------------------------------------
// Packing and output
// ---------------------------------------------------------------------------
// Shelf packing, tallest first: returns {x, y} for each item ({size}).
function pack(items) {
	const order = items.map((it, i) => i).sort((a, b) => items[b].size - items[a].size || a - b);
	const at = new Array(items.length);
	let x = 0, y = 0, shelf = 0;
	for (const i of order) {
		const s = items[i].size;
		if (x + s > ATLAS) {
			x = 0;
			y += shelf + GAP;
			shelf = 0;
		}
		if (y + s > ATLAS) throw new Error("the icons don't fit in the atlas");
		at[i] = { x, y };
		x += s + GAP;
		shelf = Math.max(shelf, s);
	}
	return at;
}

function page(items, at, bg) {
	const html = items.map((it, i) =>
		`<div style="position:absolute;left:${at[i].x}px;top:${at[i].y}px;width:${it.size}px;height:${it.size}px">${it.html}</div>`).join("");
	return `<html><body style="margin:0;background:${bg || "transparent"}"><div style="position:relative;width:${ATLAS}px;height:${ATLAS}px">${html}</div></body></html>`;
}

// The rims, worked out in the browser: each silhouette drawn RIM_SS times
// bigger, the distance from every pixel inside it to the nearest pixel
// outside (an exact Euclidean distance transform), the rim being the
// pixels nearer than its width, then shrunk to a cell by averaging. Returns
// a PNG data URL for each.
const RIM_SS = 4;
async function rimPictures(browser, hulls) {
	const p = await browser.newPage();
	const out = await p.evaluate(async ({ hulls, ss, cell, width }) => {
		const N = ss * cell;
		const INF = 1e20;
		// 1D squared distance transform (Felzenszwalb and Huttenlocher)
		const f = new Float64Array(N), d = new Float64Array(N), v = new Int32Array(N), z = new Float64Array(N + 1);
		function dt1(n) {
			let k = 0;
			v[0] = 0; z[0] = -INF; z[1] = INF;
			for (let q = 1; q < n; q++) {
				let s;
				for (;;) {
					s = (f[q] + q * q - (f[v[k]] + v[k] * v[k])) / (2 * q - 2 * v[k]);
					if (s <= z[k]) k--; else break;
				}
				k++; v[k] = q; z[k] = s; z[k + 1] = INF;
			}
			k = 0;
			for (let q = 0; q < n; q++) {
				while (z[k + 1] < q) k++;
				d[q] = (q - v[k]) * (q - v[k]) + f[v[k]];
			}
		}
		const results = [];
		for (const svg of hulls) {
			const img = new Image();
			img.src = "data:image/svg+xml;base64," + btoa(svg);
			await img.decode();
			const c = document.createElement("canvas");
			c.width = c.height = N;
			const g = c.getContext("2d");
			g.drawImage(img, 0, 0, N, N);
			const a = g.getImageData(0, 0, N, N).data;
			const grid = new Float64Array(N * N);
			for (let i = 0; i < N * N; i++) grid[i] = a[i * 4 + 3] >= 128 ? INF : 0;
			for (let x = 0; x < N; x++) {
				for (let y = 0; y < N; y++) f[y] = grid[y * N + x];
				dt1(N);
				for (let y = 0; y < N; y++) grid[y * N + x] = d[y];
			}
			for (let y = 0; y < N; y++) {
				for (let x = 0; x < N; x++) f[x] = grid[y * N + x];
				dt1(N);
				for (let x = 0; x < N; x++) grid[y * N + x] = d[x];
			}
			// coverage of each small pixel by the rim, then averaged down
			const cov = new Float64Array(N * N);
			for (let i = 0; i < N * N; i++) {
				const alpha = a[i * 4 + 3] / 255;
				const dist = Math.sqrt(grid[i]) - 0.5;
				cov[i] = alpha * Math.min(1, Math.max(0, width - dist + 0.5));
			}
			const o = document.createElement("canvas");
			o.width = o.height = cell;
			const og = o.getContext("2d");
			const im = og.createImageData(cell, cell);
			for (let y = 0; y < cell; y++) for (let x = 0; x < cell; x++) {
				let sum = 0;
				for (let j = 0; j < ss; j++) for (let i = 0; i < ss; i++) sum += cov[(y * ss + j) * N + x * ss + i];
				const k = (y * cell + x) * 4;
				im.data[k] = im.data[k + 1] = im.data[k + 2] = 255;
				im.data[k + 3] = Math.round((255 * sum) / (ss * ss));
			}
			og.putImageData(im, 0, 0);
			results.push(o.toDataURL("image/png"));
		}
		return results;
	}, { hulls, ss: RIM_SS, cell: ICON_CELL, width: (2 * RIM * RIM_SS * ICON_CELL) / 28 });
	await p.close();
	return out;
}

async function shoot(browser, html, w, h, file, transparent) {
	const p = await browser.newPage({ viewport: { width: w, height: h }, deviceScaleFactor: 1 });
	await p.setContent(html);
	await p.screenshot({ path: file, omitBackground: transparent, clip: { x: 0, y: 0, width: w, height: h } });
	await p.close();
}

// The cut-out icons in assets/icons, with their sizes (square PNGs).
function crops() {
	const index = JSON.parse(fs.readFileSync(path.join(CROPS, "icons.json"), "utf8"));
	const out = [];
	for (const name of Object.keys(index).sort()) {
		const file = path.join(CROPS, `${name}.png`);
		if (!fs.existsSync(file) || !CROPS_USED.has(name)) continue;
		const data = fs.readFileSync(file);
		const size = data.readUInt32BE(16); // the PNG's width (IHDR)
		if (!FALLBACK[name]) throw new Error(`no FALLBACK for the cut-out icon ${name}`);
		out.push({ name, size, tint: !!index[name].tint, src: `data:image/png;base64,${data.toString("base64")}` });
	}
	return out;
}

const rect = (r) => `{ x = ${r.x}, y = ${r.y}, size = ${r.size} }`;

async function main() {
	const args = process.argv.slice(2);
	const sheetAt = args.indexOf("--sheet");
	const sheet = sheetAt >= 0 ? args[sheetAt + 1] : null;

	// everything that goes in the atlas: drawn glyph cells, then the cut-outs
	const items = [];
	const entries = [];
	const cuts = crops();
	// a cut-out of a glyph's name replaces it (the glyph's cells stay packed,
	// so the sheet keeps its layout)
	const cutNames = new Set(cuts.map((crop) => crop.name));
	const browser = await chromium.launch();
	const drawn = Object.entries(ICONS).map(([name, icon]) => [name, iconSvgs(icon)]);
	const rims = await rimPictures(browser, drawn.map(([, svgs]) => svgs.hull));
	drawn.forEach(([name, svgs], i) => {
		const base = items.length;
		items.push({ size: ICON_CELL, html: svgs.base, svg: svgs.base });
		const accent = items.length;
		const svg = svgs.accent(rims[i]);
		items.push({ size: ICON_CELL, html: svg, svg });
		if (!cutNames.has(name)) entries.push({ name, base, accent, fixed: false, glyph: true });
	});
	for (const crop of cuts) {
		const base = items.length;
		items.push({ size: crop.size, html: `<img src="${crop.src}" style="display:block;width:${crop.size}px;height:${crop.size}px">`, src: crop.src });
		const [fallback, color, accent] = FALLBACK[crop.name];
		entries.push({ name: crop.name, base, accent: null, fixed: !crop.tint, glyph: false, fallback, color, accentColor: accent });
	}
	const at = pack(items);
	const where = (i) => ({ x: at[i].x, y: at[i].y, size: items[i].size });

	const texDir = path.join(ROOT, "assets", "textures");
	await shoot(browser, page(items, at), ATLAS, ATLAS, path.join(texDir, "IconAtlas.png"), true);

	if (sheet) {
		// a check sheet: base + accent composed and tinted, on a dark ground
		const tints = ["#FFF4EE", "#FFC94D"];
		const shown = [];
		for (const e of entries) {
			const b = items[e.base];
			for (const tint of tints) {
				const baseHtml = b.svg ? tinted(b.svg, e.fixed ? null : tint) : b.html;
				shown.push(`<div style="position:relative;width:96px;height:96px;display:flex;align-items:center;justify-content:center;overflow:hidden">` +
					`<div style="position:relative;flex:none;width:${b.size}px;height:${b.size}px;transform:scale(${96 / b.size})">${baseHtml}` +
					(e.accent !== null ? `<div style="position:absolute;inset:0">${tinted(items[e.accent].svg, tint === "#FFC94D" ? "#E58A2A" : "#FFC94D")}</div>` : "") +
					`</div></div>`);
			}
		}
		const html = `<html><body style="margin:0;display:flex;flex-wrap:wrap;width:1152px;background:#2A1F24">` +
			shown.join("") + `</body></html>`;
		await shoot(browser, html, 1152, Math.ceil(shown.length / 12) * 96, sheet, false);
	}
	await browser.close();

	// where each icon sits
	const lines = [
		"--!strict",
		"-- Where each icon sits in the icon atlas (written by tools/icons/icons.cjs;",
		`-- edit through it): a ${ATLAS} x ${ATLAS} image of square cells, each a rect`,
		"-- { x, y, size } in pixels. A drawn glyph (`glyph`) has a base cell and,",
		"-- for a second colour, an accent cell drawn over it in the icon's accent",
		"-- colour; its cell holds the 24-unit icon in 28 units, so it is drawn",
		"-- GLYPH_SCALE bigger. The rest are icons cut out of the UI references.",
		"-- A fixed icon keeps its own colours; the others are tinted.",
		"-- The image is Shared.TextureIds.IconAtlas; without it the vector icons",
		"-- (IconData) are drawn instead, a cut-out icon its `fallback` vector in",
		"-- `color` and `accentColor` (hex).",
		"",
		"export type Rect = { x: number, y: number, size: number }",
		"export type Entry = {",
		"\tbase: Rect,",
		"\taccent: Rect?,",
		"\tfixed: boolean?,",
		"\tglyph: boolean?,",
		"\tfallback: string?,",
		"\tcolor: string?,",
		"\taccentColor: string?,",
		"}",
		"",
		"local IconAtlas = {",
		`\tSIZE = ${ATLAS},`,
		"\tGLYPH_SCALE = 28 / 24,",
		"\ticons = {",
		...entries.map((e) => {
			const parts = [`base = ${rect(where(e.base))}`];
			if (e.accent !== null) parts.push(`accent = ${rect(where(e.accent))}`);
			if (e.fixed) parts.push("fixed = true");
			if (e.glyph) parts.push("glyph = true");
			if (e.fallback) parts.push(`fallback = "${e.fallback}"`);
			if (e.color) parts.push(`color = "${e.color}"`);
			if (e.accentColor) parts.push(`accentColor = "${e.accentColor}"`);
			return `\t\t${e.name} = { ${parts.join(", ")} },`;
		}),
		"\t} :: { [string]: Entry },",
		"}",
		"",
		"return IconAtlas",
		"",
	];
	fs.writeFileSync(path.join(ROOT, "src", "client", "IconAtlas.luau"), lines.join("\n"));

	console.log(`icons: ${entries.length} (${items.length} cells)`);
}

// A cell shown tinted the way Roblox's ImageColor3 does it (multiply).
function tinted(svg, color) {
	if (!color) return svg;
	return `<div style="position:relative;width:100%;height:100%">${svg}` +
		`<div style="position:absolute;inset:0;background:${color};mix-blend-mode:multiply;` +
		`-webkit-mask:url('data:image/svg+xml;utf8,${encodeURIComponent(svg)}') center/100% 100% no-repeat"></div></div>`;
}

main().catch((e) => {
	console.error(e);
	process.exit(1);
});
