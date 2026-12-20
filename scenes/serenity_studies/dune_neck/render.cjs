#!/usr/bin/env node
// Dune Monolithic Neck & Dramatic Style study driver.
//   node scenes/serenity_studies/dune_neck/render.cjs lint
//   node scenes/serenity_studies/dune_neck/render.cjs bake
//   node scenes/serenity_studies/dune_neck/render.cjs list
//   node scenes/serenity_studies/dune_neck/render.cjs render [--variant ...] [--camera ...] [--size WxH]
//   node scenes/serenity_studies/dune_neck/render.cjs measure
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
const stockAssets = require('../../orbital_burn/fitted-assets.cjs')
const fittedTree = require('../../orbital_burn/fitted-tree.js')
const duneAssets = require('./dune_assets.cjs')

const OUT = process.env.DUNE_NECK_OUT || path.join(os.homedir(), 'git/loft/out/serenity-studies/dune-neck')
const CACHE = path.join(OUT, '.cache')
const GRAPH = 'scenes/serenity_studies/dune_neck/cinema.loft'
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

function parseArgs(argv) {
  const cmd = argv[0] || 'list'
  const opts = {
    variants: V.VARIANTS.map(v => v.name),
    cameras: V.CAMERAS.map(c => c.name),
    size: V.DEFAULTS.size,
    time: V.DEFAULTS.time,
    batch: Number(process.env.DUNE_NECK_BATCH || 6),
    dryRun: false,
    batchFile: null,
  }
  for (let i = 1; i < argv.length; i++) {
    const a = argv[i]
    if (a === '--variant') opts.variants = argv[++i].split(',').filter(Boolean)
    else if (a === '--camera') opts.cameras = argv[++i].split(',').filter(Boolean)
    else if (a === '--size') opts.size = argv[++i]
    else if (a === '--time') opts.time = Number(argv[++i])
    else if (a === '--batch') opts.batch = Number(argv[++i])
    else if (a === '--dry-run') opts.dryRun = true
    else if (a === '--file') opts.batchFile = argv[++i]
    else throw Error(`Unknown option: ${a}`)
  }
  const variants = opts.variants.map(n => V.byName(V.VARIANTS, n, 'variant'))
  const cameras = opts.cameras.map(n => V.byName(V.CAMERAS, n, 'camera'))
  return { cmd, opts, variants, cameras }
}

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
  walk('scenes/serenity_studies/dune_neck', false)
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

let cachedStock = null
function getStockTables() {
  if (cachedStock) return cachedStock
  const { hashes } = stockAssets.prepare()
  const dir = stockAssets.dir
  const tables = {}
  for (const k of ['Vertices', 'Corners', 'Stock', 'Chamber', 'Lamps']) {
    tables[k] = path.resolve(dir, `${k}.bin`)
  }
  const hashStr = sha(...['Vertices', 'Corners', 'Stock', 'Chamber', 'Lamps'].map(k => `${k}:${hashes[k]}`))
  return cachedStock = { dir, hashes, tables, hashStr }
}

let cachedDune = null
function getDuneTables() {
  if (cachedDune) return cachedDune
  const meta = duneAssets.prepareDune()
  const hashStr = sha(
    ...['Vertices', 'Corners', 'RealCorners', 'Lamps'].map(k => `${k}:${meta.hashes[k]}`),
    `Stock:${meta.stockHashes.Stock}`,
    `Chamber:${meta.stockHashes.Chamber}`
  )
  return cachedDune = { meta, tables: meta.tables, hashStr }
}

function stockTreeTable(gear) {
  const { dir, hashes } = getStockTables()
  const key = sha(hashes.Vertices, hashes.Corners, gear)
  const out = path.join(mkdir(path.join(CACHE, 'tree')), key + '.bin')
  if (fs.existsSync(out)) return out
  const prebuilt = path.resolve(dir, 'Tree.bin')
  const zeroGear = rig.gearRows(0)
  if (fs.existsSync(prebuilt) && sha(gear) === sha(zeroGear)) return prebuilt
  const load = (name, ArrayType) => {
    const b = fs.readFileSync(path.resolve(dir, `${name}.bin`))
    return new ArrayType(b.buffer, b.byteOffset, b.byteLength / 4)
  }
  const tree = fittedTree(load('Vertices', Float32Array), load('Corners', Uint32Array), gear)
  if (tree.length > 2900000 * 4) throw Error('Tree exceeds posed_mesh capacity (2900000)')
  fs.writeFileSync(out, tree)
  return out
}

function packLens(cameraName, variant, time, size, channel = 0) {
  const [w, h] = size.split('x').map(Number)
  const pose = rig.pose(cameraName, time)
  pose.pass = 0
  pose.local = 0
  const lens = new Float32Array(80) // 20 vec4f rows
  lens.set(rig.pack(pose, w, h))
  lens[1] = channel
  lens[2] = lens[3] = 0
  lens[47] = 1
  lens[48] = pose.aperture * 0.026
  lens[50] = variant.depth
  lens.set(variant.lens13, 52)
  lens.set(variant.lens14, 56)
  lens.set(variant.lens15, 60)
  lens.set(variant.lens16, 64)
  lens.set(variant.lens17, 68)
  lens.set(variant.lens18, 72)
  lens.set(variant.lens19, 76)
  return { pose, lens, w, h }
}

