#!/usr/bin/env node
// Generates the unified Baseline v3 + Round 4 A/B Upgrades & Cinema Review page:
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

let missingCount = 0
function rel(absPath) {
  return path.relative(OUT, absPath).split(path.sep).join('/')
}
function mustExist(absPath, label) {
  if (!fs.existsSync(absPath)) {
    console.error(`  [MISSING ${label}]: ${absPath}`)
    missingCount++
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

const duneMetricsPath = path.join(STUDIES, 'dune-neck/metrics.json')
const duneMetrics = fs.existsSync(duneMetricsPath)
  ? JSON.parse(fs.readFileSync(duneMetricsPath, 'utf8'))
  : { mesh: {}, cameras: {} }

const V3_STILLS = path.join(OUT, 'stills')
fs.mkdirSync(V3_STILLS, { recursive: true })

const AUDIO_ROOT = path.join(os.homedir(), 'git/loft/out/audio-engine')

const asset = (p, label) => { mustExist(p, label); return rel(p) }
const optAsset = (p) => fs.existsSync(p) ? rel(p) : null

const openingDir = path.join(STUDIES, 'opening-v4')
const openingStills = path.join(openingDir, 'stills')
const duneFrames = path.join(STUDIES, 'dune-neck/frames')
const cinemaDir = path.join(STUDIES, 'cinema-upgrades/frames')
const shipDir = path.join(STUDIES, 'ship-look/stills')
const baseStills = path.join(STUDIES, 'baseline/stills')
const engStills = path.join(STUDIES, 'engine/stills')
const engClips = path.join(STUDIES, 'engine/clips')
const insDir = path.join(STUDIES, 'inserts-round3')
const cockpitBeautyDir = path.join(insDir, 'beauty')
const planetV2Dir = path.join(STUDIES, 'planet-v2')
const planetV2Stills = path.join(planetV2Dir, 'stills')
const camClips = path.join(STUDIES, 'camera-round3/clips')

// 1. Inner Engine Start v4 (0-5s)
const OPENING_TIMES = [
  { id: '0.9s', label: '0.9 s (First Sparks)' },
  { id: '2.0s', label: '2.0 s (Obsidian Chamber Fix ★)' },
  { id: '3.2s', label: '3.2 s (Active Rib Pools)' },
  { id: '4.2s', label: '4.2 s (Cathedral Climax)' },
]
const openingAssets = { stills: {}, videos: {} }
for (const t of OPENING_TIMES) {
  openingAssets.stills[t.id] = {
    v3: asset(path.join(openingStills, `v3-${t.id}.png`), `opening v3 ${t.id}`),
    v4: asset(path.join(openingStills, `v4-${t.id}.png`), `opening v4 ${t.id}`),
  }
}
openingAssets.videos.v3 = asset(path.join(openingDir, 'opening-v3-before.mp4'), 'opening-v3-before.mp4')
openingAssets.videos.v4 = asset(path.join(openingDir, 'opening-v4-nailed.mp4'), 'opening-v4-nailed.mp4')

// 2. Dune Monolithic Neck & Dramatic Look
const DUNE_CAMS = ['Neck', 'Flight']
const DUNE_VARIANTS = [
  { id: 'serenity-current', label: 'Current Serenity (AAA + Clearcoat)' },
  { id: 'dune-look-only', label: 'Dune Look Only (Current Mesh + Satin/LUT)' },
  { id: 'dune-monolith-neck', label: '★ Dune Monolith Neck + Dramatic Look' },
]
const duneAssets = {}
for (const c of DUNE_CAMS) {
  duneAssets[c] = {}
  for (const v of DUNE_VARIANTS) {
    duneAssets[c][v.id] = asset(path.join(duneFrames, `${v.id}_${c}.png`), `dune ${v.id} ${c}`)
  }
}

// 3. Cinema PBR & Adaptive (Settled Lock)
const CAMS = ['Neck', 'Cover', 'Registry', 'Flight']
const CINEMA_VARIANTS = [
  { id: 'v3-cinema-24spp',   label: 'Baseline (24 spp, 5b)',   short: '24 spp · 5b' },
  { id: 'adaptive-96spp-8b', label: '★ Adaptive (16–96 spp, 8b)', short: 'Adaptive 96 · 8b', rec: true },
  { id: 'pbr-ms-ggx',        label: '+ Multi-Scatter GGX',      short: '+MS-GGX' },
  { id: 'pbr-iridescence',   label: '+ Thermal Iridescence',    short: '+Iridescence' },
  { id: 'pbr-clearcoat',     label: '★ + Enamel Clearcoat (Locked)', short: '★ +Clearcoat', rec: true },
  { id: 'cinema-hero-all',   label: 'All Combined Hero',        short: 'Hero All' },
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
    'pbr-clearcoat': cinemaAssets[c]['pbr-clearcoat'],
    'cinema-hero-all': cinemaAssets[c]['cinema-hero-all'],
  }
}

// 4. Baseline v3 Deltas + Starlight v4 + Engine Ring Cinch (bulb=0) + Beauty Cockpit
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
    'starlight-v4': asset(path.join(V3_STILLS, 'v3-16s-starlight-v4.png'), 'v3 16s starlight-v4'),
    'starlight-v3': asset(path.join(baseStills, 'v3-ab-16s-after-starlight-v3.png'), 'v3 16s starlight-v3'),
    'starlight-rich': asset(path.join(baseStills, 'v3-ab-16s-before-starlight-rich.png'), 'v3 16s starlight-rich'),
    'original': optAsset(path.join(V3_STILLS, 'v3-16s-sky-original.png')),
  },
  engine: {
    side: {
      today: asset(path.join(engStills, 'today-side.webp'), 'engine today side'),
      soft: asset(path.join(engStills, 'thick-ring-soft+ring-ports+ring-leak-side.png'), 'engine thick-ring-soft side'),
      mid: asset(path.join(engStills, 'thick-ring-mid+ring-ports+ring-leak-side.png'), 'engine thick-ring-mid side'),
      tight: asset(path.join(engStills, 'thick-ring-tight+ring-ports+ring-leak-side.png'), 'engine thick-ring-tight side'),
    },
    't10.25': {
      today: asset(path.join(engStills, 'today-t10.25.webp'), 'engine today 10.25'),
      soft: asset(path.join(engStills, 'thick-ring-soft+ring-ports+ring-leak-t10.25.png'), 'engine thick-ring-soft 10.25'),
      mid: asset(path.join(engStills, 'thick-ring-mid+ring-ports+ring-leak-t10.25.png'), 'engine thick-ring-mid 10.25'),
      tight: asset(path.join(engStills, 'thick-ring-tight+ring-ports+ring-leak-t10.25.png'), 'engine thick-ring-tight 10.25'),
    },
    'ring-whole': {
      today: asset(path.join(engStills, 'today-ring-whole.webp'), 'engine today ring-whole'),
      soft: asset(path.join(engStills, 'thick-ring-soft+ring-ports+ring-leak-ring-whole.png'), 'engine thick-ring-soft ring-whole'),
      mid: asset(path.join(engStills, 'thick-ring-mid+ring-ports+ring-leak-ring-whole.png'), 'engine thick-ring-mid ring-whole'),
      tight: asset(path.join(engStills, 'thick-ring-tight+ring-ports+ring-leak-ring-whole.png'), 'engine thick-ring-tight ring-whole'),
    },
    'ring-close': {
      today: asset(path.join(engStills, 'today-ring-close.webp'), 'engine today ring-close'),
      soft: asset(path.join(engStills, 'thick-ring-soft+ring-ports+ring-leak-ring-close.png'), 'engine thick-ring-soft ring-close'),
      mid: asset(path.join(engStills, 'thick-ring-mid+ring-ports+ring-leak-ring-close.png'), 'engine thick-ring-mid ring-close'),
      tight: asset(path.join(engStills, 'thick-ring-tight+ring-ports+ring-leak-ring-close.png'), 'engine thick-ring-tight ring-close'),
    },
  },
  videos: {
    feed: asset(path.join(insDir, 'feed.mp4'), 'feed.mp4'),
    sign: asset(path.join(insDir, 'sign.mp4'), 'sign.mp4'),
    ventCinchMid: asset(path.join(engClips, 'vent-ring-cinch-mid.mp4'), 'vent-ring-cinch-mid.mp4'),
    ventClose: asset(path.join(engClips, 'vent-ring-close.mp4'), 'vent-ring-close.mp4'),
    openHalf: asset(path.join(camClips, 'open-half.mp4'), 'open-half.mp4'),
    openWide: asset(path.join(camClips, 'open-wide.mp4'), 'open-wide.mp4'),
    openLittle: asset(path.join(camClips, 'open-little.mp4'), 'open-little.mp4'),
    v2Scored: optAsset(path.join(STUDIES, 'baseline/clips/baseline-v2-scored.mp4')),
  },
  cockpitBeauty: [
    {
      id: 'cockpit-dual-wide-hero',
      label: '★ Serenity Bridge Wide + ISS-Night Planet (Frame 84)',
      short: '★ Bridge + ISS-Night',
      desc: 'NEW Serenity dual-chair bridge + stdlib/planet/ iss-night 420 km orbital horizon + starlight-v4: fractal coastlines, coastal city webs, detached 557.7 nm O(1S) emerald airglow (22 px above sapphire rim), dual sculpted chairs, Wash’s dinosaurs & ghost hand on LAUNCH throttle.',
      src: asset(path.join(planetV2Stills, 'cockpit-wide-iss-night.png'), 'cockpit-wide-iss-night.png'),
    },
    {
      id: 'cockpit-dual-over-shoulder',
      label: '★ Serenity Over-Shoulder + ISS-Night (Frame 84)',
      short: '★ Shoulder + ISS-Night',
      desc: 'Over-the-shoulder framing past the pilot’s chair onto Wash’s dinosaurs, illuminated LAUNCH throttle + ghost hand, dual glowing gauges, overhead CRTs, and the sweeping iss-night orbital horizon.',
      src: asset(path.join(planetV2Stills, 'cockpit-shoulder-iss-night.png'), 'cockpit-shoulder-iss-night.png'),
    },
    {
      id: 'cockpit-dual-beat-124',
      label: '★ Beat 2: Throttle Yank + ISS-Night & Milky Way (Frame 124)',
      short: '★ Beat 124 + ISS-Night',
      desc: 'Climax close-up as the ghost hand yanks the LAUNCH throttle down — sweeping low-orbit coastline, 24 px detached green airglow, and starlight-v4 Milky Way rising straight behind the hand.',
      src: asset(path.join(planetV2Stills, 'cockpit-beat124-iss-night.png'), 'cockpit-beat124-iss-night.png'),
    },
    {
      id: 'cockpit-dual-beat-44',
      label: 'Beat 1: T-Rex Ghost Flash (Frame 44)',
      short: 'Beat 44 (T-Rex)',
      desc: 'Symmetrical establishing dual-chair bridge framing as the ghost glow ignites Wash’s T-Rex on the pilot dash.',
      src: asset(path.join(insDir, 'probe/cockpit-dual-beat-44.png'), 'cockpit-dual-beat-44.png'),
    },
    {
      id: 'cockpit-dual-wide-old-planet',
      label: 'Before Planet Upgrade: Bridge Wide (old moonlit-clean)',
      short: 'Before (Old Planet)',
      desc: 'Same new Serenity dual-chair bridge with the old moonlit-clean planet & starlight-rich for instant A/B planet comparison.',
      src: asset(path.join(insDir, 'probe/cockpit-dual-wide-hero.png'), 'cockpit-dual-wide-hero.png'),
    },
    {
      id: 'cockpit-dual-three-quarter',
      label: 'Bridge 3/4 Interior Inspection (Frame 84)',
      short: '3/4 Inspection',
      desc: 'Oblique interior check showing sculpted chair pedestals, slatted grating, hydraulic copper pipes, stacked center cases, and zero clipping.',
      src: asset(path.join(insDir, 'probe/cockpit-dual-three-quarter.png'), 'cockpit-dual-three-quarter.png'),
    },
    {
      id: 'cockpit-wide-R',
      label: 'Before All: Old Single-Box Wide-R',
      short: 'Old Single-Box',
      desc: 'Original single-seat blockout for A/B comparison.',
      src: asset(path.join(cockpitBeautyDir, 'cockpit-wide-R.png'), 'cockpit-wide-R.png'),
    },
    {
      id: 'cockpit-wide-L',
      label: 'Wide · Left Shoulder (L-b)',
      short: 'Wide-L',
      desc: 'Wide interior set over left shoulder — contoured pilot seat clears the large armed quadrant throttle, CRT dash, and orbital horizon.',
      src: asset(path.join(cockpitBeautyDir, 'cockpit-wide-L.png'), 'cockpit-wide-L.png'),
    },
    {
      id: 'cockpit-tall-R',
      label: 'Tall Canopy · Right Shoulder (R-b)',
      short: 'Tall-R',
      desc: 'Taller windscreen canopy over right shoulder — deeper headroom showing upper wall lamp boards and expansive starry sky above the horizon.',
      src: asset(path.join(cockpitBeautyDir, 'cockpit-tall-R.png'), 'cockpit-tall-R.png'),
    },
    {
      id: 'cockpit-low-hero',
      label: '★ Low Hero Dash (Close)',
      short: '★ Low Hero',
      desc: 'Low close hero framing looking right past Wash’s dinosaurs and the glowing brass quadrant throttle + ghost hand out through the wide starry windscreen.',
      src: asset(path.join(cockpitBeautyDir, 'cockpit-low-hero.png'), 'cockpit-low-hero.png'),
    },
  ],
  audio: {
    alienHandover: asset(path.join(AUDIO_ROOT, 'alien/handover-crystal.wav'), 'alien handover'),
    alienBoth: asset(path.join(AUDIO_ROOT, 'alien/both-crystal.wav'), 'alien both'),
    alienBloom: asset(path.join(AUDIO_ROOT, 'alien/bloom-crystal.wav'), 'alien bloom'),
    alienBreath: asset(path.join(AUDIO_ROOT, 'alien/breath-crystal-filmbed.wav'), 'alien breath'),
    roarM6: asset(path.join(AUDIO_ROOT, 'r3-pair-m6.wav'), 'roar m6'),
    roarM3: asset(path.join(AUDIO_ROOT, 'r3-pair-m3.wav'), 'roar m3'),
    roarRef: asset(path.join(AUDIO_ROOT, 'roar-0.wav'), 'roar 0'),
    doorAperture: asset(path.join(AUDIO_ROOT, 'r3-gpu-crystal-aperture-film-nodoop.wav'), 'door aperture (no-doop)'),
    doorFirm: asset(path.join(AUDIO_ROOT, 'r3-gpu-crystal-firm-film-nodoop.wav'), 'door firm (no-doop)'),
    doorSoft: asset(path.join(AUDIO_ROOT, 'r3-gpu-crystal-soft.wav'), 'door soft'),
    doorOpen: asset(path.join(AUDIO_ROOT, 'r3-gpu-crystal-open-film-nodoop.wav'), 'door open (no-doop)'),
  },
}

