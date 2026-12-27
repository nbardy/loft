# GNM-to-Continuum Semantic Bridge Architecture Specification

**Author:** Neon #2 (`GNM-to-Continuum Semantic Bridge Architect`)  
**Target Path:** `out/campaign_12h_continuum_frontier/gnm_hybrid_swarm/neon_2_gnm_continuum_semantic_bridge.md`  
**Core Architectural Constraints:** `0 LOC` in `crates/` · `0` species/asset tokens or branches in WGSL · `<= 7` storage buffers per stage (`<= 8` including live `loft_params`) · `0 B` workgroup shared memory · `det: true` across all passes · `100%` backward-compatible with `stdlib/materials/continuum.wgsl`, `stdlib/continuum/shape_sdf.wgsl`, `stdlib/continuum/surface_v2.wgsl`, and `stdlib/groom/groom_v5.wgsl`.

---

## Executive Architectural Thesis

Google's **Generic Neutral Model (GNM)** (`gnm_head.npz`: `17,821` vertices, `35,324` triangles, `4` joints, `6` anatomical components, `253` identity PCA modes, `383` localized expression modes, `46` anatomical vertex groups, exact `mirror_indices`) is simultaneously **the strongest semantic scaffold we have for digital humanoids** and **a catastrophic geometric trap if used as a direct linear mesh or shading model**.

- **Where GNM is a secret superpower:** Raw 3D scans, NeRFs/Gaussian splats, and diffusion meshes give unstructured geometry with zero anatomical meaning. GNM gives us a **canonical anatomical coordinate frame**, **46 exact biological/topological partitions** (separating mucosa, thin periorbital eyelid, sebaceous T-zone, beard follicle fields, cartilage ear helix, and rigid ocular/dental anchors), **exact bilateral correspondence (`mirror_indices`)**, and **383 localized muscular expression modes** whose differentials generate both a resting **Langer's skin-tension field** $\mathbf{T}_{\text{Langer}}(u,v)$ and a live **2×2 Green–Lagrange surface strain tensor** $\mathbf{E}(u,v,\psi)$.
- **Where GNM fails:**
  1. Its **253-mode linear PCA identity basis** over-smooths bone structure, jaw angles, and individual likeness (Wave A2 showed PCA misses sharp facial anatomy and diverges out-of-distribution on Fair, Heroine, Orcs, and Trolls).
  2. Its **raw linear expression addition** ($V_{\text{id}} + \sum_k \psi_k B_k$) produces massive self-intersections (`4,401` intersecting pairs and `417` reversed triangles in Wave A1; `234` neutral lip crossings and `24.42 mm` Cave Troll blink depth split in Wave B2).
  3. Its **canonical topology stops at the human head/neck** (`Y + 0.54 Z = 216 mm` cut) and cannot natively represent quadrupeds, trees, columnar basalt, spaceships, or non-humanoid overhangs.
- **The Bridge Solution:** Introduce a single, carrier-agnostic, physics-only GPU contract — **`SemanticFieldAtlas` (`CarrierSemantic`, 48 B/vertex)** + **`DynamicSurface` (32 B/vertex)** — that compiles GNM's 46 vertex groups and 383 expression kinematics offline into **continuous physical tissue and tensor fields**, computes the exact live **2×2 Green–Lagrange strain tensor** $\mathbf{E}(u,v,\psi)$ on GPU, and feeds the exact same WGSL Continuum Shape (`shape_sdf.wgsl`), Continuum Surface (`surface_v2.wgsl`), Silhouette Shell (`silhouette_shell.wgsl`), and Groom v5 (`groom_v5.wgsl`) shaders used by non-humanoid worlds (rhino hide, ancient bark, basalt, spaceship bulkheads).
- **Immediate Campaign Payoff:**
  - Eliminates the `34 MiB` `ContinuumFacePriors` table (`8,912,896 × u32`) in M12/M12.5, replacing it with `2.09 MiB` of unified `CarrierSemantic` (an **87–94% prior VRAM cut**) and cutting `pass actor` storage buffer pressure from `8/8` down to **`6–7` storage buffers** (`<= 8` even with live `loft_params`), directly helping break the M4 Metal `actor` bottleneck (`9–22 ms` → target `<= 4.5 ms`).
  - Replaces M12.5's scalar isotropic strain (`strain += max(0, 1 - dist/rest)`) with the exact **2×2 surface strain tensor** coupled to **Langer's orientation field**, killing both **Mordor's ruled horizontal stripes** and **Cave Troll's disconnected bird-track cracks** at their mathematical root.

---

## 1. Why GNM's 46 Vertex Groups + 383 Expressions Are a Secret Superpower

### 1.1 Exact Structural Inventory of `gnm_head.npz`

Direct inspection of `out/character-weights/gnm_head.npz` reveals a remarkably clean, layered semantic hierarchy across all `17,821` vertices:

