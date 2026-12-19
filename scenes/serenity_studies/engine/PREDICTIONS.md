# Engine study: predictions (written before the first render)

Units are the scene's. Stations t run aft (world z = -t). Pixels are at 1200 x 520 (double them for the 2400 film).
Screen scale near the engine, from the film's lens: 654 px/unit at 5 s, 299 at 6 s, 170 at 7 s, 160 at 10.25 s;
466 in the `side` view, 407 in `three-quarter`, 2176 at the neck in `vent-close`, 727 in `vent-wide`.

## Which neck

The owner's "little ringed neck around the engine" is, I predict, the **fluted torch collar between the bulb and the
nozzle** (reading A, t 2.10 to 2.21, r .150 to .112, 24 flutes and two bands): it is small, it is ringed, it is the
dark ring in the close-up (`proofs/Nozzle`), and "a narrower chokepoint" only makes sense where the bulb empties into
the nozzle. The alternative (reading B) is the coupling ring at the hull end (bands r .46 to .50, t 1.22 to 1.36). It
is not little (r .49, the widest part of the engine) and the glass is already widest right against it, so pulling
it in turns the whole engine into a bulb on a stalk and moves the eight hinges. Both are rendered.

## Shapes (one offset field D(t) for mesh, swarm, glass, gas, bore and light; see shape.js)

| shape | neck | swell (dr at t) | glass volume | widest / neck | hinge r |
|---|---|---|---|---|---|
| today | collar r .150, glass end .143 | 0 | 0 | .433 / .150 = 2.9 | .472 |
| throat-modest | collar .135, glass end .129 | +.033 (9.8%) at t 1.77 | +7.9% | 3.2 | .472 |
| throat-bold | collar .117, glass end .112 | +.070 (21.6%) at t 1.79 | +17.2% | 3.7 | .472 |
| hull-modest | ring .448, glass root .390 | +.037 (9.9%) at t 1.66 | +6.3% | .429 / .448 = 0.96 | .429 |
| hull-bold | ring .396, glass root .338 | +.081 (21.8%) at t 1.66 | +15.3% | .464 / .396 = 1.17 | .377 |
| onion (mine) | collar .125, glass end .119 | +.057 (19.6%) at t 1.87 | +10.6% | 3.5 | .472 |

On screen: the modest neck moves the collar's silhouette 5.5 px per side at 6 s, 2.7 px at 7 s and 2.4 px at 10.25 s:
**readable at 6 s, at the edge of reading later**. The bold neck moves it 12 px at 6 s and 6 px at 7 and 10.25 s, the
bold swell 21 px per side at 6 s and 12 px at 7 s. In the `side` view (466 px/unit) the modest pair moves 7 and 15 px,
the bold 15 and 33 px. So: modest is a "tad", the owner's word; bold is the one that reads as a different engine.

Throat shapes keep the hull end, the hinges and the arms' roots exactly (D = 0 for t < 1.354), so the hull, the
coupling and the opening of the arms are unchanged; the hull shapes move the hinges in by .043 / .095 and should
read as a bigger change than their numbers (the whole cage gets narrower at the root).

**Arms.** Every surface outside the glass shifts with it, so closed arms keep today's clearance of .006 over the
glass everywhere (the innermost arm skin is at R + .006). Swinging them about the moved hinge circle never brings any
arm point closer than that for openings 0 to 1 (checked every .05 of opening and .005 of station). Prediction: no
arm passes through the glass in any view; the closed `side-closed` view shows the arms hugging the new outline.

**Swarm and glass.** The swarm's wall, the gas's chord, the glass normal, the radiance tables and the strike marks all
add D: embers stay inside the new glass (no ember outside the outline at 5, 6, 7 s). Throat shapes push the
embers' outer shell out by up to the swell (embers circulate t 1.49 to 1.99, exactly where the swell is): the swarm
reads fuller and the gap between swarm and glass stays the same.

