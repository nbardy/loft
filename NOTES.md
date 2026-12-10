# crab_03_islander — the Center Hermit Islander, ported 1-to-1

Spec: `specs/reefback_lineup_faithful_port.md`, engine `meta_render_pbr_spiral_shell`. Source of truth: the Phase-5
TS lineup, `examples/bosses/reefback_titan.ts` `islander` = claws fiddler, face dandy, back spiral, legs hermit,
carapace rise 2.2, with `back/spiral.ts` + `back/spiral_shell.ts` (Raup coil), `back/lighthouse.ts` + `back/beacon.ts`,
`carapace/base.ts`, `legs/hermit.ts`, `claws/fiddler.ts` (+ `claws/base.ts` cutter), `face/dandy.ts` (+ stalk eyes).

Files (all under `scenes/reefback_lineup/`, 0 LOC in `crates/`):

| file | role |
|---|---|
| `islander.loft` | `pub fn islander_sdf` / `pub fn islander_mat` on the shared 11-channel contract |
| `test_islander.loft` | standalone harness: Vis64 + ShadowMap (2048) + sun_sky-style sunset + tonemap_aces, an indigo sea, a 16-beat demo of every pose channel |
| `islander_plan.py` | line-for-line Python port of the TS plan (`planOf`, `outside`, `normal`, `where_inside`, `summitOf`, `lightPlan`, `shoulderOf`, `tree`, groves, plinth, barnacle ring/crust/runs, eye frames); `--write` regenerates the `# BEGIN GENERATED` block of `islander.loft` |
| `preview_islander.py` | numba CPU mirror of `islander.loft` (same SDF, IK, pose, stdlib noises, paint) for the turnaround |

## Verification

- `./target/lab/loft check scenes/reefback_lineup/test_islander.loft`: passes, **derived L 1.1792** (contract ≤ 2.5),
  8082 bound evaluations, derive 60.5 s cold (cached afterwards). Sea: analytic, L 1.0.
- `islander.loft` is a module (no kinds); it is checked through the harness that imports it.
- `git diff --stat crates/`: empty.
- Turnaround: `renders/islander_turnaround.webp`, 1280×960, four 640×480 panels from the CPU mirror (the host GPU was
  held for hours by an RL training job, and agent-build's light/sim queues were blocked on memory pressure; spec §4
  allows CPU verification).

## Design log

### 1. The plan comes from the TS, not from eyeballing

