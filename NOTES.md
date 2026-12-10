# s4_bruiser — Reefback Titan `bruiser`, 1-to-1 surface port

Spec: `specs/reefback_lineup_1to1_surface.md`. The bruiser is `reefback_titan.ts` `variants.bruiser`: claws
`fiddlerAside` (crusher 2.4, crushRadius 4.4, cutter 0.75, clawFat 0.6, crushRise 0.4), face `brow`, back `terraces`
(with `beacon`), base carapace and base legs, temper SHOW_OFF.

## Deliverables

| file | what |
|---|---|
| `scenes/reefback_1to1/bruiser_grids.py` | `build_bruiser_grids(origin_xz, t, yaw, lift, lean, claw_raise, claw_open, slam)` → `list[SurfGrid]`: every `surface` / `strand` of the TS translated verbatim to numpy. `--emit-loft PATH` regenerates the Loft file's seeded growth block. |
| `scenes/reefback_1to1/bruiser.loft` | the native port: `surface(u, v) grid NxM` kinds + `stdlib::geometry::strand` + `reefback_woodblock_passes`. `loft check`: 0 errors, 20 draw kinds, 342 reef cone rows. |
| `scenes/reefback_1to1/render_bruiser.py` | the CPU woodblock turnaround via `wb_raster.render_woodblock(..., ssaa=2)`. |
| `renders/bruiser_1to1.webp` | 2×2 turnaround: low front (as `01_wide_V`), three-quarter, high back, face close-up (as `05_t18`). |
| `renders/bruiser_1to1_pose.webp` | the Claw Crush wind-up and slam poses (as `02_slam`). |

## Approach

1. **Python first, exact.** `bruiser_grids.py` is a line-by-line port of the TS: numbers.ts constants with the bruiser's
   overrides, `chain`/`twoBone` IK, monotone `keys`, `alive`, `spiralLine`, `through` (Catmull-Rom), the superellipsoid
   `dome` with its relief, every paint (ink.ts `cut`, `mottle`, `chance`), `growth.ts` seeded sprouting, headland.ts
   `broadleaf`, terraces stacks/boulders and the beacon. Coordinates are titan's: +x bow, +y up from the water, +z the
   crab's right. A pose's body frame comes from `rig.ts` (lift, lean, Claw Crush wind-up `p` and slam `q`).
2. **Loft second, the same math under the language's rules.** Each TS part is one `kind` with a `surface(u, v)`; the
   rig (IK, eye placement, gaze, mandible hinges, moustache turns, beacon geometry) runs in `build fn`s, which allow
   C0 ops. Paint goes in `material(p, n, uv)`, where C0 is free, so every paint is the exact TS form.
3. **Growth as data.** growth.ts runs once on the CPU at build in the TS too; the Python port runs it and writes the
   342 `emit Cone(...)` rows into the GENERATED block, so the two ports place the same barnacles, mussels, corals,
   fans, kelp, tree trunks and crowns, stacks and boulders.

## Where the Loft port is not bit-exact (and why)

Loft's `surface(u, v)` is auto-differentiated and interval-bounded. That rules out C0 ops on (u, v) (E307), `atan2`
and `log` (E405), `pow` of a base not provably > 0, and divisors not provably ≠ 0 (E212). Inside a surface:

- `min/max/clamp/abs` → `smin_k/smax_k` (sqrt blend, k 0.01–0.02), `ssat`, `sabs`. Geometric error ≤ k/2.
- `turnFrom` (a wrapped bearing difference) → `turn_s(d)`, an arcsin series in sin d. It is exact to 0.4% inside ±45°
  and gated off the far side by `near_side`. It is used for the island's plate windows, ledges and cove.
- `through(m, 3 points)` (Catmull-Rom) → the quadratic Bézier through the same three points (it passes the middle at
  m = 0.5). This applies to the carapace spine and the hood brows. The gulls' five-point V is the quartic Bézier on
  its points.
- A jointed `polyline` spine (legs, arms, shutters) → one straight-bone row per segment, with the whole-limb `m`
  carried as (m0, m1). The geometry is exact, except that the round tip sits per bone, not per limb.
