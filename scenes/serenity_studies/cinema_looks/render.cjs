#!/usr/bin/env node
// Cinema Dramatic Lighting & Film Print LUT study driver.
//   node scenes/serenity_studies/cinema_looks/render.cjs lint
//   node scenes/serenity_studies/cinema_looks/render.cjs list
//   node scenes/serenity_studies/cinema_looks/render.cjs render [--variant ...] [--camera ...] [--size WxH]
//   node scenes/serenity_studies/cinema_looks/render.cjs measure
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
const picks = require('../baseline/picks.js')
const stars = require('../stars/variants.js')
const planets = require('../planet/variants.js')
const sky = V.byName(stars, picks.find(p => p.row === 'sky').pick, 'sky')
const planet = V.byName(planets, picks.find(p => p.row === 'planet').pick, 'planet')
const rig = require('../../orbital_burn/fitted-lens.js')()
const assets = require('../../orbital_burn/fitted-assets.cjs')
const fittedTree = require('../../orbital_burn/fitted-tree.js')

const OUT = process.env.CINEMA_LOOKS_OUT || path.join(os.homedir(), 'git/loft/out/serenity-studies/cinema-looks')
const CACHE = path.join(OUT, '.cache')
const GRAPH = 'scenes/serenity_studies/cinema_looks/cinema.loft'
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
    batch: Number(process.env.CINEMA_LOOKS_BATCH || 6),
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
  walk('stdlib/post', false)
  walk('stdlib/planet', false)
  walk('stdlib/sampling', false)
  walk('stdlib/materials', false)
  walk('scenes/orbital_burn', false)
  walk('scenes/serenity_studies/ship_look', false)
  walk('scenes/serenity_studies/cinema_upgrades', false)
  walk('scenes/serenity_studies/cinema_looks', false)
  files.push('scenes/serenity_studies/baseline/limb.wgsl', 'scenes/serenity_studies/planet/planet-study.wgsl',
    'scenes/serenity_studies/jet/plumes.wgsl')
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

function packCinemaLens(cameraName, variant, time, size, channel = 0) {
  const [w, h] = size.split('x').map(Number)
  const pose = rig.pose(cameraName, time)
  pose.pass = 0
  pose.local = 0
  const lens = new Float32Array(104) // 26 vec4 rows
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
  // Rows 18 and 19 share the insert graph's sky/planet selection convention.
  lens[72] = stars.indexOf(sky)
  lens[76] = planet.id
  // Rows 20..25: dramatic lighting architecture, Cinema Print LUT, and Stage A Ship-Only AOV trim.
  lens.set(variant.lens20, 80)
  lens.set(variant.lens21, 84)
  lens.set(variant.lens22, 88)
  lens.set(variant.lens23 || [0, 0, 0, 0], 92)
  lens.set(variant.lens24 || [0, 0, 0, 0], 96)
  lens.set(variant.lens25 || [0, 0, 0, 0], 100)
  return { pose, lens, w, h }
}

function makeJob(variant, camera, opts, channel = 0) {
  const { pose, lens, w, h } = packCinemaLens(camera.name, variant, opts.time, opts.size, channel)
  const gear = rig.gearRows(pose.fold)
  const dials = rig.dials()
  const st = staticTables()
  const key = sha(sourceHash(), st.hashStr, lens, gear, dials, String(opts.time), opts.size, String(variant.samples))
  const png = path.join(mkdir(path.join(CACHE, 'frames')), `${variant.name}_${camera.name}_${opts.size}_${variant.samples}spp_${key}.png`)
  const outLink = path.join(mkdir(path.join(OUT, 'frames')), `${variant.name}_${camera.name}.png`)
  return {
    variant: variant.name,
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

function cmdLint() {
  console.log(`Checking graph: ${GRAPH}`)
  execFileSync(LOFT, ['check', '--json', GRAPH], { stdio: 'inherit' })
  if (!fs.existsSync(NAGA)) {
    console.warn(`naga not found at ${NAGA}; skipping WGSL expansion check`)
    return
  }
  const show = execFileSync(LOFT, ['show', GRAPH], { maxBuffer: 1 << 28 }).toString()
  const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'cinema-looks-naga-'))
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

function buildJobs(variants, cameras, opts) {
  const jobs = []
  for (const c of cameras) {
    for (const v of variants) jobs.push(makeJob(v, c, opts, 0))
  }
  return jobs
}

function cmdList(variants, cameras, opts) {
  const jobs = buildJobs(variants, cameras, opts)
  let cached = 0
  for (const j of jobs) {
    const ok = fs.existsSync(j.png)
    if (ok) cached++
    console.log(`  [${ok ? 'CACHED' : 'MISS  '}] ${j.variant.padEnd(24)} ${j.camera.padEnd(10)} ${String(j.samples).padStart(3)}spp d=${j.depth}`)
  }
  console.log(`\nSummary: ${cached}/${jobs.length} cached, ${jobs.length - cached} to render. (sky=${sky.name}, planet=${planet.name})`)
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
        '--set', `cinema_samples=${job.samples}`,
        '--time', String(job.time),
        '--out', tmpOut,
        '--preroll', job.preroll,
      ]
      for (const [k, f] of Object.entries(job.tables)) args.push('--table', `${k}=${f}`)
      const t0 = Date.now()
      execFileSync(LOFT, args, { stdio: ['ignore', 'ignore', 'inherit'] })
      const ms = Date.now() - t0
      fs.renameSync(tmpOut, job.png)
      fs.appendFileSync(path.join(CACHE, 'timings.jsonl'), JSON.stringify({
        variant: job.variant, camera: job.camera, size: job.size, samples: job.samples, depth: job.depth, ms,
      }) + '\n')
      console.log(`[${i + 1}/${jobs.length}] ${job.variant} ${job.camera} (${job.size} ${job.samples}spp d=${job.depth}) ${(ms / 1000).toFixed(1)}s`)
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
        variant: j.variant, camera: j.camera, time: j.time, size: j.size,
        samples: j.samples, depth: j.depth, pixels: j.pixels, preroll: j.preroll,
        png: j.png, outLink: j.outLink, tables,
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
  console.log(`Queued ${missing.length} frame(s) across ${chunks.length} GPU batch(es) via agent-build.`)
  for (const [bi, chunk] of chunks.entries()) {
    const bf = path.join(batchDir, `batch-${Date.now()}-${bi}.json`)
    fs.writeFileSync(bf, JSON.stringify(chunk, null, 2))
    const args = [
      '--gpu-burst', '--gpu-util', '50', '--mem', '1', '--max-minutes', '5', 'Cinema looks LUT batch',
      '--cpu-cores', '2', '--max-wait', '45',
      'node', path.relative(ROOT, __filename), '_batch', '--file', bf,
    ]
    if (opts.dryRun) console.log('DRY RUN:', AGENT_BUILD, args.join(' '))
    else execFileSync(AGENT_BUILD, args, { stdio: 'inherit' })
  }
}

