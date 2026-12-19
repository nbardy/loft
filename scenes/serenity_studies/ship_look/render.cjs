#!/usr/bin/env node
// Ship look (Metal & Neck AAA Lighting) study driver.
//   node scenes/serenity_studies/ship_look/render.cjs list                   show variants, cameras, Lens[13..15], cache state (CPU)
//   node scenes/serenity_studies/ship_look/render.cjs lint                   loft check + naga validation of all expanded WGSL (CPU)
//   node scenes/serenity_studies/ship_look/render.cjs render [opts]          render missing frames via agent-build --gpu-share
//   node scenes/serenity_studies/ship_look/render.cjs measure [opts]         compute Neck shadow depth, Sign contrast, Flight stats (CPU)
//   node scenes/serenity_studies/ship_look/render.cjs page [opts]            build offline split-wipe comparison HTML (CPU)
//
// Options:
//   --variant NAME[,NAME...]   subset of variants (default: all 4)
//   --camera  NAME[,NAME...]   subset of cameras  (default: Neck,Registry,Flight)
//   --all-cameras              include Cover and Latch alongside Neck,Registry,Flight
//   --size    WxH              render dimensions (default: 1200x520)
//   --samples N                Cinema samples per pixel (default: 24)
//   --time    S                film timestamp in seconds (default: 10.25)
//   --hero                     2400x1040 at 64 spp
//   --batch   N                max frames per agent-build GPU slot (default: 12)
//   --dry-run                  print queued commands without invoking GPU
'use strict'
const fs = require('node:fs')
const path = require('node:path')
const os = require('node:os')
const { execFileSync } = require('node:child_process')
const { createHash } = require('node:crypto')

const HERE = __dirname
const ROOT = path.resolve(HERE, '../../..')
process.chdir(ROOT)

const V = require('./variants.js')
const rig = require('../../orbital_burn/fitted-lens.js')()
const assets = require('../../orbital_burn/fitted-assets.cjs')
const fittedTree = require('../../orbital_burn/fitted-tree.js')

const OUT = process.env.SHIP_LOOK_OUT || path.join(os.homedir(), 'git/loft/out/serenity-studies/ship-look')
const CACHE = path.join(OUT, '.cache')
const GRAPH = 'scenes/serenity_studies/ship_look/cinema.loft'
const LOFT = path.resolve(process.env.LOFT || 'target/lab/loft')
const AGENT_BUILD = path.join(os.homedir(), '.local/bin/agent-build')
const NAGA = process.env.NAGA || path.join(os.homedir(), '.cargo/bin/naga')

const mkdir = d => { fs.mkdirSync(d, { recursive: true }); return d }
const sha = (...parts) => {
  const h = createHash('sha256')
  for (const p of parts) {
    h.update(typeof p === 'string' ? p : Buffer.from(p.buffer || p, p.byteOffset || 0, p.byteLength))
  }
  return h.digest('hex').slice(0, 24)
}

