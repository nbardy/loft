# Robin Hood GPU Heist: `heist_scene_v1` design log

Scene: `scenes/robinhood_gpu_heist/main.loft` (one file, 11 kinds, 0 LOC in `crates/`).
Preview and verification tool: `scenes/robinhood_gpu_heist/cpu_preview.py`.

## What the pictures are

**Every picture in this study is a CPU preview, not a Loft GPU frame.** The GPU was held by another
project's training job for the whole session, with four jobs queued behind it, and the machine sat at
6 to 9 percent free memory, so no `--gpu-burst` slot was available. The brief's CPU path was used
instead. See "Verification" for what the preview does and does not prove.

## Approach

### One idea that shaped everything: what stays provable when a character moves

Before sculpting I probed the checker with single primitives fed by time-varying joints:

| Primitive, endpoints moving with `time` | Derived L |
| --- | --- |
| `capsule`, `sphere`, `ellipsoid` (moving centre or radii), `round_box` in a map | 1.0000 |
| `round_cone`, `bezier_cone` | inf |
| `taper` | 1.3e27 |
| `round_cone` / `bezier_cone` with constant endpoints inside a `map` whose angles move | 1.0000 |

So the rig rule is: **a moving joint may only feed a capsule, a sphere, or a rotation map.** `bone(q, o,
a, b, len, ra, rb)` turns the a-to-b axis onto +y of a map with two `atan2` angles and draws a
constant-endpoint round cone there. Limbs are two bones around an analytic two-bone IK `elbow`, with
`reach` clamping the target so a limb never stretches. Torsos, heads, hats, the cape and the mascot's
mitts are authored with constants inside nested maps (hips frame, spine lean, head yaw and pitch).
Result: all 11 kinds check at `derived L 1.0000..1.0000` across the full animation.

Two things I first wrote the short way and then rewrote to keep the proof:

- The mascot's squash and stretch as a scaled query point (`w / s`, distances times `min(s)`) is sound
  but derived L = 2.64. It now scales every radius and feature point instead, and the squinting eyes
  became three-capsule arcs (a `bezier_cone` cannot take moving control points).
- Sam's hairline as a sheared plane derived L = 1.6. It is now a coordinate of a rotated map.

### Motion: closed forms of time

There are no laws and no state. Every pose is a function of `t`, built from `smoothstep` ramps (`ss`)
and windows (`win`), so any frame renders alone with `--t S` or `--set sim_time=S`, and a clip is
deterministic. The stolen stack is the hub: `gpu_pos(t)` (rack slot, carried in Robin's torso space,
tossed on a 0.30 m arc, hugged) is read by Robin's hands, the mascot's mitts, the stack itself, and
every material's emerald spill light.

| Time | Robin | Sam | Mascot |
| --- | --- | --- | --- |
| 0.0-0.55 | Back to camera at the rack, both hands pull the stack from the slot | Reads his tablet, chin down | Idle breathing |
| 0.55-1.0 | Turns to flee, stack held out front | Double-take: whips through the camera, jaw drops, startled hop | |
| 1.0-2.6 | Sneak then sprint to the deck edge, anticipation dip at 2.5 | Lunging reach as Robin passes, then chase | |
| 2.6-5.0 | Leap: 2.36 m across, 1.40 m up, apex at 3.8 s, stack aloft, cape streaming | Skids to the edge, arms waving overhead | Turns to watch, small hops |
| 5.0-6.35 | Lands into a one-knee kneel, winds up, thrusts | Still waving | Eager hops, grabby mitts |
| 6.35-6.75 | Follow-through | | Stack tumbles once in flight; catch at 6.75 |
| 6.75-8.0 | Stands, fist up, turns to camera | Hand to head, slumps | Catch squash, then 0.20 m celebration bounces |

The 2.4 s of hang time is deliberate slow motion (effective gravity about 1.9 m/s^2): the spec gives
the whole 2.6 to 5.2 s window to the arc and asks for the apex at 3.8 s.

