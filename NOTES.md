# crab_01_fiddler — design log

Study: faithful 1-to-1 port of Reefback Titan's `fiddler` variant
(`pick { carapace: pebble, legs: slim, claws: fiddler, face: jitter, back: lighthouse }`, fiddler inks) into
`scenes/reefback_lineup/fiddler.loft` (`fiddler_sdf`, `fiddler_mat` on the shared contract), with the harness
`scenes/reefback_lineup/test_fiddler.loft` (Vis64 + ShadowMap + sun_sky + tonemap_aces) and the CPU twin
`scenes/reefback_lineup/preview_fiddler.py`. 0 LOC in `crates/`.

## What I took from the TypeScript, number for number

| Part | TS source | Ported as |
|---|---|---|
| Stance | numbers.ts `ride 1.35`, `floor -1.7` | body frame origin `[0, 1.35 + pose_y, lean_z]`, feet on y = -1.7 |
| Pebble | pebble.ts: spine -1.6..5.0 arching 0.05/0.2/0.05, half-width 4.1(0.86+0.14m), half-height 1.7(...), tips 0.5/0.42 | three overlapping ellipsoids (rear/mid/front) whose union matches the rounded trapezoid, wider in front |
| Pebble paint | dark body ink, brick growth lines at s = 0.32 and 0.12, black rim at s = -0.1, cream belly | same lines on s = section sine; wet chitin coat 0.9 over micro-granules on `carapace_dome_warp` coordinates |
| Slim legs | roots `[3.2, 2.0, 0.8, -0.4]` at y -0.1, z ±0.85·4.1; feet `legFeet`; lengths 4.0/3.8/1.6; knee bend `y + 0.4 s z`; last segment straight down; girth keys ×0.34 | 2-bone IK to the ankle 1.6 above the foot, then the foot segment hanging down; tapered bones 0.34 → 0.21 → 0.124 → 0.03 |
| Leg paint | brick top / cream under (cut s > -0.3), cream band + black ring at each knot, black past m 0.9 | same, m measured along the whole 9.4 leg; `limb_tilt` facets + granules under a wet coat |
| Great claw | fiddler.ts: crusher 2.4 → hand 8.64 long, 2.28 widest; GIRTH/SIDE keys; aspect 0.5; arm 2.688/2.52 from shoulder `[3.9, -0.1, 2.255]`; wrist rest `[5.6, 1.2, 4.955]`; `along [-0.3, 0.92, 0.15]`, face `[0.7, 0, 0.7]` | flat hand = 14 ellipsoid stations along the spine in a 3-stage rigid map; dactyl hinged at 0.55 L, 0.45 R out, 0.5 L long, curl 0.75, taper 0.22 |
| Claw paint | accent → cream at a ragged m 0.6, three engraved lines per palm face, black point and wrist; dactyl accent → cream at 0.2, black past 0.93 | same, m from `claw_arc_warp`; wet coat 0.85 |
| Claw motion | display wave (wrist +[0,1.1,0.8], hand swung up/out/back), Claw Crush (cocked over the shoulder, landed face down along the lane, stretch 16% mid-strike, squash 10% at contact), clicks to DACTYL_WIDE 1.1 | `claw_lift`, `claw_out`, `slam_phase`, `click_phase` channels |
| Cutter | base pincer at cutter 0.75, clawFat 0.6: palm 2.175, arm 2.219/2.13, fingers 0.95 palm, curl 0.8, gape 0.3 | same; palm brick with a cream band beneath; `small_lift` raises it |
| Jitter face | EYES R root `[4.35,0.9,0.95]` len 4.0 r 0.72, L `[4.3,0.9,-0.95]` len 3.6 r 0.66; rest cast; FOLLOW 0.45; TREMBLE 0.12; dart clocks 0.6/0.8 s; blink 4 in 10 | 3-bone bent stalk per eye (lean, bow, crook), restless look targets, tremble bursts, a snap on every half-beat, whip after the slam, blinks |
| Eyes | cream ball, pupil 0.42 slid 0.32 toward the look, glint 0.34, ring 0.06, lids as lunes (LID_BACK -0.4) with a black edge, flush 0.22 | same; the lids are thin spherical lune shells; cornea coat |
| Mouth | MOUTH hinge `[4.74, 0.8, -0.1]`, tip `[4.99, 0.18]`, ±0.23, girth 0.25 aspect 0.4, jaw 0.1 chattering | two rounded plates in a rot_z map |
| Lighthouse | rock spine `[-2.6,1.15,-0.5]→[0.9,1.35,-0.3]` girth 1.9; TOWER foot `[-0.9,1.55,-0.7]`, height 6.4, girth 1.05→0.72, lean `[-0.26,1,-0.2]`; gallery at 0.9 H, g1+0.32; lantern 1.0 tall | same; `mortar(m, v, 16, 10)` coral/accent brick, cream band 0.74..0.8, three windows; the lantern is a glass wall bitten open with six mullions and a warm lamp |
| Gulls | gullsRound: rho 2.2+0.55i, height 0.9+0.45i, turn ±0.42/-0.33, flap 6.5+0.7i Hz, scatter after the slam | same equations, 3 gulls (see below) |