// ---- CLI parsing --------------------------------------------------------------------------------
function parseArgs(argv) {
  const cmd = argv[0] || 'list'
  const opts = {
    variants: V.VARIANTS.map(v => v.name),
    cameras: V.CAMERAS.map(c => c.name),
    size: V.DEFAULTS.size,
    samples: V.DEFAULTS.samples,
    time: V.DEFAULTS.time,
    batch: Number(process.env.SHIP_LOOK_BATCH || 12),
    dryRun: false,
    batchFile: null,
  }
  const allCams = [...V.CAMERAS, ...V.EXTRA_CAMERAS]
  for (let i = 1; i < argv.length; i++) {
    const a = argv[i]
    if (a === '--variant') opts.variants = argv[++i].split(',').filter(Boolean)
    else if (a === '--camera') opts.cameras = argv[++i].split(',').filter(Boolean)
    else if (a === '--all-cameras') opts.cameras = allCams.map(c => c.name)
    else if (a === '--size') opts.size = argv[++i]
    else if (a === '--samples') opts.samples = Number(argv[++i])
    else if (a === '--time') opts.time = Number(argv[++i])
    else if (a === '--hero') { opts.size = V.DEFAULTS.heroSize; opts.samples = V.DEFAULTS.heroSamples }
    else if (a === '--batch') opts.batch = Number(argv[++i])
    else if (a === '--dry-run') opts.dryRun = true
    else if (a === '--file') opts.batchFile = argv[++i]
    else throw Error(`Unknown option: ${a}`)
  }
  if (!/^[1-9][0-9]*x[1-9][0-9]*$/.test(opts.size)) throw RangeError(`Invalid --size ${opts.size}`)
  if (!Number.isInteger(opts.samples) || opts.samples < 1 || opts.samples > 65536) throw RangeError(`Invalid --samples ${opts.samples}`)
  if (!Number.isFinite(opts.time) || opts.time < 0 || opts.time > 18) throw RangeError(`Invalid --time ${opts.time}`)
  const variants = opts.variants.map(n => V.byName(V.VARIANTS, n, 'variant'))
  const cameras = opts.cameras.map(n => V.byName(allCams, n, 'camera'))
  return { cmd, opts, variants, cameras }
}

// ---- Source hash & Cinema tables ----------------------------------------------------------------
let cachedSrcHash = null
function sourceHash() {
  if (cachedSrcHash) return cachedSrcHash
  const files = []
  const walk = (d, deep) => {
    for (const e of fs.readdirSync(d, { withFileTypes: true })) {
      const p = path.join(d, e.name)
      if (e.isDirectory()) { if (deep && e.name !== 'gen') walk(p, deep) }
      else if (/\.(wgsl|loft)$/.test(e.name)) files.push(p)
    }
  }
  walk('stdlib', true)
  walk('scenes/orbital_burn', false)
  walk('scenes/serenity_studies/ship_look', false)
  files.sort()
  const st = fs.statSync(LOFT)
  return cachedSrcHash = sha(
    ...files.map(f => f + '\0'),
    ...files.map(f => fs.readFileSync(f)),
    `${LOFT}:${st.size}:${st.mtimeMs}`
  )
}

function writeBin(kind, data) {
  const dir = mkdir(path.join(CACHE, kind))
  const file = path.join(dir, sha(data) + '.bin')
  if (!fs.existsSync(file)) fs.writeFileSync(file, data)
  return file
}

let cachedAssetInfo = null
function staticTables() {
  if (cachedAssetInfo) return cachedAssetInfo
  const { hashes } = assets.prepare()
  const dir = assets.dir
  const tables = {}
  for (const k of ['Vertices', 'Corners', 'Stock', 'Chamber', 'Lamps']) {
    tables[k] = path.resolve(dir, `${k}.bin`)
  }
  const hashStr = sha(...['Vertices', 'Corners', 'Stock', 'Chamber', 'Lamps'].map(k => `${k}:${hashes[k]}`))
  return cachedAssetInfo = { dir, hashes, tables, hashStr }
}

function treeTable(gear) {
  const { dir, hashes } = staticTables()
  const key = sha(hashes.Vertices, hashes.Corners, gear)
  const out = path.join(mkdir(path.join(CACHE, 'tree')), key + '.bin')
  if (fs.existsSync(out)) return out
  // Reuse prebuilt Tree.bin when fold==0 (the default gear pose) if it already exists in out/fitted-loft/.
  const prebuilt = path.resolve(dir, 'Tree.bin')
  const zeroGear = rig.gearRows(0)
  if (fs.existsSync(prebuilt) && sha(gear) === sha(zeroGear)) {
    return prebuilt
  }
  const load = (name, ArrayType) => {
    const b = fs.readFileSync(path.resolve(dir, `${name}.bin`))
    return new ArrayType(b.buffer, b.byteOffset, b.byteLength / 4)
  }
  const tree = fittedTree(load('Vertices', Float32Array), load('Corners', Uint32Array), gear)
  if (tree.length > 2900000 * 4) throw Error('Tree exceeds posed_mesh capacity (2900000)')
  fs.writeFileSync(out, tree)
  return out
}

