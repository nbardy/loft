#!/usr/bin/env node
'use strict'
// Scene-agnostic GPU audio bake driver, finiteness scanner, pass prefix resolver,
// and log-secant / bisection dial solver. Folded back from scenes/serenity_studies/sound/engine/{bake,check}.js.
//
// CLI:
//   node tools/audio_qa/bake_driver.cjs check-finite FILE [FILE ...]
//   node tools/audio_qa/bake_driver.cjs metrics FILE
//   node tools/audio_qa/bake_driver.cjs passes SCENE [--omit-pass PAT ...]
//   node tools/audio_qa/bake_driver.cjs validate SCENE
//   node tools/audio_qa/bake_driver.cjs bake SCENE --out FILE.wav32f [--tables T.json] [--frames N] [--set k=v ...] [--omit-pass PAT ...] [--check-finite]
//   node tools/audio_qa/bake_driver.cjs dial SCENE --out FILE.wav32f --knob K --metric low400_db|lufs --target T [--method secant|bisect] [--set k=v ...]
//   node tools/audio_qa/bake_driver.cjs self-test
const fs = require('node:fs')
const path = require('node:path')
const os = require('node:os')
const {execFileSync, spawnSync} = require('node:child_process')

const DEFAULT_ROOT = path.resolve(__dirname, '../..')
const DEFAULT_AGENT_BUILD = path.join(os.homedir(), '.local/bin/agent-build')
const DEFAULT_NAGA = path.join(os.homedir(), '.cargo/bin/naga')
const DEFAULT_RATE = 48000
const DEFAULT_BLOCK = 500
const DEFAULT_FPS = 96
const DEFAULT_LEAD = 140

const sleepMs = ms => {
  if (ms > 0) Atomics.wait(new Int32Array(new SharedArrayBuffer(4)), 0, 0, Math.round(ms))
}

// ---- Flag & --set helpers ----

function parseBakeFlags(tokens) {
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
    } else if (t === '--set') {
      if (i + 1 >= tokens.length) throw Error('--set requires key=value')
      setTokens.push(tokens[++i])
    } else if (t.startsWith('--set=')) {
      setTokens.push(t.slice('--set='.length))
    } else {
      setTokens.push(t)
    }
  }
  return {setTokens, omitPatterns, checkFinite}
}

// Later-wins deduplication for `--set k=v` (loft's apply_overrides takes the FIRST match via `.find`).
function dedupeSets(pairsOrTokens) {
  const pairs = pairsOrTokens.map(item => {
    if (Array.isArray(item)) return [String(item[0]), String(item[1])]
    const eq = String(item).indexOf('=')
    if (eq <= 0) throw Error(`expected key=value token, got ${JSON.stringify(item)}`)
    return [item.slice(0, eq), item.slice(eq + 1)]
  })
  return [...new Map(pairs).entries()].flatMap(([k, v]) => ['--set', `${k}=${v}`])
}

// ---- agent-build runner with exit-69 exponential backoff retry (F59) ----

function runAgentBuild(cmd, {
  cwd = DEFAULT_ROOT,
  maxRetries = Number(process.env.BAKE_RETRIES ?? 8),
  baseBackoffS = Number(process.env.BAKE_BACKOFF_S ?? 15),
  maxBackoffS = 300,
  spawnFn = spawnSync,
  sleepFn = sleepMs,
  echoStderr = true,
  logger = msg => console.error(msg),
} = {}) {
  let attempt = 0, last = null
  const t0 = Date.now()
  const backoffs = []
  while (true) {
    last = spawnFn(cmd[0], cmd.slice(1), {cwd, stdio: ['inherit', 'inherit', 'pipe'], maxBuffer: 1 << 26})
    if (echoStderr && last.stderr) process.stderr.write(last.stderr)
    if (last.status !== 69 || attempt >= maxRetries) {
      const wall_s = (Date.now() - t0) / 1000
      const stderrText = (last.stderr || '').toString()
      const q = /acquired after (?:(\d+)m)?(\d+)s/.exec(stderrText)
      const queue_s = q ? Number(q[1] ?? 0) * 60 + Number(q[2]) : 0
      return {...last, retries: attempt, backoffs, wall_s, queue_s, bake_s: Math.max(0, wall_s - queue_s)}
    }
    const delayS = Math.min(maxBackoffS, baseBackoffS * (2 ** attempt))
    backoffs.push(delayS)
    attempt++
    logger(`agent-build exited 69 (queue timeout); retry ${attempt}/${maxRetries} after ${delayS}s backoff...`)
    sleepFn(delayS * 1000)
  }
}

// ---- Scene inspection, WGSL validation, and --omit-pass prefix matching (F20, F49, F53) ----

function showModules(scenePath, {loftBin = path.join(DEFAULT_ROOT, 'target/lab/loft'), cwd = DEFAULT_ROOT} = {}) {
  const show = execFileSync(loftBin, ['show', scenePath], {cwd, maxBuffer: 1 << 28}).toString()
  const parts = show.split(/^\/\/ ===== module (\w+) =====$/m).slice(1)
  const out = []
  for (let i = 0; i < parts.length; i += 2) {
    if (/^(cull|classify|present|Vis|Shade)/.test(parts[i])) continue
    out.push({name: parts[i], wgsl: parts[i + 1]})
  }
  return out
}

function scenePasses(scenePath, opts) {
  return showModules(scenePath, opts).map(m => m.name)
}

// Accept either an explicit pass name array or a scenePath; matches exact names or prefixes.
function expandOmitPasses(passesOrScenePath, patterns, {optional = false, ...opts} = {}) {
  if (!patterns || !patterns.length) return []
  const passes = Array.isArray(passesOrScenePath) ? passesOrScenePath : scenePasses(passesOrScenePath, opts)
  const matched = []
  for (const pat of patterns) {
    const hits = passes.filter(p => p === pat || p.startsWith(pat))
    if (!hits.length) {
      if (optional) continue
      const label = Array.isArray(passesOrScenePath) ? 'pass list' : path.basename(passesOrScenePath)
      throw Error(`--omit-pass ${JSON.stringify(pat)} matches no pass in ${label} (available: ${passes.join(', ')})`)
    }
    for (const h of hits) if (!matched.includes(h)) matched.push(h)
  }
  return matched
}

