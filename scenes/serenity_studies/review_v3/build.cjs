#!/usr/bin/env node
// Generates the unified Baseline v3 + Cinema Adaptive/PBR Delta Review page:
//   ~/git/loft/out/serenity-studies/review-v3/index.html
// Also verifies that every referenced image, video, and audio asset exists on disk.
'use strict'
const fs = require('node:fs')
const path = require('node:path')
const os = require('node:os')

const ROOT = path.resolve(__dirname, '../../..')
const STUDIES = path.join(os.homedir(), 'git/loft/out/serenity-studies')
const OUT = path.join(STUDIES, 'review-v3')
fs.mkdirSync(OUT, { recursive: true })

function rel(absPath) {
  return path.relative(OUT, absPath).split(path.sep).join('/')
}
function mustExist(absPath, label) {
  if (!fs.existsSync(absPath)) {
    console.warn(`  [WARN missing ${label}]: ${absPath}`)
    return false
  }
  return true
}

const cinemaMetricsPath = path.join(STUDIES, 'cinema-upgrades/metrics.json')
const cinemaMetrics = fs.existsSync(cinemaMetricsPath)
  ? JSON.parse(fs.readFileSync(cinemaMetricsPath, 'utf8'))
  : { cameras: {} }

const shipMetricsPath = path.join(STUDIES, 'ship-look/metrics.json')
const shipMetrics = fs.existsSync(shipMetricsPath)
  ? JSON.parse(fs.readFileSync(shipMetricsPath, 'utf8'))
  : {}

// Copy/link v3 delta stills if generated under review-v3/stills
const V3_STILLS = path.join(OUT, 'stills')
fs.mkdirSync(V3_STILLS, { recursive: true })

const AUDIO_ROOT = path.join(os.homedir(), 'git/loft/out/audio-engine')

// Build asset map with existence verification
const asset = (p, label) => { mustExist(p, label); return rel(p) }
const optAsset = (p) => fs.existsSync(p) ? rel(p) : null

const cinemaDir = path.join(STUDIES, 'cinema-upgrades/frames')
const shipDir = path.join(STUDIES, 'ship-look/stills')
const baseStills = path.join(STUDIES, 'baseline/stills')
const engStills = path.join(STUDIES, 'engine/stills')
const engClips = path.join(STUDIES, 'engine/clips')
const insDir = path.join(STUDIES, 'inserts-round3')
const camClips = path.join(STUDIES, 'camera-round3/clips')

const CAMS = ['Neck', 'Cover', 'Registry', 'Flight']
const CINEMA_VARIANTS = [
  { id: 'v3-cinema-24spp',   label: 'Baseline (24 spp, 5b)',   short: '24 spp · 5b' },
  { id: 'adaptive-96spp-8b', label: 'Adaptive (16–96 spp, 8b)', short: 'Adaptive 96 · 8b', rec: true },
  { id: 'pbr-ms-ggx',        label: '+ Multi-Scatter GGX',      short: '+MS-GGX' },
  { id: 'pbr-iridescence',   label: '+ Thermal Iridescence',    short: '+Iridescence' },
  { id: 'pbr-clearcoat',     label: '+ Enamel Clearcoat',       short: '+Clearcoat' },
  { id: 'cinema-hero-all',   label: '★ All Combined Hero',      short: '★ Hero All', rec: true },
]

const cinemaAssets = {}
for (const c of CAMS) {
  cinemaAssets[c] = {}
  for (const v of CINEMA_VARIANTS) {
    cinemaAssets[c][v.id] = asset(path.join(cinemaDir, `${v.id}_${c}.png`), `cinema ${v.id} ${c}`)
  }
  cinemaAssets[c].heatmap = asset(path.join(cinemaDir, `adaptive-96spp-8b_heatmap_${c}.png`), `heatmap ${c}`)
}

const shipLookAssets = {}
for (const c of ['Neck', 'Registry', 'Flight']) {
  shipLookAssets[c] = {
    baseline: asset(path.join(shipDir, `baseline-${c}.png`), `ship-look baseline ${c}`),
    'sign-pocket': asset(path.join(shipDir, `sign-pocket-${c}.png`), `ship-look sign-pocket ${c}`),
    'aaa-chiaroscuro': asset(path.join(shipDir, `aaa-chiaroscuro-${c}.png`), `ship-look aaa ${c}`),
    'simple-new-light': asset(path.join(shipDir, `simple-new-light-${c}.png`), `ship-look simple ${c}`),
    'cinema-hero-all': cinemaAssets[c]['cinema-hero-all'],
  }
}

const v3Deltas = {
  embers2: {
    'v3-fizzle': asset(path.join(baseStills, 'v3-ab-2s-after-owner-snap.png'), 'v3 2s fizzle'),
    'v2-before': asset(path.join(baseStills, 'v3-ab-2s-before-v2.png'), 'v2 2s before'),
    'smolder-comet': optAsset(path.join(V3_STILLS, 'v3-2s-smolder-comet.png')),
    'ash-crust': optAsset(path.join(V3_STILLS, 'v3-2s-ash-crust.png')),
  },
  embers56: {
    'v3-fizzle': asset(path.join(baseStills, 'baseline-5.6.png'), 'v3 5.6s fizzle'),
    'smolder-comet': optAsset(path.join(V3_STILLS, 'v3-5.6s-smolder-comet.png')),
    'ash-crust': optAsset(path.join(V3_STILLS, 'v3-5.6s-ash-crust.png')),
  },
  jet14: {
    'final-tamed': asset(path.join(baseStills, 'v3-ab-14s-after-final-tamed.png'), 'v3 14s final-tamed'),
    'final': asset(path.join(baseStills, 'v3-ab-14s-before-final.png'), 'v3 14s final'),
    'original': optAsset(path.join(V3_STILLS, 'v3-14s-jet-original.png')),
  },
  jet136: {
    'final-tamed': asset(path.join(baseStills, 'v3-ab-13.6s-after-final-tamed.png'), 'v3 13.6s final-tamed'),
    'final': asset(path.join(baseStills, 'v3-ab-13.6s-before-final.png'), 'v3 13.6s final'),
  },
  sky16: {
    'starlight-v3': asset(path.join(baseStills, 'v3-ab-16s-after-starlight-v3.png'), 'v3 16s starlight-v3'),
    'starlight-rich': asset(path.join(baseStills, 'v3-ab-16s-before-starlight-rich.png'), 'v3 16s starlight-rich'),
    'original': optAsset(path.join(V3_STILLS, 'v3-16s-sky-original.png')),
  },
  engine: {
    't10.25': {
      today: asset(path.join(engStills, 'today-t10.25.webp'), 'engine today 10.25'),
      modest: asset(path.join(engStills, 'waist-modest+ring-ports+ring-leak-t10.25.webp'), 'engine modest 10.25'),
      bold: asset(path.join(engStills, 'waist-bold+ring-ports+ring-leak-t10.25.webp'), 'engine bold 10.25'),
    },
    side: {
      today: asset(path.join(engStills, 'today-side.webp'), 'engine today side'),
      modest: asset(path.join(engStills, 'waist-modest+ring-ports+ring-leak-side.webp'), 'engine modest side'),
      bold: asset(path.join(engStills, 'waist-bold+ring-ports+ring-leak-side.webp'), 'engine bold side'),
    },
    'ring-close': {
      today: asset(path.join(engStills, 'today-ring-close.webp'), 'engine today ring-close'),
      modest: asset(path.join(engStills, 'waist-modest+ring-ports+ring-leak-ring-close.webp'), 'engine modest ring-close'),
      bold: asset(path.join(engStills, 'waist-bold+ring-ports+ring-leak-ring-close.webp'), 'engine bold ring-close'),
    },
  },
  videos: {
    feed: asset(path.join(insDir, 'feed.mp4'), 'feed.mp4'),
    sign: asset(path.join(insDir, 'sign.mp4'), 'sign.mp4'),
    ventWhole: asset(path.join(engClips, 'vent-ring-whole.mp4'), 'vent-ring-whole.mp4'),
    ventClose: asset(path.join(engClips, 'vent-ring-close.mp4'), 'vent-ring-close.mp4'),
    openHalf: asset(path.join(camClips, 'open-half.mp4'), 'open-half.mp4'),
    openWide: asset(path.join(camClips, 'open-wide.mp4'), 'open-wide.mp4'),
    openLittle: asset(path.join(camClips, 'open-little.mp4'), 'open-little.mp4'),
    v2Scored: optAsset(path.join(STUDIES, 'baseline/clips/baseline-v2-scored.mp4')),
  },
  cockpit: {
    wide: asset(path.join(insDir, 'decide/setblock-wide.webp'), 'cockpit wide'),
    tall: asset(path.join(insDir, 'decide/setblock-tall.webp'), 'cockpit tall'),
    realB: asset(path.join(insDir, 'decide/realcabin-cockpit-b.webp'), 'cockpit real-b'),
    sign2: asset(path.join(insDir, 'decide/sign-2.webp'), 'sign-2'),
  },
  audio: {
    alienBoth: asset(path.join(AUDIO_ROOT, 'alien/both-crystal.wav'), 'alien both'),
    alienHandover: asset(path.join(AUDIO_ROOT, 'alien/handover-crystal.wav'), 'alien handover'),
    alienBloom: asset(path.join(AUDIO_ROOT, 'alien/bloom-crystal.wav'), 'alien bloom'),
    alienBreath: asset(path.join(AUDIO_ROOT, 'alien/breath-crystal-filmbed.wav'), 'alien breath'),
    roarM6: asset(path.join(AUDIO_ROOT, 'r3-pair-m6.wav'), 'roar m6'),
    roarM3: asset(path.join(AUDIO_ROOT, 'r3-pair-m3.wav'), 'roar m3'),
    roarRef: asset(path.join(AUDIO_ROOT, 'roar-0.wav'), 'roar 0'),
    doorAperture: asset(path.join(AUDIO_ROOT, 'r3-gpu-crystal-aperture-film.wav'), 'door aperture'),
    doorFirm: asset(path.join(AUDIO_ROOT, 'r3-gpu-crystal-firm-film.wav'), 'door firm'),
    doorSoft: asset(path.join(AUDIO_ROOT, 'r3-gpu-crystal-soft.wav'), 'door soft'),
    doorOpen: asset(path.join(AUDIO_ROOT, 'r3-gpu-crystal-open-film.wav'), 'door open'),
  },
}

