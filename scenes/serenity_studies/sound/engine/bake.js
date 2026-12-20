#!/usr/bin/env node
// Bake and meter the opening scenes (opening.loft, roar.loft and their successors).
//
//   node bake.js gains                       low_gain of the study's ring-crystal and ring-bright (CPU, once)
//   node bake.js run NAME SCENE [k=v ...] [--omit-pass PAT ...] [--check-finite]
//                                            one GPU bake of FRAMES ticks (default 764 = 6.5 s; FRAMES=908 = 8 s; FRAMES=1390 = 13 s).
//                                            `levels` expands to the five reference levels; `low=bowed|crystal|bright` sets low_gain.
//                                            TAPS=tap streams Tap; TAPS=1 also streams Carried.
//                                            Auto-retries agent-build exit 69 (queue timeout) with exponential backoff (F59).
//                                            --omit-pass PAT matches pass names by exact name or prefix (F53).
//                                            --check-finite verifies outputs and, on NaN/inf, isolates the first failing pass/tick in Push/Ring/Heard/Carried (F51).
//   node bake.js check-finite FILE [FILE ...]   scan .wav32f or .f32 files for NaN/inf and print exact coordinates (F51)
//   node bake.js passes SCENE [--omit-pass PAT ...]   list compute passes and preview --omit-pass prefix expansion (F53)
//   node bake.js metrics NAME                use2/NAME.json from the stem and the event log
//   node bake.js dump NAME SCENE FRAMES [k=v ...] [--omit-pass PAT ...]   swarm-only dump of Vessel, Sprites, Flies
//   node bake.js compare NAME [USE1NAME]     use1/USE1NAME against use2/NAME over 0 to 6 s: residual dB re use1 rms, correlation
//   node bake.js dial NAME SCENE knob=K metric=M target=T [method=bisect|secant lo= hi= init= tol= lo_from= tie=] [k=v ...]
//                                            solve a knob for a measured target by bisection or log-secant over bakes (F54)
//   Metrics for dial (mono (L+R)/2): rms03 = rms 0-3 s dB; roar = rms 1-3 s dB; low400 / low400_db = 20-400 Hz rms 0-6 s dB;
//     hit_over_roar = loudest 100 ms of 0-6 s above rms03, dB; hit = loudest 100 ms, dB re 1.
//   Target T: a number (the metric's value) or [use1:|roar:]STEM+X (the metric of that stem plus X dB).
//   Every bake appends to use2/bakes.jsonl (name, settings, wall seconds, why).
const fs = require('node:fs'), path = require('node:path'), os = require('node:os')
const {execFileSync, spawnSync} = require('node:child_process')

const HERE = __dirname, STUDY = path.join(HERE, '..'), ROOT = path.join(HERE, '../../../..')
const OUT = path.join(os.homedir(), 'git/loft/out/audio-engine'), CHECK = path.join(OUT, 'check'), USE = path.join(OUT, 'use2'), USE1 = path.join(OUT, 'use1'), ROAR = path.join(OUT, 'roar')
// FRAMES=1390 in the environment bakes the whole 13 s cue (roar.js does); 908 is 8 s; 764 is the first 6.5 s.
const RATE = 48000, N = 500, LEAD = 140, FRAMES = Number(process.env.FRAMES) || 764, SIX = 6 * RATE
fs.mkdirSync(path.join(USE, 'dial'), {recursive: true})
const f32 = file => { const b = fs.readFileSync(file); return new Float32Array(b.buffer.slice(b.byteOffset, b.byteOffset + b.length)) }
const sleepMs = ms => { if (ms > 0) Atomics.wait(new Int32Array(new SharedArrayBuffer(4)), 0, 0, ms) }

// F58 resilience: ensure camera.bin and tables.json exist before invoking loft-tools dump.
function ensureCamera() {
  const camFile = path.join(CHECK, 'camera.bin'), tabFile = path.join(CHECK, 'tables.json')
  if (!fs.existsSync(camFile) || !fs.existsSync(tabFile)) {
    console.log('check/camera.bin or check/tables.json missing; regenerating via check.js camera')
    execFileSync('node', [path.join(HERE, 'check.js'), 'camera'], {cwd: ROOT, stdio: 'inherit'})
  }
}

// F59: run agent-build with automatic exponential backoff retries on exit code 69 (queue timeout).
function runAgentBuild(cmd, {maxRetries = Number(process.env.BAKE_RETRIES ?? 8), baseBackoffS = Number(process.env.BAKE_BACKOFF_S ?? 15)} = {}) {
  let attempt = 0, last = null
  const t0 = Date.now()
  while (true) {
    last = spawnSync(cmd[0], cmd.slice(1), {cwd: ROOT, stdio: ['inherit', 'inherit', 'pipe'], maxBuffer: 1 << 26})
    if (last.stderr) process.stderr.write(last.stderr)
    if (last.status !== 69 || attempt >= maxRetries) {
      return {...last, retries: attempt, wall_s: (Date.now() - t0) / 1000}
    }
    const delayS = Math.min(300, baseBackoffS * (2 ** attempt))
    attempt++
    console.error(`agent-build exited 69 (queue timeout); retry ${attempt}/${maxRetries} after ${delayS}s backoff...`)
    sleepMs(delayS * 1000)
  }
}

function gains() {
  const film = require(path.join(STUDY, 'film.js')), vessel = require(path.join(STUDY, 'engines/vessel.js'))
  const {ENGINES} = require(path.join(STUDY, 'engines.js'))
  const sc = film.prepare(JSON.parse(fs.readFileSync(path.join(ROOT, 'out/fitted-loft/replay.json'))))
  const core = f32(path.join(CHECK, 'low-core.f32')), ref = JSON.parse(fs.readFileSync(path.join(CHECK, 'reference.json')))
  const result = {bowed: ref.runs.bowed.low_gain}
  for (const [name, engine] of [['crystal', 'ring-crystal'], ['bright', 'ring-bright']]) {
    const dries = [], still = {reference: 1, at: () => [0, 0, 1, 0]}
    const flat = {...sc, frames: sc.frames.map(f => ({...f, head: {...f.head, ...still}})),
      spatialVoice: (L, R, dry) => dries.push(Float32Array.from(dry))}
    vessel(flat, new Float32Array(film.LENGTH), new Float32Array(film.LENGTH), ENGINES.get(engine).params)
    // vent voices (bright) are radiated after the thirteen: keep the first thirteen.
    if (dries.length < 13) throw Error(`${engine}: expected at least 13 dry stems, got ${dries.length}`)
    dries.length = 13
    dries.splice(0, 4)
    let ab = 0, bb = 0
    for (let i = 0; i < SIX; i++) { ab += dries[6][i] * core[i]; bb += core[i] * core[i] }
    result[name] = 2 * ab / bb
  }
  fs.writeFileSync(path.join(USE, 'gains.json'), JSON.stringify(result, null, 2))
  console.log(result)
}

