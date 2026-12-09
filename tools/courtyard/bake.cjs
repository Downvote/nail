// What every sample point of the courtyard can see, worked out with depth
// maps in headless Chromium (WebGL2): the GPU half of bake.py.
//
// Usage: node bake.cjs job.json
// job.json: {
//   "tris": "tris.bin",        float32 corners (T x 3 x 3): what casts shadows
//   "samples": "samples.bin",  float32 per sample: position (3), normal (3)
//   "dirs": [[x, y, z], ...],  directions towards the sky (unit), a multiple of 4
//   "lamps": [[x, y, z], ...], point lights
//   "centre": [x, y, z], "radius": r,  a sphere round everything
//   "camera": { "eye", "look", "fovy", "w", "h" } (optional)
//   "out": "vis.bin"
// }
// Writes `out`: uint8 per sample per direction (how much of the sky in
// that direction the sample sees, 0..255), then uint8 per sample per lamp.
// With a camera it also writes camera_id.bin (uint32 per pixel: triangle
// index + 1, 0 for none, rows from the top) and camera_bary.bin (uint8 x 4
// per pixel: barycentric weights of the triangle's corners).
"use strict";
const fs = require("fs");
const path = require("path");
const { chromium } = require("playwright");

const job = JSON.parse(fs.readFileSync(process.argv[2], "utf8"));
const base = path.dirname(path.resolve(process.argv[2]));
const files = {
  "tris.bin": fs.readFileSync(path.resolve(base, job.tris)),
  "samples.bin": fs.readFileSync(path.resolve(base, job.samples)),
};

