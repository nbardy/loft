# Face 03 — Volcanic Wizard Crown (90% obsidian slabs + 10% basalt crevices)

## Iteration 1 — hypothesis (written before edits)

### Material (`stdlib/materials/granite_obsidian.wgsl`)
- Problem: `obsidian_phases` gives a large matte `rind` phase (rough 0.63, albedo ~0.018) plus a
  granite `mineral` band whose albedo is pulled from the granite study. Together these read as grey stone.
- Plan: drop the rind and make every non-crevice point exposed black glass (albedo 0.004–0.008,
  roughness 0.06–0.16). Narrow the mineral band so it covers about 10% of the surface, and recolour it
  as dark columnar basalt (albedo about 0.012–0.018, roughness about 0.55) instead of the granite seam
  lookup. Stratify the glass into slabs using banded `t`-strata so the plates read as layered sheets
  with conchoidal ripple normals.
- Prediction: Monte Carlo over the head and slab surfaces gives glass at 0.88–0.92 coverage and basalt
  at 0.08–0.12, mean glass albedo under 0.009, maximum albedo anywhere under 0.02, and zero emission
  at rest.

### Sculpt (`scenes/monolith_golem/main.loft` `head_sculpt`)
- Add swept-up brow plates: two round_box wedges rising from the brow ridge, tilted outward and back.
- Add a jagged crown crest: three to five tapered plates along the cranial midline and temples, each a
  smax of a slab and two cutting planes, so the tops come out faceted.
- Carve geometric orbital channels: narrow straight grooves fanning out from each socket (up toward
  the brow plates and outward along the cheekbone), using capsules with ssub.
- Keep every plane coefficient vector at norm ≤ 1 so the Lipschitz bound holds.

### Emission
- No change to the rest logic: `socket_lava` and `socket_ember` already return zero at
  rumble=0, peak=0, and `socket_lava` needs depth > 0.001 (inside the cut).

### Alternatives rejected
- Recolouring only (keeping the rind phase but darkening it): the rough 0.63 matte patches would still
  read as grey under the studio softboxes.
- Adding crown geometry as separate Basalt slabs: those use the block material and wouldn't share the
  head's carved fissure path.

### Verification plan (GPU is locked, CPU only)
- `loft check` on main.loft, composite.loft and studio/composite.loft.
- numpy raymarch of `head_sculpt` (Front, 3/4, Profile, Open-Jaw Roar) → `renders/cpu_clay_4view.webp`.
- numpy port of `obsidian_phases` and `granite_obsidian` → Monte Carlo coverage, albedo and roughness →
  `renders/metrics.json`.

## Iteration 1 — result and critique
- Monte Carlo: glass 95.1%, basalt 4.9% (band too narrow). Glass albedo minimum 0.00188 (just below
  0.002). Clay sheet: the brow plates read as small flat tablets and the crest was a thin 3 cm fin.
  Neither reads as swept-up or wizard-like.
- Emission audit found a leak: `socket_ember` had a constant `.025` quiet coal, so the eyes glowed at
  rest. Fixed in `molten.wgsl`: the coal now needs `max(rumble,peak) > 0`.

## Iteration 2 — hypothesis
- Doubling the crevice half-width (.062 → .122) should roughly double coverage, to about 10%. Cutting
  the stratum-edge darkening from 45% to 30% should lift the glass minimum above 0.002.
- Raise and enlarge the brow plates (rise 0.41 m, outward flare 0.30·bu). Raise the midline blade top to
  about y=0.83, add temple plates leaning out at a=0.30, and widen the channels to 13–16 mm.

## Iteration 2 — result (final)
- Monte Carlo (264k samples, 66 parts): **glass 90.4% / basalt 9.6% / rind 0%**. Glass albedo
  0.0024–0.0073 (mean 0.0049), glass roughness 0.055–0.165 (mean 0.089), basalt albedo mean 0.0117,
  max albedo anywhere 0.0144, zero samples above 0.03. Every gate in `metrics.json` passes.
- Emission: rest eye and fissure RGB both 0. Rumble gives amber (fissure ≈ 1.76/0.60/0.06). Peak gives
  crimson (fissure ≈ 10.6/0.02/0.00). Uncut body is always 0, because `socket_lava` needs depth > 0.001.
- Clay critique (honest, 5/10 as sculpture): the crown silhouette now reads clearly from front and 3/4,
  with a tall swept-back midline blade, two outward-leaning temple plates and swept-up brow plates
  framing the cranium. Weaknesses: the brow plates are still boxy (round_box bevels, not tapered
  horns). The profile is dominated by the plain back of the skull, and the crest only shows from
  0.3 m back. The orbital channels read as thin pinstripes rather than deep carved runes. The emission
  follows `socket_cut` cracks, not these grooves, so the grooves are visual geometry only. Next round:
  taper the plates (ellipsoid-scaled wedges), extend the crest blades down the back of the skull, and
  route `socket_cut` along the carved channel axes.
- Not done: GPU beauty renders (`face_hero_sheet`, `face_roar_5step`), because the GPU lock is held.
  `scenes/studio/composite.loft` doesn't exist in this branch, so `scenes/continuum_obsidian_sheet/composite.loft`
  (the other consumer of `granite_obsidian.wgsl`) was checked instead.

## Iteration 3 — VolField bounds fix
- Hypothesis: the iteration-2 blade top (local y ≈ 0.83) passed the `vol_build_live` box (world
  y_max 2.84, which is local 0.76), so the GPU head volume would have clipped the crest flat. Lowering the
  midline blade (centre 0.585, half 0.135) and the temple plates (centre 0.56) should keep at least 2 cm of
  clearance without losing the crown read.
- Result: CPU grid clearance is **+0.047 m** (rest and open-jaw). Front and 3/4 still read as a jagged
  crown, though about 8 cm less dramatic. Material and emission metrics are unchanged; every gate passes.