// Parse bake CLI tokens, separating --omit-pass PAT (F53) and --check-finite[=deep] (F51) from --set tokens.
function parseFlags(tokens) {
  const setTokens = [], omitPatterns = []
  let checkFinite = false
  for (let i = 0; i < tokens.length; i++) {
    const t = tokens[i]
    if (t === '--omit-pass') {
      if (i + 1 >= tokens.length) throw Error('--omit-pass requires a pass name or prefix')
      omitPatterns.push(tokens[++i])
    } else if (t.startsWith('--omit-pass=')) {
      omitPatterns.push(t.slice('--omit-pass='.length))
    } else if (t === '--check-finite') {
      checkFinite = 'normal'
    } else if (t === '--check-finite=deep') {
      checkFinite = 'deep'
    } else {
      setTokens.push(t)
    }
  }
  return {setTokens, omitPatterns, checkFinite}
}

function sets(tokens) {
  const ref = JSON.parse(fs.readFileSync(path.join(CHECK, 'reference.json'))), out = []
  for (const t of tokens) {
    if (t === 'levels') for (const [k, v] of Object.entries(ref.levels)) out.push([k, v])
    else if (t.startsWith('low=')) out.push(['low_gain', JSON.parse(fs.readFileSync(path.join(USE1, 'gains.json')))[t.slice(4)]])
    else if (t.startsWith('lowx=')) { // lowx=crystal*2.5
      const [name, k] = t.slice(5).split('*')
      out.push(['low_gain', JSON.parse(fs.readFileSync(path.join(USE1, 'gains.json')))[name] * Number(k)])
    } else out.push(t.split('='))
  }
  // loft takes the FIRST --set of a name (crates/loft-passes/src/pipeline/mod.rs apply_overrides: `.find`), so
  // `levels throat_k=0` used to bake throat_k from `levels` and drop the 0 silently (friction F43). Later wins here.
  return [...new Map(out).entries()].flatMap(([k, v]) => ['--set', `${k}=${v}`])
}

// Every `key: value` argument of a dispatch must have its {{KEY}} hole in the shader it names. The engine does not
// check this (a dispatch of the wrong file with the right arguments compiles): see friction log F21.
function holes(scene) {
  const text = fs.readFileSync(path.join(HERE, scene), 'utf8')
  for (const m of text.matchAll(/dispatch\("([^"]+)",\s*"(\w+)",\s*\d+((?:,\s*\w+:\s*"?[\w.\/-]+"?)*)\)/g)) {
    const shader = fs.readFileSync(path.join(HERE, m[1]), 'utf8')
    for (const a of m[3].matchAll(/(\w+):/g)) if (!shader.includes('{{' + a[1].toUpperCase() + '}}'))
      throw Error(`${scene}: dispatch of ${m[1]} passes ${a[1]}: but ${m[1]} has no {{${a[1].toUpperCase()}}}`)
  }
}

function resolveScenePath(scene) {
  if (path.isAbsolute(scene) && fs.existsSync(scene)) return scene
  const local = path.join(HERE, scene)
  if (fs.existsSync(local)) return local
  return path.join(ROOT, scene)
}

// Expand every module with `loft show` once, returning [{name, wgsl}].
function showModules(scenePath) {
  const show = execFileSync(path.join(ROOT, 'target/lab/loft'), ['show', scenePath], {cwd: ROOT, maxBuffer: 1 << 28}).toString()
  const parts = show.split(/^\/\/ ===== module (\w+) =====$/m).slice(1)
  const out = []
  for (let i = 0; i < parts.length; i += 2) {
    if (/^(cull|classify|present|Vis|Shade)/.test(parts[i])) continue
    out.push({name: parts[i], wgsl: parts[i + 1]})
  }
  return out
}

// F53: list compute pass names and expand --omit-pass prefixes into exact pass names before hitting the GPU queue.
function scenePasses(scenePath) {
  return showModules(scenePath).map(m => m.name)
}

function expandOmitPasses(scenePath, patterns, {optional = false} = {}) {
  if (!patterns.length) return []
  const passes = scenePasses(scenePath), matched = []
  for (const pat of patterns) {
    const hits = passes.filter(p => p === pat || p.startsWith(pat))
    if (!hits.length) {
      if (optional) continue
      throw Error(`--omit-pass ${JSON.stringify(pat)} matches no pass in ${path.basename(scenePath)} (available: ${passes.join(', ')})`)
    }
    for (const h of hits) if (!matched.includes(h)) matched.push(h)
  }
  return matched
}

