// Draws the courtyard from any camera in headless Chromium (WebGL2), with
// the sun's shadows, a sky and ground fill, and the scene's lamps: a guide
// to how the meshes read, not Roblox's renderer.
//
// Usage: node preview.cjs job.json
// job.json: { "data": "scene.bin", "lights": [...], "views": [ { "file":
//   "out.png", "eye": [x,y,z], "look": [x,y,z], "fovy": deg, "w": px,
//   "h": px, "crop": [top, height] (optional) } ] }
// scene.bin: per corner, float32 position (3), normal (3), colour (3),
// glow (1) and atlas UV (2), as look.py writes it; job.atlas: the texture
// atlas the UVs point into (skin.py writes it). A view with "baked":
// { "exposure", "haze": [r,g,b], "density" } draws the corner colours as
// the whole of the light (bake.py's result), times the exposure, in haze.
"use strict";
const fs = require("fs");
const path = require("path");
const http = require("http");
const { chromium } = require("playwright");

const job = JSON.parse(fs.readFileSync(process.argv[2], "utf8"));
const base = path.dirname(path.resolve(process.argv[2]));
const data = fs.readFileSync(path.resolve(base, job.data));
const atlas = fs.readFileSync(path.resolve(base, job.atlas));
const STRIDE = 48;