| Group Indices | Category | Exact GNM Groups & Vertex Counts | Structural Role in the Continuum Bridge |
|---|---|---|---|
| `0–4` | **Manifold & Symmetry** | `skin` (`12,466`), `skin_exterior` (`11,460`), `left` (`9,068`), `right` (`9,068`), `hockey_mask` (`4,592`) | Separates visible exterior skin from internal oral/ocular liners (`1,006` liner verts); `hockey_mask` is the **exact disjoint union** of the 20 facial regions (`26..45`); `left`/`right` + `mirror_indices` guarantee symmetric tangent/phase construction. |
| `5–8` | **Oral Soft Margins** | `upper_lip` (`145`), `lower_lip` (`145`), `mouth_sock` (`406`), `tongue` (`933`) | Defines vermilion mucosa transition (`b_vasc → 0.95`, `s_sebum → 0.85`, `d_dermis → 0.35 mm`), active-set lip contact seal boundary (`290` lip margin verts), and articulated tongue attachment. |
| `9–12` | **Rigid Dental Arches** | `gums` (`1,404`), `teeth` (`1,868`), `upper_teeth_and_gums` (`1,440`), `lower_teeth_and_gums` (`1,440`) | Exact topological partition for independent `SE(3)` Kabsch jaw/maxilla transforms (`rigid_chart_id = 3, 4`), `392` shared gingival pin vertices (`is_enamel_fairing` flag), and `k_stiff = 1.0`. |
| `13–21` | **Ocular Anchors & Sockets** | `eyes` (`1,542`), `left_eye` (`771`), `right_eye` (`771`), `eye_sockets` (`608`), `eye_interiors` (`770`), `eye_exteriors` (`772`), `scleras` (`480`), `irises` (`290`), `pupils` (`98`) | Independent `SE(3)` globe charts (`rigid_chart_id = 1, 2`), corneal wet-film clearcoat (`s_sebum = 1.0`), lacrimal/socket liner mask (`contact_margin = 1.0`), and exact concentric boundary conditions for orbicularis oculi Langer lines. |
| `22` | **Cartilage Helix** | `ears` (`1,054`) | Thin, cartilage-backed translucent dermis (`d_dermis ≈ 1.1 mm`, `k_stiff ≈ 0.72`, `b_vasc ≈ 0.65`) with helical tangent alignment and low expression mobility. |
| `23–25` | **Smooth Expression Ramps** | `expression_basis_left_eye` (`1,425`, `890` soft), `expression_basis_right_eye` (`1,425`, `890` soft), `expression_basis_mouth_nose_ears` (`6,989`, `2,930` soft) | The **only 3 continuous `[0,1]` weight fields** in GNM — ready-made $C^1$ anatomical falloff masks for periorbital vs lower-face biomechanical coupling without hand-painted masks. |
| `26–45` | **20 Disjoint Facial Regions** | `forehead_region` (`371`), `left/right_brow_region` (`152`×2), `middle_brow_region` (`110`), `left/right_temple_region` (`62`×2), `left/right_orbital_region` (`668`×2), `left/right_zygomatic_region` (`105`×2), `nose_region` (`889`), `left/right_parotid_region` (`125`×2), `left/right_infraorbital_region` (`142`×2), `left/right_cheek_region` (`182`×2), `upper_lip_region` (`338`), `lower_lip_region` (`372`), `chin_region` (`136`) | Exact `4,592`-vertex biological atlas encoding regional dermal thickness, sebaceous T-zone, periorbital thinness, capillary density, beard/brow follicle density, and Langer tension boundary curves. Remaining `5,814` `skin_exterior` vertices (`scalp/occiput/neck`) partition cleanly by `skinning_weights[0..1]` (`neck` vs `head` joint) and cranial elevation. |

### 1.2 Why Scans & Diffusion Meshes Cannot Replicate This

