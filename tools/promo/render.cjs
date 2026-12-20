// Renders the promo art's 3D layers with three.js in headless Chromium:
// the hammer, the game's nail and the game's slab block (meshes.py), and
// the avatar (avatar.py), each with its maps, under a shot's lights, as
// PNG layers with a clear background for compose.py to put together.
//
// Usage: node render.cjs job.json
// job.json: {three: path to the three package, meshes: meshes.json,
//   maps: {name: path}, shots: [{name, size: [w, h], scale (supersample),
//   camera: {pos, target, fov, roll}, objects: {...}, lights: {...},
//   passes: [{name, show: [...], occlude: [...], mode: "beauty"|"id"|"shadow"}],
//   ground: {y, occlude} (optional: a floor that only catches the shown
//   objects' shadows, drawn alone in "shadow" passes; with occlude, it
//   hides what goes below it in the other passes)}],
//   out: directory}
"use strict";
const fs = require("fs");
const path = require("path");
const http = require("http");
const { chromium } = require("playwright");

const jobPath = path.resolve(process.argv[2]);
const job = JSON.parse(fs.readFileSync(jobPath, "utf8"));
const base = path.dirname(jobPath);
const abs = (p) => path.resolve(base, p);
const THREE_DIR = abs(job.three);

const files = {}; // url path -> absolute file
files["/meshes.json"] = abs(job.meshes);
if (job.avatar) files["/avatar.json"] = abs(job.avatar);
for (const [k, v] of Object.entries(job.maps)) files[`/maps/${k}.png`] = abs(v);

const PAGE = `<!doctype html><html><head><style>html,body{margin:0;background:transparent}</style>
<script type="importmap">{"imports":{"three":"/three/build/three.module.js","three/addons/":"/three/examples/jsm/"}}</script>
</head><body><script type="module" src="/main.js"></script></body></html>`;

