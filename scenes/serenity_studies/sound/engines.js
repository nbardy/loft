// The firefly engines, one row each: round, family, name, handler, params, what it is.
// Each page lists its round's rows in this order, after the original.
// Round 2 rows are data for one handler, engines/vessel.js; the presets below
// are its physical parameters (SI units, Hz, seconds, kelvin).

// Gas column: R m, modes up to maxHz, Q, coherent-heat gain scale S0 (embers),
// saturation A, flash-noise kf, steady-glow bed kb, base Rayleigh gain
// g * (heat/0.08)^slope capped, temperature T0 + dT * heat over `smooth` s.
const GAS = {R: .36, mzMax: 3, maxHz: 1800, Q: 45, S0: 60, A: 1, kf: .07, kb: .25, kick: .04,
  split: [.002, .005], base: {g: .75, slope: .5, cap: .9}, temp: {T0: 700, dT: 2400, smooth: .8}}
const BLOOM = {...GAS, Q: 60, S0: 40, kb: 0, base: {g: 0, slope: 0, cap: 0}, hiss: .7}
const GLIDE = {...GAS, base: {g: .75, slope: 1.2, cap: 1.6}, temp: {T0: 500, dT: 6000, smooth: .3}}
const UNSTABLE = {...GAS, Q: 60, kf: .02, kb: .2, base: {g: .3, slope: .5, cap: .6},
  feedback: {tau0: .0016, beta: 1.5, k: 6}}
// Shell: thickness h m, radius R m, plate speed cp m/s, n and m ranges, T60
// law, pair split, contact duration s, strike weight J, gas buffeting, vent.
const FUSED = {h: .006, R: .43, cp: 5900, nMin: 0, nMax: 20, mMax: 3, maxHz: 6000,
  t60: {at300: 2.6, exp: .5, min: .4, max: 3.2}, split: [.0015, .004], contact: .0003, J: 1, bow: 0, vent: 0}
const BOWED = {...FUSED, bow: 4}
const CRYSTAL = {...FUSED, nMin: 2, nMax: 7, mMax: 1, t60: {at300: 6, exp: .3, min: 3, max: 7}, split: [.004, .012], contact: .0005}
const THIN = {...FUSED, h: .003, cp: 5400, nMin: 2, nMax: 18, mMax: 2, maxHz: 4000,
  t60: {at300: .6, exp: .5, min: .15, max: .8}, contact: .0007}
const BRIGHT = {...FUSED, contact: .00008, J: .8, vent: .6}

// Low layer (engines/low.js): roar envelope 'steady' (heat), 'bloom' (burning
// embers over 15) or 'bed' (steady at `bed`), blast = hit peak in units of
// the steady roar's RMS, jet = 120-400 Hz throat roar, harmonics = throat
// nonlinearity at the loudest moment, drive = wall forcing into a shell,
// choke = choked-flow saturation at that fraction of the peak.
const ROAR = {roar: 'steady', bed: 0, blast: 0, jet: .35, harmonics: .35, drive: .5}
const BLOOMROAR = {roar: 'bloom', bed: 0, blast: 0, jet: .35, harmonics: .5, drive: .5}
const BLAST = {roar: 'bed', bed: .25, blast: 6, jet: .2, harmonics: .6, drive: .5, choke: .5}
const SURGE = {roar: 'bloom', bed: 0, blast: 16, jet: .2, harmonics: .6, drive: .5, choke: .5} // best: bloom roar + blast

