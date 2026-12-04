# Obsidian Monolith Golem · Study 03

## 2026-12-04 04:59 UTC · Plant, pivot, and strike against the original sculpt

### Direction and prediction

- Keep the 65 original body stones and the original head sculpt. The eyes are the focal point. First read the low silhouette, then the mouth, then the alternating fists and the final reach.
- Warm raking key light picks out the front planes. Cooler skylight fills the far planes. Warmth belongs mainly to the eyes. Dark backdrop, middle-value stone planes, and bright embers are the three value groups. Keep the upper corners and the space outside the arms quiet.
- At 2.40 s the body faces roughly 43° away. The screen-left fist stays at its initial world position through 3.03 s. The head leads the shoulders, then faces front by 3.58 s. Two explicit stepping arcs bring the feet into a wide base.
- The roar opens between 3.77 and 4.12 s. A roughly 0.22 m jaw drop and a 20° head tilt should make a dark mouth opening legible from the low camera. The opposite eye remains visible when the head tilts.
- The impact score is screen-left at frame 136, screen-right at 145, screen-left again at 153 (5.667, 6.042, 6.375 s). A fast strike closes the distance, then a damped impulse moves the rib cage back. The opposite fist stays clear of the sternum. The final wrist span should exceed 4.8 m, with a full silhouette inside frame.
- Inspect a matched clay sheet before the beauty pass. Score the sequence on the 24 fps lattice. Expect 192 frames for the 0–8 s timeline, with the opening staged as an approach handoff for the separate gait study. The reused Vis64 visibility and shadow graph should be materially cheaper than the existing 16-SPP transport. Predict 20–60 fps as a target to measure, with capture and shader compilation accounted for separately.

### Alternatives considered

- Whole-character rigid rotation would pull the loaded fist across the floor. Use world-space pins and a two-link solve instead.
- Pose by translating every stone independently would stretch the joints. Rotate each attachment with its segment and reuse the bind sculpt and support planes.
- Use the authored analytic head for the preview so the head, eyes, mouth cavity and shadows share one posed transform. Rebuilding the 128³ volume per frame would spend preview time on geometry the analytic sculpt already provides.

### Observed result

The warmed server compiled the scene, but the first clay request stopped on an ambiguous audit parameter. The checker also reported a head Lipschitz bound of 85.75, high enough to threaten tracing through the mouth and brow.

## 2026-12-04 05:05 UTC · Restore a shared audit control and tighten the head certificate

### Direction and prediction

- Import the original audit callback so every request can set the single `audit_hdr` control. Express the rounded sagittal coordinate as a 2D norm. It has the same radius and an analytic Lipschitz bound of 1, while interval differentiation of `sqrt(x*x + c)` divides the maximum slope numerator by the minimum denominator.
- Keep the bounded posed trace and the mouth sculpt. A separate moving volumetric bake would duplicate the visibility and transform path. Expect the head certificate to fall below 8, and the first clay frames to show the original slab silhouette and a distinct opening.

### Observed result

All 16 clay views rendered. The head trace bound fell from 85.75 to 4.34 and the sculpt is readable from all angles, but every view kept the bind pose. The only screen motion in the sheet came from the editorial crop. The warmed server loads a picture-only runner, which omits the scheduled laws.

## 2026-12-04 05:06 UTC · Route capture through the motion sampler

### Direction and prediction

- Test the warmed `loft clip` path on frames 136–138. It samples the scheduled laws before drawing. Expect bent elbows and a visible left fist at the sternum, with the three frames visibly different.
- Keep the score authored in Loft. Duplicating the score in Python to stage poses or hiding motion behind camera zoom would invalidate the study. If the snapshot path repeats expensive host setup, evaluate a scene-authored capture path once per loaded bundle.

### Observed result

Native clip moved the character across all three frames. The first wrist reached inward, but the fist and cocked opposite hand crowded the eye line. The probe spent 19.93 s in CPU snapshot builds for three frames. Its 49.20 ms sampled GPU p95 included shared contention and does not describe the 6.6 s/frame export path.

## 2026-12-04 05:08 UTC · Pose once per frame, then trace tight projected proxies

### Direction and prediction