function cmdMeasure(variants, cameras) {
  const py = `
import json, os, sys
import numpy as np
from PIL import Image

out_dir = sys.argv[1]
manifest = json.loads(sys.argv[2])
timings = {}
tfile = os.path.join(out_dir, '.cache', 'timings.jsonl')
if os.path.exists(tfile):
    for line in open(tfile):
        try:
            d = json.loads(line)
            timings[(d['variant'], d['camera'])] = d['ms']
        except Exception:
            pass

results = {'cameras': {}}
for cam in manifest['cameras']:
    cam_res = {}
    base_img = None
    for v in manifest['variants']:
        f = os.path.join(out_dir, 'frames', f"{v['name']}_{cam}.png")
        if not os.path.exists(f):
            continue
        arr = np.asarray(Image.open(f).convert('RGB'), dtype=np.float32)
        luma = 0.2126 * arr[..., 0] + 0.7152 * arr[..., 1] + 0.0722 * arr[..., 2]
        nz = luma[luma > 0.5]
        p05, p10, p50, p90, p99 = [float(np.percentile(nz, q)) for q in (5, 10, 50, 90, 99)] if len(nz) else [0]*5
        mx = arr.max(axis=2)
        mn = arr.min(axis=2)
        sat = np.where(mx > 6.0, (mx - mn) / np.maximum(mx, 1e-4), 0.0)
        sat_nz = sat[mx > 12.0]
        # Shadow floor RGB (median of darkest 5% nonzero pixels)
        sh_mask = (luma > 0.5) & (luma <= max(p05, 1.0))
        sh_rgb = [round(float(arr[..., c][sh_mask].mean()), 1) for c in range(3)] if sh_mask.any() else [0,0,0]
        rec = {
            'mean_luma': round(float(luma.mean()), 2),
            'p10': round(p10, 2),
            'p50': round(p50, 2),
            'p90': round(p90, 2),
            'p99': round(p99, 2),
            'depth_ratio': round(p90 / max(p10, 0.5), 2),
            'mean_sat': round(float(sat_nz.mean()), 3) if len(sat_nz) else 0.0,
            'p90_sat': round(float(np.percentile(sat_nz, 90)), 3) if len(sat_nz) else 0.0,
            'shadow_rgb': sh_rgb,
            'ms': timings.get((v['name'], cam)),
        }
        if base_img is None:
            base_img = arr
        else:
            diff = np.abs(arr - base_img)
            rec['mean_delta_rgb8'] = round(float(diff.mean()), 2)
        if cam == 'Registry':
            h, w, _ = arr.shape
            plate = luma[int(h*0.41):int(h*0.58), int(w*0.33):int(w*0.66)]
            ring = luma[int(h*0.26):int(h*0.72), int(w*0.18):int(w*0.82)]
            rec['sign_contrast'] = round(float(plate.mean() / max(ring.mean(), 1e-3)), 3)
        cam_res[v['name']] = rec
    results['cameras'][cam] = cam_res

out_json = os.path.join(out_dir, 'metrics.json')
with open(out_json, 'w') as fh:
    json.dump(results, fh, indent=2)
print(json.dumps(results, indent=2))
`
  const manifest = JSON.stringify({
    cameras: cameras.map(c => c.name),
    variants: variants.map(v => ({ name: v.name })),
  })
  execFileSync('uv', ['run', '--with', 'pillow', '--with', 'numpy', 'python', '-c', py, OUT, manifest], { stdio: 'inherit' })
}

const { cmd, opts, variants, cameras } = parseArgs(process.argv.slice(2))
if (cmd === 'lint') cmdLint()
else if (cmd === 'list') cmdList(variants, cameras, opts)
else if (cmd === 'render') cmdRender(variants, cameras, opts)
else if (cmd === '_batch') runBatchFile(opts.batchFile)
else if (cmd === 'measure') cmdMeasure(variants, cameras)
else throw Error(`Unknown command: ${cmd}`)
