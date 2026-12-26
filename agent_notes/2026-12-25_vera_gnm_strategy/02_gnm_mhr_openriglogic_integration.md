# 02 — Google GNM vs. Meta MHR vs. Epic OpenRigLogic: Direct Loft Integration

## 1. What Google GNM Is

**GNM** (**Generative aNthropometric Model**, pronounced *"genome"*, [github.com/google/GNM](https://github.com/google/GNM)) is an **Apache 2.0** ecosystem of parametric 3D statistical human models and monocular perception tools:

| Component | Release Status | Topology & DoFs | What It Ships |
|---|---|---|---|
| **GNM Head** (v4) | Full release (Jul 2026, arXiv:2607.23687) | **17,821 verts** (head skin, eyeballs w/ separate cornea & iris/sclera, upper/lower teeth & gums, articulated tongue); **253** identity + **383** localized expression + 4-joint LBS | `gnm_head.npz` weights (Apache 2.0), NumPy/JAX/PyTorch/TF backends, 7 UDIM tiles, semantic `IdentitySampler` & `ExpressionSampler` |
| **GNM Head Prediction** | Full release (Dec 17, 2026) | 729-point landmarks → 3D GNM Head mesh + OpenXR blendshapes | Monocular RGB image/video inference & temporal fitting suite |
| **GNM Body** (v4) | **Preview** (Dec 21, 2026) | **37,105 verts / 74,000 tris** (unified body, hands, full GNM Head + mouth/eyes); **352** decoupled identity (61 skeletal bone lengths + 291 soft-tissue/part modes) + **383** facial expressions + **64** control joints + **24** procedural swing-twist helpers | `gnm_body.npz` weights (Apache 2.0), pure linear PCA + LBS (**zero neural layers**; **no trained pose correctives yet** in Preview) |

**What “Preview” means on GNM Body:** The full weights *are* released under Apache 2.0, but this initial release intentionally omits trained neural/pose-dependent corrective blendshapes (muscle bulge, shoulder/elbow crease fixups), relying on linear LBS + 24 procedural limb twist helper joints until a future release.

---

## 2. Three-Way Comparison for Loft Characters

| Dimension | Meta **MHR v1 LOD1** *(currently in Loft `Bram`)* | Google **GNM** *(Head + Body Preview)* | Epic **OpenRigLogic / MetaHuman DNA** *(bridge in `tools/loft-verify/dna/`)* |
|---|---|---|---|
| **License (code + weights)** | **Apache 2.0** (code + weights; check archive terms) | **Apache 2.0** (code + weights + samplers) | MIT runtime only; **MetaHuman character assets have restrictive Epic content license** (no ML/AI training/eval, redistribution limits) |
| **Face & head mesh density** | Coarse (~18,439 verts for *entire body*) | **Huge jump:** ~17.7k face/head + 2,880 teeth/gums + 1,542 dual-layer eyes + 933 tongue | Film/AAA bespoke meshes (user supplies) |
| **Facial expression space** | 72 blendshapes | **383** localized components (L/R eyes, lower face, tongue, pupil dilation) | Full authored FACS/PSD + animated wrinkle maps |
| **Internal mouth & eye anatomy** | Basic / no detailed mouth interior | Complete unified eyeballs (cornea + interior), upper/lower teeth & gums, articulated tongue | Complete (on licensed MetaHumans) |
| **Texture / UV layout** | Single body map | **7 clean OpenUSD/Mari UDIM tiles** (1001 skin, 1002–1005 L/R eye interior & cornea, 1006 teeth/gums, 1007 tongue) | Production UDIMs + scanned Lightstage maps (licensed) |
| **Body pose correctives** | **Strongest open option today:** trained 750 → 3,000 sparse ReLU correctives (already on GPU in Loft!) | **Missing in Body Preview:** LBS + 24 twist helpers only | Full authored PSDs + ML deformers (per licensed character) |
| **Raw training scans public?** | No (internal Meta captures) | No (~150k internal Google scans of ~5k subjects) | No (Epic Lightstage scans) |
| **Ships skin/eye textures or hair?** | No | No (geometry + UDIMs only) | Only inside licensed MetaHuman Creator exports |

**Why GNM matters specifically for Loft right now:**  
Look at Bram’s exact remaining gap in `docs/CHARACTERS.md`:
> *Remaining: A production actor, captured materials, **actual mouth interior**, ...*

GNM Head directly solves Loft’s open-licensed **face fidelity + mouth interior + multi-layer eye** bottleneck while pairing cleanly with everything Loft *already* built:
- 48,000-strand triangle-bound grooms (`tools/loft-verify/mhr/GROOM.md`) + Marschner hair (`stdlib/materials/hair_marschner.wgsl`)
- Cycles Burley subsurface skin diffusion + procedural eye refraction + Continuum pore/micro-surface PBR (`stdlib/materials/continuum.*`)
- Multi-bounce HDR studio raytracing + cloth (`stdlib/physics/nedo.loft`)

---

## 3. Direct Integration Blueprint for Loft (0 LOC in `crates/`)

All four tracks stay strictly in `tools/loft-verify/gnm/` and `stdlib/`—zero changes to the Rust core compiler or runner.

### Track A — Offline GNM Head / Body Packer (`tools/loft-verify/gnm/pack.py`) *(Fastest Win, ~1–2 days)*
Mirror `tools/loft-verify/mhr/pack.py` directly:
1. Fetch hash-checked `gnm_head.npz` (or `gnm_body.npz`) via `gnm_numpy` outside Git (`out/gnm-cache/`).
2. Sample identity (explicit vector or `IdentitySampler`) and expression/pose trajectory (explicit curves, Wav2ARKit mapping, or **GNM Head Prediction** video fit).
3. Emit deterministic Loft binary float4 tables:
   - `Topology.bin` (triangle indices + UDIM tile ID `1001..1007` + vertex group bitmask for skin/cornea/iris/teeth/tongue)
   - `Rest.bin` (neutral positions + UDIM UVs + rest normals/tangents + skinning weights)
   - `Motion.bin` (per-frame posed vertex positions or compact expression/joint coefficients)
4. Reuse Loft’s existing Bram portrait shader stack:
   - UDIM `1001` → skin (Burley SSS + procedural Continuum pores/oiliness)
   - UDIM `1002/1004` → eye interior (procedural iris + sclera capillaries)
   - UDIM `1003/1005` → wet cornea shell (high-IOR clearcoat/refraction over eye interior—no more fake flat eye spheres!)
   - UDIM `1006` → wet enamel teeth + translucent subsurface gums
   - UDIM `1007` → wet subsurface tongue
   - Bind Loft’s existing 48k-strand scalp/beard/eyebrow groom to UDIM `1001` rest triangles via `tools/loft-verify/mhr/curves.py`!
5. **Acceptance check:** Compare CPU `gnm_numpy` vertices against Loft GPU `Body` table across 4 extreme expressions (blink, wide vowel, tongue out, head turn) with max component error `< 0.001 cm`, plus Bald Clay + Studio Backlight AOV audit.

### Track B — Pure-GPU Live GNM Morphing & LBS (`stdlib/motion/gnm.{loft,wgsl}`) *(Interactive + WebGPU/WASM)*
Because GNM has **zero neural layers** (pure linear PCA + LBS):
- Upload immutable `Template`, `IdBasis` (or baked identity rest mesh!), `ExprBasis` (383 sparse/dense modes, or active top-K subset), and `SkinWeights` once on load.
- Per tick, upload only `(383 expr floats + 4 or 88 joint 3×4 matrices)` (~4 KB/frame!).
- One WGSL compute pass evaluates `v = rest + Σ e_k · B_k`, applies LBS (or DQS/CoR), and reconstructs smooth normals/tangents.
- **Payoff:** Real-time interactive facial animation at 120 FPS natively **and** in `extras/loft-web/` WebGPU/WASM with zero Python/PyTorch runtime dependency.

### Track C — Clothed Hero Hybrid (MHR Body + GNM Head)
For clothed characters (like Bram in a coat and scarf):
- Drive torso/arms/hands with **MHR LOD1** (preserving MHR’s trained neural pose correctives for shoulders/elbows).
- Mount **GNM Head** on MHR’s neck joint transform (seam cleanly hidden under collar/scarf, or soft-blended on a neck ring for open collars).
- Delivers best-in-class open body deformation + best-in-class open face/mouth/eyes today without waiting for GNM Body v5.

### Track D — Video Performance Capture (`GNM Head Prediction` → Loft)
- Run Google’s `GNM Head Prediction` offline on any phone video of a human actor → exports per-frame GNM expression + head/eye rotation parameters directly into `Motion.bin` (no lossy ARKit-52 retargeting bottleneck—native 383-dim expressions!).
- Because Loft’s `Motion.bin` is deterministic and frame-seekable, any agent or director can relight, change lenses, swap skin/groom, or scrub frames identically.
