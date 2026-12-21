#!/usr/bin/env node
// Score the cut. One command builds the sound for a picture from a timeline file the picture's author can update:
//   node scenes/serenity_studies/sound/engine/cut/score.js [--timeline FILE] [--picture FILE] [--chamber STEM] [--out DIR] [--solve]
// Reads timeline.json (README.md), bakes what is missing on the GPU (the interior stem is keyed by everything that reaches the scene,
// so a cue moved in the timeline bakes once; the chamber stem is the film's 13 s opening and does not depend on the timeline),
// assembles, and writes OUT/<picture>-scored.wav (16-bit, 48 kHz) and OUT/<picture>-scored.mp4 (picture copied, AAC 192k).
//   --solve   find interior_gain_db (insert span 8 LU below the opening's 0 to 5 s), print it, write nothing: put it in the timeline.
// The film's own stems are rendered once (film.js renderRest, engines/fizz.js, bakeOriginal) and cached under OUT/cut/cache.
const fs = require('node:fs'), path = require('node:path'), os = require('node:os'), crypto = require('node:crypto')
const {execFileSync} = require('node:child_process')
const T = require('./timeline.js'), driver = require('./driver.js')

const HERE = __dirname, ENGINE = path.join(HERE, '..'), STUDY = path.join(ENGINE, '..'), ROOT = driver.ROOT
const film = require(path.join(STUDY, 'film.js'))
const {RATE, LENGTH, rise} = film
const OUT = driver.OUT, CUT_OUT = path.join(OUT, 'cut'), CACHE = path.join(CUT_OUT, 'cache')
const PRIMARY = path.resolve(execFileSync('git', ['rev-parse', '--git-common-dir'], {cwd: HERE}).toString().trim(), '..')
const REPLAY = path.join(PRIMARY, 'out/fitted-loft/replay.json')
fs.mkdirSync(CACHE, {recursive: true})

const sha = (...parts) => {
  const h = crypto.createHash('sha256')
  for (const p of parts) h.update(Buffer.isBuffer(p) ? p : typeof p === 'string' ? p : JSON.stringify(p)), h.update('\0')
  return h.digest('hex')
}
const db = x => 20 * Math.log10(Math.max(x, 1e-30))
// Raised-cosine ramp 0 to 1 over x in [0, 1].
const ramp = x => x <= 0 ? 0 : x >= 1 ? 1 : 0.5 - 0.5 * Math.cos(Math.PI * x)

