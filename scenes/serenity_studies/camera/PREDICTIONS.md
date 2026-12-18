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
