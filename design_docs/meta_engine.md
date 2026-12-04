# Why Loft Is a Meta-Engine (and Where We Almost Forgot)

> **Core thesis:** Keep the Rust compiler and generic `wgpu` runner tiny (~10k LOC in `crates/`). Put **every** renderer, material system, raytracer, denoiser, and physics kernel in plain-text, forkable `stdlib/` code.

From a user's seat, Loft should *feel* like a fast, modern, batteries-included 3D engine. Under the hood, it is strictly a **meta-engine** — closer in spirit to **PyTorch** (tiny tensor compiler + interchangeable user-space `torch.nn` architectures) than to Unreal or Unity (multi-million-line C++ monoliths where the renderer *is* the engine).

---

## 1. The Architectural Bet

In Loft, `crates/` knows about:
- Typed `.loft` syntax, `@Space` dimensional safety, Lipschitz/interval bounds,
- Lowering schedules, tables, targets, `bake_tex`, and WGSL templates to a single generic `wgpu` execution graph,
- Deterministic headless rendering, profiling, and host buffer interop.

`crates/` **never** knows what a path tracer, OpenPBR, deferred G-buffer, shadow map, obsidian fracture, or Continuum Material pyramid is.

That constraint is not academic purity — it is **compounding leverage**:
- Adding a **multi-bounce HDR SDF raytracer** (`9ac5a5a9`) took **0 LOC in `crates/`**.
- Adding **ray-cone crown bandlimiting** for a 3.16M-triangle foliage mesh (`dcdd07b1`) took **0 LOC in `crates/`**.
- Adding **Loft Continuum Materials** — a 3-plane linear-moment prebaked texture pyramid with dirty-parameter tracking and exact 2×2 f32 covariance mip reduction (`ec55fc23`) — took **0 LOC in `crates/`**.
- Any human artist or AI agent can read, diff, fork, and remix a 250-line renderer or material without recompiling a C++ engine or maintaining private engine forks.

---

## 2. Honest Contrast: Loft vs. Unity, Unreal, Substance & Blender

No tool wins everywhere. Here is the honest architectural map:

| Dimension | Unity / Unreal Engine 5 | Adobe Substance 3D | Blender (Cycles / Eevee) | Loft (Meta-Engine) |
| --- | --- | --- | --- | --- |
| **Core architecture** | Multi-million-line C++/C# engine; render pipelines (URP/HDRP/Lumen/Substrate) are built into the engine binary. | Closed binary node graph (`.sbsar`) compiled to finite output bitmaps (2K/4K). | Monolithic C/C++ app + Python API; strong offline Cycles + real-time Eevee. | ~10k-LOC Rust compiler + 1 generic `wgpu` runner; renderers & materials live as readable `.loft`/`.wgsl` in `stdlib/`. |
| **Where they decisively win today** | Massive ecosystems, WYSIWYG editors, skeletal/cinematic/networking tooling, streaming open worlds (Nanite/VT/Megascans). | Mature artist node authoring, huge curated material libraries, drop-in DCC plugins. | Best-in-class interactive sculpting/modeling UI, mature Cycles reference path tracer, huge plugin ecosystem. | **AI- & code-native iteration speed**, zero engine lock-in, exact raster↔raytracer material sharing, tiny git-diffable assets. |
| **Where they hurt** | Inventing a new transport or material primitive (e.g. SDF+mesh hybrid or linear-moment multi-scale materials) means fighting C++ internals or duct-taping 4 separate tools. | Bakes a fixed-res finite tile: pixelates at `1 mm`, repeats at `20 m`, opaque binary graph impossible to git-diff or edit cleanly in code. | Real-time shader nodes ≠ Cycles parity; procedural materials are slow live and lose infinite resolution once baked. | No giant GUI editor or 100k-asset store yet; requires discipline so `stdlib/` stays ergonomic and doesn't fracture into one-off hacks. |
| **AI agent friendliness** | Low: opaque binary scenes, sprawling C++ build graphs, clicking through inspector UIs. | Very low: closed `.sbs`/`.sbsar` graphs. | Medium: Python scripts work, but shader/compositor node plumbing is verbose and opaque. | **Native:** progressive `loft context` (~1.9k tokens), deterministic headless `loft-tools serve`, plain-text scenes/shaders/materials. |