- Dispatch the same Loft score once per stone into an authored table. Use the original support planes and analytic skull, with a projected bounding quad per part in the camera and shadow passes. Camera depth resolves overlaps, and the shadow pass sees the same poses. This should keep the server hot across all 192 frames.
- Lower the strike targets and the cocked wrists. The landed fist should read below the chin, while the other fist sits outside the face silhouette.
- Retain the stock Vis64, HDR, depth and shadow targets. The fixed bounds isolate playback from the snapshot compiler, and analytic tracing retains small geometric details that a low-resolution baked mesh would lose. Aim for request p95 below 0.20 s and GPU p95 below 50 ms at 768×512 under shared load.

### Observed result

The two proxy clay sheets show movement on the server. The planted opening, readable head tilt and mouth, and raised palms all separate. The two strike poses still put the inside fist near an eye. The tight crop also trims the outer fingers at roar apex and leaves little headroom at the challenge.

## 2026-12-04 05:12 UTC · Put the strikes on the ribs and protect the silhouette

### Direction and prediction

- Bring the striking wrists down 0.25 m and tip the curled knuckles forward before yawing them into the sternum. The tilted fist should touch the ribs around 1.8 m above the dais while leaving both eyes legible. Reduce the guard height and let the opposite wrist recoil out.
- Reduce the optical push on the roar from 16% to 12%, pull elbows inward slightly, and leave more margin above the final palms. Keep the framing wide for the opening support change.
- Add a small breath and head watch to the existing held approach handoff over 0–2.4 s. A synthetic gait would overlap the separate locomotion study and weaken the contact handoff.

### Observed result

The reduced crop keeps both hands in view on the roar and final front pose. The opening beauty frame has readable amber eyes and broad obsidian planes. The stronger wrist flex recovered much of the screen height gained by the lower target, and the active fist still overlaps an eye in the chest-beat clay frames.

## 2026-12-04 05:15 UTC · Land each strike on the middle rib course

### Direction and prediction

- Drop the wrist target below the head another 0.30 m, to 1.45–1.50 m in bind space. Maintain the knuckle orientation and use the middle rib course as the landing point. Expect each impact to read distinctly below the eyes and the opposite fist to remain outside the face.
- Pull the wrist backward by 3–4 cm to follow the middle rib course, whose front face sits behind the upper plate. Keep the same strike and recoil timings so the change can be judged frame-for-frame.
- Keep the framing reviewed in the previous sheet. Replace the duplicate pivot diagnostic with a three-quarter view of the first chest impact and use a shallower angle to inspect the raised stance palm.

### Observed result

Both eyes stay visible at the three contact frames, including the third strike where the first fist returns. The three-quarter clay view makes the wrist-to-rib path easier to read because the front camera foreshortens the impact depth. The torso springs back after each arrival. The chin settles forward as the hands open, and the full silhouette stays inside the delivery camera. The roaring brow and lip show a little shadow aliasing at native size. The score reads as a 6/10 motion preview on the absolute character craft scale. The approach is a held breathing handoff and the sound and fracture emission sit with their respective studies.

## Delivery verification

- Source revision rendered: `735955cc`. The archive includes the bind-pose failure, native snapshot probe and intermediate contact and clay renders under `attempts/`.
- The delivered AV1 preview decodes to 192 frames at 24 fps, 8.000 s, and 768×512. Inspected all decoded frames in six contact sheets, both final clay sheets, the 8-frame filmstrip and the 12-frame storyboard. Also reviewed the storyboard in grayscale.
- The linear HDR audit covered all 192 frames and found zero non-finite pixels. Frame 136 (5.667 s), 145 (6.042 s) and 153 (6.375 s) are the three authored impact endpoints. The beauty sequence has 188 distinct lossless reframed images before encoding.
- Apple M4 Metal at a shared 10% allocation measured 32.65 ms GPU p95 and 208.8 ms render-request p95. The GPU measurement met the 50 ms target. Request p95 exceeded the 200 ms target by 8.8 ms. These are shared-run measurements.
- The prebuilt `loft check` passed for all three changed Loft files. Both independent grammars accepted them. The grammar wrapper separately reports the original `AGENT_CARD.md` at 1,400 tokens against its strict under-1,400 limit. The workspace-wide static suite was incomplete. The branch diff under `crates/` is empty.

Reproduce with `uv run --script scenes/monolith_golem/render_acting.py ARCHIVE --gpu-util 10`. Add `--review` for the clay sheets.
