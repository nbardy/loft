# R04 · Four briefs, one shader

[Proof plate](r04_world_brief_proof.webp) · [Authoring guide](AUTHORING.md) · [Loft](r04_world_brief.loft) · [WGSL](r04_world_brief.wgsl) · [Compiler](r04_compile_brief.py) · [Measurements](metrics_r04.json)

**Metal is open.** The plate uses CPU SwiftShader at 1536 × 1024. The 12 ms M4 target and device pixel replay require the orchestrator. No GPU work ran in this lane.

## What changes

| Slot | Complete UTF-8 source | Private inputs | Live shot |
|---|---:|---:|---|
| [0](brief_silvan_forest.json) | 2,271 B | 0 B | [Copper braids, 35° ears, root arch](proof/hero0.webp) |
| [1](brief_orc_basalt.json) | 2,163 B | 0 B | [Scar, tusks, riveted plate, wet pass](proof/hero1.webp) |
| [2](brief_human_deck.json) | 2,346 B | 0 B | [Curls, beard, insulated jacket, service bay](proof/hero2.webp) |
| [3](brief_human_variation.json) | 2,342 B | 0 B | [Recast engineer and cooler key](proof/hero3.webp) |

At t = 0 choose `brief=0/1/2/3`. Scrub `expr` through 0, 0.5 and 1 for rest, closure and the loaded smile or snarl. `seed` varies continuously from 0 to 1 about 0.5. `yaw` turns the head ±45° above a smaller torso turn. A five-second cycle carries the lens from portrait to standing view and back. Breathing, blink, wind and lamp modulation also read time. At t = 8 the whole body is visible.

The only differences in slots 2 and 3 are lines 3–4 and 10–13, covering age, bone seed, hair, beard, key and air. Their dressed-body and set packets have identical hashes. The [mixed control](proof/mixed.webp) compiles an unnamed fifth document in memory. It retains the scout’s head and neckline and uses the jacket and bay from slot 2. The head and set match their respective donors byte for byte.

## Evidence and limits

- **0 → 1 → 2 → 3 → 0** at t = 0 changed **0 of 6,291,456 RGBA bytes**. The rebuilt table was identical. The same shader produced the same pixels again after the mixed outfit, cuff edit and two clay relights.
- Across four faces, seed 0 versus 1 changed 139,224–153,962 pixels in a fixed 436 × 488 crop. Expression 0 versus 1 changed 144,174–165,450 pixels there. The closed eye patches collapsed to within 0.000008 mm in the packed pose. The counts measure the extent of the change.
- The [original cuff](proof/right.webp) and [angle edit](proof/angle.webp) differ at 1,843 pixels at +45°. The rest of the outfit and set have identical records. The largest computed pin offset was 0.018 mm across both sides of two wearers at three seeds. Yaw rotates both sides of this attachment together. All eight bad inputs failed, including a stale socket, duplicate key and valid JSON padded to 4,096 B.
- In the first review the short beard hid the captain’s lower contour and the backing broke through the collar. Removing that beard and insetting the backing exposed the jaw and cleared the neckline. Extending the scout’s ear from the [predicted](PLAN.md) 89 mm to 104 mm while keeping 35° cleared the plait. [Opposite](proof/clayL.webp) [rakes](proof/clayR.webp) still show angular cloth and hair sections. At [oblique yaw](proof/oblique.webp) the expression is stylized. Hair and cloth use bound motion without full collision simulation.
- The single WGSL file has SHA-256 `7f686fbda06bddf4910fb2f0943e1d6fbef7f9463a685b1af507e6ce7631f4dc`. The source scan found no species, set or preset tokens. Both passes are deterministic, with 2 storage buffers including controls and 0 B workgroup memory.

The [generated binary](tables/briefs.bin) is **48,918,176 B** including its 64 B directory. [Per-slot counts and hashes](tables/manifest.json) separate the authored documents from generated geometry. Shared runtime sources total 15,149 B. There are no shared mesh or texture files. Table, controls, frame uniform, depth targets and RGBA8 output total 70,938,640 B before driver overhead. Actual device peak is unknown. CPU preparation used 0.560 CPU seconds with a 337,510,400 B process high-water mark. The full verification process peaked at 985,055,232 B.

## How it works

The [schema](brief.schema.json) closes every object. Source paths only order the four slots. No actor or set names reach WGSL. One directory read selects offsets and count. Generated surfaces share a depth-tested key view and perspective view. The compiler builds a continuous loft with local displacement, paired expression positions, a closing eye patch, bound fittings, swept grooms and tailored garment sections. The local lamp has range attenuation and a camera-depth-clipped scattering volume. Only the directional key casts a shadow map. The sky reflection on smooth materials is approximate.

R02 supplied the validation and software replay patterns. The two views follow W01’s shared-depth approach. The frozen [E06 binding functions](stdlib/continuum/attachment.wgsl) interpolate points and axes. The beam uses the M07 ball and sweep routines shared with W03. No earlier scene, person, private geometry or texture is loaded. The new compiler generates all vertex and index data from the four documents.

## Reproduce

From this directory, `bash verify.sh` runs the one-core compiler, both static checks and CPU proof. [WGSL diagnostics](wgsl.json) and [offline diagnostics](offline.json) are saved separately. The replay links the two declared imports, translates once with Naga and requires Chrome’s SwiftShader CPU ICD. The proof compares raw RGBA8 before WebP encoding. Lossless [before](proof/a.png) and [after](proof/a_restored.png) frames are included.

Run these commands separately on the Apple M4 from the repository root.

```sh
lane=out/campaign_12h_continuum_frontier/epoch_4/R04_world_brief
bash "$lane/metal.sh" capture
bash "$lane/metal.sh" timing
```

[metal.sh](metal.sh) writes fresh `metal/capture.*` and `metal/timing.*` directories. Capture uses `--live` and a fixed clock for the swap. Timing uses `--set`, f32, det-only and exclusive `tools/gpu_lock.sh --zero-contention`. Each of four moving shots gets three blocks after 30 warmups per block. Score rank 285 of 300 spans from first start to last end. Take the median per shot and the worst of the four in `elapsed.json`. Missing timestamps, a frozen clock or contention invalidate the run.