const TABLE = [
  [1, 'round 1', 'original',       'original',       null, 'As shipped: a 30 ms gas-cavity chirp per flash and two ringing quartz modes per strike'],
  [1, 'round 1', 'quartz',         'quartz',         null, 'The quartz vessel as a cylindrical shell: strikes ring 22 split mode pairs into a beating shimmer'],
  [1, 'round 1', 'crackle',        'crackle',        null, 'Thermal fracture: each flash spalls its ember with power-law crack energies and Omori aftershocks'],
  [1, 'round 1', 'thermoacoustic', 'thermoacoustic', null, 'The hot gas cavity sings: synchronized heat release pumps its modes (Rayleigh), pitch follows temperature'],
  [1, 'round 1', 'spark',          'spark',          null, 'Spark discharges: one N-wave per flash with image-source echoes in the glass and a short bottle tail'],
  [1, 'round 1', 'flamelet',       'flamelet',       null, 'Burning pockets: coherent dq/dt whump when the swarm fires together, incoherent flame roar from each'],
  [2, 'thermoacoustic', 'thermo-full',     'vessel', {gas: GAS},                    'All 30-odd gas modes below 1.8 kHz; the glowing swarm keeps it breathing just under threshold, the lock tips it over'],
  [2, 'thermoacoustic', 'thermo-bloom',    'vessel', {gas: BLOOM},                  'Tone only when the swarm locks (no base gain, stronger lock gain); between waves the gas only breathes as noise'],
  [2, 'thermoacoustic', 'thermo-glide',    'vessel', {gas: GLIDE},                  'Pitch follows gas temperature hard (about six semitones as it heats) and self-sustains once the chamber is hot'],
  [2, 'thermoacoustic', 'thermo-unstable', 'vessel', {gas: UNSTABLE},               'Heat release answers the pressure after a delay that shortens as it heats: modes compete, beat and switch'],
  [2, 'quartz',         'quartz-fused',    'vessel', {shell: FUSED, shellMix: 1},   'Fused quartz 6 mm, 60-odd modes to 6 kHz including the breathing ring, longer ring, finer contact'],
  [2, 'quartz',         'quartz-bowed',    'vessel', {shell: BOWED, shellMix: 1},   'The same shell also buffeted by the hot gas, so it sings faintly all the time and strikes ring out of it'],
  [2, 'quartz',         'quartz-crystal',  'vessel', {shell: CRYSTAL, shellMix: 1}, 'Only the six lowest pairs, freely suspended (T60 3-7 s) and split 0.4-1.2 %: slow beating, crystalline'],
  [2, 'quartz',         'quartz-thin',     'vessel', {shell: THIN, shellMix: 1},    'Thin 3 mm borosilicate on a damped mount: lower, denser modes that die in a fraction of a second'],
  [2, 'quartz',         'quartz-bright',   'vessel', {shell: BRIGHT, shellMix: 1},  'Hard 80 us strikes reach the top modes, and gas vents with a hiss behind each impact'],
  [2, 'vessel',         'vessel-coupled',  'vessel', {gas: GAS, shell: FUSED, kappa: .012, shellMix: .12}, 'Gas column and quartz shell as one system, weakly coupled: the gas hums, the shell rings, they trade energy'],
  [2, 'vessel',         'vessel-locked',   'vessel', {gas: {...GAS, base: {g: .75, slope: .5, cap: 1.2}}, shell: BOWED, kappa: .04, shellMix: .2}, 'Strong coupling: the singing gas drives the shell and is pulled by it where their modes cross as it heats'],
  [2, 'vessel',         'vessel-unstable', 'vessel', {gas: UNSTABLE, shell: {...FUSED, vent: .4}, kappa: .025, shellMix: .12}, 'The delayed-feedback gas inside the quartz shell, with vented strikes: rough, competing, glassy'],
  [3, 'low layer', 'low-roar',      'vessel', {low: ROAR, lowMix: 1},      'A steady deep roar: Helmholtz 43 Hz and hull modes driven by gas turbulence that swells with the light'],
  [3, 'low layer', 'low-bloom',     'vessel', {low: BLOOMROAR, lowMix: 1}, 'Nearly silent until the swarm burns together, then the roar blooms and dies over a second'],
  [3, 'low layer', 'low-blast',     'vessel', {low: BLAST, lowMix: 1},     'A hard deflagration pulse on each synchronized flash rings the bulb and hull over a quiet rumble'],
  [3, 'ring over roar', 'ring-crystal', 'vessel', {shell: CRYSTAL, shellMix: 1, low: SURGE, lowMix: 6}, 'Quartz-crystal shell over the surge (bloom roar + blast); the roar buffets the glass, strikes ring it'],
  [3, 'ring over roar', 'ring-bowed',   'vessel', {shell: BOWED, shellMix: 1, low: SURGE, lowMix: 6},   'Quartz-bowed shell over the surge: the soft always-on ring with the roar and hit beneath'],
  [3, 'ring over roar', 'ring-bright',  'vessel', {shell: BRIGHT, shellMix: 1, low: SURGE, lowMix: 6},  'Quartz-bright shell over the surge: hard strikes and vent hiss on top of the roar'],
  [3, 'balance', 'ring-forward', 'vessel', {shell: BOWED, shellMix: 1, low: SURGE, lowMix: 2.5}, 'Bowed ring forward, the surge as a bed under it'],
  [3, 'balance', 'roar-forward', 'vessel', {shell: BOWED, shellMix: 1, low: SURGE, lowMix: 15},  'The surge forward, the bowed ring as a sheen on top'],
]

const ENGINES = new Map(TABLE.map(([round, family, name, file, params, line]) =>
  [name, {round, family, name, file: `./engines/${file}.js`, params, line}]))

// Thin dispatcher. An unknown name is an error, never a fallback.
function chamber(name, scene, L, R) {
  const engine = ENGINES.get(name)
  if (!engine) throw Error(`Unknown firefly engine "${name}". Known: ${[...ENGINES.keys()].join(', ')}`)
  require(engine.file)(scene, L, R, engine.params)
}

module.exports = {TABLE, ENGINES, chamber}
