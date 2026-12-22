#!/usr/bin/env node
// Render the Serenity Takeoff Rocket Blast Audio Study (pure CPU, <3 s):
//   - Preserves 0..12.76 s locked "Hand-over" crystal opening (smooth-aperture, dogs=false)
//   - Swaps ONLY the 12.88..18.00 s takeoff blast against the old whirr-buzz control
//   - Outputs 4 full 18 s 48 kHz stereo WAVs + 4 isolated takeoff stems
//   - Muxes all 4 audio tracks onto out/serenity-studies/astra-v4/jet-final-volumetric.mp4
//     (exact 12.80..15.30 s alignment: ignition at 0.20 s in clip = 13.00 s in film!)
//   - Runs audit_takeoff_audio.py for spectrograms, 4x true-peak, crest, band shares & skewness
//   - Publishes interactive audition page at out/serenity-studies/takeoff-audio/index.html
'use strict'
const fs = require('node:fs')
const path = require('node:path')
const {execFileSync} = require('node:child_process')

const HERE = __dirname
const ROOT = path.resolve(HERE, '../../..')
const commonDir = execFileSync('git', ['rev-parse', '--git-common-dir'], {cwd: ROOT}).toString().trim()
const PRIMARY = path.resolve(ROOT, commonDir, '..')
const rocket = require(path.join(HERE, 'rocket_takeoff.js'))
const RATE = rocket.RATE
const LENGTH = 18 * RATE

const OUT = path.join(PRIMARY, 'out/serenity-studies/takeoff-audio')
const BASE_WAV = path.join(PRIMARY, 'out/serenity-studies/helium-swarm/audio-mix/master-handover-smooth-aperture-nodoop.wav')
const JET_MP4 = fs.existsSync(path.join(PRIMARY, 'out/serenity-studies/jet-fibre3d/jet-final-fibre3d.mp4'))
  ? path.join(PRIMARY, 'out/serenity-studies/jet-fibre3d/jet-final-fibre3d.mp4')
  : path.join(PRIMARY, 'out/serenity-studies/astra-v4/jet-final-volumetric.mp4')
fs.mkdirSync(OUT, {recursive: true})

function readWav16(file) {
  const b = fs.readFileSync(file)
  let p = 12
  while (b.toString('latin1', p, p + 4) !== 'data') p += 8 + b.readUInt32LE(p + 4)
  const n = Math.floor(b.readUInt32LE(p + 4) / 4)
  const L = new Float32Array(n), R = new Float32Array(n)
  for (let i = 0; i < n; i++) {
    L[i] = b.readInt16LE(p + 8 + 4 * i) / 32768
    R[i] = b.readInt16LE(p + 10 + 4 * i) / 32768
  }
  return {L, R}
}

function writeWav16(file, L, R) {
  const n = L.length, buf = Buffer.alloc(44 + n * 4)
  buf.write('RIFF', 0); buf.writeUInt32LE(buf.length - 8, 4); buf.write('WAVEfmt ', 8)
  buf.writeUInt32LE(16, 16); buf.writeUInt16LE(1, 20); buf.writeUInt16LE(2, 22)
  buf.writeUInt32LE(RATE, 24); buf.writeUInt32LE(RATE * 4, 28); buf.writeUInt16LE(4, 32)
  buf.writeUInt16LE(16, 34); buf.write('data', 36); buf.writeUInt32LE(n * 4, 40)
  const q = x => Math.max(-32768, Math.min(32767, Math.round(x * 32767)))
  for (let i = 0; i < n; i++) {
    buf.writeInt16LE(q(L[i]), 44 + 4 * i)
    buf.writeInt16LE(q(R[i]), 46 + 4 * i)
  }
  fs.writeFileSync(file, buf)
}

function sliceStereo(L, R, t0, t1, fadeOutMs = 15) {
  const a = Math.round(t0 * RATE), b = Math.round(t1 * RATE)
  const oL = Float32Array.from(L.subarray(a, b))
  const oR = Float32Array.from(R.subarray(a, b))
  const f = Math.min(oL.length, Math.round(fadeOutMs * RATE / 1000))
  for (let i = 0; i < f; i++) {
    const g = 0.5 * (1 + Math.cos(Math.PI * (i + 1) / f))
    oL[oL.length - f + i] *= g
    oR[oR.length - f + i] *= g
  }
  return {L: oL, R: oR}
}

