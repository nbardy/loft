# Inserts: predictions

Written before the shot renders. The probes listed at the end were test frames (single stills) used to place the
cameras and calibrate the lamp; nothing below was fitted to a rendered sequence.

## What is wrong in the rough cut, in terms of the frame

1. **Stills on a zoom have no parallax.** A 2-D push on a still scales every depth by the same factor. A dolly moves
   the eye, so a point at depth d shifts on screen by `move / d`: near parts slide past far ones. In the hinge shot the
   hinge pin is at about 0.35 hull units and the far copper line at about 0.6, so a 0.09-range sideways move (0.043
   units) slides the pin about 1.7 times as far across the frame as the far line. That ratio is what reads as depth.
2. **Five metal shots, two kept.** The owner asked for the best extreme close-up of texture and the most interesting
   mid close-up of an exterior part.
3. **The sign is lit like its surroundings.** In `surface.wgsl` the plate gets the sun, the sky term, the planet
   bounce, the baked indirect `b.yzw` and the local radiance field (`nearby()`) like any other plate, plus three
   `cabinDisc` terms for the name lamp (radiance 45, 23, 8.4) inside a 0.15-0.2 unit sphere. Nothing darkens the
   neighbourhood, so the lamp adds to a lit wall. The local field (the bounce the owner saw rise) is the part of
   `nearby()` that carries sun and sky from neighbouring plates.
4. **The cockpit insert does not lead into the launch.** A toy shelf, then a turbine, then the launch: nothing causes
   anything.

## Choices

- **Metal mid close-up: `Hinge`.** Of the exterior mid shots it is the one with the most layers in depth (the hinge
  pin and its bracket in front, the service lamp's lit box, rivets, a copper line behind and the next fitting beyond)
  and the only one with its own working light, so a move shows parallax and a moving highlight. `Lines` and `Collar`
  are flatter arrangements of pipes; `Keeper` and `Cover` are flat panels.
- **Metal extreme close-up: `Studs`.** The closest framing in the library (frame height 0.043 units) and pure surface:
  domed studs on scored, hammered steel with the drive's warm light raking from the right. A track along the row makes
  the highlights slide over the domes, which a still cannot show. `Seam` is nearly as close but repeats the Hinge's
  lamp and spot on the hull.
- **Order: hinge, studs, sign, cockpit.** From the wide shot, in to a part, in to the metal itself, then the ship
  wakes (the lamp strikes), then the hand pushes the throttle and the film cuts back for the launch.
- **Cut point: 10.625 s** (film frame 510 at 48 fps). The film's lens is at its tightest there (frame height 2.593
  hull units, `fitted-lens.js`); from 10.7 s it zooms out, the side jets shut down (11.45-12.65 s) and it ignites at
  about 13.2 s. The inserts sit between the push-in and the zoom out, so the film returns on the zoom out, 2.6 s
  before ignition.
- **Renderer: live** (`fitted.loft`), for every shot. Test frames of Registry, Wash, Deck, Aisle, Seam, Studs, Hinge,
  Lines, Collar and Keeper at 1200 x 520 all draw the interior, the toys and the metal acceptably; the path tracer at
  16 samples took 7.4 s (Registry) and 17.9 s (Wash) a frame against 2.5-4.4 s live, and cannot take the ghost pass.

## Sign: the lamp as a spotlight (`surface.wgsl`, `lamps.wgsl`, sign shot only)

In the sign shot (Lens row 11, bit 1) every hull term is multiplied by `dark` = 0.16, and the name lamp's term is
recomputed and replaced by `boost * level * colour * cone * lamp`, with `boost` = 2.4 and `cone` = `cos^3` of the
angle from the lamp's axis. The other emitters in frame (the bay's work light, markers) are darkened by the same
0.16. The lamp's own tube follows `level * colour` (`markerLight`). Other shots never enter these branches.

**Contrast measure.** Mean luminance of the plate's face (the inset, lamp and shade masked out) over the mean of a
ring around the plinth (from its edge to 1.47 times its size, same mask), projected from the frame's own lens rows.
Display values (sRGB code values, Rec. 709 weights) are the headline because on the path-traced proof
`proofs/Registry.webp` they give 1.15, close to the 1.10 the owner was given for the underlit sign. Linear values are
reported alongside.

| | display ratio | linear ratio |
|---|---|---|
| proof (cinema, the underlit one) | 1.15 (measured) | 1.84 (measured) |
| same camera, film light, live | 2.2 (probe) | 6.1 (probe) |
| **prediction, steady lamp** | **8 to 12** | 35 to 60 |
| prediction, frame 36 (warm-up, level 0.31) | 4 to 6 | |
| lamp off (frames 0-9) | 1.5 to 2.5 | |

The brief asks for at least 1.4. The prediction clears it by a wide margin. The risk is the opposite one: a
surrounding so dark that the plate floats with no hull around it. The probe shows the plinth, shade and the cowl at
the right faintly, which is what I want.

**The strike, as a designed curve** (frames at 24 fps from the start of the shot, level 0..1, linear between):

