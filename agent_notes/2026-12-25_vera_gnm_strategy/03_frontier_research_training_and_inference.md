# 03 — Frontier Research: Merging, Distillation, Non-Human Creatures & Training/Inference Pipelines

## 1. The Data Reality (and Why Apache 2.0 Weights Change the Game)

- **Yes, Google & Meta have vastly better raw scan data than any open dataset:** Google’s ~150k scans of ~5,000 diverse subjects and Meta’s multi-view 4D body/hand/face studio captures represent tens of millions of dollars in Lightstage/4D capture + consent + cleanup. No public permissive dataset comes close.
- **No, we do NOT need to re-capture 5,000 humans to build something better for Loft:**
  - Both **GNM** and **MHR** ship their *trained models* under **Apache 2.0**.
  - A trained parametric model is a **differentiable, infinite synthetic data generator** for anatomy, proportion correlations, facial muscle kinematics, and pose-dependent soft-tissue deformation.
  - And **neither Google nor Meta covers Loft’s biggest creative superpowers**: (1) physics-grounded soft-tissue contact & dynamics, (2) procedural multi-scale Continuum skin/hide/eyes, and (3) **non-human / fantasy / stylized characters** (orcs, elves, trolls, goblins, aliens, Pixar-style heroes).

---

## 2. Frontier Research Direction 1 — Cross-Model Distillation (MHR → GNM Body)

**Problem:** GNM Body Preview has the best open 37k topology, decoupled skeleton, hands, and 383-dim face/mouth/eyes, **but zero trained body pose correctives**. Meta MHR v1 has **trained 3,000-unit sparse neural body pose correctives**, but a coarse face.

**Pipeline (100% Apache 2.0, zero raw scans needed):**
1. **One-time surface correspondence:** Align GNM Body and MHR in neutral A-pose; solve a smooth non-rigid ICP / harmonic surface map from MHR’s torso & limbs onto GNM Body’s skin vertices (masking out head/face/mouth/hands with a smooth neck/wrist falloff so GNM’s superior regions stay untouched).
2. **Synthetic pose-distribution sampling:** Draw 10k–50k realistic human poses from open mocap distributions (e.g., AMASS / SOMA / Kimodo-SOMA / CMU mocap, checking per-dataset licenses) plus randomized extreme joint-limit sweeps and diverse body builds.
3. **Residual extraction:** For each sample, evaluate MHR twice—with and without its sparse pose corrective network—and extract the pure local-frame corrective offset:
   $$\Delta v_{\text{local}} = R_{\text{LBS}}^{-1}\bigl(v_{\text{MHR}} - v_{\text{MHR,LBS}}\bigr)$$
4. **Surface transfer + sparse GPU distillation:** Map $\Delta v_{\text{local}}$ barycentrically to GNM Body vertices and train a compact **sparse pose-corrective network** (e.g., joint quaternion/6D features → 2,048–3,000 sparse ReLU units → sparse per-vertex XYZ) directly conditioned on GNM Body’s 64 joints + skeletal/soft-tissue identity.
5. **Runtime deployment:** Pack directly into Loft’s **exact existing sparse corrective WGSL format** (`stdlib/motion/mhr`), running in `<0.3 ms` on Metal/Vulkan/WebGPU!

**Falsifier / Gate:** On held-out athletic poses (deep squat, elbow 140°, arm overhead, torso twist), measure volume preservation & silhouette error vs. MHR ground truth and verify zero neck/wrist seam discontinuity.

---

## 3. Frontier Research Direction 2 — Zero-Scanner Physics-Distilled ML Deformers (“Open Ziva”)

**Idea:** Instead of copying MHR’s learned scan bias (which still ignores real bone/skin/environment contact and has no dynamics), generate **physically exact soft-tissue training data** using simulation, then distill it into a real-time Loft GPU deformer.

