# Embers study: predictions (written before the variant renders)

Scored at the end, under **Score**.

## What the opening does today, in formulas

The swarm (`swarm.wgsl`) has two clocks that the eye mixes up:

1. **Each firefly's own clock** (`phase += dt*speed`, flash at 1, Nicky Case pull of `1+pull` per flashing
   neighbour). At `speed = .32` Hz each fly flashes every 3.1 s. This is the scattered flicker.
2. **The pilot** (`driver += dt*speed`) ignites the flies within r < .059 of the axis, and each ignited fly relays
   ignition *outward* to every neighbour within `radius` after
   `lag = 1 + ceil(96*(dr + .09|d|)*stretch*skew)` ticks (capped at 30). This is the wave.

The wave's speed is set by `stretch`, not by `speed`. With `stretch = min(1.65, .8/speed) = 1.65`, a front costs
`1.09*stretch` s per unit of radius plus about 1.5 ticks per hop (about .6 R of radius), so
**v ≈ 1/(1.09 S + .016/(.6 R))**: 0.49 units/s for the film. The populated chamber is r ≈ .04 to .34 (median .11), so
the front crosses in about **0.5 s**, about 3.7 glow time constants (`hot` decays as `exp(-(6+3 vol) t)`, τ ≈ .13 s).
That reads as a pop, not as something that travels. Lowering `speed` alone does not change it: stretch stays 1.65 until
`speed > .485`. A slower stretch overflows the 30-tick cap at R = .11 once S > 2.1, so the fork widens the inbox ring to
128 ticks and takes the stretch and cap from the host.

The pilot's first fire is at film time `(1-.28)/speed - 140/96` = **0.79 s**, the next at **3.92 s**. Before 0.79 s
the only light is unsynchronised clock flashes from 170 to 280 flies. That is the dark first second.

**Census of the film's live swarm** (`studies.cjs census`, real GPU positions; mean neighbours / outward neighbours /
share of the outer half reached from the axis by outward hops):

| R | t = 1 s (285 flies) | t = 2 s (402) | t = 4 s (628) |
|---|---|---|---|
| .040 | 2.3 / 0.9 / 1% | 4.7 / 1.8 / 0% | 5.1 / 2.0 / 9% |
| .050 | 3.9 / 1.6 / 6% | 7.8 / 3.2 / 25% | 8.6 / 3.5 / 25% |
| .060 | 5.9 / 2.5 / 17% | 11.4 / 4.8 / 49% | 13.3 / 5.6 / 49% |
| .075 (interp.) | 9.7 / 4.2 / 40% | 18 / 7.8 / 66% | 22 / 9.7 / 72% |
| .110 (film) | 22.7 / 10.3 / 90% | 41 / 18.6 / 94% | 52 / 23.7 / 99% |
| .150 | 42 / 19.6 / 100% | 76 / 35.6 / 100% | 98 / 45.6 / 100% |

The outward relay percolates (half the outer chamber lit) at about **R = .06, about 5 outward neighbours**. At R = .04
the front dies by r ≈ .17. Before 1 s, everything below R ≈ .08 is broken because the swarm is still small.

## Timing variants: what each will show

Front speed from the formula above; crossing = r .06 to .30; band = front speed × glow time constant.

| Variant | Clock | R | Front, crossing | First pilot | Prediction |
|---|---|---|---|---|---|
| original | .32 Hz | .110 | .49 u/s, 0.5 s | 0.79, 3.92 s | Two pops, everything lit at once. Kymograph: two near-vertical bars. |
| slow-small | .16 Hz | .075 | .145 u/s, 1.65 s | 3.04 s (one wave) | Flicker until 3 s, then one wave that crosses visibly, reaching ~70% of the outer half and landing at ~4.7 s. Slope in the strip 3.4× shallower. |
| crackle | .20 Hz | .050 | .17 u/s (where alive) | 2.14 s | Fingers that stall: ~25% of the outer half lights; the strip shows a wedge that fades before the wall. |
| slow-wave | .20 Hz | .110 | .147 u/s, 1.6 s | 2.14 s | Full rings rolling to the wall, the clearest travelling wave; lands at ~3.8 s. |
| stepped | .20 Hz | .075 | ~.16 u/s in 8 Hz steps | 2.14 s | Concentric shells that jump every 1/8 s; staircase in the strip. |
| beat | .25 Hz, pull .045 | .080 | .17 u/s, 1.4 s | cues 1.35, 2.75 s | Flicker, a partial wave at 1.35 s (small swarm, ~45% of outer half), then the full one landing at ~4.15 s. |
| fizz | .50 Hz | .060 | .65 u/s, 0.37 s | 0.0, 2.0, 4.0 s | Busy, frequent, broken pops; the opposite of the ask, kept to span the space. |
| swell | .14 Hz | .150 | .15 u/s, 1.6 s | 3.69 s | Flicker, then one smooth wave with no gaps; lands after the camera leaves (~5.3 s). |