Every landmark position is computed by `islander_plan.py`, a direct port of the TS plan code, and baked into
`islander.loft` as constants. Hand-placing the lighthouse or the groves on a logarithmic coil would drift as soon as
one number changed; the generator reproduces the TS's own `summitOf` / `shoulderOf` / `outside(back, phi)` searches.
Key numbers: shell tip (-1.549, -0.486, -6.663), axis (0.078, 0.080, -0.994), t = 6.49; summit at back 0.0975,
phi 0.1396 → light at (-0.964, 3.796, -0.984), leaning along (0.119, 0.993, 0.006); grove sites at back 0.1975 / 0.2875
(4 trees r 1.2, 3 trees r 0.9); 52 barnacles (28 at the light's seat, 24 in band-edge runs).

`lib/growth.ts` (the TS clustering kit for barnacle runs) is absent from the checkout, so the runs are placed along each
off-face band edge from the mouth (large, crowded) toward the collar (small, sparse) as the TS comment describes. This
is the one approximation in the plan.

### 2. A Lipschitz-sound Raup shell

The TS draws the coil as an implicit elliptic tube (`(rho/s − c)/r)² + ((h/s + t)/a)² < 1`), which is not a distance.
In the coil frame (`fore`, `rise`, `axis`, Euler angles extracted for Loft's `rot_y |> rot_x |> rot_z` convention and
verified to identity), scaling the axial coordinate by r/a = 0.586957 turns the elliptic section into a circle of
radius r·s, so the tube is exactly a chain of stdlib `round_cone`s between coil centres: 51 segments, finer near the
mouth (flare 0.12 over back 0.07), coarser up the spire, with the TS's `closeTip` taper. The scale is ≤ 1, so the field
stays 1-Lipschitz.

- Mouth: the last half-turn is cut by `smax(last, min(ahead, lipside), 0.3)` (the TS mouth plane), then the throat is
  carved with 6 inner round cones (radius 0.97·r·s fading over back 0.22). The rest of the coil is unioned back so the
  parietal whorl shows inside the mouth.
- Turf pads and the light's collar are the shell's own surface raised 0.12 / 0.1 inside a sphere. They are conformal
  by construction, with no second surface to keep aligned.

### 3. Motion that the compiler can prove rigid

Memory says moving `round_cone` / `bezier_cone` endpoints derive L = ∞. Every moving limb is therefore a `bone()`: a
`map` that turns +y onto the bone direction (`rot_z |> rot_x` from `atan2`s of the IK joints), then a round cone of
**constant** length on +y. Legs (6 × 3 bones, 4.0/3.8/1.6, IK knees with a pole up-and-out), both claw arms, and the
eye stalks (map `rot_z |> rot_x` of the sway angles, then a constant bezier cone) all use it. The great claw's hand
sits in a `map` built from its (along, out, normal) frame via a Euler extraction; the dactyl is a nested `map` with
`rot_z(gape)`. Hand thickness: the y coordinate is halved inside the map (scale ≤ 1).

First check: E211, `normalize(cross(claw_face_raw(slam), a))` had no finite bound because the interval of a
pose-driven vector can span zero. Every `normalize` on the field path is now `unit(v) = v / max(length(v), 1e-4)`
(comment at the definition). Second check: L 1.1792.

### 4. Paint: TS inks, PBR response

`islander_mat` recomputes the part distances, takes the argmin part id (15 parts), applies that part's TS paint logic
in the `n.ink` palette, and feeds one Bsdf stack for everything:
`wet(albedo, rough, coat, tilt) + sheen(c, 0.5) + film(w, 1.45, 420 nm) + emit_lobe(glow)`.

- Shell: `bandAt` (6 cream bands, cream 0.3 of each period, arc-length corrected by the section's eccentricity),
  `coilAt` (the coil face: cream above 0.55 of the shown arc with a key line), growth lines over brick / brick-dark,
  the cream boss on the last 0.45 turn, the collar patch, sutures. Lip cream and a dark throat (brick-dark toward black)
  with a nacre thin film (`film` weight 0.10 + 0.55 at lip/throat) and whorl-rib tilt from `shell_whorl_ribs`. Wet
  coat rises toward the waterline.
- Lighthouse: coral/brick mortar courses (16 × 10), cream band at 0.74–0.80, black slit windows, a railed gallery,
  stone lantern ribs, and paper glass emitting 6× (the beacon reads at dusk).
- Collar: cream with `barnacle_crust`; barnacles cream/stone with bark craters; turf moss with a cream cut rim and black
  key line; crowns moss with swirl key lines and sheen.
- Carapace: `carapace_dome_warp` coordinates, `cellular2` mottle in brick over brick-dark, cream underside, black rim.
- Legs: `limb_albedo` mottle, cream bands and black rings at the TS knot stations, cream then black tips, `limb_tilt`.
- Claws: brick with a ragged cream tip edge, black key lines on the palm, cream dactyl to a black point, an arm
  elbow ring; the cutter's palm and finger split brick/cream by normal.
- Eyes: stalks bone white with black rings and a brick collar; balls cream/moss iris/black pupil with a glint, facing
  the audience camera (30, 3, 0); coral lids with heavy black rims. The right lid is raised (cock 0.26), the left
  heavier (−0.08), which gives the smug look.

## Self-critique

- **L is 1.18, not 1.0.** It is sound and within the contract, but I did not bisect which part derives the extra
  0.18. Each bisect is a cold 60–120 s derive on a loaded host. The suspects are the stdlib `ellipsoid` in the
  carapace/gullet (its bound is conservative), or the claw's nested map. It costs about 15% of the march step.
- **The preview is a mirror, not the engine.** Geometry and paint are line-for-line; the lighting is a stand-in for
  sun_sky + ShadowMap + tonemap_aces (wet GGX lobe, marched soft shadow, 5-tap AO, Fresnel sky reflection carrying coat
  and Airy film, ACES). Absolute tone will differ from a GPU frame; shape, proportion and ink placement will not.
  The preview's sea reflection was halved so the indigo water reads instead of a lavender mirror.
- **Barnacle runs are an approximation** (see §1): `lib/growth.ts` is missing.
- **Scale of the beacon.** It is faithful (collar 1.1, tower 1.6), and next to the 2.7-radius mouth and the 8.6-long
  crusher it reads as a mini beacon. That matches the brief ("mini leaning beacon lighthouse"), but at the lineup
  distance it will be a few pixels. If the owner wants it to carry from the lowFront camera, `SP.light.height` is the
  single knob in `islander_plan.py`.
- **Numba threads crashed the preview** (heap corruption in the macOS nano malloc zone under the workqueue layer,
  bounds-checked clean). It now renders bands of rows in a process pool.

## Process log

- 2026-12-09: plan port and baked block; first `loft check` → E211 on `normalize`; fixed with `unit()`; check passes,
  L 1.1792 (commit 8c7fddf0). CPU mirror written (22885b78); numba typing fixes (float `np.floor`, float `v3`).
- Host rebooted mid-run; check re-verified after the reboot (cached L 1.1792, EXIT 0). The mid-res render died twice
  (SIGABRT heap corruption), so the preview moved to a process pool; final turnaround rendered at 1280×960.
