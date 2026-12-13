#!/usr/bin/env node
// Helpers for the Lune UI previews (tools/uipreview):
//   node tools/uipreview/shoot.cjs measure STRINGS.json WIDTHS.json FONT.ttf
//       measures each [text, size] in the font, writes {"size|text": width}
//   node tools/uipreview/shoot.cjs shoot PAGE.html OUT.png FONT.ttf ATLAS.png
//       screenshots the page, the font filled in for BANNER_FONT and the
//       image for ATLAS_URL
// Needs Playwright with Chromium (require('playwright')).

const fs = require("fs");
const { chromium } = require("playwright");

const [mode, input, output, fontFile, atlasFile] = process.argv.slice(2);
const face = fontFile && fs.existsSync(fontFile)
	? `@font-face{font-family:BannerFont;src:url(data:font/ttf;base64,${fs.readFileSync(fontFile).toString("base64")})} *{font-variation-settings:"wght" 600}`
	: "";

async function main() {
	const browser = await chromium.launch();
	const page = await browser.newPage({ viewport: { width: 1920, height: 1080 }, deviceScaleFactor: 1 });
	if (mode === "measure") {
		const list = JSON.parse(fs.readFileSync(input, "utf8"));
		await page.setContent(`<html><head><style>${face}</style></head><body><span style="font:20px BannerFont">x</span></body></html>`);
		await page.evaluate(() => document.fonts.ready);
		const widths = await page.evaluate((list) => {
			const out = {};
			const span = document.createElement("span");
			span.style.cssText = "position:absolute;white-space:nowrap";
			document.body.appendChild(span);
			for (const [text, size] of list) {
				span.style.font = `400 ${size}px BannerFont`;
				span.textContent = text;
				out[`${size}|${text}`] = span.getBoundingClientRect().width;
			}
			return out;
		}, list);
		fs.writeFileSync(output, JSON.stringify(widths));
	} else if (mode === "shoot") {
		const atlas = atlasFile ? `data:image/png;base64,${fs.readFileSync(atlasFile).toString("base64")}` : "";
		const html = fs.readFileSync(input, "utf8").replace("BANNER_FONT", face).replaceAll("ATLAS_URL", atlas);
		await page.setContent(html);
		await page.evaluate(() => document.fonts.ready);
		await page.waitForTimeout(200);
		await page.screenshot({ path: output, fullPage: true });
	} else {
		throw new Error(`unknown mode ${mode}`);
	}
	await browser.close();
}

main().catch((e) => {
	console.error(e);
	process.exit(1);
});