function makeJob(variant, camera, opts) {
  const { pose, lens, w, h } = packLens(camera.name, variant, opts.time, opts.size, 0)
  const gear = rig.gearRows(pose.fold)
  const dials = rig.dials()
  const meshInfo = variant.mesh === 'dune' ? getDuneTables() : getStockTables()
  const key = sha(sourceHash(), variant.mesh, meshInfo.hashStr, lens, gear, dials, String(opts.time), opts.size, String(variant.samples))
  const png = path.join(mkdir(path.join(CACHE, 'frames')), `${variant.name}_${camera.name}_${opts.size}_${variant.samples}spp_${key}.png`)
  const outLink = path.join(mkdir(path.join(OUT, 'frames')), `${variant.name}_${camera.name}.png`)
  return {
    variant: variant.name,
    mesh: variant.mesh,
    camera: camera.name,
    time: opts.time,
    size: opts.size,
    w,
    h,
    samples: variant.samples,
    depth: variant.depth,
    pixels: w * h,
    preroll: `collect=${rig.steps(opts.time) - 1}`,
    png,
    outLink,
    prepareFiles() {
      const tree = variant.mesh === 'dune'
        ? duneAssets.duneTreeFile(meshInfo.meta, gear)
        : stockTreeTable(gear)
      return {
        ...meshInfo.tables,
        Lens: writeBin('lens', lens),
        Dials: writeBin('dials', dials),
        Gear: writeBin('gear', gear),
        Tree: tree,
      }
    },
  }
}

function cmdLint() {
  console.log(`Checking graph: ${GRAPH}`)
  execFileSync(LOFT, ['check', GRAPH], { stdio: 'inherit' })
  if (!fs.existsSync(NAGA)) {
    throw Error(`naga not found at ${NAGA}; required to verify WGSL expansion`)
  }
  const show = execFileSync(LOFT, ['show', GRAPH], { maxBuffer: 1 << 28 }).toString()
  const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'dune-neck-naga-'))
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
  console.log(`OK: ${count} expanded WGSL modules passed loft check + naga with 0 errors.`)
}

function cmdBake() {
  const d = getDuneTables()
  const gear = rig.gearRows(0)
  duneAssets.duneTreeFile(d.meta, gear)
  console.log('Dune mesh stats:', JSON.stringify(d.meta.stats, null, 2))
}

function buildJobs(variants, cameras, opts) {
  const jobs = []
  for (const c of cameras) {
    for (const v of variants) jobs.push(makeJob(v, c, opts))
  }
  return jobs
}

function cmdList(variants, cameras, opts) {
  const jobs = buildJobs(variants, cameras, opts)
  let cached = 0
  for (const j of jobs) {
    const ok = fs.existsSync(j.png)
    if (ok) cached++
    console.log(`  [${ok ? 'CACHED' : 'MISS  '}] ${j.variant.padEnd(22)} ${j.mesh.padEnd(6)} ${j.camera.padEnd(8)} ${String(j.samples).padStart(3)}spp d=${j.depth}`)
  }
  console.log(`\nSummary: ${cached}/${jobs.length} cached, ${jobs.length - cached} to render.`)
}

function runBatchFile(batchFile) {
  const jobs = JSON.parse(fs.readFileSync(batchFile, 'utf8'))
  for (const [i, job] of jobs.entries()) {
    if (!fs.existsSync(job.png)) {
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
        variant: job.variant, mesh: job.mesh, camera: job.camera,
        size: job.size, samples: job.samples, depth: job.depth, ms,
      }) + '\n')
      console.log(`[${i + 1}/${jobs.length}] ${job.variant} (${job.mesh}) ${job.camera} (${job.size} ${job.samples}spp d=${job.depth}) ${(ms / 1000).toFixed(1)}s`)
    }
    fs.copyFileSync(job.png, job.outLink)
  }
}

function cmdRender(variants, cameras, opts) {
  cmdLint()
  const jobs = buildJobs(variants, cameras, opts)
  const missing = []
  for (const j of jobs) {
    if (fs.existsSync(j.png)) {
      fs.copyFileSync(j.png, j.outLink)
    } else {
      const tables = j.prepareFiles()
      missing.push({
        variant: j.variant, mesh: j.mesh, camera: j.camera,
        time: j.time, size: j.size, samples: j.samples, depth: j.depth,
        pixels: j.pixels, preroll: j.preroll, png: j.png, outLink: j.outLink, tables,
      })
    }
  }
  if (!missing.length) {
    console.log('All requested frames are already cached.')
    return
  }
  const batchDir = mkdir(path.join(CACHE, 'batches'))
  const chunks = []
  for (let i = 0; i < missing.length; i += opts.batch) chunks.push(missing.slice(i, i + opts.batch))
  console.log(`Queued ${missing.length} frame(s) across ${chunks.length} GPU batch(es) via agent-build --gpu-burst --mem 1 --max-minutes 5.`)
  for (const [bi, chunk] of chunks.entries()) {
    const bf = path.join(batchDir, `batch-${Date.now()}-${bi}.json`)
    fs.writeFileSync(bf, JSON.stringify(chunk, null, 2))
    const args = ['--gpu-burst', '--mem', '1', '--max-minutes', '5', 'Dune neck 3-way study', 'node', path.relative(ROOT, __filename), '_batch', '--file', bf]
    if (opts.dryRun) console.log('DRY RUN:', AGENT_BUILD, args.join(' '))
    else execFileSync(AGENT_BUILD, args, { stdio: 'inherit' })
  }
}