| frames | level | what it is |
|---|---|---|
| 0-9 | 0 | dark, 0.42 s: the hull in faint light, the tube black |
| 10, 11, 12 | 0.9, 0.15, 0 | first false start: one bright frame, a tail, out |
| 13-18 | 0 | dark 0.25 s |
| 19, 20, 21, 22 | 0.6, 0, 0.35, 0 | second false start: a double flutter |
| 23-27 | 0 | dark 0.21 s |
| 28, 29, 30 | 1, 0.2, 0.15 | the strike catches: a full flash, then the arc holds dim |
| 30-44 | 0.15 to 0.55 | warm-up 0.6 s, sodium orange, 4% shimmer |
| 44-54 | 0.55 to 1 | the colour whitens to the lamp's own warm white |
| 54-65 | 1 | steady, 0.5 s |

Colour: `level * (1, 0.55 + 0.45 w, 0.25 + 0.75 w)` with `w = smoothstep((level - 0.25) / 0.75)`, so the dim
warm-up is orange and the full lamp is the original's colour. The two false starts are single bright frames, which
is how a fluorescent starter reads at 24 fps.

## Cockpit: a path, a lever and a ghost hand (`ghost.wgsl`)

- **Path**: three keys joined by a C1 cubic. 0 s: between and just above the two chairs, close on them, looking aft
  at the hatch. 1.6 s: pulled back toward the glareshield, the cabin opening up. 3.75 s: low over the glareshield
  (eye 0.41 high, looking slightly up), the toys in the foreground, the hand and lever just behind and left of them,
  the chairs beyond. Cameras higher than about 0.425 near the windshield see a milky haze from the glass (probe 3:
  present with the hand and lever removed), so the path stays below it. End speed 0.25 of the mean,
  so it is still drifting when the film cuts back.
- **The lever.** No throttle lever exists in the baked mesh (the runners described in `flightdeck.js` are not in the
  fitted mesh: no vertex of their colours lies at their position). The study adds one as a distance field in its own
  pass: a dark gate, a 0.024 unit stem and a red T grip on the centre pedestal at (0.008, 0.41, 1.993), between the
  two displays and aft of the toys. It swings forward from -0.4 to +0.6 rad in 0.28 s (ease in-out cubic), then
  overshoots by up to 0.09 rad and rings down (`exp(-t/0.11) sin(2 pi t / 0.3)`).
- **The hand**: a right hand of length 0.022 units (palm, four three-segment fingers, a two-segment thumb, wrist and
  a forearm that fades), smooth-unioned capsules and a rounded box. It is drawn as a translucent body: a bright rim
  (`(1 - |n.v|)^2.2`), a faint body that grows with the thickness along the ray, and a halo outside it, pale blue
  (0.55, 0.82, 1). It eases in from above and behind (cubic ease out, 1.75-2.7 s), fading up over 0.55 s, lands
  with fingers curling over the grip, pushes with the lever, carries on 0.22 of its length after the lever stops
  (follow-through), flares 1.6 times at the hit and fades to 30% by the cut.
- **Prediction**: a stranger reads the silhouette as a hand from the top or three-quarter view (palm and four
  fingers separate in the probe from above). From the low end framing the fingers overlap in depth and it may read
  as a glowing glove or a blob; the push reads if the grip moves at least 15 px on screen, which the 0.9 rad swing
  of a 0.024 lever gives at that range (about 0.02 units, 60-90 px). Expected weakness: the lever stands behind the
  glareshield lip, so mostly its grip shows; the push will read through the hand's motion more than the lever's.

## Budget

48 + 48 + 66 + 90 = 252 frames, 10.5 s. At 2.5-4 s a frame on the shared GPU: 11-17 minutes in two batches.

## Probes before this file

`probe1`: live and cinema test frames of ten close-ups; the sign with original light, environment only, lamp only,
full; cockpit path keys and two views of the lever and hand. `probe2`, `probe3`, `probe4`: candidate end framings,
the haze test, and lever sizes. The sign's dark/boost/spot values were set from probe1 and not changed after.

## Score

| prediction | result | |
|---|---|---|
| sign contrast, steady lamp, display 8-12 (linear 35-60) | 10.1 (linear 48.9) | hit |
| frame 36 (warm-up) display 4-6 | 5.3 | hit |
| lamp off, display 1.5-2.5 | 1.5 | hit (low end) |
| film light, same camera | 2.2 (linear 6.1), as in the probe | |
| proof (the "underlit" sign) | 1.15, close to the owner's 1.10 | the measure is the same kind as theirs |
| the push moves the grip 60-90 px | 44 px (palm 55 px), and upward on screen | miss: smaller, and it reads as forward, not down |
| hand reads as a hand from the end framing; risk of a blob | reads as a glowing fist with four curled fingers over a red grip; no palm or thumb | half |
| the lever mostly hidden, the push read through the hand | so | hit |
| 252 frames at 2.5-4 s: 11-17 min | 2.64-2.69 s a frame contended; 252 frames in two batches of 5.3 min | hit |
| live draws every shot acceptably | yes; the cockpit haze above y 0.425 forced a low end framing | hit |