function packCinemaLens(cameraName, variant, time, size) {
  const [w, h] = size.split('x').map(Number)
  const pose = rig.pose(cameraName, time)
  pose.pass = 0
  pose.local = 0
  const lens = new Float32Array(64)
  lens.set(rig.pack(pose, w, h))
  lens[2] = lens[3] = 0
  lens[47] = 1
  lens[48] = pose.aperture * 0.026
  lens[50] = 5
  lens.set(variant.lens13, 52)
  lens.set(variant.lens14, 56)
  lens.set(variant.lens15, 60)
  return { pose, lens, w, h }
}

function makeJob(variant, camera, opts) {
  const { pose, lens, w, h } = packCinemaLens(camera.name, variant, opts.time, opts.size)
  const gear = rig.gearRows(pose.fold)
  const dials = rig.dials()
  const st = staticTables()
  const key = sha(
    sourceHash(),
    st.hashStr,
    lens,
    gear,
    dials,
    String(opts.time),
    opts.size,
    String(opts.samples)
  )
  const png = path.join(mkdir(path.join(CACHE, 'frames')), `${variant.name}_${camera.name}_${opts.size}_${opts.samples}spp_${key}.png`)
  return {
    variant: variant.name,
    camera: camera.name,
    time: opts.time,
    size: opts.size,
    w,
    h,
    samples: opts.samples,
    pixels: w * h,
    preroll: `collect=${rig.steps(opts.time) - 1}`,
    lensRow: Array.from(lens),
    png,
    prepareFiles() {
      return {
        ...st.tables,
        Lens: writeBin('lens', lens),
        Dials: writeBin('dials', dials),
        Gear: writeBin('gear', gear),
        Tree: treeTable(gear),
      }
    },
  }
}

// ---- Lint (CPU-only: loft check + naga on every expanded WGSL module) ---------------------------
function cmdLint() {
  console.log(`Checking graph: ${GRAPH}`)
  execFileSync(LOFT, ['check', GRAPH], { stdio: 'inherit' })
  if (!fs.existsSync(NAGA)) {
    console.warn(`naga not found at ${NAGA}; skipping WGSL expansion check`)
    return
  }
  const show = execFileSync(LOFT, ['show', GRAPH], { maxBuffer: 1 << 28 }).toString()
  const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'ship-look-naga-'))
  const parts = show.split(/^\/\/ ===== module (\w+) =====$/m).slice(1)
  let count = 0
  try {
    for (let i = 0; i < parts.length; i += 2) {
      const name = parts[i], src = parts[i + 1]
      const file = path.join(tmp, `${name}.wgsl`)
      fs.writeFileSync(file, src)
      try {
        execFileSync(NAGA, [file], { stdio: 'pipe' })
      } catch (err) {
        throw Error(`naga rejected module ${name}:\n${err.stderr?.toString() || err.message}`)
      }
      count++
    }
  } finally {
    fs.rmSync(tmp, { recursive: true, force: true })
  }
  console.log(`OK: ${count} expanded WGSL modules passed naga with 0 errors.`)
}