function inferSceneDims(scenePath, opts) {
  const mods = showModules(scenePath, opts)
  let modes = null, places = null
  for (const {wgsl} of mods) {
    const mm = /^\s*const M:\s*u32\s*=\s*(\d+)u;/m.exec(wgsl)
    const pm = /^\s*const P:\s*u32\s*=\s*(\d+)u;/m.exec(wgsl)
    if (mm) modes = Number(mm[1])
    if (pm) places = Number(pm[1])
  }
  return {modes, places}
}

function validateScene(scenePath, {loftBin = path.join(DEFAULT_ROOT, 'target/lab/loft'), nagaBin = DEFAULT_NAGA, cwd = DEFAULT_ROOT} = {}) {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'audio-qa-naga-'))
  const mods = showModules(scenePath, {loftBin, cwd})
  const pCounts = new Map()
  let n = 0
  try {
    for (const {name, wgsl} of mods) {
      const pm = /^\s*const P:\s*u32\s*=\s*(\d+)u;/m.exec(wgsl)
      if (pm) pCounts.set(name, Number(pm[1]))
      const file = path.join(dir, name + '.wgsl')
      fs.writeFileSync(file, wgsl)
      try {
        execFileSync(nagaBin, [file], {stdio: 'pipe'})
      } catch (e) {
        throw Error(`${scenePath}: naga rejects module ${name}:\n${e.stderr}`)
      }
      n++
    }
  } finally {
    fs.rmSync(dir, {recursive: true, force: true})
  }
  const uniqueP = [...new Set(pCounts.values())]
  if (uniqueP.length > 1) {
    throw Error(`${scenePath}: mismatched place counts across passes: ${[...pCounts.entries()].map(([k, v]) => `${k}=${v}`).join(', ')}`)
  }
  if (uniqueP.length === 1 && fs.existsSync(scenePath)) {
    const src = fs.readFileSync(scenePath, 'utf8')
    const cm = /^\s*const\s+PLACES\s*:\s*u\s*=\s*(\d+)/m.exec(src)
    if (cm && Number(cm[1]) !== uniqueP[0]) {
      throw Error(`${scenePath}: const PLACES = ${cm[1]} disagrees with schedule places = ${uniqueP[0]}`)
    }
  }
  return {modules: n, places: uniqueP[0] ?? null}
}

// ---- WAV32F I/O and NaN/inf scanners (F51) ----

function readWav32f(file) {
  const b = fs.readFileSync(file)
  if (b.length < 44 || b.toString('latin1', 0, 4) !== 'RIFF' || b.toString('latin1', 8, 12) !== 'WAVE') {
    throw Error(`${file}: not a RIFF/WAVE file`)
  }
  let fmt = null, dataOff = -1, dataLen = 0
  for (let p = 12; p + 8 <= b.length;) {
    const id = b.toString('latin1', p, p + 4)
    const size = b.readUInt32LE(p + 4)
    const body = p + 8
    if (id === 'fmt ') {
      let tag = b.readUInt16LE(body)
      if (tag === 0xFFFE && body + 26 <= b.length) tag = b.readUInt16LE(body + 24)
      fmt = {tag, channels: b.readUInt16LE(body + 2), rate: b.readUInt32LE(body + 4), bits: b.readUInt16LE(body + 14)}
    } else if (id === 'data') {
      dataOff = body
      dataLen = Math.min(size, b.length - body)
      break
    }
    p = body + size + (size & 1)
  }
  if (!fmt || dataOff < 0) throw Error(`${file}: missing fmt or data chunk`)
  if (fmt.tag !== 3 || fmt.bits !== 32 || fmt.channels !== 2) {
    throw Error(`${file}: expected stereo IEEE float32 WAV, got tag=${fmt.tag} bits=${fmt.bits} ch=${fmt.channels}`)
  }
  const byteLen = dataLen & ~7
  const interleaved = new Float32Array(b.buffer.slice(b.byteOffset + dataOff, b.byteOffset + dataOff + byteLen))
  const n = interleaved.length >> 1
  const L = new Float32Array(n), R = new Float32Array(n)
  for (let i = 0; i < n; i++) { L[i] = interleaved[2 * i]; R[i] = interleaved[2 * i + 1] }
  return {L, R, rate: fmt.rate, interleaved}
}

function writeWav32f(file, L, R, rate = DEFAULT_RATE) {
  const n = Math.min(L.length, R.length)
  const dataBytes = n * 8
  const buf = Buffer.alloc(44 + dataBytes)
  buf.write('RIFF', 0)
  buf.writeUInt32LE(36 + dataBytes, 4)
  buf.write('WAVEfmt ', 8)
  buf.writeUInt32LE(16, 16)
  buf.writeUInt16LE(3, 20)        // IEEE float
  buf.writeUInt16LE(2, 22)        // stereo
  buf.writeUInt32LE(rate, 24)
  buf.writeUInt32LE(rate * 8, 28)
  buf.writeUInt16LE(8, 32)
  buf.writeUInt16LE(32, 34)
  buf.write('data', 36)
  buf.writeUInt32LE(dataBytes, 40)
  for (let i = 0; i < n; i++) {
    buf.writeFloatLE(L[i], 44 + 8 * i)
    buf.writeFloatLE(R[i], 48 + 8 * i)
  }
  fs.mkdirSync(path.dirname(path.resolve(file)), {recursive: true})
  fs.writeFileSync(file, buf)
  return file
}

