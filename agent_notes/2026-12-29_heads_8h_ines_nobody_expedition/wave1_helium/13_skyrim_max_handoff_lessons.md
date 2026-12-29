# Partner Handoff Lessons (`~/git/skyrim_max/frontier/17_HANDOFF.md`)

**Extractor:** Helium-H13 (read-only audit of `skyrim_max`)  
**Primary source:** [`17_HANDOFF.md`](file:///Users/nicholasbardy/git/skyrim_max/frontier/17_HANDOFF.md) (27 Dec 2026, after Round 11)  
**Cross-checked supporting docs:** [`14_LIP_FLESH.md`](file:///Users/nicholasbardy/git/skyrim_max/frontier/14_LIP_FLESH.md), [`15_HANDOFF_TO_NEON.md`](file:///Users/nicholasbardy/git/skyrim_max/frontier/15_HANDOFF_TO_NEON.md), [`PROGRESS.md`](file:///Users/nicholasbardy/git/skyrim_max/frontier/PROGRESS.md), [`17_HANDOFF_before_2026-12-27_0200.md`](file:///Users/nicholasbardy/git/skyrim_max/frontier/reviews/17_HANDOFF_before_2026-12-27_0200.md), and `DrapeBasis` shader contract in `gnm_unified_rig.wgsl`.

> **Evidence caveat:** All scores reported in `17_HANDOFF.md` are **Claude's by-eye estimates** (MetaHuman stills ≈ 8/10). **Zero blind human votes** have been completed on any round or on the lip comparison sheets.

---

## Snapshot of Partner State (Round 11, 27 Dec 2026)

| Area | Before | Round 10–11 | Notes |
|---|---:|---:|---|
| Whole person, bald | 6.5 | **7.0** | Everything merged in `experiments/hero/` |
| Skin (fair / dark) | 5.0 | **7.0** | Rule-based 0.2–8 mm + measured color; dark skin slightly waxy |
| Shape (cast of 4 people) | clay only | **6.5** | Tobias fixed in Round 11; Marta still reads masculine |
| Teeth & mouth | 4.0 | **6.5** | Good at portrait distance; canine oval & flat tongue up close |
| Brows & lashes | — | **7.0** | Single thin hairs (~0.07 mm) with sub-pixel alpha |
| Eyes | 7.0 | **7.5** | Calmer iris, lid contact & tear-mask fixes |
| Expressions | — | **6.5** | Frown reads angry; scrunch under-creased |
| Scalp hair & beard | — | **5.0** | Thick, straight, flat ribbons; hard edges (Neon's lane) |

**Reference sheets to inspect in `~/git/skyrim_max/output/human-plan/progress/`:**
`2026-12-27-round10-people.webp`, `2026-12-27-round10-faces.webp`, `2026-12-27-round10-close.webp`, `2026-12-27-round11-tobias-front.webp`, `2026-12-27-round11-tobias-marta.webp`, `timeline.webp`.

---

## 1. Verified Breakthroughs We Can Adopt

### 1.1 Attach Everything to GNM's Topology, Not to One Face
Google's GNM head is a fixed 17,821-vertex net with identical vertex indexing across all identities (`point 5,000` is the same anatomical landmark on everyone). Attaching features to topology lets skin, folds, brows, and teeth transfer to new heads without remaking assets:
- **Head shape:** move vertices anywhere while preserving order → inherits all 383 GNM expression deltas.
- **Skin & folds:** bound to GNM's UV layout (tile 1001).
- **Fold depth:** driven by live mesh squeeze.
- **Brows & lashes:** anchored to net triangles (move automatically with skin).
- **Teeth:** reuse GNM's 32 separate crowns.
- **Cost per person:** ~1 MB total (~170–200 KB record + ~855 KB shape) and 1–2.5 s bake time over one shared map.

### 1.2 Rule-Based Skin in Real Millimeters (Zero Scans)
- `bake_skin.py` synthesizes pores, grooves, blotches, and veins across **0.2–8 mm** in real millimeters on GNM's base head (no photo scans).
- Per-person **48×48 UV-scale patches** (`hero/person.py`) keep pore physical size identical on small and wide heads, cutting area distortion >20% from **26–40% down to 8–9%**.
- Mid-frequency contrast jump (2 mm scale, `measure.py`): forehead **0.22% → 1.57%** (front light), cheek **0.59% → 2.46%**.
- Oily-zone pore density (dense on nose, sparse on cheek) + uneven blood/pigment (redder nostrils/cheeks) + fine color variation without oversized blotches.

### 1.3 Expression- and Age-Following Folds from Live Squeeze
- `bake_folds.py` + `squeeze.py`: anatomical fold lines stay fixed on the UV map; the **live squeeze** across each line sets fold depth; age (`Style[6].y` = years / 100) gates when each line appears.
- One unified system drives smile, frown, scrunch, and age — **zero per-expression wrinkle maps** and zero painted-on dark grooves.
- Key fixes already resolved in `hero/` (do **not** copy older Round 6 shader code verbatim):
  1. Kinked fold lines caused by unsigned distance.
  2. Double clamp that accidentally capped fold angles at 20°.
  3. Missing slope term in normal perturbation.
  4. Grooves painted up to 21% too dark (folds should be shaded by light, not painted).

### 1.4 Measured Skin Color & Exact Blurred Softbox Specular
- Replaced hand-tuned color with measured melanin/hemoglobin math (`fit_color.py`, `skin_color.json`) and replaced the dimmed softbox highlight (kept only ~30% of light energy) with the exact blurred softbox lobe.
- Fixed orange fair skin, orange lips on dark skin, and greasy/wet patches across **both** fair and dark skin in two rounds (after three failed by-eye attempts).

### 1.5 Teeth, Gums & Mouth Interior (4.0 → 6.5)
- Admitting light **only through the open lips** naturally darkens the back of the mouth cavity (removed flat interior and blue patch).
- Rounded coarse GNM tooth silhouettes by splitting triangles during draw; added natural color and real gums so each front tooth catches an individual highlight.
- Skin outside the mouth remained essentially unchanged (mean diff 0.02 / 255).

### 1.6 Glowing-Eye / Pale-Jawline / Lid & Lash Fixes (7.0 → 7.5 eyes)
- **Pale jawline outline:** Isolated via **single-light ablation** (3 diagnostic renders toggling lights/terms off one at a time). Root cause was the added edge glow (`rim_glow + fuzz_lobe`). Removing `rim_glow` and cutting skin fuzz to 1/5 eliminated the pale jaw line on both fair and dark skin.
- **Glowing eye whites & oversaturated iris:** Darkened eye whites ~25% and made irises grayer/darker.
- **White bar on eye:** Fixed a buffer-slot collision where the tear mask was stored in the slot read as scar color.
- **Eyelid gaps / blinking:** Placed lids *on* the eyeball surface sharing contact points (`FACE.patch`) rather than pushing vertices outward; blinks close cleanly across 11 heads.
- **Wire-like floating lashes:** Built single-hair brows/lashes (~0.07 mm, sub-pixel alpha) and lifted lash roots out of the lid (97% previously started under the lid; under-skin points dropped **54% → 11%**).

### 1.7 Inverse Constraint Solver ("Solving Backwards")
- Formulate target measurements (e.g., inner brows −3 mm, nose 58 mm, frown squeeze 20% / 15%, lips stationary) and **jointly solve for the smallest parameter delta** meeting all targets while keeping unspecified regions within 2 spreads.
- **Frown (`hero/frown.py`):** Achieved asymmetric angry brow furrow with 2.9 mm brow drop, 20%/15% squeeze, stationary lips, and **0 flipped triangles** (using GNM's existing controls — no new blendshapes needed).
- **Identity bounds (`people/people.py`):** Fixed Tobias's protruding mouth/muzzle from **5.7 / 6.6 spreads → 2.0 / 0.7 spreads** while preserving cast diversity (8.0 mm mean pairwise difference vs 8.1 mm before).

### 1.8 Incompressible Volumetric Lip Solver & `DrapeBasis` Contract
From [`14_LIP_FLESH.md`](file:///Users/nicholasbardy/git/skyrim_max/frontier/14_LIP_FLESH.md) & [`15_HANDOFF_TO_NEON.md`](file:///Users/nicholasbardy/git/skyrim_max/frontier/15_HANDOFF_TO_NEON.md):
- **Method (`lip_flesh.py`):** Fills the volume between outer lip and mouth lining with ~64,000 fTetWild tetrahedra. Gum-embedded flesh is anchored to bone; teeth/jaw/tusks are solid; lips repel half-each; orbicularis ring maintains mouth opening; **one fixed matrix moves the coupled system together**.
- **Measured results (5 faces × 3 expressions = 15 cases in `lip_pairs.npz`):**
  - Interpenetration ≤ 0.15 mm: plain copy **2/15** → surface repair (`e20`) **9/15** → **flesh 12/15**.
  - Mouth opening ≤ 1 mm (12 non-human cases): **12/12** (worst 0.49 mm).
  - Lip volume (pressed lips): **within 0.3%** on all 5 faces (plain copy lost 5–9%).
  - Folded triangles ≤ +5 over copy: **14/15**.
- **`DrapeBasis.bin` ABI ready for Loft (`gnm_unified_rig.wgsl`):**
  - `@binding(14) DrapeBasis: array<vec4f>`, capacity `40,000`, storing **17 `vec4f` per active drape vertex** (mean residual + 16 rank-16 tangent-frame elastic drape modes).
  - `lip_pairs.npz` holds `rest`, `copied`, `surface`, `flesh`, `flesh_minus_copied` (`17,821 × 3`, `float32`).
  - **Mandatory conversion when packing `DrapeBasis.bin`:** partner arrays are in **millimeters**, world **XYZ**; Loft's `Rest_*.bin` is in **centimeters**, and `DrapeBasis` expects the **local tangent frame**.
- **Retracted target (do not use):** Partner explicitly retracted *"20% squeeze bulges 25% beside the tusk"* — flesh bulged mostly forward in the block test.

### 1.9 Evaluation & Debugging Discipline
- Judge skin on a **neutral, closed-mouth face in side light** (big smiles hide skin flaws).
- Test **both fair and dark skin every round** (specular dominates perception on dark skin).
- **Single-variable ablation** at locked camera/lighting immediately surfaced the pale jaw outline that guessing missed.
- Track quantitative metrics (`measure.py`) alongside paired side-by-side renders.

---

## 2. Documented Failures, Dead-Ends & Open Bugs (Do Not Repeat)

### 2.1 Active Character & Expression Bugs (Top Priorities)
| Bug | Exact Evidence / Status | Implication for Our Expedition |
|---|---|---|
| **Marta (74F) reads as a man** | Unfixed in Round 11 even after manual brow, jaw, and ear feminization edits. Small shape tweaks failed. Also hard ridge on cheek; teeth too white for 74; overly blue eyes (pre-merge). | Older-female craniofacial & soft-tissue morphology needs principled data-backed geometry + hair, not small post-hoc tweaks. |
| **Tobias's lips match his skin color** | Open #1 next item after Round 11. Soft/unclear vermilion border; broad straight-sided nose; nose bridge flat in profile; face length misses target by 1.3 mm. | Per-person lip pigment, hemoglobin, roughness, and vermilion-edge contrast must be explicitly authored/coupled per identity. |
| **Big grins half-shut Tobias's eyes** | Open #2 next item. GNM applies identical additive expression vectors to every head regardless of facial proportions. | Expression amplitudes **must be scaled per head/anatomy**, not blindly applied identically. |
| **Scrunch lacks creases at age 30** | Too few squeeze lines in scrunch expression; inner eye corner slightly dark; lashes slightly long/even. | Check age-to-fold gating curve and cheek/glabella/canthus squeeze sensitivity. |
| **Teeth close-up artifacts** | Hard-edged oval facet on one canine (open smile); flat tongue with thin line; dim upper teeth when wide open; teeth never vary with age. | Subdivide/smooth canine ridge, shade tongue volume, improve mouth-interior bounce, add age-driven yellowing/wear. |
| **Dark skin slightly waxy** | Noted in Round 10 even with measured shine. | Watch Fresnel/micro-roughness and subsurface lobe balance on high-melanin skin. |
| **Strong sculpting folds triangles** | Up to **37 folded triangles** on worst of 12 heads (Emil jumped 9 → 31 during range clamping). | Enforce flip-free Jacobian/inversion constraints during identity sculpting. |
| **Scalp hair & beard still 5/10** | Flat ribbons, thick/straight wires, hard beard/brow block edges. **Drawing thinner wavy strands (4× per strand) barely changed the look.** | Hairline softness, clumping, beard-edge taper, and depth-sorted compositing come *before* simply shrinking strand radius. |

### 2.2 Failed Methods / Dead-Ends
1. **Unconstrained inverse solve (no tearing/stretch penalty):** First frown solve hit numerical brow targets by crumpling the forehead (**159 flipped triangles**). Always include smoothness / uneven-stretch regularization.
2. **Pinning facial sizes one at a time:** Turned Tobias into a caricature. Always solve all targets simultaneously with soft bounds on unconstrained dimensions.
3. **Gender classifier fitted on GNM:** Called **Ines** (a clearly female head) a man — does not generalize across diverse sculpted heads. Do **not** use a GNM-trained gender score as a gate.
4. **Fitting identity variance to survey sizes:** Failed held-back validation tests twice (**+117% worse**).
5. **Expression-derived wrinkle orientation (`e23_lines.py`):** Summing skin squash across 180 GNM expressions gave good orientation on forehead (5°) and outer eye corner (28°), but **failed between brows (6° vs 90° target)** and **above lip (20° vs 90° target)**. Use anatomical line templates + live squeeze instead.
6. **Newton/Warp point-by-point lip solver (`e21.py`):** Never settled; point-by-point relaxation let the lower lip catch under the teeth. Use a globally coupled matrix solve.
7. **Volumetric lip solver remaining gaps (`14_LIP_FLESH.md`):**
   - **0 / 15** cases free of inverted tetrahedra (**5–55 inverted tets** of ~64,000 in every single case).
   - **Pucker volume failed on all 5 faces** (overall 7/15 within 1%, worst **−1.74%**).
   - **3 contact misses:** human pucker (1.02 mm into gum), elf snarl (0.60 mm vs surface repair's 0.42 mm), Orc 2 pucker (0.82 mm lip-in-lip, +7 extra folds).
   - **0 / 15 converged** to the "drawn skin is still" threshold (all hit the 250-round cap still moving 0.008–0.075 mm/round).
   - **Closed mouths need a live lip-on-lip contact rule** (tusk clamp does not cover it).
   - **15 pairs is too small to train on** — use only to validate the `DrapeBasis` plug-in.
8. **Narrowing the softbox highlight:** Earlier diagnosis wrongly claimed Neon's highlight was too wide; it was actually **too dim** (~30% energy). Narrowing it made skin look wet/plastic.
9. **Painting wrinkles dark / fixed wrinkles in smiles / hiding triangles for wounds / pushing skin off eyeballs vertex-by-vertex / single template orc delta:** All documented regressions in `PROGRESS.md` (drawn-on lines, mask effect, hollow holes, torn lids, cloned orcs).
10. **Premature single-part polishing:** Polishing lips for days while bare skin sat at 5/10 stalled overall realism.

### 2.3 Pipeline, Memory, Data & Legal Traps
- **Skin table exceeds 128 MB safe limit:** Now **229 MB** (14,209,024 rows after expanding the fold direction map to 512²; previously 190 / 213 MB). Must compress/pack before shipping cross-device.
- **Auto-deletion of `loft/out/*.bin`:** `loft/scripts/clean_out.py` deletes `.bin` files older than 12 hours unless a `.keep` file is present in the directory.
- **Table-slot merge collisions:** Two silent bugs hit during merges: (a) teeth and people both wrote `TissueZone` row 0 (fixed: teeth moved to row 1; run `bake_mouth.py` before `person.py`); (b) tear mask overwrote the scar color slot (drew a white bar).
- **Symlink footgun & no git in `skyrim_max`:** Some tables symlink into older folders (never write through a link); `skyrim_max` has zero version control.
- **Missing quantitative references & blind votes:** Zero blind votes completed; skin micro-detail amplitude still has no measured real-photo target (needs 5–10 licensed adult close-ups).
- **Licensing red lines:** **No USC-HairSalon, DiffLocks, or CT2Hair hair** in product; **no Digital Emily** (real person's likeness). *(Partner notes Epic's Oct 30 / Dec 10 2026 change-log updates relaxed prior MetaHuman/AI limits, though reference targets remain licensed photos rather than Unreal captures.)*