**Training pipeline:**
1. **Anatomical tissue proxy on GNM Body:** Embed a tetrahedral mesh inside GNM Body’s 37k surface using its 64 bone segments as rigid bone capsules + painted/procedural per-region stiffness masks (bone-close shin/skull = stiff; bicep/calf/deltoid/glute/cheek = elastic Neo-Hookean soft tissue; joint creases = self-contact).
2. **Quasi-static FEM / XPBD solver over pose space:** Simulate 1,000–3,000 diverse poses (can even run the tetrahedral XPBD/FEM solver *inside Loft itself* on GPU!).
3. **Distill into real-time Loft GPU kernel:**
   - Base skinning: upgrade plain LBS → **Center-of-Rotation (CoR) or Dual-Quaternion Skinning (DQS)** in `stdlib/motion/skin.loft`.
   - Residual corrective: train a tiny sparse MLP / PSD blendshape bank predicting `v_FEM - v_CoR` from local joint angles + body fat/muscle identity modes.
   - Optional live layer: lightweight 4–8 iteration GPU XPBD pass in `stdlib/physics/` for **true live secondary jiggle and external object contact** (forearm compressing against a boat rail, armor strap indenting a shoulder—impossible for purely kinematic 3DMMs!).

**Why this is genuinely frontier:** Works not just for humans, but **automatically generalizes to any non-human body (orc, gorilla, troll, dragon)** where 5,000-subject 4D scan datasets will *never* exist!

---

## 4. Frontier Research Direction 3 — Non-Human & Fantasy Characters (Orcs, Elves, Goblins, Stylized) via GNM Anatomical Prior Transfer

**Core insight:** Google & Meta only scanned humans—so raw GNM cannot sample an orc, elf, goblin, or Pixar character. **However, ~85% of what makes a fantasy humanoid face feel alive is human facial biomechanics**: eyelid sliding over curved eyeballs, corneal wetness, lip seal/compression during speech, cheek bunching, brow furrowing, tongue/teeth occlusion, and micro-gaze saccades!

**How Loft turns GNM into an unstoppable non-human character engine:**

1. **Identity Warp + Deformation Transfer (Sumner & Popović / Jacobian Transfer):**
   - Start from GNM Head’s neutral mesh (17.8k verts + teeth + gums + tongue + dual-layer eyes).
   - Sculpt or procedurally deform the **neutral identity** into an **Orc / Elf / Troll / Stylized Hero** using:
     - Loft’s `VolField` brushes (`stdlib/field/brushes.loft`) + SDF/cage warps (heavy brow ridge, wide prognathic jaw, pointed ears, pronounced lower tusks on UDIM `1006`, broad nose, scarred cheek).
   - **Transfer all 383 GNM expression modes automatically** via per-triangle deformation-gradient (Jacobian) transfer or local-frame tangent-space delta transfer!
   - **Result:** Your orc immediately inherits **383 scan-grade facial expressions, blinks, eye darts, tongue articulation, and video-to-3D GNM Prediction performance capture**—with tusks, fangs, and heavy brows deforming anatomically!
2. **Non-Destructive Hybrid Sculpting (`PHILOSOPHY.md §3.5`):**
   - Keep `Base GNM Mesh + Non-Human Identity Warp + 383 Transferred Expressions` as the animated macro rig, and layer **Loft `VolField` residual detail / displacement** + **Continuum Materials** across the 7 UDIM tiles:
     - UDIM `1001`: weathered olive/ash orc hide, healed battle scars, capillary redness, pore roughness, sweat sheen—0.2 mm to 20 m continuity with **zero Lightstage scans**.
     - UDIM `1002–1005`: amber/cat-slit/glowing irises beneath real refractive wet corneas.
     - UDIM `1006`: yellowing ivory tusks & teeth + dark-red subsurface gums.
     - UDIM `1007`: wet subsurface tongue.
     - Loft 48k-strand groom: coarse braids, stubble, tufted brows, scar-interrupted hairlines.
3. **Stylized / Cartoon / Animal-Humanoid Extension:**
   - Apply the exact same Jacobian expression transfer + eye/mouth re-proportioning to stylized Pixar-like characters (oversized eyes, simplified cheeks) so Loft’s procedural characters get real acting rigs instead of rigid SDF heads.

---

## 5. Frontier Research Direction 4 — Training & Inference Pipelines on Loft’s Meta-Engine

Because Loft is a deterministic, headless, multi-bounce `wgpu` meta-engine (`loft-tools serve` + `loft-web` WebGPU/WASM), it unlocks **both inference and training loops** that traditional C++ engines can’t easily match:

