#!/usr/bin/env node
// --v4 renders final-volumetric beside final-staged. Optional --staged-manifest
// FILE reuses v3's lossless work/ignition/merged.json at the same clock.
// --v3 renders the three matched plates and the staged/tamed pair under astra-v3.
// Add --probe for seven small staged checks or --tamed-manifest FILE to reuse
// the original uncompressed 60-frame control from the previous run.
// Render the animated Boost Jet A/B comparison (12.8–15.3 s, 24 fps, 60 frames)
// comparing jet=final (untamed) vs jet=final-tamed over iss-night + starlight-v4,
// plus the 15.0–17.0 s end-sky transition (starlight-v4, 48 frames).
//
// Outputs strictly to OUT_DIR (default: ~/git/loft/out/serenity-studies/helium-swarm/jet-end-sky/).
// Uses baseline/render.cjs caching & agent-build --gpu-share scheduling.
'use strict'
const fs = require('node:fs')
const path = require('node:path')
const os = require('node:os')
const { execFileSync } = require('node:child_process')

const here = __dirname
process.env.LOFT = process.env.LOFT || path.join(os.homedir(), 'git/loft/target/lab/loft')
const review = ['v3','v4'].find(v => process.argv.includes('--'+v))
process.env.BASELINE_BATCH ||= review ? '18' : '64'
const reviewRoot = path.resolve(process.env.JET_AB_OUT || process.env.ASTRA_OUT ||
  path.join(os.homedir(), 'git/loft/out/serenity-studies/astra-'+review))
if (review) process.env.BASELINE_OUT = path.join(reviewRoot, 'work/jet')
const b = require('./render.cjs')
const OUT_DIR = process.env.JET_AB_OUT || path.join(os.homedir(), 'git/loft/out/serenity-studies/helium-swarm/jet-end-sky')
if (!review) fs.mkdirSync(OUT_DIR, { recursive: true })

const FPS = 24
const JET_T0 = 12.8
const JET_FRAMES = 60 // 12.8..15.3 s exclusive (2.5 s * 24 fps)
const SKY_T0 = 15.0
const SKY_FRAMES = 48 // 15.0..17.0 s exclusive (2.0 s * 24 fps; i=24 is exact 16.0 s)
const SIZE = process.env.JET_AB_SIZE || '1200x520'
const JET_UNTIL = b.SPANS.launch

function main() {
  const skipRender = process.argv.includes('--compose-only')
  const rUntamed = b.resolve({ jet: 'final' })
  const rTamed = b.resolve({ jet: 'final-tamed' })

  if (rUntamed.names.planet !== 'iss-night' || rUntamed.names.sky !== 'starlight-v4') {
    throw new Error(`Expected planet=iss-night & sky=starlight-v4, got planet=${rUntamed.names.planet} sky=${rUntamed.names.sky}`)
  }

  const jetTimes = Array.from({ length: JET_FRAMES }, (_, i) => Number((JET_T0 + i / FPS).toFixed(6)))
  const skyTimes = Array.from({ length: SKY_FRAMES }, (_, i) => Number((SKY_T0 + i / FPS).toFixed(6)))

  const untamedFrames = []
  const tamedFrames = []
  for (const t of jetTimes) {
    const fTamed = b.frame(rTamed, t, SIZE)
    tamedFrames.push(fTamed)
    // After jetUntil (14.81 s), jump() returns color unchanged so both variants are identical.
    const fUntamed = t >= JET_UNTIL ? fTamed : b.frame(rUntamed, t, SIZE)
    untamedFrames.push(fUntamed)
  }

  const compareTimes = [13.6, 14.2]
  const comparePairs = {}
  for (const t of compareTimes) {
    comparePairs[String(t)] = {
      untamed: b.frame(rUntamed, t, SIZE),
      tamed: b.frame(rTamed, t, SIZE),
    }
  }

  const skyFrames = skyTimes.map(t => b.frame(rTamed, t, SIZE))
  const sky16Frame = skyFrames[24] // 15.0 + 24/24 = 16.0 exactly

  if (!skipRender) {
    console.log(`Queuing jet A/B renders (${b.pending.length} uncached frames, batch=${process.env.BASELINE_BATCH})...`)
    console.log(`  LOFT=${process.env.LOFT}`)
    console.log(`  planet=${rUntamed.names.planet} (id=${rUntamed.planetId}), sky=${rUntamed.names.sky} (idx=${rUntamed.starsIdx}), jetUntil=${JET_UNTIL}`)
    b.flush('jet-ab')
  } else if (b.pending.length) {
    throw new Error(`--compose-only requested, but ${b.pending.length} frames are missing from cache`)
  }

  const manifest = {
    fps: FPS,
    size: SIZE,
    jetUntil: JET_UNTIL,
    picksUntamed: rUntamed.names,
    picksTamed: rTamed.names,
    planetId: rUntamed.planetId,
    starsIdx: rUntamed.starsIdx,
    jetTimes,
    untamedFrames,
    tamedFrames,
    comparePairs,
    skyTimes,
    skyFrames,
    sky16Frame,
    outDir: OUT_DIR,
  }
  const manifestPath = path.join(OUT_DIR, '.manifest.json')
  fs.writeFileSync(manifestPath, JSON.stringify(manifest, null, 2))
  console.log(`Wrote manifest: ${manifestPath}`)

  execFileSync(
    'uv',
    ['run', '-q', '--with', 'pillow', '--with', 'numpy', 'python', '-I', path.join(here, 'compose_jet_ab.py'), manifestPath],
    { stdio: 'inherit' },
  )
}

