# Hour 3 · Epoch 2, Batch 2B dispatch

**Gate release on V01.** Freeze M12.5/A02 cameras, masks, lamps and exposure. Dispatch A04, C03 and E02 against one carrier manifest. Start D04 and P05 in parallel. Missing evidence keeps release open.

## V01 · One dressed M13 frame

Run one shared 1024² render graph per portrait. Map R02’s 592-byte records to R01 anchors. Seat E02 heads and C03 geometry on A02’s dressed rig, then deform once. Feed those vertices to F03 visibility, A04 transport and B03 roots. Replace F03’s seated light coefficients and B03’s frozen receiver, shadow and packet tables with current inputs. Refit swept tiles on pose or camera changes. Reject stale IDs, dropped spans, invalid bounds and mismatched pose/transfer generations by fault injection.

| Moving M4 Metal allocation | ms |
|---|---:|
| F03 visibility and material shading | 4.50 |
| A04 refit through eyes and SSS | 2.20 |
| B03b including binning, coverage and finish | 3.80 |
| Deformation, remaining passes and margin | 1.50 |
| **Elapsed frame p95** | **12.00** |

Discard 30 warmups per exclusive M4 block. Sort 300 elapsed spans (last end minus first start). Take the median of sample 285 across three uncontended blocks.

**Troll is at risk.** [F03 motion](../epoch_2/F03_rest_space_moments/metal/) shows 3.79/11.57 ms Elba/Troll actor p95 (40 contended frames, summed pass increments). Cold replay counted 18.64M capsule tests. Cull rest-space groups only if minimum possible distance divided by maximum width exceeds the best normalized distance. Skip branches whose depth upper bound falls below the winner. Preserve ties, ≤28 MiB added storage and ≤0.100% linear NRMSE against uncached Metal under roll and jaw motion.

### B03b · Cut exterior cost and repeated scattering

[Metal traces](../epoch_2/B03_ordered_groom/metal/) put Fair, Elba, Heroine and Uruk resolve **minima** at 4.47, 6.21, 10.94 and 9.47 ms. Their 40-frame p95s imply **1.80×, 2.40×, 3.98× and 3.40×** speedups to reach 3.00 ms. Elba and Heroine flag contention. [Replay](../epoch_2/B03_ordered_groom/metrics_b03.json) saved 9.58% of visits. Heroine’s exterior accounts for 3.447M/5.710M visits, all ineligible for stopping.

**Cut exterior work first.** Compact packets by wind sector (2.512M Heroine rejects). Replace 128 point tests per boundary span with 16 staggered row clips. For offset $w$ and segment $d$, let $u=w\cdot d/|d|^2$. Intersect
$0\le u\le 1,\ |\det(d,w)|\le |d|(r_0+u\Delta r)$
with each row. Add endpoint discs on their respective half-lines. Pack eight bits per row. Retest ambiguous boundaries and degeneracies exactly. Union knot masks per root, retaining maximum optical depth and nearest hit.

**Merge identical chunks.** Emit by depth/ID only below the next unread bound. Protect brows, lashes and B01’s ordered pair LUT. Reuse the first span’s prelit sources throughout each homogeneous run. Collapse $k$ identical four-unit chunks, then fold the remainder. Per channel let $R,U,F,B$ be B03 reflection, transmission and front/back sources, $H=e^{-4}$. Tabulate per material and count.

$$
M=\begin{pmatrix}U^2-R^2&R\\-R&1\end{pmatrix},\quad
M^k=a_kM+c_kI,\quad W_k=\sum_{j=0}^{k-1}U^{k-1-j}(HM)^j.
$$

Use $a_0=0,\ a_1=1,\ a_{k+1}=\mathrm{tr}(M)a_k-U^2a_{k-1}$. With $z=(Q,1)^T,\ (x,y)^T=M^kz$, advance the [B03 prefix](../epoch_2/B03_ordered_groom/REPORT.md) in one step.