// loft check does not read WGSL (friction F20): expand every module with `loft show` and give it to naga.
// Also checks F49 place-count consistency between const PLACES and expanded ring/listen modules.
function validate(scene) {
  const scenePath = resolveScenePath(scene)
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'bake-naga-'))
  const mods = showModules(scenePath)
  const pCounts = new Map()
  let n = 0
  for (const {name, wgsl} of mods) {
    const pm = /^\s*const P:\s*u32\s*=\s*(\d+)u;/m.exec(wgsl)
    if (pm) pCounts.set(name, Number(pm[1]))
    const file = path.join(dir, name + '.wgsl')
    fs.writeFileSync(file, wgsl)
    try { execFileSync(path.join(os.homedir(), '.cargo/bin/naga'), [file], {stdio: 'pipe'}) }
    catch (e) { fs.rmSync(dir, {recursive: true}); throw Error(`${scene}: naga rejects module ${name}:\n${e.stderr}`) }
    n++
  }
  fs.rmSync(dir, {recursive: true})
  // F49 guard: verify all ring/listen modules agree on P and match `const PLACES: u = N` when declared.
  const uniqueP = [...new Set(pCounts.values())]
  if (uniqueP.length > 1) {
    throw Error(`${scene}: mismatched place counts across passes: ${[...pCounts.entries()].map(([k, v]) => `${k}=${v}`).join(', ')}`)
  }
  if (uniqueP.length === 1 && fs.existsSync(scenePath)) {
    const src = fs.readFileSync(scenePath, 'utf8')
    const cm = /^\s*const\s+PLACES\s*:\s*u\s*=\s*(\d+)/m.exec(src)
    if (cm && Number(cm[1]) !== uniqueP[0]) {
      throw Error(`${scene}: const PLACES = ${cm[1]} disagrees with schedule places = ${uniqueP[0]}`)
    }
  }
  return n
}

// ---- F51: finiteness scanners for WAV32F and raw F32 / Ring table dumps ----
function scanWav32f(file) {
  const b = fs.readFileSync(file)
  let at = 12
  while (at + 8 <= b.length && b.toString('latin1', at, at + 4) !== 'data') at += 8 + b.readUInt32LE(at + 4)
  const len = (b.length - at - 8) & ~7
  const all = new Float32Array(b.buffer.slice(b.byteOffset + at + 8, b.byteOffset + at + 8 + len))
  let bad = 0, first = null
  for (let i = 0; i < all.length; i++) {
    const v = all[i]
    if (!Number.isFinite(v)) {
      bad++
      if (!first) {
        const frameSample = i >> 1, tick = Math.floor(frameSample / N)
        first = {sample_index: frameSample, channel: (i & 1) ? 'R' : 'L', tick, time_s: +(frameSample / RATE).toFixed(6), value: String(v)}
      }
    }
  }
  return {file, format: 'wav32f', floats_checked: all.length, non_finite_count: bad, finite: bad === 0, first}
}

function scanRawF32(file, {kind = 'f32', frames = null, places = null, modes = null} = {}) {
  const b = fs.readFileSync(file)
  const floats = new Float32Array(b.buffer.slice(b.byteOffset, b.byteOffset + (b.length & ~3)))
  let bad = 0, first = null
  if (kind === 'Ring') {
    // RingRow is vec4u(bitcast<u32>(re), bitcast<u32>(im), rng, dropped); check words 0 and 1 as f32.
    const perTick = modes ? modes * 4 : (frames ? floats.length / frames : 4)
    for (let i = 0; i + 1 < floats.length; i += 4) {
      for (let w = 0; w < 2; w++) {
        const v = floats[i + w]
        if (!Number.isFinite(v)) {
          bad++
          if (!first) {
            const idx = i + w, tick = Math.floor(idx / perTick), rem = idx - tick * perTick
            first = {tick, sim_tick: tick - LEAD, time_s: +((tick - LEAD) / 96).toFixed(4), mode: Math.floor(rem / 4), field: w === 0 ? 're' : 'im', value: String(v)}
          }
        }
      }
    }
    return {file, format: 'Ring', floats_checked: floats.length / 2, non_finite_count: bad, finite: bad === 0, first}
  }
  const perTick = frames ? Math.round(floats.length / frames) : null
  for (let i = 0; i < floats.length; i++) {
    const v = floats[i]
    if (!Number.isFinite(v)) {
      bad++
      if (!first) {
        const info = {index: i, value: String(v)}
        if (perTick) {
          const tick = Math.floor(i / perTick), rem = i - tick * perTick
          info.tick = tick; info.sim_tick = tick - LEAD; info.time_s = +((tick - LEAD) / 96).toFixed(4)
          if (kind === 'Push' && places) {
            const cell = Math.floor(rem / 4), place = Math.floor(cell / N), sample = cell % N
            info.place = place; info.sample = sample; info.field = ['x', 'y', 'z', 'w'][rem % 4]
          } else if (kind === 'Heard' && places) {
            info.place = Math.floor(rem / N); info.sample = rem % N
          } else if (kind === 'Carried' && places) {
            const cell = Math.floor(rem / 2); info.place = Math.floor(cell / N); info.sample = cell % N; info.ear = (rem & 1) ? 'R' : 'L'
          }
        }
        first = info
      }
    }
  }
  return {file, format: kind, floats_checked: floats.length, non_finite_count: bad, finite: bad === 0, first}
}

function inferSceneDims(scenePath) {
  const mods = showModules(scenePath)
  let modes = null, places = null
  for (const {wgsl} of mods) {
    const mm = /^\s*const M:\s*u32\s*=\s*(\d+)u;/m.exec(wgsl)
    const pm = /^\s*const P:\s*u32\s*=\s*(\d+)u;/m.exec(wgsl)
    if (mm) modes = Number(mm[1])
    if (pm) places = Number(pm[1])
  }
  return {modes, places}
}