// ---- List (CPU-only) ----------------------------------------------------------------------------
function cmdList(variants, cameras, opts) {
  console.log(`Output directory : ${OUT}`)
  console.log(`Graph            : ${GRAPH}`)
  console.log(`Render defaults  : ${opts.size}, ${opts.samples} spp, t = ${opts.time} s`)
  console.log('\nVariants (Lens[13..15]):')
  for (const v of variants) {
    console.log(`  ${v.name.padEnd(18)} L13=[${v.lens13.join(', ')}]  L14=[${v.lens14.join(', ')}]  L15=[${v.lens15.join(', ')}]`)
  }
  console.log('\nFrame matrix:')
  let cached = 0, total = 0
  for (const c of cameras) {
    for (const v of variants) {
      const job = makeJob(v, c, opts)
      const ok = fs.existsSync(job.png)
      if (ok) cached++
      total++
      console.log(`  [${ok ? 'CACHED' : 'MISS  '}] ${v.name.padEnd(18)} ${c.name.padEnd(10)} -> ${path.relative(OUT, job.png)}`)
    }
  }
  console.log(`\nSummary: ${cached}/${total} cached, ${total - cached} to render.`)
}

// ---- Render (GPU via agent-build --gpu-share) ---------------------------------------------------
function runBatchFile(batchFile) {
  const jobs = JSON.parse(fs.readFileSync(batchFile, 'utf8'))
  for (const [i, job] of jobs.entries()) {
    if (fs.existsSync(job.png)) continue
    const tmpOut = job.png + '.tmp.png'
    const args = [
      'render', GRAPH,
      '--size', job.size,
      '--set', `cinema_pixels=${job.pixels}`,
      '--time', String(job.time),
      '--out', tmpOut,
      '--preroll', job.preroll,
    ]
    if (job.samples > 1) args.push('--repeat', `open_exposure..expose_mesh=${job.samples}`)
    for (const [k, f] of Object.entries(job.tables)) args.push('--table', `${k}=${f}`)
    const t0 = Date.now()
    execFileSync(LOFT, args, { stdio: ['ignore', 'ignore', 'inherit'] })
    const ms = Date.now() - t0
    fs.renameSync(tmpOut, job.png)
    fs.appendFileSync(path.join(CACHE, 'timings.jsonl'), JSON.stringify({
      variant: job.variant, camera: job.camera, size: job.size, samples: job.samples, ms,
    }) + '\n')
    console.log(`[${i + 1}/${jobs.length}] ${job.variant} ${job.camera} (${job.size} ${job.samples}spp) ${(ms / 1000).toFixed(1)}s`)
  }
}

function cmdRender(variants, cameras, opts) {
  cmdLint()
  const missing = []
  for (const c of cameras) {
    for (const v of variants) {
      const job = makeJob(v, c, opts)
      if (!fs.existsSync(job.png)) {
        const tables = job.prepareFiles()
        missing.push({
          variant: job.variant, camera: job.camera, time: job.time, size: job.size,
          samples: job.samples, pixels: job.pixels, preroll: job.preroll, png: job.png, tables,
        })
      }
    }
  }
  if (!missing.length) {
    console.log('All requested frames are already cached.')
    return
  }
  const batchDir = mkdir(path.join(CACHE, 'batches'))
  const chunks = []
  for (let i = 0; i < missing.length; i += opts.batch) chunks.push(missing.slice(i, i + opts.batch))
  console.log(`Queued ${missing.length} frame(s) across ${chunks.length} GPU batch(es) via agent-build --gpu-share --mem 2.`)
  for (const [bi, chunk] of chunks.entries()) {
    const bf = path.join(batchDir, `batch-${Date.now()}-${bi}.json`)
    fs.writeFileSync(bf, JSON.stringify(chunk, null, 2))
    const args = ['--gpu-share', '--mem', '2', 'node', path.relative(ROOT, __filename), '_batch', '--file', bf]
    if (opts.dryRun) {
      console.log('DRY RUN:', AGENT_BUILD, args.join(' '))
    } else {
      execFileSync(AGENT_BUILD, args, { stdio: 'inherit' })
    }
  }
}

