# Camera study: predictions

Written before the first variant render. The numbers come from `studies.cjs measure` (CPU only, `motion.js`).
"px/frame" is the on-screen displacement between two frames at 2400 x 1040. It is the 99th percentile over 50 px cells,
and in each cell the nearest hull, arm or swarm point stands for the visible surface. "Ship" counts only cells that show
the ship or the swarm. "With sky" also counts empty cells, which move only with the camera's turn and zoom. At 24 fps
every figure doubles.

## What the original does (measured)

| t (s) | 0 | 2 | 3 | 4 | 4.5 | 5 | 5.5 | 6 | 6.5 | 7 | 7.5 | 8 |
|---|---|---|---|---|---|---|---|---|---|---|---|---|
| distance to bulb middle | .44 | .44 | .44 | .52 | .55 | .63 | .89 | 1.71 | 2.99 | 4.14 | 5.17 | 6.09 |
| vertical field (deg) | 66 | 71 | 73 | 75 | 73 | 69 | 62 | 55 | 47 | 40 | 34 | 30 |

- The lens sits in the throat, .06 inside the lip, until 3 s. From 3 to 4 s it creeps .08 back to the lip. From 4 to 6 s
  it pulls back exponentially: distance = .016 e^(2.19 (t-4)), constant relative speed, 2.8 units/s at 6 s. Then a
  cubic arc carries it out to 7 units by 10.4 s. The field narrows by e^(-1.65) between 4 and 10.4 s, fastest at 7.2 s.
- **Peak motion: 35.9 px/frame at 48 fps (70 px at 24 fps) at 4.75 s**, from the ship. The lens is then 1.6 cm from the
  lip, and the nozzle and the arms' roots sweep past it. Between 4.25 and 6.0 s the ship moves 20 to 36 px/frame.
  Before 3 s it moves 2, and after 6.75 s about 5. With the sky the peak is 27 px/frame. From 6.5 s on, stars at
  the frame edges move 14 to 18 px/frame from the turn and the zoom alone.
- So the "lost frames" are a 1.8 s burst, 4.25 to 6 s, at 5 to 7 times the motion either side of it. It ramps from
  5 to 36 px in 0.75 s and falls from 27 to 5 in 0.75 s. Without motion blur, anything over about 15 px/frame strobes.

## A. Retimed (same places, new clock)

The clock solves dtau/dt = g(t)/m(tau). Here m is the film's motion, the larger of ship and with-sky, widened by a
running max and smoothed, and g eases from the film's own rate to a flat top. At both span ends tau = t and
dtau/dt = 1, so position and velocity match the film (C1). The page's rejoin table checks velocity and turn rate
on both sides. The camera-tied switches (hull appears, ember look, bore fade) move with the clock (tau^-1 of 4,
6.7, 5.55 and 7.15 s).

| path | span | flat top | predicted ship peak 48 fps (24 fps) | hull appears | rejoins |
|---|---|---|---|---|---|
| original | – | – | 35.9 (69.7) at 4.75 s | 4.00 s | – |
| gentle | 2.75–7.25 | 23.1 | 23.5 (46) | 3.76 s | 7.25 s |
| long | 3.00–8.10 | 21.4 | 21.8 (43) | 3.80 s | 8.10 s |
| capped | 1.15–7.50 | 16.0 | 16.5 (33) | 2.65 s | 7.50 s |

What they will show:
- **gentle**: the lens leaves the throat .25 s earlier and creeps more slowly through the lip region (4.0 to 4.7 s). It is
  about level with the film by 5 s, and the fast part is spread across 4 to 6.5 s. The peak drops by a third.
- **long**: like gentle until 5 s, then it lags. At 6 s it is where the film was at 5.57 s (distance about 1.0 against
  1.7). It catches up through 7 to 8 s, while the film is already calm. The sheet should show it visibly closer at 6
  and 7 s.
- **capped**: the throat creep starts at about 1.2 s. The lens is outside by 2.65 s, so the hull and planet appear
  1.35 s earlier. It never moves more than about 16 px/frame (the plan is 16; per-frame sampling may add .5). The sheet
  at 3 and 4 s should already show the nozzle rim. The cost is that the static, inside-the-swarm opening is 1.8 s
  shorter.
- No A variant can go much below 14 px/frame by 8.2 s with the sky counted. The film's own sky motion from 6.5 s is
  14 to 18. A truly slow pullback needs a rejoin after the launch build-up starts (jets at 8.2 s), which the brief
  rules out.

