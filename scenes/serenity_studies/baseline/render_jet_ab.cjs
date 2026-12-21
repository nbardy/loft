#!/usr/bin/env node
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
process.env.BASELINE_BATCH = process.env.BASELINE_BATCH || '64'

const b = require('./render.cjs')
const OUT_DIR = process.env.JET_AB_OUT || path.join(os.homedir(), 'git/loft/out/serenity-studies/helium-swarm/jet-end-sky')
fs.mkdirSync(OUT_DIR, { recursive: true })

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

main()
