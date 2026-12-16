// Draws the shop's models as the game's ViewportFrames show them, in
// headless Chromium (WebGL2): the frame's Ambient plus its LightColor from
// LightDirection, nothing else (no shadows, no sky), on a see-through
// background. Opaque parts first, then the see-through ones back to front,
// each part's triangles in their own order, without writing depth, as
// Roblox draws them. A guide to how the icons read, not Roblox's renderer.
//
// Usage: node viewport.cjs job.json
// job.json: { "atlas": "atlas.png", "atlas2": "other.png" (optional),
//   "ambient": [r,g,b], "light": [r,g,b],
//   "dir": [x,y,z], "views": [ { "file": "out.png", "data": "view.bin",
//   "opaque": corners, "w": px, "h": px, "eye": [x,y,z], "look": [x,y,z],
//   "fovy": deg } ] }
// view.bin: per corner, float32 position (3), normal (3), colour (3, the
// corner's colour times the part's), alpha (1), textured (1: 0 none, 1 the
// atlas, 2 the second atlas) and atlas UV (2); its first `opaque` corners
// are the opaque parts'.
"use strict";
const fs = require("fs");
const path = require("path");
const http = require("http");
const { chromium } = require("playwright");

const job = JSON.parse(fs.readFileSync(process.argv[2], "utf8"));
const base = path.dirname(path.resolve(process.argv[2]));
const atlas = fs.readFileSync(path.resolve(base, job.atlas));
const atlas2 = job.atlas2 ? fs.readFileSync(path.resolve(base, job.atlas2)) : atlas;
const STRIDE = 52;

function browserMain() {
function sh(gl, type, src) {
  const s = gl.createShader(type); gl.shaderSource(s, src); gl.compileShader(s);
  if (!gl.getShaderParameter(s, gl.COMPILE_STATUS)) throw new Error(gl.getShaderInfoLog(s));
  return s;
}
function sub(a, b) { return [a[0] - b[0], a[1] - b[1], a[2] - b[2]]; }
function cross(a, b) { return [a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0]]; }
function norm(a) { const l = Math.hypot(...a); return a.map((x) => x / l); }
function dot(a, b) { return a[0] * b[0] + a[1] * b[1] + a[2] * b[2]; }
function lookAt(eye, look, up) {
  const f = norm(sub(look, eye)); const r = norm(cross(f, up)); const u = cross(r, f);
  return [r[0], u[0], -f[0], 0, r[1], u[1], -f[1], 0, r[2], u[2], -f[2], 0,
    -dot(r, eye), -dot(u, eye), dot(f, eye), 1];
}
function persp(fovy, aspect, n, f) {
  const t = 1 / Math.tan(fovy * Math.PI / 360);
  return [t / aspect, 0, 0, 0, 0, t, 0, 0, 0, 0, (f + n) / (n - f), -1, 0, 0, 2 * f * n / (n - f), 0];
}
function mul(a, b) {
  const o = new Array(16).fill(0);
  for (let i = 0; i < 4; i++) for (let j = 0; j < 4; j++) for (let k = 0; k < 4; k++) o[j * 4 + i] += a[k * 4 + i] * b[j * 4 + k];
  return o;
}
window.draw = async (view, lights, stride) => {
  const buf = await (await fetch(view.data)).arrayBuffer();
  const c = document.getElementById("c");
  c.width = view.w; c.height = view.h;
  const gl = c.getContext("webgl2", { antialias: true, preserveDrawingBuffer: true, premultipliedAlpha: false, alpha: true });
  const n = buf.byteLength / stride;
  const vbo = gl.createBuffer(); gl.bindBuffer(gl.ARRAY_BUFFER, vbo);
  gl.bufferData(gl.ARRAY_BUFFER, buf, gl.STATIC_DRAW);
  const vao = gl.createVertexArray(); gl.bindVertexArray(vao);
  const sizes = [3, 3, 3, 1, 1, 2];
  let off = 0;
  sizes.forEach((k, i) => { gl.enableVertexAttribArray(i); gl.vertexAttribPointer(i, k, gl.FLOAT, false, stride, off); off += k * 4; });
  for (const [unit, file] of [[0, "atlas.png"], [1, "atlas2.png"]]) {
    const img = new Image(); img.src = file; await img.decode();
    gl.activeTexture(gl.TEXTURE0 + unit);
    const tex = gl.createTexture(); gl.bindTexture(gl.TEXTURE_2D, tex);
    gl.pixelStorei(gl.UNPACK_FLIP_Y_WEBGL, true);
    gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGB, gl.RGB, gl.UNSIGNED_BYTE, img);
    gl.generateMipmap(gl.TEXTURE_2D);
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.LINEAR_MIPMAP_LINEAR);
  }
  const p = gl.createProgram();
  gl.attachShader(p, sh(gl, gl.VERTEX_SHADER, `#version 300 es
    layout(location=0) in vec3 pos; layout(location=1) in vec3 nrm; layout(location=2) in vec3 col;
    layout(location=3) in float alpha; layout(location=4) in float textured; layout(location=5) in vec2 uv;
    uniform mat4 vp; out vec3 wn; out vec3 wc; out float wa; out float wt; out vec2 wu;
    void main() { wn = nrm; wc = col; wa = alpha; wt = textured; wu = uv; gl_Position = vp * vec4(pos, 1.0); }`));
  gl.attachShader(p, sh(gl, gl.FRAGMENT_SHADER, `#version 300 es
    precision highp float;
    in vec3 wn; in vec3 wc; in float wa; in float wt; in vec2 wu;
    uniform sampler2D atlas; uniform sampler2D atlas2; uniform vec3 amb; uniform vec3 lc; uniform vec3 ld;
    out vec4 o;
    void main() {
      vec3 base = wc * (wt > 1.5 ? texture(atlas2, wu).rgb : wt > 0.5 ? texture(atlas, wu).rgb : vec3(1.0));
      vec3 n = normalize(wn);
      vec3 light = amb + lc * max(dot(n, -ld), 0.0);
      o = vec4(clamp(base * light, 0.0, 1.0), wa);
    }`));
  gl.linkProgram(p);
  if (!gl.getProgramParameter(p, gl.LINK_STATUS)) throw new Error(gl.getProgramInfoLog(p));
  gl.useProgram(p);
  const vpm = mul(persp(view.fovy, view.w / view.h, 0.05, 200), lookAt(view.eye, view.look, [0, 1, 0]));
  gl.uniformMatrix4fv(gl.getUniformLocation(p, "vp"), false, vpm);
  gl.uniform3fv(gl.getUniformLocation(p, "amb"), lights.ambient);
  gl.uniform3fv(gl.getUniformLocation(p, "lc"), lights.light);
  gl.uniform3fv(gl.getUniformLocation(p, "ld"), norm(lights.dir));
  gl.uniform1i(gl.getUniformLocation(p, "atlas"), 0);
  gl.uniform1i(gl.getUniformLocation(p, "atlas2"), 1);
  gl.viewport(0, 0, view.w, view.h);
  // depth is only cleared while it may be written
  gl.disable(gl.BLEND); gl.depthMask(true);
  gl.clearColor(0, 0, 0, 0); gl.clear(gl.COLOR_BUFFER_BIT | gl.DEPTH_BUFFER_BIT);
  gl.enable(gl.DEPTH_TEST); gl.enable(gl.CULL_FACE); gl.cullFace(gl.BACK);
  gl.drawArrays(gl.TRIANGLES, 0, view.opaque);
  gl.enable(gl.BLEND);
  gl.blendFuncSeparate(gl.SRC_ALPHA, gl.ONE_MINUS_SRC_ALPHA, gl.ONE, gl.ONE_MINUS_SRC_ALPHA);
  gl.depthMask(false);
  gl.drawArrays(gl.TRIANGLES, view.opaque, n - view.opaque);
  gl.finish();
  return c.toDataURL("image/png");
};
}