**The film's cameras.** Before 4 s the throat view is the painted bore and the embers, not the mesh: the shape shows
only as embers sitting wider (up to 20%) in the outer rings. The pullback (5 to 7 s) and 10.25 s show the outline.
The lens passes the lip at r < .08, inside even the bold neck's bore (r .076 at the face is unchanged), so it still
works. Today's frames through the engine graph equal the baseline's at 2, 5.6 and 10.25 s (decoded RGBA hash).

## Tubes

Births: 116/s at the start (x 1.12 with light), falling by 85% once the drive's pressure passes .32 (after ~5 s).
With a feed time of .6 to .7 s, about 75 embers are in their tubes' streams at once early on, ~12 of them still in
the straight jet phase near a mouth.

| tubes | count | pipe r | px across (side / 6 s / 7 s / 10.25 s) | embers per mouth (jet phase) | births per mouth per s |
|---|---|---|---|---|---|
| few-thick | 4 | .016 | 15 / 9.6 / 5.4 / 5.1 | ~3 | ~30 |
| many-fine | 16 | .0065 | 6 / 3.9 / 2.2 / 2.1 | <1 | ~7 |
| ring | 24 nozzles on a r .24 ring | .011 ring, .005 nozzles | 10 / 6.6 / 3.7 / 3.5 (ring) | <1 | ~5 |

- **few-thick** reads at film size and gives four visible jets of embers from the far plate in the throat view
  (1 to 3.9 s): the opening's even swirl becomes four plumes that curl into the orbit. My predicted pick.
- **many-fine** reads only in the `side` view; at 7 s the capillaries are 2 px and the embers come from everywhere,
  so it will look much like today.
- **ring** reads as a glowing ring of 24 dots at the base; the feed is smooth in azimuth.
- The swarm's pattern after ~1.5 s is unchanged in kind: tubes only move where an ember spends its first .7 s. The
  drive is pinned to the original trace from 4.5 s (baseline `drive=rejoin`), so the launch, the arms' opening and
  the heat after 5.5 s are the film's whatever the tubes do. Before 4.5 s the ignition waves can differ slightly
  (the embers feeding in are in new places when they flash).

## Vent

A radial chimney (r .019, out to r ~.18 to .205 depending on the neck) on the neck at the slot axis facing port. It
opens at 9.3 s for .45 s (the drive's valve opens at 8.9 s: the neck is choking and the vent relieves it). About 5%
of the embers that are in the neck (t > 1.95) during that window leave by it: I expect **10 to 25 embers**, rising out
of the chimney over .26 s and drifting .1 to 1.4 units at .18 to .55 units/s with drag, fading over 1.6 to 3.4 s.
In `vent-close` the chimney is ~80 px across and an ember travels 200 to 1000 px; in `vent-wide` ~28 px and 70 to
600 px. They light the nearby metal through the swarm's spill term (escaped embers' flux), weakly.

What could break: an open arm crossing the chimney in the frame; embers drawn from the neck being too few at 9.3 s
(then the puff is 3 or 4 embers); the vented embers popping in mid-air if the depth test hides them in the chimney.

## Changes after the first renders (before scoring)

- The coordinator passed on a second request: the tubes should be the ends of the ship's copper lines with sight
  glasses. The tubes now continue the coupling's copper return lines (README: which line feeds which tube), with a
  sight-glass span (an open gap between two collars), and embers run along them from the base plate before leaving
  the mouth. The tube renders use throat-bold, not onion.
- The vent at 9.3 s was lost in the nozzle's own stream (from 8.9 s); it now opens at 7.7 s.

## Score

- **Neck reading, shapes**: as predicted. Throat shapes read at 6 s; throat-bold also at 7 and 10.25 s; modest is a
  "tad". Hull shapes read less than their numbers suggested from the film's cameras, the opposite of my guess
  ("read as a bigger change than their numbers"): the arms hide the hull end. Wrong.