if (missingCount > 0) {
  console.error(`ERROR: ${missingCount} required asset(s) missing! Aborting HTML write.`)
  process.exit(1)
}

const DATA = {
  generatedAt: new Date().toISOString(),
  openingTimes: OPENING_TIMES,
  openingAssets,
  duneCams: DUNE_CAMS,
  duneVariants: DUNE_VARIANTS,
  duneAssets,
  duneMetrics,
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
<title>Serenity — Baseline v3 &amp; Round 4 Upgrades Review</title>
<style>
:root{
  --bg:#090b0f; --panel:#11141c; --panel2:#161b26; --line:#242c3d;
  --text:#e8ecf4; --mute:#94a1b8; --amber:#f2b66d; --amber-bg:#2d2113;
  --blue:#6ec2ff; --green:#6ee7a8; --green-bg:#11291d; --red:#f58282;
}
*{box-sizing:border-box}
html{scroll-behavior:smooth}
body{margin:0;background:var(--bg);color:var(--text);font:15px/1.5 system-ui,-apple-system,"Helvetica Neue",sans-serif;padding-bottom:96px}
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
.hero p{margin:0;color:var(--mute);max-width:860px}
.settled-strip{display:flex;flex-wrap:wrap;gap:8px;margin-top:12px}
.nav-pills{display:flex;flex-wrap:wrap;gap:8px;margin-top:14px}
.nav-pill{padding:6px 12px;border-radius:999px;border:1px solid var(--line);background:var(--panel);color:var(--text);font-size:13px;font-weight:500}
.nav-pill:hover{border-color:var(--amber);text-decoration:none}
.nav-pill.new{border-color:#6b4e2b;background:var(--amber-bg);color:#ffdba8}
.nav-pill.ext{border-color:#3a4a68;color:var(--amber)}

.wrap{padding:22px 28px}
section.block{background:var(--panel);border:1px solid var(--line);border-radius:12px;padding:22px 24px;margin-bottom:24px}
section.block.featured{border-color:#3d3224;box-shadow:0 0 0 1px #2a2117 inset}
.sec-head{display:flex;justify-content:space-between;align-items:flex-start;gap:16px;flex-wrap:wrap;margin-bottom:14px;padding-bottom:12px;border-bottom:1px solid var(--line)}
.sec-head h2{margin:0;font-size:20px;display:flex;align-items:center;gap:10px}
.sec-num{display:inline-flex;align-items:center;justify-content:center;width:28px;height:28px;border-radius:7px;background:var(--amber-bg);border:1px solid #6b4e2b;color:var(--amber);font:700 13px ui-monospace,Menlo,monospace}
.sec-sub{margin:4px 0 0;color:var(--mute);font-size:14px;max-width:880px}

.badge{display:inline-block;padding:2px 9px;border-radius:999px;font-size:12px;font-weight:600;border:1px solid transparent}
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

/* Direct 4-way selector stage */
.stage-single{position:relative;width:100%;aspect-ratio:1200/520;background:#040507;border-radius:9px;overflow:hidden;border:1px solid var(--line)}
.stage-single img{width:100%;height:100%;object-fit:contain;display:block}
.stage-cap{margin-top:8px;display:flex;justify-content:space-between;align-items:center;gap:12px;flex-wrap:wrap;font-size:13.5px;color:var(--mute)}
.thumb-grid-4{display:grid;grid-template-columns:repeat(auto-fit,minmax(240px,1fr));gap:10px;margin-top:12px}
.thumb-card{background:var(--panel2);border:2px solid var(--line);border-radius:8px;padding:8px;cursor:pointer;transition:.12s}
.thumb-card:hover{border-color:#6d7f9e}
.thumb-card.active{border-color:var(--amber);background:#1b1814}
.thumb-card img{width:100%;aspect-ratio:1200/520;object-fit:cover;border-radius:5px;display:block;background:#000}
.thumb-card .tc-title{margin-top:6px;font-weight:600;font-size:13px;display:flex;justify-content:space-between;align-items:center}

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
.mitem.locked-card{border-color:#265b41;background:#0e1d17}
.mitem h3{margin:0 0 6px;font-size:15px;display:flex;justify-content:space-between;align-items:center;gap:8px}
.mitem p{margin:0 0 8px;font-size:13px;color:var(--mute)}
.mitem video,.mitem img.static{width:100%;border-radius:6px;border:1px solid var(--line);background:#000;display:block}
.mitem audio{width:100%;margin-top:6px;height:36px}

/* Vote box */
.vote-box{margin-top:16px;padding:12px 14px;background:#0e121a;border:1px solid #2b354b;border-radius:9px;display:flex;flex-wrap:wrap;gap:12px;align-items:center;justify-content:space-between}
.vote-box label{font-weight:600;font-size:13.5px;color:var(--amber)}
.vote-box select{min-width:300px;max-width:100%;padding:7px 10px;border-radius:7px;border:1px solid #3a4661;background:#151b27;color:var(--text);font-size:13.5px}
.vote-box select.locked{border-color:var(--green);background:#10221a;color:#d6fce6}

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
#drawer textarea{width:100%;height:210px;padding:10px;border-radius:8px;border:1px solid var(--line);background:#080a0f;color:#d7deec;font:12.5px/1.45 ui-monospace,Menlo,monospace}
</style>
</head>
<body>

<header class="hero">
  <div class="hero-inner">
    <div class="hero-top">
      <div>
        <h1>Serenity — Baseline v3 &amp; Round 4 A/B Upgrades Review</h1>
        <p>All 5 brand-new A/B upgrades rendered directly on top of Baseline v3 — <b>Inner Engine Start v4</b>, <b>Dune Monolithic Neck &amp; Look</b>, <b>End Sky starlight-v4</b>, <b>Engine Ring Cinch (bulb=0)</b>, and <b>Half-Comet Feed Tube + 4 Lit Beauty Cockpit Stills</b> — with your locked Cinema PBR &amp; Audio choices pre-marked below.</p>
      </div>
      <div style="text-align:right">
        <span class="badge b-ok" id="top-progress">0 / 16 locked</span>
        <div style="font-size:12px;color:var(--mute);margin-top:4px" id="top-save">Pre-marked locks loaded</div>
      </div>
    </div>
    <div class="settled-strip">
      <span class="badge b-ok">✓ Locked: Spread rim + Planet moonlit-clean</span>
      <span class="badge b-ok">✓ Locked: Cinema aaa-chiaroscuro + Enamel Clearcoat + Adaptive 8b</span>
      <span class="badge b-ok">✓ Locked: Audio Alien R3 · 2. Hand-over</span>
    </div>
    <nav class="nav-pills">
      <a class="nav-pill new" href="#sec-opening">★ 1. Engine Start v4 (0–5 s)</a>
      <a class="nav-pill new" href="#sec-dune">★ 2. Dune Monolith Neck</a>
      <a class="nav-pill new" href="#sec-v3">★ 3. End Sky v4 &amp; Film Deltas</a>
      <a class="nav-pill new" href="#sec-engine">★ 4. Ring Cinch (bulb=0) &amp; Feed</a>
      <a class="nav-pill new" href="#sec-cockpit">★ 5. Dual-Chair Bridge + ISS-Night</a>
      <a class="nav-pill new" href="../planet-v2/index.html">★ Planet Continuum Gallery (8 NASA Refs)</a>
      <a class="nav-pill" href="#sec-cinema">6. Cinema PBR (Locked)</a>
      <a class="nav-pill" href="#sec-audio">7. Audio (Hand-over Locked)</a>
      <a class="nav-pill ext" href="../lab/index.html">Firefly Lab</a>
      <a class="nav-pill ext" href="../today.html">Legacy Hub</a>
    </nav>
  </div>
</header>

<main class="wrap">

<!-- ==================== 1. INNER ENGINE START V4 (0-5 s) ==================== -->
<section class="block featured" id="sec-opening">
  <div class="sec-head">
    <div>
      <h2><span class="sec-num">01</span>Inner Engine Start (0–5 s): Opening v4 vs v3 Before</h2>
      <p class="sec-sub">Fixes the pitch-black 2.0 s chamber under snappy <code>owner-snap</code> (5/20/47/155 ms) timing: localized near-field obsidian irradiance + dual-lobe anodized-obsidian Fresnel rib streaks + restrained warm central-shaft cathedral depth + 3D molten <code>fizzleEmber</code> blooms, dropping cleanly back to velvety dark obsidian between pulses.</p>
    </div>
    <span class="badge b-rec">NEW UPGRADE · 4 Keyframes + Side-by-Side 24 fps MP4</span>
  </div>
  <div id="cmp-opening"></div>
  <div class="ctrl-row" style="margin-top:14px;justify-content:space-between">
    <div style="font-weight:600;color:var(--amber)">0–5.0 s Side-by-Side Comparison Clips (24 fps, 1200×520)</div>
    <div class="ctrl-group">
      <button class="pill active" id="btn-sync-opening" type="button">▶ Play Both Synced (0.0 s)</button>
      <button class="pill" id="btn-pause-opening" type="button">⏸ Pause Both</button>
    </div>
  </div>
  <div class="grid-2" id="opening-videos"></div>
  <div class="vote-box">
    <label for="v-opening">Vote — Inner Engine Start (0–5 s):</label>
    <select id="v-opening" data-vote="Inner Engine Start (0–5 s)" data-rec="opening-v4 (localized copper-amber rib pools + velvety obsidian + 3D molten sparks)">
      <option value="">— Undecided —</option>
      <option value="opening-v4 (localized copper-amber rib pools + velvety obsidian + 3D molten sparks)">★ opening-v4 (Nailed obsidian rib pools, Fresnel streaks &amp; molten 3D sparks)</option>
      <option value="opening-v4 with slightly dimmer 4.2s climax">opening-v4 (tone down 4.2 s climax slightly)</option>
      <option value="Keep opening-v3 (before)">Keep opening-v3 (darker chamber before fix)</option>
    </select>
  </div>
</section>

<!-- ==================== 2. DUNE MONOLITHIC NECK & DRAMATIC LOOK ==================== -->
<section class="block featured" id="sec-dune">
  <div class="sec-head">
    <div>
      <h2><span class="sec-num">02</span>Dune Monolithic Neck &amp; Dramatic Look (3-Way Isolation Study)</h2>
      <p class="sec-sub">Isolates geometry vs look on top of <b>Adaptive 16–96 spp / 8b + Enamel Clearcoat</b>: <b>Current Serenity</b> (detailed neck untouched in <code>scenes/orbital_burn/</code>) vs <b>Dune Look Only</b> (satin-titanium PBR, monumental single-key orbital chiaroscuro + reusable <code>stdlib/post/dune_film.wgsl</code> Greig Fraser film print LUT) vs <b>Dune Monolith Neck</b> (3 oversized chamfered Dune armor slabs + 34 mm shadow seams, keeping hull, pods, nameplate &amp; Firefly bulb intact).</p>
    </div>
    <span class="badge b-rec">NEW UPGRADE · 3-Way + 2.5× Loupe · -52.5% Clutter</span>
  </div>
  <div id="cmp-dune"></div>
  <div id="dune-metrics" class="metrics"></div>
  <div id="dune-table"></div>
  <div class="vote-box">
    <label for="v-dune">Vote — Serenity Neck &amp; Dune Dramatic Look:</label>
    <select id="v-dune" data-vote="Dune Neck & Dramatic Look" data-rec="dune-monolith-neck (monolithic chamfered neck + Dune satin PBR + Greig Fraser film LUT)">
      <option value="">— Undecided —</option>
      <option value="dune-monolith-neck (monolithic chamfered neck + Dune satin PBR + Greig Fraser film LUT)">★ dune-monolith-neck (Simplified monolithic neck + Dune satin PBR + Greig Fraser LUT)</option>
      <option value="dune-look-only (keep classic detailed Serenity neck + apply Dune satin PBR & Greig Fraser LUT)">dune-look-only (Keep detailed Serenity neck + adopt Dune lighting &amp; Greig Fraser LUT)</option>
      <option value="dune-monolith-neck geometry + aaa-chiaroscuro look (no Dune LUT)">Hybrid: Monolithic Dune neck mesh + aaa-chiaroscuro Clearcoat look</option>
      <option value="Keep serenity-current (classic detailed neck + aaa-chiaroscuro)">Keep serenity-current (classic detailed neck + aaa-chiaroscuro)</option>
    </select>
  </div>
</section>

<!-- ==================== 3. END SKY V4 & BASELINE V3 FILM DELTAS ==================== -->
<section class="block featured" id="sec-v3">
  <div class="sec-head">
    <div>
      <h2><span class="sec-num">03</span>End Sky v4 (<code>starlight-v4</code>) &amp; Baseline v3 Film Deltas</h2>
      <p class="sec-sub">Upgraded <b><code>starlight-v4</code></b> replaces v3’s upper-right corner smudge with a full-frame Hubble/ESO sweeping diagonal Milky Way, crisp Barnard dark rifts, subtle H-alpha knots, and optical 45° diffraction-spiked hero stars — rendered directly on Baseline v3 (<code>rim</code> + <code>moonlit-clean</code> settled). Live firefly tuning remains in <a href="../lab/index.html"><b>Firefly Lab →</b></a></p>
    </div>
    <span class="badge b-rec">NEW UPGRADE · starlight-v4 Default</span>
  </div>

  <h3 style="margin:8px 0 4px;color:var(--amber)">3A. End Sky on v3 (16.0 s) — ★ <code>starlight-v4</code> vs <code>starlight-v3</code> vs <code>original</code></h3>
  <div id="cmp-sky"></div>
  <div class="vote-box">
    <label for="v-sky">Vote — End Sky (14.5–18 s):</label>
    <select id="v-sky" data-vote="End Sky" data-rec="starlight-v4 (full-frame diagonal Milky Way, Barnard rifts, diffraction spikes)">
      <option value="">— Undecided —</option>
      <option value="starlight-v4 (full-frame diagonal Milky Way, Barnard rifts, diffraction spikes)">★ starlight-v4 (Full-frame diagonal Milky Way, Barnard rifts &amp; hero spikes — fixes v3 smudge)</option>
      <option value="starlight-v3 (previous v3)">starlight-v3 (previous v3)</option>
      <option value="starlight-rich">starlight-rich (softer wash)</option>
      <option value="original">Keep original end sky</option>
    </select>
  </div>

  <h3 style="margin:22px 0 4px;color:var(--amber)">3B. Boost Jet on v3 (14.0 s &amp; 13.6 s) — <code>final-tamed</code> vs untamed X-flare</h3>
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

  <h3 style="margin:22px 0 4px;color:var(--amber)">3C. Opening &amp; Side Camera Clips (Camera Round 3)</h3>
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

  <details style="margin-top:16px">
    <summary style="cursor:pointer;color:var(--amber);font-weight:600;padding:6px 0">Earlier v3 Firefly Look Stills (2.0 s &amp; 5.6 s — owner-snap + fizzle vs smolder-comet / ash-crust) ▾</summary>
    <div id="cmp-embers" style="margin-top:10px"></div>
  </details>
</section>

<!-- ==================== 4. ENGINE RING CINCH (BULB=0) & UPGRADED FEED TUBE ==================== -->
<section class="block featured" id="sec-engine">
  <div class="sec-head">
    <div>
      <h2><span class="sec-num">04</span>Engine Ring Cinch Only (<code>bulb=0</code>, Zero Tulip) &amp; Half-Comet Feed Tube</h2>
      <p class="sec-sub">Replaces the rejected tulip-bulb waist edits: <b>ONLY</b> the ribbed coupling drum between hull and tail pulls inward (<b>7% soft</b>, <b>11% mid</b>, <b>15% tight</b>, <code>swell: 0%</code>) while the classic Firefly rear glass bulb stays 100% untouched. Below: updated <b>half-comet / half-ember <code>feed.mp4</code></b> (craggy tumbling coals + razor-tapered golden comet tails inside clear quartz) and <b><code>vent-ring-cinch-mid.mp4</code></b>.</p>
    </div>
    <span class="badge b-rec">NEW UPGRADE · Classic Bulb Intact + Comet Feed</span>
  </div>
  <div id="cmp-engine"></div>
  <div class="grid-2" id="insert-videos"></div>
  <div class="vote-box">
    <div style="display:flex;flex-direction:column;gap:10px;width:100%">
      <div style="display:flex;flex-wrap:wrap;gap:12px;align-items:center;justify-content:space-between">
        <label for="v-engine">Vote — Engine Ring Cinch (bulb=0) &amp; Ringvent:</label>
        <select id="v-engine" data-vote="Engine Ring Cinch & Ringvent" data-rec="ring-cinch-mid (11%, bulb=0) + ring-ports + ring-leak + vent-ring-cinch-mid">
          <option value="">— Undecided —</option>
          <option value="ring-cinch-mid (11%, bulb=0) + ring-ports + ring-leak + vent-ring-cinch-mid">★ ring-cinch-mid (11%, classic bulb intact) + ports/leak + vent-ring-cinch-mid</option>
          <option value="ring-cinch-soft (7%, bulb=0) + ring-ports + ring-leak + vent-ring-cinch-mid">ring-cinch-soft (7%, subtle cinch, classic bulb intact) + ringvent</option>
          <option value="ring-cinch-tight (15%, bulb=0) + ring-ports + ring-leak + vent-ring-cinch-mid">ring-cinch-tight (15%, strong cinch, classic bulb intact) + ringvent</option>
          <option value="ring-cinch-mid (11%, bulb=0, no vent insert)">ring-cinch-mid (11%, no vent insert)</option>
          <option value="Keep original engine shape (today)">Keep original engine shape (today)</option>
        </select>
      </div>
      <div style="display:flex;flex-wrap:wrap;gap:12px;align-items:center;justify-content:space-between">
        <label for="v-inserts">Vote — Exterior Inserts (Comet Feed Tube &amp; Sign):</label>
        <select id="v-inserts" data-vote="Exterior Inserts" data-rec="Include upgraded comet-ember feed.mp4 + sign-2 (sign.mp4)">
          <option value="">— Undecided —</option>
          <option value="Include upgraded comet-ember feed.mp4 + sign-2 (sign.mp4)">★ Include upgraded half-comet/half-ember feed.mp4 + R3 sign-2 (sign.mp4)</option>
          <option value="Include sign-2 only (drop feed tube)">Include R3 sign-2 only (drop feed tube)</option>
          <option value="Include upgraded feed.mp4 only (keep R2 sign)">Include upgraded feed.mp4 + keep R2 sign</option>
          <option value="No exterior inserts">No exterior inserts</option>
        </select>
      </div>
    </div>
  </div>
</section>

<!-- ==================== 5. LIT BEAUTY COCKPIT (4-WAY SELECTOR) ==================== -->
<section class="block featured" id="sec-cockpit">
  <div class="sec-head">
    <div>
      <h2><span class="sec-num">05</span>Lit Beauty Cockpit Framing (4 Full-Res 1200×520 Candidates)</h2>
      <p class="sec-sub">Replaces the tiny grey clay thumbnails with 4 full-resolution lit beauty frames (<code>channel: 0</code>, frame 90): sealed lower bulkhead &amp; glareshield, glowing dinosaurs, scaled ghost hand gripping the 2.4× armed brass quadrant throttle, lit <code>bus=2</code> instruments, and clean starry planet-limb windscreen. Click any candidate or toggle A/B Split Compare below.</p>
    </div>
    <span class="badge b-rec">NEW UPGRADE · 4 Full-Res Lit Beauty Stills</span>
  </div>
  <div id="cockpit-selector"></div>
  <div class="vote-box">
    <label for="v-cockpit">Vote — Lit Beauty Cockpit Framing:</label>
    <select id="v-cockpit" data-vote="Cockpit Shot" data-rec="cockpit-low-hero (low close hero dash past dinosaurs & brass quadrant throttle)">
      <option value="">— Undecided —</option>
      <option value="cockpit-low-hero (low close hero dash past dinosaurs & brass quadrant throttle)">★ cockpit-low-hero (Low close hero dash past dinosaurs &amp; lit quadrant throttle)</option>
      <option value="cockpit-wide-R (wide set, over right shoulder)">cockpit-wide-R (Wide set, over right shoulder)</option>
      <option value="cockpit-wide-L (wide set, over left shoulder)">cockpit-wide-L (Wide set, over left shoulder clearing throttle &amp; CRT)</option>
      <option value="cockpit-tall-R (tall windscreen canopy, over right shoulder)">cockpit-tall-R (Tall canopy over right shoulder)</option>
      <option value="Keep Round 2 cockpit (skip new set)">Keep Round 2 cockpit (skip new set)</option>
      <option value="Drop cockpit insert">Drop cockpit insert</option>
    </select>
  </div>
</section>

<!-- ==================== 6. CINEMA PATH TRACER & PBR (LOCKED) ==================== -->
<section class="block" id="sec-cinema">
  <div class="sec-head">
    <div>
      <h2><span class="sec-num">06</span>Cinema Path Tracer &amp; PBR Stack — Pre-Marked User Lock</h2>
      <p class="sec-sub">Your settled Cinema defaults are pre-locked below: <b><code>aaa-chiaroscuro</code></b> lighting + <b><code>Enamel Clearcoat</code></b> + <b><code>Adaptive 8b</code></b> (16–96 spp, 8 bounces, 0 LOC in <code>crates/</code>). All interactive A/B controls, sample-count heatmap, and metrics remain live if you want to adjust.</p>
    </div>
    <span class="badge b-ok">✓ LOCKED: aaa-chiaroscuro + Clearcoat + Adaptive 8b</span>
  </div>

  <h3 style="margin:6px 0 4px;color:var(--amber)">6A. Adaptive Confidence Sampling (16–96 spp, 8 Bounces) &amp; Sample Heatmap</h3>
  <div id="cmp-raytracer"></div>
  <div id="raytracer-metrics" class="metrics"></div>

  <h3 style="margin:22px 0 4px;color:var(--amber)">6B. Cinema PBR Layer Isolation (Control vs Enamel Clearcoat vs MS-GGX / Iridescence)</h3>
  <div id="cmp-pbr"></div>
  <div id="pbr-table"></div>

  <details style="margin-top:16px">
    <summary style="cursor:pointer;color:var(--amber);font-weight:600;padding:6px 0">Compare against earlier Stock Cinema &amp; Simple Finish (ship_look lighting study) ▾</summary>
    <div id="cmp-shiplook" style="margin-top:10px"></div>
  </details>

  <div class="vote-box">
    <div style="display:flex;flex-direction:column;gap:10px;width:100%">
      <div style="display:flex;flex-wrap:wrap;gap:12px;align-items:center;justify-content:space-between">
        <label for="v-raytracer">Settled — Cinema Sampling (Adaptive 8b):</label>
        <select id="v-raytracer" data-vote="Raytracer Sampling" data-default="Adaptive 8b (16–96 spp, tol 0.015) [Locked]" data-rec="Adaptive 8b (16–96 spp, tol 0.015) [Locked]">
          <option value="">— Undecided —</option>
          <option value="Adaptive 8b (16–96 spp, tol 0.015) [Locked]">✓ Adaptive 8b (16–96 spp, 8 bounces, tol 0.015) — Locked</option>
          <option value="Adaptive 8b Hero 4K (24–160 spp, tol 0.012)">Adaptive 8b Hero 4K (24–160 spp, 8 bounces, tol 0.012)</option>
          <option value="Fixed 128 spp, 8 bounces (No early stop)">Fixed 128 spp · 8 bounces (No early stop)</option>
          <option value="Fixed 64 spp, 8 bounces">Fixed 64 spp · 8 bounces</option>
          <option value="Fixed 24 spp, 5 bounces (Old)">Old fixed 24 spp · 5 bounces</option>
        </select>
      </div>
      <div style="display:flex;flex-wrap:wrap;gap:12px;align-items:center;justify-content:space-between">
        <label for="v-lighting">Settled — Cinema Ship Lighting:</label>
        <select id="v-lighting" data-vote="Cinema Ship Lighting" data-default="aaa-chiaroscuro [Locked]" data-rec="aaa-chiaroscuro [Locked]">
          <option value="">— Undecided —</option>
          <option value="aaa-chiaroscuro [Locked]">✓ aaa-chiaroscuro (Neck 27.6×, Sign 1.80×) — Locked</option>
          <option value="simple-new-light">simple-new-light (quieter micro-wear + chiaroscuro)</option>
          <option value="sign-pocket">sign-pocket (softer shadow fill, Neck 15.5×)</option>
          <option value="baseline">Keep stock Cinema lighting</option>
        </select>
      </div>
      <div style="display:flex;flex-wrap:wrap;gap:12px;align-items:center;justify-content:space-between">
        <label for="v-pbr">Settled — Cinema PBR Shader Stack:</label>
        <select id="v-pbr" data-vote="Cinema PBR Stack" data-default="Enamel Clearcoat + Adaptive 8b [Locked]" data-rec="Enamel Clearcoat + Adaptive 8b [Locked]">
          <option value="">— Undecided —</option>
          <option value="Enamel Clearcoat + Adaptive 8b [Locked]">✓ Enamel Clearcoat (on Adaptive 8b) — Locked</option>
          <option value="MS-GGX + Enamel Clearcoat (no iridescence)">MS-GGX + Enamel Clearcoat (skip iridescence)</option>
          <option value="All Combined (MS-GGX + Thermal Iridescence + Enamel Clearcoat)">All Combined (MS-GGX + Thermal Iridescence + Enamel Clearcoat)</option>
          <option value="MS-GGX only">Multi-Scattering GGX only</option>
          <option value="Stock single-scatter GGX">Keep stock single-scatter GGX</option>
        </select>
      </div>
    </div>
  </div>
</section>

<!-- ==================== 7. AUDIO DIRECTION (HAND-OVER LOCKED) ==================== -->
<section class="block" id="sec-audio">
  <div class="sec-head">
    <div>
      <h2><span class="sec-num">07</span>Audio Direction — <code>Alien R3: 2. Hand-over</code> Pre-Locked</h2>
      <p class="sec-sub">Your chosen opening engine voice (<b><code>Alien R3: 2. Hand-over</code></b>, where Horn ducks cleanly underneath Beat on the GPU <code>crystal</code> shell) is pre-marked as locked. All alternate stems and Trapped-Bulb Exit Door stems remain auditionable inline below.</p>
    </div>
    <span class="badge b-ok">✓ LOCKED: Alien R3 · 2. Hand-over</span>
  </div>
  <h3 style="margin:6px 0 4px;color:var(--amber)">7A. Opening Engine Voice</h3>
  <div class="grid-3" id="audio-voice"></div>
  <div class="vote-box">
    <label for="v-voice">Settled — Opening Engine Voice:</label>
    <select id="v-voice" data-vote="Opening Engine Voice" data-default="Alien R3: 2. Hand-over (Horn ducks under Beat) [Locked]" data-rec="Alien R3: 2. Hand-over (Horn ducks under Beat) [Locked]">
      <option value="">— Undecided —</option>
      <option value="Alien R3: 2. Hand-over (Horn ducks under Beat) [Locked]">✓ Alien R3: 2. Hand-over (Horn ducks under Beat on crystal) — Locked</option>
      <option value="Alien R3: 1. Both (Horn + Beat on crystal)">Alien R3: 1. Both (Horn + Beat on crystal)</option>
      <option value="Alien R2: Bloom on crystal">Alien R2: Bloom on crystal</option>
      <option value="Alien R2: Breath on crystal filmbed">Alien R2: Breath on crystal filmbed</option>
      <option value="Fire Roar R3: pair m6">Fire Roar R3: Roar 0+1 pair m6</option>
      <option value="Fire Roar R3: pair m3">Fire Roar R3: Roar 0+1 pair m3</option>
      <option value="Fire Roar: reference roar-0">Fire Roar: reference roar-0</option>
    </select>
  </div>

  <h3 style="margin:20px 0 4px;color:var(--amber)">7B. Trapped-Bulb Exit Door (GPU <code>listen(..., gate)</code> on crystal)</h3>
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
      <span class="badge b-ok" id="bot-progress">0 / 16 locked</span>
      <input id="extra-notes" type="text" placeholder="Optional notes (e.g. tweak Dune LUT strength, ring-cinch angle, cockpit exposure…)" style="flex:1;min-width:200px;padding:7px 10px;border-radius:7px;border:1px solid var(--line);background:#141923;font-size:13.5px">
    </div>
    <div style="display:flex;gap:8px;flex-wrap:wrap">
      <button class="sticky-btn" id="btn-rec" type="button">Fill Recommended ★</button>
      <button class="sticky-btn" id="btn-toggle" type="button">Preview Spec</button>
      <button class="sticky-btn primary" id="btn-copy" type="button">Copy Final Bake Spec</button>
      <button class="sticky-btn" id="btn-reset" type="button">Reset to Locks</button>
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
  let camIdx = cfg.defaultCamIdx || 0;
  let leftKey = cfg.defaultLeft;
  let rightKey = cfg.defaultRight;
  let pos = 50;
  let loupeOn = false;

  const camBar = cfg.cameras && cfg.cameras.length > 1 ? (() => {
    const g = document.createElement('div');
    g.className = 'ctrl-group';
    g.innerHTML = '<span class="ctrl-lbl">' + (cfg.camLabel || 'View') + '</span>';
    cfg.cameras.forEach((c, idx) => {
      const b = document.createElement('button');
      b.type = 'button';
      b.className = 'pill' + (idx === camIdx ? ' active' : '');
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

// ---- 1. Inner Engine Start v4 (0-5s) ----
mountSplit('cmp-opening', {
  camLabel: 'Keyframe',
  cameras: DATA.openingTimes,
  defaultCamIdx: 1, // 2.0 s hero fix
  options: [
    { key: 'v3', label: 'Before (v3)' },
    { key: 'v4', label: '★ After (v4 Nailed)' },
  ],
  defaultLeft: 'v3',
  defaultRight: 'v4',
  getSrc: (cam, key) => DATA.openingAssets.stills[cam.id][key],
});

document.getElementById('opening-videos').innerHTML = [
  ['vid-open-v3', 'Before: opening-v3-before.mp4 (0–5 s)', 'Old chamber tuning under snappy owner-snap timing — drops near pitch-black with flat isolated dots at 2.0 s.', DATA.openingAssets.videos.v3],
  ['vid-open-v4', '★ After: opening-v4-nailed.mp4 (0–5 s)', 'Localized near-field amber-copper pools, dual-lobe anodized obsidian Fresnel rib streaks, 3D molten sparks, velvety obsidian chiaroscuro.', DATA.openingAssets.videos.v4],
].map(([id, t, p, src]) => '<div class="mitem"><h3>'+t+'</h3><p>'+p+'</p><video id="'+id+'" controls loop muted playsinline src="'+src+'"></video></div>').join('');

document.getElementById('btn-sync-opening').onclick = () => {
  const a = document.getElementById('vid-open-v3');
  const b = document.getElementById('vid-open-v4');
  a.currentTime = 0; b.currentTime = 0;
  a.play().catch(() => {}); b.play().catch(() => {});
};
document.getElementById('btn-pause-opening').onclick = () => {
  document.getElementById('vid-open-v3').pause();
  document.getElementById('vid-open-v4').pause();
};

// ---- 2. Dune Monolithic Neck & Dramatic Look ----
mountSplit('cmp-dune', {
  cameras: DATA.duneCams.map(c => ({ id: c, label: c })),
  options: DATA.duneVariants.map(v => ({ key: v.id, label: v.label })),
  defaultLeft: 'serenity-current',
  defaultRight: 'dune-monolith-neck',
  getSrc: (cam, key) => DATA.duneAssets[cam.id][key],
  onRender: (cam) => {
    const m = DATA.duneMetrics.cameras?.[cam.id] || {};
    const mesh = DATA.duneMetrics.mesh || {};
    const cur = m['serenity-current'] || {};
    const look = m['dune-look-only'] || {};
    const mono = m['dune-monolith-neck'] || {};
    const clutterPct = cur.grad_energy && mono.grad_energy
      ? ((1 - mono.grad_energy / cur.grad_energy) * 100).toFixed(1) + '%'
      : '—';
    const speedup = cur.ms && mono.ms ? (cur.ms / mono.ms).toFixed(2) + '×' : '—';
    document.getElementById('dune-metrics').innerHTML = [
      ['Neck Mesh Simplification', mesh.trianglesDelta ? mesh.trianglesDelta.toLocaleString() + ' tris' : '—', (mesh.verticesDelta ? mesh.verticesDelta.toLocaleString() + ' verts (-17.0%)' : '') + ' · hull/bulb/pods untouched'],
      ['Clutter Gradient Energy (' + cam.id + ')', mono.grad_energy ?? '—', 'vs ' + (cur.grad_energy ?? '—') + ' current (-' + clutterPct + ') · look-only ' + (look.grad_energy ?? '—')],
      ['Linear Contrast p95/p10', mono.lin_contrast_p95_p10 ? mono.lin_contrast_p95_p10 + ':1' : '—', 'Lifted slate toe ' + (mono.shadow_floor_rgb ? JSON.stringify(mono.shadow_floor_rgb) : '—') + ' (never digital black)'],
      ['GPU Render Time (' + cam.id + ')', mono.ms ? (mono.ms/1000).toFixed(1) + ' s' : '—', 'vs ' + (cur.ms ? (cur.ms/1000).toFixed(1) + ' s' : '—') + ' current (' + speedup + ') · geom Δ ' + (mono.pct_geom_changed_4 ?? '—') + '% px'],
    ].map(([k,v,s]) => '<div class="mcard"><div class="mk">'+k+'</div><div class="mv">'+v+'</div><div class="ms">'+s+'</div></div>').join('');

    const rows = DATA.duneVariants.map(v => {
      const r = m[v.id] || {};
      return '<tr><td><b>'+v.label+'</b></td>'
        + '<td class="num">'+(r.mean_luma ?? '—')+'</td>'
        + '<td class="num">'+(r.grad_energy ?? '—')+'</td>'
        + '<td class="num">'+(r.lin_contrast_p95_p10 ? r.lin_contrast_p95_p10+':1' : '—')+'</td>'
        + '<td class="num">'+(r.shadow_floor_rgb ? r.shadow_floor_rgb.join('/') : '—')+'</td>'
        + '<td class="num">'+(r.ms ? (r.ms/1000).toFixed(1)+'s' : '—')+'</td></tr>';
    }).join('');
    document.getElementById('dune-table').innerHTML =
      '<table class="tbl"><thead><tr><th>Variant ('+cam.id+')</th><th class="num">Mean Luma</th><th class="num">Clutter Grad</th><th class="num">Contrast p95/p10</th><th class="num">Shadow Toe RGB</th><th class="num">GPU Time</th></tr></thead><tbody>'+rows+'</tbody></table>';
  },
});

// ---- 3. End Sky v4 & Baseline v3 Film Deltas ----
const skyOpts = [
  { key: 'starlight-v4', label: '★ starlight-v4 (Full-Frame Milky Way)' },
  { key: 'starlight-v3', label: 'starlight-v3 (Previous v3)' },
  { key: 'starlight-rich', label: 'starlight-rich (Older)' },
  ...(DATA.v3Deltas.sky16.original ? [{ key: 'original', label: 'original sky (on v3)' }] : []),
];
mountSplit('cmp-sky', {
  cameras: [{ id: 'sky16', label: '16.0 s (Closing Sky)' }],
  options: skyOpts,
  defaultLeft: 'starlight-v3',
  defaultRight: 'starlight-v4',
  getSrc: (cam, key) => DATA.v3Deltas.sky16[key],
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

document.getElementById('cam-videos').innerHTML = [
  ['open-half.mp4 (Recommended Insert)', 'Arms 0.45 open, beside glass, rim spread — clean match for 8–10 s.', DATA.v3Deltas.videos.openHalf],
  ['open-wide.mp4', 'Arms 0.75 open — widest look into the glowing chamber.', DATA.v3Deltas.videos.openWide],
  ['open-little.mp4', 'Arms 0.20 open — subtler opening.', DATA.v3Deltas.videos.openLittle],
].map(([t,p,src]) => '<div class="mitem"><h3>'+t+'</h3><p>'+p+'</p><video controls loop muted playsinline src="'+src+'"></video></div>').join('');

const emberOpts = [
  { key: 'v3-fizzle', label: 'v3: owner-snap + fizzle' },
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

// ---- 4. Big Thick Butt-Collar Ring Cinch (t=0.776..1.014, bulb=0) & Bouncing Feed Tube ----
mountSplit('cmp-engine', {
  cameras: [
    { id: 'side', label: 'Side Profile (Thick Ring)' },
    { id: 't10.25', label: '10.25 s (Hero Flight)' },
    { id: 'ring-whole', label: 'Ring Whole (3/4)' },
    { id: 'ring-close', label: 'Marker-5 Ring Close' },
  ],
  options: [
    { key: 'today', label: 'today (original r=.562)' },
    { key: 'soft', label: 'thick-ring-soft (−9%, r=.510)' },
    { key: 'mid', label: '★ thick-ring-mid (−15%, r=.480)' },
    { key: 'tight', label: 'thick-ring-tight (−21%, r=.445)' },
  ],
  defaultLeft: 'today',
  defaultRight: 'mid',
  getSrc: (cam, key) => DATA.v3Deltas.engine[cam.id][key],
});

document.getElementById('insert-videos').innerHTML = [
  ['★ Rivets → Bouncing Half-Comet Feed Tube (feed.mp4)', 'UPGRADED: circular-billiard bouncing half-comet embers inside clear quartz glass — 6-segment history-traced curved comet tails bend cleanly around wall bounces and align strictly with real 3D velocity (zero sideways drift).', DATA.v3Deltas.videos.feed],
  ['★ Ring-Cinch-Mid Ringvent (vent-ring-cinch-mid.mp4)', 'NEW: 11% coupling-drum cinch (bulb=0, classic Firefly bulb 100% preserved) with staggered ember seam leaks.', DATA.v3Deltas.videos.ventCinchMid],
  ['SERENITY Nameplate (sign.mp4)', 'R3 sign-2: worn yellow-gold painted faces, brass bevel & rings, red disc. Steady contrast 44.1× linear / 9.27× display.', DATA.v3Deltas.videos.sign],
  ['Marker-5 Ringvent Close (vent-ring-close.mp4)', 'Macro seam accent shot.', DATA.v3Deltas.videos.ventClose],
].map(([t,p,src]) => '<div class="mitem"><h3>'+t+'</h3><p>'+p+'</p><video controls loop muted playsinline src="'+src+'"></video></div>').join('');

// ---- 5. Lit Beauty Cockpit Selector (+ Optional A/B Split) ----
(function mountCockpit() {
  const host = document.getElementById('cockpit-selector');
  const items = DATA.v3Deltas.cockpitBeauty;
  let activeId = 'cockpit-dual-wide-hero';
  let splitMode = false;

  const ctrl = document.createElement('div');
  ctrl.className = 'ctrl-row';
  ctrl.style.justifyContent = 'space-between';

  const gSel = document.createElement('div');
  gSel.className = 'ctrl-group';
  gSel.innerHTML = '<span class="ctrl-lbl">4-Way Framing</span>';
  items.forEach(it => {
    const b = document.createElement('button');
    b.type = 'button';
    b.className = 'pill';
    b.dataset.id = it.id;
    b.textContent = it.short;
    b.onclick = () => {
      activeId = it.id;
      if (splitMode) { splitMode = false; syncMode(); }
      renderSingle();
    };
    gSel.appendChild(b);
  });

  const gMode = document.createElement('div');
  gMode.className = 'ctrl-group';
  const bSplit = document.createElement('button');
  bSplit.type = 'button';
  bSplit.className = 'pill';
  bSplit.textContent = '⇄ A/B Split Any Two';
  bSplit.onclick = () => { splitMode = !splitMode; syncMode(); };
  gMode.appendChild(bSplit);

  ctrl.append(gSel, gMode);

  const singleWrap = document.createElement('div');
  const stage = document.createElement('div');
  stage.className = 'stage-single';
  const img = document.createElement('img');
  stage.appendChild(img);
  const cap = document.createElement('div');
  cap.className = 'stage-cap';
  singleWrap.append(stage, cap);

  const splitHost = document.createElement('div');
  splitHost.id = 'cmp-cockpit-split';
  splitHost.style.display = 'none';

  const thumbs = document.createElement('div');
  thumbs.className = 'thumb-grid-4';
  items.forEach(it => {
    const card = document.createElement('div');
    card.className = 'thumb-card';
    card.dataset.id = it.id;
    card.innerHTML = '<img src="'+it.src+'" alt="'+it.label+'"><div class="tc-title"><span>'+it.label+'</span><span style="color:var(--mute);font-size:11.5px">1200×520</span></div>';
    card.onclick = () => {
      activeId = it.id;
      if (splitMode) { splitMode = false; syncMode(); }
      renderSingle();
    };
    thumbs.appendChild(card);
  });

  host.append(ctrl, singleWrap, splitHost, thumbs);

  mountSplit('cmp-cockpit-split', {
    cameras: [{ id: 'beauty', label: 'Lit Beauty (f90)' }],
    options: items.map(it => ({ key: it.id, label: it.short })),
    defaultLeft: 'cockpit-wide-R',
    defaultRight: 'cockpit-low-hero',
    getSrc: (_cam, key) => (items.find(x => x.id === key) || items[0]).src,
  });

  function syncMode() {
    bSplit.classList.toggle('active', splitMode);
    singleWrap.style.display = splitMode ? 'none' : 'block';
    splitHost.style.display = splitMode ? 'block' : 'none';
  }

  function renderSingle() {
    const cur = items.find(x => x.id === activeId) || items[0];
    img.src = cur.src;
    img.alt = cur.label;
    cap.innerHTML = '<span><b>'+cur.label+'</b> — '+cur.desc+'</span><a href="'+cur.src+'" target="_blank">Open full 1200×520 PNG ↗</a>';
    gSel.querySelectorAll('.pill').forEach(b => b.classList.toggle('active', b.dataset.id === activeId));
    thumbs.querySelectorAll('.thumb-card').forEach(c => c.classList.toggle('active', c.dataset.id === activeId));
  }

  renderSingle();
})();

// ---- 6. Cinema Raytracer Adaptive + PBR (Locked) ----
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

mountSplit('cmp-pbr', {
  cameras: DATA.cameras.map(c => ({ id: c, label: c })),
  options: [
    { key: 'adaptive-96spp-8b', label: 'Control (Adaptive 96 · 8b)' },
    { key: 'pbr-clearcoat', label: '★ + Enamel Clearcoat (Locked)' },
    { key: 'pbr-ms-ggx', label: '+ Multi-Scatter GGX' },
    { key: 'pbr-iridescence', label: '+ Thermal Iridescence' },
    { key: 'cinema-hero-all', label: 'All Combined Hero' },
    { key: 'v3-cinema-24spp', label: 'Old 24 spp · 5b' },
  ],
  defaultLeft: 'adaptive-96spp-8b',
  defaultRight: 'pbr-clearcoat',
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
    { key: 'pbr-clearcoat', label: '★ Clearcoat + Adaptive 8b' },
    { key: 'cinema-hero-all', label: 'Cinema Hero All (96 spp)' },
  ],
  defaultLeft: 'baseline',
  defaultRight: 'pbr-clearcoat',
  getSrc: (cam, key) => DATA.shipLookAssets[cam.id][key],
});

// ---- 7. Audio Inline Audition (Hand-over Locked) ----
document.getElementById('audio-voice').innerHTML = [
  ['✓ Alien R3: 2. Hand-over (Locked)', 'USER LOCKED: Horn ducks cleanly underneath Beat on the GPU crystal shell.', DATA.v3Deltas.audio.alienHandover, true],
  ['Alien R3: 1. Both (Horn + Beat)', 'Horn + Beat layered simultaneously on crystal hum.', DATA.v3Deltas.audio.alienBoth, false],
  ['Alien R2: Bloom', 'Pluck removed, pure sustained swell on crystal.', DATA.v3Deltas.audio.alienBloom, false],
  ['Alien R2: Breath (Filmbed)', 'Organic alien breath bed on crystal.', DATA.v3Deltas.audio.alienBreath, false],
  ['Fire Roar R3: Pair m6', 'Roar 0+1 physical combustion pairing (-6 dB).', DATA.v3Deltas.audio.roarM6, false],
  ['Fire Roar R3: Pair m3', 'Roar 0+1 hotter pairing (-3 dB).', DATA.v3Deltas.audio.roarM3, false],
].map(([t,p,src,locked]) => '<div class="mitem'+(locked ? ' locked-card' : '')+'"><h3>'+t+'</h3><p>'+p+'</p><audio controls preload="none" src="'+src+'"></audio></div>').join('');

document.getElementById('audio-door').innerHTML = [
  ['★ Aperture Door (3.8–5.4 s, crystal film)', 'Gradual trapped-bulb exit attenuation with <120 Hz throat diffraction preserved.', DATA.v3Deltas.audio.doorAperture],
  ['Firm Door (4.75–4.93 s, -37.2 dB, crystal film)', 'Snappier enclosure seal right as camera clears throat.', DATA.v3Deltas.audio.doorFirm],
  ['Soft Door (5.46–5.81 s, crystal)', 'Later gentler rolloff.', DATA.v3Deltas.audio.doorSoft],
  ['Open (No Door Gate, crystal film)', 'Control without exit trapping.', DATA.v3Deltas.audio.doorOpen],
].map(([t,p,src]) => '<div class="mitem"><h3>'+t+'</h3><p>'+p+'</p><audio controls preload="none" src="'+src+'"></audio></div>').join('');

// ---- Voting State & Persistence ----
const STORE = 'serenity-review-v3-votes-v4';
const selects = [...document.querySelectorAll('select[data-vote]')];
const notesEl = document.getElementById('extra-notes');

function applyDefaults() {
  for (const s of selects) {
    s.value = s.dataset.default || '';
  }
}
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
  const lines = [
    'Serenity Final-Bake Locked Spec (from review-v3 Round 4):',
    '',
    '- Spread & Timing: rim + original timing (settled)',
    '- Planet: moonlit-clean (settled)',
  ];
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

applyDefaults();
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
  applyDefaults();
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
console.log(`Wrote ${outFile} (${(Buffer.byteLength(html) / 1024).toFixed(1)} KB, 0 missing assets)`)