function scanWav32f(file, {samplesPerFrame = DEFAULT_BLOCK} = {}) {
  const {interleaved, rate} = readWav32f(file)
  let bad = 0, first = null
  for (let i = 0; i < interleaved.length; i++) {
    const v = interleaved[i]
    if (!Number.isFinite(v)) {
      bad++
      if (!first) {
        const frameSample = i >> 1
        first = {
          sample_index: frameSample,
          channel: (i & 1) ? 'R' : 'L',
          tick: Math.floor(frameSample / samplesPerFrame),
          time_s: +(frameSample / rate).toFixed(6),
          value: String(v),
        }
      }
    }
  }
  return {file, format: 'wav32f', rate, floats_checked: interleaved.length, non_finite_count: bad, finite: bad === 0, first}
}

function scanFloat32Array(floats, {
  file = '<memory>',
  kind = 'f32',
  frames = null,
  places = null,
  modes = null,
  samplesPerFrame = DEFAULT_BLOCK,
  lead = DEFAULT_LEAD,
  fps = DEFAULT_FPS,
} = {}) {
  let bad = 0, first = null
  if (kind === 'Ring') {
    const perTick = modes ? modes * 4 : (frames ? floats.length / frames : 4)
    for (let i = 0; i + 1 < floats.length; i += 4) {
      for (let w = 0; w < 2; w++) {
        const v = floats[i + w]
        if (!Number.isFinite(v)) {
          bad++
          if (!first) {
            const idx = i + w, tick = Math.floor(idx / perTick), rem = idx - tick * perTick
            first = {
              tick, sim_tick: tick - lead, time_s: +((tick - lead) / fps).toFixed(4),
              mode: Math.floor(rem / 4), field: w === 0 ? 're' : 'im', value: String(v),
            }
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
          info.tick = tick
          info.sim_tick = tick - lead
          info.time_s = +((tick - lead) / fps).toFixed(4)
          if (kind === 'Push' && places) {
            const cell = Math.floor(rem / 4)
            info.place = Math.floor(cell / samplesPerFrame)
            info.sample = cell % samplesPerFrame
            info.field = ['x', 'y', 'z', 'w'][rem % 4]
          } else if (kind === 'Heard' && places) {
            info.place = Math.floor(rem / samplesPerFrame)
            info.sample = rem % samplesPerFrame
          } else if (kind === 'Carried' && places) {
            const cell = Math.floor(rem / 2)
            info.place = Math.floor(cell / samplesPerFrame)
            info.sample = cell % samplesPerFrame
            info.ear = (rem & 1) ? 'R' : 'L'
          }
        }
        first = info
      }
    }
  }
  return {file, format: kind, floats_checked: floats.length, non_finite_count: bad, finite: bad === 0, first}
}

function scanRawF32(file, opts = {}) {
  const b = fs.readFileSync(file)
  const floats = new Float32Array(b.buffer.slice(b.byteOffset, b.byteOffset + (b.length & ~3)))
  return scanFloat32Array(floats, {...opts, file})
}

// ---- Audio metrics: FFT, low400_db, BS.1770-4 LUFS, residual & correlation ----

function fftInPlace(re, im) {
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

const nextPow2 = n => { let s = 1; while (s < n) s <<= 1; return s }

// BS.1770-4 gated stereo loudness (48 kHz K-weighting).
function computeLufs(L, R, from = 0, to = Math.min(L.length, R.length), rate = DEFAULT_RATE) {
  if (rate !== 48000) throw Error(`computeLufs requires 48000 Hz stereo audio, got ${rate}`)
  const len = Math.max(0, to - from)
  const block = Math.round(0.4 * rate), hop = Math.round(0.1 * rate)
  if (len < block) return -Infinity
  const kWeight = x => {
    const out = new Float64Array(len)
    let a1 = 0, a2 = 0, b1 = 0, b2 = 0, c1 = 0, c2 = 0, d1 = 0, d2 = 0
    for (let i = from; i < to; i++) {
      const v = x[i]
      const s = 1.53512485958697 * v - 2.69169618940638 * a1 + 1.19839281085285 * a2 + 1.69065929318241 * b1 - 0.73248077421585 * b2
      a2 = a1; a1 = v; b2 = b1; b1 = s
      const h = s - 2 * c1 + c2 + 1.99004745483398 * d1 - 0.99007225036621 * d2
      c2 = c1; c1 = s; d2 = d1; d1 = h
      out[i - from] = h * h
    }
    return out
  }
  const l = kWeight(L), r = kWeight(R), powers = []
  for (let s = 0; s + block <= len; s += hop) {
    let p = 0
    for (let i = s; i < s + block; i++) p += l[i] + r[i]
    powers.push(p / block)
  }
  const loud = p => (p > 0 ? -0.691 + 10 * Math.log10(p) : -Infinity)
  const mean = arr => arr.reduce((x, y) => x + y, 0) / arr.length
  const abs = powers.filter(p => loud(p) > -70)
  if (!abs.length) return -Infinity
  const rel = loud(mean(abs)) - 10
  const gated = abs.filter(p => loud(p) > rel)
  return gated.length ? loud(mean(gated)) : -Infinity
}

function measureWavMetrics(fileOrStereo, {windowS = 6, lufsWindowS = 5} = {}) {
  const {L, R, rate} = typeof fileOrStereo === 'string' ? readWav32f(fileOrStereo) : fileOrStereo
  const n = Math.min(L.length, R.length)
  const win = Math.min(n, Math.round(windowS * rate))
  const mono = new Float32Array(win)
  for (let i = 0; i < win; i++) mono[i] = 0.5 * (L[i] + R[i])

  const n3 = Math.min(win, 3 * rate)
  let e03 = 0
  for (let i = 0; i < n3; i++) e03 += mono[i] * mono[i]
  const rms03 = n3 > 0 ? Math.sqrt(e03 / n3) : 0

  const n1 = Math.min(win, rate)
  let e13 = 0
  for (let i = n1; i < n3; i++) e13 += mono[i] * mono[i]
  const roarRms = n3 > n1 ? Math.sqrt(e13 / (n3 - n1)) : 0

  const hitWin = Math.round(0.1 * rate), hitHop = Math.round(0.01 * rate)
  let hit = 0
  for (let at = 0; at + hitWin <= win; at += hitHop) {
    let w = 0
    for (let i = at; i < at + hitWin; i++) w += mono[i] * mono[i]
    hit = Math.max(hit, Math.sqrt(w / hitWin))
  }

  const size = Math.max(1 << 16, nextPow2(win))
  const re = new Float64Array(size), im = new Float64Array(size)
  let wsum = 0
  for (let i = 0; i < win; i++) {
    const w = 0.5 - 0.5 * Math.cos(2 * Math.PI * (i + 0.5) / win)
    re[i] = mono[i] * w
    wsum += w * w
  }
  fftInPlace(re, im)
  let e400 = 0
  const hz = rate / size
  for (let k = Math.max(1, Math.ceil(20 / hz)); k <= Math.min(size / 2, Math.floor(400 / hz)); k++) {
    e400 += 2 * (re[k] * re[k] + im[k] * im[k]) / (size * wsum)
  }
  const low400_rms = Math.sqrt(e400)
  const low400_db = 10 * Math.log10(Math.max(e400, 1e-20))
  const lufsWin = Math.min(n, Math.round(lufsWindowS * rate))
  const lufs = rate === 48000 ? computeLufs(L, R, 0, win, rate) : null
  const lufs_0_5 = rate === 48000 ? computeLufs(L, R, 0, lufsWin, rate) : null
  return {
    rate,
    duration_s: +(n / rate).toFixed(4),
    low400_db,
    low400_rms,
    lufs,
    lufs_0_5,
    rms03_db: 20 * Math.log10(Math.max(rms03, 1e-10)),
    roar_db: 20 * Math.log10(Math.max(roarRms, 1e-10)),
    hit_db: 20 * Math.log10(Math.max(hit, 1e-10)),
    hit_over_rms03_db: 20 * Math.log10(Math.max(hit, 1e-10) / Math.max(rms03, 1e-10)),
    rms03,
    hit_100ms_rms: hit,
  }
}

function residualDb(a, b, len = Math.min(a.length, b.length)) {
  let e = 0, s = 0
  for (let i = 0; i < len; i++) { const d = a[i] - b[i]; e += d * d; s += b[i] * b[i] }
  return 10 * Math.log10(Math.max(e, 1e-30) / Math.max(s, 1e-30))
}

function correlation(a, b, len = Math.min(a.length, b.length)) {
  let ab = 0, aa = 0, bb = 0
  for (let i = 0; i < len; i++) { ab += a[i] * b[i]; aa += a[i] * a[i]; bb += b[i] * b[i] }
  return ab / Math.sqrt(aa * bb || 1)
}

// ---- Reusable GPU bake runner + deep NaN isolation ----

function diagnoseFinite({
  scenePath,
  setTokens = [],
  omitPasses = [],
  tablesJson = null,
  frames = 764,
  fps = DEFAULT_FPS,
  lead = DEFAULT_LEAD,
  samplesPerFrame = DEFAULT_BLOCK,
  reportPath = null,
  root = DEFAULT_ROOT,
  agentBuildBin = DEFAULT_AGENT_BUILD,
  loftToolsBin = path.join(root, 'target/lab/loft-tools'),
  loftBin = path.join(root, 'target/lab/loft'),
  gpuFlag = '--gpu-share',
  memGb = '1',
  maxWait = '40',
}) {
  const {modes, places} = inferSceneDims(scenePath, {loftBin, cwd: root})
  const diagDir = fs.mkdtempSync(path.join(os.tmpdir(), 'audio-qa-finite-'))
  const tables = ['Push', 'Ring', 'Heard', 'Carried'].map(t => [t, path.join(diagDir, `${t}.f32`)])
  const diagOmits = [...new Set([...omitPasses, ...expandOmitPasses(scenePath, ['listen_end'], {optional: true, loftBin, cwd: root})])]
  const cmd = [
    agentBuildBin, gpuFlag, '--mem', String(memGb), '--max-wait', String(maxWait),
    loftToolsBin, 'dump', scenePath, ...dedupeSets(setTokens),
    ...diagOmits.flatMap(p => ['--omit-pass', p]),
    '--stream', '--skip-render', '--fps', String(fps), '--start', String(-lead / fps), '--frames', String(frames),
    '--samples-per-frame', String(samplesPerFrame), '--trim-leading-samples', String(lead * samplesPerFrame),
    ...(tablesJson ? ['--tables', tablesJson] : []),
    ...tables.flatMap(([t, f]) => ['--table', `${t}=${f}`]),
  ]
  const r = runAgentBuild(cmd, {cwd: root})
  const checks = {}
  const stageOf = {Push: 'sources', Ring: 'ring', Heard: 'ring/throat', Carried: 'listen'}
  let culprit = null
  for (const [t, f] of tables) {
    if (!fs.existsSync(f)) { checks[t] = {missing: true}; continue }
    const res = scanRawF32(f, {kind: t, frames, places, modes, samplesPerFrame, lead, fps})
    checks[t] = {...res, file: t}
    if (!res.finite && !culprit) {
      culprit = {table: t, likely_pass: stageOf[t], first: res.first, non_finite_count: res.non_finite_count}
    }
  }
  fs.rmSync(diagDir, {recursive: true, force: true})
  const report = {scene: scenePath, frames, modes, places, diag_exit: r.status, finite: !culprit, culprit, tables: checks}
  if (reportPath) {
    fs.mkdirSync(path.dirname(path.resolve(reportPath)), {recursive: true})
    fs.writeFileSync(reportPath, JSON.stringify(report, null, 2))
  }
  return report
}

function runBake({
  scenePath,
  outWav,
  extraTables = [],
  tablesJson = null,
  setTokens = [],
  omitPatterns = [],
  checkFinite = false,
  validate = true,
  frames = 764,
  fps = DEFAULT_FPS,
  lead = DEFAULT_LEAD,
  samplesPerFrame = DEFAULT_BLOCK,
  logJsonl = null,
  why = '',
  root = DEFAULT_ROOT,
  agentBuildBin = DEFAULT_AGENT_BUILD,
  loftToolsBin = path.join(root, 'target/lab/loft-tools'),
  loftBin = path.join(root, 'target/lab/loft'),
  nagaBin = DEFAULT_NAGA,
  gpuFlag = '--gpu-share',
  memGb = '1',
  maxWait = '40',
}) {
  if (!scenePath || !outWav) throw Error('runBake requires scenePath and outWav')
  if (validate) validateScene(scenePath, {loftBin, nagaBin, cwd: root})
  const omitPasses = expandOmitPasses(scenePath, omitPatterns, {loftBin, cwd: root})
  fs.mkdirSync(path.dirname(path.resolve(outWav)), {recursive: true})
  const cmd = [
    agentBuildBin, gpuFlag, '--mem', String(memGb), '--max-wait', String(maxWait),
    loftToolsBin, 'dump', scenePath, ...dedupeSets(setTokens),
    ...omitPasses.flatMap(p => ['--omit-pass', p]),
    '--stream', '--skip-render', '--fps', String(fps), '--start', String(-lead / fps), '--frames', String(frames),
    '--samples-per-frame', String(samplesPerFrame), '--trim-leading-samples', String(lead * samplesPerFrame),
    ...(tablesJson ? ['--tables', tablesJson] : []),
    '--table', `AudioOutBlock=${outWav}`,
    ...extraTables.flatMap(([tbl, dest]) => ['--table', `${tbl}=${dest}`]),
  ]
  const r = runAgentBuild(cmd, {cwd: root})
  if (r.status !== 0) {
    const errText = (r.stderr || '').toString()
    if (logJsonl) fs.appendFileSync(logJsonl, JSON.stringify({outWav, scenePath, set: setTokens, omit: omitPasses, retries: r.retries, failed: r.status, why}) + '\n')
    if (checkFinite && /non-finite|NaN|inf/i.test(errText)) {
      const diag = diagnoseFinite({scenePath, setTokens, omitPasses, tablesJson, frames, fps, lead, samplesPerFrame, reportPath: outWav.replace(/\.wav32f$/, '') + '-finite.json', root, agentBuildBin, loftToolsBin, loftBin, gpuFlag, memGb, maxWait})
      throw Error(`bake failed with non-finite sample: ${JSON.stringify(diag.culprit)}`)
    }
    throw Error(`bake exited ${r.status}`)
  }
  if (logJsonl) {
    fs.appendFileSync(logJsonl, JSON.stringify({outWav, scenePath, set: setTokens, omit: omitPasses, retries: r.retries, wall_s: r.wall_s, queue_s: r.queue_s, bake_s: r.bake_s, why}) + '\n')
  }
  let finiteReport = null
  if (checkFinite) {
    const wavScan = scanWav32f(outWav, {samplesPerFrame})
    finiteReport = {outWav, scene: scenePath, frames, wav: wavScan, finite: wavScan.finite}
    if (!finiteReport.finite || checkFinite === 'deep') {
      finiteReport.deep = diagnoseFinite({scenePath, setTokens, omitPasses, tablesJson, frames, fps, lead, samplesPerFrame, reportPath: outWav.replace(/\.wav32f$/, '') + '-finite.json', root, agentBuildBin, loftToolsBin, loftBin, gpuFlag, memGb, maxWait})
      if (!finiteReport.deep.finite) finiteReport.finite = false
    } else {
      fs.writeFileSync(outWav.replace(/\.wav32f$/, '') + '-finite.json', JSON.stringify(finiteReport, null, 2))
    }
    if (!finiteReport.finite) throw Error(`check-finite failed for ${outWav}`)
  }
  return {outWav, omitPasses, retries: r.retries, wall_s: r.wall_s, queue_s: r.queue_s, bake_s: r.bake_s, finiteReport}
}

// ---- Dial secant & bisection root-finder (F54) ----

const METRIC_KEYS = {
  low400: 'low400_db',
  low400_db: 'low400_db',
  lufs: 'lufs',
  lufs_0_5: 'lufs_0_5',
  rms03: 'rms03_db',
  rms03_db: 'rms03_db',
  roar: 'roar_db',
  roar_db: 'roar_db',
  hit: 'hit_db',
  hit_db: 'hit_db',
  hit_over_roar: 'hit_over_rms03_db',
  hit_over_rms03_db: 'hit_over_rms03_db',
}

function solveDial({
  knob = 'gain',
  metric = 'low400_db',
  target,
  method = 'secant',
  lo = null,
  hi = null,
  init = 1.0,
  initValue = null,
  tol = 0.1,
  maxProbes = method === 'secant' ? 8 : 14,
  evaluate,
  logger = () => {},
}) {
  if (!['secant', 'bisect'].includes(method)) throw Error(`method must be 'secant' or 'bisect', got ${method}`)
  if (!Number.isFinite(target)) throw Error(`target must be finite, got ${target}`)
  if (typeof evaluate !== 'function') throw Error('solveDial requires evaluate(x, probeIndex)')
  const probes = []
  const probe = x => {
    const res = evaluate(x, probes.length)
    const value = typeof res === 'number' ? res : res.value
    const extra = typeof res === 'object' && res !== null ? res : {}
    const entry = {probe: probes.length, [knob]: x, value, error_db: value - target, ...extra}
    probes.push(entry)
    logger(`probe ${probes.length}: ${knob}=${x.toPrecision(6)} ${metric}=${value.toFixed(3)} (target ${target.toFixed(3)})`)
    return value
  }
  let won = -1
  if (method === 'secant') {
    const minK = lo !== null && lo !== undefined ? Number(lo) : 1e-6
    const maxK = hi !== null && hi !== undefined ? Number(hi) : 1e6
    const clampK = k => Math.max(minK, Math.min(maxK, k))
    let x0 = clampK(Number(init ?? lo ?? 1))
    let v0
    if (initValue !== null && initValue !== undefined) {
      v0 = Number(initValue)
    } else {
      v0 = probe(x0)
      if (!Number.isFinite(v0) || v0 < -150) throw Error(`dial(secant): ${knob}=${x0} gave silent/broken metric ${v0}`)
      if (Math.abs(v0 - target) <= tol) won = probes.length - 1
    }
    let x1 = clampK(x0 * 10 ** ((target - v0) / 20))
    while (won < 0) {
      if (probes.length >= maxProbes) throw Error(`dial(secant): ${maxProbes} probes without landing within ${tol} dB`)
      const v1 = probe(x1)
      if (!Number.isFinite(v1) || v1 < -150) throw Error(`dial(secant): ${knob}=${x1} gave silent/broken metric ${v1}`)
      if (Math.abs(v1 - target) <= tol) { won = probes.length - 1; break }
      const dlog = Math.log10(x1 / x0), dv = v1 - v0
      const slope = Math.abs(dv) > 1e-6 && Math.abs(dlog) > 1e-9 ? dv / dlog : 20
      const stepLog = Math.max(-2, Math.min(2, (target - v1) / slope))
      const x2 = clampK(x1 * 10 ** stepLog)
      x0 = x1; v0 = v1; x1 = x2
    }
  } else {
    let a = Number(lo ?? 1), b = Number(hi ?? 4)
    const va = initValue !== null && initValue !== undefined ? Number(initValue) : probe(a)
    if (va > target) throw Error(`dial(bisect): already above target at ${knob}=${a} (${va.toFixed(2)} > ${target.toFixed(2)})`)
    if (Math.abs(va - target) <= tol && probes.length) won = probes.length - 1
    if (won < 0) {
      const vb = probe(b)
      if (vb < target) throw Error(`dial(bisect): ${knob}=${b} does not reach target (${vb.toFixed(2)} < ${target.toFixed(2)})`)
      if (Math.abs(vb - target) <= tol) won = probes.length - 1
    }
    while (won < 0) {
      if (probes.length >= maxProbes) throw Error(`dial(bisect): ${maxProbes} probes without landing within ${tol} dB`)
      const mid = Math.sqrt(a * b)
      const vm = probe(mid)
      if (Math.abs(vm - target) <= tol) won = probes.length - 1
      else if (vm < target) a = mid
      else b = mid
    }
  }
  const w = probes[won]
  return {method, knob, metric, target, solved: w[knob], achieved: w.value, error_db: w.error_db, bakes: probes.length, wonIndex: won, probes}
}

// ---- CPU-only self-test ----

function selfTest() {
  const assert = require('node:assert/strict')
  const tmpDir = fs.mkdtempSync(path.join(os.tmpdir(), 'bake-driver-test-'))
  try {
    // 1. Exit-69 exponential backoff retry
    let calls = 0
    const sleeps = []
    const r69 = runAgentBuild(['mock-agent-build', '--gpu-share'], {
      baseBackoffS: 2,
      maxBackoffS: 10,
      maxRetries: 4,
      echoStderr: false,
      logger: () => {},
      sleepFn: ms => sleeps.push(ms),
      spawnFn: () => {
        calls++
        if (calls <= 2) return {status: 69, stderr: Buffer.from('queue timeout\n')}
        return {status: 0, stderr: Buffer.from('acquired after 1m12s\n')}
      },
    })
    assert.equal(r69.status, 0)
    assert.equal(r69.retries, 2)
    assert.deepEqual(sleeps, [2000, 4000])
    assert.equal(r69.queue_s, 72)

    // 2. --omit-pass prefix matching & --set later-wins deduplication
    const samplePasses = ['feed', 'drift', 'ring_first', 'ring_second', 'ring_third', 'listen', 'listen_end']
    assert.deepEqual(expandOmitPasses(samplePasses, ['ring', 'listen_end']), ['ring_first', 'ring_second', 'ring_third', 'listen_end'])
    assert.throws(() => expandOmitPasses(samplePasses, ['nonexistent']), /matches no pass/)
    assert.deepEqual(expandOmitPasses(samplePasses, ['nonexistent'], {optional: true}), [])
    assert.deepEqual(dedupeSets(['throat_k=1.5', 'door=2', 'throat_k=0']), ['--set', 'throat_k=0', '--set', 'door=2'])

    // 3. Synthetic stereo WAV32F metrics (low400_db + BS.1770-4 LUFS) & finiteness scanner
    const n = 6 * DEFAULT_RATE
    const L = new Float32Array(n), R = new Float32Array(n)
    const amp = 0.25 // 100 Hz sine, RMS = 0.25 / sqrt(2) = 0.176777 -> -15.0515 dBFS
    for (let i = 0; i < n; i++) {
      const v = amp * Math.sin(2 * Math.PI * 100 * i / DEFAULT_RATE)
      L[i] = v
      R[i] = v
    }
    const cleanWav = path.join(tmpDir, 'clean.wav32f')
    writeWav32f(cleanWav, L, R, DEFAULT_RATE)
    const cleanScan = scanWav32f(cleanWav)
    assert.equal(cleanScan.finite, true)
    assert.equal(cleanScan.non_finite_count, 0)
    const m = measureWavMetrics(cleanWav)
    const expectedLow400 = 20 * Math.log10(amp / Math.SQRT2)
    assert.ok(Math.abs(m.low400_db - expectedLow400) < 0.05, `low400_db=${m.low400_db} expected~${expectedLow400}`)
    assert.ok(Number.isFinite(m.lufs) && m.lufs > -25 && m.lufs < -10, `unexpected LUFS ${m.lufs}`)

    // 4. NaN/inf detection in .wav32f and Ring raw .f32
    L[1234] = Number.NaN
    R[2000] = Number.POSITIVE_INFINITY
    const badWav = path.join(tmpDir, 'bad.wav32f')
    writeWav32f(badWav, L, R, DEFAULT_RATE)
    const badScan = scanWav32f(badWav)
    assert.equal(badScan.finite, false)
    assert.equal(badScan.non_finite_count, 2)
    assert.equal(badScan.first.sample_index, 1234)
    assert.equal(badScan.first.channel, 'L')

    const ringBuf = new Float32Array(4 * 4 * 2) // 2 ticks, 4 modes, vec4
    ringBuf[1 * 16 + 2 * 4 + 1] = Number.NaN   // tick 1, mode 2, im
    const ringPath = path.join(tmpDir, 'Ring.f32')
    fs.writeFileSync(ringPath, Buffer.from(ringBuf.buffer))
    const ringScan = scanRawF32(ringPath, {kind: 'Ring', frames: 2, modes: 4, lead: 0})
    assert.equal(ringScan.finite, false)
    assert.equal(ringScan.first.tick, 1)
    assert.equal(ringScan.first.mode, 2)
    assert.equal(ringScan.first.field, 'im')

    // 5. Dial secant root-finder (both linear & mildly compressed/nonlinear gain curve)
    const linearRes = solveDial({
      knob: 'roar_k',
      metric: 'low400_db',
      target: -12.0,
      method: 'secant',
      init: 1.0,
      tol: 0.05,
      evaluate: k => -20.0 + 20 * Math.log10(k),
    })
    assert.ok(linearRes.bakes <= 2, `linear secant should converge in <=2 probes, took ${linearRes.bakes}`)
    assert.ok(Math.abs(linearRes.error_db) <= 0.05)

    // Mild soft-clipping curve (tests actual secant slope update): y(k) = 20 log10(tanh(0.35 k))
    const nlRes = solveDial({
      knob: 'gain',
      metric: 'lufs',
      target: -6.0,
      method: 'secant',
      init: 0.5,
      tol: 0.05,
      evaluate: k => 20 * Math.log10(Math.tanh(0.35 * k)),
    })
    assert.ok(nlRes.bakes <= 5, `nonlinear secant took ${nlRes.bakes} probes`)
    assert.ok(Math.abs(nlRes.error_db) <= 0.05)

    // Bisection check
    const biRes = solveDial({
      knob: 'gain',
      metric: 'low400_db',
      target: -14.0,
      method: 'bisect',
      lo: 0.5,
      hi: 4.0,
      tol: 0.1,
      evaluate: k => -20.0 + 20 * Math.log10(k),
    })
    assert.ok(Math.abs(biRes.error_db) <= 0.1)

    const summary = {
      ok: true,
      retry_exit_69: {retries: r69.retries, backoffs_ms: sleeps, queue_s: r69.queue_s},
      omit_pass_prefix: expandOmitPasses(samplePasses, ['ring', 'listen_end']),
      clean_wav_metrics: {low400_db: +m.low400_db.toFixed(3), lufs: +m.lufs.toFixed(3)},
      bad_wav_first: badScan.first,
      bad_ring_first: ringScan.first,
      dial_secant_linear: {solved: +linearRes.solved.toFixed(5), bakes: linearRes.bakes, error_db: +linearRes.error_db.toFixed(4)},
      dial_secant_nonlinear: {solved: +nlRes.solved.toFixed(5), bakes: nlRes.bakes, error_db: +nlRes.error_db.toFixed(4)},
      dial_bisect: {solved: +biRes.solved.toFixed(5), bakes: biRes.bakes, error_db: +biRes.error_db.toFixed(4)},
    }
    console.log(JSON.stringify(summary, null, 2))
    return summary
  } finally {
    fs.rmSync(tmpDir, {recursive: true, force: true})
  }
}

// ---- CLI ----

function parseCliOpts(argv) {
  const opts = {sets: [], omits: [], tables: []}
  const pos = []
  for (let i = 0; i < argv.length; i++) {
    const a = argv[i]
    if (a === '--out') opts.out = argv[++i]
    else if (a === '--tables') opts.tablesJson = argv[++i]
    else if (a === '--table') opts.tables.push(argv[++i].split('='))
    else if (a === '--frames') opts.frames = Number(argv[++i])
    else if (a === '--fps') opts.fps = Number(argv[++i])
    else if (a === '--lead') opts.lead = Number(argv[++i])
    else if (a === '--samples-per-frame') opts.samplesPerFrame = Number(argv[++i])
    else if (a === '--set') opts.sets.push(argv[++i])
    else if (a === '--omit-pass') opts.omits.push(argv[++i])
    else if (a.startsWith('--omit-pass=')) opts.omits.push(a.slice('--omit-pass='.length))
    else if (a === '--check-finite') opts.checkFinite = 'normal'
    else if (a === '--check-finite=deep') opts.checkFinite = 'deep'
    else if (a === '--no-validate') opts.validate = false
    else if (a === '--knob') opts.knob = argv[++i]
    else if (a === '--metric') opts.metric = argv[++i]
    else if (a === '--target') opts.target = argv[++i]
    else if (a === '--method') opts.method = argv[++i]
    else if (a === '--lo') opts.lo = Number(argv[++i])
    else if (a === '--hi') opts.hi = Number(argv[++i])
    else if (a === '--init') opts.init = Number(argv[++i])
    else if (a === '--tol') opts.tol = Number(argv[++i])
    else if (a === '--max-probes') opts.maxProbes = Number(argv[++i])
    else if (a === '--log') opts.logJsonl = argv[++i]
    else pos.push(a)
  }
  return {opts, pos}
}

function main(argv) {
  const [cmd, ...rest] = argv
  if (cmd === 'self-test') {
    selfTest()
  } else if (cmd === 'check-finite') {
    if (!rest.length) throw Error('usage: bake_driver.cjs check-finite FILE [FILE ...]')
    const results = rest.map(f => f.endsWith('.wav32f') ? scanWav32f(f) : scanRawF32(f, {kind: /ring/i.test(path.basename(f)) ? 'Ring' : 'f32'}))
    console.log(JSON.stringify(results.length === 1 ? results[0] : results, null, 2))
    if (results.some(r => !r.finite)) process.exit(1)
  } else if (cmd === 'metrics') {
    if (!rest[0]) throw Error('usage: bake_driver.cjs metrics FILE.wav32f')
    console.log(JSON.stringify(measureWavMetrics(rest[0]), null, 2))
  } else if (cmd === 'passes') {
    const {opts, pos} = parseCliOpts(rest)
    if (!pos[0]) throw Error('usage: bake_driver.cjs passes SCENE [--omit-pass PAT ...]')
    const scenePath = path.resolve(pos[0])
    const all = scenePasses(scenePath)
    const omitted = expandOmitPasses(all, opts.omits)
    console.log(JSON.stringify({scene: scenePath, passes: all, omitted, kept: all.filter(p => !omitted.includes(p))}, null, 2))
  } else if (cmd === 'validate') {
    if (!rest[0]) throw Error('usage: bake_driver.cjs validate SCENE')
    console.log(JSON.stringify(validateScene(path.resolve(rest[0])), null, 2))
  } else if (cmd === 'bake') {
    const {opts, pos} = parseCliOpts(rest)
    if (!pos[0] || !opts.out) throw Error('usage: bake_driver.cjs bake SCENE --out OUT.wav32f [--set k=v ...] [--omit-pass PAT ...] [--check-finite]')
    const res = runBake({
      scenePath: path.resolve(pos[0]),
      outWav: path.resolve(opts.out),
      extraTables: opts.tables,
      tablesJson: opts.tablesJson ? path.resolve(opts.tablesJson) : null,
      setTokens: opts.sets,
      omitPatterns: opts.omits,
      checkFinite: opts.checkFinite ?? false,
      validate: opts.validate !== false,
      frames: opts.frames ?? 764,
      fps: opts.fps ?? DEFAULT_FPS,
      lead: opts.lead ?? DEFAULT_LEAD,
      samplesPerFrame: opts.samplesPerFrame ?? DEFAULT_BLOCK,
      logJsonl: opts.logJsonl ?? null,
    })
    console.log(JSON.stringify(res, null, 2))
  } else if (cmd === 'dial') {
    const {opts, pos} = parseCliOpts(rest)
    if (!pos[0] || !opts.out || !opts.knob || !opts.metric || opts.target === undefined) {
      throw Error('usage: bake_driver.cjs dial SCENE --out OUT.wav32f --knob K --metric low400_db|lufs --target T [--method secant|bisect]')
    }
    const metricKey = METRIC_KEYS[opts.metric]
    if (!metricKey) throw Error(`unknown metric ${opts.metric}; expected one of: ${Object.keys(METRIC_KEYS).join(', ')}`)
    let target = Number(opts.target)
    if (Number.isNaN(target)) {
      const m = /^(.+\.wav32f)([+-][\d.]+)$/.exec(opts.target)
      if (!m) throw Error('target must be a finite number or FILE.wav32f[+/-]dB')
      target = measureWavMetrics(path.resolve(m[1]))[metricKey] + Number(m[2])
    }
    const scenePath = path.resolve(pos[0])
    const outPath = path.resolve(opts.out)
    const dir = path.dirname(outPath), base = path.basename(outPath, '.wav32f')
    const res = solveDial({
      knob: opts.knob,
      metric: opts.metric,
      target,
      method: opts.method ?? 'secant',
      lo: opts.lo ?? null,
      hi: opts.hi ?? null,
      init: opts.init ?? 1.0,
      tol: opts.tol ?? 0.1,
      maxProbes: opts.maxProbes,
      logger: msg => console.log(msg),
      evaluate: (x, idx) => {
        const probeWav = path.join(dir, `${base}-p${idx}.wav32f`)
        runBake({
          scenePath,
          outWav: probeWav,
          tablesJson: opts.tablesJson ? path.resolve(opts.tablesJson) : null,
          setTokens: [...opts.sets, `${opts.knob}=${x}`],
          omitPatterns: opts.omits,
          checkFinite: opts.checkFinite ?? false,
          validate: idx === 0 && opts.validate !== false,
          frames: opts.frames ?? 764,
          fps: opts.fps ?? DEFAULT_FPS,
          lead: opts.lead ?? DEFAULT_LEAD,
          samplesPerFrame: opts.samplesPerFrame ?? DEFAULT_BLOCK,
          logJsonl: opts.logJsonl ?? null,
          why: `dial(${opts.method ?? 'secant'}) ${opts.knob}=${x}`,
        })
        return {value: measureWavMetrics(probeWav)[metricKey], wav: probeWav}
      },
    })
    fs.copyFileSync(res.probes[res.wonIndex].wav, outPath)
    console.log(JSON.stringify(res, null, 2))
  } else {
    console.error('usage: bake_driver.cjs self-test | check-finite FILE... | metrics FILE | passes SCENE | validate SCENE | bake SCENE --out FILE | dial SCENE --out FILE --knob K --metric M --target T')
    process.exit(2)
  }
}

if (require.main === module) main(process.argv.slice(2))

module.exports = {
  parseBakeFlags,
  dedupeSets,
  runAgentBuild,
  showModules,
  scenePasses,
  expandOmitPasses,
  inferSceneDims,
  validateScene,
  readWav32f,
  writeWav32f,
  scanWav32f,
  scanFloat32Array,
  scanRawF32,
  fftInPlace,
  computeLufs,
  measureWavMetrics,
  residualDb,
  correlation,
  diagnoseFinite,
  runBake,
  solveDial,
  METRIC_KEYS,
  selfTest,
}
