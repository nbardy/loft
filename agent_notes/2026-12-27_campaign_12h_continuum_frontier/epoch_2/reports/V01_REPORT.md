# V01 · M13 live roster

[Proof sheet](v01_m13_roster_proof.webp) · [Machine-readable gates](metrics_v01.json) · [Offline verifier](verify_m13_roster.py) · [Metal run script](metal.sh)

**Ready for central Metal evaluation. Release remains open.** The proof uses CPU arithmetic replay at 1024² with live geometry, half intermediate plates, computed hair and the scene's display curve. All comparisons use uncompressed values before proof layout. No device render, timing or blind rating was taken here.

## Run on the M4

Run from the Loft repository root, outside any other build holder. These commands are reserved for the central operator.

```bash
D=out/campaign_12h_continuum_frontier/epoch_2/V01_m13_live_roster
bash "$D/metal.sh" capture
bash "$D/metal.sh" timing
bash "$D/linear.sh" capture
bash "$D/armor_capture.sh"
```

The first script captures all seven images at 0 and 0.41 s, the 7168 × 1024 gallery, M12.5 and A02 controls, registered face masks and three independent hair ablations. It scores the PNGs with `bash "$D/cpu.sh" verify_m13_roster.py --metal`. The timing arm scores clean blocks only. The linear arm reads back exact RGB bytes and IDs at five times in two cache arms for each of Elba and Troll. The last script isolates the armor material, derivative path, primitive order and illumination. See [ARMOR.md](ARMOR.md) for the trace fields and evidence limits.

For an individual check, these are the underlying commands. Use distinct file stems on repeated trials.

```bash
D=out/campaign_12h_continuum_frontier/epoch_2/V01_m13_live_roster
export PATH="$HOME/.local/bin:$PATH"
mkdir -p "$D/metal"
tools/gpu_lock.sh --cpu-cores 1 -- target/lab/loft render "$D/m13_elba.loft" \
  --variant det-only --size 1024x1024 --time 0 --out "$D/metal/elba.png"
tools/gpu_lock.sh --cpu-cores 1 -- target/lab/loft render "$D/m13_roster_gallery.loft" \
  --variant det-only --size 7168x1024 --time 0 --out "$D/metal/gallery.webp"
tools/gpu_lock.sh --zero-contention --cpu-cores 1 --timing-json "$D/metal/elba_1_1.gate.json" -- \
  target/lab/loft profile "$D/m13_elba.loft" --variant det-only --size 1024x1024 \
  --timestamps immediate --warmup 30 --frames 300 --json "$D/metal/elba_1_1.json"
```

Use the moving 60 Hz clock for timing. For each of three clean blocks, sort 300 elapsed samples after 30 warmups and take sample 285. The result is the median of the three. Use the latest end minus the earliest start. The stage figures sum Loft's successive end increments within the frame. Overlapping Metal queries mean the stage percentiles need not sum to the elapsed percentile. Reject contention, overlaps, missing queries, a pinned clock, a shader change, or a load control above 1.10 ms on either side.

| Per 1024² portrait | Charged work | M4 p95 target | Measured |
|---|---|---:|---|
| Actor | Current ID and depth, visible shading | 4.50 ms | Open |
| Groom | Rim map, clear, bind, bin, deep opacity, resolve and finish | 3.80 ms | Open |
| Light | Shared key depth, seed, 16 steps and gather | 2.20 ms | Open |
| Other | Deformation | 1.50 ms | Open |
| Full frame | Elapsed query span | 12.00 ms | Open |

The eye and material work runs inside visible shading. The final skin spread shares finish with hair. Both fused costs are charged once. The seven-camera [gallery](m13_roster_gallery.loft) schedules seven full-resolution portraits and one presentation pass. The 12 ms target applies to an individual portrait.

## Pipeline

The eight scenes reference three local shaders and local binary resources. Each portrait has its own immutable rig, transfer generation and guide tables. The gallery shares the atlas and fiber LUT. The camera, exposure and lamps are registered to A02 at time zero. Time drives continuous roll, translation, jaw rotation, gaze, key movement and wind. No live scalar slots are needed in production.

