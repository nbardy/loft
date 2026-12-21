#!/usr/bin/env node
// Build interactive A/B review page for Cinema Dramatic Lighting, 2-Stage Ship/Whole-Frame Grading,
// and Live Headless DI Scopes (RGB Parade, Luma Waveform, Vectorscope, False-Color IRE).
// Writes ~/git/loft/out/serenity-studies/cinema-looks/index.html
'use strict'
const fs = require('node:fs')
const path = require('node:path')
const os = require('node:os')

const V = require('./variants.js')
const OUT = process.env.CINEMA_LOOKS_OUT || path.join(os.homedir(), 'git/loft/out/serenity-studies/cinema-looks')
const DUNE_DIR = path.join(os.homedir(), 'git/loft/out/serenity-studies/dune-neck/frames')
const SCOPES_DIR = path.join(OUT, 'scopes')
const metricsPath = path.join(OUT, 'metrics.json')
const scopesJsonPath = path.join(SCOPES_DIR, 'scopes.json')
const metrics = fs.existsSync(metricsPath) ? JSON.parse(fs.readFileSync(metricsPath, 'utf8')) : { cameras: {} }
const scopesTelemetry = fs.existsSync(scopesJsonPath) ? JSON.parse(fs.readFileSync(scopesJsonPath, 'utf8')) : {}

const allVariants = [
  ...V.VARIANTS.map(v => ({
    id: v.name,
    label: v.label,
    short: v.short,
    round: v.round || 3,
    line: v.line,
    isRef: v.name === 'control-chiaroscuro',
  })),
  {
    id: 'old-dune-ref',
    label: 'Old Dune Look-Only (Rejected: Too Dark & Grey)',
    short: 'Old Dune (Grey Ref)',
    round: 1,
    line: 'Earlier Greig Fraser Dune pass kept ONLY as a negative reference to verify our new looks keep dramatic sculpting without dark grey mud.',
    isNegativeRef: true,
  },
]

const assets = {}
const scopeAssets = {}
for (const cam of V.CAMERAS) {
  assets[cam.name] = {}
  scopeAssets[cam.name] = {}
  for (const v of V.VARIANTS) {
    assets[cam.name][v.name] = `frames/${v.name}_${cam.name}.png`
    const sc = path.join(SCOPES_DIR, `${v.name}_${cam.name}_scopes.png`)
    if (fs.existsSync(sc)) scopeAssets[cam.name][v.name] = `scopes/${v.name}_${cam.name}_scopes.png`
  }
  const duneFile = path.join(DUNE_DIR, `dune-look-only_${cam.name}.png`)
  if (fs.existsSync(duneFile)) {
    assets[cam.name]['old-dune-ref'] = `../dune-neck/frames/dune-look-only_${cam.name}.png`
  }
}

const DATA = {
  generatedAt: new Date().toISOString(),
  cameras: V.CAMERAS,
  variants: allVariants,
  assets,
  scopeAssets,
  scopesTelemetry,
  metrics,
}