Two cockpit renders were thrown away: the first path passed through my own lever grip (a red translucent bar across
frames 22-30) and the toy palm; the second left a dark gap where the forearm's fade cut the halo. Both fixed.

# Round 2

Written while the round 2 shots rendered, from single-frame probes (`probe7` to `probe11`, and the Rivets live/path
traced comparison); scored below after the cut.

- **Cockpit, seated point of view.** Eye at the pilot's seated head height (0.485, z 1.80, x 0.055; 0.448 was below
  the console coaming and saw only padded leather), looking forward and down past the toys on the sill to the
  windows. Small drift toward the toys (0.025 forward, lens 1.05 to 0.96). 127 frames, 5.29 s.
- **Beats (frames from the shot's start, 24 fps):** glow on the toys rises 16-40, holds, falls 66-80; the T. rex
  lights on 44, 45 (half), 47, 48 (quarter); the hand reaches in 56-80 (fades in over 56-67, cubic ease out from
  below right); fingers close 80-88; held grip 88-104; anticipation 104-114 (lever eased forward 0.13 rad, fist
  tightens); held beat 114-120; yank 120-124, accelerating (squared) into the stop at 124; follow-through 124-126
  (lever rings back 0.05 rad, hand carries on down); cut after 126.
- **Lever on screen:** knob from (869, 269) to (976, 434) px in four frames: 165 px down, 107 px right, about 195 px
  in all. Predicted to read as a downward yank.
- **Cut back:** the film returns at 12.5 s, after the side jets die (12.65 s ends their fade; at 12.5 they are at
  about 4%). The drive's launch clock starts at 12.96 s. Gap from the lever hitting its stop to the launch:
  2 frames to the cut plus 0.46 s of film, 0.54 s (13 frames).
- **Outside:** the film's clock (7.21 to 12.46 s across the shot) drives the simulation and the sun; planet and stars
  are fixed in the ship's frame, as in the film.
- **Rivets:** push in while panning down, 54 frames, eased ends; path traced at 32 samples, about 8-9 s a frame
  against 2 s live, because the live reflections are harsher on this plate.
- **Into the sign:** the shot before the sign fades to black over its last 6 frames, so the level falls over 0.25 s
  instead of in one frame.

## Round 2 score

| prediction | result |
|---|---|
| yank reads as down: knob 165 px down, 107 px right in 4 frames | rendered frames 120-124 show it so; the knob ends low right, the fist on it |
| gap stop to launch 0.54 s (13 frames) | cut: stop at 22.875 s, film returns at 22.917 s (12.5 s film), launch clock 12.96 s, at 23.375 s |
| Rivets 8-9 s a frame path traced | 9.27 s a frame (contended), 54 frames |
| dip into the sign over 6 frames | grey level 0.153, 0.128, 0.104, 0.078, 0.053, 0.025, then the sign at 0.012 |
| hand reads as a fist on the stick | yes from the seat at grip and yank; during the reach it is an open glow without clear fingers |

# Round 3

Written before the round 3 shot renders, after probes (`probe12` to `probe14`) and the decision stills.

- **What clipped in round 2**: the eye (0.055, 0.485, 1.80) sat behind the pilot's seat: the bucket's back and head
  restraint stand at z 1.88-1.93 (mesh.js `bucket`, scaled for the walk-in), so the padded leather filling the lower
  frame was the seat's own head restraint, and the frame was squeezed between it and the yellow hose overhead. Round 3
  cuts the seat (study only: its leather, pads, shell and trim inside a box, `seat` in shots.js) and sits at a seated
  eye height, 0.478 (round 2: 0.485; 0.451 was tried and put the pedestal 2.5 cm under the eye, so any throttle filled
  the frame), at z 1.905 (where the seat back was), lens 1.22 (round 2: 1.05), looking down 24 degrees.
- **Sky**: `starlight-rich` through the windows, turned to heading 1.57 rad, where the galaxy band crosses the upper
  windscreen and the planet's limb rises at the bottom of the left pane (headings 0 and -1.57 show empty dark; 3.14
  the band's dust without the limb). Prediction: no shimmer in the windows during the drift, since the drift is 1 cm
  and the stars are each a pixel integral of their PSF.
- **Throttle**: three designs as decision stills; the shot animates `quadrant` (the gated T-handle) because its
  silhouette reads at this size and its travel lamps sit in view. The grip moves from (834, 256) to (1021, 460) px in the 4 yank frames: 204 px
  down and 187 px right (the camera sits left of the pedestal, so the pull toward it also slides right).
- **Feed**: 96 frames, rivets to feed line, eased; embers visible only in the three sight glasses, about 40 in view
  at a time, at 0.06 hull units per second (a span of 0.027 in under half a second).
- **Sign**: skirt at 0.32 of the core under a cos^0.7 cone, cut off between 0.15 and 0.24 from the plate centre (the
  core keeps cos^3 and 0.146-0.204). Predicted first and last letters at 0.25-0.4 of the core; contrast against the
  ring drops from 10.1 to 6-8.
- **Cost**: live 2.5-4 s a frame contended, plus about 100 s for the first frame of each batch (the new shaders
  compile; later launches in the batch are cached).
