// The courtyard drawn as the place's own light would draw it (an estimate
// of Technology Future at the highest graphics, not Roblox's renderer):
// the textures times each corner's colour and its light from the ambients,
// the sky and the lamps (worked out per corner by future.py), the sun per
// pixel with a shadow map, GGX sun highlights, sky reflections and the
// Atmosphere's haze. Neon parts glow. future.py also draws the baked
// courtyard with it, as lower graphics show it: the sun and the
// reflections off, every corner's light the even light the game sets.
// Writes the radiance (sRGB-encoded radiance / 4) and the albedo as PNGs.
//
// Usage: node futurelook.cjs job.json
// scene.bin, per corner, float32: position (3), normal (3), colour (3),
// glow (1: 1 neon, 0 solid, -1 a shadow caster only), atlas UV (2),
// irradiance (3), outdoor share (1).
"use strict";
const fs = require("fs");
const path = require("path");
const http = require("http");
const { chromium } = require("playwright");

const job = JSON.parse(fs.readFileSync(process.argv[2], "utf8"));
const base = path.dirname(path.resolve(process.argv[2]));
const data = fs.readFileSync(path.resolve(base, job.data));
const atlas = fs.readFileSync(path.resolve(base, job.atlas));
const STRIDE = 64;

function browserMain() {
function sh(gl, type, src) {
  const s = gl.createShader(type); gl.shaderSource(s, src); gl.compileShader(s);
  if (!gl.getShaderParameter(s, gl.COMPILE_STATUS)) throw new Error(gl.getShaderInfoLog(s));
  return s;
}
function prog(gl, vs, fs) {
  const p = gl.createProgram();
  gl.attachShader(p, sh(gl, gl.VERTEX_SHADER, vs)); gl.attachShader(p, sh(gl, gl.FRAGMENT_SHADER, fs));
  ["pos", "nrm", "col", "glow", "uv", "irr", "sky"].forEach((n, i) => gl.bindAttribLocation(p, i, n));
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
window.draw = async (job, stride) => {
  const L = job.light;
  const buf = await (await fetch("scene.bin")).arrayBuffer();
  const c = document.getElementById("c");
  c.width = job.w; c.height = job.h;
  const gl = c.getContext("webgl2", { antialias: false, preserveDrawingBuffer: true });
  const n = buf.byteLength / stride;
  const vbo = gl.createBuffer(); gl.bindBuffer(gl.ARRAY_BUFFER, vbo);
  gl.bufferData(gl.ARRAY_BUFFER, buf, gl.STATIC_DRAW);
  const vao = gl.createVertexArray(); gl.bindVertexArray(vao);
  const layout = [[3, 0], [3, 12], [3, 24], [1, 36], [2, 40], [3, 48], [1, 60]];
  layout.forEach(([size, off], i) => { gl.enableVertexAttribArray(i); gl.vertexAttribPointer(i, size, gl.FLOAT, false, stride, off); });
  const tex = await loadAtlas(gl);

  // the sun's shadow map over the courtyard, the bench's parts included
  const SM = 4096, HALF = 55, centre = [0, 0, -10];
  const depth = gl.createTexture(); gl.bindTexture(gl.TEXTURE_2D, depth);
  gl.texStorage2D(gl.TEXTURE_2D, 1, gl.DEPTH_COMPONENT32F, SM, SM);
  gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.NEAREST);
  gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MAG_FILTER, gl.NEAREST);
  gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE);
  gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE);
  const fb = gl.createFramebuffer(); gl.bindFramebuffer(gl.FRAMEBUFFER, fb);
  gl.framebufferTexture2D(gl.FRAMEBUFFER, gl.DEPTH_ATTACHMENT, gl.TEXTURE_2D, depth, 0);
  const SUN = L.sun;
  const lightV = lookAt([centre[0] + SUN[0] * 80, centre[1] + SUN[1] * 80, centre[2] + SUN[2] * 80], centre, [0, 1, 0]);
  const lightVP = mul(ortho(-HALF, HALF, -HALF, HALF, 1, 200), lightV);
  const sp = prog(gl, `#version 300 es
    in vec3 pos; uniform mat4 vp; void main() { gl_Position = vp * vec4(pos, 1.0); }`,
    `#version 300 es
    precision highp float; void main() {}`);
  gl.useProgram(sp);
  gl.uniformMatrix4fv(gl.getUniformLocation(sp, "vp"), false, lightVP);
  gl.viewport(0, 0, SM, SM); gl.enable(gl.DEPTH_TEST); gl.clear(gl.DEPTH_BUFFER_BIT);
  gl.enable(gl.POLYGON_OFFSET_FILL); gl.polygonOffset(1.5, 3);
  gl.drawArrays(gl.TRIANGLES, 0, n);
  gl.disable(gl.POLYGON_OFFSET_FILL);
  gl.bindFramebuffer(gl.FRAMEBUFFER, null);

  const v3 = (a) => `vec3(${a.map((x) => x.toFixed(5)).join(", ")})`;
  const mp = prog(gl, `#version 300 es
    in vec3 pos; in vec3 nrm; in vec3 col; in float glow; in vec2 uv; in vec3 irr; in float sky;
    uniform mat4 vp; uniform mat4 lvp;
    out vec3 wp; out vec3 wn; out vec3 wc; out float wg; out vec4 lp; out vec2 wu; out vec3 wi; out float ws;
    void main() { wp = pos; wn = nrm; wc = col; wg = glow; wu = uv; wi = irr; ws = sky;
      lp = lvp * vec4(pos, 1.0); gl_Position = vp * vec4(pos, 1.0); }`,
    `#version 300 es
    precision highp float;
    in vec3 wp; in vec3 wn; in vec3 wc; in float wg; in vec4 lp; in vec2 wu; in vec3 wi; in float ws;
    uniform sampler2D sm; uniform sampler2D atlas; uniform vec3 eye; uniform int mode;
    out vec4 o;
    const vec3 SUN = ${v3(SUN)};
    const vec3 SUN_E = ${v3(L.sun_e)};
    const vec3 ZENITH = ${v3(L.zenith)}, HORIZON = ${v3(L.horizon)}, GROUND = ${v3(L.ground)};
    const vec3 FOG = ${v3(L.fog_col)};
    const float FOG_D = ${L.fog_density.toFixed(6)}, NEON = ${L.neon.toFixed(3)}, ENV_SPEC = ${L.env_spec.toFixed(3)};
    const float ROUGH = 0.75, PI = 3.14159265;
    vec3 lin(vec3 c) { return pow(c, vec3(2.2)); }
    vec3 skyL(vec3 d) { return d.y > 0.0 ? mix(HORIZON, ZENITH, sqrt(d.y)) : GROUND; }
    void main() {
      if (wg < -0.5) discard;
      vec3 base = wg > 0.5 ? lin(wc) : lin(wc) * lin(texture(atlas, wu).rgb);
      if (mode == 1) { o = vec4(pow(clamp(base, 0.0, 1.0), vec3(1.0 / 2.2)), 1.0); return; }
      vec3 c;
      if (wg > 0.5) {
        c = base * NEON;
      } else {
        vec3 n = normalize(wn);
        vec3 V = normalize(eye - wp);
        vec3 s = lp.xyz / lp.w * 0.5 + 0.5;
        float lit = 0.0;
        for (int dx = -2; dx <= 2; dx++) for (int dy = -2; dy <= 2; dy++) {
          float d = texture(sm, s.xy + vec2(dx, dy) * 1.2 / ${SM}.0).r;
          lit += (s.z - 0.0006 <= d) ? 1.0 : 0.0;
        }
        lit /= 25.0;
        if (s.x < 0.0 || s.x > 1.0 || s.y < 0.0 || s.y > 1.0) lit = 1.0;
        float ndl = max(dot(n, SUN), 0.0);
        float ndv = max(dot(n, V), 1e-4);
        vec3 H = normalize(SUN + V);
        float ndh = max(dot(n, H), 0.0), vdh = max(dot(V, H), 0.0);
        float a = ROUGH * ROUGH, a2 = a * a;
        float dd = ndh * ndh * (a2 - 1.0) + 1.0;
        float D = a2 / (PI * dd * dd);
        float kg = (ROUGH + 1.0) * (ROUGH + 1.0) / 8.0;
        float G = (ndv / (ndv * (1.0 - kg) + kg)) * (ndl / (ndl * (1.0 - kg) + kg));
        float F = 0.04 + 0.96 * pow(1.0 - vdh, 5.0);
        float spec = PI * D * G * F / (4.0 * ndv);
        vec3 sunE = SUN_E * lit;
        c = base * (wi + sunE * ndl) + spec * sunE;
        vec3 R = reflect(-V, n);
        float Fr = 0.04 + 0.96 * pow(1.0 - ndv, 5.0);
        c += Fr * skyL(R) * ENV_SPEC * ws * (1.0 - ROUGH) * (1.0 - ROUGH);
      }
      float f = 1.0 - exp(-length(wp - eye) * FOG_D);
      c = mix(c, FOG, f);
      o = vec4(pow(clamp(c / 4.0, 0.0, 1.0), vec3(1.0 / 2.2)), 1.0);
    }`);
  gl.useProgram(mp);
  const vpm = mul(persp(job.fovy, job.w / job.h, 0.3, 400), lookAt(job.eye, job.look, [0, 1, 0]));
  gl.uniformMatrix4fv(gl.getUniformLocation(mp, "vp"), false, vpm);
  gl.uniformMatrix4fv(gl.getUniformLocation(mp, "lvp"), false, lightVP);
  gl.uniform3fv(gl.getUniformLocation(mp, "eye"), job.eye);
  gl.activeTexture(gl.TEXTURE0); gl.bindTexture(gl.TEXTURE_2D, depth);
  gl.uniform1i(gl.getUniformLocation(mp, "sm"), 0);
  gl.activeTexture(gl.TEXTURE1); gl.bindTexture(gl.TEXTURE_2D, tex);
  gl.uniform1i(gl.getUniformLocation(mp, "atlas"), 1);
  gl.viewport(0, 0, job.w, job.h);
  gl.enable(gl.CULL_FACE); gl.cullFace(gl.BACK);
  const out = [];
  for (const mode of [0, 1]) {
    const sky = L.sky_clear.map((x) => Math.pow(Math.min(x / 4, 1), 1 / 2.2));
    if (mode === 0) gl.clearColor(sky[0], sky[1], sky[2], 1); else gl.clearColor(0, 0, 0, 1);
    gl.clear(gl.COLOR_BUFFER_BIT | gl.DEPTH_BUFFER_BIT);
    gl.uniform1i(gl.getUniformLocation(mp, "mode"), mode);
    gl.drawArrays(gl.TRIANGLES, 0, n);
    gl.finish();
    out.push(c.toDataURL("image/png"));
  }
  return out;
};
}

