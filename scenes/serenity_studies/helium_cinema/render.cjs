#!/usr/bin/env node
// Helium Cinema Hero look-dev study driver.
// Orbital single-key proof (writes cinema-*.png under astra-synthesis/stills)
//   node scenes/serenity_studies/helium_cinema/render.cjs render --variant astra --camera Flight,Neck,Cover
//   node scenes/serenity_studies/helium_cinema/render.cjs lint
//   node scenes/serenity_studies/helium_cinema/render.cjs list
//   node scenes/serenity_studies/helium_cinema/render.cjs render [--variant ...] [--camera ...] [--size WxH]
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
const planet = V.byName(planets, process.env.HELIUM_PLANET || 'iss-night-helium', 'planet')
const rig = require('../../orbital_burn/fitted-lens.js')()
const assets = require('../../orbital_burn/fitted-assets.cjs')
const fittedTree = require('../../orbital_burn/fitted-tree.js')

const GRAPH = 'scenes/serenity_studies/helium_cinema/cinema.loft'
const LOFT = path.resolve(process.env.LOFT || '/Users/nicholasbardy/git/loft/target/lab/loft')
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
    batch: Number(process.env.HELIUM_CINEMA_BATCH || 8),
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
  const variants = opts.variants.map(n => V.byName([...V.VARIANTS, V.ASTRA], n, 'variant'))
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
  walk('scenes/serenity_studies/ship_look', false)
  walk('scenes/serenity_studies/helium_cinema', false)
  walk('scenes/serenity_studies/astra_cinema', false)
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

function packCinemaLens(cameraName, variant, time, size) {
  const [w, h] = size.split('x').map(Number)
  const pose = rig.pose(cameraName, time)
  pose.pass = 0
  pose.local = 0
  const lens = new Float32Array(96)
  lens.set(rig.pack(pose, w, h))
  lens[1] = 0
  lens[2] = lens[3] = 0
  lens[47] = 1
  lens[48] = pose.aperture * 0.026
  if (variant.sun) {
    const length = Math.hypot(...variant.sun)
    lens.set(variant.sun.map(x => x / length), 24)
    // Keep the original focus plane. A finite entrance pupil softens distant
    // city lights while preserving sharp silhouettes on the focused hull.
    lens[48] = Math.max(lens[48], pose.range * .00106)
  }
  lens[50] = variant.depth
  lens.set(variant.lens13, 52)
  lens.set(variant.lens14, 56)
  lens.set(variant.lens15, 60)
  lens.set(variant.lens16, 64)
  lens.set(variant.lens17, 68)
  // Pin both catalogs for the proof even if the baseline picks move.
  lens[72] = stars.indexOf(variant.sky ? V.byName(stars, variant.sky, 'sky') : sky)
  lens[76] = variant.planet ? V.byName(planets, variant.planet, 'planet').id : planet.id
  // Lens[20..22] carry Helium Cinema look-dev controls (no collision!).
  lens.set(variant.lens20, 80)
  lens.set(variant.lens21, 84)
  lens.set(variant.lens22, 88)
  return { pose, lens, w, h }
}

function makeJob(variant, camera, opts) {
  const { pose, lens, w, h } = packCinemaLens(camera.name, variant, opts.time, opts.size)
  const gear = rig.gearRows(pose.fold)
  const dials = rig.dials()
  const st = staticTables()
  const key = sha(sourceHash(), st.hashStr, lens, gear, dials, String(opts.time), opts.size, String(variant.samples))
  const png = path.join(mkdir(path.join(CACHE, 'frames')), `${variant.name}_${camera.name}_${opts.size}_${variant.samples}spp_${key}.png`)
  const outLink = path.join(mkdir(OUT), variant === V.ASTRA ? `cinema-${camera.name}.png` : `${variant.name}_${camera.name}.png`)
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
  console.log(`Checking graph: ${GRAPH} (sky=${sky.name})`)
  execFileSync(LOFT, ['check', GRAPH], { stdio: 'inherit' })
  if (!fs.existsSync(NAGA)) {
    console.warn(`naga not found at ${NAGA}; skipping WGSL expansion check`)
    return
  }
  const show = execFileSync(LOFT, ['show', GRAPH], { maxBuffer: 1 << 28 }).toString()
  const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'helium-cinema-naga-'))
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

function cmdList(variants, cameras, opts) {
  for (const c of cameras) {
    for (const v of variants) {
      const j = makeJob(v, c, opts)
      console.log(`  [${fs.existsSync(j.png) ? 'CACHED' : 'MISS  '}] ${v.name.padEnd(16)} ${c.name.padEnd(8)} ${opts.size} ${String(v.samples).padStart(3)}spp d=${v.depth}`)
    }
  }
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
  const missing = []
  for (const c of cameras) {
    for (const v of variants) {
      const j = makeJob(v, c, opts)
      if (fs.existsSync(j.png)) {
        fs.copyFileSync(j.png, j.outLink)
      } else {
        missing.push({
          variant: j.variant, camera: j.camera, time: j.time, size: j.size,
          samples: j.samples, depth: j.depth, pixels: j.pixels, preroll: j.preroll,
          png: j.png, outLink: j.outLink, tables: j.prepareFiles(),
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
  console.log(`Queued ${missing.length} frame(s) across ${chunks.length} GPU batch(es) via agent-build.`)
  for (const [bi, chunk] of chunks.entries()) {
    const bf = path.join(batchDir, `batch-${Date.now()}-${bi}.json`)
    fs.writeFileSync(bf, JSON.stringify(chunk, null, 2))
    const args = ['--gpu-burst', '--gpu-util', '50', '--cpu-cores', '2', '--mem', '1', '--max-wait', '45', '--max-minutes', '5',
      'Helium Cinema Hero batch', 'node', path.relative(ROOT, __filename), '_batch', '--file', bf]
    if (opts.dryRun) console.log('DRY RUN:', AGENT_BUILD, args.join(' '))
    else execFileSync(AGENT_BUILD, args, { stdio: 'inherit', env: { ...process.env, HELIUM_CINEMA_OUT: OUT } })
  }
}

const { cmd, opts, variants, cameras } = parseArgs(process.argv.slice(2))
const OUT = process.env.HELIUM_CINEMA_OUT || path.join('/Users/nicholasbardy/git/loft/out/serenity-studies',
  variants.includes(V.ASTRA) ? 'astra-synthesis/stills' : 'helium-swarm/cinema-ship')
const CACHE = path.join(OUT, '.cache')
if (cmd === 'lint') cmdLint()
else if (cmd === 'list') cmdList(variants, cameras, opts)
else if (cmd === 'render') cmdRender(variants, cameras, opts)
else if (cmd === '_batch') runBatchFile(opts.batchFile)
else throw Error(`Unknown command: ${cmd}`)
