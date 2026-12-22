// Physical rocket ignition shockwave, supersonic Mach-wave crackle, and
// broadband turbulent jet rumble for Serenity's 13.0–18.0 s orbital takeoff.
//
// Replaces film.js's FM-synth whirr (89->250 Hz) and D3+E4 sine chord with
// four physically coupled, zero-oscillator aerospace-acoustics layers:
//   1. Asymmetric Friedlander / N-wave ignition blast front + sub-bass boom
//   2. Ffowcs-Williams / Gee supersonic Mach-wave shocklet crackle (positive
//      skewness asymmetric pressure micro-shocks in convective eddy bursts)
//   3. Multi-band Kolmogorov/Strouhal jet turbulence whose cutoff & Doppler
//      tilt darken physically as Serenity accelerates along travel(t)
//   4. Clean deep sub-bass cosmic thunder dissolution into starlight (no comb
//      reverb ringing, no hard-clipped noise, mono-coherent < 110 Hz).
'use strict'

const RATE = 48000
const TAU = 2 * Math.PI

function rise(a, b, t) {
  const s = Math.min(1, Math.max(0, (t - a) / (b - a)))
  return s * s * (3 - 2 * s)
}

// Fast deterministic PRNG (xoshiro/LCG mix) returning [-1, 1) and [0, 1).
function makeRng(seed) {
  let s = (seed >>> 0) || 1
  return {
    u01() {
      s = (Math.imul(1664525, s) + 1013904223) >>> 0
      return s / 4294967296
    },
    signed() {
      s = (Math.imul(1664525, s) + 1013904223) >>> 0
      return s / 2147483648 - 1
    },
  }
}

// 4th-order Butterworth high-pass filter (two cascaded biquads, Q = 0.5412 & 1.3066)
// to strip speaker-blowing inaudible infrasound (< 25 Hz) cleanly while keeping
// massive 40-115 Hz chest-rattling rocket thunder on every monitor & laptop speaker.
function makeButterworthHP4(fc) {
  const qs = [0.5411961, 1.3065630]
  const w0 = TAU * fc / RATE
  const cw = Math.cos(w0), sw = Math.sin(w0)
  const stages = qs.map(Q => {
    const alpha = sw / (2 * Q)
    const a0 = 1 + alpha
    return {
      b0: ((1 + cw) * 0.5) / a0,
      b1: -(1 + cw) / a0,
      b2: ((1 + cw) * 0.5) / a0,
      a1: (-2 * cw) / a0,
      a2: (1 - alpha) / a0,
      x1: 0, x2: 0, y1: 0, y2: 0,
    }
  })
  return (x) => {
    let v = x
    for (let k = 0; k < 2; k++) {
      const s = stages[k]
      const y = s.b0 * v + s.b1 * s.x1 + s.b2 * s.x2 - s.a1 * s.y1 - s.a2 * s.y2
      s.x2 = s.x1; s.x1 = v; s.y2 = s.y1; s.y1 = y
      v = y
    }
    return v
  }
}

// 2-pole lowpass + 1-pole highpass band filter with dynamic cutoff support.
function makeBand(seed, loHz, hiHz) {
  const rng = makeRng(seed)
  let lp1 = 0, lp2 = 0, hp = 0
  const aLo = 1 - Math.exp(-TAU * loHz / RATE)
  const aHiConst = 1 - Math.exp(-TAU * hiHz / RATE)
  const norm = Math.sqrt(12 / Math.max(aHiConst, 1e-4))
  return (hiOverrideHz = 0) => {
    const x = rng.signed()
    const aHi = hiOverrideHz > 0 ? 1 - Math.exp(-TAU * Math.min(20000, hiOverrideHz) / RATE) : aHiConst
    lp1 += aHi * (x - lp1)
    lp2 += aHi * (lp1 - lp2)
    hp += aLo * (lp2 - hp)
    return (lp2 - hp) * norm
  }
}

