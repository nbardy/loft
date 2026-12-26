# Cook 01 · Certified recolorable micro-cavity transport

**PASS on the pooled groupwise benchmark.** All 6,400 edits met the 2.5 percentage point (pp) limit. The eight-group operator reduced mean error by **4.238415×** and p95 error by **5.051460×** against the better connectivity-blind closure per edit. Both exceed 3×. There were zero certificate violations.

**KILLED as a claim of 3× mean improvement in every family.** Grooves achieved **2.748820×**. I applied the 95% accuracy gate both per family and overall, and the 3× comparison to pooled mean and p95. The advantage is largest in narrow necks. For pigments varying inside groups, exact coarse projection failed the accuracy gate.

![Four-panel benchmark](../scripts/cook_01_cavity_plate.png)

## Held-out results

The deterministic suite has 25 profiles per family, including six finite 3D examples each. It spans tilted, stepped and jagged grooves from depth/width 0.4 to 4.5, parabolic, quartic and elliptical bowls including a semicircle, flask and dog-leg necks, and dual-mouth, stepped and Y-shaped chambers. Each family contributes 1,600 of 6,400 cases. No test profile was discarded or used to select the method.

| Family | ≤2.5 pp | Certified ≤2.5 | Mean pp | p95 pp | Worst pp | Gain mean / p95 |
|---|---:|---:|---:|---:|---:|---:|
| Grooves | 1600 | 1571 | 0.311417 | 0.825632 | 1.526508 | 2.749× / 3.284× |
| Bowls | 1600 | 1600 | 0.144716 | 0.366895 | 0.660266 | 3.694× / 4.414× |
| Necks | 1600 | 1600 | 0.076687 | 0.281322 | 1.113630 | 16.485× / 19.256× |
| Connected | 1600 | 1568 | 0.365468 | 1.086629 | 2.267427 | 3.153× / 4.225× |
| **All** | **6400** | **6339** | **0.224572** | **0.757918** | **2.267427** | **4.238× / 5.051×** |
| 2D only | 4864 | 4822 | 0.208004 | 0.642506 | 2.267427 | 4.300× / 5.615× |
| 3D only | 1536 | 1517 | 0.277038 | 1.029572 | 1.904366 | 4.092× / 4.448× |

The accuracy gate required at least 6,080 successes and at least 1,520 per class. Four equal spatial ports (four strips or two mouths split in half in 2D, a 2×2 layout in 3D) make $W^{-1/2}SW^{-1/2}$ agree with incoming normalization up to roundoff. Dividing by $\sum w$ instead scales errors by ¼. The suite does not test unequal port weights or angular resolution.

### Controls and normalization

| Maximum absolute transfer error (pp) | Median | Mean | p95 | Maximum |
|---|---:|---:|---:|---:|
| Eight groups, incoming or symmetric | 0.142718 | 0.224572 | 0.757918 | 2.267427 |
| Eight groups, total aperture area | 0.035680 | 0.056143 | 0.189479 | 0.566857 |
| Well mixed | 0.517768 | 0.998738 | 3.901902 | 16.060763 |
| Scalar compensation | 0.736374 | 1.257088 | 4.478470 | 18.747944 |
| Better blind closure per edit | 0.474776 | 0.951829 | 3.828592 | 16.060763 |
| Single bounce | 1.453883 | 2.936039 | 12.918839 | 26.658563 |
| Scalar with oracle power | 0.289216 | 0.639446 | 2.498122 | 15.392161 |
| Best including oracle power | 0.254671 | 0.548767 | 2.017336 | 15.392161 |

**Extra oracle-assisted challenge — KILLED.** Including the exact total multibounce power in the candidate set yields only **2.443612×** mean and **2.661681×** p95 reduction. This scalar depends on $G$ through $S$ for general edits. Counting it as connectivity-blind would leak the reference solution into the baseline. Pooled median and maximum error reductions against the two blind closures were 3.326668× and 7.083256×. Gains throughout are ratios of summary statistics, with the better closure chosen separately for every case.

### Certificate and numerical audit

All 6,400 comparisons passed at $10^{-10}$. Worst minimum eigenvalues of $\Delta S$ and $M-\Delta S$ were $-5.5903\times10^{-16}$ and $-4.3360\times10^{-16}$. Maximum entrywise excess was $1.4786\times10^{-16}$. Maximum discrepancies for $R=DC$, the Galerkin identity and the baked Gram form were $1.8063$, $1.4646$ and $1.9082$ in units of $10^{-16}$.