function volumetric() {
  const v4 = b.resolve({ jet: 'final-volumetric' })
  const v3 = b.resolve({ jet: 'final-staged' })
  const reuse = process.argv.indexOf('--staged-manifest')
  const control = reuse < 0 ? null : JSON.parse(fs.readFileSync(process.argv[reuse + 1], 'utf8'))
  if (control && (control.fps !== FPS || control.frames.length !== JET_FRAMES ||
      control.frames.some(({t, staged}, i) => Math.abs(t-JET_T0-i/FPS) > 1e-6 || !fs.existsSync(staged)))) {
    throw Error('Mismatched staged control')
  }
  const stills = {}
  for (const t of [13.2, 13.8, 14.2, 14.7]) stills[`jet-${t}s-v4.png`] = b.frame(v4, t, '2400x1040')
  const frames = Array.from({length:JET_FRAMES}, (_,i) => {
    const t = Number((JET_T0 + i / FPS).toFixed(6))
    const staged = control ? control.frames[i].staged : b.frame(v3, t, SIZE)
    // Both handlers dispatch the same pilot flame up to ignition.
    return {t, staged, volumetric: t <= 12.96 ? staged : b.frame(v4, t, SIZE)}
  })
  compose('volumetric', stills, frames)
}

function staged() {
  const probe = process.argv.includes('--probe')
  const times = [13.2, 13.6, 13.8, 14.2, 14.6, 14.7]
  const stills = {}
  const v3 = b.resolve({ jet: 'final-staged' })
  const tamed = b.resolve({ jet: 'final-tamed' })
  const original = b.resolve({ jet: 'final' })
  for (const [name, pick] of Object.entries(probe ? {v3} : {v3, 'final-tamed': tamed, final: original})) {
    for (const t of probe ? [...times, 15.3] : times) {
      stills[`jet-${t}s-${name}.png`] = b.frame(pick, t, probe ? SIZE : '2400x1040')
    }
  }
  const frames = []
  const reuse = process.argv.indexOf('--tamed-manifest')
  if (!probe && reuse >= 0) {
    const m = JSON.parse(fs.readFileSync(process.argv[reuse + 1], 'utf8'))
    if (m.size !== SIZE || m.fps !== FPS || m.picksTamed.jet !== 'final-tamed' ||
        m.planetId !== tamed.planetId || m.starsIdx !== tamed.starsIdx ||
        m.tamedFrames.length !== JET_FRAMES || m.jetTimes.length !== JET_FRAMES ||
        m.jetTimes.some((t,i) => Math.abs(t-JET_T0-i/FPS) > 1e-6) ||
        m.tamedFrames.some(f => !fs.existsSync(f))) throw Error('Mismatched tamed control')
    for (const [i,t] of m.jetTimes.entries()) {
      // Before ignition both dispatchers evaluate gasOriginal.
      const control = m.tamedFrames[i]
      frames.push({t, staged: t < 13 ? control : b.frame(v3, t, SIZE), tamed: control})
    }
  } else if (!probe) {
    for (let i = 0; i < JET_FRAMES; i++) {
      const t = Number((JET_T0 + i / FPS).toFixed(6))
      frames.push({t, staged: b.frame(v3, t, SIZE), tamed: b.frame(tamed, t, SIZE)})
    }
  }
  compose(probe ? 'probe' : 'staged', stills, frames)
}

function compose(name, stills, frames) {
  const work = process.env.BASELINE_OUT
  const manifest = path.join(work, name+'.json')
  fs.mkdirSync(work, {recursive: true})
  fs.writeFileSync(manifest, JSON.stringify({outDir:reviewRoot, review, stills, frames, fps: FPS}, null, 2))
  b.flush('jet-'+name)
  execFileSync(path.join(os.homedir(),'.local/bin/agent-build'), ['--light', '--cpu-cores', '2',
    'uv', 'run', '-q', '--with', 'pillow', '--with', 'numpy', 'python', '-I',
    path.join(here, 'compose_jet_ab.py'), manifest], {stdio: 'inherit'})
}

if (review === 'v4') volumetric()
else if (review === 'v3') staged()
else main()