A photogrammetry scan or diffusion output yields an unstructured point cloud or triangle soup $\mathcal{M}_{\text{raw}}$. Even if re-topologized, it lacks:
1. **Sub-dermal tissue identity:** A scan cannot tell thin `0.5 mm` upper-eyelid skin from `3.2 mm` malar cheek dermis, or vascular vermilion mucosa from keratinized nasal-bridge skin, or enamel from gingival collar.
2. **Intrinsic orientation (Langer's cleavage lines):** In resting neutral pose, human skin looks nearly smooth at macro resolution, yet its collagen fiber bundles have a strongly anisotropic resting tension field $\mathbf{T}_{\text{Langer}}(u,v)$ that governs *both* micro-furrow orientation and dynamic crease formation.
3. **Live biomechanical kinematics:** GNM's **383 localized expression modes** (`left_eye_region_*`, `right_eye_region_*`, `mouth_nose_ears`, `tongue_*`, `pupils_000`) encode the exact tangent-plane contraction axes of facial mimetic muscles (`frontalis`, `corrugator`, `orbicularis oculi`, `zygomaticus`, `orbicularis oris`, `levator labii`).

### 1.3 Mathematical Derivation of $\mathbf{T}_{\text{Langer}}(u,v)$ from the 46 Groups + 383 Expressions

Instead of hand-authoring UV stripes (which caused Mordor's ruled horizontal lines) or isotropic random cracks (which caused Cave Troll's bird tracks), we synthesize the resting **Langer's tension & follicle orientation field** offline once on the canonical `17,821`-vertex manifold using a **dual-source PDE + biomechanical stress eigenfield**, then transport it linearly onto any `43,580`-vertex pinned Loop carrier via B1's exact stencil (`Offsets`/`Weights`):

1. **Source A — Biomechanical Expression Compression Tensor (from the 383 Modes):**
   For each expression mode $k \in \{1,\dots,383\}$ with normalized activation weight $w_k$, evaluate its tangent-plane deformation gradient $\mathbf{F}_k(v) \in \mathbb{R}^{3\times 2}$ on the rest surface and compute its negative (compressive) Green–Lagrange part $\mathbf{E}_k^-(v) = \big[\frac{1}{2}(\mathbf{F}_k^\top \mathbf{F}_k - \mathbf{I})\big]_-$ in the vertex tangent frame. Because elastic membranes buckle **perpendicular** to peak compressive strain, rotate each mode's compressive tensor by $\pi/2$:
   $$\mathbf{S}_{\text{expr}}(v) = \sum_{k=1}^{383} w_k \, \mathbf{R}_{\pi/2} \big(-\mathbf{E}_k^-(v)\big) \mathbf{R}_{\pi/2}^\top$$
   The dominant eigenvector of $\mathbf{S}_{\text{expr}}(v)$ directly recovers true anatomical wrinkle lines (horizontal forehead lines, radial crow's feet, arcuate nasolabial creases, radial perioral lines) purely from GNM's 383 modes!

2. **Source B — Anatomical Boundary-Constrained 2-RoSy Vector Heat PDE (from the 46 Groups):**
   In low-motion regions (`scalp`, `occiput`, `ears`, `neck`, `nose_region` bridge), $\operatorname{tr}(\mathbf{S}_{\text{expr}})$ is small. We solve a single sparse symmetric positive-definite (SPD) complex line-field system on the cotangent Laplacian $\mathbf{L}$ of `skin_exterior`:
   $$(\mathbf{L}_{\text{conn}} + \alpha \mathbf{W}_{\text{bc}}) \mathbf{z} = \alpha \mathbf{W}_{\text{bc}} \mathbf{z}_{\text{bc}}, \qquad z_v = \rho_v e^{i 2\theta_v}$$
   where boundary tangents $\mathbf{z}_{\text{bc}}$ are extracted directly from GNM group boundary polylines:
   - Concentric tangents along `eye_sockets` $\cap$ `orbital_region` and `upper_lip`/`lower_lip` $\cap$ `lip_region`;
   - Transverse tangents across `forehead_region` and `middle_brow_region`;
   - Arcuate boundary tangents along `nose_region` $\cap$ (`cheek_region` $\cup$ `upper_lip_region`);
   - Helical tangents on `ears` and sternocleidomastoid collar lines along the `neck`/`head` `skinning_weights` isoline.

3. **Fused Polar Tangent + Structural Anisotropy:**
   Fuse $\mathbf{S}_{\text{total}}(v) = \mathbf{S}_{\text{expr}}(v) + \lambda_{\text{pde}}\,\mathbf{S}_{\text{RoSy}}(v)$ (symmetrized via `mirror_indices` for exact bilateral invariance). Let its eigenvalues be $\sigma_1 \ge \sigma_2 \ge 0$:
   - **Principal tangent $\mathbf{t}_1^{\text{rest}}(v)$:** unit eigenvector of $\sigma_1$, oriented consistently as a **1-RoSy polar vector** using the signed hair/follicle growth prior (posterior-downward on scalp, lateral-outward on brow, downward on beard zones `parotid`+`cheek`+`chin`+`upper_lip_region`). Wrinkle/fracture shaders consume the sign-invariant nematic tensor $\mathbf{t}_1 \otimes \mathbf{t}_1$; Groom v5 consumes the signed polar vector $\mathbf{t}_1$ directly!
   - **Structural anisotropy:** $a(v) = \frac{\sigma_1 - \sigma_2}{\sigma_1 + \sigma_2 + \epsilon} \in [0, 1]$ (high on forehead, nasolabial fold, lip vermilion, neck cords; low on isotropic nose tip and malar center).

---

## 2. The Data-Driven `SemanticFieldAtlas` ABI (Zero Species Branches in WGSL)

### 2.1 Architectural Principle: Physical Fields, Never Class Labels

Every Continuum Shape and Continuum Surface shader MUST obey the **Physical Substitution Invariant**:
> *No shader in `stdlib/continuum/` or `stdlib/groom/` may inspect a species ID, anatomical region enum, character index, or asset name. All spatial variation enters exclusively as continuous physical fields in SI/mm or dimensionless `[0, 1]` ratios via `SemanticSample`, plus numeric `Recipe` slots.*

This single invariant guarantees that a human portrait, a Mordor Orc, a Cave Troll, a colossal rhino, ancient oak bark, columnar basalt, and a riveted spaceship bulkhead execute the **exact same compiled WGSL pipeline**.

### 2.2 Logical WGSL Contract: `SemanticSample` & `StrainTensor2D`

```wgsl
// Pure physical surface semantics in rest millimetres. Zero species or region IDs.
struct SemanticSample {
    // 1. Tensor Orientation Field (Langer lines / wood grain / fracture cleavage / groom flow)
    t1_rest: vec3f,        // Unit 1-RoSy polar tangent in rest frame (t2 = normalize(cross(n_rest, t1_rest)))
    anisotropy: f32,       // [0, 1] Nematic coherence (0 = isotropic pores/clay, 1 = strongly oriented folds/grain)

    // 2. Tissue / Substrate Physical Baseline
    d_dermis_mm: f32,      // Deformable surface-layer thickness in mm (0.3 eyelid/mucosa .. 25+ bark/hide/plate)
    b_vasc: f32,           // [0, 1] Subsurface vascular / mobile chromophore fraction (0 = mineral/bark/iron/scar)
    s_sebum: f32,          // [0, 1] Lipid / wet clearcoat film baseline (1 = cornea/tear, 0.65 T-zone, 0 = dry stone)
    k_stiff: f32,          // [0, 1] Normalized flexural & membrane stiffness (0.15 eyelid .. 0.95 hide/bark .. 1.0 rigid)

    // 3. Multi-Band Shape & Groom Priors
    band_gain: vec4f,      // Envelope weights for A1's 4 physical bands:
                           //   x: 30-100 mm | y: 10-30 mm | z: 2-10 mm | w: 0.3-2 mm
    follicle_density: f32, // [0, 1] Fiber/hair/bristle/moss rooting density prior
    moisture_shelter: f32, // [0, 1] Baseline crevice wetness/occlusion prior (oral roll, caruncle, bark cleft)
    phase_uv: vec2f,       // Rest chart UV in [0, 1]^2 (for optional ContinuumRow meso bank lookup)
    crease_phi: f32,       // Unwrapped harmonic Langer crease phase in cycles (eliminates planar UV stripe artifacts)
    flow_polarity: f32,    // [-1, 1] Signed fiber lift / curl bias along t1_rest

    // 4. Data-Driven Material Bank Indexing (Reordered-row invariant)
    recipe_a: u32,         // Primary Recipe index in FrameData
    recipe_b: u32,         // Secondary Recipe index (e.g., mucosa/chalk/oxide/moss)
    recipe_mix: f32,       // [0, 1] Continuous blend weight between recipe_a and recipe_b

    // 5. Boundary & Rigidity Contract
    mobility: f32,         // [0, 1] Soft diffeomorphic manifold compliance (0 = rigid SE(3) or pinned seam)
    contact_margin: f32,   // [0, 1] Contact-seal proximity (1 = attenuate normal SDF graph to 0; protects B2 seals!)
    rigid_chart_id: u32,   // 0 = soft manifold; 1..63 = independent SE(3) rigid chart (eyes, arches, armor plates)
    reach_mm: f32,         // Certified positive lower bound on injective tubular radius (A1/B1); 0 = explicit triangle
    flags: u32,            // bit 0: is_pinned_margin (450 B1 pins) | bit 1: is_enamel_fairing (392 gingival pins)
}

// Live 2x2 Green-Lagrange surface strain tensor in the vertex's canonical rest (t1, t2) frame.
struct StrainTensor2D {
    e11: f32,              // Strain along t1_rest (parallel to Langer / grain axis)
    e12: f32,              // In-plane shear strain
    e22: f32,              // Strain along t2_rest (perpendicular to Langer / across creases)
    area_jac: f32,         // Local areal Jacobian J_A = sqrt(det C) = dA_posed / dA_rest
    eps1: f32,             // Principal max strain (tension when > 0)
    eps2: f32,             // Principal min strain (compression when < 0)
    e2_dir: vec2f,         // Unit eigenvector of eps2 in local (t1, t2) frame (buckle crests run perp to e2_dir)
}
```

### 2.3 Compact GPU Storage Layout: `CarrierSemantic` (48 B/vertex) & `DynamicSurface` (32 B/vertex)

Loft's portable validation tier omits `SHADER_FLOAT16_IN_FLOAT32`; all binary16 packing reuses `continuum_pack_half2` / `continuum_unpack_half2` from `stdlib/materials/continuum.wgsl` (`0` new compiler extensions).

#### Buffer A: `CarrierSemantic` (`array<vec4u>`, stride `3 × vec4u = 48 B/vertex`, `16 B` aligned)
Replaces **both** `FineRest` (`2.09 MiB`) **and** `ContinuumFacePriors` (`34.00 MiB`) in a single `2.09 MiB` buffer (for `43,580` vertices)!

| `vec4u` Row | Word | Bits | Encoding | Physical Field |
|---|---|---|---|---|
| **Row 0** (`3*i + 0`) | `x, y, z` | `3 × f32` | `bitcast<f32>` | `rest_pos_mm.xyz` (exact rest millimetres, replaces `FineRest[3*i].xyz`) |
| | `w` | `2 × half16` | `continuum_unpack_half2` | `(d_dermis_mm, reach_mm)` — covers `0.001 mm` to `65,504 mm` |
| **Row 1** (`3*i + 1`) | `x` | `2 × snorm16` | Octahedral unit vector | `t1_rest` (`~0.002°` angular precision, zero normal dependency) |
| | `y` | `4 × unorm8` | `unpack4x8unorm` | `(anisotropy, b_vasc, s_sebum, k_stiff)` |
| | `z` | `4 × unorm8` | `unpack4x8unorm` | `band_gain.xyzw` (Bands 1–4 spatial envelopes) |
| | `w` | `4 × unorm8` | `unpack4x8unorm` | `(follicle_density, moisture_shelter, mobility, contact_margin)` |
| **Row 2** (`3*i + 2`) | `x` | `u8|u8|u8|u6|u2` | Bitfield | `recipe_a[0..7]`, `recipe_b[8..15]`, `recipe_mix[16..23]`, `rigid_chart_id[24..29]`, `flags[30..31]` |
| | `y` | `2 × half16` | `continuum_unpack_half2` | `phase_uv.xy` (unwrapped rest chart coordinates for optional meso bank) |
| | `z` | `f32` | `bitcast<f32>` | `crease_phi` (unwrapped harmonic Langer crease phase in cycles; full `f32` prevents precision banding!) |
| | `w` | `2 × half16` | `continuum_unpack_half2` | `(flow_polarity, rest_curvature_mean_inv_mm)` |

#### Buffer B: `DynamicSurface` (`array<vec4f>`, stride `2 × vec4f = 32 B/vertex`, `16 B` aligned)
Replaces `Normals` (`16 B/vertex`) with full normal + AO + **exact 2×2 Green–Lagrange surface strain tensor** (`1.39 MiB` for `43,580` vertices):

| `vec4f` Row | Components | Contents |
|---|---|---|
| **Row 0** (`2*i + 0`) | `(nx, ny, nz, ao)` | Posed unit normal (post-enamel fairing on gingival-pinned teeth) + 1-ring geometric ambient occlusion `ao ∈ [0, 1]` |
| **Row 1** (`2*i + 1`) | `(e11, e12, e22, area_jac)` | Exact 2×2 Green–Lagrange strain tensor in canonical rest `(t1, t2)` frame + areal Jacobian $J_A = \sqrt{\det\mathbf{C}}$ |

### 2.4 Complete GNM 46-Group → Physical Field Mapping (Cross-Domain Generalization Table)

Every physical field in `CarrierSemantic` compiles offline from GNM's 46 groups for humanoids — and takes directly analogous physical values for creatures and non-humanoids with **zero shader changes**:

| Anatomical / Non-Humanoid Domain | Source GNM Groups (or Procedural Carrier) | `d_dermis` (mm) | `b_vasc` | `s_sebum` | `k_stiff` | `aniso` | `mobility` / `contact_margin` | `rigid_chart_id` |
|---|---|---:|---:|---:|---:|---:|---:|---:|
| **Periorbital Eyelid** | `left/right_orbital_region` (near `eye_sockets`) | `0.55` | `0.72` | `0.38` | `0.15` | `0.88` | `1.0` / `0.95` | `0` |
| **Vermilion Lip Mucosa** | `upper_lip`, `lower_lip` | `0.35` | `0.95` | `0.85` | `0.22` | `0.92` | `1.0` / `1.00` | `0` |
| **Sebaceous T-Zone** | `nose_region`, `middle_brow_region`, center `forehead_region` | `2.10` | `0.48` | `0.68` | `0.58` | `0.35–0.80` | `1.0` / `0.00` | `0` |
| **Malar Cheek / Infraorbital** | `left/right_cheek_region`, `zygomatic`, `infraorbital` | `2.40` | `0.58` | `0.32` | `0.35` | `0.45` | `1.0` / `0.00` | `0` |
| **Beard / Brow Follicle Zone** | `parotid`, `chin`, `upper/lower_lip_region`, `brow_region` | `2.80` | `0.52` | `0.42` | `0.45` | `0.60` | `1.0` / `0.00` | `0` |
| **Cartilage Ear Helix** | `ears` (`1,054` verts) | `1.10` | `0.68` | `0.35` | `0.72` | `0.78` | `0.6` / `0.20` | `0` |
| **Scalp / Neck Transition** | `skin_exterior \ (hockey_mask ∪ ears)` via `skinning_weights[0..1]` | `3.20` | `0.38` | `0.45` | `0.50` | `0.70` | `1.0→0.0` at collar / `0.0` | `0` |
| **Cornea / Sclera / Iris** | `left_eye`, `right_eye` (`scleras`, `irises`, `pupils`) | `0.50` | `0.15/0.0` | `1.00` | `1.00` | `0.05` | `0.0` / `1.00` | `1, 2` |
| **Dental Enamel & Gingiva** | `upper/lower_teeth_and_gums` (`teeth` vs `gums`) | `1.5/0.4` | `0.0/0.92` | `0.90` | `1.00` | `0.15` | `0.0` / `1.00` | `3, 4` |
| **Oral Liner / Tongue** | `mouth_sock`, `tongue`, `eye_sockets` | `0.40` | `0.90` | `0.92` | `0.25` | `0.40` | `0.0–1.0` / `1.00` | `0 / 5` |
| **Orc / Uruk Scarred Brow** | Same GNM groups + Diffeo warp + thick dermal scale | `4.5–6.5` | `0.15–0.32` | `0.22` | `0.68` | `0.85` | `1.0` / `0.0–1.0` | `0..5` |
| **Cave Troll / Rhino Hide** | Diffeo GNM (Troll) or pure 3D SDF/Subdiv (Rhino) | `9.0–20.0` | `0.06` | `0.12` | `0.86` | `0.72` | `0.8` / `0.0–1.0` | `0` |
| **Ancient Oak Bark** | Pure non-GNM 3D Volumetric SDF / Spline Carrier | `22.0–35.0` | `0.00` | `0.04` | `0.94` | `0.92` | `0.0` / `0.00` | `0` |
| **Basalt / Spaceship Hull** | Pure non-GNM 3D Volumetric SDF / CAD Subdiv Carrier | `12.0–250.0` | `0.00` | `0.08` | `1.00` | `0.96` | `0.0` / `0.00` | `0 / 6+` |

### 2.5 Exact GPU Computation of the 2×2 Strain Tensor & Continuum Coupling

#### A. Zero-Extra-Buffer Exact 2×2 Strain Tensor in `normals_strain_tensor`
In `m12_5_rig.wgsl`, `normals_strain` already loops over the ordered 1-ring triangle fan `(e.x, e.y)` in `FineRing[first..end]` while reading `FineRest` and `FineBody`. We replace the scalar isotropic loop with exact **triangle-pulled-back Cauchy–Green accumulation** (0 extra buffers, ~18 extra FLOPs/edge):

1. Unpack rest position $\mathbf{X}_i$ and unit Langer tangent $\mathbf{t}_1^{\text{rest}}$ from `CarrierSemantic[i]`. Compute rest normal $\mathbf{N}_0$ (from rest 1-ring cross products in the same loop or cached in `w7`) and $\mathbf{t}_2^{\text{rest}} = \operatorname{normalize}(\mathbf{N}_0 \times \mathbf{t}_1^{\text{rest}})$.
2. For each incident triangle $(i, j, k)$ in `FineRing`:
   - Rest 2D tangent-frame edges: $\mathbf{U}_0 = (\Delta \mathbf{X}_j \cdot \mathbf{t}_1^{\text{rest}}, \Delta \mathbf{X}_j \cdot \mathbf{t}_2^{\text{rest}})$, $\mathbf{V}_0 = (\Delta \mathbf{X}_k \cdot \mathbf{t}_1^{\text{rest}}, \Delta \mathbf{X}_k \cdot \mathbf{t}_2^{\text{rest}})$, area $A_0 = \frac{1}{2}|\det[\mathbf{U}_0\;\mathbf{V}_0]|$.
   - Invert $2\times 2$ matrix $\mathbf{M}_0 = [\mathbf{U}_0\;\mathbf{V}_0]$ analytically ($\mathbf{M}_0^{-1}$ takes 4 multiplies + 1 reciprocal).
   - Posed 3D edges $\mathbf{u} = \mathbf{x}_j - \mathbf{x}_i$, $\mathbf{v} = \mathbf{x}_k - \mathbf{x}_i$ give the exact triangle first fundamental form $\mathbf{G}_{\triangle} = \begin{pmatrix} \mathbf{u}\cdot\mathbf{u} & \mathbf{u}\cdot\mathbf{v} \\ \mathbf{u}\cdot\mathbf{v} & \mathbf{v}\cdot\mathbf{v} \end{pmatrix}$.
   - Pull back to rest $(\mathbf{t}_1, \mathbf{t}_2)$ frame: $\mathbf{C}_{\triangle} = \mathbf{M}_0^{-\top} \mathbf{G}_{\triangle} \mathbf{M}_0^{-1}$, and accumulate $\mathbf{C} = (\sum A_0 \mathbf{C}_{\triangle}) / \sum A_0$.
3. Store exact symmetric Green–Lagrange strain $\mathbf{E} = \frac{1}{2}(\mathbf{C} - \mathbf{I}) = (E_{11}, E_{12}, E_{22})$ and $J_A = \sqrt{\max(\det\mathbf{C}, 10^{-6})}$ in `DynamicSurface[2*i + 1]`. (For rigid charts `rigid_chart_id != 0`, write `(0, 0, 0, 1)` directly!)

#### B. Closed-Form Coupling into `shape_sdf.wgsl` (A1) and `surface_v2.wgsl` (A3/C3)
In `pass actor` (fragment shader), unpack `SemanticSample` and reconstruct exact principal strains $(\varepsilon_1, \varepsilon_2, \mathbf{e}_2)$ in 8 scalar ops:

1. **Stress-Aligned Anisotropic Wrinkle & Fracture Tensor (Fixes Mordor & Cave Troll):**
   $$\mathbf{M}_{\text{buckle}} = a \, k_{\text{stiff}} (\mathbf{e}_x \otimes \mathbf{e}_x) + \beta_{\text{dyn}} \, \max(0, -\varepsilon_2) \, (\mathbf{e}_2^\perp \otimes \mathbf{e}_2^\perp)$$
   where $\mathbf{e}_x = (1,0)$ is the local Langer axis $\mathbf{t}_1$.
   - The dominant eigenvector $\mathbf{d}_{\text{fold}}$ drives the wavevector $\mathbf{k}_b = \mathbf{d}_{\text{fold}}^\perp / \lambda_b$ of `shape_wave(amp, cycles)` in `shape_sdf.wgsl`, with physical buckling wavelength $\lambda_b \propto d_{\text{dermis}} \, (k_{\text{stiff}})^{1/3}$ and unwrapped harmonic phase `crease_phi` replacing flat UV coordinates.
   - **Mordor fix:** Forehead, brow, nasolabial, and cheek folds now follow curved anatomical muscle arcs (`crease_phi` + $\mathbf{e}_2^\perp$) and deepen organically during snarl/roar ($\varepsilon_2 < 0$) instead of forming ruled horizontal stripes.
   - **Cave Troll / Rhino / Bark fix:** When $d_{\text{dermis}} \ge 6\text{ mm}$ and $k_{\text{stiff}} \ge 0.70$, the same anisotropic metric $\mathbf{G}_{\text{frac}} = \mathbf{I} + \gamma \mathbf{M}_{\text{buckle}}$ drives a **connected dual-scale cellular stress-fracture network** (primary plate clefts along $\mathbf{t}_1$ bridged continuously at T-junctions by perpendicular secondary cracks along $\mathbf{t}_2$), eliminating disconnected Y-shaped bird tracks with zero creature-specific branches.
   - **Contact safety invariance:** Multiply all Band 1–4 normal amplitudes by `(1.0 - s.contact_margin)` and clamp via `shape_gain(s.reach_mm, bounds.x, bounds.y)` so `0` normal-graph displacement ever intrudes on B2's certified `0.142 mm` eyelid/lip contact seals!

2. **Clamped 2-Node Hermite Micro-Buckling (`fold_ggx`):**
   - Measure excess arc length in the curved reference metric along the peak compressive axis:
     $$\text{excess} = \operatorname{clamp}\!\Big(\text{mobility}\cdot(1 - 0.65\,k_{\text{stiff}})\cdot\Big(\frac{1}{\sqrt{\max(1 + 2\varepsilon_2,\, 0.25)}} - 1\Big)_+,\; 0,\; 0.029\Big)$$
   - Evaluate `q_raw = peak_slope(excess)`. Respect C3's certified polynomial domain $q_{\max} = 0.29 \min(\alpha_x, \alpha_y)$: pass $q = \min(q_{\text{raw}}, q_{\max})$ to `fold_ggx`, and fold any residual slope variance $\frac{1}{2}(q_{\text{raw}}^2 - q^2)$ **once** into `continuum_aniso_roughness` (`stdlib/materials/continuum.wgsl`) along the buckling normal so total roughness energy is conserved without double counting!

3. **Dynamic Vascular Blanching/Flushing, Sebum Film & Micro-Cavity Apertures:**
   - **Vascular shift:** $\Delta\text{hb} = b_{\text{vasc}} \cdot \big(0.45\,(1 - J_A)_+ - 0.35\,(J_A - 1)_+\big)$ feeds directly into A3's `substrate()` hemoglobin optical depth (bunching pools blood → warm flush; stretching blanches capillaries → pallor; at `b_vasc = 0` on stone/bark/metal, identically zero).
   - **Sebum & clearcoat:** Wet clearcoat weight in `brdf()` scales smoothly with `s_sebum` (modulating corneal/tear meniscus `1.0`, wet mucosa `0.85`, T-zone `0.65`, dry cheek `0.30`, mineral `0.0`).
   - **228 B → 336 B Micro-cavity apertures:** Wrinkle port weight `openings.y` scales smoothly with `saturate(-2.5 * eps2) * (1.0 - s.contact_margin)` while pore weight `openings.x` stretches with $\sqrt{J_A}$, deepening real multi-bounce cavity darkening inside dynamically folded creases without dark-ring shading hacks.

### 2.6 Exact Boundary & Rigidity Contract (4 Domains, Zero Leakage)

| Domain | `rigid_chart_id` | `mobility` | `contact_margin` | `flags` | Motion & Geometry Law |
|---|---:|---:|---:|---|---|
| **1. Free Soft Manifold** | `0` | `1.0` | `0.0` | `0` | B2 finite diffeomorphic warp $F(x_i + d_i(\psi))$ + B1 adaptive Loop gather (`43,580` verts) + full 4-band `shape_sdf` + full dynamic strain $\mathbf{E}(u,v,\psi)$. |
| **2. Pinned Contact Margins (`450` B1 Pins + Active-Set Seals)** | `0` | `(0, 1]` | `0.5 → 1.0` | `bit 0 = 1` on `450` pins | B1 pinned stencil prevents corner rounding across eye/lip/ear boundaries; B2 packed `Drape` 64-bit residual enforces `<= 0.142 mm` seal & `0` crossings; `contact_margin → 1` smoothly zeroes geometric SDF offset while preserving band-limited normal/pore micro-shading. |
| **3. Rigid `SE(3)` Anatomical Charts** | `1..5` | `0.0` | `1.0` | `bit 1 = 1` on enamel interior (`392` gingival pins fixed) | Independent Kabsch rigid `3×4` transforms from seated neutral (`1=L_eye`, `2=R_eye`, `3=upper_arch`, `4=lower_arch`, `5=tongue` local scaled attach). Zero diffeomorphic shear, zero strain buckling (`E = 0, J_A = 1`), connected enamel fairing respects gingival pin boundary. |
| **4. Wardrobe / Collar Seam Rings & Rigid Plates** | `0` (flexing collar) or `6..63` (rigid armor plates) | `0.0` at collar pin (`Y + 0.54Z ∈ [220, 240] mm`) | `1.0` at seat arc | `bit 0 = 1` on seam ring | B4 oblique cut `Y + 0.54 Z = 216 mm` welds torso extension cleanly (`>= 95%` seat arc within `0–3 mm`, `0` skin crossings); expression field quintically attenuates to `0` across collar pin; articulated head yaw blends `1.0 → 0.33` down torso. |

---

## 3. Architectural Boundary Line: Keep GNM vs. Bypass vs. Replace Completely

```mermaid
flowchart LR
    subgraph H["Humanoid & Biped Path (GNM-Anchored)"]
        G1["KEEP GNM\n17,821 topo • 46 groups\n383 expr modes • 4 joints"] --> G2["BYPASS GNM PCA\nAmbient Diffeo Warps F\n(36+ shears, det J >= 0.39)"]
        G2 --> G3["BYPASS Raw Linear Expr\nFinite Transport F(x+d)\nSE(3) Eyes/Teeth • B2 Seal"]
        G3 --> G4["B1 Pinned Loop Carrier\n43,580 verts • 450 pins"]
    end

    subgraph W["Non-Humanoid & World Path (GNM-Free)"]
        N1["REPLACE GNM COMPLETELY\n3D Volumetric SDFs • Closed Slabs\nQuadrupeds • Trees • Basalt • Hulls"] --> N2["Native Carrier\n(Subdiv / Surface Nets / Analytic)"]
    end

    G1 -->|"Offline PDE + Expr Stress"| ABI["UNIFIED SEMANTIC BRIDGE ABI\nCarrierSemantic (48 B/vtx)\nDynamicSurface (32 B/vtx)\nZero Species Branches!"]
    G4 --> ABI
    N2 -->|"Procedural/Physical Fields"| ABI

    ABI --> S1["stdlib/continuum/shape_sdf.wgsl\n4-Band Stress-Tensor Relief"]
    ABI --> S2["stdlib/continuum/surface_v2.wgsl\nChromophores • 228B Ports • Hermite Buckling"]
    ABI --> S3["stdlib/continuum/silhouette_shell.wgsl\nSub-Pixel 0.00033 px Outlines"]
    ABI --> S4["stdlib/groom/groom_v5.wgsl\nPolar t1 Flow • 4 mm Depth Slabs"]
```

### Exact Decision Matrix

| Capability | Decision | Rationale & Quantitative Evidence |
|---|---|---|
| **Humanoid canonical topology, symmetry, UV chart, 4-joint neck/eye rig** | **KEEP GNM** | Unmatched canonical correspondence (`17,821` verts, `mirror_indices`); enables shared offline tooling, groom seats (`6,616`–`36,601` roots), and wardrobe collars across every humanoid actor. |
| **46 anatomical vertex groups → continuous physical fields** | **KEEP GNM (Compile Offline)** | Compiles once into `CarrierSemantic` (`48 B/vtx`); eliminates hardcoded shader masks and `34 MiB` `ContinuumFacePriors`. |
| **383 localized facial expression basis** | **KEEP GNM (Inputs Only)** | Rich localized muscle kinematics + source of biomechanical compression tensor $\mathbf{S}_{\text{expr}}$ — *only* consumed as material-space displacements $d_i(\psi)$ inside B2 finite transport. |
| **253-mode linear PCA identity basis** | **BYPASS (Seed Only)** | A2 proved linear PCA fails sharp bone/jaw likeness and non-humanoid morphology (`Fair −13.3%`, `Uruk −10.4%` held-out drift). Use PCA at most as a coarse initialization, then bypass with **Ambient Diffeomorphic Warps** (36+ triangular shears / LDDMM flows with exact inverse pullback `x_i = F^-1(V_i)` from portraits, scans, or diffusion targets) + **4-Band Continuum Shapes**. |
| **Raw linear expression addition ($V_{\text{id}} + \Delta V$)** | **BYPASS COMPLETELY** | Fails injectivity (`4,401` intersections in A1, `24.42 mm` blink split in B2). Replaced by B2 finite diffeomorphic transport + independent `SE(3)` globes/arches + active-set `Drape` contact seal. |
| **GNM coarse mesh (`17,821`) directly as silhouette/relief carrier** | **BYPASS COMPLETELY** | `1.75 px` silhouette error at $\lambda = 2\text{ mm}$ and only `7.4–11.7%` of triangles satisfy 5 mm Nyquist sampling (B1). Replaced by B1 **Pinned Adaptive Loop (`43,580` verts, `450` pins)** + **Silhouette Shell (`0.000328 px` p95)**. |
| **Trees, ancient bark, columnar basalt, spaceships, rhinos, quadrupeds, terrain** | **REPLACE GNM COMPLETELY** | Zero GNM dependency. Native 3D volumetric SDFs, Surface Nets, spline slabs, or rigged quadruped meshes populate the **exact same `CarrierSemantic` + `DynamicSurface` + `Recipe` ABI**. |

---

## 4. Concrete Integration Contract for Epoch 1–3 Lanes

### 4.1 VRAM & Bandwidth Budget Comparison (Per Hero, `43,580` Fine Vertices)

| Table / Resource | M12.5 Baseline (`m12_5_hero_dark_elba.loft`) | Unified Semantic Bridge ABI | Delta & Impact |
|---|---:|---:|---|
| `FineRest` / `CarrierSemantic` | `2.09 MiB` (`130,740 × vec4f`) | **`2.09 MiB`** (`130,740 × vec4u`) | `0.00 MiB` — upgrades `FineRest` in-place to carry all 46-group physical fields + Langer `t1` + `crease_phi` + `reach_mm`! |
| `ContinuumFacePriors` | `34.00 MiB` (`8,912,896 × u32`) | **`0.00 MiB`** *(optional `1.75 MiB` shared 256² `ContinuumRow` meso bank)* | **`−32.25` to `−34.00 MiB`** per hero! Major SLC/L2 cache win in `pass actor`. |
| `Normals` / `DynamicSurface` | `0.70 MiB` (`43,580 × vec4f`) | **`1.39 MiB`** (`87,160 × vec4f`) | `+0.69 MiB` — upgrades scalar strain to full 2×2 Green–Lagrange strain tensor `E(u,v,ψ)` + `J_A`. |
| `Deep` (hair deep opacity `256×256`) | `1.00 MiB` (storage buffer!) | **`0.50 MiB`** (`target DeepTex: rgba16f 256x256` in `@group(3)`) | `−0.50 MiB` AND **frees 1 storage buffer binding** in `prelight`, `actor`, and `cornea`! |
| **Total Resident Tables (Elba)** | **`100.32 MiB`** | **`~68.26 MiB`** (incl. optional meso bank) | **`−32.06 MiB` (`−32%` total memory)** |

### 4.2 Unified Pass Schedule & Storage Buffer Ceiling Audit (`<= 7` Group 1+2, `<= 8` Total w/ Live Params)

Every stage below is strictly deterministic (`det: true`), uses `0 B` workgroup shared memory, and stays strictly within `<= 7` storage buffers in `@group(1..2)` (`<= 8` total including `@group(0) @binding(2) loft_params`):

| # | Pass Name | Compute / Draw | Storage Reads (`@group(1)`) | Storage Writes (`@group(2)`) | Sampled Textures (`@group(3)`) | Storage Count (`+live`) | Carrier Scope |
|---|---|---|---|---|---|---:|---|
| 1 | `finite_transport` | Compute `279×64` | `Base`, `Delta`, `Flow`, `Drape` (4) | `Body` (1) | — | **5** (`6`) | GNM humanoids only (skipped for rigid/non-GNM) |
| 2 | `gather` | Compute `681×64` | `Body`, `Offsets`, `Weights` (3) | `FineBody` (1) | — | **4** (`5`) | Adaptive Loop carriers only |
| 3 | `normals_strain_tensor` | Compute `681×64` | `CarrierSemantic`, `FineStars`, `FineRing`, `FineBody` (4) | `DynamicA` (1) | — | **5** (`6`) | All mesh carriers (non-deforming skips to static bake) |
| 4 | `enamel_strain_fair` | Compute `681×64` | `DynamicA`, `CarrierSemantic`, `FineStars`, `FineRing` (4) | `DynamicSurface` (1) | — | **5** (`6`) | All mesh carriers (`bit 1` enamel fairing + soft `E` smooth) |
| 5 | `microcavities` | Compute `3×N_rec` | `FrameData` (1) | `Ports` (1) | — | **2** (`3`) | **ALL domains** (cached; skip if lining/weather unchanged) |
| 6 | `key_depth` | Draw | `FrameData`, `FineBody`, `Corners` (3) | — | `KeyZ` (write) | **3** (`4`) | **ALL domains** |
| 7 | `fill_rim_depth` | Draw | `FrameData`, `FineBody`, `Corners` (3) | — | `SideZ` (write) | **3** (`4`) | **ALL domains** |
| 8 | `groom_clear` | Compute `4096` | `FrameData` (1) | `Masks` (1) | — | **2** (`3`) | Groomed assets only |
| 9 | `groom_bind_bin` | Compute `N_seg` | `FrameData`, `FineBody`, `Roots`, `Knots`, `Links` (5) | `Masks`, `Segments` (2) | — | **7** (`8`) | Groomed assets only (`Roots` pre-bakes `t1_rest` + `follicle_density` offline!) |
| 10 | `groom_deep_opacity` | Compute `32×32` | `FrameData`, `Masks`, `Segments` (3) | — | `DeepTex` (write) | **3** (`4`) | Groomed assets only (writes `rgba16f` texture, freeing storage slot!) |
| 11 | `groom_prelight` | Compute `N_seg` | `FrameData`, `Links`, `Roots`, `Segments` (4) | `Lit` (1) | `DeepTex`, `KeyZ` | **5** (`6`) | Groomed assets only |
| 12 | `actor` | Draw (or Shell Draw) | `FrameData`, `Corners`, `FineBody`, `CarrierSemantic`, `DynamicSurface`, `Ports`, `MesoBank` (7) | — | `KeyZ`, `SideZ`, `DeepTex` | **7** (`8`) | **ALL domains** (exact same `shape_sdf` + `surface_v2` shader!) |
| 13 | `cornea` | Draw (`4,608` verts) | `FrameData`, `Corners`, `FineBody`, `CarrierSemantic`, `DynamicSurface` (5) | — | `KeyZ`, `SideZ`, `DeepTex`, `Z`, `AlbedoPlate` | **5** (`6`) | Ocular/clearcoat assets only |
| 14 | `groom_resolve` | Compute `view` | `FrameData`, `Segments`, `Masks`, `Lit` (4) | — | `Z` (read), `Fiber` (write) | **4** (`5`) | Groomed assets only |
| 15 | `finish` | Draw `3` verts | `FrameData` (1) | — | `Plate`, `SpecPlate`, `AlbedoPlate`, `Z`, `CorneaLayer`, `CorneaZ`, `Fiber` | **1** (`2`) | **ALL domains** |

> **Why `actor` speeds up from `9–22 ms` toward `<= 4.5 ms`:** Deleting the `34 MiB` random-access `ContinuumFacePriors` lookups and migrating `Deep` to hardware-filtered `rgba16f` texture sampling removes the primary L2/SLC thrash in `pass actor`, while pre-evaluating the 2×2 strain tensor once per vertex in `normals_strain_tensor` (`~0.18 ms`) avoids redundant per-pixel finite-difference strain gradients.

### 4.3 Epoch 1–3 Execution Roadmap & Falsification Gates

| Epoch | Lane Deliverables | Hard Mathematical & Mechanical Verification Gates |
|---|---|---|
| **Epoch 1** *(Foundation & Lookdev Rescue)* | 1. Offline Python builder `build_semantic_atlas.py` generating `CarrierSemantic` (`48 B/vtx`) from `gnm_head.npz` (46 groups + 383-mode $\mathbf{S}_{\text{expr}}$ + 2-RoSy cotangent PDE + B1 stencil gather).<br>2. Upgrade `normals_strain` → `normals_strain_tensor` (`DynamicSurface` `32 B/vtx`).<br>3. Migrate `Deep` to `DeepTex` (`rgba16f 256×256`), drop `ContinuumFacePriors` (`−34 MiB`), wire `t1_rest` + $\mathbf{E}(u,v,\psi)$ into `actor` for all 6 heroes. | - **Strain oracle:** GPU `DynamicSurface` $\mathbf{E}(u,v,\psi)$ matches `f64` analytic triangle pullback `< 1e-6` across all 24 B2 endpoints.<br>- **Bilateral symmetry:** $\|\mathbf{t}_1(\text{mirror}(i)) - \mathcal{R}_x \mathbf{t}_1(i)\| < 10^{-5}$ on symmetric neutral GNM.<br>- **Seal protection:** `max |Δh_sdf| == 0.0 mm` wherever `contact_margin == 1.0`; B2 `0.142 mm` seal & `0` crossings strictly preserved.<br>- **Hygiene:** `0` species tokens in WGSL, `wgsl-check --forbid-holes`, `check --offline --json` (`det: true`, `<= 7` group-1/2 storage buffers).<br>- **Visual + Perf:** Mordor ruled lines & Cave Troll bird tracks eliminated; live M4 `actor` median `< 6.0 ms` (uncontended). |
| **Epoch 2** *(Cross-Domain Unification & Likeness)* | 1. Promote `stdlib/continuum/semantic_abi.wgsl` alongside `shape_sdf.wgsl` and `surface_v2.wgsl` (`0 LOC` in `crates/`).<br>2. Wire non-GNM C3 domains (Ancient Bark, Columnar Basalt, Rhino Hide, Spaceship Bulkhead) + true 3D volumetric overhang SDFs directly into the **exact same `SemanticSample` + `surface_v2.wgsl` BRDF**.<br>3. Couple **Ambient Diffeomorphic Inverse Fit** (Fair/Heroine/Elba likeness resculpt from portraits/diffusion via exact `F^-1` pullback) without breaking the 46-group `CarrierSemantic` frame.<br>4. Couple Groom v5 root generator directly to `t1_rest`, `flow_polarity`, and `follicle_density` (graded hairlines + finer tips). | - **Cross-domain invariance:** Shuffling `Recipe` rows changes RGB output by `0` ULP; running the identical `surface_v2.wgsl` shader on Elba, Cave Troll, Rhino, and Bark passes A3 furnace `<= 1.0`, reciprocity `< 1e-6`, and zero branch divergence.<br>- **Diffeomorphism certificate:** Resculpted Fair/Heroine warps retain `det J >= 0.39` pre-contact and `0` B2 swept collisions.<br>- **Perf gate:** Full dressed+groomed Elba `actor <= 4.5 ms`, total frame `<= 12 ms` (`> 80 FPS`) over `3×300` uncontended M4 frames. |
| **Epoch 3** *(Live Expression Playback & Silhouette Shell)* | 1. Enable live 42-track B2 trajectory playback (`Lookup`/`Motion`/`Bones`) driving real-time `DynamicSurface` strain $\mathbf{E}(u,v,\psi)$ → live Clamped 2-Node Hermite micro-buckling (`fold_ggx`), live vascular blanching/flushing, and live micro-cavity darkening.<br>2. Activate B1 `silhouette_shell.wgsl` on non-margin `reach_mm > 0.08 mm` faces for `<= 0.001 px` sub-pixel dynamic silhouettes.<br>3. Archive full Paper #5 candidate verification suite in `tools/loft-verify/` (`0 LOC` in `crates/`). | - **Temporal stability:** Animated blink/roar/smile sweeps show monotonic strain-to-buckling response, `< 0.05%` opposed-fold drift, `0` single-frame flickering spikes, and `0` new eyelid/lip/dental/collar contacts across all `840` continuous intervals.<br>- **Visual gate:** Blinded/Opus roster score `>= 8.5/10` across all 6 heroes AND `>= 8.5/10` across the 6 non-humanoid C3 universe domains on the single unified ABI. |