**Drive later in the flight.** Clock flashes charge the pressure (`charge += .00016 * flashes * clamp(.8/speed,1,1.5)`),
so pressure scales roughly with the flash rate, which is proportional to `speed`. Prediction for pressure at 7 s and
10 s relative to the original: slow-small about −45%, crackle/slow-wave/stepped about −35%, beat about −20%, swell
about −50%, fizz about +40%. Opening follows pressure through `smoothstep(.09,.75,p)`, so it moves by as much or more.
At 13 s the main drive (`power`) begins and heat is within 0.05 of the original in all variants. Glow linger raises
`light` and therefore heat by less than 0.03 in the opening. **Keeping the launch:** the fork can pin the drive
(pressure, light, charge, hinge) to the original's recorded trace from a chosen time with a ramp. Pinned from 4.5 s,
heat, opening and pressure at 7, 10 and 13 s will match the original to the bit.

## Ember looks: what each will show

All looks are drawn in units of a look radius of 1.4 to 2.3 times the film's world size, capped at 7 to 13 px per
520 lines (the dot: 1.55 to 4.8 px). Below about four pixels each look's detail fades to its mean, so the far
embers become dots by design and do not shimmer.

- **char-flake**: reads as a flat, foreshortening plate with a lit edge at 8 to 13 px; the rim goes thin and bright
  when edge-on, about once per second per flake. Outside it is a 2 to 4 px glint. Risk: the dark face is invisible on
  additive blending, so it reads as a ring.
- **spitter**: the most motion-legible look. Chamber streaks 3 to 10 px; exterior streaks 10 to 25 px at 10.25 s.
  Daughters are visible on the clock flash and wave ignitions.
- **filament**: a curled hair of light about 4 radii long; the burn point is the brightest part. Risk: lines thinner than
  one pixel crawl; the 0.55 px floor should prevent it.
- **droplet**: a bead with 4 to 6 visible plates at 8+ px; cracks visibly widen on a wave. Outside it falls back to a
  bright disc.
- **smoky**: a lit haze about 6 radii wide around a small core. Most visible on flashes; risk of mush when many overlap
  near the axis.

## Score

Measured with the probe (`numbers.json` on the page) and by looking at the sheets and clips.

**Pilot timing: 8 of 8 right** to within one tick (0.80/3.93, 3.05, 2.15, 3.69, −0.01/1.99/3.99 s).

**Front speed: right in ratio, wrong in absolute value.** The fitted crest speed is 0.63 to 0.70 units/s for the
film (predicted 0.49), 0.218 for slow-small (0.145), 0.227 for slow-wave (0.147), 0.16 for stepped (0.16), 0.28 for
swell (0.15), 0.22 for beat (0.19). The formula assumes one radial path. The real front takes the earliest of many
paths, and the relay bias makes some directions 22% faster, so it is 15 to 85% fast, worst at large R. The slowing
ratio, the quantity that mattered, came out at 2.9 to 3.1 for the slow variants (predicted 3.3). Landing times: slow-small
4.79 s (predicted 4.7), slow-wave 3.82 (3.8), swell 5.22 (5.3), stepped 4.6 (3.6, wrong: the quantum costs more than
half a step per hop at the wall, where hops are long).

