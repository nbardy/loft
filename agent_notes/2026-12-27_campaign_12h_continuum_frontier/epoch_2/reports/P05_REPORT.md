# P05 · Ordered hair and moving radiosity

[Paper 5](PAPER_5_ORDERED_DUAL_SCATTER_HAIR.md) · [Paper 6](PAPER_6_MOVING_BLOCKED_RADIOSITY.md) · [Numerical record](metrics_p05.json) · [Six-panel figure](p05_papers_5_6_figures.webp)

**Both requested CPU oracle counts were completed.** The two studies support different claims. Ordered transport recovers the slab reversal, and a prefix bound controls the effect of omitting the rest of a fixed lighting model. Conditional radiosity limits furnace energy at every step, while a residual bounds iteration error on the current visibility sample. Neither result certifies the accuracy of an arbitrary spatial approximation. Exclusive device claims remain **OPEN**.

![Paired reversal, chunk collapse, termination and eleven moving furnace, jaw and collar samples.](p05_papers_5_6_figures.webp)

## Paper 5

| Test | Result | Interpretation |
|---|---:|---|
| 2,097,152 paired histories per order | +.03906012, 95% [.03895433, .03916592] | Both endpoints within 1.275% of +.038673 |
| Independent terminal tally on those pairs | +.03894277, 95% [.03874649, .03913904] | Correlated check, no extra histories |
| Half-stored reversal | +.03898250 | Worst endpoint error .4684% or less |
| Depth-averaged kernel | 0 | 100% loss of the signed effect |
| Block counts 1–8 on 8,192 prefixes | $3.553\times10^{-15}$ | Largest component difference, binary64 |
| Interior / exterior first-stop error | .0000958102 / .0000038993 | Pre-storage, all 4,096 stress columns checked |
| Half output with the original interior guard | **.0001220703** | Fails after rounding |
| Half output with interval test | .0000915527 / .0000038147 | Passes for the defined CPU operation sequence |

The older point estimate lies outside the new interval. The specified 1.5% proximity test passes. The reversal uses the ordered pair table. The block and truncation theorems concern longer scalar replays. A lossless white stack gives exactly one in real arithmetic. Absorption reduces the allowable return.

