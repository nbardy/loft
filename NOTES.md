# Volume-carved Western red cedar

## $(date -Iseconds) · Clay and bounded cuts

**Hypothesis / direction.** Show the lower bole of an old Western red cedar with the crown beyond the frame. A lit, upward-sawn branch collar is the focal point. Five unequal buttresses turn the vertical grain outward into the forest floor, and a low cut stump at the left supplies a second end-grain view. Use the established Film Studio cards and matched Grazing Rake. Plan three value groups: dark-green backdrop and deep seams, warm bark and muted moss at mid-value, pale sapwood and occasional weathered edges in the light group. Keep the upper backdrop, the foreground around the plinth, and broad rind faces quiet.

**Physical model.** Inherit B + H and the independent conservative base-field step from the obsidian study. Inherit the existing cedar material's baked donor, periodic hash and Continuum moment ledger. This study adds an asymmetric, depth-dependent cut with staggered ends, a finer interleaved cut, bent stem and buttress geometry, and recession-driven exposure. The branch and stump use independent axial charts and their actual sawn planes expose ring-centred heartwood and sapwood. Reuse the stock three-vertex multi-bounce estimator. Budget 0–38 mm across the relief field, with primary furrow cores authored at 12–38 mm. A 720 mm bark close-up at 800 px should put a 20–46 mm furrow opening across roughly 22–51 px facing the camera. Expect positive same-surface shadow and changed silhouette counts, no cap bark bleed, a full-turn closure error below 0.001, and zero non-finite pixels in the final audit masks. GPU captures use shared allocation, so their timings only describe individual captures.

**Alternatives considered.** The wrapped flat sheet preserved the donor's fine fibres but had no geometric shadow or silhouette evidence. A single height-displaced tube would omit the branch collar and root architecture. Full stretched 3D noise would add anonymous surface activity and a worse stepping bound. A tightly fitted camera assesses the timber at the visible scale without inventing a small crown.

**Reference.** Inspected the archived pairwise cedar sheet and its linked Wright Park Arboretum photograph of *Thuja plicata* before authoring. Native bark around (1810, 550)–(2510, 1250) has broken grey ribbons above burgundy crevices and exposed copper fibres. The camera orientation in the JPEG is sideways relative to the trunk; the final comparison will rotate a registered crop upright. The pairwise archive contains its assembled plate; the original JPEG still resolves at the source path used by the existing capture script.

**Observed result after rendering.** Pending first clay capture.

## $(date -Iseconds) · Preflight the ray budget

**Hypothesis / direction.** Four rotated-grid primary rays can share their intersections and projected footprints across the 32 transported samples without changing which paths are evaluated. Reuse the same stem sites for B and B + H. The primary geometry cost goes from 32 traces to four per pixel, and each distance query constructs three stem sites instead of six. Keep every step at or below the proved bound even in the last fraction of a millimetre.

**Alternatives considered.** Disabling indirect transport would remove the cavity-fill evidence. Bumping the hit tolerance would swallow the fine carving. Both reductions would affect the study's subject.

**Observed result after rendering.** Pending GPU admission. Prebuilt Loft validated the authored schedule. The shared GPU gate is currently waiting on macOS memory pressure from overlapping jobs.

**CPU preflight.** Sampled 30,000 float32 chart points per stem across axial position, turn and recession. Raw height ceiling was 37.69 mm on the bole and 37.80 mm on either limb chart before applying the limb scale. Worst full-turn height difference was 2.20 µm (bole), 0.57 µm (branch) and 1.09 µm (stump). This scores the cut formula only. The GPU threshold mask also measures donor albedo, shading normal and roughness across one full turn.

**Continuity check.** An event reaches at most 63.4 mm about its 128 mm normalized lane centre. A dropped axial neighbour is at least 639 mm from its shifted centre while the longest event has 550 mm support. The slip and staggered lanes therefore close through max/min without exposing a bin edge. The 2.60 m/m wall limit times the normalized lane scale bounds the horizontal profile. Axial wall position drifts at most .77 m/m including chip terms and shared lean. Radial slip contributes at most .78 times the slope of the base. The padded bounds in the shader include those contributions and the chart radius over the smallest active shell radius.

**Static checks.** The prebuilt CLI accepted `scenes/continuum_cedar_tree/main.loft`. Earley and llguidance each accepted the scene directly. The wrapper's author-card check stopped at exactly 1,400 tokens against its strict `<1400` threshold. The card matches the base commit byte for byte.