const page = `<!DOCTYPE html><html><body style="margin:0;background:transparent">
<canvas id="c"></canvas><script>(${browserMain.toString()})();</script></body></html>`;

(async () => {
  const browser = await chromium.launch({ args: ["--use-gl=angle", "--use-angle=swiftshader", "--enable-unsafe-swiftshader"] });
  const ctx = await browser.newContext();
  const pg = await ctx.newPage();
  pg.on("pageerror", (e) => console.log("page error:", e.message));
  const server = http.createServer((req, res) => {
    const name = decodeURIComponent(req.url.slice(1));
    let body, type;
    if (name === "atlas.png") { body = atlas; type = "image/png"; }
    else if (name === "atlas2.png") { body = atlas2; type = "image/png"; }
    else if (name.endsWith(".bin")) { body = fs.readFileSync(path.resolve(base, path.basename(name))); type = "application/octet-stream"; }
    else { body = page; type = "text/html"; }
    res.writeHead(200, { "Content-Type": type, "Content-Length": Buffer.byteLength(body) });
    res.end(body);
  });
  await new Promise((done) => server.listen(0, "127.0.0.1", done));
  await pg.goto(`http://127.0.0.1:${server.address().port}/index.html`);
  const lights = { ambient: job.ambient, light: job.light, dir: job.dir };
  for (const view of job.views) {
    const url = await pg.evaluate(([v, l, s]) => window.draw(v, l, s), [view, lights, STRIDE]);
    fs.writeFileSync(path.resolve(base, view.file), Buffer.from(url.split(",")[1], "base64"));
  }
  await browser.close();
  server.close();
})();
