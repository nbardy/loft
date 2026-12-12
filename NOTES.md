# Obsidian Golem · Emerge 01

## 2026-12-12 15:36:41 KST — Baseline and brief

The focal point is the shadow below the brow, igniting when the golem roars.
A hewn crown and projecting keel should read even in profile.
Broad shoulders carry the weight toward the fists. Let the waist recede.
Dark group — slate glass, broken basalt and ash in occlusion.
Mid group — cold storm and suspended ash separating cliff planes.
Light group — silver skylight in cut facets, amber through to hot ivory in the throat.
Keep at least 40% quiet in sky, broad glass planes and shaded flanks.
Fire reflects upward from the vent, with its brightest core behind the head at detonation.
Keep the rest pose dormant. Preserve all acting and timing.
Judge the eyes at thumbnail size and the cut edges at full resolution.

Hypothesis — the studio frame at t=0 will isolate reflection and silhouette issues. Two 16:9 film frames at 4.28 and 7.05 s isolate ignition and plume occlusion. Expect 65 body rows and three distinct 16-sample images at default settings.
Rejected archived hero stills for measurement because the audio table and renderer build could differ. The primary checkout's HTML and manifest supply the panel descriptions. Its refs folder is empty and all six image links lack targets.

Observed — the rest image has a chrome dome, live yellow eyes and a screwdriver slot. At 4.28 s a glowing yellow oval overwhelms the face. At 7.05 s the plume looks like a soft funnel in a pink sky and the crater forms a repetitive skirt. The raised hands overlap the dark rim. A search under ~/git found no canonical panel or head source. I examined the existing six-shot Emerge hero sheet as secondary evidence.

## 2026-12-12 15:38:29 KST — Hew the face

Hypothesis — replace the round cap and chin with truncated blocks, lower the medial brow and recess the eyes by 27 mm. A 0.55 m wide bevel-cut cavity with a recessed back wall should keep the mandible visible through the roar. Compensate part of the spine pitch at the neck to show both eyes from the existing lens. Broaden upper arm stones by about 12%, overlap upper ribs and narrow the pelvis. Keep all 65 blocks and expect unchanged traced bounds.
Rejected a camera cut or a glow reduction alone because neither changes the circular profile. Check the side, front, three-quarter and clay views before shading.

Observed — all three measured bounds held at 1.0000, 1.1330 and 1.3700. The profile shows the nose clear of the chin and the clay sheet reads as a scowling block with a strong lower sill. The matched roar shows both brows but the mouth is still a yellow light panel. Rectangular white reflections cut through the new forehead.

## 2026-12-12 15:39:34 KST — Glass and fire

Hypothesis — preset 6 and epic_movie both use glass_macro, bypassing the composite satin controls. Apply the Loft satin roughness before the existing variance fold on default tumbled glass. Let the signed fault distance drive irregular shell ridges and open a small subset of hot joints only on the large stones. Target 0.14–0.23 perceptual roughness on polished areas and a dark lower sill around a textured red-orange throat. Eliminate rest emission. Keep optical F0 and the two moment banks.
Rejected a global blur and extra diffuse pigment because they would erase the quiet glass and the sharp mineral edges together. Use local-space thermal breakup, attenuate the direct jaw source outside the cavity, reduce red clipping and preserve white-hot eye cores.

Observed — the eyes lead the roar again, the black sockets and forehead scar read at rest, and the glass retains the mineral detail. The lower lip reflects a white stripe, the throat looks stippled, and the blast still has a pink cast. Body fissures read better in the blast than during the roar.

## 2026-12-12 15:40:45 KST — Vent, storm and depth

Hypothesis — break the smooth cone by moving the ash boundary in 3D with height-dependent eddies. Feed a taller split fountain through the near ash, expose the launch paths and let the vent light scatter into its banks. Reduce broad cloud illumination and leave a cool break opposite the orange up-light. Reduce competing terrain slope and contrast, push successive ridges into cold ash, and lower the rim on the flanks away from the grab. Expect visible jet structure above both hands at 7.05 s and clear dark shoulder contours at 4.28 s.
Rejected changing focal length, adding a screen glow or multiplying the current fire intensity because all retain the smooth funnel and the shoulder tangencies.

Observed — the storm is cooler and the erupting ash has torn edges. Hand silhouettes separate from the cliffs. The jet still tapers like a single candle, sky detail shows through distant rock, and the bright undersides make the feet appear to float. A bright dot under the jaw distracts from the eyes. The new throat has softer internal detail.