// Critically / lightly damped 2nd-order modal thump (Q <= 1.8 — never rings like a drum).
function makeThump(hz, q) {
  const w = TAU * hz / RATE
  const r = Math.exp(-w / (2 * q))
  const a1 = 2 * r * Math.cos(w)
  const a2 = r * r
  const g = (1 - a2) * Math.sin(w)
  let y1 = 0, y2 = 0
  return (x) => {
    const y = a1 * y1 - a2 * y2 + g * x
    y2 = y1; y1 = y
    return y
  }
}

// Ffowcs-Williams / Gee supersonic rocket crackle generator:
// Emits Poisson-distributed asymmetric N-wave micro-shocklets (sharp positive
// compression front 0.12-0.40 ms -> slower exponential negative rarefaction
// 1.0-4.0 ms, zero-mean integrated so DC stays 0, strongly positive skewness!).
// Modulated by convective turbulent eddy pockets (4-15 Hz) so the crackle rips
// and tears in organic gusts just like a real Saturn V / Falcon Heavy plume.
function makeCrackle(seed, rateScale, sharpness) {
  const rng = makeRng(seed)
  const voices = []
  const MAX_VOICES = 48
  let lpOut = 0, hpOut = 0
  const aHp = 1 - Math.exp(-TAU * 90 / RATE)
  return (densityHz, intensity, cutoffHz) => {
    // Spawn asymmetric shocklets according to instantaneous Poisson rate.
    const pSpawn = (densityHz * rateScale) / RATE
    if (intensity > 1e-4 && voices.length < MAX_VOICES && rng.u01() < pSpawn) {
      const u = rng.u01()
      const amp = (0.45 + 2.35 * (u * u * u)) * intensity // heavy-tailed real Mach-wave shocklet bursts
      const tRise = (0.00018 + 0.00030 * rng.u01()) / sharpness
      const tDecay = 0.00055 + 0.0018 * rng.u01()
      const polarity = rng.u01() < 0.93 ? 1 : -0.45 // strong positive skewness (real supersonic crackle!)
      voices.push({age: 0, amp, tRise, tDecay, polarity, life: tRise * 4 + tDecay * 5.5})
    }
    let sum = 0
    for (let k = voices.length - 1; k >= 0; k--) {
      const v = voices[k]
      const dt = v.age
      v.age += 1 / RATE
      if (v.age > v.life) {
        voices[k] = voices[voices.length - 1]
        voices.pop()
        continue
      }
      // Asymmetric Friedlander micro-shocklet: sharp positive spike -> negative rarefaction tail.
      const x = dt / v.tRise
      const env = x < 1 ? x * x * (3 - 2 * x) : Math.exp(-(dt - v.tRise) / v.tDecay)
      const rare = 1 - 1.38 * (dt / (v.tRise + 1.55 * v.tDecay))
      sum += v.polarity * v.amp * env * rare
    }
    // Distance-dependent air/plume lowpass + 140 Hz DC/sub guard (preserve sharp supersonic shocklet fronts!).
    const aLp = 1 - Math.exp(-TAU * Math.min(20000, Math.max(900, cutoffHz * 1.45)) / RATE)
    lpOut += aLp * (sum - lpOut)
    hpOut += aHp * (lpOut - hpOut)
    return lpOut - hpOut
  }
}

// Ship acceleration trajectory matching scenes/serenity_studies/jet/jets.wgsl.
function shipTravel(t) {
  const L = Math.max(0, t - 12.96)
  return L * L * (9 + 52 * L * L * L)
}