const MAIN = String.raw`
import * as THREE from "three";
import { RoomEnvironment } from "three/addons/environments/RoomEnvironment.js";

const loader = new THREE.TextureLoader();
const texCache = {};
function tex(name, srgb) {
  const key = name + (srgb ? ":s" : "");
  if (!texCache[key]) {
    texCache[key] = new Promise((ok, bad) => loader.load("/maps/" + name + ".png", (t) => {
      t.colorSpace = srgb ? THREE.SRGBColorSpace : THREE.NoColorSpace;
      t.anisotropy = 8;
      t.wrapS = t.wrapT = THREE.ClampToEdgeWrapping;
      ok(t);
    }, undefined, bad));
  }
  return texCache[key];
}

function geometry(m) {
  const g = new THREE.BufferGeometry();
  g.setAttribute("position", new THREE.Float32BufferAttribute(m.position, 3));
  g.setAttribute("normal", new THREE.Float32BufferAttribute(m.normal, 3));
  if (m.uv) g.setAttribute("uv", new THREE.Float32BufferAttribute(m.uv, 2));
  const col = [];
  for (const p of m.part) {
    // an id colour per part, for the outline pass
    const h = (p * 0.6180339887) % 1;
    const c = new THREE.Color().setHSL(h, 0.9, 0.5);
    col.push(c.r, c.g, c.b);
  }
  g.setAttribute("color", new THREE.Float32BufferAttribute(col, 3));
  if (m.color) g.setAttribute("tint", new THREE.Float32BufferAttribute(m.color, 3));
  return g;
}

async function pbr(spec) {
  const o = { roughness: spec.roughness ?? 1, metalness: spec.metalness ?? 0, envMapIntensity: spec.env ?? 1 };
  if (spec.map) o.map = await tex(spec.map, true);
  if (spec.normal) { o.normalMap = await tex(spec.normal, false); o.normalScale = new THREE.Vector2(spec.normalScale ?? 1, spec.normalScale ?? 1); }
  if (spec.rough) o.roughnessMap = await tex(spec.rough, false);
  if (spec.metal) o.metalnessMap = await tex(spec.metal, false);
  if (spec.color) o.color = new THREE.Color(...spec.color);
  if (spec.emissive) o.emissive = new THREE.Color(...spec.emissive);
  o.flatShading = spec.flat ?? true;
  const m = new THREE.MeshStandardMaterial(o);
  if (spec.vertexTint) {
    m.onBeforeCompile = (sh) => {
      sh.vertexShader = sh.vertexShader.replace("#include <common>", "#include <common>\nattribute vec3 tint;\nvarying vec3 vTint;")
        .replace("#include <begin_vertex>", "#include <begin_vertex>\nvTint = tint;");
      sh.fragmentShader = sh.fragmentShader.replace("#include <common>", "#include <common>\nvarying vec3 vTint;")
        .replace("#include <map_fragment>", "#include <map_fragment>\ndiffuseColor.rgb *= vTint;");
    };
  }
  return m;
}

// a transform from aims: local +Y to 'up', local +X to 'right' (made
// square to it), placed so the local point 'anchor' lands on 'at'
function aimed(obj, a) {
  const up = new THREE.Vector3(...a.up).normalize();
  let right = new THREE.Vector3(...a.right);
  right.sub(up.clone().multiplyScalar(right.dot(up))).normalize();
  const fwd = new THREE.Vector3().crossVectors(right, up);
  const m = new THREE.Matrix4().makeBasis(right, up, fwd);
  const s = a.scale ?? 1;
  const sv = Array.isArray(s) ? new THREE.Vector3(...s) : new THREE.Vector3(s, s, s);
  const anchor = new THREE.Vector3(...(a.anchor ?? [0, 0, 0])).multiply(sv).applyMatrix4(m);
  const pos = new THREE.Vector3(...(a.at ?? [0, 0, 0])).sub(anchor);
  obj.quaternion.setFromRotationMatrix(m);
  obj.scale.copy(sv);
  obj.position.copy(pos);
}

window.renderShot = async function (shot) {
  const meshes = await (await fetch("/meshes.json")).json();
  let avatar = null;
  try { avatar = await (await fetch("/avatar.json")).json(); } catch (e) { avatar = null; }
  const W = Math.round(shot.size[0] * (shot.scale ?? 1));
  const H = Math.round(shot.size[1] * (shot.scale ?? 1));
  const canvas = document.createElement("canvas");
  canvas.width = W; canvas.height = H;
  document.body.appendChild(canvas);
  const renderer = new THREE.WebGLRenderer({ canvas, antialias: true, alpha: true, preserveDrawingBuffer: true });
  renderer.setPixelRatio(1);
  renderer.setSize(W, H, false);
  renderer.outputColorSpace = THREE.SRGBColorSpace;
  renderer.toneMapping = THREE.ACESFilmicToneMapping;
  renderer.toneMappingExposure = shot.exposure ?? 1;
  renderer.setClearColor(0x000000, 0);
  renderer.shadowMap.enabled = !!shot.shadows;
  renderer.shadowMap.type = THREE.PCFSoftShadowMap;

  const scene = new THREE.Scene();
  const pmrem = new THREE.PMREMGenerator(renderer);
  const env = pmrem.fromScene(new RoomEnvironment(), 0.04).texture;
  scene.environment = env;
  scene.environmentIntensity = shot.envIntensity ?? 1;
  if (shot.envRotation) scene.environmentRotation = new THREE.Euler(...shot.envRotation.map((d) => d * Math.PI / 180));

  const L = shot.lights ?? {};
  if (L.hemi) scene.add(new THREE.HemisphereLight(new THREE.Color(...L.hemi.sky), new THREE.Color(...L.hemi.ground), L.hemi.intensity));
  for (const d of L.dir ?? []) {
    const l = new THREE.DirectionalLight(new THREE.Color(...d.color), d.intensity);
    l.position.set(...d.from);
    if (d.shadow) {
      l.castShadow = true;
      l.shadow.mapSize.set(4096, 4096);
      const r = d.shadowRange ?? 6;
      Object.assign(l.shadow.camera, { left: -r, right: r, top: r, bottom: -r, near: 0.1, far: 60 });
      l.shadow.bias = -0.0004;
      l.shadow.radius = d.shadowSoft ?? 3;
      l.target.position.set(...(d.target ?? [0, 0, 0]));
      scene.add(l.target);
    }
    scene.add(l);
  }
  for (const p of L.point ?? []) {
    const l = new THREE.PointLight(new THREE.Color(...p.color), p.intensity, p.distance ?? 0, p.decay ?? 2);
    l.position.set(...p.at);
    scene.add(l);
  }

  const objects = {};
  const mats = {};
  for (const [name, o] of Object.entries(shot.objects)) {
    const group = new THREE.Group();
    for (const part of o.meshes) {
      const src = part.avatar ? avatar[part.mesh] : meshes[part.mesh];
      const g = geometry(src);
      const mat = await pbr(part.material);
      const mesh = new THREE.Mesh(g, mat);
      if (part.offset) mesh.position.set(...part.offset);
      if (part.scale) mesh.scale.set(...part.scale);
      mesh.castShadow = !!o.castShadow;
      mesh.receiveShadow = !!o.receiveShadow;
      mesh.userData.beauty = mat;
      group.add(mesh);
    }
    aimed(group, o.place);
    scene.add(group);
    objects[name] = group;
  }

  // an optional floor that only catches shadows, drawn in "shadow" passes
  // (its alpha is how much light the objects take off the floor)
  let ground = null;
  let groundShadow = null;
  if (shot.ground) {
    groundShadow = new THREE.ShadowMaterial({ opacity: 1, color: 0x000000 });
    ground = new THREE.Mesh(new THREE.PlaneGeometry(400, 400), groundShadow);
    ground.rotation.x = -Math.PI / 2;
    ground.position.y = shot.ground.y ?? 0;
    ground.receiveShadow = true;
    ground.visible = false;
    scene.add(ground);
  }

  const cam = new THREE.PerspectiveCamera(shot.camera.fov, W / H, 0.05, 500);
  cam.position.set(...shot.camera.pos);
  const target = new THREE.Vector3(...shot.camera.target);
  const view = target.clone().sub(cam.position).normalize();
  const up = new THREE.Vector3(0, 1, 0).applyAxisAngle(view, -(shot.camera.roll ?? 0) * Math.PI / 180);
  cam.up.copy(up);
  cam.lookAt(target);
  if (shot.camera.shift) {
    // a lens shift (fractions of the frame), keeping the perspective
    cam.setViewOffset(W, H, shot.camera.shift[0] * W, shot.camera.shift[1] * H, W, H);
  }

  const idMat = new THREE.MeshBasicMaterial({ vertexColors: true, toneMapped: false });
  const depthOnly = new THREE.MeshBasicMaterial({ colorWrite: false });
  const unseen = new THREE.MeshBasicMaterial({ colorWrite: false, depthWrite: false });
  const out = {};
  for (const pass of shot.passes) {
    const shadow = pass.mode === "shadow";
    if (ground) {
      // in the other passes the floor, if asked, hides what goes below it
      ground.visible = shadow || !!shot.ground.occlude;
      ground.material = shadow ? groundShadow : depthOnly;
      ground.renderOrder = shadow ? 0 : -1;
    }
    for (const [name, g] of Object.entries(objects)) {
      const shown = pass.show.includes(name);
      const occl = (pass.occlude ?? []).includes(name);
      g.visible = shown || occl;
      g.traverse((m) => {
        if (!m.isMesh) return;
        m.material = shadow ? unseen : occl ? depthOnly : pass.mode === "id" ? idMat : m.userData.beauty;
        m.renderOrder = occl ? -1 : 0; // occluders fill the depth first
      });
    }
    const keepTone = renderer.toneMapping;
    if (pass.mode === "id") renderer.toneMapping = THREE.NoToneMapping;
    renderer.render(scene, cam);
    renderer.toneMapping = keepTone;
    out[pass.name] = canvas.toDataURL("image/png");
  }
  renderer.dispose();
  canvas.remove();
  return out;
};
window.ready = true;
`;