// F51 deep diagnostic: re-run omitting listen_end (so Push and Heard aren't cleared) and stream raw Push/Ring/Heard/Carried.
function diagnoseFinite(name, scene, setTokens, omitPasses) {
  const scenePath = resolveScenePath(scene)
  const {modes, places} = inferSceneDims(scenePath)
  const diagDir = fs.mkdtempSync(path.join(os.tmpdir(), 'bake-finite-'))
  const tables = ['Push', 'Ring', 'Heard', 'Carried'].map(t => [t, path.join(diagDir, `${t}.f32`)])
  const diagOmits = [...new Set([...omitPasses, ...expandOmitPasses(scenePath, ['listen_end'], {optional: true})])]
  const cmd = [path.join(os.homedir(), '.local/bin/agent-build'), '--gpu-share', '--mem', '1', '--max-wait', '40',
    path.join(ROOT, 'target/lab/loft-tools'), 'dump', scenePath, ...sets(setTokens),
    ...diagOmits.flatMap(p => ['--omit-pass', p]),
    '--stream', '--skip-render', '--fps', '96', '--start', String(-LEAD / 96), '--frames', String(FRAMES),
    '--samples-per-frame', String(N), '--trim-leading-samples', String(LEAD * N),
    '--tables', path.join(CHECK, 'tables.json'),
    ...tables.flatMap(([t, f]) => ['--table', `${t}=${f}`])]
  console.error(`[check-finite] running deep diagnostic probe (omitting listen_end) to isolate first NaN/inf...`)
  const r = runAgentBuild(cmd)
  const checks = {}
  const stageOf = {Push: 'sources', Ring: 'ring', Heard: 'ring/throat', Carried: 'listen'}
  let culprit = null
  for (const [t, f] of tables) {
    if (!fs.existsSync(f)) { checks[t] = {missing: true}; continue }
    const res = scanRawF32(f, {kind: t, frames: FRAMES, places, modes})
    checks[t] = {...res, file: t}
    if (!res.finite && !culprit) culprit = {table: t, likely_pass: stageOf[t], first: res.first, non_finite_count: res.non_finite_count}
  }
  fs.rmSync(diagDir, {recursive: true})
  const report = {name, scene, frames: FRAMES, modes, places, diag_exit: r.status, finite: !culprit, culprit, tables: checks}
  const outPath = path.join(USE, name + '-finite.json')
  fs.mkdirSync(path.dirname(outPath), {recursive: true})
  fs.writeFileSync(outPath, JSON.stringify(report, null, 2))
  console.error(`[check-finite] report written to ${outPath}: ${culprit ? `FIRST NON-FINITE in ${culprit.table} (${culprit.likely_pass}) at ${JSON.stringify(culprit.first)}` : 'all intermediate tables finite'}`)
  return report
}

// Bake FRAMES ticks into use2/NAME.*, append the record to bakes.jsonl, return the bake seconds (GPU queue excluded).
function run(name, scene, rawTokens, why = '') {
  const {setTokens, omitPatterns, checkFinite} = parseFlags(rawTokens)
  ensureCamera()
  holes(scene)
  validate(scene)
  const scenePath = resolveScenePath(scene)
  const omitPasses = expandOmitPasses(scenePath, omitPatterns)
  fs.mkdirSync(path.dirname(path.join(USE, name)), {recursive: true})
  const cmd = [path.join(os.homedir(), '.local/bin/agent-build'), '--gpu-share', '--mem', '1', '--max-wait', '40',
    path.join(ROOT, 'target/lab/loft-tools'), 'dump', scenePath, ...sets(setTokens),
    ...omitPasses.flatMap(p => ['--omit-pass', p]),
    '--stream', '--skip-render', '--fps', '96', '--start', String(-LEAD / 96), '--frames', String(FRAMES),
    '--samples-per-frame', String(N), '--trim-leading-samples', String(LEAD * N),
    '--tables', path.join(CHECK, 'tables.json'),
    '--table', `AudioOutBlock=${path.join(USE, name + '.wav32f')}`,
    '--table', `AudioEvents=${path.join(USE, name + '-events.json')}`,
    // TAPS=1: also stream, per frame from the first lead frame (raw f32 is not trimmed), the scene's Tap rows and every
    // place's carried signal at the ears (listen's Carried: places x 500 samples x L, R). Their sum is the stem.
    ...(process.env.TAPS === 'tap' ? ['--table', `Tap=${path.join(USE, name + '-tap.f32')}`] : process.env.TAPS ? ['--table', `Tap=${path.join(USE, name + '-tap.f32')}`, '--table', `Carried=${path.join(USE, name + '-carried.f32')}`] : [])]
  console.log(cmd.join(' '))
  const r = runAgentBuild(cmd)
  if (r.status !== 0) {
    const errText = (r.stderr || '').toString()
    fs.appendFileSync(path.join(USE, 'bakes.jsonl'), JSON.stringify({name, scene, set: setTokens, omit: omitPasses, retries: r.retries, failed: r.status, why}) + '\n')
    if (checkFinite && /non-finite|NaN|inf/i.test(errText)) {
      const diag = diagnoseFinite(name, scene, setTokens, omitPasses)
      throw Error(`bake ${name} failed with non-finite sample: ${JSON.stringify(diag.culprit)}`)
    }
    throw Error(`bake ${name} exited ${r.status}`)
  }
  const wall = r.wall_s, q = /acquired after (?:(\d+)m)?(\d+)s/.exec((r.stderr || '').toString())
  const queue = q ? Number(q[1] ?? 0) * 60 + Number(q[2]) : 0
  console.log(`wall s ${wall.toFixed(1)} (GPU queue ${queue}, bake ${(wall - queue).toFixed(1)}${r.retries ? `, retries ${r.retries}` : ''})`)
  fs.appendFileSync(path.join(USE, 'bakes.jsonl'), JSON.stringify({name, scene, set: setTokens, omit: omitPasses, retries: r.retries, wall_s: wall, queue_s: queue, bake_s: wall - queue, why}) + '\n')
  if (checkFinite) {
    const wavScan = scanWav32f(path.join(USE, name + '.wav32f'))
    const report = {name, scene, frames: FRAMES, wav: wavScan, finite: wavScan.finite}
    for (const [label, suffix] of [['tap', '-tap.f32'], ['carried', '-carried.f32']]) {
      const fp = path.join(USE, name + suffix)
      if (fs.existsSync(fp)) {
        const sc = scanRawF32(fp, {kind: label === 'carried' ? 'Carried' : 'f32', frames: FRAMES})
        report[label] = sc
        if (!sc.finite) report.finite = false
      }
    }
    if (!report.finite || checkFinite === 'deep') {
      report.deep = diagnoseFinite(name, scene, setTokens, omitPasses)
      if (!report.deep.finite) report.finite = false
    } else {
      fs.writeFileSync(path.join(USE, name + '-finite.json'), JSON.stringify(report, null, 2))
    }
    console.log(`[check-finite] ${name}: finite=${report.finite} (${wavScan.floats_checked} wav floats checked)`)
    if (!report.finite) throw Error(`check-finite failed for ${name}; see ${path.join(USE, name + '-finite.json')}`)
  }
  return wall - queue
}

