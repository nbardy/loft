**A06 is complete and CPU-verified.** All deliverables are confined to the requested lane.

[Proof plate](./out/campaign_12h_continuum_frontier/epoch_5/A06_colored_aperture/a06_colored_aperture_proof.webp) · [Loft scene](./out/campaign_12h_continuum_frontier/epoch_5/A06_colored_aperture/a06_colored_aperture.loft) · [Metrics](./out/campaign_12h_continuum_frontier/epoch_5/A06_colored_aperture/metrics_a06.json) · [Report and Metal commands](./out/campaign_12h_continuum_frontier/epoch_5/A06_colored_aperture/REPORT.md)

| Check | Result |
|---|---:|
| CPU verification | 14/14 passed |
| Full-shutter color leakage | **0** |
| Spectral overlap RMSE | 0.000352 |
| Matched RGB RMSE | 0.014598 |
| Deterministic passes | 7/7 |
| Storage buffers / shared memory | 7 / 0 B |
| Species tokens | 0 |

Both mandatory offline checks passed. The 12-band model uses authored absorption spectra and beat matched RGB on all 121 overlap cases.

**Metal ≤12 ms remains unverified.** No GPU commands ran, as instructed. The report contains exact orchestrator commands for capture and exclusive timing.