- `keys` (monotone Hermite) and `log` → frame scans baked to a LUT (`scan … on bake_lut`, C0 allowed). The leg girth,
  the great claw's girth and side, and ln g for the three spiral tapers are baked this way.
- `x*x` → `pow(x, 2.0)` (the checker proves it ≥ 0). `isl_cape`'s divisor gets +1e-4, a 0.04% change in the radius.
- The island row remap (30 of 46 rows to the rim) is a smooth-min kink. The material uses the exact remap.
- The head's `tall` select (down below the middle, up above) is blended over a ±0.02 band in ys.

The Loft scene is posed at the rig's rest: t = 0 with every `alive` idle at zero, no blink, no chew, no wave, and the
CAST's posing rest. The Python port takes the full clock and the Claw Crush poses. The Loft `Cone` paints read crab
coordinates as `p − (0, 1.35, 0)`, which is exact at rest because the shell frame equals the body frame there.

## Where the Python port approximates the TS

- **Claw Crush lunge.** The TS reads the disc and the crab's footprint from the live game. The port fixes the disc at
  the lineup's centre (9.6, 5.6) and uses `footprint_lead()` ≈ 2.818. The cocked wrist is `rest − lane·1.5 + up·2.0`,
  and the landed wrist is clamped to 0.98 of the arm's span.
- **Hit-style paints.** Paints that read `hit.p` / `hit.normal` (growth, crowns, rocks) read the nearest strand
  station's crab-coordinate point and normal, via `lookup`.

## Visual self-critique

Read side by side with `05_t18.png`, `01_wide_V.png` and `02_slam.png`.

**What reads as the reference.**
- *Face.* The heavy brick-dark hood brows sit over cream eyeballs with green irises, ringed pupils and glints, and the
  eyes look at the viewer. The crab's left eye is half-lidded under a coral lid and the right eye is wide (the `cock`
  asymmetry), as in `05_t18`. The black handlebar moustache curls up at both ends, the twin cream buck mandibles hang
  below it, and the cutter claw crosses in front of the mouth.
- *Head, legs, antennae.* The head shows the black cheek folds and the vertical streaks of the lower dome. The long
  antennae are banded and lean back. The legs are banded with cream undersides and black joint rings.
- *Great claw.* In the close-up it is a vast brick oval with its black engraved line in the top-left corner, framed
  as in `05_t18`.
- *Back.* The high back view shows the whole terraces build: the turf cap with its wandering edge, the cream cliffs,
  the six leaning brick shell plates with their ribs and cream lips, both tree groves, and the barnacle, mussel,
  coral and kelp growth along the seams. On the point are the lighthouse (brick-mortared tower, black lantern dome,
  gallery), the sea stacks and the boulders.
- *Poses.* The Claw Crush landing lays the great hand flat on the water and shows the furious face (bared mandibles,
  the brows down). The wind-up rears the claw back and shows the gleeful open laugh with the pink tongue.

**Where it falls short of the reference.**
- *Blots.* The reference is covered in round dark-brick ink blots on the head, the great claw and the legs. Ours
  shows `ink.ts` `mottle` exactly (its paint form is ported verbatim), and that pattern is sparser and streakier. The
  round blots are the TS renderer's pigment layer, which `wb_raster` does not reproduce. The fix belongs in the
  shared rasterizer (or the Loft `reefback_woodblock_pigment` pass), not in this crab.
- *Paper.* The reference's paper grain and fine hatch run over every surface. `wb_raster` gives a light fibre grain,
  plus hatch only in engraving mode (the pose sheet's fourth panel).
- *Pose.* At t = 0 the bruiser stands at the rest of its `fiddlerAside` display, with the great claw held up beside
  the face. The `01_wide_V` still catches it mid-wave (SHOW_OFF), with the claw higher and the fingers spread, so the
  claw's silhouette differs from that still by design.
- *Lighting.* Our sun is the stdlib default `[0.15, 0.8, 0.6]` with hard two-tone cel shading. The reference's
  shadow side is softer and warmer. That is shading, not geometry.

The native Loft scene could not be GPU-rendered in this lane: the GPU was held by a 4-hour training job with three
more queued. It is verified by `loft check` (0 errors) and by being the same math as the CPU twin, which renders the
above.

---

<!-- Earlier study notes kept below unchanged. -->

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