function dump(name, scene, frames, rawTokens) {
  const {setTokens, omitPatterns} = parseFlags(rawTokens)
  ensureCamera()
  const local = fs.existsSync(path.join(HERE, scene))
  const scenePath = resolveScenePath(scene)
  const tables = path.join(USE, 'dials-only.json')
  if (!local) fs.writeFileSync(tables, JSON.stringify({Dials: JSON.parse(fs.readFileSync(path.join(CHECK, 'tables.json'))).Dials}))
  // F53: expand pass prefixes (e.g. `ring` -> ring_first, ring_first_heard, ..., ring_third_heard; `listen` -> listen, listen_end).
  const defaultOmits = local ? expandOmitPasses(scenePath, ['vessel_sources', 'ring', 'tap', 'vessel_throat', 'listen'], {optional: true}) : []
  const userOmits = expandOmitPasses(scenePath, omitPatterns)
  const omits = [...new Set([...defaultOmits, ...userOmits])]
  const cmd = [path.join(os.homedir(), '.local/bin/agent-build'), '--gpu-share', '--mem', '1', '--max-wait', '40',
    path.join(ROOT, 'target/lab/loft-tools'), 'dump', scenePath, ...sets(setTokens),
    ...omits.flatMap(p => ['--omit-pass', p]),
    '--skip-render', '--fps', '96', '--start', String(-LEAD / 96), '--frames', String(frames),
    '--tables', local ? path.join(CHECK, 'tables.json') : tables,
    ...['Vessel', 'Sprites', 'Flies'].flatMap(t => ['--table', `${t}=${path.join(USE, `${name}-${t}.f32`)}`])]
  console.log(cmd.join(' '))
  const r = runAgentBuild(cmd)
  if (r.status !== 0) throw Error(`dump ${name} exited ${r.status}`)
}

// Bit-for-bit comparison of the film's swarm and the fork: Vessel whole, and the first `kept` floats of
// each row of Sprites (4 of 5 vec4) and Flies (9 of 10 vec4). Prints the counts and the first difference.
function identity(a, b) {
  const report = {}
  const rows = {Vessel: [null, null], Sprites: [16, 20], Flies: [36, 40]}
  for (const [t, [keep, width]] of Object.entries(rows)) {
    const x = fs.readFileSync(path.join(USE, `${a}-${t}.f32`)), y = fs.readFileSync(path.join(USE, `${b}-${t}.f32`))
    let same = 0, differ = 0, first = null
    if (!keep) { // Vessel: one row
      const n = Math.min(x.length, y.length) >> 2
      for (let i = 0; i < n; i++) { if (x.readUInt32LE(4 * i) === y.readUInt32LE(4 * i)) same++; else { differ++; first ??= i } }
      report[t] = {bytes: [x.length, y.length], words_same: same, words_differ: differ, first_difference_word: first}
    } else {
      const wa = x.length / 4 / (t === 'Flies' ? 36 : 16), wb = y.length / 4 / width
      const nrows = Math.min(wa, wb)
      for (let r = 0; r < nrows; r++) for (let i = 0; i < keep; i++) {
        const u = x.readUInt32LE(4 * (r * keep + i)), v = y.readUInt32LE(4 * (r * width + i))
        if (u === v) same++; else { differ++; first ??= [r, i] }
      }
      report[t] = {rows: [wa, wb], words_compared: same + differ, words_same: same, words_differ: differ, first_difference_row_word: first}
    }
  }
  console.log(JSON.stringify(report, null, 2))
  fs.writeFileSync(path.join(USE, 'identity.json'), JSON.stringify(report, null, 2))
}

function wav(file) {
  const b = fs.readFileSync(file)
  let at = 12
  while (b.toString('latin1', at, at + 4) !== 'data') at += 8 + b.readUInt32LE(at + 4)
  const len = (b.length - at - 8) & ~7
  const all = new Float32Array(b.buffer.slice(b.byteOffset + at + 8, b.byteOffset + at + 8 + len)), n = all.length >> 1
  const L = new Float32Array(n), R = new Float32Array(n)
  for (let i = 0; i < n; i++) { L[i] = all[2 * i]; R[i] = all[2 * i + 1] }
  return {L, R}
}

// In-place radix-2 FFT.
function fft(re, im) {
  const n = re.length
  for (let i = 1, j = 0; i < n; i++) {
    let bit = n >> 1
    for (; j & bit; bit >>= 1) j ^= bit
    j ^= bit
    if (i < j) { [re[i], re[j]] = [re[j], re[i]]; [im[i], im[j]] = [im[j], im[i]] }
  }
  for (let len = 2; len <= n; len <<= 1) {
    const a = -2 * Math.PI / len, wr = Math.cos(a), wi = Math.sin(a)
    for (let i = 0; i < n; i += len) {
      let cr = 1, ci = 0
      for (let k = 0; k < len / 2; k++) {
        const u = i + k, v = i + k + len / 2
        const xr = re[v] * cr - im[v] * ci, xi = re[v] * ci + im[v] * cr
        re[v] = re[u] - xr; im[v] = im[u] - xi; re[u] += xr; im[u] += xi
        const t = cr * wr - ci * wi; ci = cr * wi + ci * wr; cr = t
      }
    }
  }
}

function events(file) {
  const words = new Uint32Array(new Float32Array(JSON.parse(fs.readFileSync(file))).buffer), rows = new Float32Array(words.buffer)
  const out = {impact: [], heat: []}
  for (let r = 0; r * 16 < words.length; r++) {
    const kind = words[r * 16 + 13] & 255, t = rows[r * 16 + 3]
    if (kind === 1) out.impact.push({t, J: rows[r * 16 + 7], id: words[r * 16 + 12]})
    if (kind === 10) out.heat.push({t, J: rows[r * 16 + 7], id: words[r * 16 + 12]})
  }
  return out
}