function cmdMeasure(variants, cameras) {
  const duneMeta = getDuneTables().meta
  const py = `
import json, os, sys
import numpy as np
from PIL import Image

out_dir = sys.argv[1]
manifest = json.loads(sys.argv[2])
mesh_stats = json.loads(sys.argv[3])
timings = {}
tfile = os.path.join(out_dir, '.cache', 'timings.jsonl')
if os.path.exists(tfile):
    for line in open(tfile):
        try:
            d = json.loads(line)
            timings[(d['variant'], d['camera'])] = d['ms']
        except Exception:
            pass

results = {'mesh': mesh_stats, 'cameras': {}}
for cam in manifest['cameras']:
    cam_res = {}
    imgs = {}
    for v in manifest['variants']:
        f = os.path.join(out_dir, 'frames', f"{v['name']}_{cam}.png")
        if not os.path.exists(f):
            continue
        arr = np.asarray(Image.open(f).convert('RGB'), dtype=np.float32)
        imgs[v['name']] = arr
        luma = 0.2126 * arr[..., 0] + 0.7152 * arr[..., 1] + 0.0722 * arr[..., 2]
        # High-frequency spatial gradient energy (measure of micro-clutter vs calm monolithic slabs)
        gx = np.abs(luma[:, 1:] - luma[:, :-1]).mean()
        gy = np.abs(luma[1:, :] - luma[:-1, :]).mean()
        p05, p10, p50, p90, p99 = [float(np.percentile(luma, q)) for q in (5, 10, 50, 90, 99)]
        # Linear contrast ratio estimate from sRGB percentiles
        lin = np.where(luma/255.0 <= 0.04045, (luma/255.0)/12.92, ((luma/255.0 + 0.055)/1.055)**2.4)
        lp10, lp95 = float(np.percentile(lin, 10)), float(np.percentile(lin, 95))
        rec = {
            'mean_luma': round(float(luma.mean()), 2),
            'p05': round(p05, 2),
            'p10': round(p10, 2),
            'p50': round(p50, 2),
            'p90': round(p90, 2),
            'p99': round(p99, 2),
            'shadow_floor_rgb': [round(float(np.percentile(arr[..., c], 2)), 1) for c in range(3)],
            'lin_contrast_p95_p10': round(lp95 / max(lp10, 1e-4), 1),
            'grad_energy': round(float(gx + gy), 2),
            'ms': timings.get((v['name'], cam)),
        }
        if 'serenity-current' in imgs and v['name'] != 'serenity-current':
            diff = np.abs(arr - imgs['serenity-current'])
            rec['delta_vs_current_rgb8'] = round(float(diff.mean()), 2)
        if 'dune-look-only' in imgs and v['name'] == 'dune-monolith-neck':
            diff = np.abs(arr - imgs['dune-look-only'])
            rec['delta_geom_only_rgb8'] = round(float(diff.mean()), 2)
            rec['pct_geom_changed_4'] = round(float((diff.max(axis=2) >= 4.0).mean() * 100.0), 2)
        cam_res[v['name']] = rec
    results['cameras'][cam] = cam_res

out_json = os.path.join(out_dir, 'metrics.json')
with open(out_json, 'w') as fh:
    json.dump(results, fh, indent=2)
print(json.dumps(results, indent=2))
`
  const manifest = JSON.stringify({
    cameras: cameras.map(c => c.name),
    variants: variants.map(v => ({ name: v.name, samples: v.samples })),
  })
  execFileSync('uv', ['run', '--with', 'pillow', '--with', 'numpy', 'python', '-c', py, OUT, manifest, JSON.stringify(duneMeta.stats)], { stdio: 'inherit' })
}

const { cmd, opts, variants, cameras } = parseArgs(process.argv.slice(2))
if (cmd === 'lint') cmdLint()
else if (cmd === 'bake') cmdBake()
else if (cmd === 'list') cmdList(variants, cameras, opts)
else if (cmd === 'render') cmdRender(variants, cameras, opts)
else if (cmd === '_batch') runBatchFile(opts.batchFile)
else if (cmd === 'measure') cmdMeasure(variants, cameras)
else throw Error(`Unknown command: ${cmd}`)