| Family | Bound / actual median | p95 | Max | f16 drift p95 pp | Max pp |
|---|---:|---:|---:|---:|---:|
| Grooves | 2.683 | 13.588 | 87.657 | 0.009357 | 0.014183 |
| Bowls | 2.050 | 12.708 | 55.928 | 0.008244 | 0.014430 |
| Necks | 2.211 | 35.550 | 76.554 | 0.004746 | 0.015618 |
| Connected | 2.342 | 12.276 | 66.138 | 0.006558 | 0.012454 |
| All | 2.304 | 15.057 | 87.657 | 0.007636 | 0.015618 |

The bound cleared **6,339/6,400** edits with zero false accepts. It left 29 grooves and 32 connected edits unresolved. It cleared every neck despite the 35.55× tail ratio. Its absolute p95 was 1.629223 pp and maximum 5.607383 pp. It remains useful for screening at 2.5 pp, but can greatly overestimate actual error.

The 76 planar cavities had 35–64 facets and the 24 finite prisms 44–72. All 25 necks had at least 18 facets with zero direct aperture exchange. Minimum exchange and symmetry defect were both zero. Maximum conservation and port-area defects were $4.4631\times10^{-14}$ and $1.0881\times10^{-14}$. Planar quadrature agreed with analytic strips to $1.9429\times10^{-16}$. An independent 40×40 Gauss–Legendre integral between opposite unit cube faces gave 0.19982489569838752, within $1.4\times10^{-16}$ of both axial and lateral implementations. Full and compressed white-furnace residuals were $2.04087\times10^{-13}$ and $2.04031\times10^{-13}$ against the $10^{-11}$ gate.

### Two limits on deployment

**Payload.** Encode 28 upper off-diagonals, 32 port couplings and eight group areas as binary16. Decode to binary64 and reconstruct $G_{gg}=A_g-\sum_{h\ne g}G_{gh}-\sum_a B_{ga}$. The 136 bytes exclude the certificate, indices and alignment. White residual is $1.11022\times10^{-16}$ against decoded weights, but $8.37708\times10^{-5}$ against original weights. Rounding produced **212 negative reconstructed diagonals out of 800** across 84 cavities, minimum $-0.0003509521484375$. They were retained to preserve row sums. This is a real defect for interpreting the payload as nonnegative exchange probabilities. Total error versus the full oracle had p95 0.758663 pp and maximum 2.260914 pp. The f64 certificate does not cover quantization.

**Within-group variation.** Eight continuous cosine fields per profile vary over facet centroids between 0.02 and 0.99. Exact Galerkin restriction corresponds to area-harmonic albedo. Only **584/800** passed, with median 1.195646 pp, p95 6.484402 pp and maximum 16.465462 pp. Area-arithmetic repainting passed 791/800 and improved p95 to 1.485294 pp and maximum to 3.689933 pp. It changes the coarse system. Neither stress result has the fixed group-edit certificate for the original varying field.

## Pilot reconstruction

The same-side transfer is zero. Opposite pairs give $0.18(0.72)/(1-0.72^2)=0.2691029900332225$, a **26.910299 pp** separation with identical local statistics. Any one common estimate must miss at least one by 13.455149 pp.