**Percolation: partly right.** Crackle's front visibly thins and breaks, but a faint front still reaches the wall
in the strip. The census counted only flies present at one instant; flies circulate into the gaps during the 2 s the
front takes.

**Beat, round 1: wrong.** I did not predict that the second cue would find the first wave's flies still in the relay
refractory (`.54/speed` = 2.16 s against cues 1.4 s apart), so the big wave came out smaller than the first. Round 2
moved the cues to 0.85 and 2.7 s at 0.30 Hz (refractory 1.8 s); the big wave then landed at about 4.0 to 4.4 s.

**Drive at 7 s (pressure, measured against predicted):** slow-small −48% (−45%), stepped −41% (−35%), slow-wave −25%
(−35%), crackle −52% (−35%), swell −13% (−50%), fizz +19% (+40%), beat round 2 +16% (−20%; its higher pull and
two cued waves add flashes). Signs right 6 of 7, magnitudes within 10 points 3 of 7. **Heat at 13 s within 0.05: right**
(largest 0.039). **Opening moves more than pressure: right** (−0.17 to −0.27 at 7 s; −0.19 to −0.42 at 10 s).
**Pinning: right.** The pick pinned from 4.5 s over a 1 s ramp is bit-identical to the original in heat, opening,
pressure, light and hinge at every tick from 5.5 s.

**Looks.**
- char-flake: the predicted risk happened in round 1, when the flakes read as cut-paper outlines. Round 2 burns only
  segments of the rim and adds hot spots, and they read as flakes. They are still too many and too similar near the
  axis.
- spitter: right, it is the most motion-legible. I did not predict the best part: in the chamber, every spark points
  along its own circulation, so the swarm's vortex becomes visible.
- filament: right, the burn point is the brightest part. The thread survives in lossless frames but is mostly lost
  in the CRF 42 clips.
- droplet: plates right; the exterior falls back to bright discs, as predicted, and they read slightly like lens
  bokeh.
- smoky: the predicted mush near the axis happened. Away from the axis the wisps read.

## Round 2: where the flies sit (written before its renders)

The owner: "too many in the middle of the cluster and not enough at the edge so it sort of accelerates in the middle.
We should have more firefly on the edge and less in the middle."

**Why the middle runs fast.** A fly's radius is proportional to `depth = u^1.45`, so the density over the disc goes as
r^-1.31. A model of `inject` and `locate` (628 flies, the film's 4 s) reproduces the real census (median r .104 against
.11) and gives: half the swarm inside a third of the radius, 86 neighbours within the film's radius there against 8.8
in the outer third. Each neighbour's flash multiplies a clock's phase by `1+pull` outside the first 15% of its cycle, so
a clock with n neighbours runs `1/(.15 + ln((1+k)/(1+.15k))/k)` times faster, k = n × pull. That is 1.67× at the axis and
1.08× at the glass: **the middle's clocks run 55% faster than the edge's**. This is inherited from the firefly model
(more neighbours, more pulls); the spawn law made it radial.

**The fix.** `depth = u^(1/edge)` gives density r^(edge-2). `edge` 2 is even over the disc; 3 crowds the glass. A
sparse axis starves the pilot (its core, r < .059, would hold 6 flies at edge 3), so `pilot` widens the core.

Predictions at film timing, t = 4 s, R = .110 (model; real census within 15%):

| spread | edge, pilot | median r | share in inner / outer third | neighbours inner / outer | clocks inner / outer | pilot flies |
|---|---|---|---|---|---|---|
| film | .69, .059 | .104 | 50% / 18% | 86 / 8.8 | 1.67 / 1.08 | 211 |
| soft | 1.3, .059 | .163 | 26% / 32% | 44 / 13 | 1.38 / 1.12 | 75 |
| even | 2, .09 | .194 | 12% / 45% | 26 / 17 | 1.23 / 1.16 | 60 |
| rim | 3, .12 | .216 | 5% / 58% | 16 / 20 | 1.15 / 1.18 | 60 |

1. **Identity.** With `edge` and `pilot` unset, pixels equal `fitted-native.cjs` at 2, 5.6 and 10.25 s.
2. **Glow moves out.** Share of chamber glow inside r < .1125 (probe rings 0 to 4), averaged over 0 to 5 s: film about
   60%, soft 30%, even 14%, rim 6%.
