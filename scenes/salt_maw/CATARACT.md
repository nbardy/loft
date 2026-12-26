# Cataract

[Shot review](../../out/sandworm_atlas/cataract.html) · [Portable concept sheet](../../out/sandworm_atlas/Salt-Maw-Cataract.html) · [Recipe](cataract.json) · [Undercurrent](UNDERCURRENT.md)

Protect the white curl behind the shoulder and the clear strip of sky under the belly. The first mass to leave the dune should read as part of the crust. It should fall through the amber veil while the upper curl is still climbing. At the receiving end, watch the lip cut through first. The head should hold its orientation and the buried ridges should take the load.

The three AI concept plates set the look. Only images labelled Loft on the review page are captures. The review generator includes those as the stages finish. Keep the images separate from the graph, which uses no painted backplates.

## What the seven controls change

Each control defaults to zero on [the story graph](story.loft). The [earlier scene](main.loft) keeps its original annuli. The paired review frames use the same time, lens, shutter, light and grade on both sides.

| Control | Cut | What to look for |
| --- | ---: | --- |
| `bank_break` | .89 | World-fixed plates rise in sequence, lose support as the material leaves and sag into the opening. |
| `clod_share` | .31 | Chance of joining an eligible group of packets. The measured mass fraction depends on the discharge. |
| `plume_roll` | .94 | Broad breaking curls reach above the jaw with gaps toward the centre of the arc. |
| `pearl` | .86 | Forward sun through the upper curl, warm sky return under the rolls and reduced grid contrast. |
| `shell_wear` | .92 | Long changes in the dorsal silhouette, uneven spacing, and broken tips in the same surface used for contact. |
| `throat_growth` | 1 | Five ranks of swept hooks. The tallest crowns cluster on raised muscle bands. Shorter successors expose the lining between them. |
| `patina` | 1 | Worn high points, dark roots, wet edges and warm transmission through thin tissue. |

## Motion and material

The inherited action 7 drive holds 25.2 m/s along a 192 m body. Its 63 m pitch and three left-handed starts imply a loaded rate of −8 rpm. There is no prescribed whole-body spin. The [contact audit](../../tools/loft-verify/salt_maw/crossing.py) checks the head, free arc and loaded sections separately. The free-body path is prescribed. Gravity acts on the ejected sand.

* [Crust](sculpt.wgsl) reads a quarter second of bed loss and the recorded entry station. The release varies across deformed plates anchored to the bank. For height H the free return starts as H(1 − gt²/(4H))² until the first zero. Its initial acceleration is −g. This gives a soft stop without stretching the entire mesh after the worm. The displacement represents attached material and adds no volume to the ledger.
* [Release](leap_spray.wgsl) divides the discharge into 147,456 integer intervals. Cross-boundary packets stay loose. Contiguous intervals inside a single time and cell can join groups with a nominal span of 6–48 slots, with a minimum volume of 164/4096 m³. One leader takes the impulse and records the exact debit in `ClodMass` (313 × 3,072 u32, 3.67 MiB). [The low sheet](drift_sheet.wgsl) receives the residual. The existing air and bed ledger counts the entire original issue once.
* [Release from the screw](pocket.wgsl) follows a material address on four moving samples. The extra tangential impulse is bounded by traction. In free flight the compacted mass has no wind drag. Bracket contact in 80 ms steps and bisect 11 times against the local tangent plane. Remove normal velocity, spend friction against slip and return all integer units to four adjacent bed cells after a short skid.
* [Visible pieces](grains.wgsl) use a rotating solid with 14 faces. Its three scale factors have unit product before volume matching. Each covered pixel takes four joint time and spatial samples of seven slab pairs. Twelve depth samples estimate sun visibility across the piece. Scene depth hides its back side. The existing optical buffer still averages overlapping fragments. There are no mutual rigid-body collisions. The collision proxy is an equivalent sphere over a reference surface, so the transient crest and every individual corner are not resolved.
* [Cloud](lift_dust.wgsl) releases from two moving clocks. Predicted first-front speeds are 13.88 and 16.53 m/s. Following rolls read the bank load on the 8.6 m rim. A compact curl wraps the radial section, with its slope dying before the next fold. This upper layer is a procedural optical reconstruction. Only the settling sheet and ejecta have the measured mass budget.
* [Light](return_light.wgsl) reuses the six neighbour taps. At an open face the incident field takes a share proportional to the lower of the two densities, divided by twelve. With uniform density, an interior three-axis alternating signal should retain 14% contrast at this setting before sky or ground return. The [camera](air.wgsl) blends toward 0.5 + 2((1 + cos θ)/2)³, whose angular mean is one. Return light is a low-order estimate with a second sky contribution and the lit bank. It is not an unbiased path trace.

## Shape continuity