// The metrics `dial` aims at, on (L+R)/2: rms 0-3 s, rms 1-3 s, loudest 100 ms of 0-6 s, and 20-400 Hz rms of 0-6 s (F54).
function dialMetrics(file) {
  const {L, R} = wav(file), mono = new Float32Array(SIX)
  for (let i = 0; i < SIX; i++) mono[i] = (L[i] + R[i]) / 2
  let e = 0
  for (let i = 0; i < 3 * RATE; i++) e += mono[i] * mono[i]
  const rms03 = Math.sqrt(e / (3 * RATE))
  let hit = 0
  for (let at = 0; at + 4800 <= SIX; at += 480) {
    let w = 0
    for (let i = at; i < at + 4800; i++) w += mono[i] * mono[i]
    hit = Math.max(hit, Math.sqrt(w / 4800))
  }
  // 1 to 3 s: the roar alone. The first second is the pressure pulse of the first flashes, so rms03 does not follow roar_trim.
  let r = 0
  for (let i = RATE; i < 3 * RATE; i++) r += mono[i] * mono[i]
  // F54: 20 to 400 Hz rms over 0 to 6 s (Hann-windowed 524288-point FFT, matching roar.js).
  const size = 1 << 19, re = new Float64Array(size), im = new Float64Array(size)
  let wsum = 0
  for (let i = 0; i < SIX; i++) {
    const w = 0.5 - 0.5 * Math.cos(2 * Math.PI * (i + 0.5) / SIX)
    re[i] = mono[i] * w; wsum += w * w
  }
  fft(re, im)
  let e400 = 0
  const hz = RATE / size
  for (let k = Math.max(1, Math.ceil(20 / hz)); k <= Math.min(size / 2, Math.floor(400 / hz)); k++) {
    e400 += 2 * (re[k] * re[k] + im[k] * im[k]) / (size * wsum)
  }
  const low400_rms = Math.sqrt(e400), low400_db = 10 * Math.log10(Math.max(e400, 1e-20))
  return {
    roar_db: 20 * Math.log10(Math.max(Math.sqrt(r / (2 * RATE)), 1e-10)),
    hit_db: 20 * Math.log10(Math.max(hit, 1e-10)),
    rms03_db: 20 * Math.log10(Math.max(rms03, 1e-10)),
    hit_over_rms03_db: 20 * Math.log10(Math.max(hit, 1e-10) / Math.max(rms03, 1e-10)),
    low400_db, low400_rms, hit_100ms_rms: hit, rms03
  }
}

function metrics(name) {
  const {L, R} = wav(path.join(USE, name + '.wav32f')), ev = events(path.join(USE, name + '-events.json'))
  const inSix = e => e.t >= 0 && e.t < 6
  let e2 = 0, peak = 0
  const mono = new Float32Array(SIX)
  for (let i = 0; i < SIX; i++) {
    e2 += (L[i] * L[i] + R[i] * R[i]) / 2
    peak = Math.max(peak, Math.abs(L[i]), Math.abs(R[i]))
    mono[i] = (L[i] + R[i]) / 2
  }
  const size = 1 << 19, re = new Float64Array(size), im = new Float64Array(size)
  for (let i = 0; i < SIX; i++) re[i] = mono[i] * (0.5 - 0.5 * Math.cos(2 * Math.PI * i / SIX))
  fft(re, im)
  const edges = [20, 60, 150, 1000, 8000], share = []
  let total = 0
  const bandE = edges.slice(1).map((hi, b) => {
    let e = 0
    for (let k = Math.ceil(edges[b] * size / RATE); k < Math.floor(hi * size / RATE); k++) e += re[k] * re[k] + im[k] * im[k]
    total += e
    return e
  })
  bandE.forEach(e => share.push(+(e / total).toFixed(4)))
  let hit = {rms: 0, t: 0}
  for (let at = 0; at + 4800 <= SIX; at += 480) {
    let e = 0
    for (let i = at; i < at + 4800; i++) e += mono[i] * mono[i]
    const r = Math.sqrt(e / 4800)
    if (r > hit.rms) hit = {rms: r, t: (at + 2400) / RATE}
  }
  const stat = list => ({n: list.length, mean_J: list.length ? list.reduce((a, e) => a + e.J, 0) / list.length : 0})
  const result = {name, strikes_0_6s: ev.impact.filter(inSix).length, flashes_0_6s: ev.heat.filter(inSix).length,
    strike_impulse: stat(ev.impact.filter(inSix)),
    rms: Math.sqrt(e2 / SIX), peak, band_energy_share: {'20-60': share[0], '60-150': share[1], '150-1000': share[2], '1000-8000': share[3]},
    hit_100ms_rms: hit.rms, hit_time_s: hit.t, note: 'rms and peak over both channels, bands and hit on (L+R)/2, hit = 100 ms window, hop 10 ms, centre time'}
  result.dial_metrics = dialMetrics(path.join(USE, name + '.wav32f'))
  fs.writeFileSync(path.join(USE, name + '.json'), JSON.stringify(result, null, 2))
  console.log(JSON.stringify(result, null, 2))
}

// node bake.js stage NAME "title" "note" [none]: append one row to stages.json (read-modify-write, never overwrite).
function stage([name, title, note, rest]) {
  const file = path.join(OUT, 'stages.json'), rows = fs.existsSync(file) ? JSON.parse(fs.readFileSync(file)) : []
  const row = {id: 'use2-' + name, title, note, stem: `use2/${name}.wav32f`, clip_only: true, ...(rest === 'none' ? {rest: 'none'} : {})}
  const at = rows.findIndex(r => r.id === row.id)
  if (at >= 0) rows[at] = row; else rows.push(row)
  fs.writeFileSync(file, JSON.stringify(rows, null, 2))
}