3. **Front speed is unchanged** (set by the relay stretch): within 15% of the same timing's value on the film law.
4. **Reach.** At small radii an even swarm carries the wave further, because the glass has more neighbours: slow-small
   reaches 45% of the outer third on the film law, about 64% when even, 59% on rim. beat's first wave (0.85 s, 268 flies)
   stays partial at about 50%.
5. **Glass strikes rise.** Flies deeper than .68 lunge to the glass on each flash: 23% of the swarm on the film law, 54%
   even, 68% rim. Expect 2.3× and 3× as many glass afterimages. This may read as busy glass.
6. **Drive falls.** Fewer pulls means fewer flashes: population-mean clock multiplier 1.45 (film) to 1.18 (even, rim),
   so pressure at 7 s falls about 15 to 20% unpinned. A final needs the pin, as before.
7. **Exterior.** Throat radius is `.018 + .047 depth`; mean depth rises from .41 to .67 (even) and .75 (rim), so the
   stream leaves the nozzle about 30 to 40% wider. The far trail (set by `spread`, not depth) is unchanged.

## Round 3: merging the spitter, the droplet and the smoky coal (written before its renders)

The owner: "also on ember look, i like spitter, droplet and smoky. Can we merge all 3 of these". Output:
`~/git/loft/out/serenity-studies/ember-merge/`, on the slow-wave timing like round 1's looks.

**What each one has that the others lack.** The spitter is the only look whose size is set by motion in pixels
(`speed × .045 s`, 1.8 to 7 radii), so it is the only one that survives below four pixels: the exterior trail is
all small coals. The droplet is the only one with a surface (plates and seams, 8+ px). The smoky coal is the only
one with a volume around the coal, which lights up on a flash. They live at different scales: the bead inside about
.8 r, the smear out to 7 r, the smoke out to 3 to 6 r. So they can be stacked without competing for the same pixels.

**A rule shared by all merges (mine).** Below four pixels crust and smoke fade to their means, as before, but the
merges keep the spitter's smear rather than falling back to a round dot. The exterior trail is therefore spitter-like
in every merge, and the merges differ mainly in the chamber.

**The merges.** Inherited: the life-cycle, layered and population ideas from the brief. Mine: the comet layout (the
smear ends in the smoke, so smoke is a wake, not a halo, which avoids round 1's mush), the shrinking bead that
becomes the spitter's head on a flash, and the size rule above.

- **comet** (6, layered): every coal has a crusted bead head (.8 r), the molten smear behind it, then a smoke ribbon
  about twice the smear's length, lit from the head. At 3.9 s in the 3x crop: round heads 8 to 14 px across with 2 to 4
  dark plates, smears 4 to 25 px, dim orange wakes. It reads as meteors moving with the vortex. Outside (10.25,
  13.1 s): spitter streaks with a slightly brighter head and a faint wake; at least as readable as the spitter.
- **lifecycle** (7): between flashes a sealed bead in thickening smoke; within .2 s of a flash or strike it shrinks
  to half size, stretches into a white streak and throws daughters; by about .6 s it is a bead again. On slow-wave
  about 15 to 25% of the coals are spitting at any instant during a wave. In the clip a ring of sparks rolls out through
  a field of smoking beads. Outside: streaks (size rule), equal to the spitter.
- **mixed** (8, population): a third each by identity, decorrelated from size. Smoke covers a third of the area it
  did in smoky, so no mush. Outside: nearly all spitters by the size rule, plus the few coals big enough to keep a
  bead or smoke near the nozzle.

**Cost.** The looks' quads reach 9 radii of a 1.7x larger radius plus the streak: about 10x the quad area of look 0,
and 3 to 5x its arithmetic per fragment (a 7-site Voronoi inside the bead, three noise taps inside the smoke).
Look 0's sprite pass is a small part of a frame, so per-frame wall time should rise by under 10% at 3.9 s (contended,
rough). Comet is the most expensive (all parts on every coal), mixed the cheapest.