// ---- Measure (CPU-only: Neck shadow depth, Registry sign contrast, Flight balance) --------------
// Uses the exact same projected plate/ring polygon coordinates as ../inserts/page.cjs plateRegions().
function plateRegions(rows, w, h) {
  const side = -1
  const at = (x, y, d) => {
    const z = 1.049 - side * 0.001 * x
    return [side * (0.312 - 0.097 * (z - 0.8) + 0.001 * d), 0.351 * (z - 0.19) / 1.46 - 0.07 + 0.001 * y, z]
  }
  const eye = [rows[4], rows[5], rows[6]]
  const right = [rows[8], rows[9], rows[10]]
  const up = [rows[12], rows[13], rows[14]]
  const fwd = [rows[16], rows[17], rows[18]]
  const ex = rows[20], ey = rows[21]
  const px = p => {
    const q = p.map((v, i) => v - eye[i])
    const d = q[0] * fwd[0] + q[1] * fwd[1] + q[2] * fwd[2]
    const x = (q[0] * right[0] + q[1] * right[1] + q[2] * right[2]) / (d * ex)
    const y = (q[0] * up[0] + q[1] * up[1] + q[2] * up[2]) / (d * ey)
    return [(x * 0.5 + 0.5) * w, (0.5 - y * 0.5) * h]
  }
  const rect = (x0, y0, x1, y1, d) => [[x0, y0], [x1, y0], [x1, y1], [x0, y1]].map(([x, y]) => px(at(x, y, d)))
  return {
    plate: rect(-120, -73, 120, 60, 51),
    outer: rect(-200, -125, 200, 125, 31),
    inner: rect(-136, -85, 136, 85, 31),
    lamp: rect(-75, 60, 75, 170, 60),
    core: rect(-22, -22, 22, 22, 52),
    first: rect(-95, -17, -73, 17, 53),
    last: rect(70, -17, 92, 17, 53),
  }
}

const MEASURE_PY = `
import sys, json
import numpy as np
from PIL import Image, ImageDraw

items = json.loads(open(sys.argv[1]).read())
out = []
for it in items:
    im = np.asarray(Image.open(it['image']).convert('RGB'), dtype=np.float64)
    H, W = im.shape[:2]
    Yd = 0.2126 * im[:, :, 0] + 0.7152 * im[:, :, 1] + 0.0722 * im[:, :, 2]
    u = im / 255.0
    lin = np.where(u <= 0.04045, u / 12.92, ((u + 0.055) / 1.055) ** 2.4)
    Yl = 0.2126 * lin[:, :, 0] + 0.7152 * lin[:, :, 1] + 0.0722 * lin[:, :, 2]

    p10, p50, p90, p95 = [float(x) for x in np.percentile(Yd, [10, 50, 90, 95])]
    rec = dict(
        variant=it['variant'], camera=it['camera'], size=f'{W}x{H}',
        p10=round(p10, 2), p50=round(p50, 2), p90=round(p90, 2), p95=round(p95, 2),
        shadow_depth=round(p90 / max(p10, 1e-6), 2),
    )
    if it['camera'] == 'Neck':
        sx, sy = W / 2400.0, H / 1040.0
        for cname, (x, y, cw, ch) in [('hatches', (1098, 306, 500, 270)), ('neck_band', (390, 349, 1310, 332))]:
            sub = Yd[int(y*sy):int((y+ch)*sy), int(x*sx):int((x+cw)*sx)]
            cp10, cp50, cp90 = [float(v) for v in np.percentile(sub, [10, 50, 90])]
            rec[cname] = dict(p10=round(cp10, 2), p50=round(cp50, 2), p90=round(cp90, 2),
                              shadow_depth=round(cp90 / max(cp10, 1e-6), 2))
    if it['camera'] == 'Registry' and it.get('regions'):
        r = it['regions']
        def mask(polys):
            m = Image.new('L', (W, H), 0)
            d = ImageDraw.Draw(m)
            for poly, val in polys:
                d.polygon([tuple(pt) for pt in poly], fill=val)
            return np.asarray(m) > 0
        plate = mask([(r['plate'], 1), (r['lamp'], 0)])
        ring = mask([(r['outer'], 1), (r['inner'], 0), (r['lamp'], 0)])
        rec['sign_display_ratio'] = round(float(Yd[plate].mean() / max(Yd[ring].mean(), 1e-6)), 3)
        rec['sign_linear_ratio'] = round(float(Yl[plate].mean() / max(Yl[ring].mean(), 1e-6)), 3)
        rec['sign_plate_y'] = round(float(Yd[plate].mean()), 2)
        rec['sign_ring_y'] = round(float(Yd[ring].mean()), 2)
    out.append(rec)
print(json.dumps(out, indent=2))
`