// ---- WAV (page.js readWav, writeWav) ----
function readWav(file) {
  const b = fs.readFileSync(file)
  if (b.toString('latin1', 0, 4) !== 'RIFF' || b.toString('latin1', 8, 12) !== 'WAVE') throw Error(`${file}: not a RIFF/WAVE file`)
  let fmt = null, data = null
  for (let p = 12; p + 8 <= b.length;) {
    const id = b.toString('latin1', p, p + 4), size = b.readUInt32LE(p + 4), body = p + 8
    if (id === 'fmt ') {
      let tag = b.readUInt16LE(body)
      if (tag === 0xFFFE) tag = b.readUInt16LE(body + 24)
      fmt = {tag, channels: b.readUInt16LE(body + 2), rate: b.readUInt32LE(body + 4), bits: b.readUInt16LE(body + 14)}
    } else if (id === 'data') data = b.subarray(body, Math.min(b.length, body + size))
    p = body + size + (size & 1)
  }
  if (!fmt || !data) throw Error(`${file}: no fmt or data chunk`)
  if (fmt.channels !== 2 || fmt.rate !== RATE) throw Error(`${file}: need stereo ${RATE} Hz, got ${fmt.channels} ch ${fmt.rate} Hz`)
  const width = fmt.bits / 8, n = Math.floor(data.length / (2 * width))
  const get = fmt.tag === 3 && fmt.bits === 32 ? o => data.readFloatLE(o) : fmt.tag === 1 && fmt.bits === 16 ? o => data.readInt16LE(o) / 32768 : null
  if (!get) throw Error(`${file}: unsupported format tag ${fmt.tag} with ${fmt.bits} bits`)
  const L = new Float32Array(n), R = new Float32Array(n)
  for (let i = 0; i < n; i++) { L[i] = get(2 * width * i); R[i] = get(2 * width * i + width) }
  return {L, R, frames: n}
}
function writeWav(file, L, R) {
  const count = L.length, data = Buffer.alloc(44 + count * 4)
  data.write('RIFF', 0); data.writeUInt32LE(data.length - 8, 4); data.write('WAVEfmt ', 8)
  data.writeUInt32LE(16, 16); data.writeUInt16LE(1, 20); data.writeUInt16LE(2, 22)
  data.writeUInt32LE(RATE, 24); data.writeUInt32LE(RATE * 4, 28); data.writeUInt16LE(4, 32)
  data.writeUInt16LE(16, 34); data.write('data', 36); data.writeUInt32LE(count * 4, 40)
  const q = x => Math.max(-32768, Math.min(32767, Math.round(x * 32767)))
  for (let i = 0; i < count; i++) { data.writeInt16LE(q(L[i]), 44 + 4 * i); data.writeInt16LE(q(R[i]), 46 + 4 * i) }
  fs.writeFileSync(file, data)
}
// BS.1770-4 gated loudness, stereo 48 kHz (page.js lufs).
function lufs(L, R, from, to) {
  const k = x => {
    const out = new Float64Array(to - from)
    let a1 = 0, a2 = 0, b1 = 0, b2 = 0, c1 = 0, c2 = 0, d1 = 0, d2 = 0
    for (let i = from; i < to; i++) {
      const v = x[i]
      const s = 1.53512485958697 * v - 2.69169618940638 * a1 + 1.19839281085285 * a2 + 1.69065929318241 * b1 - .73248077421585 * b2
      a2 = a1; a1 = v; b2 = b1; b1 = s
      const h = s - 2 * c1 + c2 + 1.99004745483398 * d1 - .99007225036621 * d2
      c2 = c1; c1 = s; d2 = d1; d1 = h
      out[i - from] = h * h
    }
    return out
  }
  const l = k(L), r = k(R), block = .4 * RATE, hop = .1 * RATE, powers = []
  for (let s = 0; s + block <= l.length; s += hop) {
    let p = 0
    for (let i = s; i < s + block; i++) p += l[i] + r[i]
    powers.push(p / block)
  }
  const loud = p => -.691 + 10 * Math.log10(p), mean = a => a.reduce((x, y) => x + y, 0) / a.length
  const abs = powers.filter(p => loud(p) > -70), rel = loud(mean(abs)) - 10
  return loud(mean(abs.filter(p => loud(p) > rel)))
}

// ---- The film's own stems, raw (before film.master), cached. page.js renders each and masters it; master is linear, so the
// cut can master the sum once, in cut time. The master is applied per stem below only to solve the chamber gain as page.js does.
function filmStems(replay, replayBytes, dogs = true) {
  const src = f => fs.readFileSync(path.join(STUDY, f))
  const tag = dogs ? 'raw-v1' : 'raw-v2-nodogs'
  const key = sha(tag, src('film.js'), src('engines/common.js'), src('engines/fizz.js'), src('engines/original.js'),
    fs.readFileSync(path.join(STUDY, '../../orbital_burn/preview.js')), fs.readFileSync(path.join(ROOT, 'stdlib/audio/spatial/propagation.js')), replayBytes).slice(0, 24)
  const file = path.join(CACHE, `raw-${key}.f32`), meta = path.join(CACHE, `raw-${key}.json`), FIVE = 5 * RATE
  const scene = film.prepare(replay)
  if (!fs.existsSync(file)) {
    const t0 = Date.now(), z = () => new Float32Array(LENGTH)
    const rest = {L: z(), R: z()}, fizz = {L: z(), R: z()}
    film.renderRest(scene, rest.L, rest.R, true, dogs)
    require(path.join(STUDY, 'engines/fizz.js'))(scene, fizz.L, fizz.R)
    const ex = film.bakeOriginal(replay)
    const all = new Float32Array(4 * LENGTH + 2 * FIVE)
    all.set(rest.L, 0); all.set(rest.R, LENGTH); all.set(fizz.L, 2 * LENGTH); all.set(fizz.R, 3 * LENGTH)
    all.set(ex.L.subarray(0, FIVE), 4 * LENGTH); all.set(ex.R.subarray(0, FIVE), 4 * LENGTH + FIVE)
    fs.writeFileSync(file, Buffer.from(all.buffer)); fs.writeFileSync(meta, JSON.stringify({scale: ex.scale}))
    console.log(`rendered the film's stems in ${((Date.now() - t0) / 1000).toFixed(0)} s`)
  }
  const b = fs.readFileSync(file), all = new Float32Array(b.buffer, b.byteOffset, b.length / 4)
  const at = (i, n = LENGTH) => all.subarray(i, i + n)
  return {scene, scale: JSON.parse(fs.readFileSync(meta)).scale, rest: {L: at(0), R: at(LENGTH)}, fizz: {L: at(2 * LENGTH), R: at(3 * LENGTH)},
    exact5: {L: at(4 * LENGTH, FIVE), R: at(4 * LENGTH + FIVE, FIVE)}}
}