// node bake.js sharing ALL CHAMBER THROAT: is the stem with both sounds on one hull the sum of the two alone?
function sharing(all, chamber, throat) {
  const A = wav(path.join(USE, all + '.wav32f')), C = wav(path.join(USE, chamber + '.wav32f')), T = wav(path.join(USE, throat + '.wav32f'))
  const rms = (x, from, to) => { let e = 0; for (let i = from; i < to; i++) e += x[i] * x[i]; return Math.sqrt(e / (to - from)) }
  const db = x => 20 * Math.log10(Math.max(x, 1e-30))
  const out = {}
  for (const ch of ['L', 'R']) {
    const a = A[ch], c = C[ch], t = T[ch], n = SIX
    const r = new Float32Array(n), inside = new Float32Array(n)
    for (let i = 0; i < n; i++) { r[i] = a[i] - c[i] - t[i]; inside[i] = a[i] - c[i] }
    const perSecond = []
    for (let k = 0; k < 6; k++) perSecond.push({s: k, all_rms: rms(a, k * RATE, (k + 1) * RATE), residual_rms: rms(r, k * RATE, (k + 1) * RATE),
      residual_db: db(rms(r, k * RATE, (k + 1) * RATE) / rms(a, k * RATE, (k + 1) * RATE)),
      throat_alone_rms: rms(t, k * RATE, (k + 1) * RATE), throat_inside_all_rms: rms(inside, k * RATE, (k + 1) * RATE)})
    let at = 0, top = 0
    for (let i = 0; i + 19200 <= n; i += 2400) { const v = rms(a, i, i + 19200); if (v > top) { top = v; at = i } }
    out[ch] = {residual_db_whole_0_6s: db(rms(r, 0, n) / rms(a, 0, n)), per_second: perSecond,
      loudest_400ms_start_s: at / RATE, throat_gain_in_loudest_400ms_db: db(rms(inside, at, at + 19200) / rms(t, at, at + 19200)),
      throat_gain_0_6s_db: db(rms(inside, 0, n) / rms(t, 0, n)), throat_alone_rms_0_6s: rms(t, 0, n)}
  }
  fs.writeFileSync(path.join(USE, 'sharing.json'), JSON.stringify(out, null, 2))
  console.log(JSON.stringify(out, null, 2))
}

// node bake.js compare NAME [USE1NAME]: sample-by-sample, per channel, over 0 to 6 s.
function compare(name, old = name) {
  const A = wav(path.join(USE1, old + '.wav32f')), B = wav(path.join(USE, name + '.wav32f')), out = {name, against: 'use1/' + old}
  const rms = (x, from, to) => { let e = 0; for (let i = from; i < to; i++) e += x[i] * x[i]; return Math.sqrt(e / (to - from)) }
  for (const ch of ['L', 'R']) {
    const a = A[ch], b = B[ch], r = new Float32Array(SIX)
    let ab = 0, aa = 0, bb = 0
    for (let i = 0; i < SIX; i++) { r[i] = b[i] - a[i]; ab += a[i] * b[i]; aa += a[i] * a[i]; bb += b[i] * b[i] }
    out[ch] = {residual_db: 20 * Math.log10(rms(r, 0, SIX) / rms(a, 0, SIX)), correlation: ab / Math.sqrt(aa * bb),
      use1_rms: rms(a, 0, SIX), use2_rms: rms(b, 0, SIX),
      per_second_db: Array.from({length: 6}, (_, k) => +(20 * Math.log10(rms(r, k * RATE, (k + 1) * RATE) / rms(a, k * RATE, (k + 1) * RATE))).toFixed(1))}
  }
  fs.writeFileSync(path.join(USE, name + '-vs-use1.json'), JSON.stringify(out, null, 2))
  console.log(JSON.stringify(out))
}

function resolveStemPath(spec) {
  const m = /^(?:(use1|roar):)?([\w./-]+)$/.exec(spec)
  if (!m) throw Error(`bad stem reference: ${spec}`)
  const base = m[1] === 'use1' ? USE1 : m[1] === 'roar' ? ROAR : USE
  return path.join(base, m[2].endsWith('.wav32f') ? m[2] : m[2] + '.wav32f')
}