## B. Side paths (new places)

Geometry, from the baked tables: the glass is a bulb of revolution, r .433 at z = -1.354 narrowing to .143 at -2.127,
then the nozzle neck (r .08 at the lip, z -2.252). Eight arms (the folding parts) form a cage around it out to
r .6 and back to z -2.33, with gaps of 5 to 10 degrees between them at the outside but open lattice inside. Aft of
z -1.3 nothing of the ship reaches beyond r .62. A lens at r .8 to 1.2 beside the bulb is therefore in free space
and sees the glass between the arms. The first live test (four side poses at 5 s) shows exactly that: the bulb
glows behind the cage and nothing is missing.

The renderer was tuned to the film's path in one way: before 4 s it draws no hull and no sky, and paints the bore as
a full-screen polar map. A side view before 4 s on the unforked renderer is a black frame with floating dots (seen in
the test at 2 s). The fork moves that switch and the three others into a twelfth Lens row. For the film they are
(4, 6.7, 5.55, 7.15). A side path that starts outside the glass uses (0, 2.7, 5.55, 7.15). round, which starts in
the throat, uses the moment its lens passes the lip.

| path | ship peak 48 fps (24) | with sky | closest to ship | rejoins | idea |
|---|---|---|---|---|---|
| round | 33.0 (65) at 6.7 s | 33.1 | .011 at the lip, over .4 once out | 8.1 s | the brief's arc, kept to a three-quarter view because 8 s is too short for a full side swing |
| beside | 17.4 (35) | 17.0 | .46 | 7.8 s | the brief's start beside the glass, drift, lift |
| low | 10.0 (20) | 15.9 | .46 | 7.8 s | the brief's low pass |
| orbit | 20.8 (42) | 22.0 | .32 | 7.8 s | mine: steady 19 deg/s orbit for parallax (kinetic depth) |

(The B keys were revised once after the risk probes below, before any clip was rendered. The probes showed that the
broad arm plates hide the glass from straight beside the bulb's wide end, and that the glass shows best on its aft
half from three-quarters behind. The table above is for the revised keys.)

Ideas that are mine: retiming by measured screen motion instead of by hand; the gate row that lets the renderer follow
any path; the "film key" that lets a new path pass through the film's own camera at a time and speed (so the rejoin
blend only removes a small residual); the orbit as the way to make the swarm read in depth. Inherited: smootherstep
blends and the cubic keyframe path. The four B layouts are the brief's three plus the orbit.

What they will show:
- Before 4 s the hull is lit at 9% (the film ramps the hull's light from 4.2 to 7.33 s on film time, which I leave
  alone). So the early side views will show a dark cage against the dark planet, with the bulb as the brightest
  thing. The swarm will read as discrete embers through the glass, because the gas glow tracks heat, and the
  slow-small swarm is cool early.
- Embers through the glass, seen from outside, will look smaller than in the axis view: the exterior sprite is capped
  at 16 px at 2400 wide. Whether the chamber look or the exterior look reads better from the side is tested at 1 s
  before choosing.
- **beside**: the glass fills a third of the frame, with the cage arms crossing it. **low**: the bulb from below,
  with the arms converging on the nozzle. **orbit**: the arms sweep across the bulb and the swarm shears in parallax.
  Of the four it should read most as a volume. **round**: the film's throat view, a slow exit, then the bulb seen from
  three-quarters behind.
- Every rejoin matches position exactly, with velocity and turn rate within 0.2%.
- Weakest bet: round's exit. The lip is a centimetre from the lens, so any speed there strobes. The plan gives 33 px
  at the reveal, not much better than the film's 36.