1. **Geometry.** [seats.py](seats.py) fits E01 and C02 carriers to the A02 clothing bridge. It compiles the new 592-byte R02 Elf record to seven pinned anatomical fields. The other six use their existing fitted tables. The common vertex pass writes current positions and normals once. Camera depth, lamp maps, eye margins, relief and guide roots read that generation. [SEATS.md](SEATS.md) records contacts, seams, anchors and contour limits.
2. **Light.** [relight.py](relight.py) retraces the dressed geometry at the rest and extended endpoints, including floor, using the A02 disc and path kernels. Forty-eight cosine rays per fine vertex feed an independent fine gather and 512 reciprocal patches. Both endpoint matrices use common rest areas. The live CSR stores their union. Interpolating nonnegative exchange preserves reciprocity and row mass. [moving.inc](moving.inc) evaluates the A03 conditional return with 16 iterations from an interpolated seed. Four dominant patch weights carry the return correction to each fine vertex. The current key depth adjusts visibility. This is a reduced two-endpoint solution. The angular basis, seated eye probes and topology are fixed. The light pass does not retrace the entire scene on each pose.
3. **Visibility and shading.** [m13_actor.wgsl](m13_actor.wgsl) reconstructs current orthographic barycentrics and analytic derivatives from the winning triangle. F03's symmetric second moments are filtered in rest space and transported through the current tangent metric. The atlas fallback remains available. Integer TriangleId has one writer and stays rg32uint. The foreground resolve writes a separate rgba16f Fiber target. Integer ID memory is never used for a half-color store.
4. **Hair.** [m13_groom.wgsl](m13_groom.wgsl) binds live roots and refits the phase inside the selected eighth-cycle for both view and light. Occupancy now weights the deep optical depth as well as the visible tuft. The ordered stream retains protected v5 brows and lashes, the B01 pair response, an exact overflow walk and the first span's source through a homogeneous run. Sixteen staggered row clips, blocks of at most eight and the guarded exterior stop are detailed in [GROOM.md](GROOM.md). Opposite comb directions share a convex long-lock lamp average. A transverse detail term stays passive. The matted bank redistributes 1.9% of its front source toward diffuse sky, weighted by extinction.
5. **Stone and metal.** [clefts.py](clefts.py) moves shared graph nodes tangentially, preserving each junction. Each 5 mm cell lists every segment whose three-width support could reach it. Squared box distance must strictly exceed the current normalized winner times width squared to skip a segment. Stable order preserves ties. The old procedural fault searches are absent. [hardware.inc](hardware.inc) separates worn leather, pressed metal and rivet domes. It uses analytic footprints and a shared energy budget across the transition. No screen-space dash removal is applied.


## Measured results

The three WGSL modules pass the hole check. All eight schedules pass offline, with 423 deterministic passes in total, a maximum of seven storage buffers per stage and zero bytes of workgroup memory. The shared shaders contain zero species tokens. The cache adds 24,117,264 bytes (23.000015 MiB) to an equivalent dressed, groomed and lit forward path. This counts 15 MiB of moments, 8 MiB of integer visibility and 16 bytes of draw data. Both paths pay for the separate 8 MiB foreground. Total declared storage ranges from 116.40 to 184.30 MiB per portrait and reaches 985.16 MiB in the gallery. These are declarations. Device allocation and transient peaks remain unmeasured.

[The verifier](verify_m13_roster.py) rejects a stale in-range winner ID, a dropped span, an invalid bound and a mismatched transfer generation. It checks the CPU captures against their source hashes. The [proof](v01_m13_roster_proof.webp) shows the joined CPU portraits. All seven pass the registered A02 display tests. The darkest first percentile is 6.28 and the highest is 15.44. At most 0.639% of a face mask falls at or below Y 8.

| Portrait | Registered CPU observation |
|---|---|
| [Elba](m13_elba.loft) | Dark share at Y ≤ 12 measures 5.28% and 7.94% by eye, 6.61% pooled. Far cheek span is 48.64. The upper lid drops 1.645 mm. |
| [Fair](m13_fair.loft) | 242 upper-lip line pixels fall to zero. Closing the lip removes 69 visible tooth pixels. Neither lapel jumps by more than three pixels. The registered fit retains 68 pre-existing contact pairs and adds none. |
| [Heroine](m13_heroine.loft) | The E01 portrait now has a filtered spray of freckles across the bridge and cheeks. The first 10 mm of seated frontal guides have 0.538 mm p95 clearance. Fair measures 0.512 mm. |
| [Silvan Elf](m13_silvan_elf.loft) | The ±7, 40, 28 mm tip displacement gives a 34.992° sweep behind vertical. Maximum closed-lid gap is 0.104813 mm over 80 knots per eye with no new eye contacts. Forehead p95 is 0.569 mm. The swept sections use 555 guides plus two nine-guide cheek locks. |
| [Mordor](m13_mordor.loft) | Loaded brow and cheek relief measure 1.336689 and 1.221599 mm on the continuous field. The registered drawn cheek moves −6.353 mm and the jaw moves −2.033 mm. At the A02 view they shift −4.693 and 0 mm. Preserving all 194 neckline welds leaves the −17.321 mm jaw target open. |
| [Uruk](m13_uruk.loft) | Median unpainted Y is 71.66 over 65,749 pixels. No paint survives on the 52,748 sampled subnasal sites. |
| [Troll](m13_troll.loft) | The crack graph has 31,658 segments and 2,898 deflected nodes. Maximum displacement is 4.474 mm. All 157 jaw chart pairs agree in position and normal. CPU capsule tests fall from 18,641,060 in the F03 cold reference to 763,312 at rest and 723,277 in the second pose. The graph and culling both changed. |