**Checks.** Look 0 equals `fitted-native.cjs` at 2, 5.6 and 10.25 s. No crawl: every noise and daughter key is fixed
per coal or per event.

### Round 3 score

- **Identity: right.** Look 0 equals `fitted-native.cjs` at 2, 5.6 and 10.25 s (decoded RGBA hashes equal).
- **Size rule: right.** At 10.25 s all three merges show the spitter's streaks and daughters in the trail; comet's and
  lifecycle's heads are a little brighter than the spitter's. At 13.1 s the sparks in the plume match the spitter's.
  The flip side, which I predicted: outside the ship the three merges look alike. They differ only in the chamber.
- **comet: wrong at first, right after one fix.** With the spitter's 1.8 r minimum tail and a .8 r bead, slow chamber
  coals were all head and the streak was hidden. Smear minimum 3.5 r and a .6 r bead fixed it. Now every coal is a
  comet and together they trace the vortex, which I did not predict. The predicted mush happened anyway: the wakes pile
  up into a warm haze on the axis. Thinner smoke reduced it but did not remove it.
- **lifecycle: half right.** Sealed beads with spits riding the wave, as predicted. But the first spit (a .5 r bead
  over a 3.5 r tail) read as a round yellow blob. The second pass (.35 r bead, 5 r smear, .35 s spit) reads as white
  streaks. At 3.9 s the crop catches few spits; the wave shows in the clip, around 3 s.
- **mixed: right.** A third of each, and no mush. The droplets dominate the crop because they are the largest and
  brightest of the three.
- **Flicker:** 99th-percentile one-frame spikes in |ΔF| over the chamber: comet 5.3, lifecycle 6.1, mixed 5.4,
  against round 1's droplet 6.6, dot 5.0 and spitter 4.3. No popping beyond the references.
- **Cost: right that it is small, unmeasured in detail.** Contended wall time per 1200x520 frame at ten matched times
  between 0.5 and 4.5 s: look 0 924 ms (median), comet 893, lifecycle 901, mixed 941, spitter 1124. The sprite pass is
  below the noise of a contended whole-frame render (process start, preroll and every pass). The analytic estimate of
  about 10x look 0's quad area stands (comet 12 radii of reach, 1.3x the others); it needs a clean `--zero-contention`
  profile to put a number on it.

## Round 4: comet and lifecycle on the even spread (written before its renders)

The owner: "I think even is good and comet and lifecycle are both close and need some tuning. 1 we need to see those
with EVEN applied". Output: `~/git/loft/out/serenity-studies/ember-even/`.

**Step 1, unchanged looks on even.** By round 2's model the inner third of the disc holds 12% of the swarm on even
against 50% on the film law. So:
- comet: the warm haze on the axis mostly goes, because about a quarter as many wakes overlap there. The comets fill
  the disc evenly and still trace the swirl. The crust stays as small as before (.6 r).
- lifecycle: the wave becomes a full ring of spits rolling out to the glass, not a bright core. In any one frame it
  still reads mostly as droplets, because a coal spits for about .35 s of a 5 s clock cycle (7%). On slow-small (0.16
  Hz, front .15 units/s) spits are rarer still, about 4% of the time per coal, so even more droplets.
- glass: deep flies lunge to the glass on each flash, 23% of the swarm on the film law against 54% on even, so about
  2.3x as many strikes. Every strike spits daughters and bursts the bead's cracks in both looks. Risk: a busy, sparkling
  rim on slow-wave; on slow-small, fewer flashes means fewer strikes.

**Step 1, seen.** The axis haze is gone, as predicted. Comet fills the disc and traces the swirl, but its heads still
read as small rings, not crust. Lifecycle shows a ring of spits during the wave and droplets otherwise; slow-small
has fewer spits. The rim is not busy on either timing: strikes add a few sparks at the glass, not a sparkle band.
So the tuning targets the looks, not the strikes.

**Step 2, the tuned looks (looks 9-12, on both timings with even).**
- comet-a (small): head .8 r (was .6) with plates at .6 brightness and cracks .04 wider; wake shorter (.45 L), narrower
  (.8 r) and thinner (.3). Prediction: the crust reads as a dark face with lit seams in the 3x crop at 5+ px; the
  smoke shrinks to a short glow behind the tail.