## 2026-12-12 15:42:18 KST — Contact and final lighting

Hypothesis — use distance to all eight posed heel/toe stones to weight contact shade on the deck. Block reflected vent light at the landing plane, occlude the direct vent and confine jaw emission to the actual aperture. Separate the distant ash colour from the directional sky. Split the jet by shearing and advecting a second stream. Aim for two readable arcs, no luminous soles, and a stable dark floor under both feet. Add a live 1–3× lens control for a real 2× portrait using the same path tracer. Check the preceding beats for occlusion regressions.
Rejected darkening the entire lower frame because that would hide foot placement and mute the first three beats. Keep the default lens unchanged.

Observed — the feet now plant in visible contact shadows. The lip and surrounding cheeks separate from the furnace. Seven full-frame HDR audits were black (zero failures). A second jet is weak, and the 2× portrait trims the top corner. Early beats expose an isolated mound behind the rim. Far peaks read as pale cut-outs against the dark sky. The grammar script completed file checks without reporting a source error, then stopped at the unrelated AGENT_CARD.md size (1605 tokens versus <1400). Run its two recognizers directly too.

## 2026-12-12 15:43:50 KST — Skyline and studio balance

Hypothesis — taper the high rear wall into the cliffs and use shared horizon scattering to connect sky and peaks. Use a wider, turbulent cross section in the molten column, a little more hot ejecta and cooler silver on the studio crown. A 1.78× portrait should keep the entire jaw and crown. Expect the apex and blast silhouettes to interrupt several layers of receding rock without an isolated tower or a pale contour.
Rejected uniformly lowering the landscape, which would erase the vault's height cue. Preserve the grab and deck masks. Keep earlier PNGs for comparison.

Observed — the lens now holds the crown and chin, the rear tower has gone and the storm horizon reads in depth. The studio is colder and the eyes stay dark. At full size I can see small fragments of distant peaks apparently floating above the ridge in the portrait. This is visible against the lighter sky.

## 2026-12-12 15:45:23 KST — Stabilize the horizon

Hypothesis — the terrain marcher advances by a fraction of vertical clearance. Adjacent rays see different horizontal samples and a high ray can intersect a summit the lower ray skipped. Sample at the same horizontal ranges up each column instead, with intervals growing from roughly 6 cm on the landing to 1 m at the 66 m far clip. Preserve seven bisections and the nearer geometry limit. Expect connected silhouettes in the portrait and blast, and no change to studio pixels.
Rejected silhouetting a background card or painting out fragments because both fail in motion. This is a heightfield sampling change only.

Observed — the ridge now stays attached above the brow. At 66 m the last step is closer to 1.8 m than the initial 1 m estimate. The peaks still have a stylized sawtooth profile. Compared with the prior studio run, four of 921,600 pixels changed (maximum channel delta 11/255), so I do not claim repeatable hashes across all launches. The final three stills and corresponding live captures agree exactly in decoded RGB. Seven final HDR checks flagged no pixels.

## 2026-12-12 15:46:58 KST — Delivery

The grayscale comparison keeps the two eyes and throat separate in the roar. The blast separates the raised arms from the ash while retaining a small hot core. The studio is deliberately dark, with residual Monte Carlo grain on the dais and limited detail in the abdomen. The close-up shows the fractured brow, the swept shoulder reflections and a square sill. The mouth and some far ridges remain stylized.

Matched Metal captures used target/lab/loft still with unmodified camera settings at 0 s (main, 960×960), 4.28 s and 7.05 s (epic_movie, 1280×720), 16 paths. The extra portrait used loft-tools serve at 4.28 s, 1600×1000, portrait_zoom 1.78 and 32 paths. All live beauty requests explicitly set audit_hdr to 0. No external audio table was loaded. All GPU batches ran under agent-build --gpu-burst on the Apple M4. Times are individual observations under shared host conditions, not benchmark comparisons. The archive retains lossless inputs, intermediate rounds, logs and the Pillow assembly script in work/. WebPs use quality 95. I inspected the four final WebPs and grayscale thumbnails.

All four edited Loft sources passed loft check and both grammar recognizers. Composite and capture_carved also passed loft check. No Rust or core changes. The complete grammar utility still fails the independent AGENT_CARD.md token-count gate. No video, temporal quality score, separate material specimen suite or direct FLUX pixel comparison is claimed.