## Choices that are mine

- **Bones.** Measured with `loft check` before writing: `round_cone` fed moving endpoints derives L = inf, a hand
  rotation of the query derives L = 3, but a `map` with moving angles around a constant-endpoint `round_cone` derives
  L = 1. So every tapered limb (24 leg bones, 4 arm bones, 6 stalk bones, tower, dactyl, cutter horns) is a `bone`.
- **The flat hand** is ellipsoids, not a swept section: an ellipsoid with a moving centre keeps L = 1, and a capsule
  bound (`max`) restores far-field step length the min-radius ellipsoid bound throws away.
- **`unit()` instead of `normalize`** in every geometric path: the interval check cannot bound `normalize` of a
  moving vector that may pass through zero (E211 on `normalize(cross(UP, a))`).
- **Gallery rails.** The TS paints 18 black segments on a cream ring; the brief asked for 18 black rails, so they
  are geometry (posts under a top rail) above a cream deck ring.
- **Gull count.** TS `TOWER.gulls` is 5; the brief asks for 3 wheeling gulls, so 3.
- **Lantern.** TS: a black cage stub with a few cream panes. Ported as a thin amber glass wall with a bite out of
  one side, six black mullions and an emissive lamp, so the "broken-open lantern" reads lit at sunset.
- **No expression channel.** The contract has no face channel, so the face plays its rest cast (manic, bug-eyed,
  roaming) with the half-beat jitter; the TS triumph-in-a-taunt is not driven.

## Upgrades from woodblock to Meta Render Engine PBR

One lobe stack for every part, because Loft requires all material paths of a kind to use the same lobes (E405):
`skin(albedo, rough, coat_w, tilt, sss_col, sss_r, film_w, sheen_col, glow) =
wet(albedo, rough, coat_w, tilt) + sss + film + sheen + emit_lobe`. Each part sets the lobes it doesn't use to zero.

- Crab chitin: `chitin::wet` (ggx + clearcoat) on granules (`granules`, `limb_tilt`) laid on body-fitted
  coordinates (`carapace_dome_warp` for the pebble, `claw_arc_warp` for the crusher's m). The crusher coat is 0.85.
- Eyes: wet cornea coat over a faint cream sss. Teeth: sss.
- Rock: sea-spray coat.
- Lighthouse:
  - brick at roughness 0.82, with soot toward the top;
  - iron mullions and rails;
  - amber glass using film and emit;
  - the lamp as pure emit.
- Gulls: sheen.

## Lipschitz: how the bound got to 1.0

Bisected with subset copies of the trace (each `loft check` derive takes 70-95 s):

| Subset | Derived L |
|---|---|
| legs, pebble, arm, hand, dactyl | 1.0 |
| cutter, stalks, eyes | 1.0 |
| lids (lune wedge = max of dot products with time-varying plane normals) | 2.3648 |
| lighthouse (gallery deck + top rail as nested-`length` tori) | 1.4142 |

Fixes:
- **Lids.** Each lid is built in a map: `frame_ang` turns the eye's up onto +y and its side onto +z, and one more
  `rot_z` per wedge plane makes that plane's distance a single coordinate. The geometry is the same as before.
- **Rings.** The two tori are now 18 chord capsules each, between the rail posts. The sagitta is 0.016, which can't
  be seen at this scale.

Final result: `kind FiddlerCrab derived L 1.0000..1.0000` (derive 95 s, cached), `Sandbar 1.0`, exit 0.

## Compiler workarounds left in the source (each has a comment at its site)

- **E701.** `select(1u, 0u, c)` was emitted to WGSL without the `u` suffix, so `eye_of` uses
  `u32(select(1.0, 0.0, c))`.
- **E003.** Part ids are plain ints and `fiddler_part -> i`, because `0u` constants were typed `i`.
- **E211.** `normalize` of a moving vector has no interval bound, so `unit(v) = v / max(length(v), 1e-4)` is used.
  The CPU twin clamps the same way.

## Turnaround and visual self-critique

`renders/fiddler_turnaround.webp` (1280x960, four 640x480 panels) is rendered by `preview_fiddler.py`, the CPU
twin. It mirrors every SDF group and material term of `fiddler.loft`, plus the harness's sun_sky (sun and 12 sky
patches), ACES and sRGB. The four panels were rendered in parallel, one thread each, taking 64-87 s per panel.
Command: `preview_fiddler.py OUT.png --panel i`, then `OUT.webp --compose p0..p3`.