$$
(Q',T',h')=(x/y,TU^k/y,hH^k),\quad
f'=f+T^2Fa_k/y,\quad b'=[U^kb+h(HF,B)W_kz]/y.
$$

Cap blocks at eight. Replay uncertain denominators. A 512-case f64 check differed from scalar folding by <7.1×10⁻¹². Enclose f32 rounding and retest after half storage.

**Stop on bounded final color.** With remaining source sums $S_f,S_b$ including queued chunks and maximum reflectance $r$, set
$E=b+[(2T^2+h)S_f+hS_b]/(1-r)$.
Recompute outward bounds for each lamp bank. For background $L$, interior error is bounded by $E+hL$. Exterior color divides by opacity. Bound final mean subray transmission by $g$, the product over full masks already seen. Since ballistic transmission cannot increase, use
$(E+hf)/(1-h)+g|L-f|$.
Return opaque $f$ only during passive volume replay without protected fibers, when $h$ and exterior $g$ are below $10^{-4}$ and each channel bound $e$ satisfies $1.001e+10^{-7}<10^{-4}$. A $10^{-3}$ cutoff exceeds the 0.000271 upward margin from half-stored +0.0389825. Require reversal within 1.5% of +0.038673, moving opacity MAE <1%, zero holes or lost spans. Ablate each change by density. Charge all displaced work to the 3.80 ms groom.

### Armor and casting

[Opus](../epoch_1/audit/CLAUDE_OPUS_EPOCH1_AUDIT.md) found 82–92% of surviving dashes at unchanged M12.5 pixels. Replay [both dash masks](../epoch_1/A02_roster_multibounce_light_rig/score.py) on lossless Mordor/Uruk crops $[152,855)\times [700,865)$. Log triangle, flat part, minimum barycentric, depth32f gap in ULPs, normals, visibility and pre/post-groom Y. Toggle unit lighting and draw order independently. Flipping near-ties warrant deduplication or physical separation. If quarter-pixel jitter exposes gaps, split T-junctions and weld positions, preserving chart corners. For stable winners isolate part 24’s metal override, derivatives and visibility modes 5/7/8. Target zero artifacts through motion, preserving strap gaps. Require ≥75% reduction per crop.

Seat the [Silvan High Elf](../references/elf/tauriel_portrait.png) from the Tauriel reference. Seed R02’s tip at [7,40,28] mm lateral/up/back. Fit the helix tight to the temple, 32–38° behind vertical. Roll the rim, transmit warm light through thin tips and sweep copper-auburn braids behind exposed ears. Feather the widow’s peak. Drape two framing tendrils. Frame high cheekbones, slender bridge, hooded almond lids and narrow chin with satin skin. Recertify blink and guide contact, requiring ≤1 mm forehead clearance p95.

Require blind means ≥8/10 for Elba, Fair, Mordor, Uruk and Troll, again including freckled Heroine. Score Elf separately against 8/10. Keep Elba eye dark share 5–15% at Y≤12, cheek span ≥40, frame p1 3–20 and face Y≤8 share ≤2% (Troll ≤10%).

## C03 · Sculpt the measured error

For Mordor, target [G03’s projected corrections](../epoch_2/G03_offline_photo_residuals/REPORT.md) $d=(-6.35,-17.32)$ mm at the viewer-right cheek and jaw. Minimize $\|J_{\rm contour}\delta-d\|^2+\lambda\|\Delta_S\delta\|^2$ with lips, lids and weld pinned. Reproject after each step. Confirm the sign in another pose before promotion. Preserve 1.337/1.222 mm folds within 5% and zero new contacts. Replace frost with load-driven bruising $(I-\ell^2\Delta_S)c=s$, tuning diffusion and source strength to halve >10 mm chroma RMS at fixed exposure.

Steer Troll principal trunks toward geodesic bisectors by $25^\circ\sin(2\alpha)$ for signed tangent mismatch $\alpha$, smoothing over 0.3 pitch. Weld first contacts. Cut p95 straight runs within 10° by 40%, retaining 100% rooted length, ≤507 near-square junctions and 2.871–3.509 pitch ratio. Share jaw seam positions, smooth normals and capsule candidates across chart copies. Require zero ear-to-chin jumps through roar. Replace Uruk’s horizontal cutoff with a tapered palm pressure contour warped by scar banks and pore loss. Keep subnasal coverage zero, bare Y 60–80 and study ≤6 ms.

## E02 · Choose the view that resolves the jaw

Seed Elba and Fair (Hemsworth) with 69/97 reciprocal G03 matches. In prior-whitened coordinates eliminate per-view camera, expression and lighting by Schur complement. Choose the second real view minimizing $\mathrm{tr}[J_{\rm jaw}(I+H)^{-1}J_{\rm jaw}^T]$ for stacked information $H$. Jointly fit shared identity with confidence-weighted Huber contour, landmarks, masked DINOv2 cosine distance and >10 mm shading residuals. Prioritize lateral midface (32/35% of macro energy). Test local 2–10 mm chroma RMS targets (.073→.053 and .030→.049) under relighting. Reject global gains.

Halve jaw variance, increase $\mathrm{tr}[I-(I+H)^{-1}]$ and beat PCA by ≥15% on both contour and shading RMS on untouched photo three. Run orbit-only and DINO-off controls. Require no landmark/contact regression and ≥4/5 blind four-way IDs each. G03’s single views leave likeness open. Seed footprint-filtered melanin freckles across Heroine’s nose and cheeks in rest space. Keep specular unchanged.

## A04 · Refresh visibility on unseen speech and roar

Trace 4,096×8 fine and 512×64 coarse cosine rays, 512×16 extra at changing blockers, jaw and collar, 4,096×2 lamps×2 disc rays and 2 eyes×2 lamps×256 Snell paths×2 segments. **92,160 segments** require ≥41.9M/s before overhead. Normalize SSS once. Deposit Fresnel-transmitted iris flux with unit-sum footprints.

Refit on device. Balance reciprocal $F_c$ to current blocked fractions $B_c=\mathrm{diag}(1-V_c)$. Set $K=B_c^\dagger F_c$, with open rows zero. Restrict direct light to patches. Iterate $u=KR_c(D_c+B_cu)$. With fine blockage $B$, convex $P$ and gather $G$ closing to $1-V$, output $D+GR(D+BPu)$. Require $q=\|KR_cB_c\|_\infty<1$ per pose/channel and $\|GRBP\|_\infty\|r_u\|_\infty/(1-q)\le 10^{-4}$ for returned residual $r_u=KR_c(D_c+B_cu)-u$. Reject failures. Measure sampling bias separately.

## D04 · Closed volumetric SDF head

Reuse D03’s 62,528-byte atlas design with outward-rounded BVH bounds. Rhino’s 6.75 ms minimum and 9.02 ms p95 are contended. Fit cranium, helix and lips with ellipsoids and tapered sweeps. Subtract nasal channels and oral vault before adding separate teeth. Use min/max signed distance bounds and analytic quadratic events without camera rebuilds. Audit oriented crossings against unpruned f64 intervals including tangencies. Certify connected air by overlapping positive-clearance balls through both nostrils, beneath the helix and between teeth. Require zero unresolved rays, no rear mirroring, ≤1% width symmetric outline p95 on five withheld GNM clay views, ≤12 ms and blind ≥7/10 against C3’s 4.5.

## P05 · Proofs and matched M4 ablations

**#5 · Ordered hair.** Prove passivity, block composition and tail bounds. Separate angular, interpolation, truncation and storage errors. Run 2,097,152 paired histories per reversal order. Require ≤1.5% against both 95% interval endpoints. Compare mixed, direct, B02, uncut B03, cut and merged on identical guides. Retest preliminary Elba/Fair 8.4×/10.8× median gains without contention.

**#6 · Moving radiosity.** Prove furnace invariance by positive row closure even at $q=1$. Reserve uniqueness for contraction. Compare frozen, first and full (A03 worst jaw 148.48/4.99/2.00%), stale additive, captured and fresh visibility against 262,144 paired shirt paths (.04/.82) per region, including ±35° turns and 30 mm collar releases. Require jaw ≤3%, mean beating first, indirect collar ≤10%, zero release lag, furnace ≤1 and iris flux error ≤5% versus independent rays.

## Hour 4 · Epoch 3 experiments

1. **Identity under restyling.** Within R01’s protected subspace maximize minimum multi-view facial feature separation over independent B03 groom and skin swaps. Test 64 unseen seeds per 16,384-member group. Require ≥90% four-way cross-style recognition, ≥2 mm bare anchor RMS and renewed swept-contact certificates.
2. **One world visibility query.** Merge D03 occupied intervals and posed triangle hits by certified depth order. Split overlaps until ownership resolves. Feed both into A04’s reciprocal exchange. Move a hand through louver shadows. Require zero ownership errors against exhaustive traversal and ≤3% cross-material bounce error against paired paths.