// node bake.js dial NAME SCENE knob=K metric=M target=T [method=bisect|secant lo=1 hi=4 init=1 tol=0.1 lo_from=STEM tie=LEVEL max_probes=N] [k=v ...]
// F54: supports method=secant (log-domain secant, 2-3 bakes for linear dB levels) and metric=low400 / low400_db (20-400 Hz, 0-6 s).
function dial(name, scene, tokens) {
  const opt = {method: 'bisect', lo: '1', hi: '4', tol: '0.1'}, rest = []
  const explicit = new Set()
  for (const t of tokens) {
    const m = /^(knob|metric|target|method|lo|hi|init|tol|lo_from|tie|max_probes)=(.*)$/.exec(t)
    if (m) { opt[m[1]] = m[2]; explicit.add(m[1]) } else rest.push(t)
  }
  for (const k of ['knob', 'metric', 'target']) if (!opt[k]) throw Error('dial needs ' + k + '=')
  if (!['bisect', 'secant'].includes(opt.method)) throw Error('method: bisect or secant')
  const keyOf = {rms03: 'rms03_db', roar: 'roar_db', low400: 'low400_db', low400_db: 'low400_db', hit_over_roar: 'hit_over_rms03_db', hit: 'hit_db'}
  if (!keyOf[opt.metric]) throw Error('metric: rms03, roar, low400, low400_db, hit_over_roar or hit')
  const measure = file => dialMetrics(file)[keyOf[opt.metric]]
  let target = Number(opt.target)
  if (Number.isNaN(target)) {
    const m = /^((?:(?:use1|roar):)?[\w./-]+)([+-][\d.]+)$/.exec(opt.target)
    if (!m) throw Error('target: a number or [use1:|roar:]STEM+dB')
    target = measure(resolveStemPath(m[1])) + Number(m[2])
  }
  const tol = Number(opt.tol)
  const maxProbes = Number(opt.max_probes ?? (opt.method === 'secant' ? 8 : 14))
  const probes = []
  let seconds = 0
  const probe = x => {
    const id = `dial/${name}-p${probes.length}`
    const ref = JSON.parse(fs.readFileSync(path.join(CHECK, 'reference.json'))).levels
    const toks = rest.flatMap(t => t === 'levels' && opt.tie ? Object.entries(ref).filter(([k]) => k !== opt.tie).map(([k, v]) => `${k}=${v}`) : [t])
    if (opt.tie) toks.push(`${opt.tie}=${ref[opt.tie] * x}`)
    seconds += run(id, scene, [...toks, `${opt.knob}=${x}`], `dial(${opt.method}) ${name}: ${opt.knob}=${x}${opt.tie ? ' tie ' + opt.tie : ''}`)
    const value = measure(path.join(USE, id + '.wav32f'))
    probes.push({id, [opt.knob]: x, value, error_db: value - target})
    console.log(`probe ${probes.length}: ${opt.knob}=${x.toFixed(5)} ${opt.metric}=${value.toFixed(3)} (target ${target.toFixed(3)})`)
    return value
  }
  let won = -1
  if (opt.method === 'secant') {
    const minK = explicit.has('lo') ? Number(opt.lo) : 1e-6
    const maxK = explicit.has('hi') ? Number(opt.hi) : 1e6
    const clampK = k => Math.max(minK, Math.min(maxK, k))
    let x0 = clampK(Number(opt.init ?? opt.lo))
    let v0
    if (opt.lo_from) {
      v0 = measure(resolveStemPath(opt.lo_from))
      console.log(`init (from ${opt.lo_from}): ${opt.knob}=${x0.toFixed(5)} ${opt.metric}=${v0.toFixed(3)} (target ${target.toFixed(3)})`)
    } else {
      v0 = probe(x0)
      if (!Number.isFinite(v0) || v0 < -150) throw Error(`dial(secant): ${opt.knob}=${x0} gave silent/broken metric ${v0}`)
      if (Math.abs(v0 - target) <= tol) won = probes.length - 1
    }
    let x1 = clampK(x0 * 10 ** ((target - v0) / 20))
    while (won < 0) {
      if (probes.length >= maxProbes) throw Error(`dial(secant): ${maxProbes} probes without landing within ${tol} dB`)
      const v1 = probe(x1)
      if (!Number.isFinite(v1) || v1 < -150) throw Error(`dial(secant): ${opt.knob}=${x1} gave silent/broken metric ${v1}`)
      if (Math.abs(v1 - target) <= tol) { won = probes.length - 1; break }
      const dlog = Math.log10(x1 / x0), dv = v1 - v0
      const slope = Math.abs(dv) > 1e-6 && Math.abs(dlog) > 1e-9 ? dv / dlog : 20
      const stepLog = Math.max(-2, Math.min(2, (target - v1) / slope))
      const x2 = clampK(x1 * 10 ** stepLog)
      x0 = x1; v0 = v1; x1 = x2
    }
  } else {
    let lo = Number(opt.lo), hi = Number(opt.hi)
    const vlo = opt.lo_from ? measure(resolveStemPath(opt.lo_from)) : probe(lo)
    if (vlo > target) throw Error(`dial: already above target at ${opt.knob}=${lo} (${vlo.toFixed(2)} > ${target.toFixed(2)})`)
    if (probe(hi) < target) throw Error(`dial: ${opt.knob}=${hi} does not reach the target`)
    won = Math.abs(probes[probes.length - 1].error_db) <= tol ? probes.length - 1 : -1
    while (won < 0) {
      const mid = Math.sqrt(lo * hi), v = probe(mid)
      if (Math.abs(v - target) <= tol) won = probes.length - 1
      else if (v < target) lo = mid
      else hi = mid
      if (probes.length >= maxProbes) throw Error(`dial: ${maxProbes} probes without landing; widen tol`)
    }
  }
  const w = probes[won]
  for (const ext of ['.wav32f', '-events.json']) fs.copyFileSync(path.join(USE, w.id + ext), path.join(USE, name + ext))
  const result = {name, scene, method: opt.method, knob: opt.knob, metric: opt.metric, target, solved: w[opt.knob], achieved: w.value, error_db: w.error_db,
    bakes: probes.length, seconds_wall: seconds, lo_from: opt.lo_from ?? null, probes}
  fs.writeFileSync(path.join(USE, name + '-dial.json'), JSON.stringify(result, null, 2))
  console.log(JSON.stringify({...result, probes: undefined}))
  metrics(name)
}

function checkFiniteCli(files) {
  if (!files.length) throw Error('usage: bake.js check-finite FILE [FILE ...]')
  const results = []
  let ok = true
  for (const f of files) {
    const r = f.endsWith('.wav32f') ? scanWav32f(f) : scanRawF32(f, {kind: /ring/i.test(path.basename(f)) ? 'Ring' : 'f32'})
    results.push(r)
    if (!r.finite) ok = false
  }
  console.log(JSON.stringify(results.length === 1 ? results[0] : results, null, 2))
  if (!ok) process.exit(1)
}

function passesCli(scene, rawTokens) {
  const scenePath = resolveScenePath(scene)
  const {omitPatterns} = parseFlags(rawTokens)
  const all = scenePasses(scenePath)
  const omitted = expandOmitPasses(scenePath, omitPatterns)
  console.log(JSON.stringify({scene, passes: all, omitted, kept: all.filter(p => !omitted.includes(p))}, null, 2))
}

if (require.main === module) {
  const [, , step, ...args] = process.argv
  if (step === 'gains') gains()
  else if (step === 'run') run(args[0], args[1], args.slice(2), process.env.WHY ?? '')
  else if (step === 'dump') dump(args[0], args[1], Number(args[2]), args.slice(3))
  else if (step === 'metrics') metrics(args[0])
  else if (step === 'sharing') sharing(args[0], args[1], args[2])
  else if (step === 'identity') identity(args[0], args[1])
  else if (step === 'stage') stage(args)
  else if (step === 'compare') compare(args[0], args[1])
  else if (step === 'dial') dial(args[0], args[1], args.slice(2))
  else if (step === 'validate') console.log(validate(args[0]), 'modules valid')
  else if (step === 'passes') passesCli(args[0], args.slice(1))
  else if (step === 'check-finite') checkFiniteCli(args)
  else { console.error('usage: bake.js gains | run NAME SCENE [k=v...] [--omit-pass PAT] [--check-finite] | dump NAME SCENE FRAMES | metrics NAME | dial ... | passes SCENE | check-finite FILE...'); process.exit(2) }
}
module.exports = {dialMetrics, scanWav32f, scanRawF32, expandOmitPasses, scenePasses, validate}