**Positioning rule:** Talk to users about concrete outcomes (scan-quality editable materials in code, `0.2 mm → 20 m` continuity, raster + raytraced parity). Keep "meta-engine" as our **internal architectural invariant** — and let *"every renderer and material is readable, forkable 200-line code"* be the punchline.

---

## 3. Commits That Proved the Pattern (Good Examples)

Copy these patterns when building new capabilities:

- **`ec55fc23` — Continuum Materials Core (`stdlib/materials/continuum.{loft,wgsl}`, `continuum_reduce.wgsl`):**
  Built a portable 3-plane 256² linear-moment pyramid (3.33 MiB persistent), dirty-parameter classifier, exact 2×2 f32 mip reducer, triplanar Jacobian pullback, RNM blending, and GPU math verification suite with **0 LOC in `crates/`**.
- **`9ac5a5a9` — Multi-Bounce HDR Studio Raytracer (`scenes/monolith_golem/transport.wgsl`, `ray_*.wgsl`, `studio_lights.wgsl`):**
  Proved that a full 16-spp, 4-camera-tap, 2-continuation-bounce SDF raytracer with studio softbox lighting can be authored purely in `.loft` + `.wgsl` with **0 LOC in `crates/`**, immediately unlocking vitreous glass reflections and soft contact GI that 1-bounce shading could never fake.
- **`dcdd07b1` — Ray-Cone Bandlimiting (`stdlib/textures/bandlimit_lod.{loft,wgsl}` + `openpbr.wgsl`):**
  Solved crown sparkle noise on the 3.16M-triangle Leafy Golem (−15.03% HF luma noise, +12.92% macro contrast, pixel-identical close-ups, exact `BANDLIMIT_STRENGTH = 0.0` opt-out) by adding a clean reusable `stdlib/` math module instead of baking a hack into the scene or Rust runner.
- **`433f0d84` + `66d908d9` — Native Leafy Golem Port (`scenes/leafy_golem_hero/`):**
  Preserved 100% of the bespoke 3,158,667-triangle sculpture + 34,275 foliage charts inside native Loft with 2×2 SSAA and `foliage_study.wgsl` v2 — proving Loft can ingest and upgrade real hero geometry rather than simplifying it away.
- **`95f51773` — Progressive `loft context` (`crates/loft-cli/src/context.rs`):**
  Cut bare `loft context` from 81.8 KB (~20k tokens) down to 7.9 KB (991 words) with on-demand `--section` discovery — one of the rare, genuinely justified `crates/` changes because it improves CLI ergonomics for *every* user and agent without special-casing any scene or renderer.

---

## 4. Where We Fucked Up & Went Backwards (Never Repeat These)

Real institutional memory requires documenting our mistakes honestly with exact commits:

### Mistake 1 — Over-correcting into flat painted clay (`549c9492`)
- **What happened:** After the user called raw `rock_pitted_mossy` on the Monolith Golem too noisy/gravelly (`eacc04eb`), we prompted a 6-material preset pass (`549c9492`) with an overly aggressive "low albedo noise" rule.
- **Result:** Forehead contrast dropped 87%. All 6 materials looked like recolored smooth clay blobs — zero texture, zero mineral pattern.
- **Lesson:** Reducing *aliasing noise* is not reducing *physical pattern*. Always preserve structured mid/micro contrast and visually inspect 1:1 close-ups before showing a matrix.