What reads:
- The silhouette is a fiddler: one huge claw, a low body and spider legs.
- The crusher's vermilion→cream gradient, ragged seam, engraved lines and black tips read in every view. The
  wet coat gives sharp sun highlights.
- The 3/4 panel shows the display wave with the scissor open (dactyl swung up from the pollex).
- The slam panel shows the claw cocked over the shoulder with the cutter lifted.
- The eyestalks are tall and tilted, and the big cream/black bug eyes look past each other, which gives the manic
  jitter look.
- The legs keep the TS banding (brick top, cream underside, cream and black rings at the knots, black tips), and
  all 8 feet land on the floor.
- Lighthouse: the mortar courses read on the tower, as do the cream gallery with the 18 black posts and the lit
  broken lantern. 3 gulls appear, two of them mid-flap.

Weaknesses (not fixed: each is either faithful to the TS or outside the crab):
- **The carapace reads plum more than oxblood.** BrickDark [0.16,0.09,0.11] under a blue-sky coat shifts purple.
  The TS ink is kept as given.
- **The lantern reads as a gold crown at distance.** The broken-open rim and warm glass give it a jagged
  battlement silhouette.
- **The sea-rock is mostly buried in the pebble's back.** It only shows as a dark collar in the back view, as in
  the TS, where the rock sits on the shell.
- **The slender cutter is small and mostly hidden behind the body in the hero views.** That is faithful
  (`cutter 0.75`).
- **The harness Sandbar's coated puddles mirror the sky strongly** (front and back panels) and pull the eye. This
  is a harness floor choice, not part of the crab.

---

<!-- Earlier NOTES.md content on this branch (another study), kept as it was. -->

# Face 01 · Pure black conchoidal obsidian

Final full-body phase coverage is 98.775% glass and 1.225% charcoal. The final plates are `renders/face_hero_sheet.webp` and `renders/face_roar_5step.webp`. Lossless source measurements, adapter provenance, control values and audit results are in `renders/metrics.json`.

## Inherited grounded study history

## 2026-12-05 07:41 UTC · Baseline and predicted result

Wave 2 was scored 3.5/10. Its feedback identifies a pale mineral host, lit body seams and facial emission crossing uncut stone. On this checkout the composite's primary and secondary rays already re-intersect B+H volumes, but the composite shader subsequently paints a different orbital distance function. Its eye source also runs hot with both signal inputs at zero. The Wave 2 movie is a separate downstream revision. This study targets the canonical HDR composite and Film Studio pair used for integration.

**Direction.** Retain the inherited seeded B+H tensile split, conchoidal bed and hackly shelf. Orient that profile in a rigid chart through each socket and clip its depth before it can emerge through the back of the skull. Use the negative uncut head field at the actual intersection for emissive coverage. A finite travel front from the nearest socket and the two existing signals control fill and intensity. Granite will occupy narrow fault-parallel banks, weathered into the margins of matte black volcanic rind and broad, polished cleavage faces.

**Alternatives.** Multiplying the old orbital drawing by a binary crack mask would give broken intersections. Darkening the old granite host would retain its large-area crystal response. Neither transfers the cause of the feature into the geometry/material mix.

**Prediction and instrument.** At the fixed study camera, projected area on the 66 visible rock instances should average 75–85% volcanic material. On a four-tap lossless primary AOV the whole frame should record zero non-eye source samples at rest and settle, zero body emission at all five steps, and growing head support through roar peak. At peak the head source mask must match independently measured host recession above a 1 mm trace tolerance on every sample. Numeric comparisons precede bloom, film and WebP compression. HDR masks must be black. Capture one sphere/block studio pair and five hero poses, then inspect the three printed plates.

## 2026-12-05 07:43 UTC · Apply the same contract to the rejected movie path

