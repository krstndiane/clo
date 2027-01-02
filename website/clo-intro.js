/*! CLO intro: clothes pile up, hang themselves, then sweep themselves aside.
 *
 *  Use:  <script src="clo-intro.js"></script>   as the last line inside <head>
 *  It reads the clothes from a folder called wardrobe/ next to this script.
 *
 *  Options (attributes on the script tag)
 *    data-once    play once per browser session
 *    data-pieces  another address for the wardrobe folder, ending in /
 *    data-three   URL of three.module.min.js, if you host it yourself
 *
 *  Events on window:  clo:ready (all hung up)   clo:open (page is revealed)
 *  API:               CLOIntro.play()   CLOIntro.skip()
 */
(() => {
'use strict';
const tag = document.currentScript, here = new URL('.', tag.src).href;
const opt = {
  pieces: tag.dataset.pieces || here + 'wardrobe/',
  three: tag.dataset.three || 'https://cdn.jsdelivr.net/npm/three@0.180.0/build/three.module.min.js',
  once: 'once' in tag.dataset,
  manual: !!window.CLO_MANUAL,          // tests drive the clock by hand
};
const HEADLINE = ['Nothing', 'to wear?'];
const root = document.documentElement;

/* ---------- the clothes ---------- */
// [file name, height in world units]. Every piece hangs once, so no two are alike.
// Tops hang from the shoulders, bottoms from the waist, dresses from the shoulders on the lower rail.
const TOPS = [
  ['oxford-blue', 1.39], ['knit-breton', 1.27], ['cardigan-red', 1.31], ['shirt-tropical', 1.39],
  ['sweater-cable', 1.33], ['blouse-ribbon', 1.29], ['flannel', 1.39], ['tee-heart', 1.25],
  ['cardigan-sage', 1.31], ['blouse-gingham', 1.27], ['vest-argyle', 1.22], ['shirt-pinstripe', 1.39],
  ['hoodie-grey', 1.48], ['top-polka', 1.27], ['tee-colourblock', 1.27], ['turtleneck-black', 1.41],
  ['shirt-sunny', 1.35], ['knit-rugby', 1.29], ['chambray', 1.41], ['jumper-lilac', 1.11],
  ['sweater-fairisle', 1.31], ['blouse-terracotta', 1.25], ['camisole', 1.16], ['shirt-olive', 1.43],
  ['tee-rose', 1.21],
];
const BOTTOMS = [
  ['jeans-indigo', 1.76], ['dress-floral', 1.82], ['trousers-cream', 1.72], ['skirt-pleated-navy', 1.41],
  ['cords-brown', 1.74], ['skirt-tartan', 0.98], ['jeans-light', 1.76], ['skirt-black', 1.49],
  ['trousers-check', 1.72], ['dress-knit-stripe', 1.7], ['shorts-denim', 0.77], ['skirt-satin', 1.6],
  ['trousers-pinstripe', 1.74], ['dress-gingham', 1.88], ['trousers-sage', 1.7], ['skirt-denim', 1.45],
  ['jeans-black', 1.78], ['skirt-polka', 1.52], ['trousers-pink', 1.68], ['dress-shirt', 1.81],
  ['skirt-pleated-grey', 1.35], ['shorts-camel', 0.81], ['jeans-ecru', 1.72], ['dress-slip-black', 1.58],
  ['skirt-floral', 1.56], ['trousers-chocolate', 1.74],
];
const SHOES = ['loafers-brown', 'sneakers-white', 'maryjanes-black', 'loafers-black', 'sneakers-sage', 'maryjanes-red', 'loafers-green', 'sneakers-blue', 'maryjanes-tan'];

/* ---------- helpers ---------- */
const clamp = (v, a = 0, b = 1) => v < a ? a : v > b ? b : v;
const mix = (a, b, t) => a + (b - a) * t;
const smooth = t => (t = clamp(t), t * t * (3 - 2 * t));
const easeOut = t => 1 - Math.pow(1 - clamp(t), 3);
const glide = t => (t = clamp(t), t * t * t * (t * (t * 6 - 15) + 10)); // no jerk at either end
const easeInOut = t => (t = clamp(t), t < .5 ? 4 * t * t * t : 1 - Math.pow(-2 * t + 2, 3) / 2);
const rng = seed => () => { seed |= 0; seed = seed + 0x6D2B79F5 | 0; let t = Math.imul(seed ^ seed >>> 15, 1 | seed); t = t + Math.imul(t ^ t >>> 7, 61 | t) ^ t; return ((t ^ t >>> 14) >>> 0) / 4294967296; };
const loadImage = src => new Promise((ok, no) => { const i = new Image(); i.onload = () => ok(i); i.onerror = no; i.src = src; });

/* ---------- overlay ---------- */
const WAIT = 1.5, STROKE = 1.2; // seconds: pause on the hung closet, then the sweep itself
const CSS = `
html.clo-intro{overflow:hidden!important}
.clo-i{position:fixed;inset:0;z-index:2147483000;background:#F7F1E7;color:#3B2418;font:500 16px/1.3 'DM Sans',system-ui,sans-serif;touch-action:none;user-select:none;-webkit-user-select:none;overflow:hidden}
.clo-i.live{background:none}
.clo-i canvas{position:absolute;inset:0;width:100%;height:100%;display:block}
.clo-i.opening{pointer-events:none}`;

let current = null;
function play() {
  current?.destroy();
  if (matchMedia('(prefers-reduced-motion: reduce)').matches) { done(); return; }
  current = create();
}
function done() { root.classList.remove('clo-intro'); window.dispatchEvent(new Event('clo:open')); }

function create() {
  if (!document.getElementById('clo-css')) {
    const s = document.createElement('style'); s.id = 'clo-css'; s.textContent = CSS; root.appendChild(s);
  }
  const el = document.createElement('div');
  el.className = 'clo-i';
  el.innerHTML = `<canvas aria-hidden="true"></canvas>`;
  root.appendChild(el); root.classList.add('clo-intro');
  let dead = false, stage = null;
  const end = () => { if (dead) return; dead = true; stage?.dispose(); el.remove(); removeEventListener('keydown', key); done(); };
  const open = () => stage ? stage.open() : end();
  const key = e => { if (e.key === 'Escape' || e.key === 'Enter') { e.preventDefault(); open(); } };
  el.onclick = open; // a tap or click anywhere jumps ahead, for repeat visitors
  addEventListener('keydown', key);
  // If anything fails to arrive, the visitor just gets the page.
  const bail = setTimeout(() => { if (!stage) end(); }, 9000);
  (async () => {
    const THREE = await import(opt.three);
    const phone = innerWidth / innerHeight < .8, ids = [...TOPS, ...BOTTOMS.slice(0, phone ? 12 : 99)].map(k => k[0]).concat(SHOES);
    const [imgs] = await Promise.all([
      Promise.all(ids.map(i => loadImage(`${opt.pieces}${i}.webp`))),
      Promise.race([document.fonts.load('600 100px "DM Sans"', 'Nothing'), new Promise(r => setTimeout(r, 1500))]),
    ]);
    if (dead) return;
    stage = Stage(THREE, el, Object.fromEntries(ids.map((id, i) => [id, imgs[i]])), end);
    clearTimeout(bail);
  })().catch(e => { console.warn('CLO intro skipped:', e); end(); });
  return { destroy: () => { dead || (dead = true, stage?.dispose(), el.remove(), removeEventListener('keydown', key)); }, open, get stage() { return stage; } };
}

/* ==================================================================== */
function Stage(THREE, el, img, onEnd) {
  const canvas = el.querySelector('canvas'), rand = rng(20270102);
  const renderer = new THREE.WebGLRenderer({ canvas, antialias: true, alpha: true, powerPreference: 'high-performance' });
  renderer.setClearColor(0, 0);
  renderer.shadowMap.enabled = true; renderer.localClippingEnabled = true;
  renderer.shadowMap.type = THREE.PCFSoftShadowMap;
  const scene = new THREE.Scene(), cam = new THREE.PerspectiveCamera(30, 1, .5, 60);

  /* ----- size ----- */
  let vw = innerWidth, vh = innerHeight, aspect = vw / vh;
  const tall = aspect < .8;
  let H, W, camY, camD;
  const measure = () => {
    vw = innerWidth; vh = innerHeight; aspect = vw / vh;
    H = tall ? Math.max(7.4, 3.5 / aspect) : Math.max(5.7, 6.4 / aspect);
    W = H * aspect; camY = H / 2 - .5; camD = H / 2 / Math.tan(Math.PI / 12);
  };
  measure();
  const railY = tall ? [H - 1.08, H - 2.95, H - 5.1] : [H - 1.0, H - 3.0];
  const perRail = tall ? 12 : clamp(Math.round(W / .44) + 1, 12, 25);
  const total = perRail * railY.length;
  const pileR = tall ? 1.75 : clamp(W * .43, 1.8, 4.2), moundH = tall ? 2.05 : 3;

  /* ----- textures ----- */
  const aniso = Math.min(8, renderer.capabilities.getMaxAnisotropy());
  const tex = {};
  for (const id in img) {
    const t = tex[id] = new THREE.Texture(img[id]);
    t.colorSpace = THREE.SRGBColorSpace; t.anisotropy = aniso; t.needsUpdate = true;
  }
  const weave = (() => { // woven thread relief, tiled over every garment
    const n = 32, d = new Uint8Array(n * n * 4);
    for (let y = 0; y < n; y++) for (let x = 0; x < n; x++) {
      const over = ((x >> 3) + (y >> 3)) & 1, a = ((x & 7) - 3.5) / 3.5, b = ((y & 7) - 3.5) / 3.5, i = (y * n + x) * 4;
      d[i] = 128 + (over ? a * 60 : a * 18); d[i + 1] = 128 + (over ? b * 18 : b * 60); d[i + 2] = 235; d[i + 3] = 255;
    }
    const t = new THREE.DataTexture(d, n, n); t.wrapS = t.wrapT = THREE.RepeatWrapping; t.repeat.set(26, 30);
    t.generateMipmaps = true; t.minFilter = THREE.LinearMipmapLinearFilter; t.magFilter = THREE.LinearFilter; t.anisotropy = aniso; t.needsUpdate = true; return t;
  })();

  /* ----- cut each garment photo into a cloth grid that follows its outline ----- */
  const CELL = tall ? .115 : .108;
  const cutOut = ([id, h], top) => {
    const k = { id, h, top, drop: !top && id.startsWith('dress') ? 1 : 0, stiff: /jeans|cords|denim/.test(id) ? .95 : .72 };
    const im = img[k.id], w = k.h * im.width / im.height, nx = Math.round(w / CELL), ny = Math.round(k.h / CELL);
    const c = document.createElement('canvas'); c.width = nx * 6; c.height = ny * 6;
    const g = c.getContext('2d', { willReadFrequently: true }); g.drawImage(im, 0, 0, c.width, c.height);
    const a = g.getImageData(0, 0, c.width, c.height).data;
    const cell = (i, j) => { let s = 0; for (let y = 0; y < 6; y++) for (let x = 0; x < 6; x++) s += a[((j * 6 + y) * c.width + i * 6 + x) * 4 + 3]; return s / 9180; };
    const sx = nx + 1, n = sx * (ny + 1), on = new Uint8Array(n), quads = [], dx = w / nx, dy = k.h / ny;
    for (let j = 0; j < ny; j++) for (let i = 0; i < nx; i++) if (cell(i, j) > .04) {
      const q = j * sx + i; quads.push(q); on[q] = on[q + 1] = on[q + sx] = on[q + sx + 1] = 1;
    }
    const seen = new Set(), links = [];
    const link = (p, q, s) => { const id = p * n + q; if (seen.has(id)) return; seen.add(id); const ax = p % sx, bx = q % sx, ay = p / sx | 0, by = q / sx | 0; links.push([p, q, Math.hypot((ax - bx) * dx, (ay - by) * dy), s]); };
    for (const q of quads) { link(q, q + 1, 1); link(q, q + sx, 1); link(q + 1, q + sx + 1, 1); link(q + sx, q + sx + 1, 1); link(q, q + sx + 1, .6); link(q + 1, q + sx, .6); }
    const bend = .05 + .12 * k.stiff;
    for (let j = 0; j <= ny; j++) for (let i = 0; i <= nx; i++) {
      const p = j * sx + i; if (!on[p]) continue;
      if (i + 2 <= nx && on[p + 1] && on[p + 2]) link(p, p + 2, bend);
      if (j + 2 <= ny && on[p + sx] && on[p + 2 * sx]) link(p, p + 2 * sx, bend);
    }
    const pins = [];
    for (let i = 0; i <= nx; i++) {
      const x = (i - nx / 2) * dx; if ((k.top || k.drop) && Math.abs(x) > w * (k.top ? .27 : .17)) continue;
      for (let j = 0; j <= ny; j++) if (on[j * sx + i]) { if (k.top || k.drop || j < 2) pins.push([j * sx + i, x, -j * dy - (k.top || k.drop ? 0 : .13)]); break; }
    }
    return { k, w, nx, ny, sx, n, on, quads, links, pins, dx, dy };
  };

  /* ----- choose the wardrobe ----- */
  const G = []; let usedTops = 0;
  railY.forEach((y, r) => {
    const set = r % 2 ? BOTTOMS : TOPS, from = r % 2 ? 0 : usedTops; if (!(r % 2)) usedTops += perRail;
    for (let i = 0; i < perRail; i++) G.push({ p: cutOut(set[from + i], r % 2 ? 0 : 1), rail: r, slot: (i - (perRail - 1) / 2) * (W + .5) / perRail });
  });
  for (let i = G.length - 1; i > 0; i--) { const j = rand() * (i + 1) | 0;[G[i], G[j]] = [G[j], G[i]]; } // throw in random order

  /* ----- particles ----- */
  let N = 0, L = 0; for (const g of G) { g.o = N; N += g.p.n; g.l = L; L += g.p.links.length; }
  const P = new Float32Array(N * 3), Q = new Float32Array(N * 3), IM = new Float32Array(N), ON = new Uint8Array(N), OWN = new Uint16Array(N), AO = new Float32Array(N), HIT = new Float32Array(N);
  const LA = new Uint32Array(L), LB = new Uint32Array(L), LR = new Float32Array(L), LS = new Float32Array(L);
  G.forEach((g, gi) => {
    const { p, o } = g; g.mode = 0; // 0 waiting · 1 loose · 2 flying to the rail · 3 hung
    for (let i = 0; i < p.n; i++) { ON[o + i] = p.on[i]; OWN[o + i] = gi; IM[o + i] = p.on[i] ? 1 : 0; }
    p.links.forEach((l, i) => { LA[g.l + i] = o + l[0]; LB[g.l + i] = o + l[1]; LR[g.l + i] = l[2]; LS[g.l + i] = l[3]; });
    // mesh
    const geo = g.geo = new THREE.BufferGeometry(), uv = new Float32Array(p.n * 2), idx = [];
    for (let i = 0; i < p.n; i++) { uv[i * 2] = (i % p.sx) / p.nx; uv[i * 2 + 1] = 1 - (i / p.sx | 0) / p.ny; }
    for (const q of p.quads) ((q % p.sx + (q / p.sx | 0)) & 1) ? idx.push(q, q + p.sx, q + 1, q + 1, q + p.sx, q + p.sx + 1) : idx.push(q, q + p.sx, q + p.sx + 1, q, q + p.sx + 1, q + 1);
    const dyn = (a, s) => { const b = new THREE.BufferAttribute(a, s); b.setUsage(THREE.DynamicDrawUsage); return b; };
    geo.setAttribute('position', dyn(P.subarray(o * 3, (o + p.n) * 3), 3));
    geo.setAttribute('normal', dyn(new Float32Array(p.n * 3), 3));
    geo.setAttribute('color', dyn(new Float32Array(p.n * 3).fill(1), 3));
    geo.setAttribute('uv', new THREE.BufferAttribute(uv, 2)); geo.setIndex(idx);
    const m = new THREE.MeshStandardMaterial({ map: tex[p.k.id], normalMap: weave, normalScale: new THREE.Vector2(.13, .13), vertexColors: true, roughness: .92, side: THREE.DoubleSide, alphaTest: .5, alphaToCoverage: true });
    // keep the canvas opaque where cloth edges are antialiased
    m.blending = THREE.CustomBlending; m.blendSrc = THREE.OneFactor; m.blendDst = THREE.ZeroFactor; m.blendSrcAlpha = THREE.OneFactor; m.blendDstAlpha = THREE.OneFactor;
    g.mesh = new THREE.Mesh(geo, m); g.mesh.frustumCulled = false; g.mesh.castShadow = g.mesh.receiveShadow = true; g.mesh.visible = false; scene.add(g.mesh);
    g.hx = 0; g.hy = 0; g.hz = 0; g.yaw = 0; g.hv = 0; g.show = 0;
  });

  /* ----- throwing ----- */
  const GRAV = 15, DT = 1 / 120;
  /* The pile. Clothes land one by one on whatever is already there. `top` is the height of the pile on a
     small grid and every landing raises it. A piece that lands on a steep side rolls down until it rests. Nothing is scaled. */
  const PX = 72, PZ = 44, PW = pileR * 2.6, PD = pileR * 1.9, prand = rng(41), bulk = tall ? 84 : 150, steep = tall ? 1 : .72;
  const level = (f, x, z) => {
    const a = (x / PW + .5) * (PX - 1), b = (z / PD + .5) * (PZ - 1); if (a < 0 || b < 0 || a >= PX - 1 || b >= PZ - 1) return 0;
    const i = a | 0, j = b | 0, u = a - i, v = b - j, k = j * PX + i;
    return (f[k] * (1 - u) + f[k + 1] * u) * (1 - v) + (f[k + PX] * (1 - u) + f[k + PX + 1] * u) * v;
  };
  const seq = [];
  for (let f = 0; f < bulk; f++) seq.push({ key: (f + .5) / bulk * .97, p: G[(f * 7 + 3) % G.length].p });
  for (let i = 0; i < total; i++) seq.push({ key: Math.pow((i + .5) / total, .82), g: G[i], p: G[i].p });
  seq.sort((a, b) => a.key - b.key);
  const LAST = tall ? 4.2 : 4.8;
  seq.forEach((s, n) => {
    const u = n / seq.length, r = pileR * mix(.6, .16, u) * Math.sqrt(prand()), th = prand() * 6.283;
    s.t = .35 + LAST * Math.pow(u, .6); s.x0 = Math.cos(th) * r; s.z0 = Math.sin(th) * r * .6 + .25;
    s.turn = prand() * 6.283; s.rx = s.p.nx * s.p.dx * .37; s.rz = s.p.ny * s.p.dy * .33; s.seed = prand() * 9;
  });
  const BACK = -.75; // the pile leans on the wall, so it is built where it can be seen
  const shape = (s, f) => {
    const { p } = s, c = Math.cos(s.turn), q = Math.sin(s.turn), y0 = s.y = level(f, s.x, s.z), e = .2, f1 = s.seed, f2 = 6 + s.seed % 3, pos = new Float32Array(p.n * 3), fold = s.fold = new Float32Array(p.n);
    const gx = (level(f, s.x + e, s.z) - level(f, s.x - e, s.z)) / (2 * e), gz = (level(f, s.x, s.z + e) - level(f, s.x, s.z - e)) / (2 * e), g2 = gx * gx + gz * gz, short = g2 > 1e-4 ? (1 - 1 / Math.sqrt(1 + g2)) / g2 : 0;
    for (let i = 0; i < p.n; i++) {
      const lx = ((i % p.sx) - p.nx / 2) * p.dx, ly = ((i / p.sx | 0) - p.ny / 2) * p.dy, a = lx / (p.nx * p.dx * .5), b = ly / (p.ny * p.dy * .5);
      const bx = lx * .7 + .06 * Math.sin(ly * 4.5 + f1), bz = ly * .62 + .06 * Math.sin(lx * 5 + f1 * 2);
      let x = bx * c - bz * q, z = bx * q + bz * c; const along = (x * gx + z * gz) * short; x -= gx * along; z -= gz * along; // keep its length on a slope
      const w = fold[i] = Math.sin(lx * f2 + f1 + Math.sin(ly * 3 + f1) * 1.4) * .6 + Math.sin(ly * f2 * .8 + f1 * 3 + Math.sin(lx * 4)) * .4, dome = Math.max(0, 1 - (a * a + b * b) * .8), k = i * 3;
      pos[k] = x; pos[k + 1] = mix(level(f, s.x + x, s.z + z), y0 + gx * x + gz * z, .15) - y0 + s.thick * (.08 + dome) + .075 * w * (.45 + .55 * dome) + .04; pos[k + 2] = z;
    }
    return pos;
  };
  const stack = (thick, keep) => {
    const f = new Float32Array(PX * PZ);
    for (const s of seq) {
      let x = s.x0, z = s.z0; const e = .46;
      for (let k = 0; k < 110; k++) { // look around; if the drop on the lowest side is too steep, tip over that way
        const y = level(f, x, z); let worst = 1, bx = 0, bz = 0;
        for (let d = 0; d < 12; d++) { const ax = Math.cos(d * .5236 + s.seed), az = Math.sin(d * .5236 + s.seed); if (z + az * e < BACK) continue; const over = (y - level(f, x + ax * e, z + az * e)) / (e * steep * (1 + .35 * Math.abs(az))); if (over > worst) { worst = over; bx = ax; bz = az; } }
        if (worst === 1) break; x += bx * .07; z += bz * .07;
      }
      s.x = x; s.z = z; s.thick = thick * mix(.55, 1, smooth(level(f, x, z) / .5));
      if (keep) s.under = f.slice();
      if (s.g) continue; // these are simulated, and lie thin on top
      const pos = s.pos = shape(s, f);
      for (const q of s.p.quads) for (const n of [q, q + 1, q + s.p.sx, q + s.p.sx + 1]) { // raise the pile to where the cloth really is
        const i = Math.round(((pos[n * 3] + x) / PW + .5) * (PX - 1)), j = Math.round(((pos[n * 3 + 2] + z) / PD + .5) * (PZ - 1)); if (i < 0 || j < 0 || i >= PX || j >= PZ) continue;
        const k = j * PX + i, y = pos[n * 3 + 1] + s.y; if (y > f[k]) f[k] = y;
      }
    }
    return f;
  };
  let thick = .36; for (let k = 0; k < 4; k++) thick = clamp(thick * Math.pow(moundH / Math.max(...stack(thick)), 1.6), .2, .52);
  const pileEnd = stack(thick, true), pileTop = Math.max(...pileEnd);
  const tHang = seq[seq.length - 1].t + 1.2, lift = Math.min(.062, 2.6 / total);
  let sink = 0;
  function toss(g, i, s) {
    const { p, o } = g, side = i % 3 === 2 ? 0 : i % 2 ? 1 : -1, dummy = g.under = s.under;
    const sx = side ? side * (W / 2 + .9) : (rand() - .5) * W * .7, sy = side ? mix(1.6, H * .75, rand()) : H + .8, sz = side ? mix(.2, 2.6, rand()) : mix(1, 3.5, rand());
    const tx = s.x, tz = s.z, ty = level(s.under, tx, tz) + .35, T = side ? mix(.62, .85, rand()) : .6;
    const vx = (tx - sx) / T, vy = (ty - sy) / T + .5 * GRAV * T, vz = (tz - sz) / T;
    const e = new THREE.Euler(rand() * 6.28, rand() * 6.28, rand() * 6.28), m = new THREE.Matrix4().makeRotationFromEuler(e).elements;
    const wx = (rand() - .5) * 9, wy = (rand() - .5) * 7, wz = (rand() - .5) * 9, f1 = rand() * 6, f2 = 3 + rand() * 3;
    for (let n = 0; n < p.n; n++) {
      const lx = ((n % p.sx) - p.nx / 2) * p.dx * .86, ly = (p.ny / 2 - (n / p.sx | 0)) * p.dy * .86, lz = .13 * Math.sin(lx * f2 + f1) + .13 * Math.sin(ly * f2 * .8 + f1 * 2);
      const x = m[0] * lx + m[4] * ly + m[8] * lz, y = m[1] * lx + m[5] * ly + m[9] * lz, z = m[2] * lx + m[6] * ly + m[10] * lz, a = (o + n) * 3;
      P[a] = sx + x; P[a + 1] = sy + y; P[a + 2] = sz + z;
      Q[a] = P[a] - (vx + wy * z - wz * y) * DT; Q[a + 1] = P[a + 1] - (vy + wz * x - wx * z) * DT; Q[a + 2] = P[a + 2] - (vz + wx * y - wy * x) * DT;
      AO[o + n] = 1;
    }
    g.mode = 1; g.mesh.visible = true;
  }

  /* ----- spatial hash for cloth against cloth ----- */
  const HC = .135, GX = 92, GY = 64, GZ = 52, cellStart = new Int32Array(GX * GY * GZ + 1), sorted = new Int32Array(N), cellOf = new Int32Array(N);
  let live = 0;
  const list = new Int32Array(N);
  function hash() {
    live = 0; cellStart.fill(0);
    for (const g of G) if (g.mode === 1) for (let i = g.o, e = g.o + g.p.n; i < e; i++) if (ON[i]) {
      const a = i * 3, cx = clamp((P[a] / HC + GX / 2) | 0, 1, GX - 2), cy = clamp((P[a + 1] / HC + 1) | 0, 1, GY - 2), cz = clamp((P[a + 2] / HC + GZ / 2) | 0, 1, GZ - 2);
      const c = cellOf[i] = (cz * GY + cy) * GX + cx; cellStart[c]++; list[live++] = i;
    }
    let s = 0; for (let c = 0; c < cellStart.length; c++) { const n = cellStart[c]; cellStart[c] = s; s += n; }
    for (let k = 0; k < live; k++) sorted[cellStart[cellOf[list[k]]]++] = list[k];
    for (let c = cellStart.length - 1; c > 0; c--) cellStart[c] = cellStart[c - 1]; cellStart[0] = 0;
  }
  const NB = []; for (let z = -1; z <= 1; z++) for (let y = -1; y <= 1; y++) for (let x = -1; x <= 1; x++) { const o = (z * GY + y) * GX + x; if (o > 0) NB.push(o); }
  const R = .122, R2 = R * R;
  function touch(a, b) {
    const i = a * 3, j = b * 3, dx = P[i] - P[j], dy = P[i + 1] - P[j + 1], dz = P[i + 2] - P[j + 2], d2 = dx * dx + dy * dy + dz * dz;
    if (d2 >= R2 || d2 < 1e-9) return;
    if (OWN[a] === OWN[b]) { // neighbours in the same garment are meant to be close
      if (d2 > .0072) return; const sx = G[OWN[a]].p.sx, o = G[OWN[a]].o, u = a - o, v = b - o;
      if (Math.abs(u % sx - v % sx) + Math.abs((u / sx | 0) - (v / sx | 0)) < 3) return;
    }
    const d = Math.sqrt(d2), s = (R - d) / d * .32, x = dx * s, y = dy * s, z = dz * s;
    P[i] += x; P[i + 1] += y; P[i + 2] += z; P[j] -= x; P[j + 1] -= y; P[j + 2] -= z;
    // friction + no bounce: pull both velocities toward each other
    const f = .36, rx = ((P[i] - Q[i]) - (P[j] - Q[j])) * f, ry = ((P[i + 1] - Q[i + 1]) - (P[j + 1] - Q[j + 1])) * f, rz = ((P[i + 2] - Q[i + 2]) - (P[j + 2] - Q[j + 2])) * f;
    Q[i] += rx; Q[i + 1] += ry; Q[i + 2] += rz; Q[j] -= rx; Q[j + 1] -= ry; Q[j + 2] -= rz;
    if (dy > 0) HIT[b] += dy / d; else HIT[a] -= dy / d;
  }
  function collide() {
    for (let k = 0; k < live; k++) {
      const a = sorted[k], c = cellOf[a];
      for (let m = k + 1, e = cellStart[c + 1]; m < e; m++) touch(a, sorted[m]);
      for (let n = 0; n < 13; n++) { const q = c + NB[n]; for (let m = cellStart[q], e = cellStart[q + 1]; m < e; m++) touch(a, sorted[m]); }
    }
  }

  /* ----- one physics step ----- */
  let T = 0, phase = 'throw';
  const ptr = { x: 0, y: 0, vx: 0, vy: 0, on: 0 };
  function step(dt) {
    const gdt = GRAV * dt * dt;
    for (const g of G) {
      if (!g.mode) continue;
      const loose = g.mode === 1, damp = loose ? .996 : g.mode === 2 ? .965 : phase === 'hang' || phase === 'settle' ? .95 : phase === 'ready' && !stroke ? .96 : .985, e = g.o + g.p.n;
      for (let i = g.o; i < e; i++) if (ON[i] && IM[i]) {
        const a = i * 3, vx = (P[a] - Q[a]) * damp, vy = (P[a + 1] - Q[a + 1]) * damp, vz = (P[a + 2] - Q[a + 2]) * damp;
        Q[a] = P[a]; Q[a + 1] = P[a + 1]; Q[a + 2] = P[a + 2];
        P[a] += vx; P[a + 1] += vy - gdt; P[a + 2] += vz;
      }
      if (!loose) { pin(g); drape(g); }
      const l1 = g.l + g.p.links.length;
      for (let it = loose ? 2 : 4; it--;) for (let l = g.l; l < l1; l++) {
        const ia = LA[l], ib = LB[l], wa = IM[ia], wb = IM[ib], w = wa + wb; if (!w) continue;
        const i = ia * 3, j = ib * 3, dx = P[j] - P[i], dy = P[j + 1] - P[i + 1], dz = P[j + 2] - P[i + 2], d = Math.sqrt(dx * dx + dy * dy + dz * dz) || 1e-6;
        const s = (d - LR[l]) / d * LS[l] / w, x = dx * s, y = dy * s, z = dz * s;
        P[i] += x * wa; P[i + 1] += y * wa; P[i + 2] += z * wa; P[j] -= x * wb; P[j + 1] -= y * wb; P[j + 2] -= z * wb;
      }
    }
    if (live) collide();
    // floor and the heap under the clothes
    for (let k = 0; k < live; k++) {
      const a = list[k] * 3, h = Math.max(0, level(G[OWN[list[k]]].under, P[a], P[a + 2]) - sink) + .05;
      if (P[a + 1] < h) { P[a + 1] = h; Q[a] += (P[a] - Q[a]) * .85; Q[a + 1] += (P[a + 1] - Q[a + 1]) * .9; Q[a + 2] += (P[a + 2] - Q[a + 2]) * .85; }
    }
  }
  function drape(g) { // hanging cloth remembers its cut, so sleeves and legs fall the right way
    const k = g.mode === 3 ? (stroke || phase === 'open' ? .006 : .03) : .004 + .06 * g.grab * g.fall, c = Math.cos(g.yaw), s = Math.sin(g.yaw), { p, o } = g, y0 = g.p.k.top || g.p.k.drop ? 0 : .13;
    for (let i = 0; i < p.n; i++) if (ON[o + i] && IM[o + i]) {
      const a = (o + i) * 3, j = i / p.sx | 0, x = (i % p.sx - p.nx / 2) * p.dx, z = g.fold * Math.sin(x * 7 + g.fold * 90) * j / p.ny;
      P[a] += (g.hx + x * c + z * s - P[a]) * k; P[a + 1] += (g.hy - j * p.dy - y0 - P[a + 1]) * k; P[a + 2] += (g.hz - x * s + z * c - P[a + 2]) * k;
    }
  }
  function pin(g) {
    const c = Math.cos(g.yaw), s = Math.sin(g.yaw), b = g.grab;
    g.p.pins.forEach(([n, x, y], i) => {
      const a = (g.o + n) * 3, tx = g.hx + x * c, ty = g.hy + y, tz = g.hz - x * s;
      if (b < 1) { P[a] = mix(g.from[i * 3], tx, b); P[a + 1] = mix(g.from[i * 3 + 1], ty, b); P[a + 2] = mix(g.from[i * 3 + 2], tz, b); }
      else { P[a] = tx; P[a + 1] = ty; P[a + 2] = tz; }
      Q[a] = P[a]; Q[a + 1] = P[a + 1]; Q[a + 2] = P[a + 2];
    });
  }

  /* ----- hanging up ----- */
  const DROP = .25, YAW = .5, FLY = 1.6;
  function pickUp(g, t) {
    let x = 0, y = 0, z = 0; g.from = [];
    for (const [n] of g.p.pins) { const a = (g.o + n) * 3; x += P[a]; y += P[a + 1]; z += P[a + 2]; g.from.push(P[a], P[a + 1], P[a + 2]); IM[g.o + n] = 0; }
    const n = g.p.pins.length; g.start = [x / n, y / n, z / n]; g.t0 = t; g.mode = 2; g.grab = 0; g.spin = (rand() - .5) * .7; g.jit = (rand() - .5) * .16; g.fold = .05 + rand() * .06; g.fall = 0;
  }
  function fly(g, t) {
    const u = (t - g.t0) / FLY, e = glide(u), [x, y, z] = g.start, ty = railY[g.rail] - DROP;
    g.grab = smooth(u / .6); g.fall = smooth((u - .15) / .6);
    g.hx = mix(x, g.slot, e); g.hy = mix(y, ty, e); g.hz = mix(z, 0, e) + Math.sin(e * Math.PI) * .45;
    g.yaw = YAW + g.jit + g.spin * (1 - e); g.show = smooth(u / .4);
    if (u >= 1) { g.mode = 3; g.hx = g.slot; g.hy = ty; g.hz = 0; g.grab = 1; }
  }

  /* ----- room, and the wardrobe back that slides open behind the clothes (one full-screen pass) ----- */
  const words = document.createElement('canvas'), wordTex = new THREE.CanvasTexture(words); wordTex.minFilter = THREE.LinearFilter; wordTex.generateMipmaps = false;
  const U = { uGap: { value: new THREE.Vector2(0, 0) }, uWords: { value: wordTex }, uRes: { value: new THREE.Vector2() }, uUnit: { value: new THREE.Vector2() }, uWipe: { value: 0 }, uLed: { value: 0 }, uWord: { value: 0 }, uShelf: { value: 0 } };
  const KEEP = `
    uniform vec2 uRes, uUnit, uGap;
    // distance in world units inside the opening (negative: still closed)
    float opening(vec2 uv){ float x=(uv.x-.5)*uUnit.x; return uGap.y-uGap.x<.002?-1.:min(x-uGap.x,uGap.y-x); }`;
  const quad = new THREE.Mesh(new THREE.PlaneGeometry(2, 2), new THREE.ShaderMaterial({
    uniforms: U, depthTest: false, depthWrite: false, blending: THREE.NoBlending,
    vertexShader: 'varying vec2 v;void main(){v=uv;gl_Position=vec4(position.xy,1.,1.);}',
    fragmentShader: `varying vec2 v; uniform sampler2D uWords; uniform float uWipe,uLed,uWord,uShelf; ${KEEP}
    float h21(vec2 p){p=fract(p*vec2(123.34,456.21));p+=dot(p,p+45.32);return fract(p.x*p.y);}
    float vn(vec2 p){vec2 i=floor(p),f=fract(p);f=f*f*(3.-2.*f);return mix(mix(h21(i),h21(i+vec2(1,0)),f.x),mix(h21(i+vec2(0,1)),h21(i+1.),f.x),f.y);}
    vec3 wood(vec2 w){
      float plank=floor(w.x/.62), fx=fract(w.x/.62), id=h21(vec2(plank,3.));
      float g=vn(vec2(w.x*17.+id*40.,w.y*.55+id*9.))*.5+vn(vec2(w.x*52.+id*80.,w.y*1.1))*.3+vn(vec2(w.x*130.,w.y*3.))*.2;
      float ring=sin((w.x*9.+vn(vec2(w.x*1.5+id*20.,w.y*.5))*5.)*3.)*.5+.5;
      vec3 c=mix(vec3(.690,.548,.396),vec3(.785,.648,.486),g*.8+ring*.16+(id-.5)*.22);
      float seam=min(fx,1.-fx)*.62; c*=mix(.72,1.,smoothstep(.0,.012,seam)); c+=.05*smoothstep(.02,.012,abs(seam-.018));
      return c;
    }
    void main(){
      vec2 w=v*uUnit;
      float d=length((v-vec2(.5,.62))*vec2(uUnit.x/uUnit.y*.62,1.));
      vec3 room=mix(vec3(.9765,.953,.914),vec3(.925,.884,.812),smoothstep(.1,.95,d));
      room=mix(room,vec3(.89,.835,.745),smoothstep(.22,.0,v.y)*.55);
      room=mix(room,vec3(.29,.184,.1216),texture2D(uWords,v).a*uWord);
      float edge=uWipe*1.12-.03; vec3 c=room;
      if(uWipe>0.){
        vec3 k=wood(w);
        float lit=exp(-max(0.,.965-v.y)*2.6);
        k*=mix(vec3(.62,.58,.56),mix(vec3(.90,.89,.885),vec3(1.10,1.08,1.03),lit),uLed);
        k*=mix(.72,1.,smoothstep(0.,.10,v.x)*smoothstep(1.,.90,v.x));
        float by=abs(v.y-.972)*uUnit.y, bx=(abs(v.x-.5)-.455)*uUnit.x;
        float bar=smoothstep(.022,.014,length(vec2(max(bx,0.),by)));
        k+=uLed*vec3(1.,.86,.62)*.24*exp(-length(vec2(max(bx,0.),by))*4.);
        k=mix(k,mix(vec3(.55,.42,.28),vec3(1.,.945,.80),uLed),bar);
        float sh=(uShelf); 
        k=mix(k,vec3(.478,.31,.192)*mix(.82,1.12,smoothstep(0.,1.,v.y/.035)),smoothstep(sh+.0015,sh,v.y)); k*=1.-.3*smoothstep(sh+.05,sh,v.y)*step(sh,v.y);
        float lip=smoothstep(.0,.004,edge-v.y)*smoothstep(.022,.018,edge-v.y);
        k=mix(k,vec3(.29,.184,.1216),lip);
        c=mix(room*(1.-.25*exp(-max(0.,v.y-edge)*26.)),k,step(v.y,edge));
      }
      float s=opening(v), px=uUnit.x/uRes.x, a=1.-smoothstep(-px,px,s);
      vec3 stile=mix(vec3(.36,.235,.155),vec3(.25,.155,.10),smoothstep(-.11,0.,s)); stile+=.16*smoothstep(.014,.0,abs(s+.118));
      c=mix(c,stile,smoothstep(-.125,-.12,s));                                       // walnut edge of each sliding panel
      c*=1.-.28*exp(-max(0.,-s-.12)*9.)*step(s,-.12)*step(-.99,s);
      float fall=.38*exp(-max(0.,s)*5.5)*(1.-a);                                     // its shadow on the page
      gl_FragColor=vec4(c*a,a+fall*(1.-a));
    }` }));
  quad.frustumCulled = false; quad.renderOrder = -10; scene.add(quad);

  // soft shadow on wall and floor, cut by the same scratch
  const catcher = o => { const m = new THREE.ShadowMaterial({ color: 0x3b2418, opacity: o, depthWrite: false }); m.onBeforeCompile = s => { Object.assign(s.uniforms, { uRes: U.uRes, uUnit: U.uUnit, uGap: U.uGap }); s.fragmentShader = s.fragmentShader.replace('void main() {', KEEP + '\nvoid main() {').replace('#include <tonemapping_fragment>', 'gl_FragColor.a*=1.-step(0.,opening(gl_FragCoord.xy/uRes));\n#include <tonemapping_fragment>'); }; return m; };
  const wall = new THREE.Mesh(new THREE.PlaneGeometry(40, 30), catcher(.3)); wall.position.set(0, 15, -2.9); wall.receiveShadow = true; scene.add(wall);
  const floor = new THREE.Mesh(new THREE.PlaneGeometry(40, 9), catcher(.42)); floor.rotation.x = -Math.PI / 2; floor.position.set(0, 0, 1.6); floor.receiveShadow = true; scene.add(floor);

  /* ----- light ----- */
  const hemi = new THREE.HemisphereLight(0xfffaf0, 0xc9b08f, 2.35); scene.add(hemi);
  const sun = new THREE.DirectionalLight(0xfff3e2, 2.3); sun.position.set(-4.2, H + 4.5, 7.5); sun.target.position.set(0, H * .38, 0); sun.castShadow = true;
  const sm = tall ? 1536 : 2048; sun.shadow.mapSize.set(sm, sm); sun.shadow.radius = 5; sun.shadow.bias = -.0006; sun.shadow.normalBias = .035;
  const sc = sun.shadow.camera; sc.left = -W / 2 - 1.5; sc.right = W / 2 + 1.5; sc.top = H * .75; sc.bottom = -H * .75; sc.near = 1; sc.far = 24; scene.add(sun, sun.target);

  // the rest of the pile: crumpled clothes that are thrown in and stay where they land
  const heap = new THREE.Group(), floorCut = [new THREE.Plane(new THREE.Vector3(0, 1, 0), 0)], filler = seq.filter(s => !s.g); scene.add(heap);
  for (const s of filler) {
    const { p, pos } = s, y0 = s.y, geo = new THREE.BufferGeometry(), col = new Float32Array(p.n * 3);
    for (let i = 0; i < p.n; i++) { const l = .6 + .36 * (s.fold[i] * .5 + .5); col[i * 3] = l; col[i * 3 + 1] = l * .975; col[i * 3 + 2] = l * .94; }
    const src = G.find(g => g.p === p).geo; geo.setAttribute('position', new THREE.BufferAttribute(pos, 3)); geo.setAttribute('color', new THREE.BufferAttribute(col, 3)); geo.setAttribute('uv', src.attributes.uv); geo.setIndex(src.index); geo.computeVertexNormals();
    const m = s.m = new THREE.Mesh(geo, new THREE.MeshStandardMaterial({ map: tex[p.k.id], normalMap: weave, normalScale: new THREE.Vector2(.13, .13), vertexColors: true, roughness: .95, side: THREE.DoubleSide, alphaTest: .5, clippingPlanes: floorCut }));
    m.castShadow = m.receiveShadow = true; m.frustumCulled = false; m.visible = false; heap.add(m);
    const side = prand() < .3 ? 0 : prand() < .5 ? -1 : 1;
    s.y = y0; s.dur = side ? mix(.62, .85, prand()) : .6; s.from = [side ? side * (W / 2 + .9) : (prand() - .5) * W * .7, side ? mix(1.6, H * .75, prand()) : H + .9, side ? mix(.2, 2.4, prand()) : mix(.8, 3, prand())];
    s.q = new THREE.Quaternion().setFromEuler(new THREE.Euler(prand() * 5 - 2.5, prand() * 6.28, prand() * 5 - 2.5));
  }
  const level0 = new THREE.Quaternion();
  function land(s) { // in flight, then a small give as it lands
    const t = T - s.t, u = t / s.dur, { m } = s; if (u < 0) return;
    if (u < 1) { const [x, y, z] = s.from, vy = (s.y - y) / s.dur + .5 * GRAV * s.dur; m.position.set(mix(x, s.x, u), y + vy * t - .5 * GRAV * t * t, mix(z, s.z, u)); m.quaternion.slerpQuaternions(s.q, level0, smooth(u)); m.visible = true; return; }
    const a = t - s.dur, k = a < .7 ? .2 * Math.exp(-7 * a) * Math.sin(17 * a) : 0; m.visible = true; m.position.set(s.x, s.y, s.z); m.quaternion.copy(level0); m.scale.set(1 + k * .35, 1 - k, 1 + k * .35); if (a >= .7) s.done = true;
  }
  // a dark inside, always just under what has landed, so no light shows through
  const inside = (() => { const g = new THREE.PlaneGeometry(PW, PD, PX - 1, PZ - 1); g.rotateX(-Math.PI / 2); const m = new THREE.Mesh(g, new THREE.MeshBasicMaterial({ color: 0x33261f, clippingPlanes: floorCut })); m.frustumCulled = false; heap.add(m); const a = g.attributes.position; for (let i = 0; i < a.count; i++) a.setY(i, -.2); return m; })();
  let landed = 0;
  function fill(dt) {
    while (landed < seq.length && T > seq[landed].t + .9) landed++;
    const f = landed < seq.length ? seq[landed].under : pileEnd, a = inside.geometry.attributes.position, k = 1 - Math.exp(-8 * dt);
    for (let i = 0; i < a.count; i++) { // the lowest of its neighbours, so it stays inside
      const c = i % PX, lo = Math.min(f[i], c ? f[i - 1] : 0, c < PX - 1 ? f[i + 1] : 0, i >= PX ? f[i - PX] : 0, i < a.count - PX ? f[i + PX] : 0), y = a.getY(i); a.setY(i, y + (lo - .27 - y) * k);
    } a.needsUpdate = true;
  }

  /* ----- rails, hangers, shelf, shoes ----- */
  const brass = (() => { const c = document.createElement('canvas'); c.width = 64; c.height = 4; const g = c.getContext('2d'), l = g.createLinearGradient(0, 0, 64, 0); [[0, '#C79A5E'], [.2, '#F0D4A0'], [.32, '#FFF0CC'], [.45, '#DDB274'], [.7, '#A87A45'], [.9, '#85592F'], [1, '#C79A5E']].forEach(([a, b]) => l.addColorStop(a, b)); g.fillStyle = l; g.fillRect(0, 0, 64, 4); const t = new THREE.CanvasTexture(c); t.colorSpace = THREE.SRGBColorSpace; t.wrapS = THREE.RepeatWrapping; return t; })();
  const rails = railY.map((y, i) => { const g = new THREE.CylinderGeometry(.04, .04, 60, 20, 1, true); g.rotateY(-.4); g.rotateZ(Math.PI / 2); const m = new THREE.Mesh(g, new THREE.MeshBasicMaterial({ map: brass })); m.castShadow = true; m.position.set((i % 2 ? 1 : -1) * 60, y, 0); scene.add(m); return m; });
  const bar = (() => { const s = new THREE.Shape(); s.moveTo(0, .05); s.bezierCurveTo(.1, .035, .3, -.06, .44, -.145); s.quadraticCurveTo(.475, -.185, .42, -.19); s.bezierCurveTo(.28, -.13, .12, -.06, 0, -.06); s.bezierCurveTo(-.12, -.06, -.28, -.13, -.42, -.19); s.quadraticCurveTo(-.475, -.185, -.44, -.145); s.bezierCurveTo(-.3, -.06, -.1, .035, 0, .05); const g = new THREE.ExtrudeGeometry(s, { depth: .03, bevelEnabled: true, bevelSize: .01, bevelThickness: .01, bevelSegments: 2, curveSegments: 10 }); g.translate(0, 0, -.05); return new THREE.InstancedMesh(g, new THREE.MeshStandardMaterial({ color: 0x6a4329, roughness: .55 }), total); })();
  const hook = (() => { class C extends THREE.Curve { getPoint(t, v = new THREE.Vector3()) { if (t < .2) return v.set(0, mix(.04, DROP - .06, t / .2), 0); const a = mix(-Math.PI / 2, Math.PI * 1.02, (t - .2) / .8); return v.set(Math.cos(a) * .06, DROP + Math.sin(a) * .06, 0); } } const g = new THREE.TubeGeometry(new C(), 30, .0115, 7); g.translate(0, 0, -.03); return new THREE.InstancedMesh(g, new THREE.MeshStandardMaterial({ color: 0xd9ac6c, emissive: 0x6b4a22, roughness: .35 }), total); })();
  for (const m of [bar, hook]) { m.castShadow = true; m.frustumCulled = false; scene.add(m); }
  const shelfY = tall ? -.22 : -.3;
  const shoes = []; { const n = clamp(Math.round(W / 1.0), 4, SHOES.length); for (let i = 0; i < n; i++) { const id = SHOES[i], h = .74, im = img[id]; const m = new THREE.Mesh(new THREE.PlaneGeometry(h * im.width / im.height, h), new THREE.MeshStandardMaterial({ map: tex[id], alphaTest: .5, roughness: .7, side: THREE.DoubleSide })); m.castShadow = true; m.visible = false; m.rotation.x = -.06; scene.add(m); shoes.push({ m, h, slot: (i - (n - 1) / 2) * W / n, hx: 0, hv: 0, y: 0 }); } }

  /* ----- layout that depends on the window ----- */
  function resize(first) {
    const W0 = W; measure();
    const dpr = Math.min(devicePixelRatio || 1, tall ? 2 : 1.75); renderer.setPixelRatio(dpr); renderer.setSize(vw, vh, false);
    cam.aspect = aspect; cam.updateProjectionMatrix(); renderer.getDrawingBufferSize(U.uRes.value); U.uUnit.value.set(W, H);
    U.uShelf.value = (shelfY - camY) / H + .5;
    if (!first) for (const g of G) { g.slot *= W / W0; if (g.mode === 3) g.hx *= W / W0; }
    words.width = U.uRes.value.x; words.height = U.uRes.value.y;
    const c = words.getContext('2d'), lines = aspect < 1 ? HEADLINE : [HEADLINE.join(' ')];
    c.font = '600 100px "DM Sans",system-ui,sans-serif'; if ('letterSpacing' in c) c.letterSpacing = '-3.2px';
    const size = 100 * words.width * (lines.length > 1 ? .84 : .86) / Math.max(...lines.map(l => c.measureText(l).width));
    c.font = `600 ${size}px "DM Sans",system-ui,sans-serif`; if ('letterSpacing' in c) c.letterSpacing = -.032 * size + 'px';
    c.textAlign = 'center'; c.textBaseline = 'middle';
    lines.forEach((l, i) => c.fillText(l, words.width / 2, words.height * (lines.length > 1 ? .5 : .47) + (i - (lines.length - 1) / 2) * size * .96));
    wordTex.dispose(); wordTex.needsUpdate = true;
  }

  /* ----- the hand ----- */
  const world = (x, y) => [(x / vw - .5) * W, camY + (.5 - y / vh) * H];
  let lastMove = -9, stroke = 0;
  const gap = { a: 0, b: 0, mid: 0, on: false }, hands = []; // each rail follows the hand with its own little lag
  function grab(x, y) { [ptr.x, ptr.y] = world(x, y); ptr.px = ptr.x; ptr.vx = ptr.vy = ptr.dx = ptr.dy = 0; for (const h of hands) { h.x = h.was = ptr.x; h.v = 0; } }
  function moveHand(x, y) { const [a, b] = world(x, y); ptr.dx += a - ptr.x; ptr.dy += b - ptr.y; ptr.x = a; ptr.y = b; ptr.hard = true; ptr.on = 1; lastMove = T; }
  ptr.dx = ptr.dy = 0;
  const onResize = () => resize(false); addEventListener('resize', onResize);

  const packed = .085, normal = () => (W + .5) / perRail;
  function slide(dt) { // hangers on the rail: pushed along by the hand, bunching up against each other
    ptr.vx = mix(ptr.vx, ptr.dx / dt, .5); ptr.vy = mix(ptr.vy, ptr.dy / dt, .5); ptr.dx = ptr.dy = 0;
    const holding = ptr.hard && T - lastMove < .4, palm = .16;
    const sweep = (row, h, min, lim) => {
      h.was = h.x; h.x += (ptr.x - h.x) * (1 - Math.exp(-h.k * dt)); h.v = (h.x - h.was) / dt;
      if (holding && Math.abs(h.v) > .05) {
        const dir = Math.sign(h.v), lead = h.x + dir * palm;
        for (const g of row) if ((g.hx - h.was) * dir > -.12 && (lead - g.hx) * dir > 0) { g.hx = lead; g.hv = h.v; }
      }
      for (const g of row) { g.hx += g.hv * dt; g.hv *= Math.exp(-7 * dt); }
      row.sort((a, b) => a.hx - b.hx);
      const dir = h.v < 0 ? -1 : 1; // the whole bunch moves ahead of the hand
      for (let it = 0; it < 2; it++) {
        if (dir < 0) for (let i = row.length - 2; i >= 0; i--) { if (row[i].hx > row[i + 1].hx - min) { row[i].hx = row[i + 1].hx - min; row[i].hv = Math.min(row[i].hv, row[i + 1].hv * .9); } }
        else for (let i = 1; i < row.length; i++) if (row[i].hx < row[i - 1].hx + min) { row[i].hx = row[i - 1].hx + min; row[i].hv = Math.max(row[i].hv, row[i - 1].hv * .9); }
        if (phase !== 'open') { // the sides of the wardrobe stop the bunch
          for (let i = 0; i < row.length; i++) { const m = -lim + i * min; if (row[i].hx < m) { row[i].hx = m; row[i].hv = Math.max(0, row[i].hv); } }
          for (let i = row.length - 1, n = 0; i >= 0; i--, n++) { const m = lim - n * min; if (row[i].hx > m) { row[i].hx = m; row[i].hv = Math.min(0, row[i].hv); } }
        }
      }
    };
    const lim = W / 2 + .35;
    rows.forEach((row, r) => {
      sweep(row, hands[r], packed, lim);
      for (let i = 0; i < row.length; i++) { // squeezed clothes turn edge-on, like a real closet
        const g = row[i], s = Math.min(i ? g.hx - row[i - 1].hx : 9, i < row.length - 1 ? row[i + 1].hx - g.hx : 9);
        g.yaw = mix(g.yaw, mix(YAW, 1.28, smooth((normal() * .8 - s) / (normal() * .6))) + g.jit - clamp(g.hv * .045, -.4, .4), 1 - Math.exp(-10 * dt));
      }
    });
    sweep(shoes, hands[rows.length], .3, W / 2 + 1.6);
    if (ptr.on) for (const g of G) { // the hand also ruffles the cloth itself
      if (g.mode !== 3 || Math.abs(g.hx - ptr.x) > 1.5) continue;
      for (let i = g.o, e = g.o + g.p.n; i < e; i++) if (IM[i]) { const a = i * 3, x = P[a] - ptr.x, y = P[a + 1] - ptr.y, d = x * x + y * y; if (d < .25) { const f = (1 - d / .25) * ptr.on * .012; P[a] += clamp(ptr.vx, -7, 7) * f * .35; P[a + 1] += clamp(ptr.vy, -6, 6) * f * .2; P[a + 2] -= f * 1.5; } }
    }
    if (T - lastMove > .1) ptr.on = 0;
    if (phase !== 'ready') return;
    // the widest stretch of empty rail is where the page shows
    const xs = G.map(g => g.hx).sort((a, b) => a - b); let a = 0, b = 0, best = 0;
    xs.unshift(-lim - .5); xs.push(lim + .5);
    for (let i = 1; i < xs.length; i++) if (xs[i] - xs[i - 1] > best) { best = xs[i] - xs[i - 1]; a = xs[i - 1]; b = xs[i]; }
    const room = best - normal() - (tall ? .2 : .5);
    if (room > .05) {
      const m = Math.min(tall ? .26 : .42, room * .4), l = a + m, r = b - m;
      if (!gap.on) { gap.on = true; gap.a = gap.b = ptr.vx < 0 ? r : l; }
      const k = 1 - Math.exp(-13 * dt); gap.a += (l - gap.a) * k; gap.b += (r - gap.b) * k;
    } else if (gap.on) { const c = (gap.a + gap.b) / 2, k = 1 - Math.exp(-10 * dt); gap.a += (c - gap.a) * k; gap.b += (c - gap.b) * k; if (gap.b - gap.a < .01) gap.on = false; }
    U.uGap.value.set(gap.a, gap.on ? gap.b : gap.a);
  }

  /* ----- timeline ----- */
  let order = null, rows = null, tReady = 0, tOpen = 0, tossed = 0, ended = false;
  function tick(dt) {
    T += dt;
    U.uWord.value = smooth(T / .35);
    if (phase === 'throw') {
      while (tossed < seq.length && T >= seq[tossed].t) { const s = seq[tossed]; if (s.g) toss(s.g, tossed, s); tossed++; }
      if (T >= tHang) { phase = 'hang'; order = [...G].map(g => { let y = 0, n = 0; for (let i = g.o; i < g.o + g.p.n; i++) if (ON[i]) { y += P[i * 3 + 1]; n++; } return [y / n, g]; }).sort((a, b) => b[0] - a[0]).map(a => a[1]); }
    }
    for (const s of filler) if (!s.done) land(s);
    if (phase === 'throw' || landed < seq.length) fill(dt);
    const h = T - tHang;
    if (phase === 'hang') {
      order.forEach((g, i) => { if (g.mode === 1 && h > .55 + i * lift) pickUp(g, T); });
      sink = smooth((h - .7) / (total * lift)) * (pileTop + .6);
      if (G.every(g => g.mode === 3)) { phase = 'settle'; tReady = T + .25; }
    }
    if (h > 0) {
      U.uWipe.value = easeInOut(h / 1.05); U.uLed.value = h < .95 ? 0 : h < 1.0 ? .8 : h < 1.07 ? .15 : smooth((h - 1.02) / .35);
      rails.forEach((r, i) => { r.castShadow = h > .8; if (phase !== 'open') r.position.x = (i % 2 ? 1 : -1) * 60 * (1 - easeOut((h - .1 - i * .12) / .9)); });
      const k = smooth((h - .1) / .9); wall.position.z = mix(-2.9, -.72, k); wall.position.y = 15 - 2 * k; wall.material.opacity = mix(.3, .42, k); floor.material.opacity = .42 * (1 - smooth((h - .9) / 1.6));
      shoes.forEach((s, i) => { const t = (h - 1.9 - i * .07) / .8; if (t > 0 && phase !== 'open' && phase !== 'ready') { s.m.visible = true; s.hx = s.slot; s.y = -.6 * (1 - glide(t)); } });
    }
    if (phase === 'settle' && T >= tReady) { phase = 'ready'; tReady = T; takeRows(); dispatchEvent(new Event('clo:ready')); }
    if (phase === 'ready') {
      // after a short look at the closet, one stroke of the hand sweeps it aside
      const t = clamp((T - tReady - WAIT) / STROKE);
      if (t > 0) { if (!stroke) grab(vw * 1.02, vh * .45); stroke = t; moveHand(mix(vw * 1.02, vw * .04, easeInOut(t)), vh * (.45 + .05 * Math.sin(t * Math.PI))); }
      slide(dt); if (gap.b - gap.a > W * (tall ? .4 : .5) || t >= 1) open();
    }
    if (phase === 'open') {
      const u = T - tOpen;
      if (rows) { const push = (20 + 20 * u) * dt; for (const r of rows) for (const g of r) g.hv += (g.hx < gap.mid ? -1 : 1) * push; for (const s of shoes) s.hv += (s.hx < gap.mid ? -1 : 1) * push * 1.1; slide(dt); }
      else for (const g of G) if (g.mode) for (let i = g.o; i < g.o + g.p.n; i++) P[i * 3] += (g.slot < 0 ? -1 : 1) * 9 * dt * smooth(u / .5);
      const e = easeInOut((u - .05) / 1.15), far = W / 2 + .3; U.uGap.value.set(mix(gap.a, -far, e), mix(gap.b, far, e) + .003);
      // the top rail travels up to become the brass strip at the top of the page
      rails.forEach((r, i) => { const t = easeInOut((u - .55) / .7); if (i) r.position.y = railY[i] + t * (H + 1); else { r.position.y = mix(railY[0], camY + H / 2, t); } });
      if (!rows) for (const s of shoes) s.hx += (s.hx < 0 ? -1 : 1) * 9 * dt * u; sink += 9 * dt; floor.material.opacity *= .9;
      hook.visible = bar.visible = !!rows || u < .5;
      if (u > 1.5 && !ended) { ended = true; }
    }
    // physics
    for (const g of G) if (g.mode === 2) fly(g, T);
    hash(); const sub = Math.max(1, Math.round(dt / DT)); for (let i = 0; i < sub; i++) step(dt / sub);
  }
  function open() {
    if (phase === 'open') return;
    if (!rows && G.every(g => g.mode === 3)) takeRows();
    if (!gap.on) gap.a = gap.b = 0; gap.mid = (gap.a + gap.b) / 2; ptr.hard = false;
    phase = 'open'; tOpen = T; ptr.on = 0; el.classList.add('opening');
  }
  function takeRows() { rows = railY.map((_, r) => G.filter(g => g.rail === r).sort((a, b) => a.hx - b.hx)); [30, 17, 22, 13].slice(0, rows.length).concat(11).forEach((k, i) => hands[i] = { k, x: 0, was: 0, v: 0 }); }

  /* ----- draw ----- */
  const M = new THREE.Matrix4(), E = new THREE.Euler(), S = new THREE.Vector3(), QN = new THREE.Quaternion(), V = new THREE.Vector3();
  function paint() {
    for (const g of G) {
      if (!g.mode) continue;
      const { p, o } = g, n = g.geo.attributes.normal.array, c = g.geo.attributes.color.array, sx = p.sx; n.fill(0);
      for (const q of p.quads) { // area-weighted normals from both diagonals
        const a = (o + q) * 3, b = a + 3, d = a + sx * 3, e = d + 3;
        const ux = P[e] - P[a], uy = P[e + 1] - P[a + 1], uz = P[e + 2] - P[a + 2], vx = P[b] - P[d], vy = P[b + 1] - P[d + 1], vz = P[b + 2] - P[d + 2];
        const x = uy * vz - uz * vy, y = uz * vx - ux * vz, z = ux * vy - uy * vx;
        for (const k of [q, q + 1, q + sx, q + sx + 1]) { n[k * 3] += x; n[k * 3 + 1] += y; n[k * 3 + 2] += z; }
      }
      for (let i = 0; i < p.n; i++) {
        const k = i * 3, l = 1 / (Math.hypot(n[k], n[k + 1], n[k + 2]) || 1); n[k] *= l; n[k + 1] *= l; n[k + 2] *= l;
        const t = g.mode === 1 ? 1 - Math.min(.62, HIT[o + i] * .17) : 1; AO[o + i] += (t - AO[o + i]) * .14; HIT[o + i] = 0;
        const s = AO[o + i]; c[k] = s; c[k + 1] = s * mix(.94, 1, s); c[k + 2] = s * mix(.88, 1, s);
      }
      g.geo.attributes.position.needsUpdate = g.geo.attributes.normal.needsUpdate = g.geo.attributes.color.needsUpdate = true;
    }
    G.forEach((g, i) => { E.set(0, g.yaw, 0); QN.setFromEuler(E); M.compose(V.set(g.hx, g.hy, g.hz), QN, S.setScalar(g.mode > 1 ? Math.max(.001, g.show) : .0001)); bar.setMatrixAt(i, M); hook.setMatrixAt(i, M); });
    bar.instanceMatrix.needsUpdate = hook.instanceMatrix.needsUpdate = true;
    for (const s of shoes) s.m.position.set(s.hx, shelfY + s.h / 2 + s.y, -.1);
    heap.visible = sink < pileTop + .5; heap.position.y = -sink;
    const lvl = T > tHang ? easeInOut((T - tHang) / 1.1) : 0, drift = .97 + .03 * smooth(T / 4);
    cam.position.set(0, camY + 1.7 * (1 - lvl), camD * (lvl ? mix(drift, 1, lvl) : drift)); cam.lookAt(0, camY, 0);
    renderer.render(scene, cam);
    el.classList.add('live');
  }

  resize(true);
  let raf = 0, prev = 0, slow = 0, disposed = false;
  function frame(now) {
    if (disposed) return; raf = requestAnimationFrame(frame);
    const dt = prev ? Math.min(.034, (now - prev) / 1000) : 1 / 60; prev = now;
    if (dt > .028) { if (++slow === 40) { renderer.setPixelRatio(1); renderer.setSize(vw, vh, false); renderer.getDrawingBufferSize(U.uRes.value); } } else slow = Math.max(0, slow - 1);
    tick(dt); paint(); if (ended) onEnd();
  }
  function dispose() {
    disposed = true; cancelAnimationFrame(raf); removeEventListener('resize', onResize);
    scene.traverse(o => { o.geometry?.dispose(); o.material?.dispose?.(); }); Object.values(tex).forEach(t => t.dispose());[wordTex, brass, weave].forEach(t => t.dispose()); renderer.dispose(); renderer.forceContextLoss();
  }
  if (!opt.manual) raf = requestAnimationFrame(frame);
  return { open, dispose, run(s) { for (let i = 0; i < Math.round(s * 60); i++) tick(1 / 60); paint(); return [T.toFixed(2), phase, +(U.uGap.value.y - U.uGap.value.x).toFixed(2), N]; } };
}

/* ---------- start ---------- */
window.CLOIntro = { play, skip: () => current?.open(), get _stage() { return current?.stage; } };
let seen = false; try { seen = opt.once && sessionStorage.getItem('clo-intro'); opt.once && sessionStorage.setItem('clo-intro', '1'); } catch { }
if (!seen) play();
})();