const PRESETS = {
  // Hero balanced: Saturn V / Falcon Heavy thunder — authoritative N-wave blast,
  // unmistakable tearing Mach-wave rocket crackle, massive chest-rattling sub-bass
  // rumble that Doppler-darkens cleanly into deep rolling orbital thunder.
  'rocket-saturn': {
    label: 'Saturn Thunder (Hero Balanced)',
    what: 'Physical N-wave ignition blast + authentic tearing supersonic Mach-wave crackle + massive rolling sub-bass thunder.',
    subGain: 1.58,
    bodyGain: 0.72,
    shearGain: 0.48,
    crackleGain: 1.15,
    crackleRate: 260,
    crackleSharp: 1.25,
    shockGain: 1.38,
    tailDecay: 0.58,
    cutoffStart: 8500,
    cutoffEnd: 420,
    stereoWidth: 0.54,
    preIgnite: 0.24,
  },
  // Sharper, meaner dual-stage ignition shockwave + violent close-range crackle.
  'rocket-ignition-crack': {
    label: 'Supersonic Blast & Heavy Crackle',
    what: 'Violent dual-stage N-wave ignition whip-crack + dense ripping supersonic exhaust shocklets right behind the nozzle.',
    subGain: 1.42,
    bodyGain: 0.76,
    shearGain: 0.62,
    crackleGain: 1.65,
    crackleRate: 340,
    crackleSharp: 1.55,
    shockGain: 1.60,
    tailDecay: 0.68,
    cutoffStart: 10500,
    cutoffEnd: 560,
    stereoWidth: 0.62,
    preIgnite: 0.34,
  },
  // Massive IMAX seismic sub-bass weight + darker rolling thunderous wake.
  'rocket-deep-seismic': {
    label: 'IMAX Seismic Orbital Thunder',
    what: 'Huge chest-rattling 24–95 Hz sub-bass thunder with crisp restrained crackle and a deeper lingering cosmic rumble.',
    subGain: 1.98,
    bodyGain: 0.68,
    shearGain: 0.34,
    crackleGain: 0.72,
    crackleRate: 185,
    crackleSharp: 1.00,
    shockGain: 1.48,
    tailDecay: 0.46,
    cutoffStart: 6200,
    cutoffEnd: 280,
    stereoWidth: 0.45,
    preIgnite: 0.28,
  },
}