function cmdMeasure(variants, cameras, opts) {
  const items = []
  for (const c of cameras) {
    for (const v of variants) {
      const job = makeJob(v, c, opts)
      if (!fs.existsSync(job.png)) continue
      const item = { variant: v.name, camera: c.name, image: job.png }
      if (c.name === 'Registry') item.regions = plateRegions(job.lensRow, job.w, job.h)
      items.push(item)
    }
  }
  if (!items.length) {
    console.log('No rendered frames found yet; run `render` first.')
    return []
  }
  const spec = path.join(mkdir(OUT), '.measure.json')
  fs.writeFileSync(spec, JSON.stringify(items))
  const raw = execFileSync('uv', ['run', '-q', '--with', 'pillow', '--with', 'numpy', 'python3', '-I', '-c', MEASURE_PY, spec], { encoding: 'utf8' })
  const rows = JSON.parse(raw)
  fs.writeFileSync(path.join(OUT, 'metrics.json'), JSON.stringify({ gates: V.GATES, rows }, null, 2))
  console.log('\n=== ship_look metrics ===')
  for (const r of rows) {
    if (r.camera === 'Neck') {
      const ok = r.shadow_depth >= V.GATES.neckShadowDepthMin ? 'PASS' : 'FAIL'
      console.log(`  [${ok}] ${r.variant.padEnd(18)} Neck     p10=${String(r.p10).padStart(5)} p50=${String(r.p50).padStart(5)} p90=${String(r.p90).padStart(6)} depth=${r.shadow_depth}x (hatches=${r.hatches.shadow_depth}x)`)
    } else if (r.camera === 'Registry') {
      const ok = r.sign_display_ratio >= V.GATES.signContrastMin ? 'PASS' : 'FAIL'
      console.log(`  [${ok}] ${r.variant.padEnd(18)} Registry plate=${String(r.sign_plate_y).padStart(5)} ring=${String(r.sign_ring_y).padStart(5)} display=${r.sign_display_ratio}x (linear=${r.sign_linear_ratio}x)`)
    } else {
      const ok = r.p50 >= V.GATES.flightMedianMin && r.p90 >= V.GATES.flightP90Min ? 'PASS' : 'WARN'
      console.log(`  [${ok}] ${r.variant.padEnd(18)} ${r.camera.padEnd(8)} p10=${String(r.p10).padStart(5)} p50=${String(r.p50).padStart(5)} p90=${String(r.p90).padStart(6)} depth=${r.shadow_depth}x`)
    }
  }
  return rows
}