// Runs in the page.
function browserMain() {
const SUN = (() => { const v = [-0.42, 0.78, 0.46]; const l = Math.hypot(...v); return v.map((x) => x / l); })();
function sh(gl, type, src) {
  const s = gl.createShader(type); gl.shaderSource(s, src); gl.compileShader(s);
  if (!gl.getShaderParameter(s, gl.COMPILE_STATUS)) throw new Error(gl.getShaderInfoLog(s));
  return s;
}
function prog(gl, vs, fs) {
  const p = gl.createProgram();
  gl.attachShader(p, sh(gl, gl.VERTEX_SHADER, vs)); gl.attachShader(p, sh(gl, gl.FRAGMENT_SHADER, fs));
  gl.bindAttribLocation(p, 0, "pos"); gl.bindAttribLocation(p, 1, "nrm");
  gl.bindAttribLocation(p, 2, "col"); gl.bindAttribLocation(p, 3, "glow");
  gl.bindAttribLocation(p, 4, "uv");
  gl.linkProgram(p);
  if (!gl.getProgramParameter(p, gl.LINK_STATUS)) throw new Error(gl.getProgramInfoLog(p));
  return p;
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
function ortho(l, r, b, t, n, f) {
  return [2 / (r - l), 0, 0, 0, 0, 2 / (t - b), 0, 0, 0, 0, -2 / (f - n), 0,
    -(r + l) / (r - l), -(t + b) / (t - b), -(f + n) / (f - n), 1];
}
function mul(a, b) {
  const o = new Array(16).fill(0);
  for (let i = 0; i < 4; i++) for (let j = 0; j < 4; j++) for (let k = 0; k < 4; k++) o[j * 4 + i] += a[k * 4 + i] * b[j * 4 + k];
  return o;
}
async function loadAtlas(gl) {
  const img = new Image(); img.src = "atlas.png"; await img.decode();
  const t = gl.createTexture(); gl.bindTexture(gl.TEXTURE_2D, t);
  gl.pixelStorei(gl.UNPACK_FLIP_Y_WEBGL, true);
  gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGB, gl.RGB, gl.UNSIGNED_BYTE, img);
  gl.pixelStorei(gl.UNPACK_FLIP_Y_WEBGL, false);
  gl.generateMipmap(gl.TEXTURE_2D);
  gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.LINEAR_MIPMAP_LINEAR);
  gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MAG_FILTER, gl.LINEAR);
  return t;
}
window.draw = async (view, lights, stride) => {
  const buf = await (await fetch("scene.bin")).arrayBuffer();
  const c = document.getElementById("c");
  c.width = view.w; c.height = view.h;
  const gl = c.getContext("webgl2", { antialias: true, preserveDrawingBuffer: true });
  const n = buf.byteLength / stride;
  const vbo = gl.createBuffer(); gl.bindBuffer(gl.ARRAY_BUFFER, vbo);
  gl.bufferData(gl.ARRAY_BUFFER, buf, gl.STATIC_DRAW);
  const vao = gl.createVertexArray(); gl.bindVertexArray(vao);
  gl.enableVertexAttribArray(0); gl.vertexAttribPointer(0, 3, gl.FLOAT, false, stride, 0);
  gl.enableVertexAttribArray(1); gl.vertexAttribPointer(1, 3, gl.FLOAT, false, stride, 12);
  gl.enableVertexAttribArray(2); gl.vertexAttribPointer(2, 3, gl.FLOAT, false, stride, 24);
  gl.enableVertexAttribArray(3); gl.vertexAttribPointer(3, 1, gl.FLOAT, false, stride, 36);
  gl.enableVertexAttribArray(4); gl.vertexAttribPointer(4, 2, gl.FLOAT, false, stride, 40);
  const tex = await loadAtlas(gl);

  // the sun's shadow map over the whole bay
  const SM = 4096;
  const depth = gl.createTexture(); gl.bindTexture(gl.TEXTURE_2D, depth);
  gl.texStorage2D(gl.TEXTURE_2D, 1, gl.DEPTH_COMPONENT32F, SM, SM);
  gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.NEAREST);
  gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MAG_FILTER, gl.NEAREST);
  gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE);
  gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE);
  const fb = gl.createFramebuffer(); gl.bindFramebuffer(gl.FRAMEBUFFER, fb);
  gl.framebufferTexture2D(gl.FRAMEBUFFER, gl.DEPTH_ATTACHMENT, gl.TEXTURE_2D, depth, 0);
  // view.shadow: { centre: [x, y, z], half } the box the sun's shadows cover
  const shb = view.shadow || { centre: [0, 0, -10], half: 55 };
  const sk = shb.half / 55, sc = shb.centre;
  const lightV = lookAt([sc[0] + SUN[0] * 80 * sk, sc[1] + SUN[1] * 80 * sk, sc[2] + SUN[2] * 80 * sk], sc,
    [0, 1, 0]);
  const lightVP = mul(ortho(-shb.half, shb.half, -shb.half, shb.half, 1, 200 * sk), lightV);
  const sp = prog(gl, `#version 300 es
    in vec3 pos; uniform mat4 vp; void main() { gl_Position = vp * vec4(pos, 1.0); }`,
    `#version 300 es
    precision highp float; void main() {}`);
  gl.useProgram(sp);
  gl.uniformMatrix4fv(gl.getUniformLocation(sp, "vp"), false, lightVP);
  gl.viewport(0, 0, SM, SM); gl.enable(gl.DEPTH_TEST); gl.clear(gl.DEPTH_BUFFER_BIT);
  gl.enable(gl.POLYGON_OFFSET_FILL); gl.polygonOffset(2, 4);
  gl.drawArrays(gl.TRIANGLES, 0, n);
  gl.disable(gl.POLYGON_OFFSET_FILL);

  gl.bindFramebuffer(gl.FRAMEBUFFER, null);
  const NL = 16;
  const mp = prog(gl, `#version 300 es
    in vec3 pos; in vec3 nrm; in vec3 col; in float glow; in vec2 uv;
    uniform mat4 vp; uniform mat4 lvp;
    out vec3 wp; out vec3 wn; out vec3 wc; out float wg; out vec4 lp; out vec2 wu;
    void main() { wp = pos; wn = nrm; wc = col; wg = glow; wu = uv; lp = lvp * vec4(pos, 1.0);
      gl_Position = vp * vec4(pos, 1.0); }`,
    `#version 300 es
    precision highp float;
    in vec3 wp; in vec3 wn; in vec3 wc; in float wg; in vec4 lp; in vec2 wu;
    uniform sampler2D sm; uniform sampler2D atlas; uniform vec3 sun; uniform vec3 eye;
    uniform vec4 lpos[${NL}]; uniform vec4 lcol[${NL}]; uniform int nl;
    uniform float fogStart; uniform float fogDensity;
    uniform int baked; uniform float exposure; uniform vec3 hazeCol; uniform float density;
    out vec4 o;
    vec3 lin(vec3 c) { return pow(c, vec3(2.2)); }
    void main() {
      // the game's glow parts are Neon in one colour: no texture
      if (wg > 0.5) { vec3 base = lin(wc); o = vec4(pow(base * 1.15, vec3(1.0 / 2.2)), 1.0); return; }
      vec3 base = lin(wc) * lin(texture(atlas, wu).rgb);
      if (baked == 1) {
        vec3 c = base * exposure;
        c = mix(c, lin(hazeCol), 1.0 - exp(-density * length(wp - eye)));
        o = vec4(pow(clamp(c, 0.0, 1.0), vec3(1.0 / 2.2)), 1.0);
        return;
      }
      vec3 n = normalize(wn);
      vec3 s = lp.xyz / lp.w * 0.5 + 0.5;
      float lit = 0.0;
      for (int dx = -1; dx <= 1; dx++) for (int dy = -1; dy <= 1; dy++) {
        float d = texture(sm, s.xy + vec2(dx, dy) / ${SM}.0).r;
        lit += (s.z - 0.0015 <= d) ? 1.0 : 0.0;
      }
      lit /= 9.0;
      if (s.x < 0.0 || s.x > 1.0 || s.y < 0.0 || s.y > 1.0) lit = 1.0;
      float ndl = max(dot(n, sun), 0.0);
      vec3 sky = vec3(0.62, 0.56, 0.68), ground = vec3(0.42, 0.33, 0.36);
      vec3 amb = mix(ground, sky, n.y * 0.5 + 0.5) * 0.55;
      vec3 light = amb + vec3(1.05, 0.95, 0.82) * ndl * lit * 1.05;
      for (int i = 0; i < ${NL}; i++) {
        if (i >= nl) break;
        vec3 d = lpos[i].xyz - wp; float r = length(d);
        float f = max(1.0 - r / lpos[i].w, 0.0);
        light += lcol[i].rgb * lcol[i].a * f * f * max(dot(n, d / r), 0.0) * 0.6;
      }
      vec3 c = base * light;
      float fog = 1.0 - exp(-max(length(wp - eye) - fogStart, 0.0) * fogDensity);
      c = mix(c, lin(vec3(0.80, 0.72, 0.86)), fog);
      o = vec4(pow(c, vec3(1.0 / 2.2)), 1.0);
    }`);
  gl.useProgram(mp);
  const vpm = mul(persp(view.fovy, view.w / view.h, view.near || 0.3, view.far || 400), lookAt(view.eye, view.look, [0, 1, 0]));
  // view.fog: { start, density } (studs from the eye, per stud)
  const fg = view.fog || { start: 25, density: 0.006 };
  gl.uniform1f(gl.getUniformLocation(mp, "fogStart"), fg.start);
  gl.uniform1f(gl.getUniformLocation(mp, "fogDensity"), fg.density);
  // view.lights: this view's own lamps in place of the job's (the first NL count)
  lights = view.lights || lights;
  gl.uniformMatrix4fv(gl.getUniformLocation(mp, "vp"), false, vpm);
  gl.uniformMatrix4fv(gl.getUniformLocation(mp, "lvp"), false, lightVP);
  gl.uniform3fv(gl.getUniformLocation(mp, "sun"), SUN);
  gl.uniform3fv(gl.getUniformLocation(mp, "eye"), view.eye);
  const lp = [], lc = [];
  for (const l of lights.slice(0, NL)) { lp.push(...l.pos, l.range); lc.push(...l.color, l.brightness); }
  while (lp.length < NL * 4) { lp.push(0, -999, 0, 1); lc.push(0, 0, 0, 0); }
  gl.uniform4fv(gl.getUniformLocation(mp, "lpos"), lp);
  gl.uniform4fv(gl.getUniformLocation(mp, "lcol"), lc);
  gl.uniform1i(gl.getUniformLocation(mp, "nl"), Math.min(lights.length, NL));
  const bk = view.baked;
  gl.uniform1i(gl.getUniformLocation(mp, "baked"), bk ? 1 : 0);
  gl.uniform1f(gl.getUniformLocation(mp, "exposure"), bk ? bk.exposure : 1);
  gl.uniform3fv(gl.getUniformLocation(mp, "hazeCol"), bk ? bk.haze : [0, 0, 0]);
  gl.uniform1f(gl.getUniformLocation(mp, "density"), bk ? bk.density : 0);
  gl.activeTexture(gl.TEXTURE0); gl.bindTexture(gl.TEXTURE_2D, depth);
  gl.uniform1i(gl.getUniformLocation(mp, "sm"), 0);
  gl.activeTexture(gl.TEXTURE1); gl.bindTexture(gl.TEXTURE_2D, tex);
  gl.uniform1i(gl.getUniformLocation(mp, "atlas"), 1);
  gl.viewport(0, 0, view.w, view.h);
  gl.clearColor(0.55, 0.74, 0.93, 1); gl.clear(gl.COLOR_BUFFER_BIT | gl.DEPTH_BUFFER_BIT);
  gl.enable(gl.CULL_FACE); gl.cullFace(gl.BACK);
  gl.drawArrays(gl.TRIANGLES, 0, n);
  gl.finish();
  return c.toDataURL("image/png");
};
}

