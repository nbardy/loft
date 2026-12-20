// Single source of truth for the ship_look Metal & Neck AAA lighting study.
// Lens[13] = [sun_scale, rim_scale, broadside_scale, secondary_card_scale]
// Lens[14] = [env_zenith_scale, env_nadir_scale, sign_boost, pocket_atten]
// Lens[15] = [clutter_scale, brush_scale, rough_bias, pocket_width]
'use strict'

const VARIANTS = [
  {
    name: 'baseline',
    label: 'Baseline (stock Cinema)',
    line: 'Unmodified stock Cinema (fitted-world.wgsl + fitted-finish.wgsl) control.',
    lens13: [1.0, 1.0, 1.0, 1.0],
    lens14: [1.0, 1.0, 1.0, 1.0],
    lens15: [1.0, 1.0, 0.0, 0.0],
  },
  {
    name: 'sign-pocket',
    label: 'Sign Pocket',
    line: 'Cuts d81474f0 broadside fill cards (4 & 5), restores the recessed cheek pocket around the nameplate, and boosts the hooded sign bar so SERENITY pops >= 1.35x.',
    lens13: [1.0, 0.80, 0.22, 0.55],
    lens14: [0.45, 0.65, 1.85, 0.38],
    lens15: [1.0, 1.0, 0.0, 0.30],
  },
  {
    name: 'aaa-chiaroscuro',
    label: 'AAA Chiaroscuro',
    line: 'Deep-shadow orbital key/rim/earthshine ratio: strips zenith sky fog, narrows studio cards to grazing anisotropic rim strips, gates studio cards to 0.18x on secondary bounces, and keeps physical sun/limb/drive bounce.',
    lens13: [1.12, 0.40, 0.16, 0.18],
    lens14: [0.12, 0.34, 1.75, 0.65],
    lens15: [1.0, 1.0, 0.0, 0.26],
  },
  {
    name: 'simple-new-light',
    label: 'Simple Finish + New Light',
    line: 'Same AAA chiaroscuro lighting paired with quieter hull micro-clutter (0.35x wear/scour/score, preserved rolled bevels & brushed grain) on the shared 467k-vert mesh.',
    lens13: [1.12, 0.40, 0.16, 0.18],
    lens14: [0.12, 0.34, 1.75, 0.65],
    lens15: [0.35, 0.85, -0.025, 0.26],
  },
]

// Primary study cameras (matching framing.js names at t = 10.25 s).
const CAMERAS = [
  { name: 'Neck',     title: 'Neck (49° sun)',    role: 'Primary shadow-depth & anisotropic rib roll check' },
  { name: 'Registry', title: 'Sign (Registry)',   role: 'Primary nameplate vs surroundings contrast check' },
  { name: 'Flight',   title: 'Flight (10.25 s)',  role: 'Whole-ship moving-shot balance check' },
]

// Optional close-up check cameras (--all-cameras).
const EXTRA_CAMERAS = [
  { name: 'Cover', title: 'Cover (hinge & brush)', role: 'Close brushed-steel & rivet shadow check' },
  { name: 'Latch', title: 'Latch (blue reflection)', role: 'Micro-bevel & brass witness-mark check' },
]

const DEFAULTS = {
  time: 10.25,
  size: '1200x520',
  samples: 24,
  heroSize: '2400x1040',
  heroSamples: 64,
}

// Quantitative acceptance gates (pre-registered in PREDICTIONS.md).
const GATES = {
  neckShadowDepthMin: 9.0,    // display p90 / p10 on Neck full frame (and >= 8.5 on hatches crop)
  signContrastMin: 1.35,      // display mean(plate) / mean(ring) on Registry
  flightMedianMin: 30.0,      // keep Flight midtones legible (not crushed)
  flightP90Min: 95.0,         // keep sunlit hull gleaming
}

function byName(list, name, kind) {
  const hit = list.find(x => x.name === name)
  if (!hit) throw Error(`Unknown ${kind} "${name}". Known: ${list.map(x => x.name).join(', ')}`)
  return hit
}

module.exports = { VARIANTS, CAMERAS, EXTRA_CAMERAS, DEFAULTS, GATES, byName }
