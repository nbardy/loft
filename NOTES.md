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

Pending rendered clay.