### A. Real-Time Batched Inference Pipeline (Crowds & Live Agents)
- **Shared-Basis GPU Instancing (`stdlib/motion/gnm_crowd.{loft,wgsl}`):**
  - Store ONE immutable copy of GNM’s `Template`, `IdBasis`, `ExprBasis`, and sparse pose-corrective weights in GPU read-only storage buffers.
  - Per character instance $i \in [0, N)$, upload only a tiny compact control row (`identity`, active sparse `expr` indices/weights, `pose` matrices — ~1–2 KB/character!).
  - One compute pass evaluates morph + sparse correctives + skinning + normal reconstruction for **hundreds of unique characters** in parallel (LOD0 full GNM for hero close-ups, LOD1 reduced mesh + card hair for crowds).
- **Live Streaming Control Sources:**
  - Speech audio → Wav2ARKit / audio-to-GNM neural predictor → `POST /table` (`loft-tools serve`) or `view.write()` (`loft-web` WebGPU browser).
  - Monocular webcam/video → **GNM Head Prediction** → native 383-dim GNM expressions → live Loft character (human or orc!).
  - LLM / Game Master dialogue → semantic `ExpressionSampler` + prosody timing + gaze targets → deterministic, frame-seekable `Motion.bin` playback.

### B. Closed-Loop Agentic Look-Dev & Inverse-Graphics Pipeline
- **Differentiable / Zero-Recompile Parameter Fitting:**
  - Combine GNM geometry (human or deformation-transferred orc) + Loft’s `Continuum` procedural skin/hide/eye shaders + `loft-tools serve` (`compare` + `changed_bbox` + `aov`/`sheet`/`sweep` + `fit_silhouette.py`).
  - Let visual/VLM agents or black-box/gradient optimizers fit procedural skin parameters (melanin, hemoglobin, pore scale, oil roughness, scar placement, subsurface radius) directly against reference photography or concept art under **multi-bounce HDR studio lighting**—producing lightweight, infinitely relightable, resolution-independent procedural materials instead of giant baked 8K texture packs.
- **Synthetic Data Generation (Sim-to-Real / Perception Training):**
  - Sample thousands of diverse Apache 2.0 GNM identities + 383 expressions + poses + Loft procedural Continuum skin + 48k grooms + cloth + physically accurate multi-bounce HDR lighting + exact ground-truth AOVs (albedo, normal, depth, UV, visibility IDs, 3D landmarks, lighting probes).
  - Generate legally clean (Apache 2.0!), ultra-high-fidelity synthetic face/body/creature datasets for training inverse-rendering, relighting, audio-to-face, or non-human face-tracking models—bypassing the MetaHuman legal ban on ML dataset generation!

---

## 6. Recommended Execution Sequence (Disciplined, Pull-Driven)

| Horizon | Project | Effort | Risk | Core Value |
|---|---|---|---|---|
| **Now (Immediate)** | `loft-tools` minimal polish (`changed_bbox`, live `compare` on `/render`, unrounded `max_mae` fix, doc updates for `gpu_ms` + `loft-web`) | ~0.5 day | Very low | Sharpens agent loop across *all* sub meta-engines (0 LOC in `crates/`). |
| **Next (High-ROI Character Jump)** | **Track A:** `tools/loft-verify/gnm/pack.py` (GNM Head) + Bram-style shader test (UDIM skin/cornea/teeth/tongue + 48k groom) | ~2 days | Low | Instant massive jump in open-licensed close-up face & mouth realism. |
| **Near-Term (Unique Loft Edge)** | **Orc / Non-Human Prior Transfer:** Sculpted non-human identity warp on GNM Head + Jacobian transfer of 383 expressions + Continuum hide/tusk/eye shaders | ~3–5 days | Medium | Unlocks expressive Apache 2.0 fantasy/stylized heroes nobody else has. |
| **Medium-Term (Unified Body)** | **MHR → GNM Body Distillation** + CoR/DQS skinning (`stdlib/motion/`) — *re-check first if Google shipped GNM Body correctives* | ~1 week | Medium | Best-of-both-worlds Apache 2.0 full human (GNM face/body/UDIMs + MHR correctives). |
| **Frontier R&D** | **Zero-Scanner Physics-Distilled Soft-Tissue ML Deformer** (FEM/XPBD → sparse GPU MLP) + **Synthetic Data / Inverse-Appearance Pipeline** | Multi-week | Higher | Generalizes to *any* creature morphology + enables legally clean Apache 2.0 ML training pipelines on Loft. |
