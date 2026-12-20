// Fork of scenes/orbital_burn/sound.js (bakeScore at b01fb0fa), split so the
// chamber stem can be swapped. The throat, iris, escape, jump and the shared
// return are copied verbatim. renderOriginal() keeps the shipped order of
// floating-point additions, so variant 0 is bit-identical to score.wav.
const mixSpatial = require('../../../stdlib/audio/spatial/propagation.js')
const lens = require('../../orbital_burn/preview.js')

const RATE = 48000, LENGTH = 18 * RATE, TICKS = 13 * 96
const {sin, cos, exp, sqrt, min, max} = Math
const tau = 2 * Math.PI, dt = tau / RATE

function rise(a, b, t) {
  const s = Math.min(1, Math.max(0, (t - a) / (b - a)))
  return s * s * (3 - 2 * s)
}

// Independent turbulence on each side. Two integrators roll the top
// octave off the jet. Subtract slow drift so noise never becomes thrust.
function band(seed, low, high) {
  const a = 1 - exp(-dt * low), b = 1 - exp(-dt * high)
  const level = Math.sqrt(12 / b)
  let bass = 0, top = 0, body = 0
  return () => {
    seed = (Math.imul(1664525, seed) + 1013904223) >>> 0
    top += b * (seed / 2147483648 - 1 - top)
    body += b * (top - body)
    bass += a * (body - bass)
    return (body - bass) * level
  }
}

function panel(hz, q) {
  const w = 2 * Math.PI * hz / RATE, r = Math.exp(-w / (2 * q))
  const a = 2 * r * Math.cos(w), b = r * r, c = (1 - b) * Math.sin(w)
  let x = 0, y = 0
  return drive => {
    const s = a * x - b * y + c * drive
    y = x; x = s
    return s
  }
}

// The ears follow the rolled lens throughout the pullback.
function listener(t) {
  const {side, up, front, roll, eye, dz} = lens(t, 1200, 520, {})
  const distance = Math.hypot(eye[0], eye[1], eye[2] + 1.79)
  const reference = .64 + 3.26 * Math.tanh(.25 * max(0, distance - .4))
  const wall = .32 * rise(.4, 7, distance)
  return {
    dz, reference, inside: 1 - rise(.4, 1.8, distance), near: 1 - rise(1.8, 7, distance),
    at(x, y, z) {
      const dot = v => (x - eye[0]) * v[0] + (y - eye[1]) * v[1] + (z - eye[2]) * v[2]
      const r = dot(side), u = dot(up)
      return [r * cos(roll) + u * sin(roll), u * cos(roll) - r * sin(roll), dot(front), wall]
    }
  }
}

// Classify the replay once. Events keep their world position as well as the
// listener-space position the shipped voices use. No silent repair.
function prepare(replay) {
  if (!Array.isArray(replay) || replay.length !== 18 * 96 + 1)
    throw Error('Expected an 18 second score replay at 96 Hz')
  const frames = [], flashCount = new Uint32Array(TICKS), contactCount = new Uint32Array(TICKS)
  const flashes = [], strikes = []
  const valid = (event, size) => Array.isArray(event) && event.length === size &&
    Number.isInteger(event[0]) && event[0] > 0 && event.every(Number.isFinite)
  for (let frame = 0; frame <= TICKS; frame++) {
    const [opening, heat, thrust, pressure, lit, hits] = replay[frame]
    if (![opening, heat, thrust, pressure].every(Number.isFinite) ||
       !lit.every(e => valid(e, 5)) || !hits.every(e => valid(e, 4))) throw Error('Invalid score tick ' + frame)
    const t = frame / 96, head = listener(t)
    frames.push({heat, pressure, opening, thrust, head})
    if (t > 12.55) continue
    contactCount[frame] = hits.length
    flashCount[frame] = lit.length
    for (const [id, x, y, z] of hits)
      strikes.push({frame, id, x, y, z, position: head.at(x, y, z), reference: head.reference, pressure})
    for (const [id, x, y, z, hot] of lit)
      flashes.push({frame, id, x, y, z, hot, position: head.at(x, y, z), reference: head.reference})
  }
  return {rate: RATE, length: LENGTH, frames, flashes, strikes, flashCount, contactCount,
          listener, rise, band, panel, spatialVoice: mixSpatial}
}

function density(values, frame) {
  let sum = 0
  for (let k = max(0, frame - 2); k <= frame + 2; k++) sum += values[k]
  return sum
}

