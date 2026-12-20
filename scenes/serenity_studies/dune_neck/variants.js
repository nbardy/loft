// Single source of truth for the Dune Monolithic Neck & Dramatic Style study.
// 3-way isolation comparing geometry vs materials/lighting/LUT at Adaptive 16-96 spp / 8b:
//   Lens[13] = [sunScale, rimScale, broadScale, cardBounce]
//   Lens[14] = [zenithFill, nadirFill, signBoost, pocketDim]
//   Lens[15] = [clutterScale, brushScale, roughBias, pocketWidth]
//   Lens[16] = [minSpp, confidenceTol, rawRelax, maxSpp]
//   Lens[17] = [msGgx, thinFilmIridescence, clearcoat, 0]
//   Lens[18] = [duneMaterial, sunRadius, horizonHaze, panelVar]
//   Lens[19] = [lutStrength, toeLift, grainStrength, warmHighlight]
'use strict'

const ADAPTIVE_96 = [16.0, 0.015, 0.35, 96.0]

const DUNE_LOOK = {
  // Monumental single-key orbital chiaroscuro: +25% key (1.12*1.25 = 1.40),
  // near-zero fake studio fill cards (broad=0.04, rim=0.22, secondary=0.08),
  // deep 25:1+ shadow authority.
  lens13: [1.40, 0.22, 0.04, 0.08],
  lens14: [0.05, 0.14, 1.35, 0.65],
  // Satin-titanium / matte-ceramic low-clutter PBR (clutter=0.12, calm brush=0.20).
  lens15: [0.12, 0.20, 0.0, 0.26],
  lens16: ADAPTIVE_96,
  // Keep subtle MS-GGX metallic satin luster + enamel clearcoat over painted lettering/panels.
  lens17: [0.55, 0.0, 0.55, 0.0],
  // [duneMaterial=1, hard grazing sunRadius=0.022, dusty horizonHaze=1, +-8% macro panelVar]
  lens18: [1.0, 0.022, 1.0, 0.08],
  // Greig Fraser Dune Film Print LUT: [lutStrength, coolSlateToeLift, 35mmGrain, warmSandHi]
  lens19: [1.0, 1.0, 1.0, 1.0],
}

const VARIANTS = [
  {
    name: 'serenity-current',
    label: 'Serenity Current (Control)',
    line: 'Current Serenity neck geometry + AAA Chiaroscuro + Enamel Clearcoat at Adaptive 16-96 spp / 8b.',
    mesh: 'stock',
    samples: 96,
    depth: 8,
    lens13: [1.12, 0.40, 0.16, 0.18],
    lens14: [0.12, 0.34, 1.75, 0.65],
    lens15: [1.0, 1.0, 0.0, 0.26],
    lens16: ADAPTIVE_96,
    lens17: [0.0, 0.0, 1.0, 0.0],
    lens18: [0.0, 0.0, 0.0, 0.0],
    lens19: [0.0, 0.0, 0.0, 0.0],
  },
  {
    name: 'dune-look-only',
    label: 'Dune Look Only (Stock Mesh)',
    line: 'Current Serenity mesh + Dune satin-titanium PBR + monumental chiaroscuro + Greig Fraser film LUT (isolates look vs geometry).',
    mesh: 'stock',
    samples: 96,
    depth: 8,
    ...DUNE_LOOK,
  },
  {
    name: 'dune-monolith-neck',
    label: 'Dune Monolith Neck + Look',
    line: 'Forked simplified monolithic chamfered Dune neck mesh + Dune satin-titanium PBR + monumental chiaroscuro + Greig Fraser film LUT.',
    mesh: 'dune',
    samples: 96,
    depth: 8,
    ...DUNE_LOOK,
  },
]

const CAMERAS = [
  { name: 'Neck',   title: 'Neck (49° grazing sun)', role: 'Hero close study of monolithic armor slabs, deep seams, chamfer glints & satin PBR' },
  { name: 'Flight', title: 'Flight (10.25 s)',       role: 'Whole-ship orbital hero proving Serenity silhouette stays iconic with monolithic Dune neck' },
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