Animation principles used on purpose: anticipation (the dip before takeoff, the wind-up before the
thrust), squash and stretch (the mascot flattens at each ground contact and stretches at each apex,
and its centre drops with the squash so it never leaves the podium), follow-through and overlap (the
second cape segment lags the first; Robin's arms stay extended after the release), and a moving hold
on every "still" pose (breathing, tapping finger, LED blink, fan spin).

### Sculpt choices

- **Robin Hood** reads from the hat down: a bycocket cap with a swept-back pointed crown, a pointed
  bill and a red feather on the camera side; goatee and moustache; emerald tunic with a flared skirt,
  belt and gold buckle, a diagonal quiver strap painted from the torso coordinates; leather bracers
  and knee boots over dark tights; a two-segment cape; a quiver with three fletched arrows over the
  right shoulder. He opens the film with his back to the camera so the cape and quiver introduce him.
- **Sam Altman** is a tall, slender stylized figure and deliberately not a likeness: charcoal crewneck,
  jeans, white sneakers, short swept hair cut along a rising hairline with a quiff, and a tablet whose
  screen is the only emitter on him. His acting is the face: eye radius, pupil size, brow height and
  an O-shaped mouth are all driven by one `shock` scalar (linked facial muscles).
- **Hugging Face mascot** is the emoji and nothing else: a golden cushion head, two squinting arc eyes
  solved onto the ellipsoid, a wide open grin (an ellipsoid pocket kept under a big sphere so the upper
  lip arcs up at the corners), tongue, tooth band, rosy cheeks, and two four-finger mitts that start
  open-palmed and clap onto the ends of the stack. No body: the head is the character.
- **The loot** is two stacked blades, the back one 35 mm proud so both read. Each has two fan wells
  with hubs; nine swept fan blades spin in the material; each fan carries a glowing emerald ring and
  each blade an emerald light bar (`emit_lobe([0.15, 2.4, 0.35])` as specified), with fin stripes on
  the edges and a chrome bracket. No logos or lettering.
- **Sets**: the vault is a roofed diorama box with the fourth wall removed (three racks with dashed
  blinking LED strips, one with the empty slot glowing; a round vault door with rim, hub, spokes and
  bolts). The courtyard is plank deck, podium, fence, pergola with six festoon lanterns, three crates
  and two potted shrubs. A canal fills the gap.

### Light and palette

- The `light` callback has no position, so the cool-to-warm split is physical where it can be and
  art-directed where it cannot. Physical: the sun (45 degrees up, from the courtyard side) is flagged
  off the racks by the vault roof and the header fascia, so Robin starts in shade and runs out into
  the sun legs first. Art-directed: `ambience(p, n, g)` adds, as emission scaled by albedo, a cyan
  hemisphere fill under the vault roof, a warm bounce in the courtyard, and a wrapped inverse-square
  emerald spill from wherever the stack currently is.
- Value plan: vault walls and floor at mid value so the strips, LEDs and the stack are the brightest
  things on the left; courtyard timber warm and sunlit; the mascot is the most saturated object in the
  film and the stack is the only emerald emitter that moves.
- Sky: dusk teal behind the vault, a golden-hour band behind the courtyard with two ridges of
  Sherwood hills.

## Verification

`cpu_preview.py` does not re-implement the scene. It transpiles `main.loft` (its `fn`s, kind shapes,
build rows and camera functions) to NumPy and sphere-traces that, so geometry, poses and material
inputs cannot drift from the source. What is mirrored by hand is listed at the top of the tool: the
stdlib primitives and map stages, the `union(k)` fold, and the `sun_sky` integrator (single-scatter
GGX; shadows and AO are sphere-traced rather than shadow-mapped).

`cpu_preview.py verify` then scores the mirror against the compiler's own CPU twin
(`loft-tools slice`), and measures deck clearance and finiteness every 0.05 s over the 8 s.

Results on the final revision:

| Check | Result |
| --- | --- |
| `./target/lab/loft check scenes/robinhood_gpu_heist/main.loft` | exit 0; 11 kinds, each `derived L 1.0000..1.0000` |
| `git diff --stat crates/` | empty |
| Geometry parity with `loft-tools slice` | 10 plane and time cases, 66 kind rows, 620,386 pixels counted by Loft, 0 pixels different |
| Deck clearance, sampled every 0.05 s | Robin 5 mm (t = 2.1), Sam 1.2 mm (t = 2.85), mascot on podium 2 mm, stack on podium 6.7 mm; nothing below a deck |
| Finite distances, 0 to 8 s | all finite |

The parity result is exact because both sides evaluate the same expressions in float32; it proves the
geometry and the poses, at those ten cases. It says nothing about shading. A first verify run did find
a real fault: the kneel bottomed at hip height 0.42 m and put the rear knee 12.5 mm into the deck. The
kneel now never drops below 0.45 m.

Not verified: any GPU frame. The schedule (`Vis64`, `find_shadow_map`, `shade_tiles` with `sun_sky`,
`tonemap_aces`) compiles and lowers under `loft check`, but shader compile time, frame time, shadow-map
quality at 9 mm per texel, and the real look of the 12-patch sky on these materials are unmeasured.

## Deliverables

- `renders/robinhood_heist_4beat.webp`: 1920x1080, four 960x540 panels at 2x2 supersampling: beat 1
  (t = 1.0 s, shot 1), beat 2 (t = 3.8 s, shot 2), beat 3 (t = 6.8 s, shot 3), hero close-up of the toss
  (t = 6.42 s, shot 4).
- `renders/panel_shot*.webp`: the same four panels without labels.
- `renders/robinhood_heist_filmstrip.webp`: the master shot at eight times, the filmstrip gate.
- `metrics.json`.

Reproduce (CPU only):

```sh
uv run --with numpy --with pillow scenes/robinhood_gpu_heist/cpu_preview.py sheet --size 960x540 --ssaa 2 --jobs 2 --out DIR
uv run --with numpy --with pillow scenes/robinhood_gpu_heist/cpu_preview.py verify --out verify.json
```

When a GPU slot is free:

```sh
agent-build --gpu-burst --max-minutes 3 -- ./target/lab/loft still scenes/robinhood_gpu_heist/main.loft beat2.png --size 1280x720 --t 3.8 --set shot=2
```

## Iteration log

1. **First sheet.** Everything read on the first render, but the picture was flat and high-key: a
   white vault, a beige courtyard, a cream sky. Robin and Sam overlapped at t = 1.0. Robin's cap bill
   hid his eyes. Sam's sweater read as a bodysuit. The vault door was a flat teal disc.
2. **Art pass.** Vault walls and floor dropped to mid value, fills halved, key warmed (3.6, 2.6, 1.5);
   sky rebuilt as dusk teal against a golden band with two ridges of hills; Sam moved 0.5 m right and
   back; arc lowered from 1.75 m to 1.40 m so the leap frames tighter; cameras tightened; cap bill
   raised; Sam's jeans own the pelvis and the sweater ends in a hem; door became brushed steel with
   lathe rings and twelve bolts; mascot eyes went from three to four capsules per arc.
3. **Verify pass.** Rewrote verify to slice at real times through a `loft-tools run` graph (the command
   line `slice` ignores time) and to use its 1.15 px counting rule; fixed the kneel clipping it found.
4. **Polish.** The emerald spill peaked above 1.0 on white at contact and turned the mascot's teeth
   green: now 0.03 / (0.25 + r^2). The canal's chevron ripple aliased in the master: now one slow swell.
   A shrub sat directly behind Robin's hands in both catch frames, green on green: removed. The
   fletchings read as one red ball: now thin vanes. Hero frame moved from 6.55 s to 6.42 s so the stack
   clears the mascot's face.

## Visual self-critique (after inspecting every final WebP)

Graded against a finished animated short, not against the first sheet: **about 6 / 10.**

What works:

- The three beats read at a glance and in silhouette: thief crouched with glowing loot behind a
  shocked mark; a leap with the loot aloft and a figure flailing at the edge; a kneeling toss into
  open hands.
- The mascot is unmistakable and the most appealing thing on screen. The stack reads as GPU hardware
  from any distance: two ringed fans and a light bar.
- Robin reads from the hat down, and the hero frame has real acting in it: grin, follow-through arms,
  planted lunge, the stack tumbling between two pairs of hands.
- The cool-to-warm split is carried by the set, the fills and the sky together.

What does not, in order of how much it costs the picture:

1. **Toy shading.** One key, a 12-patch sky and emissive fills: no bounce, no reflections on the
   "glass" floor or the steel door, no bloom on the emitters. Surfaces read as matte plastic. The spec's
   chrome and glass are not there.
2. **Beat 2 staging.** Robin's apex sits right beside the vault's white header fascia, and his pose is
   upright; the leap would read stronger with a longer body line and clear sky around him. In the wide
   master, Robin and Sam overlap for about a second around t = 1.9 to 2.8.
3. **Backgrounds are thin.** Through the vault's open end in beat 1, and on the left third of beat 3 and
   the hero frame, the sky function is a flat field. The courtyard has timber and crates but no village.
4. **Sam is generic.** Stylized on purpose, but his limbs are thin tubes with ball hands, and his
   beat-3 pose at frame left is small and hard to read. The tablet is a dark slab unless its screen
   faces the camera.
5. **Robin up close.** Ball hands with no fingers; the face picks up a green-grey cast from the spill
   in the hero frame; the cape is two ellipsoids and looks it when it streams.
6. **Beat 3 hides the grin.** The hugged stack covers most of the mascot's mouth at 6.8 s.
7. **Motion is unreviewed as motion.** Eight stills and closed-form curves are not a clip. Foot slide
   in the run cycles is not measured, and the slow-motion leap has not been watched at 24 fps.

Next steps I would take: capture GPU frames and a 192-frame clip the moment a slot is free; add bloom
and a reflection term for floor and door; restage beat 2 with a lower header and a stretched pose; give
the hands mitts like the mascot's; build two or three village silhouettes behind the fence.

Note for the integrator: the repository's root `NOTES.md` previously held the Face 01 obsidian study
log. Following this study's brief it now holds this log on this branch; the earlier text is at
`git show ff36f389:NOTES.md`.
