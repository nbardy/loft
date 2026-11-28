# Loft v0.3 → v1.0 System Design: APIs, Common Libraries, System Software & 120–240 FPS Algorithms

> **North Star:** A **~10k–15k LOC** verified Rust core (`crates/`) + an **uncapped, forkable `stdlib/`** that delivers **Rust-level compile-time safety** (`@Space`, interval/Lipschitz proofs, disjoint `writes`, `det_*`, compiler-owned bindings/barriers) and **120–240 FPS (4.16–8.33 ms/frame on Apple M4)** across both **procedural SDFs / hybrid sculpts** and **5M+ triangle PBR mesh worlds** — with **zero** domain hardcoding in `crates/`.

---

## 1. API Design

Loft exposes four orthogonal, domain-free API boundaries. Vehicles, racetracks, characters, and foliage species live strictly above these layers.

### 1.1 Loft Language & Authoring API (`.loft`)
- **Unified `shape(q, n)`** (`v0.3`, shipped): Single flat CSG block (`union`, `smooth_union(k)`, `intersect`, `subtract`) with `sdf_expr with bsdf_expr` leaves → compiler auto-splits into distance-only `trace` (zero shading cost while marching) + single-pass `material` (exact smooth-min blending) + auto-derived interval/Lipschitz bounds.
- **Record spread `..expr` & homogeneous struct `build for`** (`v0.3`, shipped): Eliminates unrolled `emit` tables and 16-argument forwarding (**−23% to −30%** tokens).
- **Direct shader entry attributes** (`v0.4+`): `@compute(x, y, z)`, `@vertex`, `@fragment` on typed `.loft` functions taking `Table<T>`, `Image2D<Fmt>`, `Depth2D`, `Sampler`, and `Tlas`, lowered directly to `naga::EntryPoint` with zero `.wgsl` templates.
- **Declarative render graphs (`target` + `table` + `pass`):** Generic pass scheduling with `dispatch`, `draw`, and `draw_indirect`, plus declarative asset loading (`gltf("...")`) and procedural baking (`bake_mesh`, `bake_impostor`).

### 1.2 Generic Rust Host & Embedding API (`loft-gltf` + `loft-runner`)
- **`loft-gltf::pbr_pack` (`PbrScenePack`, zero `wgpu` dependency — shipped):**
  - Packs `1..N` arbitrary `PbrScene`s into GPU-ready storage rows (`PackedVertex` 48 B, `PackedCorner` 8 B, `PackedDraw` 192 B, mipmapped `albedo_texels` 4 B) matching `stdlib/engines/raster_pbr.loft`.
  - Generic per-frame animation: `begin_frame()` (`model -> prev_model` for unjittered TAA velocity), `set_scene_transform(scene_idx, mat4)`, `set_node_transform(scene_idx, node_name, mat4)`, and host-supplied `set_material_flags(predicate)` with zero hardcoded domain names.
  - Next extension (`InstancedMeshPack`): separate `M` mesh prototypes (LOD0/LOD1/LOD2 ranges + local bounding spheres + Triangle BLAS inputs) from `N` `InstanceRow`s so 10,000 trees or 50 cars share one geometry buffer and one BLAS per prototype.
- **`loft-runner` (`Runner`, ONE generic `wgpu` executor):**
  - `Runner::attach(device, queue, host_caps)` + `load_bundle` / `load_with_modules` (zero-WGSL `ShaderTarget::NagaIr`).
  - `bind_external_buffer`, `bind_external_texture`, `bind_external_tlas`, `update_external_tlas`, `upsert_rows`, `encode_into`.
- **Unified CLI (`loft-cli`):** `loft check`, `loft still <scene.loft|asset.glb>`, `loft clip --trace`, `loft bench` (warmed GPU timestamp + wall p50/p95/FPS), and `loft play` (`winit` 2–3 frames-in-flight swapchain + sub-100 ms hot reload). Domain tools (like `tools/loft-vir`) shrink to ~120-line thin consumers.

---

## 2. Common Libraries (`stdlib/`, Uncapped & Forkable)

| Directory | Responsibility |
|---|---|
| `stdlib/engines/` | Turnkey schedules: `raster_pbr.loft`, `realtime.loft`, `woodblock.loft`, `reference.loft`, `spectral_caustic.loft`. |
| `stdlib/render/` | Modular passes: `pbr_types`, `pbr_gbuffer` (with `AlphaMode::Mask` + procedural micro-detail), `pbr_shadow_csm`, `pbr_rt_reflect` (half-res hardware RT + bilateral denoise), `pbr_glass_forward`, `pbr_taa_tonemap`. |
| `stdlib/cull/` | GPU-driven culling: 6-plane frustum + Hi-Z occlusion + screen-space LOD picker + subgroup `draw_indexed_indirect` compaction. |
| `stdlib/materials/` | Composable BSDF lobes (`ggx`, `coat`, `lambert`, `sheen`, `sss`, `emit_lobe`), clearcoat/Fresnel glass/wet-surface detail, two-sided foliage translucency. |
| `stdlib/lighting/` | `sun_sky`, 2–3 cascade CSM + 16-tap rotated Vogel PCF, split-sum IBL + sky/treeline environment. |
| `stdlib/geometry/` | Analytic shapes, **Surface Nets** SDF→mesh baker (`mesh_bake.loft`), **8×8 octahedral impostor** baker & runtime shader (`impostor.loft`). |
| `stdlib/foliage/` | Procedural branching trunks/limbs + clustered alpha-cutout leaf cards baked into LOD0/LOD1 + LOD2 impostor for GPU instancing (e.g. at real LiDAR canopy coordinates). |
| `stdlib/sculpt/` | Sparse `8³` brick `SculptField` volumes, 1-pass `||∇δ||` Lipschitz certifier compute kernel, live GPU sculpt/paint brushes. |
| `stdlib/sdf/`, `motion/`, `physics/`, `math/`, `noise/` | Signed distance primitives, deterministic `det_*` integrators, quaternions, noise, color transforms. |