## Risks to check before the clips
1. Variant 0 through the fork (with the gate row at the film's values) must hash equal to `fitted-native.cjs` at 2,
   5.6 and 10.25 s. The gates now come from a buffer, not literals, so this proves the fork.
2. Side views before 4 s with the hull switched on early: the glass, the gas and the depth-sorted embers must draw
   correctly, because none of them was tuned for that time.

### Risk results (probes, before the clips)
1. Pass: the fork with the film's gates hashes equal to `fitted-native.cjs` at 2, 5.6 and 10.25 s (`match.json`).
2. Pass, with a caveat. Side views at 1, 2 and 3 s with the hull switched on at 0 s draw correctly on the live
   renderer: cage, glass, the gas glow inside and embers in front of the far glass, with no holes or sorting errors.
   The hull is not dark before 4 s as I predicted. The caveat is the look: from outside, the bulb reads as orange,
   fire-like gas behind the cage, with the embers as small sparks in it. It does not read as the black chamber with
   bright embers of the axis view. The chamber and exterior ember looks differ in 338 of 1.9 M channel values at
   1 s, so that choice is moot. The path-traced renderer (16 samples, 14 s per frame, original swarm, 5 s,
   three-quarter port view) draws the same gas volume, so it offers nothing extra.

## Score (after the clips)

Measured on the rendered paths with the same metric as the predictions.

| path | predicted ship peak | measured | rejoin: position / speed before, after / turn rate before, after |
|---|---|---|---|
| original | 35.9 at 4.75 s | 35.9 | – |
| gentle | 23.5 | 23.5 at 4.60 s | 7.25 s: 0 / 2.330, 2.326 / .151, .152 |
| long | 21.8 | 21.8 at 5.96 s | 8.10 s: 0 / 2.263, 2.262 / .172, .172 |
| capped | 16.5 | 16.5 at 3.77 s | 7.50 s: 0 / 2.298, 2.296 / .162, .162 |
| round | 33.0 | 33.0 at 6.69 s | 8.10 s: 0 / 2.263, 2.262 / .172, .172 |
| beside | 17.4 | 17.4 at 4.90 s | 7.80 s: 0 / 2.279, 2.278 / .170, .170 |
| low | 10.0 | 10.0 at 5.73 s | 7.80 s: 0 / 2.279, 2.278 / .170, .170 |
| orbit | 20.8 | 20.8 at 4.44 s | 7.80 s: 0 / 2.279, 2.278 / .170, .170 |

(The speed and turn pairs are sampled 1/96 s either side of the rejoin, so they differ by the film's own acceleration
over that span: no kink.) The peaks match their predictions exactly, because both are computed from the same
camera and the same metric. The real tests were the pictures.

- Right: the hull appears at the moved gate with no pop (capped at 2.65 s looks like the film at 4 s). Every rejoin
  is invisible in the clips. No path clips the ship (closest approach: .011 at the lip for round and .016 for the
  film; at least .32 for the side paths; the near plane never cuts).
- Wrong: I said the hull would be nearly black before 4 s. It is lit normally. I said the swarm would read as
  discrete embers through the glass because the swarm is cool early. It reads as orange gas with sparks, except
  during flashes.
- Wrong at the start: the first B keys put the lens straight beside the wide end of the bulb. The arms' broad plates
  hid the glass there, and the probes made me move every B path to the aft half, three-quarters behind.
- Half right: "long will look visibly closer at 6 and 7 s". It is at 6 s and barely at 7 s.

# Round 2: seeing the embers through the glass (predictions, before rendering)

Asked: from the side, can the eye follow single embers (their drift, the ring of ignition, strikes and rebounds),
and why does the populated part stop halfway along the engine? Paths `beside` and `orbit` stay as in round 1.

## Diagnosis so far (CPU, `diagnose.js`; the pictures follow)

- **What paints the glass.** The quartz pass (`fitted-surface.wgsl` `glass` → `surface.wgsl` bulb branch) marches
  `hotChamber` (`corona.wgsl`): 16 steps of procedural flame noise, density .077 + 2.9 flame^2 + 3.7 ember, with
  emission up to (2.8, .73, .09), plus soft kernels at the swarm's 16 light clusters. It is drawn *after* the
  resident ember sprites and alpha-blends over them with alpha = 1 - (1-F) * transmittance. The emission is scaled
  by `power`, which follows the drive and is held at 9 to 30% before 4.2 s on film time. The absorption is not
  scaled. The flame does not depend on where the embers are. It fills every chord of the bulb.
- **Along side rays** (500 to 950 rays per view through the visible glass, beside and orbit, at 1, 2 and 4 s),
  transmittance is .45 to .54 at the 10th percentile, .85 to .90 at the median and 1.0 at the 90th. The gas's own
  luma before `power` is .05 to .11 at the median and .55 to .72 at the 90th. So the gas does not black the embers
  out. It halves them in its dense folds and lays a moving orange texture of about the same scale over them.
- **Are the sprites drawn from outside?** Yes. With the hull gate at 0 s (round 1's side paths), the resident
  sprites pass the depth test against the cage. Their look blends from the chamber coal to the exterior point over
  0 to 2.7 s. Round 1 measured almost no difference between the two looks. Before my gates (on the film's own
  switches) a side view before 4 s drew no glass at all, so the question did not arise in the film.
- **Size.** At the bulb's middle an ember is 3.5 to 4.2 px in radius (exterior look) and 2.3 to 4.8 px (chamber
  coal) from beside at 1200 wide; 2.7 to 3.3 and 1.8 to 4.4 px from orbit. Double those at 2400. Size is not the
  problem.
- **Brightness and texture are the problem.** An ember's colour is the flame's colour. Most embers glow faintly
  between flashes, the flame noise has blobs of the same size, and it boils. A point does not stand out against
  a texture of points.
- **Where the swarm sits.** The stations are 1.743 +- .25, z -1.493 to -1.993, against glass from -1.354 to -2.127.
  On screen that is 65 to 68% of the visible glass length. 10 to 16% at the wide forward end and 17 to 25% at the
  narrow aft end hold no embers. The gas fills 100%. The stations follow a sine, so flies bunch at both ends of
  their range. The forward part of the glass is behind the broad plates of the arms' roots (round 1 pictures), and
  in front of the bulkhead ring at z -1.3 to -1.4. The owner's "back half only" is the empty forward sixth and the
  plates over it, seen from aft of the bulb where it is also foreshortened.

## Settings (all default to the film; table in `round2.js`)

| variant | path | settings | prediction |
|---|---|---|---|
| clear-small | beside | gas .4 | Transmittance median rises to about .95. The fire texture is 40% as bright. Flashing embers read, faint ones still sink into it. Small change at a glance. |
| clear-bold | beside | gas .15, local 1 | Gas only near lit clusters. The glass is mostly clear dark quartz with reflections, and embers read as points with the cage behind them. The fire returns locally when a ring flashes. |
| embers | orbit | size 1.6, gain 2.2, cue 1, strike 3 | Embers 4 to 7 px at 1200 from orbit, near ones about 1.5x larger than far ones. Near-side strikes read as bright marks on the glass. Against the full gas this helps flashes most. |
| fill | beside | station 1.74 +- .34 (z -1.40 to -2.08) | Embers reach within .05 of both glass ends, and the visible populated length rises from about 66% to 88%. It changes the swarm, so the rhythm changes (density per unit length drops by 26%), and so do the heat, light and opening later. The drive table on the page measures it. |
| best | beside | clear-bold + embers + fill | The clearest read of the pattern. Risk: with little gas the bulb looks empty between flashes. |
| best-film | beside | best, film timing, even spread | The flashes before 3 s should read as rings moving through a 3D cloud. |

Axial cost: the gas settings change nothing at 2 and 3.9 s, because no glass is drawn on the axis before 4 s. The
ember settings make the axial embers 1.6x larger and 2.2x brighter, and much larger near the lens (cue 1),
which is a visible change. The filled bulb also changes the axial view, as a different swarm.

Pixel check: with every setting at its default, the original path must still hash equal to `fitted-native.cjs`.

### Revision after the stills (before the clips)
The first stills (all settings at 1 to 7 s, the axial stills and the drive probes) changed two things.
1. The ember settings blew out the axial view: at 3.9 s the disc became one bright mass, because the depth cue
   makes embers next to the lens huge. Ember settings now apply only once the lens has left the throat
   (`instant >= gates().x`). On the film's path they change nothing before 4 s.
2. With the gas off, the 16 cluster kernels in `hotChamber` remain as a blown-out orange haze over the aft
   embers at 4 s. I added a `haze` setting (default 1) and set it to .5 in clear-bold and best.
Also seen: at 2 s the forward part of beside's window is black with the gas off. Those rays cross the empty forward
sixth of the bulb and end on the dark forward cap (z -1.354). At 4 s the filled bulb puts embers across the whole
window. Drive with the filled bulb (probe): light at 4 s .25 to .20 and at 10 s .51 to .42 on slow-small-even;
opening +.01 to +.03; heat within .03. On the film's even timing, opening is within .02 through 12 s. A final
would pin the drive as the embers study does.

### Score (round 2, stopped early)
Rendered: clips of clear-small and clear-bold; stills of every variant at 1 to 7 s; the axial stills; the drive
probes. Planned but not rendered as clips: embers, fill, best and best-film. best-orbit was the one extra job
allowed.
- Right: the gas, not the sprites, hides the embers. With the gas at 15% and local, the window's median falls from
  16 to 2 (8-bit), the ember peaks stay at 65 to 85, and embers read as separate points with depth. During the 4 s
  wave the clear-bold clip shows hundreds of points drifting, with the local gas flaring around the lit clusters.
- Right: the forward sixth of the bulb is empty. The filled bulb puts embers across the whole window at 4 s.
- Right: clear-small is a small change at a glance.
- Wrong: I said the gas settings would change nothing on the axis. True, but the first ember settings did change
  the axis badly (a blown-out disc at 3.9 s). Fixed by holding them off until the lens leaves the throat. That fix
  is not yet seen in a rendered axial still: the axial stills on the page are from the first pass.
- Wrong: I expected "no gas" to leave clean glass. The 16 cluster kernels stay as a blown-out haze at 4 s, hence
  the `haze` setting.
- Untested: strikes at 3x, and the depth cue in motion.

# Round 3: beside, opened and closer (predictions, before rendering)

**What sets the arms.** `fitted-mesh.wgsl` `swivel` turns each of the eight arms about its root at r .472, z -1.354,
by .79 * `Vessel.drive.x` radians. `drive.x` is the swarm's `opening` (`saturate(hinge)`), and the vertex light
transfer is blended at the same value. In the film (original swarm) the opening is about .02 at 2 s, .06 at 4 s and
.74 at 10 s. The drive table on the page gives the rim timing. The new setting `arms` = [opening, release start,
release end] (Lens row 14, read by the forked `mesh.wgsl`) holds the opening for the shot and blends back to the
swarm's own over the release (5.2 to 7.2 s). It never touches the swarm's drive. The three amounts are .2, .45 and
.75 (the last is about the film's own opening at 10 s, so it is still this ship).

**Framing, measured by casting rays through the baked mesh (`framing.js`, 96 x 42 rays).** "Glass" is the share of the
frame where a ray meets the bulb. "Uncovered" is the share of those where the glass is the first thing hit.

| view | glass in frame | uncovered glass | visible glass in frame | closest to ship |
|---|---|---|---|---|
| beside (round 1/2), arms as film | .71 at 0 s, .65 at 2.5 s | .31 | .22 | .47 |
| close, arms as film | .89 | .29 | .26 | .56 |
| close, arms .2 | .89 | .41 | .37 | .48 |
| close, arms .45 | .89 | .59 to .65 | .50 to .58 | .37 |
| close, arms .75 | .89 | .70 to .76 | .63 to .68 | .25 |

The close view sits in the widest gap. An azimuth sweep at r .78 puts the most visible glass at 157.5 to 202.5
degrees, and the gap straight to port (180 degrees, y = 0) clears best once the arms open. It is .95 from the axis
with a 30 degree lens, looking .2 forward along the bulb, and slides .2 across the gap in 5 s for parallax.
Getting closer while opening the arms runs into them: at r .62 to .72 the opened arms come within .01 to .06 of
the lens. So the camera stays at .95 and the lens does the zooming.

**Predictions.**
- Closed arms at the new framing are no better than round 2 (uncovered .29). The opening does the work: .2 is a
  modest change, .45 shows the inside through a wide window, .75 shows most of it but looks splayed.
- Rim spread (over half the swarm in the outer third of the radius) puts embers against the near glass. From the side
  that gives large, near, bright embers at the front of the volume and fewer in the middle. Depth reads better, and
  embers striking the glass are where the camera can see them. Risk: the near layer covers the far side.
- The filled bulb still makes sense with rim: rim spreads the swarm radially, the station law spreads it along the
  axis. The stills compare half-unfilled with open-half.
- The film timing with rim has ignition waves at about .8 s and 3.9 s: they should read as rings sweeping through
  the points.
- Is there a moment in the flight where the side view already works? The arms are about .43 to .74 open from 8 to
  10 s in the film. A side insert there needs no arms setting at all. The film's camera is far away by then, so an
  insert would be a cut.

### Score (round 3)
- Right: opening the arms does the work (uncovered glass .29 closed → .41 / .59 / .73). Bright ember pixels at
  1 s rise .030 → .044 → .053 → .059.
- Right: rim helps from the side (a near layer of large embers, a thin middle, the far side visible).
- Wrong: I expected the filled bulb to still help with rim. It changes little (.053 against .051 at 1 s, .026
  against .031 at 3.9 s), and the forward third stays dark either way.
- Right: the 0.8 s wave reads as a sweep through the points. The 3.9 s wave is thin on the film timing with rim.
- Pixel check: with every setting at its default (arms included), the fork still matches `fitted-native.cjs`
  at 2, 5.6 and 10.25 s.
