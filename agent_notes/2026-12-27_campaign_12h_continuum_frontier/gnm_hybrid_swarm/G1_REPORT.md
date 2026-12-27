**Astra G1 is complete and verified.** The joint optimizer improves shading and silhouette across all three photographs. Likeness approval remains open.

[**View the proof sheet**](out/campaign_12h_continuum_frontier/gnm_hybrid_swarm/astra_g1_guided_inversion/astra_g1_guided_inversion_proof.webp) · [Hemsworth geometry study](out/campaign_12h_continuum_frontier/gnm_hybrid_swarm/astra_g1_guided_inversion/hemsworth_geometry.webp) · [Full report](out/campaign_12h_continuum_frontier/gnm_hybrid_swarm/astra_g1_guided_inversion/REPORT.md)

### 1. Guided inversion results

| Three-portrait average | Wave A2 | Guided PCA | Joint fit |
|---|---:|---:|---:|
| Shading correlation ↑ | 0.752 | 0.837 | **0.887** |
| PSNR ↑ | 21.06 dB | 22.58 dB | **24.13 dB** |
| Gradient cosine ↑ | 0.613 | 0.725 | **0.794** |
| Gabor cosine ↑ | 0.359 | 0.491 | **0.548** |
| Contour RMS ↓ | 7.03 mm | 4.01 mm | **1.83 mm** |
| Hausdorff ↓ | 17.96 mm | 12.90 mm | **7.93 mm** |

All three exported meshes passed visible eye and mouth seating checks, with **zero inverted triangles** and minimum signed determinant **0.366**.

### 2. Where GNM runs out of expressiveness

The first 19 identity and 18 expression singular directions capture 95% of their respective basis energy.

Even unrestricted projection onto all 253 identity modes leaves these irreducible residuals against the Wave A2 hybrid meshes.

| Target | Residual RMS |
|---|---:|
| Elba | 2.12 mm |
| Hemsworth | 1.37 mm |
| Heroine | 1.94 mm |
| Mordor | 2.28 mm |
| Uruk | 2.10 mm |
| Troll | 4.67 mm |

The audit covers all 46 vertex groups, regional reach, bounded projections and independent regional refits.

### 3. Hemsworth

The directed fit increased 3D jaw-to-chin length by **2.45 mm**, reduced brow deviation by **58.6%**, and increased cheek relief by **2.37 mm**.

An important finding emerged. Removing the sculpting priors produced a better photographic score, 27.80 versus 27.31 dB. I preserved both meshes.

### Deliverables

- [Elba mesh](out/campaign_12h_continuum_frontier/gnm_hybrid_swarm/astra_g1_guided_inversion/tables/GuidedFit_elba.npz)
- [Hemsworth mesh](out/campaign_12h_continuum_frontier/gnm_hybrid_swarm/astra_g1_guided_inversion/tables/GuidedFit_hemsworth.npz) · [Without sculpting priors](out/campaign_12h_continuum_frontier/gnm_hybrid_swarm/astra_g1_guided_inversion/tables/GuidedFit_hemsworth_no_art_prior.npz)
- [Mordor mesh](out/campaign_12h_continuum_frontier/gnm_hybrid_swarm/astra_g1_guided_inversion/tables/GuidedFit_mordor.npz)
- [Executable optimizer](out/campaign_12h_continuum_frontier/gnm_hybrid_swarm/astra_g1_guided_inversion/guided_gnm_continuum_fit.py) · [Capability audit](out/campaign_12h_continuum_frontier/gnm_hybrid_swarm/astra_g1_guided_inversion/gnm_capability_audit.py)
- [Metrics](out/campaign_12h_continuum_frontier/gnm_hybrid_swarm/astra_g1_guided_inversion/metrics_g1.json) · [Verification](out/campaign_12h_continuum_frontier/gnm_hybrid_swarm/astra_g1_guided_inversion/verification.json)

**Honest verdict:** Surface fitting explains much of the photometric gain. Withheld-patch scores nearly tie the seated A2 surface control. Landmark RMS worsened, and Mordor still lacks convincing deep folds and mottling. Hidden internal contacts remain outside the visible seating guarantee.

No cached CLIP checkpoint was available. All work ran CPU-only, with zero GPU renders and zero tracked-file edits. Metal integration and animated contact safety remain unverified.