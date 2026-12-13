#!/usr/bin/env node
// Packs the game's flat icons into one atlas image:
//
//   assets/textures/IconAtlas.png  1024 x 1024, holding two kinds of icon:
//     - glyphs drawn here in the mockups' style -- chunky filled shapes with
//       a thick dark outline, a soft drop shadow and a top-lit gloss -- in
//       cells of 80 px. Each has a base cell (outline, shadow, the main fill)
//       and, if it has a second colour, an accent cell drawn over it. Fills
//       are white-to-grey so the game tints each cell with the icon's colour
//       (ImageColor3); the outline stays near black under any tint.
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
const ICON_CELL = 80; // a drawn glyph's cell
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
const OUT = "#22140E"; // outline
const OUTLINE_W = 2.6; // outline width (grid units, 24 to the icon)

// ---------------------------------------------------------------------------
// Shapes, on Lucide's 24 x 24 grid. A shape is an SVG element without fill
// or stroke; `line(d, w)` is a stroke of width w (drawn as a band).
// ---------------------------------------------------------------------------
const P = (d, extra = "") => ({ tag: `<path d="${d}" ${extra}/>` });
const C = (cx, cy, r) => ({ tag: `<circle cx="${cx}" cy="${cy}" r="${r}"/>` });
const R = (x, y, w, h, rx = 0, tf = "") =>
	({ tag: `<rect x="${x}" y="${y}" width="${w}" height="${h}" rx="${rx}" ${tf ? `transform="${tf}"` : ""}/>` });
const L = (d, w) => ({ tag: `<path d="${d}"/>`, line: w });
const G = (tf, shapes) => shapes.map((s) => ({ ...s, tag: `<g transform="${tf}">${s.tag}</g>` }));
// a detail drawn on top in its own colour
const D = (tag, color = "#2A1A12") => ({ raw: tag.replace("/>", ` fill="${color}"/>`) });
const DL = (d, w, color = "#2A1A12") =>
	({ raw: `<path d="${d}" fill="none" stroke="${color}" stroke-width="${w}" stroke-linecap="round" stroke-linejoin="round"/>` });

function star(cx, cy, n, r1, r2, rot = -90) {
	const pts = [];
	for (let i = 0; i < 2 * n; i++) {
		const a = ((rot + (i * 180) / n) * Math.PI) / 180;
		const r = i % 2 === 0 ? r1 : r2;
		pts.push(`${(cx + r * Math.cos(a)).toFixed(2)} ${(cy + r * Math.sin(a)).toFixed(2)}`);
	}
	return `M ${pts.join(" L ")} Z`;
}

function sparkle(cx, cy, r) {
	const k = r * 0.16;
	return `M ${cx} ${cy - r} C ${cx + k} ${cy - k} ${cx + k} ${cy - k} ${cx + r} ${cy} ` +
		`C ${cx + k} ${cy + k} ${cx + k} ${cy + k} ${cx} ${cy + r} ` +
		`C ${cx - k} ${cy + k} ${cx - k} ${cy + k} ${cx - r} ${cy} ` +
		`C ${cx - k} ${cy - k} ${cx - k} ${cy - k} ${cx} ${cy - r} Z`;
}

const hammerShapes = (flip = false) => {
	const handle = R(-6.6, -1.7, 13.2, 3.4, 1.7, "translate(8.4 14.6) rotate(-45)");
	const head = R(-6.2, -3.1, 12.4, 6.2, 1.3, "translate(15.2 8.3) rotate(45)");
	const collar = R(-1.9, -2.1, 3.8, 4.2, 0.8, "translate(12.6 10.9) rotate(45)");
	const tf = flip ? "translate(24 0) scale(-1 1)" : "";
	const wrap = (s) => (tf ? G(tf, [s])[0] : s);
	return { main: [wrap(head)], accent: [wrap(handle), wrap(collar)] };
};

const cubeFaces = {
	top: "M 12 3 L 20.5 7.6 L 12 12.2 L 3.5 7.6 Z",
	left: "M 3.5 7.6 L 12 12.2 V 21 L 3.5 16.4 Z",
	right: "M 12 12.2 L 20.5 7.6 V 16.4 L 12 21 Z",
};

