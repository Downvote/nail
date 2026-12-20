// Render an SVG picture to a PNG with headless Chromium, for backdrops.py.
//
//     node tools/workshop/svg_raster.js IN.svg OUT.png [WIDTH]
//
// The SVG is shown as an <img> on a blank page with JavaScript off, so
// nothing in it runs; the PNG is WIDTH pixels wide (default 2400) at the
// SVG's own aspect (its viewBox, else its width and height), transparent
// where the picture is. Needs Node and the playwright package with its
// Chromium (installed in the cloud sessions this was written in).

const fs = require('fs');
const { chromium } = require('playwright');

async function main() {
  const [inp, out, widthArg] = process.argv.slice(2);
  if (!inp || !out) throw new Error('usage: node svg_raster.js IN.svg OUT.png [WIDTH]');
  const svg = fs.readFileSync(inp);
  const head = svg.subarray(0, 4000).toString('utf8');
  if (!head.includes('<svg')) throw new Error(`${inp} is not an SVG`);
  let vw;
  let vh;
  const vb = head.match(/viewBox\s*=\s*"([^"]+)"/);
  if (vb) {
    [, , vw, vh] = vb[1].trim().split(/[\s,]+/).map(Number);
  } else {
    vw = parseFloat(head.match(/\swidth\s*=\s*"([\d.]+)/)[1]);
    vh = parseFloat(head.match(/\sheight\s*=\s*"([\d.]+)/)[1]);
  }
  const width = parseInt(widthArg || '2400', 10);
  const height = Math.round((width * vh) / vw);
  const browser = await chromium.launch();
  try {
    const context = await browser.newContext({
      javaScriptEnabled: false,
      viewport: { width, height },
      deviceScaleFactor: 1,
    });
    const page = await context.newPage();
    const uri = `data:image/svg+xml;base64,${svg.toString('base64')}`;
    await page.setContent(
      `<html><body style="margin:0;background:transparent">` +
        `<img src="${uri}" style="display:block;width:${width}px;height:${height}px">` +
        `</body></html>`,
      { waitUntil: 'load' },
    );
    await page.screenshot({ path: out, omitBackground: true, clip: { x: 0, y: 0, width, height } });
  } finally {
    await browser.close();
  }
  console.log(`${out} ${width}x${height}`);
}

main().catch((err) => {
  console.error(err.message);
  process.exit(1);
});