For the [§2 pilot](CODEX_02_NEW_FRONTIER_MATH_IDEAS.md#2-micro-cavity-transport-as-a-compressed-certified-boundary-operator), 64 equal segments per wall face four equal bins. Reflectance is 0.85 above the midpoint and 0.25 below. Of $\binom{62}{2}=1,891$ mirrored, pigment-preserving cut triples, only **4, 16, 32** from each rim reproduce every published rounded biased value. This is a reconstruction using the published scores, confined to the pilot. Uniform cuts are 16, 32, 48.

| Depth / width | Uniform pp | Biased pp | Bound pp |
|---:|---:|---:|---:|
| 0.5 | 1.296730 | 1.031459 | 1.328534 |
| 1 | 2.552928 | 1.174744 | 1.643784 |
| 2 | 4.641842 | 1.254315 | 2.438166 |
| 4 | 6.169453 | 1.585579 | 3.170755 |

## What the reference solves

For facet areas $a$, symmetric exchange $G$, and aperture exchange $B$, set $H_\rho=\mathrm{diag}(a/\rho)-G$ and $w=B^T\mathbf1$. We solve $S=B^TH_\rho^{-1}B$ in binary64 for piecewise constant Lambertian facets. With $W=\mathrm{diag}(w)$, incoming error is $100\max_{ab}|\Delta S_{ab}|/w_a$. These are discrete transport results. They exclude direct through-flight between ports, which are coplanar, and say nothing about convergence to a smooth-wall solution.

* **2D.** Split unoriented ray space at every vertex-pair angle and every projected vertex. In each open cell, intersect all segments and pair successive crossings in distance order. This includes every interior chord of a multiply crossed profile. The change of variables $\cos_i\cos_j\,dl_i\,dl_j/(2r)=ds\,d\theta/2$ makes the offset integral just the projected strip width. Integrate the angular part by adaptive Gauss–Legendre (orders 4–32) against its analytic sine primitive, equivalent to crossed strings. Accumulate each pair once and mirror.
* **3D.** Six finite prisms per family have lengths in the range 0.52–1.73 in design units, two axial bands per wall, and two depth bands on each end plate. This is true finite 3D diffuse exchange on an extruded family, without general doubly curved surfaces. Project each ray onto the profile. For projected chord $r$, the two axial integrations of the 3D kernel give the multiplier $F(r,L)=2L\arctan(L/r)/\pi$ relative to the 2D kernel. Differences of $F$ separate the bands. Side to adjacent end has primitive $(L-F)/2$, and opposite ends use $2r/\pi+F-L$. Split chords at 37% depth and difference these primitives for the cap zones. Integrate the linear-in-offset chord lengths analytically and bisect angular cells using 6/12-point Gauss–Legendre comparisons. Surface areas come independently from segment lengths and clipped polygon moments. Tiny signed roundoff on invisible 3D pairs is zeroed after a $-10^{-13}$ guard. No row balancing.
* **Compression.** Area-weighted Ward clustering of $B/a,H_{0.7}^{-1}B,H_1^{-1}B$ with column weights $w^{-1/2}$ gives eight groups. Up to 16 best single-facet moves minimize the sum of mean and worst normalized diagonal losses on constant probes 0.52, 0.86 and 1. Only $(a,G,B)$ enter. The white probe is also a physical test condition. The 64 edits are generated after the partition is fixed.
* **Edits.** Nine uniform values including white, 12 spatial ramps and contrasts along horizontal position and depth, nine illustrative short/middle/long bands for skin, bronze and granite, then 34 Beta, Dirichlet-mixture and binary edits. The pigment bands are plausible synthetic values without calibration. The 0.03/0.96 and 0.02/0.99 contrasts use group-centroid ranks. Duplicate masks are redrawn. Each geometry has its own 64 distinct vectors. The test measures edits to those groups. Their physical footprints differ across geometries.

## Certificate and comparison

Write $Y=(P^TH_\rho P)^{-1}P^TB$, $S_c=B^TPY$, $R=B-H_\rho PY$. Galerkin orthogonality $P^TR=0$ gives

$$
0\preceq\Delta S=S-S_c=R^TH_\rho^{-1}R\preceq R^TH_1^{-1}R=M.
$$

Each connected component communicates with a port, so $H_1$ is positive definite, and absorption adds a nonnegative diagonal. For group reflectances $r$, use $D=[B,H_1P,\mathrm{diag}(a)P]$, $C=[I,-Y^T,-Y^T\mathrm{diag}(1/r-1)]^T$. Then $R=DC$ and $M=C^TKC$ with a baked $20\times20$ Gram matrix $K=D^TH_1^{-1}D$. Entrywise $|\Delta S_{ab}|\le\sqrt{M_{aa}M_{bb}}$. Tightness divides the maximum normalized entry bound by the actual maximum for each edit.

The first bounce is $S_1=B^T\mathrm{diag}(\rho/a)B$. Let $b=B\mathbf1$, $f=1-b/a$, $q=B^Tf$ and $d=B^T(\rho f)$. We take the smallest maximum error **per case** across two reciprocal closures.

1. Well mixed uses $G'=(a-b)(a-b)^T/\sum(a-b)$, giving $S_1+dd^T/\sum_i a_i f_i(1-\rho_i f_i)$. This keeps every local escape probability.
2. The diffuse Kulla–Conty analogue adds $qq^T/(\sum q)$ times $\bar\rho^2 e/[1-\bar\rho(1-e)]$, with area mean $\bar\rho$ and $e=\sum w/\sum a$.

An additional optimistic scalar control keeps the same angular shape but gets exact total multibounce power $\sum_{ab}(S-S_1)_{ab}$ from the oracle. The JSON records this comparison separately.

## Reproduction

Peak resident memory including plotting was 106.054 MB with Python 3.12, NumPy 2.5.5 and Matplotlib 3.11.2. I recomputed the summaries from the saved per-case records and checked the cube independently. Run in `scripts/` with a single BLAS thread. Add `--recover-cuts` to repeat the pilot-only search.

```sh
OPENBLAS_NUM_THREADS=1 OMP_NUM_THREADS=1 VECLIB_MAXIMUM_THREADS=1 \
  uv run --with numpy --with scipy --with matplotlib python cook_01_cavity_operator.py
```

[Script](../scripts/cook_01_cavity_operator.py) · [Full scores, diagnostics and partitions](../scripts/cook_01_results.json) · [Plate](../scripts/cook_01_cavity_plate.png)

