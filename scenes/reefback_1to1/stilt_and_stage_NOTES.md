---

# s5_stilt_and_stage — design log

Lane: `reefback_lineup_1to1_surface` / s5. Port the Stilt crab (member 4 of the lineup), the scale sloops and the
64-count dance stage 1-to-1 from the Phase-5 TS into Loft v1 `surface(u, v)` kinds and a Python grid twin.

## Files

| File | What |
|---|---|
| `scenes/reefback_1to1/stilt.loft` | Stilt as 20 surface kinds; pose params `yaw lift lean claw_raise claw_open slam` |
| `scenes/reefback_1to1/stage.loft` | Scale sloop (hull lines, gaff sail, 2 jibs, spars, pennant, rigging) × 2 per lane, formations by `count`, stilt foot foam |
| `scenes/reefback_1to1/stilt_stage_grids.py` | `build_stilt_grids`, `build_sailboat_grids`, `dance_state` (same math, numpy) |
| `scenes/reefback_1to1/render_stilt_stage.py` | The 4-panel woodblock turnaround via `wb_raster.render_woodblock(..., ssaa=2)` |

## Approach: what was ported, from where

Everything is the TS's own numbers; no part was re-sculpted.

- **Thorny ball** (`carapace/thorny.ts`): strand from x -2.4..2.4, girth 2.4, aspect 2.1/2.4, round tips 0.5 each.
  Two 0.5 round tips make the radius exactly `2.4 sqrt(4m(1-m))`, so the Loft surface writes the sphere law directly.
  190 thorns at `m = mix(0.03, 0.84, (i+.5)/190)`, `v = fract(i·0.618…)`, size `mix(0.7,1.35,fract(i·0.7549))·(1 - 0.45 ss(.62,.84,m))`,
  each a `spiralTube` (0.62, curl 0.45, taper 0.12, girth 0.11) placed in the body frame at (m, v, 0.92): out along the
  radial, curling back to the tail. Six long spines (1.5, curl 0.25) at the listed (m, v). Hatch + knob paint verbatim.
- **Legs** (`legs/stilt.ts`, `geom/limb.ts`): ride 6.8, roots at 0.8 of the half-width and y -0.4 on the feet's
  bearings, feet at `legFeet` × floor -1.0, lengths 5.5/6.95/4.5, foot pole along `unit(down + 0.25·out)`, knee by the
  law-of-cosines `twoBone` on the body-up side. Girth `(1-.45m)·.21 + knuckle·.2 + node·.035`, paint (grain, node rings
  every 1.25 world units offset 0.37/leg, banded knuckles, brick-dark point) verbatim.
  The IK puts the knees ~3 above the body's top, which is the spider silhouette of `01_wide_V`.
- **Tongs** (`claws/tongs.ts` on `claws/base.ts`): crusher 1.15 / cutter 1.0, palm 3.0·size, fat 0.45·size, arms
  (5.0, 4.8)·(0.55+0.45 size), rest wrist `[to+2.2, -3.6, ±(w+.5)]`, palm folded 0.55, fingers hinged on
  `palm.frame(0.88, v, 0.35)` and opened in the palm's plane by the gape (0.28 shut .. 1.13 wide). Bamboo paint verbatim.
- **Mourner** (`face/mourner.ts`, `lib/stalk_eyes.ts`, `geom/bend.ts`): the two non-twin stalks (2.9 / 3.35 long, eye
  radius 0.62 / 0.58) bent by `bent` (exponential-map heading, 4-point Gauss-Legendre spine) with droop 2.0; the eye
  hangs 0.85 R past the tip; `lookOf` faces the audience 0.17 below and turns 0.15 toward the water; the lids are the
  lune surfaces (R·1.12 upper at π/2, R·1.07 lower at 0.39) hinged by slant -0.4·side. Brows, straw mouth, two rostral
  horns. Moods: rest (mourning), `fury` over the slam's wind-up, `triumph` while the claw is raised (CAST values).
- **Shrine** (`back/shrine.ts`): deck, four posts, paper walls (12 panes × 2 high), tie beams, upswept lintels, the
  concave hip roof `1.95(1-m)(1-.75m)+.04`, finial, the staff with its arm, four red corner lanterns and the paper
  lantern, all at X0 -0.45 / DECK 1.9 / POST_TOP 4.65 in the shell frame; lanterns hang on the swung up.
- **Scale sloop** (`lib/scale_ship.ts` → `scenes/lib/fleet.ts` sloop scaled to 3.8 → `recipes/ship.ts` + `hull.ts`):
  hull `section(u, v)` lofted through 17 stations (Python) / the section law itself (Loft); deck, bulwarks, transom,
  rails, rudder, the mast at 0.6, gaff rig swung to leeward of rig.ts `WIND`, two jibs, bowsprit, pennant, shrouds and
  stays. Blue `SAIL.key` cloth (boat 1) or the straw `boatTwo.sail` (boat 2), cream team stripe.
- **Stage** (`crab_lineup.ts`, `lineup_shots.ts`): 120 BPM, 64 counts, 32 s; formations V / line / diagonal /
  diagonalLeft / solo0..4 and their `go` keys; level/lean/claw/face/click tracks for each member; slam (wind-up from count
  9, lands on 12), grip 22, release 24, boats land 30; the `GROUP.wide|square` raised lenses, `SINGLE`, and the edit's
  cut list with film.ts's square ease.

## Named deviations (where the TS law could not be kept literally)

- `surface(u, v)` must be differentiable: `log` and `pow` with a varying exponent do not lower (E405), so
  `ln x = (x^0.0002 - 1)/0.0002` (≤0.05 % off on the tapers used) and `x^y = exp(y ln x)`.
- C0 laws inside surfaces: the leg polyline is one kind per straight segment (the TS sweep creases there too); the hull
  is split at its two kinks (u = 0.5, 0.55) and at the keel/bilge seams, so each piece is exact; `through` of 3 points is
  the quadratic Bezier through them; the 5-knot lintel curve is the quartic through all five knots; the leg's node
  bulge `ss(.47,.5,|fract-.5|)` rides `ss(cos 2π·0.03, 1, cos 2πx)` (same end points).
- TS `cut` is one pixel wide (fwidth); in paint space it is a fixed-width smoothstep.
- Foot foam: the TS glazed sheet is alpha-cut by noise; here an opaque cream sheet bounded by the solved foam edge
  (Python) or a lumpy disc (Loft), with a black ink line.
- Time-driven parts are closed forms: eye pendulums are sines at their own periods (2π√(arm/g): 3.95 s, 4.14 s), lantern
  sway trails the bar by 0.35 s; no walk re-plants, no `alive` noise wander. Loft's build is static (no `time` at build),
  so its eyes and lanterns hang at the pose's rest swing; the sails and pennant flutter on `time` in the surface.
- The shrine paper walls and paper lantern glow (`emit_lobe`), the spec's one sanctioned emitter.