const ICONS = {
	coin_: {
		fixed: true,
		main: [C(12, 12, 9.2)],
		fill: "url(#gold)",
		top: [
			{ raw: `<circle cx="12" cy="12" r="6.3" fill="none" stroke="#C0700E" stroke-width="1.4"/>` },
			{ raw: `<path d="M 7.2 8.6 A 6.3 6.3 0 0 1 12.4 5.7" fill="none" stroke="#FFF6CF" stroke-width="1.3" stroke-linecap="round" opacity="0.9"/>` },
		],
	},
	hammer: hammerShapes(),
	hammers: {
		main: [...G("translate(-1.6 1) scale(0.88)", hammerShapes().main), ...G("translate(4.7 1) scale(0.88)", hammerShapes(true).main)],
		accent: [...G("translate(-1.6 1) scale(0.88)", hammerShapes().accent), ...G("translate(4.7 1) scale(0.88)", hammerShapes(true).accent)],
	},
	profile: {
		main: [C(12, 7.6, 4.4), P("M 4 20.4 C 4 15.4 7.5 13.2 12 13.2 C 16.5 13.2 20 15.4 20 20.4 C 20 21.2 19.4 21.6 18.7 21.6 H 5.3 C 4.6 21.6 4 21.2 4 20.4 Z")],
	},
	train: {
		main: [R(4.6, 5.6, 3.6, 12.8, 1.3), R(15.8, 5.6, 3.6, 12.8, 1.3)],
		accent: [R(8, 10.5, 8, 3, 0.8), R(1.6, 8.2, 3.2, 7.6, 1.1), R(19.2, 8.2, 3.2, 7.6, 1.1)],
	},
	power: {
		main: [P("M 3 20.5 V 13.5 C 3 10 5.5 8 8.5 8 C 11 8 12.75 9.5 13.25 11.75 C 13.5 10.5 13.75 9.5 13.75 8.75 C 12.25 8.25 11.75 6.75 12 5.25 C 12.25 3 14 1.75 16 1.75 C 18.25 1.75 19.75 3.25 19.75 5.25 C 19.75 6.75 19.25 7.75 18.5 8.5 C 19.5 10 20.25 12 20.25 15 C 20.25 18.5 18.25 20.5 15.5 20.5 H 3 Z")],
		top: [DL("M 13.25 11.75 C 12.75 13 11.75 13.75 10.5 14", 1.2, "#8A6A50")],
	},
	impact: {
		main: [P(star(12, 12, 8, 10.6, 5.6, -90 + 11.25))],
		accent: [P(star(12, 12, 8, 5.6, 3.2, -90))],
	},
	target: {
		main: [C(12, 12, 9.6)],
		accent: [L("M 12 5.4 A 6.6 6.6 0 1 1 11.99 5.4", 2.4)],
		top: [D(`<circle cx="12" cy="12" r="2.6"/>`, "#C83A2E")],
	},
	star: { main: [P(star(12, 12.6, 5, 10.4, 4.9))] },
	bolt: { main: [P("M 13.8 1.8 L 4.6 13.6 H 10.8 L 9.4 22.2 L 19.4 9.6 H 13.2 Z")] },
	shield: {
		main: [P("M 12 2.4 L 20.4 5.6 V 11.6 C 20.4 16.6 16.8 20 12 21.8 C 7.2 20 3.6 16.6 3.6 11.6 V 5.6 Z")],
		accent: [P("M 12 5.6 L 17.4 7.7 V 11.7 C 17.4 14.9 15.2 17.2 12 18.5 Z")],
	},
	chest: {
		main: [R(3, 10.4, 18, 10.4, 1.6), P("M 3 11.2 V 8.6 C 3 5.8 5 4 7.6 4 H 16.4 C 19 4 21 5.8 21 8.6 V 11.2 Z")],
		accent: [R(3, 10.2, 18, 2.4, 0.4), R(9.6, 8.8, 4.8, 6, 1.1)],
		top: [D(`<circle cx="12" cy="11.4" r="1"/>`), D(`<rect x="11.5" y="11.6" width="1" height="2" rx="0.4"/>`)],
	},
	lock: {
		accent: [L("M 8 11 V 8 C 8 5.4 9.8 3.8 12 3.8 C 14.2 3.8 16 5.4 16 8 V 11", 2.6)],
		main: [R(4.6, 10.2, 14.8, 11, 2.2)],
		top: [D(`<circle cx="12" cy="14.6" r="1.6"/>`), D(`<rect x="11.2" y="15" width="1.6" height="3.4" rx="0.6"/>`)],
	},
	check: { main: [L("M 5 12.6 L 10 17.6 L 19.4 6.8", 3.8)] },
	close: { main: [L("M 6.4 6.4 L 17.6 17.6 M 17.6 6.4 L 6.4 17.6", 3.8)] },
	ruler: {
		main: [R(-9.6, -3.4, 19.2, 6.8, 1.2, "translate(12 12) rotate(-45)")],
		top: [DL("M 8.4 10.8 L 10 12.4 M 10.8 8.4 L 13.2 10.8 M 13.2 6 L 14.8 7.6 M 6 13.2 L 8.4 15.6 M 15.6 3.6 L 18 6", 1.1, "#6A5040")],
	},
	nail: {
		main: [P("M 10.3 6.4 H 13.7 V 17 L 12 22 L 10.3 17 Z")],
		accent: [R(5.4, 2.6, 13.2, 4, 1.4)],
	},
	flag: {
		accent: [R(4, 2.6, 2.6, 19.2, 1.2)],
		main: [P("M 6.6 3.6 H 19.6 L 16.4 8.2 L 19.6 12.8 H 6.6 Z")],
	},
	search: {
		main: [L("M 10.4 4.2 A 6.2 6.2 0 1 1 10.39 4.2", 3)],
		accent: [L("M 15.4 15.4 L 20.2 20.2", 4)],
		top: [{ raw: `<circle cx="10.4" cy="10.4" r="4.7" fill="#FFFFFF" opacity="0.28"/>` }],
	},
	tap: {
		main: [P("M 9 11.6 V 4.9 C 9 3.8 9.8 3 10.8 3 C 11.8 3 12.6 3.8 12.6 4.9 V 9.6 L 16.9 10.4 C 18.5 10.7 19.5 12.1 19.3 13.7 L 18.7 18 C 18.4 20.1 16.7 21.6 14.6 21.6 H 11.9 C 10.6 21.6 9.5 21 8.8 19.9 L 5.6 15.4 C 5 14.6 5.2 13.5 6 12.9 C 6.8 12.3 7.9 12.5 8.4 13.3 L 9 14.2 Z")],
	},
	back: { main: [L("M 15.4 4.6 L 8 12 L 15.4 19.4", 3.8)] },
	next: { main: [L("M 8.6 4.6 L 16 12 L 8.6 19.4", 3.8)] },
	down: { main: [L("M 4.6 8.8 L 12 16.2 L 19.4 8.8", 3.8)] },
	plus: { main: [L("M 12 4.6 V 19.4 M 4.6 12 H 19.4", 3.8)] },
	play: { main: [P("M 7.2 4 C 7.2 3.2 8 2.8 8.7 3.2 L 20 10.8 C 20.6 11.2 20.6 12.8 20 13.2 L 8.7 20.8 C 8 21.2 7.2 20.8 7.2 20 Z")] },
	stop: { main: [R(5.4, 5.4, 13.2, 13.2, 2.4)] },
	pause: { main: [R(5.6, 4.4, 4.6, 15.2, 1.5), R(13.8, 4.4, 4.6, 15.2, 1.5)] },
	sparkle: {
		main: [P(sparkle(10.6, 13.2, 8.8))],
		accent: [P(sparkle(19, 5, 3.6))],
	},
	mouse: {
		main: [R(6.2, 2.6, 11.6, 18.8, 5.8)],
		accent: [R(10.9, 5.6, 2.2, 4.6, 1.1)],
		top: [DL("M 6.4 11.6 H 17.6", 0.9, "#8A7A70")],
	},
	pause_: null,
	home: {
		main: [P("M 2.8 11.6 L 12 3.4 L 21.2 11.6 C 21.7 12.1 21.3 13 20.6 13 H 19 V 19.8 C 19 20.6 18.4 21.2 17.6 21.2 H 6.4 C 5.6 21.2 5 20.6 5 19.8 V 13 H 3.4 C 2.7 13 2.3 12.1 2.8 11.6 Z")],
		accent: [R(9.8, 14, 4.4, 7.2, 1)],
	},
	bars: { main: [R(3.4, 12.6, 4.8, 8.4, 1.2), R(9.6, 8, 4.8, 13, 1.2), R(15.8, 3, 4.8, 18, 1.2)] },
	clover: {
		main: [C(8.4, 8.2, 4), C(15.6, 8.2, 4), C(8.4, 14.4, 4), C(15.6, 14.4, 4)],
		accent: [L("M 12 12.6 C 12.5 16 13.6 18.8 16.8 21.2", 2.2)],
	},
	clock: {
		main: [C(12, 12, 9.8)],
		accent: [L("M 12 3.4 A 8.6 8.6 0 1 1 11.99 3.4", 1.8)],
		top: [DL("M 12 6.8 V 12 L 15.6 14.2", 2, "#2A1A12"), D(`<circle cx="12" cy="12" r="1.2"/>`)],
	},
	grid: { main: [R(3.4, 3.4, 7.6, 7.6, 1.8), R(13, 3.4, 7.6, 7.6, 1.8), R(3.4, 13, 7.6, 7.6, 1.8), R(13, 13, 7.6, 7.6, 1.8)] },
	block: {
		main: [P("M 2.8 10 H 17.4 V 20 H 2.8 Z"), P("M 17.4 10 L 21.2 6.2 V 16.2 L 17.4 20 Z")],
		accent: [P("M 2.8 10 L 6.6 6.2 H 21.2 L 17.4 10 Z")],
		top: [{ raw: `<path d="M 17.4 10 L 21.2 6.2 V 16.2 L 17.4 20 Z" fill="#000000" opacity="0.22"/>` }],
	},
	cube: {
		main: [P(cubeFaces.left), P(cubeFaces.right)],
		accent: [P(cubeFaces.top)],
		top: [{ raw: `<path d="${cubeFaces.right}" fill="#000000" opacity="0.24"/>` }],
	},
	cubes: (() => {
		const at = [[-4.6, 4.2], [4.6, 4.2], [0, -3.8]];
		const tf = (x, y) => `translate(${12 + x} ${12 + y}) scale(0.56) translate(-12 -12)`;
		const main = [], accent = [], top = [];
		for (const [x, y] of at) {
			main.push(...G(tf(x, y), [P(cubeFaces.left), P(cubeFaces.right)]));
			accent.push(...G(tf(x, y), [P(cubeFaces.top)]));
			top.push({ raw: `<g transform="${tf(x, y)}"><path d="${cubeFaces.right}" fill="#000000" opacity="0.24"/></g>` });
		}
		return { main, accent, top };
	})(),
	// the hammer screen's part slots (silhouettes) and stat rows
	partHead: {
		main: [R(2.6, 6.4, 18.8, 9.2, 2.6), R(9.2, 14.4, 5.6, 4.2, 1.2)],
		top: [{ raw: `<rect x="2.6" y="6.4" width="4" height="9.2" rx="1.6" fill="#000000" opacity="0.14"/>` },
			{ raw: `<rect x="17.4" y="6.4" width="4" height="9.2" rx="1.6" fill="#000000" opacity="0.14"/>` }],
	},
	partHandle: {
		main: [R(-10, -1.9, 20, 3.8, 1.9, "translate(12 12) rotate(-55)")],
		accent: [R(-2.2, -2.5, 4.4, 5, 1.1, "translate(17.2 4.6) rotate(-55)")],
	},
	partSocket: {
		main: [P("M 3.4 9.4 V 14.6 C 3.4 17.2 7.3 19.2 12 19.2 C 16.7 19.2 20.6 17.2 20.6 14.6 V 9.4 Z")],
		accent: [P("M 3.4 9.4 C 3.4 6.8 7.3 4.8 12 4.8 C 16.7 4.8 20.6 6.8 20.6 9.4 C 20.6 12 16.7 14 12 14 C 7.3 14 3.4 12 3.4 9.4 Z")],
		top: [D(`<ellipse cx="12" cy="9.4" rx="4.4" ry="2.1"/>`, "#3A2A20")],
	},
	crosshair: {
		main: [L("M 12 5 A 7 7 0 1 1 11.99 5", 2.4), L("M 12 1.8 V 6.2 M 12 17.8 V 22.2 M 1.8 12 H 6.2 M 17.8 12 H 22.2", 2.4)],
		top: [D(`<circle cx="12" cy="12" r="2"/>`, "#FFFFFF")],
	},
	spark4: { main: [P(sparkle(12, 12, 10.4))] },
	mouseLine: {
		main: [L("M 12 2.8 C 15.1 2.8 17.6 5.3 17.6 8.4 V 15.6 C 17.6 18.7 15.1 21.2 12 21.2 C 8.9 21.2 6.4 18.7 6.4 15.6 V 8.4 C 6.4 5.3 8.9 2.8 12 2.8 Z", 2.2), L("M 12 3.4 V 9.2", 2.2)],
	},
	arrowBack: { main: [L("M 19.4 12 H 5.6 M 11.6 5.4 L 5 12 L 11.6 18.6", 3.8)] },
	arrowdown: { main: [L("M 12 3.8 V 17.4 M 5.8 12.6 L 12 18.8 L 18.2 12.6", 3.6)] },
	material: null,
};
ICONS.material = ICONS.block;
delete ICONS.pause_;
delete ICONS.coin_; // the coin is cut from the references (see FALLBACK)