// film.master, with the time argument looked up: `ft[i]` is the film time of cut sample i (held during the inserts), the rest unchanged.
// The four return lines run on every sample, so the film's tail keeps ringing across the cuts. Returns the sample peak.
function masterCut(L, R, ft) {
  const lines = [1499, 1997, 2671, 3541].map(n => new Float32Array(n)), n = L.length
  let a = 0, b = 0, c = 0, d = 0, dcL = 0, dcR = 0, peak = 0
  const [A, B, C, D] = lines
  for (let i = 0; i < n; i++) {
    const t = ft[i], warp = rise(13.12, 13.68, t)
    const ia = i % A.length, ib = i % B.length, ic = i % C.length, id = i % D.length
    a += .29 * (A[ia] - a); b += .32 * (B[ib] - b); c += .27 * (C[ic] - c); d += .24 * (D[id] - d)
    const cut = 1 - rise(12.42, 12.55, t) + rise(12.975, 13, t)
    const hold = .5 * (.57 + .21 * warp)
    A[ia] = cut * (L[i] + hold * (a + b + c + d))
    B[ib] = cut * (R[i] + hold * (a - b + c - d))
    C[ic] = cut * (-L[i] + hold * (a + b - c - d))
    D[id] = cut * (R[i] + hold * (a - b - c + d))
    const gain = cut * rise(0, .31, t) * (1 - rise(15.5, 17.99, t))
    const left = L[i] + .185 * (a + d), right = R[i] + .185 * (b + c)
    dcL += .00145 * (left - dcL)
    dcR += .00145 * (right - dcR)
    L[i] = gain * (left - dcL)
    R[i] = gain * (right - dcR)
    peak = Math.max(peak, Math.abs(L[i]), Math.abs(R[i]))
  }
  return peak
}

function readChamber(arg) {
  let file = arg ? path.resolve(arg) : null
  if (!file || !fs.existsSync(file)) {
    const name = arg ? path.basename(arg) : null
    for (const dir of [CUT_OUT, OUT]) if (name && fs.existsSync(path.join(dir, name))) file = path.join(dir, name)
  }
  if (!file || !fs.existsSync(file)) {
    const base = path.basename(arg ?? '')
    if (/^chamber-(crystal|bright)\.wav32f$/.test(base)) file = driver.chamber(base.includes('bright') ? 2 : 1)
    else throw Error(`chamber stem ${arg} not found (a name chamber-crystal.wav32f or chamber-bright.wav32f is baked on demand)`)
  }
  const w = readWav(file), pad = x => { const o = new Float32Array(LENGTH); o.set(x.subarray(0, Math.min(x.length, LENGTH))); return o }
  return {file, frames: w.frames, L: pad(w.L), R: pad(w.R)}
}