- comet-b (bold): head 1.05 r, plates at .2 (nearly black between molten seams), cracks .07 wider; the wake becomes
  one thin curling strand. Prediction: unmistakably a crusted rock with a molten tail and a wisp. The smear starts
  under a big head, so the tail looks shorter by about a radius.
- lifecycle-a (small): spit time constant .8 s (was .35), and any coal above heat .55 streaks. Prediction: spitting
  coals in any frame go from about 7% to 20-30% of the swarm during the wave on slow-wave, fewer on slow-small.
- lifecycle-b (bold): a coal spits whenever it is warm (heat .25-.55) and throws daughters every .7 s while hot.
  Prediction: most visible coals are streaks most of the time and beads are the cold minority, the opposite of round 3.
  Risk: it becomes the spitter with a few droplets, and the daughters get busy.
- Earlier looks: refactoring `bead` and `daughters` into general versions keeps the arithmetic. A fresh render of
  comet-even at 3.9 s should equal the step 1 frame to the pixel.

### Round 4 score

- **Even removes the axis haze: right.** Comet fills the disc and still traces the swirl.
- **Rim: the risk did not happen.** With about 2.3x the strikes, the glass shows a few more sparks, not a busy band,
  on both timings.
- **comet-a: right.** The .8 r head with darker plates reads as crust with lit seams in the 3x crop. The wake is a
  short glow behind the tail.
- **comet-b: half right.** The 1.05 r head is clearly a crusted rock. The curling strand is too faint at 1.6x gain;
  4x and a wider strand (comet-b-ss only) help, but it is still subtle in the 3x crop.
- **lifecycle-a: right in direction.** Visibly more streaks during the wave; still a mix of beads and sparks.
- **lifecycle-b: right, including the risk.** Mostly streaks, beads the cold minority. At the wave's peak on slow-wave
  it is a spark storm.
- **Slow-small:** the chamber is nearly empty until about 3.5 s, then the wave fills it. Every look shows less of
  itself before that.
- **Reproducing the committed looks: wrong.** Byte-identical functions are not enough. Adding looks 9-12 to the same
  shader module changes how the existing looks compile: comet and lifecycle move by 1/255 on 1 and 2 pixels at 3.9 s.
  The committed source still reproduces its own frames exactly (re-rendered: identical hash). Look 0 is not in
  `looks.wgsl` and still matches the original exactly.
### Round 2 score

| # | Prediction | Result |
|---|---|---|
| 1 | Identity with `edge` and `pilot` unset | **Held.** RGBA hashes equal at 2, 5.6 and 10.25 s. |
| 2 | Glow inside r < .1125: 60 / 30 / 14 / 6% | **Held.** 56 / 31 / 16 / 7% (film, soft, even, rim). Glow beyond r .225: 19 / 33 / 43 / 53%. |
| 3 | Front speed within 15% | **Half.** The 3.93 s wave: .70, .65, .70, .64 u/s. The 0.8 s wave is slower when the axis is sparse: .63 (film), .47 (even), .52 (rim), because 285 flies leave few short hops near a wider pilot core. |
| 4 | Reach at small radii improves | **Held by the probe's coarse measure** (all waves reach the outermost ring, r .43); the outer-third share was not measured on the rendered runs. |
| 5 | Glass strikes rise 2.3× and 3× | **Seen, not counted.** `rim` crowds the glass with afterimages on the side the swarm leans to, and its hub is visibly empty. |
| 6 | Pressure at 7 s falls 15 to 20% | **A little less.** .346 (film) to .319 (soft), .304 (even), .303 (rim): −8, −12, −12%. |
| 7 | Stream leaves the nozzle 30 to 40% wider | **Not checked.** No exterior frames were rendered this round. |

Real census at 4 s, R .110 (rim): 5% of flies in the inner third, 58% in the outer; 14.3 and 19.8 neighbours
(model: 5%, 58%, 16 and 20).

What the pictures show: at 4.0 s the film's wave is a white knot on the axis; `even` and `rim` make it a ring of
separate coals that fills the disc by 4.25 s. `rim` leaves the hub dark.