// Runs in the page.
function browserMain() {
  const MAP = 2048;
  function sh(gl, type, src) {
    const s = gl.createShader(type); gl.shaderSource(s, src); gl.compileShader(s);
    if (!gl.getShaderParameter(s, gl.COMPILE_STATUS)) throw new Error(gl.getShaderInfoLog(s));
    return s;
  }
  function prog(gl, vs, fs, attribs) {
    const p = gl.createProgram();
    gl.attachShader(p, sh(gl, gl.VERTEX_SHADER, vs)); gl.attachShader(p, sh(gl, gl.FRAGMENT_SHADER, fs));
    attribs.forEach((a, i) => gl.bindAttribLocation(p, i, a));
    gl.linkProgram(p);
    if (!gl.getProgramParameter(p, gl.LINK_STATUS)) throw new Error(gl.getProgramInfoLog(p));
    return p;
  }
  const sub = (a, b) => [a[0] - b[0], a[1] - b[1], a[2] - b[2]];
  const cross = (a, b) => [a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0]];
  const norm = (a) => { const l = Math.hypot(...a); return a.map((x) => x / l); };
  const dot = (a, b) => a[0] * b[0] + a[1] * b[1] + a[2] * b[2];
  function lookAt(eye, look, up) {
    const f = norm(sub(look, eye)); const r = norm(cross(f, up)); const u = cross(r, f);
    return [r[0], u[0], -f[0], 0, r[1], u[1], -f[1], 0, r[2], u[2], -f[2], 0,
      -dot(r, eye), -dot(u, eye), dot(f, eye), 1];
  }
  function persp(fovy, aspect, n, f) {
    const t = 1 / Math.tan(fovy * Math.PI / 360);
    return [t / aspect, 0, 0, 0, 0, t, 0, 0, 0, 0, (f + n) / (n - f), -1, 0, 0, 2 * f * n / (n - f), 0];
  }
  function ortho(h, n, f) {
    return [1 / h, 0, 0, 0, 0, 1 / h, 0, 0, 0, 0, -2 / (f - n), 0, 0, 0, -(f + n) / (f - n), 1];
  }
  function mul(a, b) {
    const o = new Array(16).fill(0);
    for (let i = 0; i < 4; i++) for (let j = 0; j < 4; j++) for (let k = 0; k < 4; k++) o[j * 4 + i] += a[k * 4 + i] * b[j * 4 + k];
    return o;
  }
  function upFor(d) { return Math.abs(d[1]) > 0.9 ? [1, 0, 0] : [0, 1, 0]; }

  window.bake = async (job) => {
    const tris = await (await fetch("http://bake.local/tris.bin")).arrayBuffer();
    const samples = await (await fetch("http://bake.local/samples.bin")).arrayBuffer();
    const c = document.getElementById("c");
    const gl = c.getContext("webgl2", { antialias: false, preserveDrawingBuffer: true });
    const nt = tris.byteLength / 12;
    const ns = samples.byteLength / 24;
    const W = 1024, H = Math.ceil(ns / W);

    const tvbo = gl.createBuffer(); gl.bindBuffer(gl.ARRAY_BUFFER, tvbo);
    gl.bufferData(gl.ARRAY_BUFFER, tris, gl.STATIC_DRAW);
    const tvao = gl.createVertexArray(); gl.bindVertexArray(tvao);
    gl.enableVertexAttribArray(0); gl.vertexAttribPointer(0, 3, gl.FLOAT, false, 12, 0);
    const svbo = gl.createBuffer(); gl.bindBuffer(gl.ARRAY_BUFFER, svbo);
    gl.bufferData(gl.ARRAY_BUFFER, samples, gl.STATIC_DRAW);
    const svao = gl.createVertexArray(); gl.bindVertexArray(svao);
    gl.enableVertexAttribArray(0); gl.vertexAttribPointer(0, 3, gl.FLOAT, false, 24, 0);
    gl.enableVertexAttribArray(1); gl.vertexAttribPointer(1, 3, gl.FLOAT, false, 24, 12);

    // depth maps, rendered from a light's point of view
    const depthProg = prog(gl, `#version 300 es
      in vec3 pos; uniform mat4 vp; void main() { gl_Position = vp * vec4(pos, 1.0); }`,
      `#version 300 es
      precision highp float; void main() {}`, ["pos"]);
    function depthMap(vp, size) {
      const t = gl.createTexture(); gl.bindTexture(gl.TEXTURE_2D, t);
      gl.texStorage2D(gl.TEXTURE_2D, 1, gl.DEPTH_COMPONENT32F, size, size);
      for (const [k, v] of [[gl.TEXTURE_MIN_FILTER, gl.NEAREST], [gl.TEXTURE_MAG_FILTER, gl.NEAREST],
        [gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE], [gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE]]) gl.texParameteri(gl.TEXTURE_2D, k, v);
      const fb = gl.createFramebuffer(); gl.bindFramebuffer(gl.FRAMEBUFFER, fb);
      gl.framebufferTexture2D(gl.FRAMEBUFFER, gl.DEPTH_ATTACHMENT, gl.TEXTURE_2D, t, 0);
      gl.useProgram(depthProg);
      gl.uniformMatrix4fv(gl.getUniformLocation(depthProg, "vp"), false, vp);
      gl.viewport(0, 0, size, size); gl.enable(gl.DEPTH_TEST); gl.disable(gl.CULL_FACE);
      gl.clear(gl.DEPTH_BUFFER_BIT);
      gl.enable(gl.POLYGON_OFFSET_FILL); gl.polygonOffset(1.5, 3);
      gl.bindVertexArray(tvao); gl.drawArrays(gl.TRIANGLES, 0, nt);
      gl.disable(gl.POLYGON_OFFSET_FILL);
      gl.deleteFramebuffer(fb);
      return t;
    }

    // the gather pass: one point per sample, written to its own pixel
    const out = gl.createTexture(); gl.bindTexture(gl.TEXTURE_2D, out);
    gl.texStorage2D(gl.TEXTURE_2D, 1, gl.RGBA8, W, H);
    const ofb = gl.createFramebuffer(); gl.bindFramebuffer(gl.FRAMEBUFFER, ofb);
    gl.framebufferTexture2D(gl.FRAMEBUFFER, gl.COLOR_ATTACHMENT0, gl.TEXTURE_2D, out, 0);
    const NM = 6;  // depth maps one pass reads
    const gatherProg = prog(gl, `#version 300 es
      precision highp float;
      in vec3 pos; in vec3 nrm;
      uniform highp sampler2D maps[${NM}];
      uniform mat4 vps[${NM}];
      uniform int count; uniform int mode;  // 0: 4 sky directions to RGBA; 1: one lamp's 6 faces to R
      uniform float bias; uniform vec3 lamp; uniform float texel;
      uniform float near; uniform float far;
      // a perspective depth back to distance along the view axis
      float linear(float z) { return 2.0 * near * far / (far + near - (2.0 * z - 1.0) * (far - near)); }
      uniform int W; uniform int H;
      out vec4 v;
      float seen(int i, vec3 p) {
        vec4 q = vps[i] * vec4(p, 1.0);
        vec3 s = q.xyz / q.w * 0.5 + 0.5;
        if (q.w <= 0.0 || s.x < 0.0 || s.x > 1.0 || s.y < 0.0 || s.y > 1.0 || s.z > 1.0) return -1.0;
        float lit = 0.0;
        for (int dx = -1; dx <= 1; dx++) for (int dy = -1; dy <= 1; dy++) {
          float d = 0.0;
          // sampler arrays need constant indices
          if (i == 0) d = texture(maps[0], s.xy + vec2(dx, dy) * texel).r;
          else if (i == 1) d = texture(maps[1], s.xy + vec2(dx, dy) * texel).r;
          else if (i == 2) d = texture(maps[2], s.xy + vec2(dx, dy) * texel).r;
          else if (i == 3) d = texture(maps[3], s.xy + vec2(dx, dy) * texel).r;
          else if (i == 4) d = texture(maps[4], s.xy + vec2(dx, dy) * texel).r;
          else d = texture(maps[5], s.xy + vec2(dx, dy) * texel).r;
          if (mode == 0) lit += (s.z - bias <= d) ? 1.0 : 0.0;
          else lit += (linear(s.z) - bias <= linear(d)) ? 1.0 : 0.0;
        }
        return lit / 9.0;
      }
      void main() {
        int id = gl_VertexID;
        vec2 px = vec2(float(id % W) + 0.5, float(id / W) + 0.5);
        gl_Position = vec4(px / vec2(float(W), float(H)) * 2.0 - 1.0, 0.0, 1.0);
        gl_PointSize = 1.0;
        vec3 n = normalize(nrm);
        vec3 p = pos + n * 0.06;
        if (mode == 0) {
          float r[4];
          for (int i = 0; i < 4; i++) r[i] = (i < count) ? max(seen(i, p), 0.0) : 0.0;
          v = vec4(r[0], r[1], r[2], r[3]);
        } else {
          // the cube face the lamp sees this point through (faces: -x +x -y +y -z +z)
          vec3 q = p - lamp;
          vec3 a = abs(q);
          int f = (a.x >= a.y && a.x >= a.z) ? (q.x < 0.0 ? 0 : 1) : (a.y >= a.z) ? (q.y < 0.0 ? 2 : 3) : (q.z < 0.0 ? 4 : 5);
          float s = seen(f, p);
          v = vec4(max(s, 0.0), 0.0, 0.0, 1.0);
        }
      }`,
      `#version 300 es
      precision highp float; in vec4 v; out vec4 o; void main() { o = v; }`, ["pos", "nrm"]);
    gl.useProgram(gatherProg);
    gl.uniform1i(gl.getUniformLocation(gatherProg, "W"), W);
    gl.uniform1i(gl.getUniformLocation(gatherProg, "H"), H);
    gl.uniform1iv(gl.getUniformLocation(gatherProg, "maps"), [...Array(NM).keys()]);
    gl.uniform1f(gl.getUniformLocation(gatherProg, "near"), 0.3);
    gl.uniform1f(gl.getUniformLocation(gatherProg, "far"), 60.0);
    function gather(maps, vps, count, mode, bias, texel, lamp) {
      for (let i = 0; i < NM; i++) {
        gl.activeTexture(gl.TEXTURE0 + i); gl.bindTexture(gl.TEXTURE_2D, maps[Math.min(i, maps.length - 1)]);
      }
      gl.bindFramebuffer(gl.FRAMEBUFFER, ofb);
      gl.useProgram(gatherProg);
      const all = [];
      for (let i = 0; i < NM; i++) all.push(...(vps[Math.min(i, vps.length - 1)]));
      gl.uniformMatrix4fv(gl.getUniformLocation(gatherProg, "vps"), false, all);
      gl.uniform1i(gl.getUniformLocation(gatherProg, "count"), count);
      gl.uniform1i(gl.getUniformLocation(gatherProg, "mode"), mode);
      gl.uniform1f(gl.getUniformLocation(gatherProg, "bias"), bias);
      gl.uniform1f(gl.getUniformLocation(gatherProg, "texel"), texel);
      gl.uniform3fv(gl.getUniformLocation(gatherProg, "lamp"), lamp || [0, 0, 0]);
      gl.viewport(0, 0, W, H); gl.disable(gl.DEPTH_TEST);
      gl.clearColor(0, 0, 0, 0); gl.clear(gl.COLOR_BUFFER_BIT);
      gl.bindVertexArray(svao); gl.drawArrays(gl.POINTS, 0, ns);
      const px = new Uint8Array(W * H * 4);
      gl.readPixels(0, 0, W, H, gl.RGBA, gl.UNSIGNED_BYTE, px);
      return px;
    }

    const nd = job.dirs.length, nl = job.lamps.length;
    const vis = new Uint8Array(ns * (nd + nl));
    const R = job.radius;
    for (let k = 0; k < nd; k += 4) {
      const maps = [], vps = [];
      for (let j = 0; j < 4 && k + j < nd; j++) {
        const d = job.dirs[k + j];
        const eye = [job.centre[0] + d[0] * R * 1.5, job.centre[1] + d[1] * R * 1.5, job.centre[2] + d[2] * R * 1.5];
        const vp = mul(ortho(R, 0.5 * R, 2.5 * R), lookAt(eye, job.centre, upFor(d)));
        vps.push(vp); maps.push(depthMap(vp, MAP));
      }
      // depth is linear in ortho: 2R of depth over [0, 1]; bias ~0.04 studs
      const px = gather(maps, vps, maps.length, 0, 0.04 / (2 * R), 1 / MAP);
      for (let s = 0; s < ns; s++) for (let j = 0; j < maps.length; j++) vis[s * (nd + nl) + k + j] = px[s * 4 + j];
      maps.forEach((t) => gl.deleteTexture(t));
    }
    const faces = [[[-1, 0, 0], [0, -1, 0]], [[1, 0, 0], [0, -1, 0]], [[0, -1, 0], [0, 0, -1]],
      [[0, 1, 0], [0, 0, 1]], [[0, 0, -1], [0, -1, 0]], [[0, 0, 1], [0, -1, 0]]];
    for (let l = 0; l < nl; l++) {
      const lamp = job.lamps[l];
      const maps = [], vps = [];
      for (const [f, up] of faces) {
        const vp = mul(persp(90, 1, 0.3, 60), lookAt(lamp, [lamp[0] + f[0], lamp[1] + f[1], lamp[2] + f[2]], up));
        vps.push(vp); maps.push(depthMap(vp, 1024));
      }
      const px = gather(maps, vps, 6, 1, 0.08, 1 / 1024, lamp);
      for (let s = 0; s < ns; s++) vis[s * (nd + nl) + nd + l] = px[s * 4];
      maps.forEach((t) => gl.deleteTexture(t));
    }
    // in pieces: Playwright carries a request body as one string
    const post = async (name, body) => {
      const PIECE = 8 << 20;
      for (let at = 0, k = 0; at < body.length || k === 0; at += PIECE, k++) {
        await fetch(`http://bake.local/out/${name}/${k}`, { method: "POST", body: body.subarray(at, at + PIECE) });
      }
    };
    await post("vis", vis);

    if (job.camera) {
      const cam = job.camera;
      const idTex = gl.createTexture(); gl.bindTexture(gl.TEXTURE_2D, idTex);
      gl.texStorage2D(gl.TEXTURE_2D, 1, gl.RGBA8, cam.w, cam.h);
      const bTex = gl.createTexture(); gl.bindTexture(gl.TEXTURE_2D, bTex);
      gl.texStorage2D(gl.TEXTURE_2D, 1, gl.RGBA8, cam.w, cam.h);
      const dTex = gl.createRenderbuffer(); gl.bindRenderbuffer(gl.RENDERBUFFER, dTex);
      gl.renderbufferStorage(gl.RENDERBUFFER, gl.DEPTH_COMPONENT32F, cam.w, cam.h);
      const fb = gl.createFramebuffer(); gl.bindFramebuffer(gl.FRAMEBUFFER, fb);
      gl.framebufferTexture2D(gl.FRAMEBUFFER, gl.COLOR_ATTACHMENT0, gl.TEXTURE_2D, idTex, 0);
      gl.framebufferTexture2D(gl.FRAMEBUFFER, gl.COLOR_ATTACHMENT1, gl.TEXTURE_2D, bTex, 0);
      gl.framebufferRenderbuffer(gl.FRAMEBUFFER, gl.DEPTH_ATTACHMENT, gl.RENDERBUFFER, dTex);
      gl.drawBuffers([gl.COLOR_ATTACHMENT0, gl.COLOR_ATTACHMENT1]);
      const idProg = prog(gl, `#version 300 es
        in vec3 pos; uniform mat4 vp; flat out int tri; out vec3 bary;
        void main() {
          tri = gl_VertexID / 3; int k = gl_VertexID % 3;
          bary = vec3(k == 0 ? 1.0 : 0.0, k == 1 ? 1.0 : 0.0, k == 2 ? 1.0 : 0.0);
          gl_Position = vp * vec4(pos, 1.0);
        }`,
        `#version 300 es
        precision highp float; flat in int tri; in vec3 bary;
        layout(location = 0) out vec4 o0; layout(location = 1) out vec4 o1;
        void main() {
          int t = tri + 1;
          o0 = vec4(float(t & 255), float((t >> 8) & 255), float((t >> 16) & 255), float((t >> 24) & 255)) / 255.0;
          o1 = vec4(bary, 1.0);
        }`, ["pos"]);
      gl.useProgram(idProg);
      const vp = mul(persp(cam.fovy, cam.w / cam.h, 0.3, 400), lookAt(cam.eye, cam.look, [0, 1, 0]));
      gl.uniformMatrix4fv(gl.getUniformLocation(idProg, "vp"), false, vp);
      gl.viewport(0, 0, cam.w, cam.h); gl.enable(gl.DEPTH_TEST);
      gl.clearColor(0, 0, 0, 0); gl.clear(gl.COLOR_BUFFER_BIT | gl.DEPTH_BUFFER_BIT);
      gl.enable(gl.CULL_FACE); gl.cullFace(gl.BACK);
      gl.bindVertexArray(tvao); gl.drawArrays(gl.TRIANGLES, 0, nt);
      gl.disable(gl.CULL_FACE);
      const ids = new Uint8Array(cam.w * cam.h * 4), bary = new Uint8Array(cam.w * cam.h * 4);
      gl.readBuffer(gl.COLOR_ATTACHMENT0); gl.readPixels(0, 0, cam.w, cam.h, gl.RGBA, gl.UNSIGNED_BYTE, ids);
      gl.readBuffer(gl.COLOR_ATTACHMENT1); gl.readPixels(0, 0, cam.w, cam.h, gl.RGBA, gl.UNSIGNED_BYTE, bary);
      // rows from the top
      const fid = new Uint8Array(ids.length), fbary = new Uint8Array(bary.length);
      for (let y = 0; y < cam.h; y++) {
        fid.set(ids.subarray((cam.h - 1 - y) * cam.w * 4, (cam.h - y) * cam.w * 4), y * cam.w * 4);
        fbary.set(bary.subarray((cam.h - 1 - y) * cam.w * 4, (cam.h - y) * cam.w * 4), y * cam.w * 4);
      }
      await post("camera_id", fid);
      await post("camera_bary", fbary);
    }
    return true;
  };
}