// ---- The interior stem (interior.loft). Keyed by every input that reaches the scene.
function interiorStem(d, stems, calibrate) {
  const loft = fs.readFileSync(path.join(HERE, 'interior.loft'), 'utf8'), wgsl = fs.readFileSync(path.join(HERE, 'interior.wgsl'), 'utf8')
  const cap = Number(/ticks_cap: (\d+)/.exec(loft)[1]), frames = Math.ceil(d.bakeS * 96)
  if (frames + 2 > cap) throw Error(`the interior span needs ${frames + 2} camera rows but interior.loft declares ticks_cap ${cap}`)
  const cue = T.cues(d), cam = T.camera(d, T.bodies(loft), cap)
  // The controls frozen at the cut, from the recorded simulation (what film.renderRest reads at that tick).
  const tick = Math.round(d.cutFilm * 96), f = stems.scene.frames[tick]
  const frozen = {heat: f.heat, pressure: f.pressure, thrust: f.thrust, flux: Math.min(1, stems.scene.flashCount[tick] / 12)}
  const sets = [...Object.entries(frozen), ...Object.entries(d.tl.interior_levels)]
  const key = sha('interior-v1', Buffer.from(cue.table.buffer), Buffer.from(cam.buffer), sets, loft, wgsl, frames).slice(0, 12)
  const out = path.join(CUT_OUT, `interior-${key}.wav32f`)
  if (!fs.existsSync(out) || calibrate) {
    const work = path.join(CUT_OUT, 'work', key)
    fs.mkdirSync(work, {recursive: true})
    fs.writeFileSync(path.join(work, 'cues.bin'), Buffer.from(cue.table.buffer))
    fs.writeFileSync(path.join(work, 'camera.bin'), Buffer.from(cam.buffer))
    fs.writeFileSync(path.join(work, 'tables.json'), JSON.stringify({Cues: path.join(work, 'cues.bin'), CameraTrack: path.join(work, 'camera.bin')}))
    fs.writeFileSync(path.join(work, 'cues.json'), JSON.stringify(cue.rows))
    driver.bake({dir: HERE, scene: 'interior.loft', tables: path.join(work, 'tables.json'), lead: 96, keep: 48, frames, out, sets,
      extra: ['--table', `AudioEvents=${path.join(CUT_OUT, `interior-${key}-events.json`)}`,
        ...(calibrate ? ['--table', `Carried=${path.join(CUT_OUT, `interior-${key}-carried.f32`)}`] : [])],
      why: `interior stem for ${path.basename(d.tl.picture)}`})
  }
  console.log(`interior stem ${out}\nfrozen controls at film ${d.cutFilm} s (tick ${tick}): ${JSON.stringify(frozen)}`)
  return {file: out, key, frozen, rows: cue.rows}
}

function pictureSeconds(file) {
  return Number(execFileSync('ffprobe', ['-v', 'error', '-show_entries', 'format=duration', '-of', 'csv=p=0', file]).toString())
}

