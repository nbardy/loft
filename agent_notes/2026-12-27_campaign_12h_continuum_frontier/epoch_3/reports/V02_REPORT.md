# V02 · Silvan portrait

[Proof plate](v02_tauriel_master_proof.webp) · [29° hero](proof/hero.webp) · [75° profile](proof/profile.webp) · [Front](proof/front.webp) · [Scene](v02_tauriel_master.loft) · [Metrics](metrics_v02.json)

**Offline checks passed. The 12 ms Metal p95 is unmeasured.** The plate is a single-core CPU replay of the live shader and packed tables. The supplied photograph appears only in the comparison. The crown reads as more regular and the cheek planes sharper than in the still. Device rasterization, rounding and continuous motion remain to be checked.

## What to inspect

* **Face.** The V01 dressed carrier has a narrower jaw, raised malar planes, a slimmer bridge, tilted apertures and a turned collar. M01’s paired pad and groove sections follow the actual V01 eyelids, alae and lip margins. The incident triangles supply normals at both endpoints. The same live blend drives depth and shading. In [bare clay](proof/clay_off.webp) versus [relief](proof/clay_on.webp), the mean change in normal direction was 5.86° around the eyes and 3.92° around the mouth. The 0.5–18 mm analysis band has a two-pixel limit of 0.566 mm at the 290 mm gate. The finest marks are filtered in shading.
* **Ear.** The extension moves 30 mm up, 21 mm back and 1 mm outward, a 34.99° posterior sweep from vertical. Of 10,681 inward normal rays, 7,265 found an opposite cartilage facet inside 16 mm. Unresolved paths use the optically thick 16 mm cap. Oblique path correction and RGB extinction drive the glow. In the matched 75° [off](proof/back_off.webp) and [on](proof/back_on.webp) views, mean linear red rose 0.226 on the upper ear and 0.023 at the root. This includes the rear rim light.
* **Groom.** B04 supplies the curved rails, strand opacity accounting, optical lookup and ordered resolve. Both ears cleared 44,154 wind-expanded segments and 10,269 undercoat triangles. No superior near-ear sample exceeded 0.5 fiber alpha at 0°, 29° or 75°. The first 10 mm of 1,108 frontal guides had zero crossings and a continuous centerline clearance bound below 0.501 mm. With full wind over 0.6 s, the two tendrils moved 2.63 and 2.25 mm at 70% of their sampled length. Both roots stayed fixed.

[WGSL](wgsl.json) passed with holes forbidden. [Offline reflection](check.json) reported 10/10 deterministic passes, at most four storage buffers per stage, 0 B workgroup memory and 47.64 MiB of tables. The scene has a separate 1024² rgba16f Fiber target. The B04 vocabulary scan found zero species tokens. No replay exhausted the edge pool.

## Reproduce from the repository root

The offline script rebuilds the assets and proof with the local campaign inputs, Clang, uv and macOS fonts. It runs both validators and routes Python through the one-core light gate.

```bash
D=out/campaign_12h_continuum_frontier/epoch_3/V02_tauriel_silvan_master
bash "$D/verify.sh"
```

### Metal orchestrator only

```bash
D=out/campaign_12h_continuum_frontier/epoch_3/V02_tauriel_silvan_master
bash "$D/metal.sh" capture
bash "$D/metal.sh" profile
```

[metal.sh](metal.sh) runs the exact locked CLI calls. Capture writes eight lossless PNGs at time zero, checks repeated profile pixels and paired controls, and assembles `metal/proof.webp`. Profile uses det-only f32 at 1024² with the live defaults `backlight=1 clay=0 meso_on=1 wind=0.32 yaw=29` and the advancing 60 Hz clock. Each exclusive Apple M4 Metal block has 30 warmup and 300 measured frames. [The scorer](score_metal.py) rejects contention, changed shader hashes or incomplete timestamps. The median of the three 285th sorted GPU frame spans must be ≤12 ms. Results go to `metal/capture.json` and `metal/profile.json`.