const page = `<!DOCTYPE html><html><body style="margin:0;background:#000">
<canvas id="c" width="16" height="16"></canvas><script>(${browserMain.toString()})();</script></body></html>`;

(async () => {
  const browser = await chromium.launch({ args: ["--use-gl=angle", "--use-angle=swiftshader", "--enable-unsafe-swiftshader"] });
  const p = await (await browser.newContext()).newPage();
  p.on("console", (m) => { if (!m.text().includes("GL Driver")) console.log("page:", m.text()); });
  p.on("pageerror", (e) => console.log("page error:", e.message));
  const outputs = { vis: job.out, camera_id: "camera_id.bin", camera_bary: "camera_bary.bin" };
  await p.route("http://bake.local/**", (route) => {
    const url = route.request().url();
    const name = url.split("/").pop();
    if (url.includes("/out/")) {
      const [, out, k] = url.split("/out/")[1].match(/^(\w+)\/(\d+)$/) || [];
      const file = path.resolve(base, outputs[out]);
      const piece = route.request().postDataBuffer() || Buffer.alloc(0);
      if (k === "0") fs.writeFileSync(file, piece); else fs.appendFileSync(file, piece);
      return route.fulfill({ body: "ok" });
    }
    if (files[name]) return route.fulfill({ body: files[name], contentType: "application/octet-stream" });
    return route.fulfill({ body: page, contentType: "text/html" });
  });
  await p.goto("http://bake.local/index.html");
  await p.evaluate((j) => window.bake(j), job);
  console.log("baked", job.dirs.length, "directions,", job.lamps.length, "lamps");
  await browser.close();
})();