async function main() {
  const server = http.createServer((req, res) => {
    const u = decodeURIComponent(req.url.split("?")[0]);
    let file = null;
    let type = "application/octet-stream";
    if (u === "/" || u === "/index.html") { res.writeHead(200, { "Content-Type": "text/html" }); return res.end(PAGE); }
    if (u === "/main.js") { res.writeHead(200, { "Content-Type": "text/javascript" }); return res.end(MAIN); }
    if (u.startsWith("/three/")) {
      file = path.join(THREE_DIR, u.slice(7));
      if (!file.startsWith(THREE_DIR)) file = null;
      type = "text/javascript";
    } else if (files[u]) {
      file = files[u];
      type = u.endsWith(".png") ? "image/png" : "application/json";
    }
    if (!file || !fs.existsSync(file)) { res.writeHead(404); return res.end(); }
    res.writeHead(200, { "Content-Type": type });
    fs.createReadStream(file).pipe(res);
  });
  await new Promise((ok) => server.listen(0, "127.0.0.1", ok));
  const browser = await chromium.launch({ args: ["--use-angle=swiftshader", "--enable-unsafe-swiftshader", "--ignore-gpu-blocklist"] });
  const page = await browser.newPage();
  page.on("console", (m) => { if (m.type() === "error") console.log("page:", m.text()); });
  page.on("pageerror", (e) => console.log("page error:", e.message));
  await page.goto(`http://127.0.0.1:${server.address().port}/index.html`);
  await page.waitForFunction(() => window.ready === true, null, { timeout: 60000 });
  const outDir = abs(job.out);
  fs.mkdirSync(outDir, { recursive: true });
  for (const shot of job.shots) {
    const t0 = Date.now();
    const res = await page.evaluate((s) => window.renderShot(s), shot);
    for (const [name, url] of Object.entries(res)) {
      const file = path.join(outDir, `${shot.name}-${name}.png`);
      fs.writeFileSync(file, Buffer.from(url.split(",")[1], "base64"));
      console.log("wrote", file);
    }
    console.log(`${shot.name}: ${((Date.now() - t0) / 1000).toFixed(1)} s`);
  }
  await browser.close();
  server.close();
}

main().catch((e) => { console.error(e); process.exit(1); });
