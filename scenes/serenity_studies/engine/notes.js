// What the pictures showed, for page.cjs. Written after looking; edit freely.
module.exports={
summary:`Four asks: (1) pull the ringed neck in, (2) make the bulb a tad bigger so the neck reads as a chokepoint,
(3) small tubes that visibly push fireflies into the bulb, (4) a vent shot with a few fireflies escaping. I took the
<b>ringed neck at the nozzle</b> (the fluted collar between bulb and nozzle, picture 1, marker 7) as the owner's neck,
and rendered the other reading (the coupling ring at the hull, marker 5) as well. One offset field moves the mesh,
the swarm's wall, the gas, the glass and its light together, so no ember sits outside the glass in any shape.
<b>Recommendation: throat-bold with the four copper feed tubes</b>; the vent shot is <i>vent-close</i>.`,
label:`Today's engine at 6 s (arms held 60% open, gas through the glass at 40%), from three-quarter behind and from
port. Units are the scene's: the bulb is .77 long and .87 across at its widest. The two blue markers are the two
candidate "ringed necks". The swarm lives inside the glass between t 1.49 and 1.99 and is born near the hull end.`,
neck:`<b>A, the ringed neck at the nozzle</b> (fluted collar, r .150 to .112): it is small and ringed, it is the dark ring
in the close-up <code>proofs/Nozzle</code>, and a "chokepoint" only makes sense where the bulb empties into the nozzle.
Pulling it in and swelling the bulb's aft half turns today's taper into a bulb on a pinched neck. <b>B, the coupling
ring at the hull</b> (r .49, the widest ring on the engine): pulling it in means moving all eight hinges, and
from the film's cameras (behind the ship) the hull end is mostly hidden by the arms, so even the bold version
reads as little change at 6, 7 and 10.25 s. The film's camera at the opening still works for every shape: before
4 s it sees the painted bore and the embers, and the lens passes the nozzle lip, which no shape moves.`,
shapes:`Throat shapes read at film size: at 6 s the bulb visibly rounds and the neck narrows; throat-bold reads as a
different, rounder engine at 7 and 10.25 s too. throat-modest is the owner's "tad": visible side by side, easy to
miss alone. onion is between them. The arms close around every shape (side-closed) and open without touching
the glass (least clearance .006, today's, at every opening). The hull shapes change the coupling ring and hinge
circle, which the film mostly hides; in the side view hull-bold looks crowded at the root.`,
tubes:`Each tube continues one of the coupling's copper return lines (README: line 4+ is the one the side cameras see): copper down through the base plate, a sight-glass span where the embers show, a glowing quartz mouth. An ember is born at the plate, runs to the mouth in .4 s, leaves with a push and eases into its orbit over another .4 s. From the throat (1 to 3.9 s) the four mouths are glowing rings with streams of embers coming out of them toward the lens: the opening's even swirl gains four sources. From outside, at film size, the tubes are hidden by the glowing gas; they read only with the glass cleared (<i>tubes-close</i>, <i>side-clear</i>, gas at 15%). many-fine and ring were built and baked; their sheet row and clips were still queued when this page was written. From 4.5 s the drive is pinned to the original trace, so the launch is unchanged.`,
vent:`The vent is a short radial chimney on the ringed neck at the port slot axis, glowing inside. At 7.7 s (before the
nozzle starts drawing embers out at 8.9 s) it opens for half a second and about 6% of the embers then in the neck
rise out of it and drift off over 1.6 to 3.4 s. <i>vent-close</i> reads: the chimney, a puff of embers crossing the
arm into the dark. <i>vent-wide</i> is weak: the chimney sits behind the nozzle from that side and the puff is
small against the blazing bulb; from 8.9 s the nozzle's own stream takes over the frame. No copper line with a
sight glass is near the neck (the return lines are at the hull end), so the vent shot cannot show one without
moving the camera to the other end of the engine.`,
costs:`<ul>
<li><b>Mesh</b>: no new generator code for the shapes: the film's mesh is warped after it is built (bake.cjs), the
vertex count is unchanged, so every draw count and light table keeps its size. The tubes and vent add 200 to 1150
vertices and shift the draw counts (generated per variant). Each variant needs a 10 s CPU bake (62 MB of tables).</li>
<li><b>Shaders</b>: eight forks (swarm, glass gas, chamber gas, bulb radiance, glass surface, embers, mesh pose,
bore); every change is behind a generated constant, so today compiles to the film (checked: equal pixels).</li>
<li><b>Hull shapes</b> move the hinge circle; the arms' light bake follows, but the hull-side fittings at the ring
(elbows, struts) are moved by the warp, not redesigned: close up they would need a modeller's eye.</li>
<li><b>Bold neck</b>: the collar, its flutes and the copper nozzle sleeve pull in together (r .150 to .117); the nozzle face, the lip (r .093) and the jet do not move, so the sleeve now flares out .01 over its last 3 cm.</li>
<li><b>Tubes</b> change where embers spend their first .8 s, so the swarm's ignition pattern before 4.5 s differs a
little from the baseline's; from 4.5 s the drive is pinned to the original trace (baseline <code>drive=rejoin</code>),
so heat, arms and launch are the film's.</li>
<li><b>Vent</b> takes about 6% of the embers in the neck for half a second at 7.7 s; the drive is pinned, so this does not
change the launch.</li>
<li><b>Sight glasses</b> are drawn as a gap between two collars (no glass surface: the glass material is reserved for
the bulb and windscreen draws). They read as an open span with embers passing, not as glass.</li></ul>`,
recommendation:`Take <b>throat-bold</b> (neck r .150 to .117, bulb swelling up to +.07, +17% volume): it is the only shape that
reads as "a bigger bulb on a narrower neck" from the film's own cameras. If that is too much, onion. Feed it with
<b>few-thick</b>: four copper tubes continuing return lines 0+, 2+, 4+, 6+, the only variant whose tubes and ember
streams read at film size. Add the vent shot as <i>vent-close</i> at 7.4 to 9.9 s of the world clock.`,
checks:`Today/no tubes/no vent through the engine graph equals baseline/render.cjs to the pixel (decoded RGBA hash) at
2, 5.6 and 10.25 s. The fork's bake of today equals out/fitted-loft (Vertices, Corners, Transfer, Lamps hashes).
Every variant's graph passes <code>loft check</code>. <code>git diff --name-status b01fb0fa</code> shows only added files under
scenes/serenity_studies/.`,
r2:{
summary:`Owner redirected the neck to <b>marker 5</b> (the coupling ring between body drum and bulb), moved the feed
pipes onto the <b>outside of the hull</b> with glass windows converging on that ring, and moved the vent to a
<b>ring leak</b> around the coupling itself (inner bulb tubes and nozzle chimney dropped). Clay blocking (18/18),
beauty stills (18/18 across <code>today</code>, <code>waist-modest</code>, and <code>waist-bold</code>), and both
2.5 s <code>ringvent</code> motion clips (120 frames total, 24 fps) are rendered and visually scored.
<b>Recommendation: <code>waist-bold+ring-ports+ring-leak</code></b> — the pinched coupling ring and rounder bulb read
unmistakably in the side view and at 10.25 s past the eight arms, and <code>vent-ring-whole.mp4</code> cleanly shows
3–6 glowing fireflies seeping from the coupling seam and drifting aft.`,
clay:`Clay blocking (600×260, 6 views × 3 shapes) confirms the hourglass waist before shading. Projected coupling-ring
span at 6 s narrows from <b>124.3 px</b> (<code>today</code>) to <b>109.7 px</b> (<code>waist-modest</code>) and
<b>96.3 px</b> (<code>waist-bold</code>), while the bulb widens from <b>109.5 px</b> to <b>118.6 px</b> and
<b>125.9 px</b>. Arm clearance to the glass stays at <code>.006</code> across all openings.`,
waist:`In the beauty renders, <b><code>waist-bold</code></b> transforms the silhouette: at <b>10.25 s</b> (the hero
port-quarter flight shot) and in <b><code>side</code></b>, the 32 coupling ribs clearly cone inward from the wide body
drum into the tightened ring while the glowing bulb swells rounder behind it — reading cleanly past the 8 open arms.
At <b>6 s</b> and <b>7 s</b> (rear-quarter camera), as predicted, the swollen bulb and arm petals hide most of the ring
itself, reading mainly as the arm roots pulling inward and a fuller bulb. In <b><code>ring-whole</code></b>, the eight
exterior copper pipes dive along the tapered ribs into the ring with warm embers glowing inside the sight-glass
windows. <code>waist-modest</code> is subtle side-by-side and easy to miss alone.`,
vent:`Round 2 replaces the nozzle chimney with a ring leak around the Marker-5 coupling seam (12 ports, 7.4–9.9 s,
24 fps). On the initial pass (<code>r=.452</code>, <code>speed=[.06,.22]</code>, <code>share=.09</code>), zero leaked
embers were visible: under <code>waist-bold</code>, <code>VENT_R=.3438</code> started <code>.039</code> inside the
opaque coupling ring bands (<code>r=.3828</code>) and slow radial drift kept sparks buried behind the ring and arm
roots. Tuning <code>ring-leak</code> in <code>shape.js</code> to release just outside the warped band
(<code>r=.51</code> → warped <code>.402</code>, <code>t=1.33</code>, <code>aft=.55</code>,
<code>speed=[.28,.58]</code>, <code>share=.35</code>, <code>station=1.68</code>) fixed the occlusion cleanly with
zero impact on <code>today</code> parity. <b><code>vent-ring-whole.mp4</code></b> now reads strongly: 3–6 glowing
smoldering-comet fireflies leak from multiple points around the coupling seam (top/mid/bottom hinge collars and rim)
and drift cleanly outward and aft over the dark arms and planet backdrop while sparks stream down the exterior copper
pipes' sight glasses; from 8.9 s the faster nozzle exhaust enters far left as a distinct stream.
<b><code>vent-ring-close.mp4</code></b> is partial/sparse: one crisp macro ember with glowing cracked veins and amber
tail exits the seam cleanly in the opening half-second (frames 0–10, <code>vent-ring-close-0.webp</code>), then the
rest of the clip (frames 24/36/48) is empty of foreground leaks because the extreme macro frustum covers only one
foreground port (~25% flicker duty) and aims two-thirds of the frame forward into dark ribs between pipes. Use
<code>vent-ring-whole.mp4</code> as the primary ring-leak shot.`,
costs:`<ul>
<li><b>Geometry</b>: warps the full coupling (<code>t 1.00..1.40</code>), 32 ribs, copper return lines, and hinge circle
together; <code>waist-bold</code> pulls ring bands from <code>r .491</code> to <code>.383</code> and swells the bulb
widest point to <code>.457</code> at <code>t 1.56</code>.</li>
<li><b>Exterior pipes</b>: 8 copper pipes with 3 sight glasses each (pipe 0 aligned to the inserts study feed line),
warped to follow the coned ribs into the coupling ring.</li>
<li><b>Ring leak</b>: tuned release at warped <code>r .402</code>, <code>t 1.33</code> clears the coupling bands and
hinge roots cleanly; drive stays pinned to the baseline trace after 4.5 s, so launch timing is unchanged.</li>
<li><b>Parity</b>: <code>today</code> through the round-2 graph still matches <code>baseline/render.cjs</code> to the
exact RGBA hash at 2, 5.6, and 10.25 s.</li></ul>`,
recommendation:`Lock <b><code>waist-bold+ring-ports+ring-leak</code></b> with <b><code>vent-ring-whole.mp4</code></b>
as the ring-leak hero shot. It gives the unmistakable Firefly pinched-waist / swollen-bulb silhouette at 10.25 s and
from the side without colliding with the 8 arms, shows exterior copper sight-glass pipes feeding the coupling ring,
and visibly leaks 3–6 drifting fireflies from the Marker-5 coupling seam.`,
},
}
