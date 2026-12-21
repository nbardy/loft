// Matched variants for Helium Challenger 3 (Hero Ship Cinema Path-Traced Lighting).
// The three legacy variants keep:
//   - Original detailed Serenity mesh (scenes/orbital_burn/)
//   - Original Serenity hull color palette (ZERO Dune LUT desaturation!)
//   - Enamel Clearcoat (Lens[17].z = 1.0)
//   - Adaptive Confidence Sampling (16-48 spp, 8 bounces)
//   - iss-night planet + starlight-v4 sky (Lens[18..19] untouched!)
//
// Additive controls:
//   Lens[20] = [solarTintMode, sunRadius, nadirSapphire, driveBounceBoost]
//   Lens[21] = [earthshineCard, rimTintMode, namePlateWarm, specRollOff]
//   Lens[22] = [metalSpecBoost, coatRoughOverride, shadowToeLift, 0]
'use strict'

const ADAPTIVE_48 = [16.0, 0.015, 0.35, 48.0]

const VARIANTS = [
  {
    name: 'baseline',
    label: 'Baseline Cinema (iss-night + Clearcoat)',
    line: 'Current cinema_upgrades default lighting over iss-night + starlight-v4 with Enamel Clearcoat at Adaptive 16-48 spp / 8b.',
    samples: 48,
    depth: 8,
    lens13: [1.12, 0.40, 0.16, 0.18],
    lens14: [0.12, 0.34, 1.75, 0.65],
    lens15: [1.0, 1.0, 0.0, 0.26],
    lens16: ADAPTIVE_48,
    lens17: [0.0, 0.0, 1.0, 0.0],
    lens20: [0.0, 0.0, 0.0, 1.0],
    lens21: [0.0, 0.0, 0.0, 0.0],
    lens22: [0.0, 0.0, 0.0, 0.0],
  },
  {
    name: 'dramatic-orig',
    label: 'Dramatic Single-Key + Original Palette',
    line: 'Owner combo: Dune single-key chiaroscuro lighting (hard 0.022 warm-white key, stripped flat fill) + Enamel Clearcoat + 100% original Serenity palette + iss-night.',
    samples: 48,
    depth: 8,
    lens13: [1.40, 0.22, 0.04, 0.08],
    lens14: [0.05, 0.14, 1.35, 0.65],
    lens15: [1.0, 1.0, 0.0, 0.26],
    lens16: ADAPTIVE_48,
    lens17: [0.0, 0.0, 1.0, 0.0],
    lens20: [1.0, 0.022, 0.0, 1.0],
    lens21: [0.0, 0.0, 0.0, 0.0],
    lens22: [0.0, 0.0, 0.0, 0.0],
  },
  {
    name: 'helium-hero',
    label: 'Helium Cinema Hero (Tri-Tone IMAX)',
    line: 'Razor-crisp 0.013 warm-ivory solar key + deep oceanic-sapphire earthshine from iss-night-helium below + molten amber drive-core/petal bounce + machined alloy separation + neutral highlight shoulder.',
    samples: 48,
    depth: 8,
    lens13: [1.88, 0.20, 0.01, 0.04],
    lens14: [0.032, 0.24, 2.35, 0.46],
    lens15: [1.0, 1.0, 0.0, 0.26],
    lens16: ADAPTIVE_48,
    lens17: [0.0, 0.0, 1.0, 0.0],
    lens20: [2.0, 0.013, 1.0, 2.60],
    lens21: [0.85, 1.0, 1.0, 1.0],
    lens22: [1.35, 0.048, 0.0, 0.0],
  },
]

// This opt-in study uses a single hull-space sun in every shot. Keep the
// old comparison set and its default output directory unchanged.
const ASTRA = {
  ...VARIANTS[0], name: 'astra', label: 'Low orbital sun',
  line: 'One solar disc, emissive jets and a planet-sized reflector.',
  planet: 'iss-night-astra2', sky: 'starlight-v4',
  // The neck slopes up toward +Z. Rake it from aft so the dorsal pipes
  // throw a diagonal shadow on the covers and the louvre lips take the key.
  sun: [.545,.631,-.552],
  // Keep paint in the directly lit brow. A near-limb cloud reflection
  // catches the underside of the nacelle without filling the black hatches.
  lens13: [1.9,0,0,0],
  lens14: [0,2.55,2.3,1],
  lens20: [3,.00465,0,1],
  lens21: [0,0,1,.22],
}

const CAMERAS = [
  { name: 'Flight',   title: 'Flight (10.25 s)', role: 'Hero orbital framing over iss-night-helium planet & starlight-v4' },
  { name: 'Neck',     title: 'Neck (49° grazing sun)', role: 'Close study of neck ribs, rivets, copper conduits, nameplate & clearcoat' },
  { name: 'Cover',    title: 'Cover (109° close hatch)', role: 'Macro study of hull enamel clearcoat, panel wear, latch hardware & oceanic earthshine wrap' },
  { name: 'Registry', title: 'Registry (92° nameplate)', role: 'Hero SERENITY nameplate glow, clearcoat letters, weathered hull seams & warm bar bounce' },
]

const DEFAULTS = {
  time: 10.25,
  size: '1200x520',
}

function byName(list, name, kind) {
  const hit = list.find(x => x.name === name)
  if (!hit) throw Error(`Unknown ${kind} "${name}". Known: ${list.map(x => x.name).join(', ')}`)
  return hit
}

module.exports = { ASTRA, VARIANTS, CAMERAS, DEFAULTS, byName }