function muxClip(videoPath, wavPath, outMp4) {
  execFileSync('ffmpeg', [
    '-y', '-v', 'error',
    '-i', videoPath,
    '-i', wavPath,
    '-map', '0:v:0', '-map', '1:a:0',
    '-c:v', 'libx264', '-crf', '16', '-pix_fmt', 'yuv420p', '-movflags', '+faststart',
    '-c:a', 'aac', '-b:a', '192k', '-ar', '48000', '-ac', '2',
    '-shortest',
    outMp4,
  ], {stdio: 'inherit'})
}

function main() {
  if (!fs.existsSync(BASE_WAV)) throw new Error(`Missing base opening WAV: ${BASE_WAV}`)
  if (!fs.existsSync(JET_MP4)) throw new Error(`Missing volumetric jet clip: ${JET_MP4}`)

  const base = readWav16(BASE_WAV)
  const HUSH = Math.round(12.78 * RATE)

  const variants = [
    {
      id: 'before-whirr',
      label: 'Before (Old FM Whirr + Sine Chord)',
      what: 'Existing film.js takeoff: ascending 89→250 Hz FM synth whirr + D3/E4 sine chord + comb FDN ringing.',
      fullL: base.L,
      fullR: base.R,
    },
  ]

  for (const [id, cfg] of Object.entries(rocket.PRESETS)) {
    const tk = rocket.renderTakeoff(id, LENGTH)
    const fullL = new Float32Array(LENGTH)
    const fullR = new Float32Array(LENGTH)
    // Preserve 0..12.78 s locked Hand-over opening bit-exact, splice new rocket blast cleanly in the hush.
    for (let i = 0; i < HUSH; i++) {
      fullL[i] = base.L[i]
      fullR[i] = base.R[i]
    }
    for (let i = HUSH; i < LENGTH; i++) {
      fullL[i] = tk.L[i]
      fullR[i] = tk.R[i]
    }
    variants.push({id, label: cfg.label, what: cfg.what, fullL, fullR})
  }

  const manifest = []
  for (const v of variants) {
    const fullWav = path.join(OUT, `${v.id}-full18s.wav`)
    const clipWav = path.join(OUT, `${v.id}-takeoff-clip.wav`)
    const stemWav = path.join(OUT, `${v.id}-takeoff-5s.wav`)
    const mp4 = path.join(OUT, `${v.id}-volumetric.mp4`)

    writeWav16(fullWav, v.fullL, v.fullR)
    // Exact 12.80..15.30 s window matching jet-final-volumetric.mp4 (2.500 s, ignition at +0.20 s)
    const clip = sliceStereo(v.fullL, v.fullR, 12.80, 15.30)
    writeWav16(clipWav, clip.L, clip.R)
    // Full 5.0 s takeoff window (12.80..17.80 s) for isolated blast + tail audition & QA
    const stem = sliceStereo(v.fullL, v.fullR, 12.80, 17.80)
    writeWav16(stemWav, stem.L, stem.R)

    muxClip(JET_MP4, clipWav, mp4)
    manifest.push({
      id: v.id,
      label: v.label,
      what: v.what,
      fullWav: path.basename(fullWav),
      stemWav: path.basename(stemWav),
      mp4: path.basename(mp4),
    })
    console.log(`rendered ${v.id}: full18s + takeoff-5s + volumetric.mp4`)
  }

  const manifestPath = path.join(OUT, 'manifest.json')
  fs.writeFileSync(manifestPath, JSON.stringify({outDir: OUT, variants: manifest}, null, 2))

  // Run Python spectrogram + audio-sound-direction / volcanic-acoustics QA + HTML publisher.
  execFileSync('uv', [
    'run', '--offline', '-q', '--with', 'numpy', '--with', 'scipy', '--with', 'matplotlib',
    'python', '-I', path.join(HERE, 'audit_takeoff_audio.py'), manifestPath,
  ], {stdio: 'inherit'})
}

main()