// ---------------------------------------------------------------------------
// Drawing one icon layer
// ---------------------------------------------------------------------------
const DEFS = `
<linearGradient id="gm" gradientUnits="userSpaceOnUse" x1="0" y1="2" x2="0" y2="22">
	<stop offset="0" stop-color="#FFFFFF"/><stop offset="0.5" stop-color="#F4F4F4"/><stop offset="1" stop-color="#BEBEBE"/>
</linearGradient>
<linearGradient id="gold" gradientUnits="userSpaceOnUse" x1="0" y1="2" x2="0" y2="22">
	<stop offset="0" stop-color="#FFF0A0"/><stop offset="0.45" stop-color="#FFC83A"/><stop offset="1" stop-color="#E58A14"/>
</linearGradient>`;

function fillShape(s, fill) {
	if (s.line) {
		return s.tag.replace("/>", ` fill="none" stroke="${fill}" stroke-width="${s.line}" stroke-linecap="round" stroke-linejoin="round"/>`);
	}
	return `<g fill="${fill}">${s.tag}</g>`;
}

function outlineShape(s, color, extra) {
	const w = (s.line || 0) + extra;
	return `<g fill="${s.line ? "none" : color}" stroke="${color}" stroke-width="${w}" stroke-linecap="round" stroke-linejoin="round">${s.tag}</g>`;
}