function emberGrain(L, R, onset, seed, hot, position, reference, level) {
  const grit = (seed >>> 9) / 8388608
  const spray = band(seed, 1060 + 980 * grit, 4900 + 1800 * hot + 900 * grit)
  const gain = level * (.48 + grit * grit + .38 * hot)
  const cool = Math.exp(-1 / (48000 * (.004 + .004 * hot + .002 * grit)))
  const snap = cool ** 5
  const dry = new Float32Array(1440)
  let tail = 1, edge = 1, phase = 0
  for (let i = 0; i < dry.length; i++) {
    phase += .0001309 * (314 + 478 * grit + 317 * tail)
    const voice = spray() * (.43 * tail + edge) + .58 * Math.sin(phase) * tail
    dry[i] = gain * voice * rise(0, 16, i) * (1 - rise(1152, 1440, i))
    tail *= cool
    edge *= snap
  }
  mixSpatial(L, R, dry, onset, position, reference)
}

// Variant 0, part 1: the shipped fracture chirp per brightness crossing.
function originalFlashes(scene, L, R) {
  for (const {frame, id, hot, position, reference} of scene.flashes) {
    const seed = Math.imul(id, 0x9e3779b1) ^ Math.imul(frame, 0x85ebca6b)
    const onset = frame * 500 + Math.floor((seed & 511) * 500 / 512)
    const gain = .036 / sqrt(1 + .205 * density(scene.flashCount, frame))
    emberGrain(L, R, onset, seed, hot, position, reference, gain)
  }
}

// Variant 0, part 2: two quartz modes per first contact tick.
function originalStrikes(scene, L, R) {
  for (const {frame, id, position, reference, pressure} of scene.strikes) {
    const seed = Math.imul(id, 0x632be59b) ^ Math.imul(frame, 0x85ebca6b)
    const pitch = .83 + .34 * (seed >>> 12) / 1048576 + .085 * pressure
    const flake = band(seed, 740, 5300), dry = new Float32Array(4320)
    const strength = .036 * (.65 + (seed & 255) / 340) / sqrt(1 + .36 * density(scene.contactCount, frame))
    const vent = band(seed ^ 0x253, 1500, 4400)
    for (let i = 0; i < dry.length; i++) {
      const t = i / RATE, phase = t * tau * pitch
      const body = sin(834 * phase) * exp(-47 * t) + .48 * sin(2174 * phase) * exp(-72 * t)
      const gas = .42 * vent() * rise(.003, .011, t) * exp(-53 * t)
      dry[i] = strength * rise(0, .00068, t) * (body + gas + .93 * flake() * exp(-520 * t)) * (1 - rise(.063, .09, t))
    }
    mixSpatial(L, R, dry, frame * 500, position, reference)
  }
}

// The 8 ascending FM-chirp petal "dog latch" strikes (t = 5.96..7.00 s and
// 9.87..10.54 s). Split out so callers can drop them cleanly (dogs = false)
// without breaking bakeOriginal's bit-identical score.wav contract.
function renderDogs(scene, L, R) {
  const {frames} = scene
  const rate = RATE, spatialVoice = mixSpatial
  for (let k = 0; k < 4; k++) {
    const axis = tau * (k + .33) / 4, pitch = .91 + .063 * k
    const strike = (threshold, weight) => {
      const index = frames.findIndex(f => f.opening >= threshold)
      if (index < 0) return
      const head = frames[index].head, radius = .46 + .38 * threshold
      const position = head.at(radius * cos(axis), radius * sin(axis), -1.57)
      const steel = band(index * 4423 + k, 710, 7800), dry = new Float32Array(16800)
      for (let i = 0; i < dry.length; i++) {
        const age = i / rate, p = tau * age * pitch
        const hit = .18 * sin(134 * p + 1.7 * (1 - exp(-130 * age))) * exp(-30 * age)
        const ring = .069 * sin(647 * p) * exp(-22 * age) + .032 * sin(1735 * p) * exp(-29 * age)
        dry[i] = weight * rise(0, .0011, age) * (.091 * steel() * exp(-186 * age) + hit + ring)
      }
      spatialVoice(L, R, dry, index * 500, position, head.reference)
    }
    strike(.255 + .027 * k, .82)
    strike(.72 + .028 * k, 1.2)
  }
}