---

## 3. System Software Architecture

### 3.1 Target Core Footprint (28,486 → ~12k–15k `scc` LOC)
1. **Frontend (`loft-parse`, `loft-check`, `loft-builtins`):** ~5.2k LOC.
2. **Stage-0 & Proofs (`loft-eval`):** ~3.2k LOC (zero weakening of `@Space`, Lipschitz, `E211`, AD, `E504`).
3. **Direct-to-Naga Emitter (`loft-emit::naga_ir`):** ~1.1k LOC — delete legacy `emit.rs` + `.wgsl` templates (**−2.4k LOC**).
4. **Generic Pass Graph & ABI (`loft-passes`, `loft-ir`, `loft-abi`, `loft-format`):** ~2.2k LOC — port stock engines to M2 `target`/`pass` and delete legacy baked lowerers (**−2.5k–4k LOC**).
5. **Single Generic Runtime (`loft-runner` folding `loft-std` + `loft-native`):** ~2.2k LOC.
6. **CLI + Optional Extras (`loft-cli`, `extras/loft-gltf`):** ~1.2k core LOC.

### 3.2 Runtime Execution Guarantees
- **Zero-Text Shader Loading:** `loft-emit::naga_ir` → single `naga::valid::Validator` pass (exact `.loft` spans via `SpanTable`) → `wgpu::ShaderSource::Naga(Cow::Owned(module))` (already live on Metal/Vulkan).
- **Transient Target Aliasing:** Interval-graph aliasing of non-overlapping transient render targets to minimize unified-memory bandwidth.
- **2–3 Frames in Flight (Interactive `loft play`):** Never `device.poll(Wait)` in the frame loop; ring-buffered `StagingBelt` uploads + asynchronous frame `N - 2` timestamp readback; static buffers uploaded once, dynamic instance transforms uploaded per frame (~1 KB/frame).
- **Sub-100 ms Hot Reload:** Compare `Storage::compatible_state` table layout hashes to swap shaders/pipelines live while preserving camera, motion state, external `.glb` buffers, and `SculptField` bricks.

---

## 4. Core Algorithms & 120–240 FPS Budget (Apple M4)

Target `1920×1080` GPU time: **~3.85 ms (240+ FPS)** / **~6.60 ms (150 FPS with headroom)**:

1. **Two-Phase GPU Frustum + Hi-Z Occlusion Culling & LOD Compaction (~0.15–0.25 ms):**
   - `@workgroup_size(64)` compute pass tests transformed bounding spheres against 6 frustum planes + previous-frame Hi-Z pyramid, selects `LOD0` (`>= 48 px`), `LOD1` (`12–48 px`), or `LOD2` impostor (`< 12 px`), and compacts visible instance IDs via subgroup ballot / atomic increment into `DrawIndexedIndirectArgs`.
2. **Surface Nets `bake_mesh` + 8×8 Octahedral Impostors (Load-Time):**
   - Evaluates any Loft SDF `kind` on an `N³` grid, places Newton-projected dual vertices in sign-changing cells, emits quads + AD normals → builds shared `TriangleBlas`.
   - Bakes 64 hemisphere angles of complex trees/props into `(albedo_alpha, normal_depth)` atlases so 5,000 distant trees cost 10,000 triangles (< 0.2 ms).
3. **Texel-Snapped 2-Cascade CSM + 16-Tap Rotated Vogel PCF (~0.45–0.80 ms):**
   - Near dynamic cascade (`1024²–2048²`, 16–20 m half-extent, snapped to light-space texels) every frame; far static cascade (`1024²`, 140 m) cached/amortized. 16-tap interleaved-gradient-rotated Vogel spiral PCF with smooth cascade blend.
4. **Half-Res Hardware Ray-Query Reflections + Bilateral Denoise (~1.0–1.8 ms):**
   - Static chunks build `TriangleBlas` once; dynamic objects update only 3×4 TLAS transforms (< 0.05 ms).
   - Half-res (`W/2 × H/2`) early-outs matte pixels (`roughness > 0.55 && clearcoat < 0.05`), traces 1 importance-sampled GGX ray via `rayQueryProceed`, shades hit directly from `PbrAlbedoTexels` + direct sun/sky, then runs unjittered temporal accumulation + 3×3 edge-preserving bilateral filter before upsampling into `fs_resolve` & `fs_glass`.
5. **Unified `shape(q, n)` + Lipschitz-Certified `SculptField`:**
   - Dual-pass SDF codegen (`trace` distance-only + single-pass blended `material`) with exact smooth-min Lipschitz bounds; dirty `8³` sculpt bricks recompute `L_brick = max ||∇δ||` in 1 compute pass to guarantee sphere-trace soundness.
