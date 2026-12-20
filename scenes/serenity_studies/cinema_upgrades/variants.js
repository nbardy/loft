// Single source of truth for Cinema Raytracer & PBR Upgrades study.
// Every variant is an explicit delta on top of ship_look's AAA Chiaroscuro baseline:
//   Lens[13..15] = AAA Chiaroscuro lighting & finish controls
//   Lens[16]     = [min_spp, confidence_tol, raw_relax, max_spp_for_heatmap]
//   Lens[17]     = [ms_ggx, thin_film_iridescence, clearcoat, 0]
'use strict'

const CHIAROSCURO = {
  lens13: [1.12, 0.40, 0.16, 0.18],
  lens14: [0.12, 0.34, 1.75, 0.65],
  lens15: [1.0, 1.0, 0.0, 0.26],
}

const VARIANTS = [
  {
    name: 'v3-cinema-24spp',
    label: 'Baseline Cinema (24 spp, 5b)',
    line: 'AAA Chiaroscuro baseline at fixed 24 spp, 5 bounces, single-scatter GGX.',
    ...CHIAROSCURO,
    samples: 24,
    depth: 5,
    lens16: [0.0, 0.0, 0.0, 24.0],
    lens17: [0.0, 0.0, 0.0, 0.0],
  },
  {
    name: 'adaptive-96spp-8b',
    label: 'Adaptive Confidence (16–96 spp, 8b)',
    line: 'Variance-guided adaptive sampling (min 16, max 96 spp, tol 0.015), 8 bounces, relaxed denoiser on converged high-SPP steel.',
    ...CHIAROSCURO,
    samples: 96,
    depth: 8,
    lens16: [16.0, 0.015, 0.35, 96.0],
    lens17: [0.0, 0.0, 0.0, 0.0],
    heatmap: true,
  },
  {
    name: 'pbr-ms-ggx',
    label: '+ Multi-Scattering GGX',
    line: 'Adaptive 16–96 spp / 8b + Turquin/Karis multi-scattering GGX energy compensation restoring metallic luster on rough brushed steel, rivets & brass.',
    ...CHIAROSCURO,
    samples: 96,
    depth: 8,
    lens16: [16.0, 0.015, 0.35, 96.0],
    lens17: [1.0, 0.0, 0.0, 0.0],
  },
  {
    name: 'pbr-iridescence',
    label: '+ Thermal Oxide Iridescence',
    line: 'Adaptive 16–96 spp / 8b + physical Airy thin-film thermal oxidation interference on blued steel, collar jaws, heat-shields & copper.',
    ...CHIAROSCURO,
    samples: 96,
    depth: 8,
    lens16: [16.0, 0.015, 0.35, 96.0],
    lens17: [0.0, 1.0, 0.0, 0.0],
  },
  {
    name: 'pbr-clearcoat',
    label: '+ Dual-Lobe Clearcoat',
    line: 'Adaptive 16–96 spp / 8b + crisp dielectric clearcoat (F0=0.04, rough 0.08) over painted enamel panels, lettering & cockpit figures.',
    ...CHIAROSCURO,
    samples: 96,
    depth: 8,
    lens16: [16.0, 0.015, 0.35, 96.0],
    lens17: [0.0, 0.0, 1.0, 0.0],
  },
  {
    name: 'cinema-hero-all',
    label: 'All Combined (Cinema Hero)',
    line: 'AAA Chiaroscuro + Adaptive 16–96 spp / 8b + Multi-Scattering GGX + Thermal Oxide Iridescence + Dual-Lobe Clearcoat.',
    ...CHIAROSCURO,
    samples: 96,
    depth: 8,
    lens16: [16.0, 0.015, 0.35, 96.0],
    lens17: [1.0, 1.0, 1.0, 0.0],
  },
]

const CAMERAS = [
  { name: 'Neck',     title: 'Neck (49° sun)',       role: 'Brushed steel ribs, blued plates, deep shadow depth & temper sheen' },
  { name: 'Cover',    title: 'Cover (hinge & bolts)', role: 'Close machined alloy, rough-metal MS-GGX & soft contact shadows' },
  { name: 'Registry', title: 'Sign (Registry)',       role: 'Enamel clearcoat, lettering relief & sign pocket contrast' },
  { name: 'Flight',   title: 'Flight (10.25 s)',      role: 'Whole-ship orbital hero balance & adaptive sky-ray savings' },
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

module.exports = { VARIANTS, CAMERAS, DEFAULTS, byName }