function build(o) {
  const t0 = Date.now()
  const d = T.load(o.timeline), tl = d.tl
  const picture = o.picture ?? tl.picture
  const total = Math.round(pictureSeconds(picture) * RATE), spf = RATE / d.fps
  if (Math.abs(total - d.total * spf) > spf) throw Error(`the picture is ${total} samples long but the timeline's segments add up to ${d.total * spf}: more than one frame apart`)
  const replayBytes = fs.readFileSync(REPLAY), replay = JSON.parse(replayBytes)
  const dogs = o.dogs ?? tl.dogs ?? false
  const stems = filmStems(replay, replayBytes, dogs), FIVE = 5 * RATE, scale0 = stems.scale
  const chamber = readChamber(o.chamber ?? tl.chamber)

  // Chamber gain: page.js gainOf. Each stem through film.master in film time, 40 bisection steps in dB, so 0 to 5 s of
  // scale0 x (rest + fizz + g x chamber) meets the original's loudness + 0.8 LU.
  const mastered = x => { const L = Float32Array.from(x.L), R = Float32Array.from(x.R); film.master(L, R); return {L, R} }
  const rM = mastered(stems.rest), zM = mastered(stems.fizz), cM = mastered(chamber)
  const target = lufs(stems.exact5.L, stems.exact5.R, 0, FIVE) + 0.8
  const mix5 = g => { const L = new Float64Array(FIVE), R = new Float64Array(FIVE); for (let i = 0; i < FIVE; i++) { L[i] = scale0 * (rM.L[i] + zM.L[i] + g * cM.L[i]); R[i] = scale0 * (rM.R[i] + zM.R[i] + g * cM.R[i]) } return {L, R} }
  let lo = -100, hi = 60
  for (let k = 0; k < 40; k++) { const mid = (lo + hi) / 2, m = mix5(10 ** (mid / 20)); if (lufs(m.L, m.R, 0, FIVE) < target) lo = mid; else hi = mid }
  const g = 10 ** ((lo + hi) / 40)
  console.log(`chamber gain ${(20 * Math.log10(g)).toFixed(2)} dB so 0 to 5 s is ${target.toFixed(2)} LUFS`)
  // Where the film's own mix is loudest within 100 ms (hop 10 ms) around the launch, in film time: the picture's cut moves it, not the sound.
  let launchRef = {rms: 0, t: 0}
  for (let at = Math.round(12.5 * RATE); at + 4800 <= 15 * RATE; at += 480) {
    let e = 0
    for (let i = at; i < at + 4800; i++) { const m = (rM.L[i] + zM.L[i] + g * cM.L[i] + rM.R[i] + zM.R[i] + g * cM.R[i]) / 2; e += m * m }
    if (e > launchRef.rms) launchRef = {rms: e, t: (at + 2400) / RATE}
  }

  // Film time of every cut sample (held during the inserts), and the film's stems laid on the cut: rest + fizz + g x chamber, raw.
  const ft = new Float64Array(total).fill(d.segs[d.segs.length - 1].to), F = {L: new Float32Array(total), R: new Float32Array(total)}
  const fadeN = Math.round(tl.fade_ms / 1000 * RATE)
  d.segs.forEach((s, k) => {
    const c0 = s.start * spf
    if (s.kind === 'insert') { for (let i = c0; i < Math.min(total, s.end * spf); i++) ft[i] = d.cutFilm; return }
    const base = Math.round(s.from * RATE), after = d.segs[k + 1]?.kind === 'insert', before = d.segs[k - 1]?.kind === 'insert'
    for (let j = 0; j < s.frames * spf && c0 + j < total; j++) {
      const i = c0 + j, src = base + j
      ft[i] = s.from + j / RATE
      if (src >= LENGTH) continue
      // 30 ms fades where the picture cuts to or from an insert.
      const m = (before ? ramp(j / fadeN) : 1) * (after ? ramp((s.frames * spf - 1 - j) / fadeN) : 1)
      F.L[i] = m * (stems.rest.L[src] + stems.fizz.L[src] + g * chamber.L[src])
      F.R[i] = m * (stems.rest.R[src] + stems.fizz.R[src] + g * chamber.R[src])
    }
  })
  // After the last segment (the picture is one frame longer than its segments) film time stays at the film's end.

  // The interior stem, placed at the first insert frame; it starts 0.5 s earlier (the bake kept 48 ticks of its run-in): faded in
  // under the end of film-a, faded out over interior_fade_out_s from the end of the last insert, so its ring-out runs under film-b.
  const stem = interiorStem(d, stems, o.calibrate), w = readWav(stem.file)
  const keepN = 48 * 500, I = {L: new Float32Array(total), R: new Float32Array(total)}
  const at0 = d.insert0 * spf, end = d.insertEnd * spf, outN = Math.round(tl.interior_fade_out_s * RATE), inN = Math.round(tl.interior_fade_in_s * RATE)
  if (inN > keepN) throw Error('interior_fade_in_s is longer than the run-in the bake kept (0.5 s)')
  for (let k = 0; k < w.frames; k++) {
    const i = at0 - keepN + k
    if (i < 0 || i >= total) continue
    const m = (k < keepN ? ramp((k - (keepN - inN)) / inN) : 1) * (i >= end ? 1 - ramp((i - end) / outN) : 1)
    I.L[i] = m * w.L[k]; I.R[i] = m * w.R[k]
  }

  // Bus -> master (cut time, film time looked up) -> the film's one peak scale.
  const render = gdb => {
    const gi = 10 ** (gdb / 20), L = new Float32Array(total), R = new Float32Array(total)
    for (let i = 0; i < total; i++) { L[i] = F.L[i] + gi * I.L[i]; R[i] = F.R[i] + gi * I.R[i] }
    const peak = masterCut(L, R, ft)
    for (let i = 0; i < total; i++) { L[i] *= scale0; R[i] *= scale0 }
    return {L, R, peak: peak * scale0}
  }
  const s0 = at0, s1 = end
  const span = out => lufs(out.L, out.R, s0, s1)
  const opening = out => lufs(out.L, out.R, 0, FIVE)
  if (o.solve) {
    let a = -60, b = 40, out
    const goal = opening(render(-200)) - tl.interior_below_opening_lu
    for (let k = 0; k < 30; k++) { const mid = (a + b) / 2; out = render(mid); if (span(out) < goal) a = mid; else b = mid }
    console.log(`interior_gain_db ${((a + b) / 2).toFixed(3)} puts the insert span at ${goal.toFixed(2)} LUFS (opening 0 to 5 s ${opening(out).toFixed(2)} LUFS minus ${tl.interior_below_opening_lu} LU)`)
    return {solved: (a + b) / 2}
  }
  if (typeof tl.interior_gain_db !== 'number') throw Error('timeline: interior_gain_db is null; run score.js --solve and put its number in the timeline')
  const out = render(tl.interior_gain_db)
  const name = path.basename(picture).replace(/\.mp4$/, '') + '-scored'
  fs.mkdirSync(o.out, {recursive: true})
  const wav = path.join(o.out, name + '.wav'), mp4 = path.join(o.out, name + '.mp4')
  writeWav(wav, out.L, out.R)
  execFileSync('ffmpeg', ['-y', '-v', 'error', '-i', picture, '-i', wav, '-map', '0:v:0', '-map', '1:a:0', '-c:v', 'copy', '-c:a', 'aac', '-b:a', '192k',
    '-movflags', '+faststart', mp4], {stdio: 'inherit'})
  const report = {timeline: o.timeline, picture, wav, mp4, samples: total, seconds: total / RATE, dogs, chamber: chamber.file, chamber_gain_db: 20 * Math.log10(g),
    scale0, launch_ref_film_s: launchRef.t, interior_stem: stem.file, interior_gain_db: tl.interior_gain_db, frozen: stem.frozen, peak: out.peak,
    opening_0_5_lufs: opening(out), insert_span_lufs: span(out), target_insert_lufs: opening(out) - tl.interior_below_opening_lu,
    segments: d.segs.map(s => ({name: s.name, start_s: s.start / d.fps, end_s: s.end / d.fps})), wall_s: (Date.now() - t0) / 1000}
  fs.writeFileSync(path.join(o.out, name + '.json'), JSON.stringify(report, null, 2))
  console.log(JSON.stringify({...report, segments: undefined}, null, 1))
  return report
}

module.exports = {build, readWav, writeWav, lufs, masterCut, filmStems, ramp, db}
if (require.main === module) {
  const a = process.argv.slice(2), o = {timeline: path.join(HERE, 'timeline.json'), out: path.join(os.homedir(), 'git/loft/out/serenity-studies/baseline/clips')}
  for (let i = 0; i < a.length; i++) {
    const k = a[i]
    if (k === '--timeline') o.timeline = path.resolve(a[++i])
    else if (k === '--picture') o.picture = path.resolve(a[++i])
    else if (k === '--chamber') o.chamber = a[++i]
    else if (k === '--out') o.out = path.resolve(a[++i])
    else if (k === '--solve') o.solve = true
    else if (k === '--calibrate') o.calibrate = true
    else if (k === '--dogs') o.dogs = true
    else if (k === '--no-dogs') o.dogs = false
    else throw Error(`unknown argument ${k}`)
  }
  build(o)
}