**Transport.** The highest endpoint contraction is 0.7696. The sampled residual bound stays below 2.15 × 10⁻⁸. The material furnace has zero overshoots. [The shirt experiment](optical_control.json) compares Elba in 0.04 and 0.82 reflectance shirts with 131,072 paired Monte Carlo paths per region and unchanged direct skin light. At the jaw the reference change is +0.028042, the carrier gives +0.028287 (0.87% error), and the result after spread gives +0.028072 (0.11%). At the socket the corresponding values are +0.002785, +0.002590 and +0.001753. The socket after spread is 37.06% below the pre-material reference. That comparison is diagnostic because the reference omits the finish. The inherited intervention gate uses the jaw.

**Rest space.** The CPU replay samples every seventeenth winner against a direct evaluation at the same reconstructed point. The worst linear NRMSE over fourteen views is 0.000299% rounded up. This test cannot detect a Metal raster or MSL lowering discrepancy. The [linear capture](linear.sh) tests two independent arms on the device and checks IDs and a byte ramp before scoring against 0.100%.

**Hair.** In the standalone ablation, 2,097,152 point tests become 262,144 row clips plus 32,912 exact point retests. Every final row matches. Matrix powers collapse 73,733 folds into 16,384 blocks with a maximum binary32 difference of 3.58 × 10⁻⁷. Two of 49,152 stored channels differ by one half step. In the exterior stress fixture 9,679 of 16,384 columns stop with a maximum observed linear error of 4.77 × 10⁻⁶. Across 14,712 sampled columns in the joined poses, disabling the optimizations changes linear color by at most 6.86 × 10⁻⁵. The stored reversal is +0.0389825, 0.8003% from the reference. The sampled moving opacity study has no holes and less than 0.49% worst mean absolute error. The order test loses no events.

The Heroine view still visits 11.88 million root candidates and takes 19,186 overflow walks. Only 2,736 exterior stops fire. This is the main risk to the 3.80 ms budget. Sampled opacity and two poses leave full motion open. The long styles retain some comb shadows and a visible center lighting divide. Most of the Elf braid is behind the head. Check the two fine cheek locks, mouth corners and ear translucency at native size. The blind 8/10 threshold for each portrait, including the separate Elf comparison, needs independent judges.


**Armor.** Both fixed lossless crops fall to zero black and relative line pixels in CPU replay, including the second pose at 0.41 s. The M12.5 controls at rest had 215 / 221 Mordor and 110 / 136 Uruk pixels. [The audit](ARMOR.md) localizes the CPU residues to screened rivet undersides and the rolled inner collar. At archived Metal hit coordinates the reconstructed A02 CPU winners have no depth ties or missing quarter-pixel samples. Most are outside part 24. The archived CPU and device luminances disagree sharply. The original Metal cause and the ≥75% matched device reduction are **unconfirmed**. The controls preserve separate strap gaps and test the material and derivative path independently.

## Reproduce offline

The checked scenes and their tables are local. Rebuilding uses the existing read-only campaign inputs, compiler and CPU reference headers. From this directory, the short check reuses the lossless CPU arrays in `.cache`.

```bash
bash check.sh
bash cpu.sh verify_m13_roster.py
```

For a full CPU rebuild use the following sequence. The aggregate verifier writes the metrics and proof afresh. After central capture, pass `--metal --timing` to include those results.

```bash
bash cpu.sh seats.py
bash cpu.sh seats_check.py
bash cpu.sh lip_check.py
bash cpu.sh sections.py
for name in elba fair heroine silvan_elf mordor uruk troll; do
  bash cpu.sh relight.py "$name"
done
bash cpu.sh assemble.py
bash check.sh
bash cpu.sh groom_verify.py
bash cpu.sh groom_density.py
bash cpu.sh armor.py
bash cpu.sh armor_probes.py prepare
bash linear.sh check
bash cpu.sh replay.py
bash cpu.sh optical_control.py
bash cpu.sh verify_m13_roster.py
```

The final offline reports, shader hashes and scene hashes live in [checks](checks). Device scores stay empty until the operator supplies captures. No GPU command ran during lane production.