[Matched guide replay](matched_guides.py) compared mixed, direct, B02 routing, uncut B03, cut and merged arms on 11,056 occupied columns of the same four B03 grooms. It held coverage, lighting and guide geometry fixed. Uncut took 144,395 scalar updates. Cut used 102,075 updates. Merged used 67,809 block or remainder calls. These are separate controls. The largest matched linear RGB differences for cut and merged were $8.414\times10^{-5}$ and $3.331\times10^{-16}$. [B03's archived coverage audit](../B03_ordered_groom/metrics_b03.json) reported .2383% worst-frame exterior opacity MAE, zero dense holes and zero lost links.

The archived 40-frame Apple M4 Metal medians were **59.96 → 7.13 ms** on Elba and **59.67 → 5.51 ms** on Fair. Ratios of 8.41× and 10.83× are preliminary comparisons of different whole revisions. Both Elba blocks flagged contention. Both Fair flags were clear, but all four traces were short and fixed at time zero. They do not isolate merging or prove an exclusive moving-frame speedup. No GPU command was issued by P05.

## Paper 6

The fresh binary64 solve used the A03 trajectory and 262,144 paired .04/.82 shirt walks per region per frame, giving 5,767,168 pairs. All reference means and standard errors reproduced with the original seeds. This is a replication of the same samples. The conditional solver and the path estimator use separate transport calculations.

| Test | Result |
|---|---:|
| Frozen / first / recurrent worst jaw error | 148.48% / 4.99% / 2.00% |
| First / recurrent mean jaw error | 4.04% / .93% |
| Worst recurrent jaw error at a marginal 95% endpoint | 2.958% |
| Indirect collar worst mean-reference / adverse-endpoint error | **9.04% / 10.60%** |
| Conditional furnace / stale on release and turn / stale trajectory peak | 1 / 1.609375 / 1.765625 |
| Complete openings / delayed vertices above $10^{-9}$ / neutral return gap | 1,464 / 0 / 0 |
| Largest conditional $q$ / 24-sweep receiver certificate | .8196784 or less / $3.322\times10^{-14}$ |
| Measured iteration error / restriction and prolongation discrepancy | $2.848\times10^{-15}$ or less / .15935 |
| A01 and A02 balanced-patch jaw errors | 12.53% and 12.98% |
| A01 and A02 point-gather jaw errors | .22% and .54% |
| Exposed iris worst RGB / worst marginal endpoint | .85% / 1.34% or less |

The indirect collar gate passes at the path mean. It is unresolved at 95% on frame 09. Direct light is removed on each path before estimating uncertainty. The optical test used 11,534,336 independent reference launches on 11 orientations. Moving eyelid occlusion remains outside that test.

The A01 **1.938750 ms** figure is an actor minimum. The A03 **4.271875 ms** figure is a minimum for live iteration and drawing with captured visibility. Both 45-frame traces flagged contention. A04's 2.20 ms is an allocation. Its fresh-visibility timing is **OPEN**. Two archived, separate A04 CPU trials missed the indirect collar target at 21.73% and 13.81%, despite small residuals. Both reached 1.0000001192 in their floating-point furnace. [First snapshot](a04_snapshot.json) and [second snapshot](a04_repeat.json) retain the observations and source digests. These are fixed trial records from a concurrent lane, whose [live report](../A04_live_visibility/REPORT.md) may advance independently.

## Reproduction

From the Loft root on the campaign Mac run the commands below. These scripts use the host light slot, one CPU core, an existing offline uv environment, local caches, disabled bytecode and read-only upstream data. The wrapper invokes `~/.local/bin/agent-build --light --cpu-cores 1 -- uv run --no-project --with numpy --with scipy --with pillow python -B`. The recorded environment was arm64, Python 3.12.13, NumPy 2.5.5, SciPy 1.18.1 and Pillow 13.0.0. The path and eye checks compile read-only triangle sources with Apple Clang into the local temporary directory. The figure uses macOS Arial.

```sh
set -eu
cd out/campaign_12h_continuum_frontier/epoch_2/P05_transport_papers
./cpu.sh verify_paper5_hair.py
./cpu.sh matched_guides.py
./cpu.sh verify_paper6_radiosity.py
./cpu.sh verify_iris.py
./cpu.sh assemble.py
```

The [hair verifier](verify_paper5_hair.py) writes [paper5.json](paper5.json). The guide controls write [matched.json](matched.json). The [radiosity verifier](verify_paper6_radiosity.py) writes [paper6.json](paper6.json). The [iris verifier](verify_iris.py) prints its static control and writes [moving_iris.json](moving_iris.json). [Assembly](assemble.py) recomputes static iris flux, audits eleven historical profile files and consolidates the numerical records, including the two fixed A04 extracts. [Figure generation](figure.py) can also be run separately with `./cpu.sh figure.py` using the saved metrics. The published image is 2820 × 1660, WebP quality 95. The plots use linear measurements directly from JSON.

Reproduction needs the completed B01–B03 tables, A01–A03 geometry, source, pose and transfer assets, the A04 iris sampler matching the recorded digest, and the archived profiles in their campaign locations. The code reports seeds, path counts, raw errors, confidence endpoints, source hashes and software versions. Inputs and outputs are distinguished in each manuscript. The requested style-reference directory was absent. Papers 1–4 were located in [the character engine paper directory](../../../../agent_notes/2026-12-26_character_engine_master/papers/) instead.

The [H03 protocol](../../consults/H03_MID_EPOCH2_CONSULT.md#p05--proofs-and-matched-m4-ablations) requires three uncontended device blocks with 30 warmups and 300 moving frames apiece, ranking elapsed time at sample 285 in each block and taking the median. P05's CPU-only scope leaves that retest and device arithmetic verification open.