Inspecting the rejected revision 8b0075d1 located the exact orange body flash: epic_transport adds impact shock times incision coverage on every stone. It also adds a minimum 0.16 orbital fill and an independent throat emitter. Those movie sources are absent in the study base. Bring forward the existing movie scene and its original reusable pose schedule so the fix reaches that consumer. Extract the socket cut and source evaluation into one shader include shared by the canonical composite and movie. Preserve the public material evaluator signature so other consumers keep working. A downstream-only patch would leave the failure executable when the original movie scene is used. The movie smoke check will exercise fixed-time rest, walking impact, roar and challenge inputs. Its body source should be zero even during a forced full-strength impact.

## 2026-12-06 16:23 UTC · Face 01 / sculpt and clay study

The mass should read as a silverback at the scale of the full figure. The brow is the focal point, carried by two outward-rising knapped ledges over recessed eyes. Build a broad forward muzzle with a single nose pad, paired nostril cuts and a lower jaw that can separate at the roar. Keep the established eye anchors, per-part frames, contact pose and camera. A longer chin alone would suggest a human mask. Enlarging the eye lights would conceal the orbital structure. I expect the profile to show the muzzle forward of the forehead and the cheeks to taper into the mandible. Inspect four cropped clay views before judging finish.

Softbox cards should catch a few black glass edges in near-white. The middle value belongs to the neutral studio and the floor. Dark uninterrupted glass should occupy most of the body. Across the sheet the background and quiet glass faces should leave at least 40% low activity. The only strong colour belongs in the orbital beds as they open. Test the five-stage pose at a fixed camera and exposure so the changes can be read directly.

## 2026-12-06 16:26 UTC · Four-view observation and glass direction

I inspected an orthographic CPU clay study sampled directly from the new head_sculpt expressions. Front and three-quarter views show a deep continuous brow shelf, two large orbital hollows and two discrete nostrils above a broad mouth. The nose and jaw project in profile. The temple is blocky but fits the assembled stone body. The full-scene Metal normal study is queued behind macOS memory pressure. The inherited v3 beauty showed chalky broad caps and an orange glint at rest.

Use the inherited seeded conchoidal geometry. The new finish is a continuous near-black glass host, with a single narrow fault margin of charcoal. Clip its lateral coverage analytically at the pixel footprint so a distant narrow seam cannot swell into a grey band. Push reflection normals along curved flake fronts near the strike and let far facets stay calm. Keep glass RGB within 0.002–0.008, GGX roughness within 0.05–0.16, and use the existing 4% dielectric Fresnel. Reduce the inherited seam bank to roughly one tenth its width. The expected projected seam share is 1–2%. Generic tinting of the old granite would leave its high roughness and mica flakes in place. Set the eye source to exact zero when closed and let the eye surface reflect its surroundings. Measure phase on rock hits only, the uncut skull recession at peak, source support at all five steps, and HDR finiteness before film.

## 2026-12-06 16:42 UTC · Verification before Metal admission

In the directly sampled peak clay study the mandible opens to a broad oval under the nose. The side profile retains the projecting lower lip. Rest and peak clay previews are archived under evidence/clay. Loft accepted the modified main.loft, the character composite and the specimen composite. Both Earley and llguidance accepted main.loft. The grammar wrapper subsequently stopped on an existing author-card length check (1400 tokens, threshold strictly below 1400). Diffing crates against the starting revision yielded no entries.

The first 50% GPU burst expired after ten minutes with 7% memory available against the 10% floor. A second burst is queued with a longer wait at the same limits. The five beauty frames, source and phase readbacks and plate inspection still await native capture at this point in the study.

## 2026-12-06 17:14 UTC · Replaying authored HDR passes on SwiftShader

The machine's active GPU reservation is exclusive. Inspection of agent-build confirms that an exclusive holder blocks a burst independently of its instantaneous GPU utilization. Continue to leave the Metal batch queued. The neighbouring rollout demonstrated that the prebuilt Loft compiler's WebGPU pass export can run on the installed CPU SwiftShader adapter. Replay our own compiled geometry, four-tap visibility, material, three-vertex transport and film shaders with the same orbit and sculpt row. Identify the actual backend in metrics. An image recolour or a hand-implemented material approximation could not audit source registration. Predict the same zero-emission endpoints and at least 98% glass on this adapter, with sampling noise sensitive to the affordable still resolution.

## 2026-12-06 17:34 UTC · Rest readback and optically sampled face inset