// Everything that is not the chamber: dogs, throat, iris ports, jump, plume.
// Copied from bakeScore; adds into L and R in the shipped order.
function renderRest(scene, L, R, wake = true, dogs = true) {
  const {frames, flashCount: flashes} = scene
  const rate = RATE, spatialVoice = mixSpatial
  if (dogs) renderDogs(scene, L, R)

  const low = band(483, 21, 106), valve = band(193, 99, 721), breath = band(319, 369, 3780)
  const keel = panel(48, 4.7), frameMode = panel(92, 5.4), duct = panel(279, 5.1), caseMode = panel(524, 6.9)
  const air = new Float32Array(13 * rate), port = new Float32Array(13 * rate)
  const exhaust = band(521, 369, 3780)
  let wheel = 0, vane = 0, tremor = 0, flux = 0, previousOpen = 0, servo = 0
  for (let i = 0; i < air.length; i++) {
    const tick = Math.floor(i / 500), u = (i - tick * 500) / 500
    const a = frames[tick], b = frames[tick + 1]
    const pressure = a.pressure + u * (b.pressure - a.pressure)
    const open = a.opening + u * (b.opening - a.opening)
    const heat = a.heat + u * (b.heat - a.heat)
    const vent = a.thrust + u * (b.thrust - a.thrust)
    const load = rise(.05, .86, pressure), power = rise(.001, .14, vent)
    const sub = low(), mid = valve(), edge = breath()
    flux += .00084 * (min(1, flashes[tick] / 12) - flux)
    tremor += .00019 * (flux - tremor)
    const velocity = min(1, Math.abs(open - previousOpen) * rate * 2.2)
    previousOpen = open
    servo += .00057 * (velocity - servo)
    wheel += dt * (31.2 + 9.4 * load + 6 * heat + 23 * power + .55 * sub)
    vane += dt * (192 + 183 * servo + 243 * power + 2.1 * mid)
    const breathLoad = min(1, heat * 2.6 + 1.6 * tremor)
    const inside = a.head.inside + u * (b.head.inside - a.head.inside)
    const filling = .21 + .58 * breathLoad + .39 * load + .23 * power + inside * .24 * (1 - breathLoad)
    const stroke = rise(.31, .98, sin(wheel + .046 * sin(.33 * wheel))) - .252
    const drive = filling * (stroke + .29 * sub) + .46 * flux * mid
    const body = .172 * keel(drive) + .114 * frameMode(drive) + .052 * drive
    const casing = caseMode(mid + .38 * edge)
    const vibration = servo * (.025 * sin(vane + .38 * sin(wheel)) + .041 * casing)
    const spool = power * (.049 * sin(vane * .5) + .017 * sin(vane * 1.5 + .7 * sin(wheel)))
    const core = body + vibration + spool + .033 * filling * sub
    const demand = .095 * breathLoad + .16 * flux
    const near = a.head.near + u * (b.head.near - a.head.near)
    const chamber = .025 + .033 * load + demand / (1 + demand * (4.08 * inside + 1.32 * near)) + .067 * power
    air[i] = chamber * (.34 * mid + .71 * duct(mid) + .109 * edge) + .047 * servo * casing
    port[i] = chamber * .109 * exhaust()
    const conducted = core + .012 * servo * mid
    L[i] += conducted
    R[i] += conducted
  }

  for (const [dry, z] of [[air, -1.91], [port, -1.79]]) {
    const r = frames[0].head.reference
    let gain = 1
    for (let i = 0; i < dry.length; i += 500) {
      const {head} = frames[i / 500 + 1]
      const [x, y, d] = head.at(0, 0, z), d2 = x * x + y * y + d * d, ref = head.reference
      const next = ref / r * sqrt((r * r + d2) / (ref * ref + d2))
      for (let j = 0; j < 500; j++) dry[i + j] *= gain + (next - gain) * j / 500
      gain = next
    }
    for (let i = 0; i < 700; i++) dry[dry.length - 1 - i] *= rise(0, 700, i)
    spatialVoice(L, R, dry, 0, t => listener(t).at(0, 0, z), r)
  }

  const blast = band(9093, 730, 6200), eddy = band(157, 122, 1950), rumble = band(381, 23, 96)
  const slab = panel(38, 6.8), beam = panel(69, 5.7), fitting = panel(113, 6.7)
  const plume = new Float32Array(Math.round(1.31 * rate))
  const releases = [[0, 1], [.147, .55], [.392, .40]]
  for (let i = 0; i < 2.8 * rate; i++) {
    const u = i / rate
    let force = 0, fronts = 0, flow = 0
    for (const [at, gain] of releases) {
      const age = u - at
      if (age < 0) continue
      const surge = rise(0, .00051, age) * exp(-98 * age)
      force += gain * (surge - .43 * rise(.004, .012, age) * exp(-36 * age))
      fronts += gain * surge
      flow += gain * rise(0, .042, age) * exp(-2.5 * age)
    }
    const shock = .61 * force + .97 * slab(force) + .67 * beam(force) + .47 * fitting(force)
    const press = flow * (.188 * rumble() + .041 * eddy()) + .056 * fronts * blast()
    const idx = 13 * rate + i
    L[idx] += shock + press
    R[idx] += shock + press
    if (i < plume.length) {
      const pass = rise(.004, .136, u) * (1 - rise(.84, 1.29, u))
      const phase = tau * (89 * u + 66 * u * u)
      plume[i] = pass * (.134 * sin(phase + .23 * sin(.39 * phase)) + .061 * sin(2.16 * phase)
                    + .10 * eddy() + .044 * blast())
    }
  }
  spatialVoice(L, R, plume, 13 * rate, u => {
    const head = listener(13 + u)
    const dz = 15 * Math.log1p(head.dz / 15)
    const [x, y, z] = head.at(0, 0, -2.25 - head.dz + dz)
    return [x, y, z]
  }, 12)

  // The two wake partials are written straight into the bus in the shipped
  // master loop. Keep them here so master() stays linear and chamber-free.
  if (!wake) return
  const washL = band(804, 168, 2440), washR = band(283, 168, 2440)
  for (let i = 13 * rate; i < LENGTH; i++) {
    const u = i / rate - 13
    const halo = rise(0, .19, u) * exp(-1.93 * u)
    const wake = rise(1.09, 1.29, u) * exp(-2.7 * max(0, u - 1.26))
    const tail = rise(.27, 1.46, u) * exp(-.71 * max(0, u - 1.46))
    L[i] += (.092 * halo + .041 * wake) * washL() + tail * (.064 * sin(tau * 146.83 * u) + .035 * sin(tau * 329.52 * u))
    R[i] += (.092 * halo + .041 * wake) * washR() + tail * (.064 * sin(tau * 146.83 * u) + .035 * sin(tau * 329.96 * u))
  }
}