### Mistake 2 — Thinking a better renderer hides lazy procedural noise (`9ac5a5a9` finishes 0, 1, 3)
- **What happened:** The multi-bounce HDR raytracer in `9ac5a5a9` was a huge rendering breakthrough, and Finish 2 (*Obsidian Veil*) looked strong — *but* finishes 0, 1, and 3 used textbook Voronoi cell borders, concentric sine rings, and literal 6-point `*` stars.
- **Result:** Under crisp raytraced lighting, lazy shader math looked *more* fake (regular cobwebs, bullseyes, stamped stars), not less.
- **Lesson:** **Physical cause > generic noise.** Model real fracture history (stress-guided branching cracks that arrest at older seams, advancing-front Wallner arcs, quiet mirror facets) instead of shading every Voronoi edge.

### Mistake 3 — Passing the FFT metric while failing the human eye (`granite_study` `1,800 mm`)
- **What happened:** At `1,800 mm`, `granite_study.wgsl` passed its automated spectral contrast gate (71.7%–76.3% energy in the 30–250 mm band), yet the right column of `granite_study_matrix_4x3.webp` looked terrible — round, uniform cotton-ball mottling across every face.
- **Result:** Spectral energy in a wavelength band does *not* distinguish organized geology (terminated quarry joints, quiet slab interiors, gravity runoff) from isotropic noise blobs.
- **Lesson:** Never treat an FFT energy gate as sufficient for visual quality. Pair spectral metrics with morphological checks and blind visual inspection of quiet faces, joints, and zoomed-out crops.

### Mistake 4 — Offset-only untiling on directional scans (`Bark Brown 02` at `1,800 mm`)
- **What happened:** Heitz–Neyret stochastic untiling crushed `Bark Brown 02`'s exact vertical repeat-lag autocorrelation from `0.998` down to **`0.007`** — yet at `1,800 mm` the dark branch arch and pale vertical streak still jumped out immediately as a repeating wallpaper pattern.
- **Result:** Translating a small `500 mm` tile with a high-saliency knot moves the knot without erasing it, and vertical bark fibers forbid 90° rotation.
- **Lesson:** Low autocorrelation at one lag ≠ non-repeating to human vision. Directional materials require removing/replacing salient landmarks in growth coordinates and driving macro structure from a non-repeating world/cylinder field.

