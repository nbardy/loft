**W05 · The Night Watch is implemented and CPU-verified.** All deliverables are confined to the requested lane.

[Proof plate](out/campaign_12h_continuum_frontier/epoch_5/W05_lantern_exchange/w05_lantern_exchange_proof.webp) · [Live scene](out/campaign_12h_continuum_frontier/epoch_5/W05_lantern_exchange/w05_lantern_exchange.loft) · [Metrics](out/campaign_12h_continuum_frontier/epoch_5/W05_lantern_exchange/metrics_w05.json) · [Report and Metal commands](out/campaign_12h_continuum_frontier/epoch_5/W05_lantern_exchange/REPORT.md)

| Verification | Result |
|---|---:|
| WGSL and offline checks | Passed |
| Deterministic passes | 15/15 |
| Storage buffers / shared memory | 6 / 0 B |
| Species tokens | 0 |
| Puddle Fresnel F₀ | 0.02 |
| Crimson cheek bounce Δ(R−G) | +0.00328 |
| Either bounce leg blocked | 0 residual |
| Repeat capture | Bit-identical |

The crimson return is subtler than predicted. The [32× difference plate](out/campaign_12h_continuum_frontier/epoch_5/W05_lantern_exchange/cpu_return.webp) isolates its contribution.

**Metal performance remains unmeasured.** The proof uses CPU shader replay. No GPU commands were run, as instructed. The orchestrator script is ready to verify the 1536×1024 ≤12 ms target.