const page = `<!DOCTYPE html><html><body style="margin:0;background:#000">
<canvas id="c"></canvas><script>(${browserMain.toString()})();</script></body></html>`;

(async () => {
  const browser = await chromium.launch({ args: ["--use-gl=angle", "--use-angle=swiftshader", "--enable-unsafe-swiftshader"] });
  const p = await (await browser.newContext()).newPage();
  p.on("console", (m) => console.log("page:", m.text()));
  p.on("pageerror", (e) => console.log("page error:", e.message));
  const server = http.createServer((req, res) => {
    const [body, type] = req.url.endsWith("scene.bin") ? [data, "application/octet-stream"]
      : req.url.endsWith("atlas.png") ? [atlas, "image/png"] : [page, "text/html"];
    res.writeHead(200, { "Content-Type": type, "Content-Length": Buffer.byteLength(body) });
    res.end(body);
  });
  await new Promise((done) => server.listen(0, "127.0.0.1", done));
  await p.goto(`http://127.0.0.1:${server.address().port}/index.html`);
  const [rad, alb] = await p.evaluate(([j, s]) => window.draw(j, s), [job, STRIDE]);
  fs.writeFileSync(path.resolve(base, job.out), Buffer.from(rad.split(",")[1], "base64"));
  fs.writeFileSync(path.resolve(base, job.alb), Buffer.from(alb.split(",")[1], "base64"));
  console.log("wrote", job.out, job.alb);
  await browser.close();
  server.close();
})();