## Round 5: smolder (written before its renders)

The owner: "These all look a little too 'basketbally' tbh and we need to explore a little more 'smolder'. Like a random
FBM ember growth and stuff like that, better noise for the surface of each particle".

**What made the basketball (my own shader, `bead`).** Seams are where F2-F1 of a 7-site Voronoi diagram on the
sphere falls under `open`. Spherical Voronoi borders are great-circle arcs, so the seams are long, smooth,
constant-width curves that close into 4 to 6 visible panels. The outline `saturate(.5+rp*(1-|q|))` is an exact disc.
Every plate has the same brightness (limb shading `.16+.22 n.z` only), and the whole ball spins rigidly at .7 rad/s.

**The new toolkit (inherited: simplex noise, FBM, domain warping; mine: how they are used).** 3D simplex noise, FBM
with octaves turned by an irrational rotation (no lattice axes), domain-warped, band-limited per octave by the
ember's radius in pixels (an octave fades as its wavelength falls from 4 px to 2 px). The field lives on a sphere
fitted to a noisy outline and tumbles with it, so the pattern turns instead of sliding. Seeded by id. It evolves
over the ember's life (warp offsets drift at .04 to .09 per second of life). Below four pixels the face goes to its
mean and the spitter's smear shows, as before.

**Predictions** (slow-small + even, 3x crops at 3.9 and 4.4 s, close-ups at 2400x1040, where embers are 2x larger):
- burn-front: patchy glowing islands with thin bright edges, dark gaps between. Cold embers show 1 to 3 seed spots.
  At the wave (4.4 s) most of each face is alight. No closed curves; no two embers alike.
- veined-char: dark lumps with a net of thin red lines, flaring white-yellow for about half a second when the wave
  passes. Risk: at 6 to 10 px radius the veins are only 1 to 2 octaves, so it may read as a red blotch.
- ash-crust: grey-pink lumps with orange showing through ragged holes. They burst orange at the wave and grey over
  within a second and a half. The look most unlike the others.
- lump: obviously irregular silhouettes (radius varies about 40%), tumbling, bright where thin. The outline does
  most of the work; at under 6 px it reads as an irregular blob.
- smolder-comet: burn-front heads with comet-a's tails. The smear behind reads as before.
- Noise cost: about 8 to 10 simplex evaluations per covered pixel; the sprite pass costs perhaps 2x comet-a's.
  Still below the noise of a contended frame time.
- No shimmer: every octave is band-limited and every drift is slow. The clips should show slow creeping change, not
  crawling.

### Round 5 score (stopped early at the owner's request: two clips rendered)

Rendered: close-ups of all five looks at 4.4 s, 2400x1040, before and after one retune. Clips (0-5 s) and stills of
smolder-comet and ash-crust only. Not rendered: clips and 1200-wide stills of burn-front, veined-char and lump (their
first-pass stills predate the retune and are not shown), the comet-a close-up, and a look-0 match run. That last one
is not needed: look 0 does not read `looks.wgsl`, and the film sources are unchanged since the last passing match
(983a5859), so its frames have the same cache key and the same pixels.

- **Noise scale: wrong in the first pass.** Base frequencies of 1.3 to 1.7 cycles per radius with octaves kept down
  to 2 px read as sandpaper grain, not smolder. Halving the frequencies, using three octaves and stopping at 3 px gave
  islands and fronts. That retune is what made the looks work.
- **burn-front: right after the retune.** Irregular char lumps with ragged glowing fronts, every one different.
- **veined-char: the predicted risk happened.** At 8 to 16 px the ridged veins are one or two octaves and read as
  glittery specks, not veins. It is the weakest look.
- **ash-crust: right.** Pale grey ash patches over orange; the most different look.
- **lump: first pass wrong, then right.** Outline noise at 1.1 and 2.6 cycles made 5 to 7 even lobes: maple leaves.
  At .75 and 1.6 cycles they are soft, irregular molten blobs with bright thin edges.
- **smolder-comet: right.** Burn-front heads with comet-a's tails.
- Shimmer and cost: judged only on the two clips; not measured.