const DATA = {
  generatedAt: new Date().toISOString(),
  cinemaVariants: CINEMA_VARIANTS,
  cameras: CAMS,
  cinemaAssets,
  cinemaMetrics,
  shipLookAssets,
  shipMetrics,
  v3Deltas,
}

const html = `<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>Serenity — Baseline v3 &amp; Cinema Path-Tracer Delta Review</title>
<style>
:root{
  --bg:#090b0f; --panel:#11141c; --panel2:#161b26; --line:#242c3d;
  --text:#e8ecf4; --mute:#94a1b8; --amber:#f2b66d; --amber-bg:#2d2113;
  --blue:#6ec2ff; --green:#6ee7a8; --green-bg:#11291d; --red:#f58282;
}
*{box-sizing:border-box}
html{scroll-behavior:smooth}
body{margin:0;background:var(--bg);color:var(--text);font:15px/1.5 system-ui,-apple-system,"Helvetica Neue",sans-serif;padding-bottom:92px}
a{color:var(--blue);text-decoration:none}
a:hover{text-decoration:underline}
button,select,input,textarea{font:inherit;color:inherit}

header.hero{
  background:linear-gradient(180deg,#131926 0%,#0b0e14 100%);
  border-bottom:1px solid var(--line);padding:24px 28px 20px;
}
.hero-inner,.wrap{max-width:1380px;margin:0 auto}
.hero-top{display:flex;justify-content:space-between;align-items:flex-start;gap:16px;flex-wrap:wrap}
.hero h1{margin:0 0 6px;font-size:26px;letter-spacing:-.01em}
.hero p{margin:0;color:var(--mute);max-width:820px}
.nav-pills{display:flex;flex-wrap:wrap;gap:8px;margin-top:14px}
.nav-pill{padding:6px 12px;border-radius:999px;border:1px solid var(--line);background:var(--panel);color:var(--text);font-size:13px;font-weight:500}
.nav-pill:hover{border-color:var(--amber);text-decoration:none}
.nav-pill.ext{border-color:#3a4a68;color:var(--amber)}

.wrap{padding:22px 28px}
section.block{background:var(--panel);border:1px solid var(--line);border-radius:12px;padding:22px 24px;margin-bottom:24px}
.sec-head{display:flex;justify-content:space-between;align-items:flex-start;gap:16px;flex-wrap:wrap;margin-bottom:14px;padding-bottom:12px;border-bottom:1px solid var(--line)}
.sec-head h2{margin:0;font-size:20px;display:flex;align-items:center;gap:10px}
.sec-num{display:inline-flex;align-items:center;justify-content:center;width:28px;height:28px;border-radius:7px;background:var(--amber-bg);border:1px solid #6b4e2b;color:var(--amber);font:700 13px ui-monospace,Menlo,monospace}
.sec-sub{margin:4px 0 0;color:var(--mute);font-size:14px;max-width:860px}

.badge{display:inline-block;padding:2px 8px;border-radius:999px;font-size:12px;font-weight:600;border:1px solid transparent}
.b-rec{background:var(--amber-bg);color:var(--amber);border-color:#6b4e2b}
.b-ok{background:var(--green-bg);color:var(--green);border-color:#265b41}
.b-wait{background:#1d2433;color:var(--blue);border-color:#324466}

/* Controls bar inside comparison widgets */
.ctrl-row{display:flex;flex-wrap:wrap;gap:10px;align-items:center;margin:10px 0 12px}
.ctrl-group{display:flex;flex-wrap:wrap;align-items:center;gap:6px;background:var(--panel2);padding:5px 8px;border-radius:8px;border:1px solid var(--line)}
.ctrl-lbl{font-size:11.5px;text-transform:uppercase;letter-spacing:.07em;color:var(--mute);padding:0 4px}
.pill{padding:5px 11px;border-radius:6px;border:1px solid #2e384d;background:#131722;color:var(--text);cursor:pointer;font-size:13px;transition:.12s}
.pill:hover{border-color:#6d7f9e}
.pill.active{background:var(--amber-bg);border-color:var(--amber);color:#ffdba8;font-weight:600}
.pill.active-b{background:#122536;border-color:var(--blue);color:#bfe5ff;font-weight:600}

/* Split-curtain interactive viewer */
.split-wrap{position:relative;width:100%;aspect-ratio:1200/520;background:#040507;border-radius:9px;overflow:hidden;border:1px solid var(--line);user-select:none;touch-action:none;cursor:ew-resize}
.split-wrap img{position:absolute;inset:0;width:100%;height:100%;object-fit:contain;pointer-events:none;display:block}
.split-wrap .img-right{clip-path:inset(0 0 0 var(--pos,50%))}
.split-line{position:absolute;top:0;bottom:0;left:var(--pos,50%);width:2px;background:var(--amber);box-shadow:0 0 12px #000;pointer-events:none}
.split-knob{position:absolute;top:50%;left:var(--pos,50%);transform:translate(-50%,-50%);width:34px;height:34px;border-radius:50%;background:#151922e8;border:2px solid var(--amber);color:var(--amber);display:flex;align-items:center;justify-content:center;font-weight:700;font-size:13px;pointer-events:none;box-shadow:0 2px 10px #000}
.split-tag{position:absolute;top:10px;padding:4px 10px;border-radius:6px;background:#0a0d13d9;border:1px solid #303a4f;font:600 12.5px ui-monospace,Menlo,monospace;pointer-events:none}
.split-tag.left{left:12px;color:#ffdba8;border-color:#6b4e2b}
.split-tag.right{right:12px;color:#bfe5ff;border-color:#2e5578}

/* Dual synced loupe */
.loupe-row{display:none;grid-template-columns:1fr 1fr;gap:12px;margin-top:10px}
.loupe-row.on{display:grid}
.loupe-box{position:relative;height:210px;border-radius:8px;overflow:hidden;border:1px solid var(--line);background:#050608;background-repeat:no-repeat}
.loupe-box span{position:absolute;left:10px;top:8px;padding:3px 8px;border-radius:5px;background:#0a0d13d9;font:600 12px ui-monospace,Menlo,monospace;border:1px solid var(--line)}

/* Metrics strip & tables */
.metrics{display:grid;grid-template-columns:repeat(auto-fit,minmax(160px,1fr));gap:10px;margin:12px 0}
.mcard{background:var(--panel2);border:1px solid var(--line);border-radius:8px;padding:10px 12px}
.mcard .mk{font-size:11px;text-transform:uppercase;letter-spacing:.06em;color:var(--mute)}
.mcard .mv{font:700 18px ui-monospace,Menlo,monospace;margin-top:2px;color:var(--text)}
.mcard .ms{font-size:12px;color:var(--mute);margin-top:2px}
table.tbl{width:100%;border-collapse:collapse;font-size:13px;margin:10px 0}
table.tbl th,table.tbl td{padding:7px 10px;border-bottom:1px solid var(--line);text-align:left}
table.tbl th{color:var(--mute);font-size:11.5px;text-transform:uppercase;letter-spacing:.05em}
table.tbl td.num,table.tbl th.num{text-align:right;font-family:ui-monospace,Menlo,monospace}

/* Media grids */
.grid-2{display:grid;grid-template-columns:repeat(auto-fit,minmax(360px,1fr));gap:14px;margin-top:12px}
.grid-3{display:grid;grid-template-columns:repeat(auto-fit,minmax(280px,1fr));gap:14px;margin-top:12px}
.mitem{background:var(--panel2);border:1px solid var(--line);border-radius:9px;padding:12px}
.mitem h3{margin:0 0 6px;font-size:15px;display:flex;justify-content:space-between;align-items:center;gap:8px}
.mitem p{margin:0 0 8px;font-size:13px;color:var(--mute)}
.mitem video,.mitem img.static{width:100%;border-radius:6px;border:1px solid var(--line);background:#000;display:block}
.mitem audio{width:100%;margin-top:6px;height:36px}

/* Vote box */
.vote-box{margin-top:16px;padding:12px 14px;background:#0e121a;border:1px solid #2b354b;border-radius:9px;display:flex;flex-wrap:wrap;gap:12px;align-items:center;justify-content:space-between}
.vote-box label{font-weight:600;font-size:13.5px;color:var(--amber)}
.vote-box select{min-width:290px;max-width:100%;padding:7px 10px;border-radius:7px;border:1px solid #3a4661;background:#151b27;color:var(--text);font-size:13.5px}
.vote-box select.locked{border-color:var(--green);background:#10221a;color:#d6fce6}
.vote-checks{display:flex;flex-wrap:wrap;gap:12px;align-items:center}
.vote-checks label{display:inline-flex;align-items:center;gap:6px;color:var(--text);font-weight:500;cursor:pointer;padding:4px 9px;border-radius:6px;background:var(--panel2);border:1px solid var(--line)}
.vote-checks input{accent-color:var(--amber)}

/* Sticky decision footer */
.sticky-bar{
  position:fixed;left:0;right:0;bottom:0;z-index:50;
  background:#0c1018f5;backdrop-filter:blur(10px);
  border-top:1px solid #2d3850;padding:12px 24px;
}
.sticky-inner{max-width:1380px;margin:0 auto;display:flex;align-items:center;justify-content:space-between;gap:12px;flex-wrap:wrap}
.sticky-btn{padding:8px 14px;border-radius:7px;border:1px solid #394662;background:#171e2d;color:var(--text);cursor:pointer;font-size:13.5px;font-weight:600}
.sticky-btn:hover{border-color:var(--amber)}
.sticky-btn.primary{background:var(--amber);color:#141008;border-color:var(--amber)}
.sticky-btn.primary:hover{filter:brightness(1.06)}
#drawer{display:none;max-width:1380px;margin:10px auto 0}
#drawer.open{display:block}
#drawer textarea{width:100%;height:190px;padding:10px;border-radius:8px;border:1px solid var(--line);background:#080a0f;color:#d7deec;font:12.5px/1.45 ui-monospace,Menlo,monospace}
</style>
</head>
<body>

<header class="hero">
  <div class="hero-inner">
    <div class="hero-top">
      <div>
        <h1>Serenity — Baseline v3 &amp; Cinema Path-Tracer Delta Review</h1>
        <p>Every remaining decision and every new Cinema raytracer / PBR upgrade rendered directly as an A/B edit on top of our latest Baseline v3 &amp; AAA Chiaroscuro Cinema rig. Drag any split-curtain divider, toggle 2.5× loupe zoom, audition audio inline, and lock your final-bake spec below.</p>
      </div>
      <div style="text-align:right">
        <span class="badge b-ok" id="top-progress">0 / 12 locked</span>
        <div style="font-size:12px;color:var(--mute);margin-top:4px" id="top-save">Auto-saved in browser</div>
      </div>
    </div>
    <nav class="nav-pills">
      <a class="nav-pill" href="#sec-raytracer">1. Adaptive Path Tracer</a>
      <a class="nav-pill" href="#sec-pbr">2. Cinema PBR &amp; Lighting</a>
      <a class="nav-pill" href="#sec-v3">3. Baseline v3 Film Deltas</a>
      <a class="nav-pill" href="#sec-engine">4. Engine Ring &amp; Inserts</a>
      <a class="nav-pill" href="#sec-cockpit">5. Cockpit Set Framing</a>
      <a class="nav-pill" href="#sec-audio">6. Audio Audition</a>
      <a class="nav-pill ext" href="../lab/index.html">★ Firefly Hyperparameter Lab</a>
      <a class="nav-pill ext" href="../today.html">Legacy Hub (today.html)</a>
    </nav>
  </div>
</header>

<main class="wrap">

<!-- ==================== 1. ADAPTIVE CONFIDENCE PATH TRACER ==================== -->
<section class="block" id="sec-raytracer">
  <div class="sec-head">
    <div>
      <h2><span class="sec-num">01</span>Cinema Path Tracer: Adaptive Confidence Sampling &amp; 8 Bounces</h2>
      <p class="sec-sub">Compares fixed <b>24 spp / 5 bounces</b> against <b>variance-guided adaptive confidence sampling (16–96 spp, tol 0.015, 8 bounces)</b> + relaxed À-Trous denoiser on converged high-SPP metal. Toggle the <b>Sample Heatmap</b> to see sky/calm panels stop at 16 spp while rivets, grilles, and crevices get the full 96 spp.</p>
    </div>
    <span class="badge b-rec">0 LOC in crates/ · Live Measured</span>
  </div>
  <div id="cmp-raytracer"></div>
  <div id="raytracer-metrics" class="metrics"></div>
  <div class="vote-box">
    <label for="v-raytracer">Vote — Final 4K Cinema Sampling Strategy:</label>
    <select id="v-raytracer" data-vote="Raytracer Sampling" data-rec="Adaptive Confidence 24–160 spp, 8 bounces, tol 0.012 (Hero 4K)">
      <option value="">— Undecided —</option>
      <option value="Adaptive Confidence 24–160 spp, 8 bounces, tol 0.012 (Hero 4K)">★ Adaptive Confidence 24–160 spp · 8 bounces · tol 0.012 (Recommended 4K)</option>
      <option value="Adaptive Confidence 16–96 spp, 8 bounces, tol 0.015 (Faster 4K)">Adaptive Confidence 16–96 spp · 8 bounces · tol 0.015 (Faster 4K)</option>
      <option value="Fixed 128 spp, 8 bounces (No early stop)">Fixed 128 spp · 8 bounces (Max uniformity, ~2.2× slower)</option>
      <option value="Fixed 64 spp, 8 bounces">Fixed 64 spp · 8 bounces</option>
      <option value="Fixed 24 spp, 5 bounces (Current)">Keep current fixed 24 spp · 5 bounces</option>
    </select>
  </div>
</section>

<!-- ==================== 2. CINEMA PBR & SHIP LIGHTING ==================== -->
<section class="block" id="sec-pbr">
  <div class="sec-head">
    <div>
      <h2><span class="sec-num">02</span>Cinema PBR Upgrades &amp; Ship Chiaroscuro (Edits on Top of Adaptive 96 spp / 8b)</h2>
      <p class="sec-sub">Each PBR upgrade is isolated cleanly on top of <b>AAA Chiaroscuro + Adaptive 96 spp / 8b</b>: <b>Multi-Scattering GGX</b> (restores grazing energy on rough brushed steel &amp; brass), <b>Thermal Oxide Iridescence</b> (physical Airy thin-film temper sheen on blued steel/pods/collar), <b>Dual-Lobe Clearcoat</b> (dielectric varnish on enamel &amp; lettering), and <b>All Combined Hero</b>.</p>
    </div>
    <span class="badge b-rec">4 Cameras × 6 Variants</span>
  </div>
  <div id="cmp-pbr"></div>
  <div id="pbr-table"></div>

  <details style="margin-top:16px">
    <summary style="cursor:pointer;color:var(--amber);font-weight:600;padding:6px 0">Compare against earlier Stock Cinema &amp; Simple Finish (ship_look lighting study) ▾</summary>
    <div id="cmp-shiplook" style="margin-top:10px"></div>
  </details>

  <div class="vote-box">
    <div style="display:flex;flex-direction:column;gap:10px;width:100%">
      <div style="display:flex;flex-wrap:wrap;gap:12px;align-items:center;justify-content:space-between">
        <label for="v-lighting">Vote — Ship Lighting Rig:</label>
        <select id="v-lighting" data-vote="Cinema Ship Lighting" data-rec="aaa-chiaroscuro">
          <option value="">— Undecided —</option>
          <option value="aaa-chiaroscuro">★ aaa-chiaroscuro (Neck 27.6×, Sign 1.80×)</option>
          <option value="simple-new-light">simple-new-light (quieter micro-wear + chiaroscuro)</option>
          <option value="sign-pocket">sign-pocket (softer shadow fill, Neck 15.5×)</option>
          <option value="baseline">Keep stock Cinema lighting</option>
        </select>
      </div>
      <div style="display:flex;flex-wrap:wrap;gap:12px;align-items:center;justify-content:space-between">
        <label for="v-pbr">Vote — Cinema PBR Shader Stack:</label>
        <select id="v-pbr" data-vote="Cinema PBR Stack" data-rec="All Combined (MS-GGX + Thermal Iridescence + Enamel Clearcoat)">
          <option value="">— Undecided —</option>
          <option value="All Combined (MS-GGX + Thermal Iridescence + Enamel Clearcoat)">★ All Combined (MS-GGX + Thermal Iridescence + Enamel Clearcoat)</option>
          <option value="MS-GGX + Enamel Clearcoat (no iridescence)">MS-GGX + Enamel Clearcoat (skip iridescence)</option>
          <option value="MS-GGX only">Multi-Scattering GGX only</option>
          <option value="Clearcoat only">Dual-Lobe Clearcoat only</option>
          <option value="Stock single-scatter GGX">Keep stock single-scatter GGX</option>
        </select>
      </div>
    </div>
  </div>
</section>

<!-- ==================== 3. BASELINE V3 FILM DELTAS ==================== -->
<section class="block" id="sec-v3">
  <div class="sec-head">
    <div>
      <h2><span class="sec-num">03</span>Baseline v3 Film Edits (Fireflies, Boost Jet, End Sky &amp; Opening Camera)</h2>
      <p class="sec-sub">Every edit rendered directly on top of Baseline v3 (<code>rim</code> spread, <code>original</code> timing, <code>owner-snap</code> curve, <code>moonlit-clean</code> planet). Need to tweak firefly curve or timing live? Open the wrapped-up <a href="../lab/index.html"><b>Firefly Hyperparameter Lab →</b></a></p>
    </div>
    <span class="badge b-ok">Spread &amp; Planet Settled</span>
  </div>

  <h3 style="margin:8px 0 4px;color:var(--amber)">3A. Fireflies on v3 (2.0 s &amp; 5.6 s) — owner-snap + fizzle vs smolder looks</h3>
  <div id="cmp-embers"></div>
  <div class="vote-box">
    <label for="v-embers">Vote — Firefly Recipe &amp; Look:</label>
    <select id="v-embers" data-vote="Firefly Recipe & Look" data-rec="owner-snap + fizzle (v3)">
      <option value="">— Undecided —</option>
      <option value="owner-snap + fizzle (v3)">★ owner-snap (5/20/47/155 ms) + fizzle (Current v3)</option>
      <option value="owner-snap + smolder-comet">owner-snap + smolder-comet</option>
      <option value="owner-snap + ash-crust">owner-snap + ash-crust</option>
      <option value="Custom from Firefly Lab (see notes)">Custom tune from Firefly Lab (paste in notes)</option>
    </select>
  </div>

  <h3 style="margin:22px 0 4px;color:var(--amber)">3B. Boost Jet on v3 (14.0 s &amp; 13.6 s) — final-tamed vs untamed X-flare</h3>
  <div id="cmp-jet"></div>
  <div class="vote-box">
    <label for="v-jet">Vote — Boost Jet (13–15 s):</label>
    <select id="v-jet" data-vote="Boost Jet" data-rec="final-tamed (v3)">
      <option value="">— Undecided —</option>
      <option value="final-tamed (v3)">★ final-tamed (v3: -38% lower-left glare, 3.6× less blowout, exact onset)</option>
      <option value="final (untamed)">final (keep broader near-lens flare)</option>
      <option value="original">Keep original straight jet</option>
    </select>
  </div>

  <h3 style="margin:22px 0 4px;color:var(--amber)">3C. End Sky on v3 (16.0 s) — starlight-v3 vs starlight-rich vs original</h3>
  <div id="cmp-sky"></div>
  <div class="vote-box">
    <label for="v-sky">Vote — End Sky (14.5–18 s):</label>
    <select id="v-sky" data-vote="End Sky" data-rec="starlight-v3 (v3)">
      <option value="">— Undecided —</option>
      <option value="starlight-v3 (v3)">★ starlight-v3 (+57% dust-rift contrast, 2.46× richer clouds, fog-free)</option>
      <option value="starlight-rich">starlight-rich (softer wash)</option>
      <option value="original">Keep original end sky</option>
    </select>
  </div>

  <h3 style="margin:22px 0 4px;color:var(--amber)">3D. Opening Camera &amp; Side-View Clips (Camera Round 3)</h3>
  <div class="grid-3" id="cam-videos"></div>
  <div class="vote-box">
    <label for="v-camera">Vote — Opening &amp; Side Camera:</label>
    <select id="v-camera" data-vote="Camera & Side View" data-rec="Keep original opening + insert open-half at 8–10 s">
      <option value="">— Undecided —</option>
      <option value="Keep original opening + insert open-half at 8–10 s">★ Keep original throat opening + insert open-half at 8–10 s</option>
      <option value="Keep original opening only (no side insert)">Keep original opening only (drop side insert)</option>
      <option value="Replace opening with open-half (beside, arms 0.45)">Replace opening with open-half (beside, arms 0.45)</option>
      <option value="Replace opening with open-wide (beside, arms 0.75)">Replace opening with open-wide (beside, arms 0.75)</option>
      <option value="Use capped pullback (<=16 px/frame)">Use capped pullback (&le;16 px/frame)</option>
    </select>
  </div>
</section>

<!-- ==================== 4. ENGINE RING & INSERTS ==================== -->
<section class="block" id="sec-engine">
  <div class="sec-head">
    <div>
      <h2><span class="sec-num">04</span>Engine Ring (Marker-5 Waist) &amp; Exterior Inserts</h2>
      <p class="sec-sub">Compare the Marker-5 coupling-ring waist edits directly against today’s engine at <code>10.25 s</code>, <code>side</code>, and <code>ring-close</code>, and watch the fixed dark-collar <code>feed.mp4</code>, <code>sign.mp4</code>, and tuned <code>ringvent</code> clips inline.</p>
    </div>
    <span class="badge b-ok">All Clips Rendered</span>
  </div>
  <div id="cmp-engine"></div>
  <div class="grid-2" id="insert-videos"></div>
  <div class="vote-box">
    <div style="display:flex;flex-direction:column;gap:10px;width:100%">
      <div style="display:flex;flex-wrap:wrap;gap:12px;align-items:center;justify-content:space-between">
        <label for="v-engine">Vote — Engine Shape &amp; Ringvent:</label>
        <select id="v-engine" data-vote="Engine Shape & Ringvent" data-rec="waist-bold+ring-ports+ring-leak + cut vent-ring-whole">
          <option value="">— Undecided —</option>
          <option value="waist-bold+ring-ports+ring-leak + cut vent-ring-whole">★ waist-bold + ring-ports + ring-leak + include vent-ring-whole</option>
          <option value="waist-bold+ring-ports+ring-leak (no vent insert)">waist-bold + ring-ports (no vent insert)</option>
          <option value="waist-modest+ring-ports+ring-leak + cut vent-ring-whole">waist-modest + ring-ports + ring-leak + include vent-ring-whole</option>
          <option value="Keep original engine shape (today)">Keep original engine shape (today)</option>
        </select>
      </div>
      <div style="display:flex;flex-wrap:wrap;gap:12px;align-items:center;justify-content:space-between">
        <label for="v-inserts">Vote — Exterior Inserts (Feed Tube &amp; Sign):</label>
        <select id="v-inserts" data-vote="Exterior Inserts" data-rec="Include fixed feed.mp4 + sign-2 (sign.mp4)">
          <option value="">— Undecided —</option>
          <option value="Include fixed feed.mp4 + sign-2 (sign.mp4)">★ Include fixed dark-collar feed.mp4 + R3 sign-2 (sign.mp4)</option>
          <option value="Include sign-2 only (drop feed tube)">Include R3 sign-2 only (drop feed tube)</option>
          <option value="Include feed.mp4 only (keep R2 sign)">Include feed.mp4 + keep R2 sign</option>
          <option value="No exterior inserts">No exterior inserts</option>
        </select>
      </div>
    </div>
  </div>
</section>

<!-- ==================== 5. COCKPIT SET FRAMING ==================== -->
<section class="block" id="sec-cockpit">
  <div class="sec-head">
    <div>
      <h2><span class="sec-num">05</span>Cockpit Insert Framing (Only Unbuilt Art Piece Left)</h2>
      <p class="sec-sub">Pick <b>wide</b> vs <b>tall</b> separate interior set + shoulder angle so we can dress materials/lighting, rebuild the throttle large &amp; lit, and render the clip — or choose <b>Keep Round 2 cockpit</b> / <b>Skip cockpit</b> to go straight to the final bake.</p>
    </div>
    <span class="badge b-wait">Clay Blocked · 55–61% Glass</span>
  </div>
  <div class="grid-2" id="cockpit-grid"></div>
  <div class="vote-box">
    <label for="v-cockpit">Vote — Cockpit Insert:</label>
    <select id="v-cockpit" data-vote="Cockpit Shot" data-rec="Build separate interior set (wide) + large lit throttle">
      <option value="">— Undecided —</option>
      <option value="Build separate interior set (wide) + large lit throttle">★ Build separate interior set (WIDE) + large lit throttle</option>
      <option value="Build separate interior set (tall) + large lit throttle">Build separate interior set (TALL) + large lit throttle</option>
      <option value="Keep Round 2 cockpit (go straight to final bake)">Keep Round 2 cockpit (skip new set, faster to final bake)</option>
      <option value="Drop cockpit insert">Drop cockpit insert</option>
    </select>
  </div>
</section>

<!-- ==================== 6. AUDIO AUDITION ==================== -->
<section class="block" id="sec-audio">
  <div class="sec-head">
    <div>
      <h2><span class="sec-num">06</span>Audio Direction — Instant Inline Audition</h2>
      <p class="sec-sub">All stems baked through the real GPU physical audio engine (<code>crystal</code> 6-pair shell passes all crest checks; trapped-bulb <code>door_gate</code> keeps <code>&lt;120 Hz</code> throat diffraction ungated). Listen directly below and lock voice + exit door.</p>
    </div>
    <span class="badge b-ok">GPU Baked · 0 Clicks</span>
  </div>
  <h3 style="margin:6px 0 4px;color:var(--amber)">6A. Opening Engine Voice (Alien R3 Horn+Beat vs Fire Roar)</h3>
  <div class="grid-3" id="audio-voice"></div>
  <div class="vote-box">
    <label for="v-voice">Vote — Opening Engine Voice:</label>
    <select id="v-voice" data-vote="Opening Engine Voice" data-rec="Alien R3: 1. Both (Horn + Beat on crystal)">
      <option value="">— Undecided —</option>
      <option value="Alien R3: 1. Both (Horn + Beat on crystal)">★ Alien R3: 1. Both (Horn + Beat on crystal)</option>
      <option value="Alien R3: 2. Hand-over (Horn ducks under Beat)">Alien R3: 2. Hand-over (Horn ducks under Beat)</option>
      <option value="Alien R2: Bloom on crystal">Alien R2: Bloom on crystal</option>
      <option value="Alien R2: Breath on crystal filmbed">Alien R2: Breath on crystal filmbed</option>
      <option value="Fire Roar R3: pair m6">Fire Roar R3: Roar 0+1 pair m6</option>
      <option value="Fire Roar R3: pair m3">Fire Roar R3: Roar 0+1 pair m3</option>
      <option value="Fire Roar: reference roar-0">Fire Roar: reference roar-0</option>
    </select>
  </div>

  <h3 style="margin:20px 0 4px;color:var(--amber)">6B. Trapped-Bulb Exit Door (GPU <code>listen(..., gate)</code> on crystal)</h3>
  <div class="grid-2" id="audio-door"></div>
  <div class="vote-box">
    <label for="v-door">Vote — Trapped-Bulb Door:</label>
    <select id="v-door" data-vote="Trapped-Bulb Door" data-rec="aperture (gradual 3.8–5.4 s, crystal)">
      <option value="">— Undecided —</option>
      <option value="aperture (gradual 3.8–5.4 s, crystal)">★ aperture (gradual 3.8–5.4 s, crystal)</option>
      <option value="firm (closes 4.75–4.93 s, -37.2 dB, crystal)">firm (snappy close 4.75–4.93 s, -37.2 dB)</option>
      <option value="soft (closes 5.46–5.81 s, crystal)">soft (gentle close 5.46–5.81 s)</option>
      <option value="open (no door gate)">open (no door gate)</option>
    </select>
  </div>
</section>

</main>

<!-- Sticky Decision Bar -->
<div class="sticky-bar">
  <div class="sticky-inner">
    <div style="display:flex;align-items:center;gap:10px;min-width:0;flex:1">
      <span class="badge b-ok" id="bot-progress">0 / 12 locked</span>
      <input id="extra-notes" type="text" placeholder="Optional notes (e.g. specific cockpit angle, tweak clearcoat strength, shutter blur yes/no…)" style="flex:1;min-width:200px;padding:7px 10px;border-radius:7px;border:1px solid var(--line);background:#141923;font-size:13.5px">
    </div>
    <div style="display:flex;gap:8px;flex-wrap:wrap">
      <button class="sticky-btn" id="btn-rec" type="button">Fill Recommended ★</button>
      <button class="sticky-btn" id="btn-toggle" type="button">Preview Spec</button>
      <button class="sticky-btn primary" id="btn-copy" type="button">Copy Final Bake Spec</button>
      <button class="sticky-btn" id="btn-reset" type="button">Reset</button>
    </div>
  </div>
  <div id="drawer"><textarea id="spec-text" readonly></textarea></div>
</div>

<script>
const DATA = ${JSON.stringify(DATA)};
'use strict';

// ---- Reusable Split-Curtain + Synced 2.5x Loupe Widget ----
function mountSplit(containerId, cfg) {
  const host = document.getElementById(containerId);
  let camIdx = 0;
  let leftKey = cfg.defaultLeft;
  let rightKey = cfg.defaultRight;
  let pos = 50;
  let loupeOn = false;

  const camBar = cfg.cameras && cfg.cameras.length > 1 ? (() => {
    const g = document.createElement('div');
    g.className = 'ctrl-group';
    g.innerHTML = '<span class="ctrl-lbl">View</span>';
    cfg.cameras.forEach((c, idx) => {
      const b = document.createElement('button');
      b.type = 'button';
      b.className = 'pill' + (idx === 0 ? ' active' : '');
      b.textContent = c.label || c;
      b.onclick = () => {
        camIdx = idx;
        g.querySelectorAll('.pill').forEach((x, i) => x.classList.toggle('active', i === idx));
        render();
      };
      g.appendChild(b);
    });
    return g;
  })() : null;

  const row = document.createElement('div');
  row.className = 'ctrl-row';
  if (camBar) row.appendChild(camBar);

  const gL = document.createElement('div');
  gL.className = 'ctrl-group';
  gL.innerHTML = '<span class="ctrl-lbl">Left (A)</span>';
  const gR = document.createElement('div');
  gR.className = 'ctrl-group';
  gR.innerHTML = '<span class="ctrl-lbl">Right (B)</span>';

  const makeBtns = (grp, isRight) => {
    cfg.options.forEach(opt => {
      const b = document.createElement('button');
      b.type = 'button';
      b.className = 'pill';
      b.dataset.key = opt.key;
      b.textContent = opt.label;
      b.onclick = () => {
        if (isRight) rightKey = opt.key; else leftKey = opt.key;
        render();
      };
      grp.appendChild(b);
    });
  };
  makeBtns(gL, false);
  makeBtns(gR, true);
  row.appendChild(gL);
  row.appendChild(gR);

  const gTools = document.createElement('div');
  gTools.className = 'ctrl-group';
  const bSwap = document.createElement('button');
  bSwap.type = 'button'; bSwap.className = 'pill'; bSwap.textContent = '⇄ Swap A/B';
  bSwap.onclick = () => { [leftKey, rightKey] = [rightKey, leftKey]; render(); };
  const bLoupe = document.createElement('button');
  bLoupe.type = 'button'; bLoupe.className = 'pill'; bLoupe.textContent = '🔍 2.5× Loupe';
  bLoupe.onclick = () => {
    loupeOn = !loupeOn;
    bLoupe.classList.toggle('active', loupeOn);
    loupeRow.classList.toggle('on', loupeOn);
  };
  gTools.append(bSwap, bLoupe);
  row.appendChild(gTools);

  const stage = document.createElement('div');
  stage.className = 'split-wrap';
  const imgL = document.createElement('img');
  const imgR = document.createElement('img');
  imgR.className = 'img-right';
  const line = document.createElement('div'); line.className = 'split-line';
  const knob = document.createElement('div'); knob.className = 'split-knob'; knob.textContent = '⇄';
  const tagL = document.createElement('div'); tagL.className = 'split-tag left';
  const tagR = document.createElement('div'); tagR.className = 'split-tag right';
  stage.append(imgL, imgR, line, knob, tagL, tagR);

  const loupeRow = document.createElement('div');
  loupeRow.className = 'loupe-row';
  const lbL = document.createElement('div'); lbL.className = 'loupe-box'; lbL.innerHTML = '<span>A</span>';
  const lbR = document.createElement('div'); lbR.className = 'loupe-box'; lbR.innerHTML = '<span>B</span>';
  loupeRow.append(lbL, lbR);

  host.append(row, stage, loupeRow);

  const setPos = p => {
    pos = Math.max(0, Math.min(100, p));
    stage.style.setProperty('--pos', pos.toFixed(2) + '%');
  };
  let dragging = false;
  const moveAt = e => {
    const r = stage.getBoundingClientRect();
    const fx = Math.max(0, Math.min(1, (e.clientX - r.left) / r.width));
    const fy = Math.max(0, Math.min(1, (e.clientY - r.top) / r.height));
    if (dragging) setPos(fx * 100);
    if (loupeOn) {
      const bx = (fx * 100).toFixed(1) + '%';
      const by = (fy * 100).toFixed(1) + '%';
      lbL.style.backgroundPosition = bx + ' ' + by;
      lbR.style.backgroundPosition = bx + ' ' + by;
    }
  };
  stage.addEventListener('pointerdown', e => { dragging = true; stage.setPointerCapture(e.pointerId); moveAt(e); });
  stage.addEventListener('pointermove', moveAt);
  stage.addEventListener('pointerup', () => { dragging = false; });

  function render() {
    const cam = cfg.cameras ? cfg.cameras[camIdx] : null;
    const srcL = cfg.getSrc(cam, leftKey);
    const srcR = cfg.getSrc(cam, rightKey);
    const labL = cfg.options.find(o => o.key === leftKey)?.label || leftKey;
    const labR = cfg.options.find(o => o.key === rightKey)?.label || rightKey;
    imgL.src = srcL;
    imgR.src = srcR;
    tagL.textContent = 'A · ' + labL;
    tagR.textContent = 'B · ' + labR;
    lbL.style.backgroundImage = 'url("' + srcL + '")';
    lbR.style.backgroundImage = 'url("' + srcR + '")';
    lbL.style.backgroundSize = '250%';
    lbR.style.backgroundSize = '250%';
    lbL.querySelector('span').textContent = '2.5× A · ' + labL;
    lbR.querySelector('span').textContent = '2.5× B · ' + labR;
    gL.querySelectorAll('.pill').forEach(b => b.classList.toggle('active', b.dataset.key === leftKey));
    gR.querySelectorAll('.pill').forEach(b => b.classList.toggle('active-b', b.dataset.key === rightKey));
    if (cfg.onRender) cfg.onRender(cam, leftKey, rightKey);
  }
  setPos(50);
  render();
}

// ---- 1. Raytracer Adaptive Widget + Telemetry ----
mountSplit('cmp-raytracer', {
  cameras: DATA.cameras.map(c => ({ id: c, label: c })),
  options: [
    { key: 'v3-cinema-24spp', label: 'Baseline 24 spp · 5b' },
    { key: 'adaptive-96spp-8b', label: '★ Adaptive 16–96 spp · 8b' },
    { key: 'heatmap', label: 'Sample-Count Heatmap' },
  ],
  defaultLeft: 'v3-cinema-24spp',
  defaultRight: 'adaptive-96spp-8b',
  getSrc: (cam, key) => DATA.cinemaAssets[cam.id][key],
  onRender: (cam) => {
    const box = document.getElementById('raytracer-metrics');
    const m = DATA.cinemaMetrics.cameras?.[cam.id] || {};
    const b = m['v3-cinema-24spp'] || {};
    const a = m['adaptive-96spp-8b'] || {};
    const ad = a.adaptive || {};
    box.innerHTML = [
      ['Mean Effective SPP', ad.mean_spp ? ad.mean_spp + ' spp' : '—', 'Cap 96 spp · Floor 16 spp · p50 ' + (ad.p50_spp ?? '—') + ' · p90 ' + (ad.p90_spp ?? '—')],
      ['Rays Saved vs Fixed 96', ad.rays_saved_pct != null ? ad.rays_saved_pct + '%' : '—', (ad.pct_at_floor ?? '—') + '% stopped at 16 spp · ' + (ad.pct_at_cap ?? '—') + '% at 96 cap'],
      ['Render Time (' + cam.id + ')', a.ms ? (a.ms/1000).toFixed(1) + ' s' : '—', 'vs ' + (b.ms ? (b.ms/1000).toFixed(1) + ' s' : '—') + ' at 24 spp (4× cap + 8b)'],
      ['Shadow Depth (p90/p10)', a.depth_ratio ? a.depth_ratio + '×' : '—', 'Baseline ' + (b.depth_ratio ?? '—') + '× · Δ ' + (a.pct_changed_4 ?? '—') + '% px ≥4'],
    ].map(([k,v,s]) => '<div class="mcard"><div class="mk">'+k+'</div><div class="mv">'+v+'</div><div class="ms">'+s+'</div></div>').join('');
  },
});

// ---- 2. PBR Upgrades Widget + Metrics Table ----
mountSplit('cmp-pbr', {
  cameras: DATA.cameras.map(c => ({ id: c, label: c })),
  options: [
    { key: 'adaptive-96spp-8b', label: 'Control (Adaptive 96 · 8b)' },
    { key: 'pbr-ms-ggx', label: '+ Multi-Scatter GGX' },
    { key: 'pbr-iridescence', label: '+ Thermal Iridescence' },
    { key: 'pbr-clearcoat', label: '+ Enamel Clearcoat' },
    { key: 'cinema-hero-all', label: '★ All Combined Hero' },
    { key: 'v3-cinema-24spp', label: 'Old 24 spp · 5b' },
  ],
  defaultLeft: 'adaptive-96spp-8b',
  defaultRight: 'cinema-hero-all',
  getSrc: (cam, key) => DATA.cinemaAssets[cam.id][key],
  onRender: (cam) => {
    const tbl = document.getElementById('pbr-table');
    const m = DATA.cinemaMetrics.cameras?.[cam.id] || {};
    const rows = DATA.cinemaVariants.map(v => {
      const r = m[v.id] || {};
      return '<tr><td><b>'+v.label+'</b></td>'
        + '<td class="num">'+(r.mean_luma ?? '—')+'</td>'
        + '<td class="num">'+(r.depth_ratio ? r.depth_ratio+'×' : '—')+'</td>'
        + '<td class="num">'+(r.sign_contrast ? r.sign_contrast+'×' : (r.p90 ?? '—'))+'</td>'
        + '<td class="num">'+(r.pct_changed_4 != null ? r.pct_changed_4+'%' : 'ref')+'</td>'
        + '<td class="num">'+(r.ms ? (r.ms/1000).toFixed(1)+'s' : '—')+'</td></tr>';
    }).join('');
    const col4 = cam.id === 'Registry' ? 'Sign Contrast' : 'p90 Luma';
    tbl.innerHTML = '<table class="tbl"><thead><tr><th>Variant ('+cam.id+')</th><th class="num">Mean Luma</th><th class="num">Depth p90/p10</th><th class="num">'+col4+'</th><th class="num">Px Δ≥4 vs 24spp</th><th class="num">GPU Time</th></tr></thead><tbody>'+rows+'</tbody></table>';
  },
});

mountSplit('cmp-shiplook', {
  cameras: ['Neck', 'Registry', 'Flight'].map(c => ({ id: c, label: c })),
  options: [
    { key: 'baseline', label: 'Old Stock Cinema' },
    { key: 'sign-pocket', label: 'Sign Pocket' },
    { key: 'aaa-chiaroscuro', label: 'AAA Chiaroscuro (24 spp)' },
    { key: 'simple-new-light', label: 'Simple Finish + Chiaroscuro' },
    { key: 'cinema-hero-all', label: '★ Cinema Hero All (96 spp)' },
  ],
  defaultLeft: 'baseline',
  defaultRight: 'cinema-hero-all',
  getSrc: (cam, key) => DATA.shipLookAssets[cam.id][key],
});

// ---- 3. Baseline v3 Film Deltas ----
const emberOpts = [
  { key: 'v3-fizzle', label: '★ v3: owner-snap + fizzle' },
  ...(DATA.v3Deltas.embers2['smolder-comet'] ? [{ key: 'smolder-comet', label: 'v3 + smolder-comet' }] : []),
  ...(DATA.v3Deltas.embers2['ash-crust'] ? [{ key: 'ash-crust', label: 'v3 + ash-crust' }] : []),
  { key: 'v2-before', label: 'Before v3 (v2 2s)' },
];
mountSplit('cmp-embers', {
  cameras: [{ id: 'embers2', label: '2.0 s (Chamber)' }, { id: 'embers56', label: '5.6 s (Throat)' }],
  options: emberOpts,
  defaultLeft: emberOpts.some(o => o.key === 'smolder-comet') ? 'smolder-comet' : 'v2-before',
  defaultRight: 'v3-fizzle',
  getSrc: (cam, key) => DATA.v3Deltas[cam.id][key] || DATA.v3Deltas[cam.id]['v3-fizzle'],
});

const jetOpts = [
  { key: 'final-tamed', label: '★ final-tamed (v3)' },
  { key: 'final', label: 'final (untamed X-flare)' },
  ...(DATA.v3Deltas.jet14.original ? [{ key: 'original', label: 'original jet (on v3)' }] : []),
];
mountSplit('cmp-jet', {
  cameras: [{ id: 'jet14', label: '14.0 s (Near-Lens)' }, { id: 'jet136', label: '13.6 s (Mid-Launch)' }],
  options: jetOpts,
  defaultLeft: 'final',
  defaultRight: 'final-tamed',
  getSrc: (cam, key) => DATA.v3Deltas[cam.id][key] || DATA.v3Deltas[cam.id]['final-tamed'],
});

const skyOpts = [
  { key: 'starlight-v3', label: '★ starlight-v3 (v3)' },
  { key: 'starlight-rich', label: 'starlight-rich (before)' },
  ...(DATA.v3Deltas.sky16.original ? [{ key: 'original', label: 'original sky (on v3)' }] : []),
];
mountSplit('cmp-sky', {
  cameras: [{ id: 'sky16', label: '16.0 s (Closing Sky)' }],
  options: skyOpts,
  defaultLeft: 'starlight-rich',
  defaultRight: 'starlight-v3',
  getSrc: (cam, key) => DATA.v3Deltas.sky16[key],
});

document.getElementById('cam-videos').innerHTML = [
  ['open-half.mp4 (Recommended Insert)', 'Arms 0.45 open, beside glass, rim spread — clean match for 8–10 s.', DATA.v3Deltas.videos.openHalf],
  ['open-wide.mp4', 'Arms 0.75 open — widest look into the glowing chamber.', DATA.v3Deltas.videos.openWide],
  ['open-little.mp4', 'Arms 0.20 open — subtler opening.', DATA.v3Deltas.videos.openLittle],
].map(([t,p,src]) => '<div class="mitem"><h3>'+t+'</h3><p>'+p+'</p><video controls loop muted playsinline src="'+src+'"></video></div>').join('');

// ---- 4. Engine Ring & Inserts ----
mountSplit('cmp-engine', {
  cameras: [
    { id: 't10.25', label: '10.25 s (Hero Flight)' },
    { id: 'side', label: 'Side Profile' },
    { id: 'ring-close', label: 'Marker-5 Ring Close' },
  ],
  options: [
    { key: 'today', label: 'today (original)' },
    { key: 'modest', label: 'waist-modest + ports' },
    { key: 'bold', label: '★ waist-bold + ports + leak' },
  ],
  defaultLeft: 'today',
  defaultRight: 'bold',
  getSrc: (cam, key) => DATA.v3Deltas.engine[cam.id][key],
});

document.getElementById('insert-videos').innerHTML = [
  ['Rivets → Feed Tube (feed.mp4)', 'Dark iron-bronze collars fixed (zero milky wash), clear quartz sight glass, glowing fireflies flowing inside.', DATA.v3Deltas.videos.feed],
  ['SERENITY Nameplate (sign.mp4)', 'R3 sign-2: worn yellow-gold painted faces, brass bevel & rings, red disc. Steady contrast 44.1× linear / 9.27× display.', DATA.v3Deltas.videos.sign],
  ['Marker-5 Ringvent Whole (vent-ring-whole.mp4)', 'Tuned seam clearance — 3–6 glowing fireflies leaking from staggered coupling-ring points.', DATA.v3Deltas.videos.ventWhole],
  ['Marker-5 Ringvent Close (vent-ring-close.mp4)', 'Macro seam accent shot.', DATA.v3Deltas.videos.ventClose],
].map(([t,p,src]) => '<div class="mitem"><h3>'+t+'</h3><p>'+p+'</p><video controls loop muted playsinline src="'+src+'"></video></div>').join('');

// ---- 5. Cockpit Framing ----
document.getElementById('cockpit-grid').innerHTML = [
  ['Separate Interior Set — WIDE (55–61% glass) ★', '8 over-the-shoulder angles blocked in clay. Wide cinema window across the top.', DATA.v3Deltas.cockpit.wide],
  ['Separate Interior Set — TALL (55–61% glass)', 'Taller canopy rake & deeper vertical headroom.', DATA.v3Deltas.cockpit.tall],
].map(([t,p,src]) => '<div class="mitem"><h3>'+t+'</h3><p>'+p+'</p><a href="'+src+'" target="_blank"><img class="static" src="'+src+'" alt="'+t+'"></a></div>').join('');

// ---- 6. Audio Inline Audition ----
document.getElementById('audio-voice').innerHTML = [
  ['★ Alien R3: 1. Both (Horn + Beat)', 'Horn + Beat layered on crystal hum — recommended.', DATA.v3Deltas.audio.alienBoth],
  ['Alien R3: 2. Hand-over', 'Horn ducks cleanly underneath Beat.', DATA.v3Deltas.audio.alienHandover],
  ['Alien R2: Bloom', 'Pluck removed, pure sustained swell on crystal.', DATA.v3Deltas.audio.alienBloom],
  ['Alien R2: Breath (Filmbed)', 'Organic alien breath bed on crystal.', DATA.v3Deltas.audio.alienBreath],
  ['Fire Roar R3: Pair m6', 'Roar 0+1 physical combustion pairing (-6 dB).', DATA.v3Deltas.audio.roarM6],
  ['Fire Roar R3: Pair m3', 'Roar 0+1 hotter pairing (-3 dB).', DATA.v3Deltas.audio.roarM3],
].map(([t,p,src]) => '<div class="mitem"><h3>'+t+'</h3><p>'+p+'</p><audio controls preload="none" src="'+src+'"></audio></div>').join('');

document.getElementById('audio-door').innerHTML = [
  ['★ Aperture Door (3.8–5.4 s, crystal film)', 'Gradual trapped-bulb exit attenuation with <120 Hz throat diffraction preserved.', DATA.v3Deltas.audio.doorAperture],
  ['Firm Door (4.75–4.93 s, -37.2 dB, crystal film)', 'Snappier enclosure seal right as camera clears throat.', DATA.v3Deltas.audio.doorFirm],
  ['Soft Door (5.46–5.81 s, crystal)', 'Later gentler rolloff.', DATA.v3Deltas.audio.doorSoft],
  ['Open (No Door Gate, crystal film)', 'Control without exit trapping.', DATA.v3Deltas.audio.doorOpen],
].map(([t,p,src]) => '<div class="mitem"><h3>'+t+'</h3><p>'+p+'</p><audio controls preload="none" src="'+src+'"></audio></div>').join('');

// ---- Voting State & Persistence ----
const STORE = 'serenity-review-v3-votes-v1';
const selects = [...document.querySelectorAll('select[data-vote]')];
const notesEl = document.getElementById('extra-notes');

function loadVotes() {
  try { return JSON.parse(localStorage.getItem(STORE) || 'null'); } catch { return null; }
}
function saveVotes() {
  const data = { votes: {}, notes: notesEl.value };
  for (const s of selects) data.votes[s.id] = s.value;
  try {
    localStorage.setItem(STORE, JSON.stringify(data));
    document.getElementById('top-save').textContent = 'Saved locally';
  } catch {}
}
function buildSpec() {
  const lines = ['Serenity Final-Bake Locked Spec (from review-v3):', '', '- Spread & Timing: rim + original timing (settled)', '- Planet: moonlit-clean (settled)'];
  for (const s of selects) {
    lines.push('- ' + s.dataset.vote + ': ' + (s.value || 'UNDECIDED'));
  }
  if (notesEl.value.trim()) lines.push('- Notes: ' + notesEl.value.trim());
  return lines.join('\\n');
}
function syncVotes() {
  let n = 0;
  for (const s of selects) {
    const ok = !!s.value;
    if (ok) n++;
    s.classList.toggle('locked', ok);
  }
  const txt = (n + 2) + ' / ' + (selects.length + 2) + ' locked';
  document.getElementById('top-progress').textContent = txt;
  document.getElementById('bot-progress').textContent = txt;
  document.getElementById('spec-text').value = buildSpec();
}

const saved = loadVotes();
if (saved && saved.votes) {
  for (const s of selects) if (s.id in saved.votes) s.value = saved.votes[s.id];
  notesEl.value = saved.notes || '';
}
syncVotes();

for (const s of selects) s.addEventListener('change', () => { saveVotes(); syncVotes(); });
notesEl.addEventListener('input', () => { saveVotes(); syncVotes(); });

document.getElementById('btn-rec').onclick = () => {
  for (const s of selects) if (!s.value && s.dataset.rec) s.value = s.dataset.rec;
  saveVotes(); syncVotes();
};
document.getElementById('btn-reset').onclick = () => {
  for (const s of selects) s.value = '';
  notesEl.value = '';
  localStorage.removeItem(STORE);
  syncVotes();
};
document.getElementById('btn-toggle').onclick = () => {
  const d = document.getElementById('drawer');
  d.classList.toggle('open');
};
document.getElementById('btn-copy').onclick = async e => {
  const txt = buildSpec();
  document.getElementById('spec-text').value = txt;
  let ok = false;
  try { await navigator.clipboard.writeText(txt); ok = true; } catch {}
  if (!ok) {
    document.getElementById('drawer').classList.add('open');
    document.getElementById('spec-text').select();
    try { ok = document.execCommand('copy'); } catch {}
  }
  e.target.textContent = ok ? 'Copied Spec ✓' : 'Selected below — Cmd+C';
  setTimeout(() => { e.target.textContent = 'Copy Final Bake Spec'; }, 2400);
};
</script>
</body>
</html>
`

const outFile = path.join(OUT, 'index.html')
fs.writeFileSync(outFile, html)
console.log(`Wrote ${outFile} (${(Buffer.byteLength(html) / 1024).toFixed(1)} KB)`)