const html = `<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>Serenity — Round 4 Nocturnal × Golden Terminator, Grade AOV, Optics &amp; DI Scopes</title>
<style>
:root{
  --bg:#080a0f; --panel:#10141d; --panel2:#151b27; --line:#232c3d;
  --text:#e9edf5; --mute:#92a0b8; --amber:#f3b76c; --amber-bg:#2c2012;
  --blue:#72c5ff; --green:#72e5ab; --red:#f58888;
}
*{box-sizing:border-box}
body{margin:0;background:var(--bg);color:var(--text);font:15px/1.5 system-ui,-apple-system,"Helvetica Neue",sans-serif;padding-bottom:64px}
a{color:var(--blue);text-decoration:none}
a:hover{text-decoration:underline}
button{font:inherit;color:inherit}
header{background:linear-gradient(180deg,#121826 0%,#080a0f 100%);border-bottom:1px solid var(--line);padding:22px 26px 18px}
.inner{max-width:1420px;margin:0 auto}
header h1{margin:0 0 6px;font-size:25px;letter-spacing:-.01em}
header p{margin:0;color:var(--mute);max-width:1040px}
.badges{display:flex;flex-wrap:wrap;gap:8px;margin-top:12px}
.badge{padding:3px 10px;border-radius:999px;font-size:12px;font-weight:600;border:1px solid var(--line);background:var(--panel2);color:var(--text)}
.badge.ok{background:#10291d;border-color:#265b41;color:var(--green)}
.badge.warn{background:var(--amber-bg);border-color:#6b4e2b;color:var(--amber)}
.badge.fail{background:#2f1215;border-color:#6f2b31;color:var(--red)}
.pill.r4{border-color:#78562b;background:#1a150f}
.pill.preset{border-color:#355678;background:#111d2a;color:#c9e4ff;font-weight:600}
.tile.r4{border-color:#6b4e2b}
.tile .cap .rtag{font-size:10.5px;padding:1px 6px;border-radius:999px;border:1px solid #6b4e2b;background:var(--amber-bg);color:var(--amber);font-weight:700;margin-left:6px;white-space:nowrap}
.gbadge{display:inline-block;padding:1px 7px;border-radius:999px;font:700 10.5px ui-monospace,Menlo,monospace;border:1px solid var(--line);vertical-align:middle;margin-left:6px}
.gbadge.pass{background:#10291d;border-color:#265b41;color:var(--green)}
.gbadge.warn{background:var(--amber-bg);border-color:#6b4e2b;color:var(--amber)}
.gbadge.fail{background:#2f1215;border-color:#6f2b31;color:var(--red)}
main{max-width:1420px;margin:0 auto;padding:20px 26px}
.card{background:var(--panel);border:1px solid var(--line);border-radius:12px;padding:20px 22px;margin-bottom:22px}
.ctrl-row{display:flex;flex-wrap:wrap;gap:10px;align-items:center;margin-bottom:12px}
.grp{display:flex;flex-wrap:wrap;gap:6px;align-items:center;background:var(--panel2);padding:5px 8px;border-radius:8px;border:1px solid var(--line)}
.lbl{font-size:11px;text-transform:uppercase;letter-spacing:.08em;color:var(--mute);padding:0 4px}
.pill{padding:5px 11px;border-radius:6px;border:1px solid #2e384d;background:#121722;color:var(--text);cursor:pointer;font-size:13px;transition:.12s}
.pill:hover{border-color:#6d7f9e}
.pill.active{background:var(--amber-bg);border-color:var(--amber);color:#ffe0b2;font-weight:600}
.pill.active-b{background:#112638;border-color:var(--blue);color:#c3e7ff;font-weight:600}
.pill.neg{border-color:#4b2b2b;color:#dba4a4}
.pill:disabled{opacity:.35;cursor:not-allowed}
.split-wrap{position:relative;width:100%;aspect-ratio:1200/520;background:#030406;border-radius:9px;overflow:hidden;border:1px solid var(--line);user-select:none;touch-action:none;cursor:ew-resize}
.split-wrap.gray img,.loupe-box.gray,.grid img.gray{filter:grayscale(100%)}
.split-wrap img{position:absolute;inset:0;width:100%;height:100%;object-fit:contain;pointer-events:none;display:block}
.split-wrap .img-r{clip-path:inset(0 0 0 var(--pos,50%))}
.split-line{position:absolute;top:0;bottom:0;left:var(--pos,50%);width:2px;background:var(--amber);box-shadow:0 0 12px #000;pointer-events:none}
.split-knob{position:absolute;top:50%;left:var(--pos,50%);transform:translate(-50%,-50%);width:34px;height:34px;border-radius:50%;background:#141922e8;border:2px solid var(--amber);color:var(--amber);display:flex;align-items:center;justify-content:center;font-weight:700;font-size:13px;pointer-events:none;box-shadow:0 2px 10px #000}
.tag{position:absolute;top:10px;padding:4px 10px;border-radius:6px;background:#090c12df;border:1px solid #303a4f;font:600 12.5px ui-monospace,Menlo,monospace;pointer-events:none}
.tag.l{left:12px;color:#ffe0b2;border-color:#6b4e2b}
.tag.r{right:12px;color:#c3e7ff;border-color:#2e5578}
.loupe-row{display:none;grid-template-columns:1fr 1fr;gap:12px;margin-top:10px}
.loupe-row.on{display:grid}
.loupe-box{position:relative;height:230px;border-radius:8px;overflow:hidden;border:1px solid var(--line);background:#040507;background-repeat:no-repeat}
.loupe-box span{position:absolute;left:10px;top:8px;padding:3px 8px;border-radius:5px;background:#090c12df;font:600 12px ui-monospace,Menlo,monospace;border:1px solid var(--line)}
.desc-bar{display:grid;grid-template-columns:1fr 1fr;gap:12px;margin-top:10px;font-size:13.5px;color:var(--mute)}
.desc-bar div{background:var(--panel2);border:1px solid var(--line);border-radius:8px;padding:10px 12px}
.desc-bar b{color:var(--text)}
.scopes-box{margin-top:14px;background:#0a0d13;border:1px solid var(--line);border-radius:9px;padding:12px}
.scopes-box h3{margin:0 0 8px;font-size:13px;text-transform:uppercase;letter-spacing:.08em;color:var(--amber);display:flex;justify-content:space-between;align-items:center}
.scopes-grid{display:grid;grid-template-columns:1fr;gap:10px}
.scope-item img{width:100%;border-radius:6px;border:1px solid var(--line);display:block;background:#05070b}
.scope-cap{font:12px ui-monospace,Menlo,monospace;color:var(--mute);margin-bottom:4px}
table{width:100%;border-collapse:collapse;font-size:13px;margin-top:12px}
th,td{padding:7px 10px;border-bottom:1px solid var(--line);text-align:left}
th{color:var(--mute);font-size:11.5px;text-transform:uppercase;letter-spacing:.05em}
td.num,th.num{text-align:right;font-family:ui-monospace,Menlo,monospace}
.grid{display:grid;grid-template-columns:repeat(auto-fit,minmax(420px,1fr));gap:14px;margin-top:12px}
.tile{background:var(--panel2);border:1px solid var(--line);border-radius:9px;overflow:hidden;cursor:pointer;transition:border-color .12s}
.tile:hover{border-color:var(--amber)}
.tile img{width:100%;aspect-ratio:1200/520;object-fit:cover;display:block;background:#000}
.tile .cap{padding:10px 12px}
.tile .cap h3{margin:0 0 4px;font-size:14.5px;display:flex;justify-content:space-between;align-items:center}
.tile .cap p{margin:0;font-size:12.5px;color:var(--mute)}
</style>
</head>
<body>
<header>
  <div class="inner">
    <h1>Serenity — Round 4 Nocturnal × Golden Terminator, Grade AOV, Optics &amp; DI Scopes</h1>
    <p>Combines <b>Nocturnal Raking Hybrid's moody practical authority</b> with <b>Golden Terminator's warm grazing solar key</b>, powered by <b>stdlib/post/grade_aov.wgsl</b> (closed-form <code>(metal, base)</code> de-mixer, conductor diffuse bleed guard, Gulbrandsen metallic rim cooling) and <b>stdlib/post/optics.wgsl</b> (red-dominant Vision3 halation tint + post-LUT TPDF dither). Compare directly against both Round 2/3 parent anchors and live <b>DI Scopes</b>.</p>
    <div class="badges">
      <span class="badge ok">✓ Round 4: Nocturnal × Golden Terminator</span>
      <span class="badge ok">✓ grade_aov.wgsl: Metal/Base De-Mixer + Rim Cool</span>
      <span class="badge ok">✓ optics.wgsl: Vision3 Halation + TPDF Dither</span>
      <span class="badge warn">Live Headless DI Scopes (tools/loft_scopes.py)</span>
      <a class="badge" href="../review-v3/index.html">← V3 Review Hub</a>
      <a class="badge" href="../planet-v2/index.html">Planet Continuum →</a>
    </div>
  </div>
</header>

<main>
  <section class="card">
    <div class="ctrl-row" id="cam-bar"></div>
    <div class="ctrl-row" id="preset-bar"></div>
    <div class="ctrl-row" id="ab-bar"></div>
    <div class="split-wrap" id="stage">
      <img id="imgL" alt="Left">
      <img id="imgR" class="img-r" alt="Right">
      <div class="split-line"></div>
      <div class="split-knob">⇄</div>
      <div class="tag l" id="tagL"></div>
      <div class="tag r" id="tagR"></div>
    </div>
    <div class="loupe-row" id="loupeRow">
      <div class="loupe-box" id="lbL"><span></span></div>
      <div class="loupe-box" id="lbR"><span></span></div>
    </div>
    <div class="desc-bar">
      <div id="descL"></div>
      <div id="descR"></div>
    </div>
    <div class="scopes-box" id="scopesBox">
      <h3><span>DI Live Scopes — RGB Parade · Luma Waveform · Rec.709 Vectorscope · False-Color IRE</span><span id="scope-meta" style="color:var(--mute);font-weight:500"></span></h3>
      <div class="scopes-grid" id="scopesGrid"></div>
    </div>
    <div id="metrics-wrap"></div>
  </section>

  <section class="card">
    <h2 style="margin:0 0 4px;font-size:18px;color:var(--amber)">All Looks Side-by-Side (<span id="grid-cam">Neck</span>)</h2>
    <p style="margin:0;color:var(--mute);font-size:13.5px">Click any tile to load it onto Right (B) in the split wiper &amp; DI scopes above.</p>
    <div class="grid" id="grid"></div>
  </section>
</main>

<script>
const DATA = ${JSON.stringify(DATA)};
const R4_DEFAULT = 'nocturnal-amber-terminator';
let cam = DATA.cameras[0].name;
let leftId = DATA.assets[cam]?.['nocturnal-raking-hybrid'] ? 'nocturnal-raking-hybrid' : 'golden-terminator';
let rightId = DATA.assets[cam]?.[R4_DEFAULT] ? R4_DEFAULT : 'nocturnal-raking-hybrid';
let pos = 50;
let loupeOn = false;
let grayOn = false;
let scopesOn = true;

const stage = document.getElementById('stage');
const imgL = document.getElementById('imgL');
const imgR = document.getElementById('imgR');
const tagL = document.getElementById('tagL');
const tagR = document.getElementById('tagR');
const lbL = document.getElementById('lbL');
const lbR = document.getElementById('lbR');
const loupeRow = document.getElementById('loupeRow');
const camBar = document.getElementById('cam-bar');
const presetBar = document.getElementById('preset-bar');
const abBar = document.getElementById('ab-bar');

function currentR4() {
  const vr = DATA.variants.find(v => v.id === rightId);
  if (vr && vr.round === 4 && DATA.assets[cam]?.[vr.id]) return vr.id;
  if (DATA.assets[cam]?.[R4_DEFAULT]) return R4_DEFAULT;
  const anyR4 = DATA.variants.find(v => v.round === 4 && DATA.assets[cam]?.[v.id]);
  return anyR4 ? anyR4.id : rightId;
}

function gateBadgeHtml(id) {
  const s = DATA.scopesTelemetry[id + '_' + cam];
  const verdict = s?.gates?.verdict;
  if (!verdict) return '';
  const u = String(verdict).toUpperCase();
  const cls = u.includes('PASS') ? 'pass' : u.includes('FAIL') ? 'fail' : 'warn';
  return '<span class="gbadge ' + cls + '">' + u + '</span>';
}

function renderBars() {
  camBar.innerHTML = '';
  const gCam = document.createElement('div');
  gCam.className = 'grp';
  gCam.innerHTML = '<span class="lbl">Camera</span>';
  for (const c of DATA.cameras) {
    const b = document.createElement('button');
    b.type = 'button';
    b.className = 'pill' + (c.name === cam ? ' active' : '');
    b.textContent = c.title;
    b.onclick = () => {
      cam = c.name;
      if (!DATA.assets[cam][leftId]) leftId = DATA.assets[cam]['nocturnal-raking-hybrid'] ? 'nocturnal-raking-hybrid' : 'control-chiaroscuro';
      if (!DATA.assets[cam][rightId]) rightId = DATA.assets[cam][R4_DEFAULT] ? R4_DEFAULT : 'raking-silver-indigo';
      renderAll();
    };
    gCam.appendChild(b);
  }
  const gTools = document.createElement('div');
  gTools.className = 'grp';
  const bSwap = document.createElement('button');
  bSwap.type = 'button'; bSwap.className = 'pill'; bSwap.textContent = '⇄ Swap A/B';
  bSwap.onclick = () => { [leftId, rightId] = [rightId, leftId]; renderAll(); };
  const bLoupe = document.createElement('button');
  bLoupe.type = 'button'; bLoupe.className = 'pill' + (loupeOn ? ' active' : ''); bLoupe.textContent = '🔍 2.5× Loupe';
  bLoupe.onclick = () => { loupeOn = !loupeOn; loupeRow.classList.toggle('on', loupeOn); renderBars(); };
  const bGray = document.createElement('button');
  bGray.type = 'button'; bGray.className = 'pill' + (grayOn ? ' active' : ''); bGray.textContent = '◐ Grayscale';
  bGray.onclick = () => { grayOn = !grayOn; syncGray(); renderBars(); };
  const bScopes = document.createElement('button');
  bScopes.type = 'button'; bScopes.className = 'pill' + (scopesOn ? ' active' : ''); bScopes.textContent = '📊 DI Scopes';
  bScopes.onclick = () => { scopesOn = !scopesOn; document.getElementById('scopesBox').style.display = scopesOn ? 'block' : 'none'; renderBars(); };
  gTools.append(bSwap, bLoupe, bGray, bScopes);
  camBar.append(gCam, gTools);

  presetBar.innerHTML = '';
  const gPre = document.createElement('div');
  gPre.className = 'grp';
  gPre.innerHTML = '<span class="lbl">Quick Wipe</span>';
  const presets = [
    ['Nocturnal Raking vs R4', 'nocturnal-raking-hybrid'],
    ['Golden Terminator vs R4', 'golden-terminator'],
    ['Control vs R4', 'control-chiaroscuro'],
  ];
  for (const [label, anchor] of presets) {
    const b = document.createElement('button');
    b.type = 'button';
    const r4 = currentR4();
    const isAct = leftId === anchor && rightId === r4;
    b.className = 'pill preset' + (isAct ? ' active-b' : '');
    b.textContent = label;
    b.disabled = !DATA.assets[cam]?.[anchor] || !DATA.assets[cam]?.[r4];
    b.onclick = () => { leftId = anchor; rightId = currentR4(); renderAll(); };
    gPre.appendChild(b);
  }
  presetBar.appendChild(gPre);

  abBar.innerHTML = '';
  const makeSide = (title, isRight) => {
    const g = document.createElement('div');
    g.className = 'grp';
    g.innerHTML = '<span class="lbl">' + title + '</span>';
    for (const v of DATA.variants) {
      const avail = !!DATA.assets[cam][v.id];
      const b = document.createElement('button');
      b.type = 'button';
      const isAct = (isRight ? rightId : leftId) === v.id;
      b.className = 'pill' + (v.round === 4 ? ' r4' : '') + (v.isNegativeRef ? ' neg' : '') + (isAct ? (isRight ? ' active-b' : ' active') : '');
      b.textContent = v.short;
      b.disabled = !avail;
      b.onclick = () => { if (isRight) rightId = v.id; else leftId = v.id; renderAll(); };
      g.appendChild(b);
    }
    return g;
  };
  abBar.append(makeSide('Left (A)', false), makeSide('Right (B)', true));
}

function syncGray() {
  stage.classList.toggle('gray', grayOn);
  lbL.classList.toggle('gray', grayOn);
  lbR.classList.toggle('gray', grayOn);
  document.querySelectorAll('#grid img').forEach(el => el.classList.toggle('gray', grayOn));
}

function scopeSummary(id) {
  const k = id + '_' + cam;
  const s = DATA.scopesTelemetry[k];
  if (!s) return '';
  const parts = [
    'IRE p10=' + (s.ire_p10 ?? '—') + ' · p50=' + (s.ire_p50 ?? '—') + ' · p90=' + (s.ire_p90 ?? '—') + (s.ire_p99 != null ? ' · p99=' + s.ire_p99 : ''),
    'Toe RGB=' + (s.toe_rgb_ire ? s.toe_rgb_ire.join('/') : '—') + ' IRE',
  ];
  if (s.toe_drift_b_minus_r_ire != null) parts.push('Toe B−R=' + s.toe_drift_b_minus_r_ire + ' IRE');
  if (s.hi_drift_r_minus_b_ire != null) parts.push('Hi R−B=' + s.hi_drift_r_minus_b_ire + ' IRE');
  if (s.copper_line_err_deg != null) parts.push('Copper Δ=' + s.copper_line_err_deg + '°');
  if (s.split_tone_index != null) parts.push('Split=' + s.split_tone_index);
  if (s.pct_outside_75_box != null) parts.push('>75%=' + s.pct_outside_75_box + '%');
  parts.push('Clip=' + (s.pct_clip_gt96 ?? '—') + '%');
  if (s.lab) parts.push('Lab=(' + s.lab.L_mean + ', ' + s.lab.a_mean + ', ' + s.lab.b_mean + ')');
  return parts.join(' · ');
}

function renderAll() {
  renderBars();
  const vL = DATA.variants.find(v => v.id === leftId);
  const vR = DATA.variants.find(v => v.id === rightId);
  const srcL = DATA.assets[cam][leftId];
  const srcR = DATA.assets[cam][rightId];
  imgL.src = srcL; imgR.src = srcR;
  tagL.textContent = 'A · ' + vL.short;
  tagR.textContent = 'B · ' + vR.short;
  lbL.style.backgroundImage = 'url("' + srcL + '")';
  lbR.style.backgroundImage = 'url("' + srcR + '")';
  lbL.style.backgroundSize = '250%';
  lbR.style.backgroundSize = '250%';
  lbL.querySelector('span').textContent = '2.5× A · ' + vL.short;
  lbR.querySelector('span').textContent = '2.5× B · ' + vR.short;
  document.getElementById('descL').innerHTML = '<b>A · ' + vL.label + '</b><br>' + vL.line;
  document.getElementById('descR').innerHTML = '<b>B · ' + vR.label + '</b><br>' + vR.line;

  // DI Scopes for A and B
  const sg = document.getElementById('scopesGrid');
  sg.innerHTML = '';
  for (const [side, v] of [['A', vL], ['B', vR]]) {
    const ssrc = DATA.scopeAssets[cam]?.[v.id];
    if (!ssrc) continue;
    const div = document.createElement('div');
    div.className = 'scope-item';
    div.innerHTML = '<div class="scope-cap"><b style="color:' + (side === 'A' ? 'var(--amber)' : 'var(--blue)') + '">' + side + ' · ' + v.short + '</b>' + gateBadgeHtml(v.id) + ' — ' + scopeSummary(v.id) + '</div><img src="' + ssrc + '" alt="DI Scopes ' + v.short + '">';
    sg.appendChild(div);
  }
  document.getElementById('scopesBox').style.display = scopesOn && sg.children.length ? 'block' : 'none';

  // Metrics table (includes optional upgraded DI scope columns when present)
  const cm = DATA.metrics.cameras?.[cam] || {};
  const hasDI = DATA.variants.some(v => {
    const s = DATA.scopesTelemetry[v.id + '_' + cam];
    return s && (s.toe_drift_b_minus_r_ire != null || s.copper_line_err_deg != null || s.gates?.verdict);
  });
  const rows = DATA.variants.filter(v => !v.isNegativeRef && cm[v.id]).map(v => {
    const r = cm[v.id];
    const s = DATA.scopesTelemetry[v.id + '_' + cam];
    const extra = cam === 'Registry' ? (r.sign_contrast ?? '—') + '×' : (r.p90 ?? '—');
    const diCols = hasDI
      ? '<td class="num">' + (s?.toe_drift_b_minus_r_ire != null ? s.toe_drift_b_minus_r_ire : '—') + '</td>'
        + '<td class="num">' + (s?.copper_line_err_deg != null ? s.copper_line_err_deg + '°' : '—') + '</td>'
        + '<td class="num">' + (gateBadgeHtml(v.id) || '—') + '</td>'
      : '';
    return '<tr><td><b>' + v.label + '</b></td>'
      + '<td class="num">' + r.mean_luma + '</td>'
      + '<td class="num">' + r.p50 + '</td>'
      + '<td class="num">' + r.depth_ratio + '×</td>'
      + '<td class="num">' + (r.mean_sat * 100).toFixed(1) + '% / ' + (r.p90_sat * 100).toFixed(1) + '%</td>'
      + '<td class="num">' + (r.shadow_rgb ? r.shadow_rgb.join('/') : '—') + '</td>'
      + '<td class="num">' + extra + '</td>' + diCols + '</tr>';
  }).join('');
  const extraHead = cam === 'Registry' ? 'Sign Contrast' : 'p90 Luma';
  const diHead = hasDI ? '<th class="num">Toe B−R</th><th class="num">Copper Δ</th><th class="num">DI Gate</th>' : '';
  document.getElementById('metrics-wrap').innerHTML = rows
    ? '<table><thead><tr><th>Look (' + cam + ')</th><th class="num">Mean Luma</th><th class="num">Mid p50</th><th class="num">Depth p90/p10</th><th class="num">Sat mean/p90</th><th class="num">Shadow RGB</th><th class="num">' + extraHead + '</th>' + diHead + '</tr></thead><tbody>' + rows + '</tbody></table>'
    : '';

  // Grid (Round 4 first, then parents / Round 3 / refs)
  document.getElementById('grid-cam').textContent = cam;
  const grid = document.getElementById('grid');
  grid.innerHTML = '';
  const ordered = [...DATA.variants].sort((a, b) => ((b.round === 4 ? 1 : 0) - (a.round === 4 ? 1 : 0)));
  for (const v of ordered) {
    const src = DATA.assets[cam][v.id];
    if (!src) continue;
    const t = document.createElement('div');
    t.className = 'tile' + (v.round === 4 ? ' r4' : '');
    const rTag = v.round === 4 ? '<span class="rtag">R4</span>' : '';
    t.innerHTML = '<img src="' + src + '" alt="' + v.label + '"><div class="cap"><h3><span>' + v.label + rTag + gateBadgeHtml(v.id) + '</span></h3><p>' + v.line + '</p></div>';
    t.onclick = () => { rightId = v.id; renderAll(); window.scrollTo({ top: 0, behavior: 'smooth' }); };
    grid.appendChild(t);
  }
  syncGray();
}

const setPos = p => { pos = Math.max(0, Math.min(100, p)); stage.style.setProperty('--pos', pos.toFixed(2) + '%'); };
let dragging = false;
const moveAt = e => {
  const r = stage.getBoundingClientRect();
  const fx = Math.max(0, Math.min(1, (e.clientX - r.left) / r.width));
  const fy = Math.max(0, Math.min(1, (e.clientY - r.top) / r.height));
  if (dragging) setPos(fx * 100);
  if (loupeOn) {
    const bp = (fx * 100).toFixed(1) + '% ' + (fy * 100).toFixed(1) + '%';
    lbL.style.backgroundPosition = bp;
    lbR.style.backgroundPosition = bp;
  }
};
stage.addEventListener('pointerdown', e => { dragging = true; stage.setPointerCapture(e.pointerId); moveAt(e); });
stage.addEventListener('pointermove', moveAt);
stage.addEventListener('pointerup', () => { dragging = false; });

setPos(50);
renderAll();
</script>
</body>
</html>
`

fs.mkdirSync(OUT, { recursive: true })
const outHtml = path.join(OUT, 'index.html')
fs.writeFileSync(outHtml, html)
console.log('Wrote', outHtml)