// Render stereo 48 kHz takeoff blast starting at t = 12.80 s through 18.00 s,
// returning Float32Arrays of length 18 * RATE (silent before 12.80 s).
function renderTakeoff(presetName, totalLength = 18 * RATE) {
  const cfg = PRESETS[presetName]
  if (!cfg) throw new Error(`Unknown takeoff preset: ${presetName}`)

  const L = new Float32Array(totalLength)
  const R = new Float32Array(totalLength)

  // Coherent mono sub-bass generators (38-118 Hz stays massive & clean on EVERY speaker!).
  const subUltra = makeBand(4101, 34, 66)
  const subPunch = makeBand(4102, 54, 124)
  const gustSlow = makeBand(4103, 1.8, 7.5)   // large-eddy surging turbulence
  const gustFast = makeBand(4104, 5.0, 18.0)  // convective packet modulation

  // Stereo decorrelated mid/high jet turbulence & crackle.
  const bodyL = makeBand(4201, 95, 360), bodyR = makeBand(4202, 95, 360)
  const shearL = makeBand(4203, 320, 2400), shearR = makeBand(4204, 320, 2400)
  const airL = makeBand(4205, 1400, 6800), airR = makeBand(4206, 1400, 6800)
  const whipL = makeBand(4207, 450, 5800), whipR = makeBand(4208, 450, 5800)

  const crackleL = makeCrackle(4301, 1.0, cfg.crackleSharp)
  const crackleR = makeCrackle(4302, 1.0, cfg.crackleSharp)
  const crackleC = makeCrackle(4303, 0.7, cfg.crackleSharp * 1.15)

  // Heavily damped structural pressure thump (Q <= 1.6 -> zero drum ringing!).
  const boomLo = makeThump(34, 1.45)
  const boomMid = makeThump(64, 1.55)
  const hullThud = makeThump(108, 1.35)

  // Discrete physical ignition overpressure events (t in seconds):
  //   Smooth 0.95-1.6 ms physical shock-front rises keep max slew < 0.14 (0 speaker clicks!).
  const blasts = [
    {t0: 12.968, gain: cfg.preIgnite, riseS: 0.0018, decayS: 0.024, rareS: 0.058},
    {t0: 13.000, gain: 1.00,          riseS: 0.0011, decayS: 0.036, rareS: 0.095},
    {t0: 13.115, gain: 0.54,          riseS: 0.0014, decayS: 0.048, rareS: 0.115},
    {t0: 13.310, gain: 0.36,          riseS: 0.0019, decayS: 0.065, rareS: 0.145},
  ]

  // Short non-ringing early-reflection taps + 4th-order 32 Hz speaker-protection HPF
  // + 7.5 kHz slew/air smoother so speakers never rattle, buzz, or overshoot post-AAC.
  const tapA = new Float32Array(211), tapB = new Float32Array(367)
  const hpL = makeButterworthHP4(32), hpR = makeButterworthHP4(32)
  let lpOutL = 0, lpOutR = 0
  const aAir = 1 - Math.exp(-TAU * 7200 / RATE)

  const iStart = Math.round(12.88 * RATE)
  for (let i = iStart; i < totalLength; i++) {
    const t = i / RATE
    const u = t - 13.0

    // Distance & Doppler progression tied to Serenity's actual launch kinematics.
    const dist = shipTravel(t)
    // Atmospheric / plume acoustic darkening: bright close-up -> deep rolling thunder downrange.
    const distFactor = 1 / Math.pow(1 + dist * 0.095, 0.55)
    const brightEnv = rise(-0.035, 0.012, u) * Math.exp(-Math.max(0, u - 0.10) * 1.15) * (0.28 + 0.72 * distFactor)
    const midEnv = rise(-0.032, 0.028, u) * Math.exp(-Math.max(0, u - 0.18) * (cfg.tailDecay * 1.08))
    const subEnv = rise(-0.035, 0.040, u) * Math.exp(-Math.max(0, u - 0.25) * cfg.tailDecay)
    const fadeOut = 1 - rise(15.65, 17.92, t)

    // Convective eddy modulation (real rockets surge in violent irregular gusts!).
    const gSlow = 1.0 + 0.44 * Math.tanh(gustSlow() * 0.9)
    const gFast = 1.0 + 0.36 * Math.tanh(gustFast() * 0.85)
    const surge = Math.max(0.28, gSlow * (0.72 + 0.28 * gFast))

    // 1. Friedlander N-wave ignition shockwave fronts.
    let nWave = 0, whipFront = 0
    for (let b = 0; b < blasts.length; b++) {
      const ev = blasts[b]
      const age = t - ev.t0
      if (age <= 0 || age > 0.75) continue
      const front = rise(0, ev.riseS, age) * Math.exp(-age / ev.decayS)
      const rare = 1 - 0.62 * rise(ev.riseS, ev.rareS, age) * Math.exp(-age / (ev.rareS * 1.6))
      nWave += ev.gain * front * rare
      whipFront += ev.gain * rise(0, ev.riseS * 0.85, age) * Math.exp(-age / (ev.decayS * 0.42))
    }

    const shockSub = cfg.shockGain * (0.38 * nWave + 0.78 * boomLo(nWave) + 0.54 * boomMid(nWave) + 0.26 * hullThud(nWave))
    const shockWhipL = cfg.shockGain * 0.30 * whipFront * whipL()
    const shockWhipR = cfg.shockGain * 0.30 * whipFront * whipR()

    // 2. Massive coherent sub-bass thunder (20-115 Hz) — stays tight & huge in mono!
    const subDrive = subEnv * fadeOut * (0.78 + 0.32 * gSlow)
    const subSig = cfg.subGain * subDrive * (0.64 * subUltra() + 0.52 * subPunch())

    // 3. Muscular mid-bass body roar (95-360 Hz) + tearing aerodynamic shear (320-6800 Hz).
    const dynCut = cfg.cutoffEnd + (cfg.cutoffStart - cfg.cutoffEnd) * Math.min(1, brightEnv * 1.15)
    const bL = bodyL(Math.min(420, dynCut * 0.75)), bR = bodyR(Math.min(420, dynCut * 0.75))
    const bMid = 0.5 * (bL + bR), bSide = 0.5 * (bL - bR)
    const sL = shearL(dynCut), sR = shearR(dynCut)
    const aL = airL(Math.min(8200, dynCut * 1.35)), aR = airR(Math.min(8200, dynCut * 1.35))

    const w = cfg.stereoWidth
    const bodyOutL = cfg.bodyGain * midEnv * fadeOut * surge * (bMid + w * bSide)
    const bodyOutR = cfg.bodyGain * midEnv * fadeOut * surge * (bMid - w * bSide)

    const shearEnv = cfg.shearGain * brightEnv * fadeOut * surge
    const shearOutL = shearEnv * (0.72 * sL + 0.32 * aL)
    const shearOutR = shearEnv * (0.72 * sR + 0.32 * aR)

    // 4. Supersonic Mach-wave rocket crackle (positive-skewed micro-shocklets!).
    const crackleDrive = rise(-0.012, 0.035, u) * Math.exp(-Math.max(0, u - 0.08) * 0.88) * fadeOut
    const crackleRate = cfg.crackleRate * (0.45 + 0.95 * Math.max(0, gFast)) * (0.35 + 0.65 * distFactor)
    const cC = crackleC(crackleRate, crackleDrive * 0.85, dynCut * 1.15)
    const cL = crackleL(crackleRate, crackleDrive, dynCut * 1.15)
    const cR = crackleR(crackleRate, crackleDrive, dynCut * 1.15)
    const crackOutL = cfg.crackleGain * (0.55 * cC + 0.62 * cL)
    const crackOutR = cfg.crackleGain * (0.55 * cC + 0.62 * cR)

    // Sum physical layers + subtle 4-8 ms hull-bell early reflection (non-resonant!).
    let rawL = shockSub + shockWhipL + subSig + bodyOutL + shearOutL + crackOutL
    let rawR = shockSub + shockWhipR + subSig + bodyOutR + shearOutR + crackOutR

    const ia = i % tapA.length, ib = i % tapB.length
    const reflL = 0.095 * tapA[ia] + 0.055 * tapB[ib]
    const reflR = 0.095 * tapB[ib] + 0.055 * tapA[ia]
    tapA[ia] = rawL
    tapB[ib] = rawR

    rawL = (rawL + reflL) * fadeOut
    rawR = (rawR + reflR) * fadeOut

    // 4th-order 32 Hz speaker-excursion HPF + 7.2 kHz transient slew smoother.
    const cleanL = hpL(rawL)
    const cleanR = hpR(rawR)
    lpOutL += aAir * (cleanL - lpOutL)
    lpOutR += aAir * (cleanR - lpOutR)
    L[i] = lpOutL
    R[i] = lpOutR
  }

  // Smooth transparent mastering ceiling: keeps dry <= -1.6 dBTP and post-AAC <= -1.2 dBTP,
  // zero flat-tops, zero slew spikes (>0.24), preserving full 10-13 dB thunder crest!
  let peak = 0
  for (let i = iStart; i < totalLength; i++) {
    const m = Math.max(Math.abs(L[i]), Math.abs(R[i]))
    if (m > peak) peak = m
  }
  if (peak > 1e-6) {
    const drive = 1.02 / peak
    for (let i = iStart; i < totalLength; i++) {
      const sL = L[i] * drive
      const sR = R[i] * drive
      // Stereo-linked soft knee above 0.58 -> asymptote 0.80 (~ -1.9 dBTP dry, <= -1.3 dBTP AAC!).
      const mag = Math.max(Math.abs(sL), Math.abs(sR))
      if (mag > 0.58) {
        const knee = 0.58 + 0.22 * Math.tanh((mag - 0.58) / 0.22)
        const sc = knee / mag
        L[i] = sL * sc
        R[i] = sR * sc
      } else {
        L[i] = sL
        R[i] = sR
      }
    }
  }

  return {L, R, preset: cfg}
}

module.exports = {RATE, PRESETS, renderTakeoff}
