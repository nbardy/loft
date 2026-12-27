**D06 built and CPU-verified.** All deliverables are confined to the requested lane.

[Proof plate](./out/campaign_12h_continuum_frontier/epoch_5/D06_tiled_zero_gnm_hero/d06_tiled_zero_gnm_hero_proof.webp) · [Scene](./out/campaign_12h_continuum_frontier/epoch_5/D06_tiled_zero_gnm_hero/d06_tiled_zero_gnm_hero.loft) · [Metrics](./out/campaign_12h_continuum_frontier/epoch_5/D06_tiled_zero_gnm_hero/metrics_d06.json) · [Report and Metal commands](./out/campaign_12h_continuum_frontier/epoch_5/D06_tiled_zero_gnm_hero/REPORT.md)

| Verification | Result |
|---|---:|
| GNM inputs / geometry triangles | 0 / 0 |
| Head + Rank-12 weights | 52.25 KiB |
| Tiled pixel mismatches | 0 / 4,194,304 |
| Changed light depths | 0 / 589,824 |
| Blink gap | 0.000 mm |
| Open air paths | 7/7 |
| Deterministic passes | 10/10 |
| Storage bindings / shared memory | 7 / 0 B |

Direct quadric evaluations fell **16.51×** in the smile view. Including interval and support checks, the reduction was **2.65×**.

Both mandatory static checks passed. The portrait still has visibly sculpted features and a minor collar seam.

**Metal timing remains unverified.** No GPU commands ran, as instructed. The `<6 ms` bare and `≤10 ms` dressed gates remain open pending orchestrator measurements.