const page = `<!DOCTYPE html><html><body style="margin:0;background:#000">
<canvas id="c"></canvas><script>(${browserMain.toString()})();</script></body></html>`;

(async () => {
  const browser = await chromium.launch({ args: ["--use-gl=angle", "--use-angle=swiftshader", "--enable-unsafe-swiftshader"] });
  const ctx = await browser.newContext();
  const p = await ctx.newPage();
  p.on("console", (m) => console.log("page:", m.text()));
  p.on("pageerror", (e) => console.log("page error:", e.message));
  // served from here rather than through the browser's request routing,
  // which can't carry a big scene
  const server = http.createServer((req, res) => {
    const [body, type] = req.url.endsWith("scene.bin") ? [data, "application/octet-stream"]
      : req.url.endsWith("atlas.png") ? [atlas, "image/png"] : [page, "text/html"];
    res.writeHead(200, { "Content-Type": type, "Content-Length": Buffer.byteLength(body) });
    res.end(body);
  });
  await new Promise((done) => server.listen(0, "127.0.0.1", done));
  await p.goto(`http://127.0.0.1:${server.address().port}/index.html`);
  for (const view of job.views) {
    const url = await p.evaluate(([v, l, s]) => window.draw(v, l, s), [view, job.lights || [], STRIDE]);
    let png = Buffer.from(url.split(",")[1], "base64");
    fs.writeFileSync(path.resolve(base, view.file), png);
    console.log("wrote", view.file);
  }
  await browser.close();
  server.close();
})();