function iconSvg(icon, layer) {
	const all = [...(icon.main || []), ...(icon.accent || [])];
	const parts = [];
	if (layer === "base") {
		// the drop shadow, then the outline round everything, then the main fill
		parts.push(`<g transform="translate(0 1.1)" opacity="0.5">${all.map((s) => outlineShape(s, "#120A06", OUTLINE_W)).join("")}</g>`);
		parts.push(all.map((s) => outlineShape(s, OUT, OUTLINE_W)).join(""));
		const fill = icon.fill || "url(#gm)";
		parts.push((icon.main || []).map((s) => fillShape(s, fill)).join(""));
		if (!icon.accent) {
			parts.push((icon.top || []).map((t) => t.raw).join(""));
		}
	} else {
		parts.push((icon.accent || []).map((s) => fillShape(s, "url(#gm)")).join(""));
		parts.push((icon.top || []).map((t) => t.raw).join(""));
	}
	return `<svg xmlns="http://www.w3.org/2000/svg" viewBox="-2 -2 28 28" width="${ICON_CELL}" height="${ICON_CELL}" style="display:block"><defs>${DEFS}</defs>${parts.join("")}</svg>`;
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
		if (!fs.existsSync(file)) continue;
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
	for (const [name, icon] of Object.entries(ICONS)) {
		if (!icon) continue;
		const base = items.length;
		items.push({ size: ICON_CELL, html: iconSvg(icon, "base"), svg: iconSvg(icon, "base") });
		let accent = null;
		if (icon.accent) {
			accent = items.length;
			items.push({ size: ICON_CELL, html: iconSvg(icon, "accent"), svg: iconSvg(icon, "accent") });
		}
		if (!cutNames.has(name)) entries.push({ name, base, accent, fixed: !!icon.fixed, glyph: true });
	}
	for (const crop of cuts) {
		const base = items.length;
		items.push({ size: crop.size, html: `<img src="${crop.src}" style="display:block;width:${crop.size}px;height:${crop.size}px">`, src: crop.src });
		const [fallback, color, accent] = FALLBACK[crop.name];
		entries.push({ name: crop.name, base, accent: null, fixed: !crop.tint, glyph: false, fallback, color, accentColor: accent });
	}
	const at = pack(items);
	const where = (i) => ({ x: at[i].x, y: at[i].y, size: items[i].size });

	const browser = await chromium.launch();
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
				shown.push(`<div style="position:relative;width:96px;height:96px;display:flex;align-items:center;justify-content:center">` +
					`<div style="position:relative;width:${Math.min(96, b.size)}px;height:${Math.min(96, b.size)}px;transform:scale(${96 / b.size})">${baseHtml}` +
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