// The shared four-line return, DC trap and film envelope. Linear in L and R.
// Returns the sample peak. The caller applies the single film-wide scale.
function master(L, R) {
  const lines = [1499, 1997, 2671, 3541].map(n => new Float32Array(n))
  let a = 0, b = 0, c = 0, d = 0, dcL = 0, dcR = 0, peak = 0
  const [A, B, C, D] = lines
  for (let i = 0; i < LENGTH; i++) {
    const t = i / RATE, warp = rise(13.12, 13.68, t)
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
    peak = max(peak, Math.abs(L[i]), Math.abs(R[i]))
  }
  return peak
}

// The shipped film, in the shipped order. In bakeScore the wake partials are
// added inside the master loop, sample by sample, after the chamber, throat
// and jump. Adding them into the bus beforehand rounds differently, so this
// path keeps them inside the loop. Do not "simplify" it into renderRest.
function bakeOriginal(replay) {
  const scene = prepare(replay)
  const L = new Float32Array(LENGTH), R = new Float32Array(LENGTH)
  originalFlashes(scene, L, R)
  originalStrikes(scene, L, R)
  renderRest(scene, L, R, false)
  const washL = band(804, 168, 2440), washR = band(283, 168, 2440)
  const lines = [1499, 1997, 2671, 3541].map(n => new Float32Array(n))
  let a = 0, b = 0, c = 0, d = 0, dcL = 0, dcR = 0, peak = 0
  const [A, B, C, D] = lines
  for (let i = 0; i < LENGTH; i++) {
    const t = i / RATE, u = t - 13, warp = rise(13.12, 13.68, t)
    if (u >= 0) {
      const halo = rise(0, .19, u) * exp(-1.93 * u)
      const wake = rise(1.09, 1.29, u) * exp(-2.7 * max(0, u - 1.26))
      const tail = rise(.27, 1.46, u) * exp(-.71 * max(0, u - 1.46))
      L[i] += (.092 * halo + .041 * wake) * washL() + tail * (.064 * sin(tau * 146.83 * u) + .035 * sin(tau * 329.52 * u))
      R[i] += (.092 * halo + .041 * wake) * washR() + tail * (.064 * sin(tau * 146.83 * u) + .035 * sin(tau * 329.96 * u))
    }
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
    peak = max(peak, Math.abs(L[i]), Math.abs(R[i]))
  }
  if (!(peak > 0 && Number.isFinite(peak))) throw Error('Invalid drive score')
  const scale = .812 / peak
  for (let i = 0; i < LENGTH; i++) { L[i] *= scale; R[i] *= scale }
  return {L, R, scale}
}

module.exports = {RATE, LENGTH, TICKS, prepare, listener, rise, band, panel, master, renderRest, renderDogs,
  bakeOriginal, originalFlashes, originalStrikes, mixSpatial}