// ---- Offline comparison HTML page (CPU-only) ----------------------------------------------------
function cmdPage(variants, cameras, opts) {
  const rows = cmdMeasure(variants, cameras, opts)
  const imgDir = mkdir(path.join(OUT, 'stills'))
  const manifest = {}
  for (const c of cameras) {
    manifest[c.name] = {}
    for (const v of variants) {
      const job = makeJob(v, c, opts)
      if (!fs.existsSync(job.png)) continue
      const rel = `stills/${v.name}-${c.name}.png`
      fs.copyFileSync(job.png, path.join(OUT, rel))
      manifest[c.name][v.name] = rel
    }
  }
  const byKey = (v, c) => rows.find(r => r.variant === v && r.camera === c)
  const tr = rows.map(r => {
    const extra = r.camera === 'Registry'
      ? `plate ${r.sign_plate_y} / ring ${r.sign_ring_y} = <b>${r.sign_display_ratio}x</b> (lin ${r.sign_linear_ratio}x)`
      : r.camera === 'Neck'
        ? `full <b>${r.shadow_depth}x</b> · hatches ${r.hatches.shadow_depth}x · band ${r.neck_band.shadow_depth}x`
        : `depth ${r.shadow_depth}x`
    return `<tr><td><code>${r.variant}</code></td><td>${r.camera}</td><td>${r.p10}</td><td>${r.p50}</td><td>${r.p90}</td><td>${extra}</td></tr>`
  }).join('\n')

  const html = `<!doctype html><html lang="en"><meta charset="utf-8"><meta name="viewport" content="width=device-width">
<title>Serenity · Ship Look (Metal &amp; Neck AAA Lighting Study)</title>
<style>
:root{color-scheme:dark;font:15px/1.5 -apple-system,system-ui,sans-serif;color:#eef0eb;background:#090d11;--warm:#ffd1a2}
*{box-sizing:border-box}body{max-width:1600px;margin:auto;padding:24px}
header,nav,section{display:flex;flex-wrap:wrap;gap:10px;align-items:center}header{justify-content:space-between;margin-bottom:14px}
small{font:12px ui-monospace,monospace;color:var(--warm);letter-spacing:.08em}h1,h2,p{margin:0}h2{margin:28px 0 10px;color:var(--warm);font-size:19px}
button,select{font:inherit;color:inherit;border:1px solid #323c46;border-radius:6px;background:#131920;padding:.4em .85em;cursor:pointer}
button[aria-pressed=true]{background:var(--warm);color:#171511;border-color:var(--warm)}
main{position:relative;margin:14px 0;overflow:hidden;aspect-ratio:30/13;background:#050709;--edge:50%;cursor:ew-resize;user-select:none;border-radius:6px}
main img{position:absolute;inset:0;width:100%;height:100%;object-fit:contain;pointer-events:none}
#leftImg{clip-path:inset(0 calc(100% - var(--edge)) 0 0)}
#seam{position:absolute;left:var(--edge);top:0;bottom:0;width:1px;background:#ffefdaaa}
main b{position:absolute;top:12px;padding:.35em .65em;font:12px ui-monospace,monospace;background:#090b0ed9;border-radius:4px}
#leftTag{left:12px}#rightTag{right:12px}
table{width:100%;border-collapse:collapse;margin-top:10px}th,td{text-align:left;padding:6px 10px;border-bottom:1px solid #1d252d;font-variant-numeric:tabular-nums}
th{color:#9eb0bd}code{color:#f0c994}
.grid{display:grid;grid-template-columns:repeat(auto-fit,minmax(340px,1fr));gap:12px;margin-top:12px}
figure{margin:0;background:#0f141a;border:1px solid #1e2730;border-radius:6px;overflow:hidden}
figure img{width:100%;display:block}figcaption{padding:8px 10px;font-size:13px;color:#b8c4cc}
</style>
<header><div><small>LOFT · CINEMA PATH TRACER · ${opts.size} · ${opts.samples} SPP · t=${opts.time}s</small><h1>Serenity · Ship Look &amp; Chiaroscuro Study</h1></div><nav id="cams"></nav></header>
<section>
  <label>Left: <select id="leftSel"></select></label>
  <label>Right: <select id="rightSel"></select></label>
  <input id="slide" type="range" min="0" max="100" value="50" step="0.1" style="flex:1;min-width:140px;accent-color:var(--warm)">
</section>
<main id="stage"><img id="rightImg" alt="Right"><img id="leftImg" alt="Left"><i id="seam"></i><b id="leftTag"></b><b id="rightTag"></b></main>
<h2>Metrics &amp; Gates (Neck shadow depth &ge; ${V.GATES.neckShadowDepthMin}x · Sign contrast &ge; ${V.GATES.signContrastMin}x)</h2>
<table><thead><tr><th>Variant</th><th>Camera</th><th>p10</th><th>p50</th><th>p90</th><th>Key Metric</th></tr></thead><tbody>${tr}</tbody></table>
<h2>All Variants</h2>
<div class="grid">${cameras.flatMap(c => variants.filter(v => manifest[c.name][v.name]).map(v => {
    const r = byKey(v.name, c.name)
    const note = r ? (c.name === 'Registry' ? `sign ${r.sign_display_ratio}x` : `depth ${r.shadow_depth}x (p10=${r.p10}, p90=${r.p90})`) : ''
    return `<figure><img src="${manifest[c.name][v.name]}" alt="${v.name} ${c.name}"><figcaption><b>${v.label}</b> · ${c.title} · ${note}</figcaption></figure>`
  })).join('\n')}</div>
<script>
const MANIFEST=${JSON.stringify(manifest)};
const VARIANTS=${JSON.stringify(variants.map(v => ({ name: v.name, label: v.label })))};
const CAMS=${JSON.stringify(cameras.map(c => ({ name: c.name, title: c.title })))};
const $=id=>document.getElementById(id);
let cam=CAMS[0].name;
for(const v of VARIANTS){$('leftSel').add(new Option(v.label,v.name));$('rightSel').add(new Option(v.label,v.name));}
$('leftSel').value='baseline'; $('rightSel').value=VARIANTS.find(v=>v.name==='aaa-chiaroscuro')?.name||VARIANTS[VARIANTS.length-1].name;
function setSplit(x){$('slide').value=x;$('stage').style.setProperty('--edge',x+'%');}
function draw(){
  const l=$('leftSel').value, r=$('rightSel').value;
  $('leftImg').src=MANIFEST[cam][l]||''; $('rightImg').src=MANIFEST[cam][r]||'';
  $('leftTag').textContent=l; $('rightTag').textContent=r;
  for(const b of $('cams').children)b.setAttribute('aria-pressed',b.dataset.cam===cam);
}
for(const c of CAMS){const b=document.createElement('button');b.textContent=c.title;b.dataset.cam=c.name;b.onclick=()=>{cam=c.name;draw();};$('cams').append(b);}
$('leftSel').onchange=$('rightSel').onchange=draw;
$('slide').oninput=e=>setSplit(e.target.value);
const drag=e=>{const r=$('stage').getBoundingClientRect();setSplit(Math.max(0,Math.min(100,100*(e.clientX-r.x)/r.width)));};
$('stage').onpointerdown=e=>{$('stage').setPointerCapture(e.pointerId);drag(e);};
$('stage').onpointermove=e=>{if($('stage').hasPointerCapture(e.pointerId))drag(e);};
draw();setSplit(50);
</script></html>`
  fs.writeFileSync(path.join(OUT, 'index.html'), html)
  console.log('Wrote page:', path.join(OUT, 'index.html'))
}

function main() {
  const { cmd, opts, variants, cameras } = parseArgs(process.argv.slice(2))
  if (cmd === 'list') cmdList(variants, cameras, opts)
  else if (cmd === 'lint') cmdLint()
  else if (cmd === 'render') cmdRender(variants, cameras, opts)
  else if (cmd === '_batch') runBatchFile(opts.batchFile)
  else if (cmd === 'measure') cmdMeasure(variants, cameras, opts)
  else if (cmd === 'page') cmdPage(variants, cameras, opts)
  else throw Error(`Unknown command "${cmd}". Use: list | lint | render | measure | page`)
}

if (require.main === module) main()
module.exports = { makeJob, packCinemaLens, plateRegions, OUT, CACHE, GRAPH }