### Mistake 5 — Dropping studio-calibrated bright PBR into dark-fantasy scenes (`78e640b2` fix)
- **What happened:** Swapping Heron v2 and North Shore Forest v6 onto brighter studio-calibrated PBR shaders washed out their dark-fantasy contrast — and `lantern.wgsl` tiled millimeter-scale `moss_bank` directly onto a 9-meter `MarshFloor` box, creating giant green blotches.
- **Result:** User immediately caught the wash-out and blotches (and we had to verify via `git diff` that the renderer default exposure wasn't broken — it was pure per-scene albedo/scale miscalibration).
- **Lesson:** Always respect a scene's value budget when swapping materials, never map a mm-scale texture onto a 9m box without physical-scale matching, and **never show a scene again until the post-fix render actually completes**.

### Mistake 6 — Hacking bespoke geometry instead of respecting source assets (`e5380f30` cleanup)
- **What happened:** Early golem experiments forked and approximated bespoke geometry (`golem_v2_loft`, `marsh_golem_v2`, `hairy_golem_v2`), degrading silhouette and craft until we deleted them in `e5380f30` and built the true 3.16M-tri native port (`leafy_golem_hero`) + exact Round 1 silhouette recovery (`monolith_golem`, 99.9845% IoU).
- **Lesson:** Never silently downgrade hero silhouette to work around a shading problem. Fix the material or sampling library in `stdlib/`.

### Mistake 7 — Context bloat (`loft context` before `95f51773`)
- **What happened:** Every new stdlib module appended `# context` lines until bare `loft context` ballooned to 81.8 KB (~20k tokens), breaking its own word-count test and drowning agents in irrelevant docs.
- **Lesson:** Keep default context lean (~2k tokens) with progressive section pointers (`--section pbr`, `--section textures`, etc.).

### Mistake 8 — Rewriting proven high-res craft from scratch instead of wrapping it (`ccdb013a`, `eb32572b`)
- **What happened:** When porting Granite and Bark onto the new Continuum Materials linear-moment pyramid (`ec55fc23`), we rewrote `continuum_bark.wgsl` and `continuum_granite.wgsl` completely from scratch instead of **wrapping our already-proven high-res `bark_wood_study.wgsl` (`old_growth_cedar_bark_face`) and `granite_study.wgsl` (`96 mm` mineral craft)** into the Continuum meso/micro layers.
- **Result:** The Continuum *plumbing* worked great (3.91 ms Bark bake, 8.08 ms Granite bake, zero `1,800 mm` mottling, zero repeating bark arch, invisible `0/2π` cylinder seam), *but* close-up visual craft regressed sharply behind our older forest bark and granite studies (smooth airbrushed bark / wavy cross-cracks; low-craft flat granite).
- **Lesson:** **Never rewrite a proven winning material craft from scratch when adopting new plumbing.** Wrap the proven high-res evaluator as the Continuum meso/micro layer, and ONLY replace the specific broken band (e.g., `1,800 mm` macro).

### Mistake 9 — Judging materials in flat single-bounce lighting vs. multi-bounce HDR (`ccdb013a` vs. `37964843`)
- **What happened:** Continuum Obsidian was iterated 5× inside the multi-bounce HDR studio raytracer (`transport.wgsl`) against a real reference photo, whereas Granite & Bark were evaluated in a flat single-bounce diffuse shader.
- **Result:** Obsidian jumped dramatically ahead in tactile realism while Granite & Bark looked slack and muted.
- **Lesson:** Judge hero material quality under real multi-bounce / raking HDR studio lighting with reference photographs, never flat diffuse preview rigs.

### Mistake 10 — Uncoupled material boundaries & over-styled bands (`37964843` Veil & Basalt–Obsidian)
- **What happened:** In `37964843`, per-rock seeds + 3D projection made *Tumbled / Fractured* Obsidian leap forward on the 66-stone Monolith Golem, *but* *Obsidian Veil*'s bright silver ribbons read as weird/zebra-like, and *Chiseled Basalt–Obsidian* used random floating angular splotches rather than obsidian emerging organically along basalt seams and cooling fissures.
- **Lesson:** Multi-phase rocks (basalt + obsidian, granite + quartz veins) must share **causal fissure/seam geometry** so the secondary phase emerges naturally out of fractures and joints rather than floating as disconnected camo patches.

> **Pairwise Aesthetic Training Archive:** We deliberately preserve both winning and regressed commits, `.loft`/`.wgsl` sources, and renders under `out/pairwise_continuum_*` + annotated `pair/*` git tags so every real mistake and win feeds directly into 3D pairwise aesthetic voting and reward-model training.

---

## 5. The 6-Question Meta-Engine Litmus Test

Before merging any non-trivial change, answer all six:

1. **Can this be `0 LOC` in `crates/`?** If yes, it **must** live in `stdlib/` or `scenes/`. A `crates/` addition requires proving at least two unrelated use cases need a genuinely generic primitive.
2. **Is the reusable math separated from the scene look-dev?** Put shared optics, filtering, moment pyramids, and physical-cause generators in `stdlib/`; keep scene-specific framing, lighting, and hero proportions in `scenes/`.
3. **Does it work across renderers?** A material in `stdlib/materials/` should share physical units, normals, and roughness statistics cleanly across raster, SDF, and multi-bounce raytracing.
4. **Did we check hidden GPU hot-path traps?** Watch for accidental per-pixel loops on far/unresolved hits (e.g., `openpbr_prepare`'s 128-sample `op_aniso_dfg`, `glint_ggx`'s 64-sample directional-albedo loop, or failing to advance ray cones across bounces).
5. **Can we fool our own metric?** Never ship on FFT or autocorrelation alone — always verify with 1:1 visual inspection, close-up + wide-angle crops, and moving-light / PBR AOV checks.
6. **Is the file small, readable, and forkable?** If an agent or artist cannot understand and remix a material or schedule in five minutes, refactor it until they can.