- **Arms**: no arm through the glass in any view; closed arms hug the new outline. Right.
- **Embers inside the glass**: no ember outside the outline at 5, 6, 7 s in any shape. Right.
- **Opening camera**: unchanged picture apart from the embers; the lens still clears the lip. Right.
- **Today unchanged**: equal pixels at 2, 5.6, 10.25 s, and equal tables. Right.
- **Tubes**: from the throat, the four mouths read as glowing rings with embers streaming out (right); from outside
  at 6 s and later the tubes are lost behind the glowing gas even at 15 px across (wrong: I predicted few-thick
  reads at 5 to 10 px; it reads only with the glass cleared, in `tubes-close` / `side-clear`).
- **Vent**: about 10 embers in the puff at 8.0 to 8.6 s in `vent-close` (inside my 10 to 25). Right. `vent-wide`
  shows it poorly (not predicted).
- Not scored: the tubes sheet and the 0 to 6 s clips were still queued behind the machine's disk gate (free disk
  under 20 GB) when I stopped.

# Round 2: the waist at the coupling ring, outside feed pipes, the ring leak (written before rendering)

The owner settled it: the neck is the coupling ring between the body and the bulb (round 1's marker 5); the
"tubules" are copper pipes on the outside of the hull with glass windows; the vent is that ring leaking a few
fireflies. Round 1's throat shapes, inner tubes and chimney are history.

**Waist.** The pull now covers the whole coupling (t 1.00 to 1.40) instead of t 1.20 to 1.40: the ring's bands, its
32 ribs, the copper return lines and the drum inside all come in together, the ribs tapering from the body drum
(r .544, unchanged) into the ring, and the hinges come in with it.

| shape | ring bands r | glass root r | hinge r | bulb widest | step body to ring |
|---|---|---|---|---|---|
| today | .491 | .433 | .472 | .433 at t 1.354 | .053 |
| waist-modest | .435 | .377 | .416 | .432 at t 1.55 | .109 |
| waist-bold | .383 | .325 | .364 | .457 at t 1.56 | .161 |

Ring moves in 17 px (modest) and 32 px (bold) per side at 6 s, 9.5 and 18 px at 7 s, 9 and 17 px at 10.25 s, 26 and
50 px in the side view. Prediction: from the side and at 10.25 s (the ship seen from its port quarter) the waist
reads clearly for bold and just for modest. At 6 and 7 s the camera is behind the engine: the bulb, now as wide as
or wider than the ring, and the opening arms hide most of it, so there the waist will read only as the arms' roots
moving in. If the clay shows the arms hiding it, the change needed is at their roots (the hinge circle is outside
the ring by .04 and the root fittings sit over the ring's aft band).

**Arms.** Clearance to the glass .006 at every opening, as before (computed for both waists).

**Pipes.** Eight copper pipes, pipe 0 exactly on the inserts' feed line (r .505, azimuth .307, t 1.02 to 1.29, the
same three sight glasses), warped with the ring so they dive with the waist. Each sight glass is .027 long and holds
about 1.3 embers on average (14 per pipe, 28% of the run in glass); at .32 units/s an ember crosses a glass in about
.08 s (2 frames at 24 fps): visible as a flicker of passing sparks in close views, sub-pixel at 7 s and later.
The pipes are r .019: 11 px across in the side view, 6 px at 6 s, 3 px at 7 and 10.25 s.

**Ring leak.** Rate = .09 per second x drive pressure x port duty (~.25) for each ember by the hull end
(t < 1.62, about a third of the swarm). Pressure .32 at 6 s, .39 at 7.5 s, .52 at 9.5 s; with ~1000 embers: about
1 ember/s at 6 s, 2 to 3 per second through the vent shot (7.4 to 9.9 s), each living 1.5 to 3.2 s: **3 to 8 in the
air at once**, from 2 or 3 points of the 12 at a time, drifting aft and out .06 to .66 units.

## Round 2 score (19 Dec 2026, after clay + beauty waist stills)

- **Clay blocking (18/18 rendered, 600×260):** Held. On view `6 s`, projected `ring_135` spanY narrows from
  `124.3 px` (`today`) to `109.7 px` (`waist-modest`) and `96.3 px` (`waist-bold`), while `bulb_156` widens from
  `109.5 px` to `118.6 px` and `125.9 px` (`body_095` constant at `118.7 px`). Pixel diffs (>10 RGB): 9.74%
  (`modest`), 11.20% (`bold`). Arm clearance stays `.006` across all openings.
- **Beauty waist stills (18/18 rendered, 1200×520):**
  - `side` & `10.25 s`: **Held strongly for `waist-bold`.** The 32 ribs visibly cone inward from the wide body drum
    into the pinched coupling ring while the glowing bulb swells rounder behind it, reading clearly past the 8 open
    arms even at hero flight distance (`10.25 s`). `waist-modest` is subtle side-by-side and easy to miss alone.
  - `6 s` & `7 s` (rear quarter): **Held as predicted.** The enlarged bulb and opening petal arms partially screen
    the ring itself; the change reads primarily as the arm roots pulling inward and a fuller bulb silhouette.
  - `ring-whole`: **Held.** The exterior copper feed pipes follow the coned ribs cleanly into the coupling ring with
    warm embers visible in the sight-glass bays.
  - `ring-close`: Extreme macro frames the upper pipe/collar and dark rib slots cleanly; sight-glass embers sit
    slightly off-center right/below the upper collar.
- **Ringvent motion clips (`waist-bold+ring-ports+ring-leak`, 2.5 s @ 24 fps, `t = 7.4..9.9 s`):**
  - **Initial pass (wrong / geometry-clipped):** With the original pre-render parameters (`r=.452`, `t=1.345`,
    `share=.09`, `speed=[.06,.22]`, `aft=.8`), **zero** leaked fireflies were visible in either `vent-ring-whole.mp4`
    or `vent-ring-close.mp4`. Under `waist-bold`, `VENT_R = warpRadius(.452, 1.345) = .3438` sat `.039` *inside* the
    opaque coupling ring outer band (`r=.3828`) and inside the hinge/arm root envelope (`r=.364..0.46`); at
    `speed=[.06,.22]`, embers never cleared the metal ring and opening arms into view.
  - **After 1-line `ring-leak` tune in `shape.js` (`t=1.33`, `r=.51` → warped `.4017`, `share=.35`, `station=1.68`,
    `aft=.55`, `speed=[.28,.58]`, `drag=[1.4,2.8]`):**
    - `vent-ring-whole.mp4`: **Held.** **3–6 distinct glowing smoldering-comet fireflies** visibly leak from multiple
      ports around the Marker-5 coupling seam (top hinge collar, mid-seam strut, lower hinge collar, far rim) and
      drift cleanly outward and aft over the dark arms and planet backdrop throughout `7.4..9.9 s` (3 visible at
      frame 0, 5–6 around frame 36 / `8.9 s`), while sparks stream through the exterior copper feed pipes' sight
      glasses. From `8.9 s` onward the faster main nozzle exhaust enters far left as a separate stream.
    - `vent-ring-close.mp4`: **Partial / sparse.** One high-detail macro ember with glowing cracked coal veins and an
      amber tail emerges cleanly from the seam in the first ~0.4 s (frames 0–10, `vent-ring-close-0.webp`) and drifts
      up-left past the copper bracket. However, frames 24/36/48 (`1.0–2.0 s`) show no foreground leak: the narrow
      macro frustum covers only one foreground port (`port 5`, ~25% flicker duty), pushes the seam into the left third
      behind the opening arm, and aims the right two-thirds forward into dark ribs between pipes.
  - **Parity:** `render.cjs lint` passes all 3 graphs; `render.cjs check` confirms `today == baseline` to the exact
    decoded RGBA hash at `t = 2`, `5.6`, and `10.25 s`.
- **Verdict:** Recommend **`waist-bold+ring-ports+ring-leak`** with **`vent-ring-whole.mp4`** as the primary
  ring-leak clip (`vent-ring-close.mp4` as a sparse macro accent).