The studio sphere and broken block reflect distinctly curved card edges across broad black faces. The full-body 512 px Rest frame shows the same glass on shoulders, crown and fists. The near brow and muzzle pick up parts of a white card, and the unlit sockets stay readable beneath it. The stage is bright in comparison. At 16 spp small secondary reflections retain some grain. The full-body AOV measured 98.7749% glass and 1.2251% charcoal. Both the positive-emission support and encoded emitter RGB were zero over the entire Rest frame. Specimen roughness measured 0.0887–0.1559. The largest decoded albedo component was 0.008023 in the 8-bit sRGB readback; the authored upper bound is 0.0078.

The canonical 2.5× face crop takes only 205 native pixels from this body frame. Re-render the same optical axis with an off-axis film window bounded by the existing crop UVs, allocating 384 native pixels to the face at each stage. All points retain the full-body perspective and pose. This should recover the nostril edge and orbital bed without sharpening or upscaling the 205 px source. Keep quantitative coverage on the uncropped frame.

## 2026-12-06 17:38 UTC · Recenter the portrait window before tracing the enlarged views

The first three full-frame readbacks show the intended cold → amber → orange progression. In the inherited face/shoulder crop the far orbital fissure reaches the right border, with almost half the tile occupied by the opposite shoulder. Keep the same orbit, perspective, exposure and 0.4 × 0.4 film-window size. Move the window to UV (0.38, 0.15)–(0.78, 0.55) so both sockets and the chin have room. A tighter crop would lose the crown. The observed onset thumbnail in this revised window includes both orbital cuts and the cheek silhouette.

## 2026-12-06 17:41 UTC · First complete matched sheets

Inspected both assembled WebPs. Rest reads as polished black glass at thumbnail scale; the chin and fists remain distinct against the brighter floor. The amber eye beds at Rumble turn orange at Onset and saturated red at Peak. The fixed camera exposes the lifted muzzle and return to a quiet, slightly raised Settle. The brightest card reflection on the brow competes with the sockets at rest. The close inset is softer than the specimen in this initial print. The optically sampled portraits are queued.

All five full-body support readbacks contain zero body-emitter pixels. The fissures cover 0, 423, 684, 797 and 0 pixels in order. At peak the 797 pixels agree with the independent 1 mm skull recession check on every ray tap. The 410 emitting eye pixels lie on the separately modeled socket insets. All five full-body frames and the specimen pass the HDR check. The initial print and its metrics are preserved in evidence/swiftshader/body_crop_sheets.

## 2026-12-06 18:15 UTC · Final inspection and replay

Visually inspected both final WebPs, all five portrait panels and the hero at quarter size in grayscale. The 384 px, 24 spp portrait windows resolve the split brow edge, paired nostrils and amber bed beneath the shelf. At Peak two crimson channels open onto the carved muzzle; the lower lip is distinguishable inside the dark gape. The Rest and Settle faces retain white specular reflections on unlit glass. The full-body render still shows some secondary-ray grain and a strong white card reflection over the near brow. The specimen reads as polished volcanic glass with sharp cleavage.

The full frame used 512 × 512 pixels and 16 paths per pixel, the specimen used 640 × 400 pixels, and the five independently traced optical portraits used 384 × 384 pixels at 24 paths per pixel. The full-frame AOV covers 94,568 rock pixels. Glass is the dominant phase in 99.04% of these pixels. Peak fissure registration IoU is 1.0 at the 1 mm recession threshold. Across all eleven HDR audits, 2,304,000 pixels returned zero non-finite values.

The warmed Loft compiler exported the scene's WGSL. The measured captures ran on Chromium's verified SwiftShader CPU adapter under agent-build. The independent 90-minute Metal request also expired behind an exclusive holder. For the CPU replay, the carved primary rays recompute primary visibility and the glass recipe evaluates in rest space. The replay runs the authored volume, sculpt-row, ray-block, ray-grid, transport, studio and film entries that feed the images. The intermediate WebGPU source and replay driver are archived in `evidence/swiftshader/replay`. The two native scene entry points also passed Loft checking.

From the study checkout, reprint the final sheets from the lossless archive with `uv run --script scenes/monolith_golem/capture_grounded.py "$ARCHIVE" compose`. I verified byte-identical WebP checksums on that repeat. The modified Loft file passes both grammar recognizers. The repository-wide grammar wrapper separately flags the inherited author card at its 1400-token limit. Both working and committed diffs under `crates/` are empty.