[Horn growth](rugae.wgsl) varies large banks at roughly 21 m, scutes at 4.7 m and chips at 1.72 m. These sit in rest coordinates. A change of pose carries the relief with it. The coarse contact chart cannot resolve all of the smallest chips. [The collar](shade.wgsl) blends two finished materials where the wound and annular bands meet. Interpolating their different windings would introduce a ring. Surface detail is filtered against the projected chart footprint. [The hooks](fangs.wgsl) reuse the original 144 charts in groups of 24, 24, 32, 32 and 32. A radial limit on the centreline leaves over half the socket radius clear.

The 26 December follow-up after fetching origin used [102 recent branch names](../../out/sandworm_atlas/cataract/heads.txt) and [509 commit subjects](../../out/sandworm_atlas/cataract/subjects.txt) since 19 December KST. The earlier inventory is in [Undercurrent](UNDERCURRENT.md). The relevant change on main is the repaired Continuum footprint code in `49acd48b`. The human portrait bank and the tiled hair compositor have different chart and coverage assumptions. The latest rhino and crab changes in `2f6ef773` support testing visible contact points independently of the controller. Their JavaScript gait code stays outside Salt Maw.

## Verification and reproduction

The native build at 1440 × 720 compiled 130 modules and scheduled 122 passes. The two Loft files passed the independent grammar recognizers. WGSL lint on 16 changed shaders reports 18 group-convention warnings and zero errors. The [independent CPU reference](../../tools/loft-verify/salt_maw/check_clods.py) covered 20,395 packet boundaries, 77 crossing packets, 206 synthetic clods and 1,854 deposit sites with zero lost units. On 7,420 planar contacts the greatest late hit was 39.06 μs rounded up, below the 40 μs limit. The volume mismatch was 1.08 × 10⁻⁸ relative. These figures describe the reference checks. Use [the review page](../../out/sandworm_atlas/cataract.html) for GPU results when available.

Run from the root with the local Loft executables on PATH. The pipeline manages build and GPU scheduling. Preserve existing frame receipts when resuming. For a new recipe use a new parent directory with the last component `cataract`.

```sh
uv run --offline --no-project python tools/loft-verify/salt_maw/check_clods.py
tools/loft-verify/salt_maw/undercurrent.sh out/sandworm_atlas/cataract
```

The GPU job checks both banks, the total ledger, the per-cell debit, the landing times, optical decay, light attenuation and repeatable seeks. It then records seven matched pairs, a 3200 × 1600 six-exposure portrait and the 348-frame cut at 24 fps with a stereo track from the ledger. Inspect the bright crest, dark jaw opening, contact at the far bank and the settling cloud in that order. Only keep a change if the throat stays readable and the sand falls away from the moving body.

### Recorded graph measurements

The 256 × 128 diagnostic run of `135523f6` passed [all 34 checks](../../out/sandworm_atlas/cataract/verification.json). This was the GPU simulation with buffer readback. It measured 3,058 compacted clods and 753.225 m³ in that population out of 2,640.085 m³ lifted. The remaining 1,886.860 m³ fed the loose fraction. Per-cell debits stayed within the actual discharge. The final bed ledger recorded 2,414.004 m³ returned in bounds, 226.082 m³ beyond the boundaries and zero lost integer units. The loose tracer's greatest relative drift was 4.33 × 10⁻⁹.

The measured forward travel ranged from 25.19897 to 25.20044 m/s. The peak loaded twist was −7.9934 rpm with a stationary neck about its axis. First contact at 6.17023 s on the simulation clock falls 4.92023 s into the cut. The review chart uses the measured [two-frame discharges](../../out/sandworm_atlas/cataract/solid_release.json) and [shot clock](../../out/sandworm_atlas/cataract/audio/ledger.json). The [stereo cue mix](../../out/sandworm_atlas/cataract/audio/Undercurrent.wav) uses the same crossing and landing events.

### Shedding study

The hard pieces in the first wide hang too long against the white opening below the arch. [Shedding](shedding.json) keeps every packet's trajectory and landing ledger. It changes the optical representation in flight. Each release has an erosion time set by its radius, launch speed and a stable per-packet variation. For remaining radius fraction r, the camera sees a solid core with volume fraction r³. The missing fraction 1 − r³ goes into four symmetric pairs of volume samples centred on the same ballistic point. The original angular rate is retained as material comes off. The cloud is an estimate of near-field dispersion. It has no separate landing solve and is clipped at the edge of the optical grid.

This comparison also uses shallower, less regular pleats, with stronger branching toward the throat. Zero `clod_decay_s` preserves the solid study. The original film uses that setting. Reproduce the eight paired samples after the original cut with the following commands.

```sh
out=out/sandworm_atlas/cataract
tools/gpu_lock.sh --gpu-burst --cpu-cores 1 --mem 1.7 --max-minutes 5 "Inspect airborne breakup" uv run --offline --no-project python tools/loft-verify/salt_maw/shedding.py "$out"
agent-build --light --cpu-cores 1 uv run --offline --no-project python tools/loft-verify/salt_maw/cataract_review.py "$out"
```
