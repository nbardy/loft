# Synthesized AAA + Fast Optics Overhaul Plan (Helium + Neon + Astra Consensus)

**Consensus Verdict from all 3 critiques (`CRITIQUE_HELIUM_AAA_GLASS.md`, `CRITIQUE_NEON_SCENE_AND_COLUMN.md`, `CRITIQUE_ASTRA_AAA_AND_FAST.md`):**
- The `stdlib/materials/{glass,edge_optics,edge_dfg}` and `stdlib/post/light_wrap` math is verified sound (`0.059%` furnace, `9.73e-7` reciprocity, `0` leaks).
- The previous gallery underwhelmed because of **incomplete light transport (zero projected caustics on a physical table, mirror-only floor, unjittered 1-spp primary rays, zero multi-bounce diffuse GI)** and **sterile staging** (floating toys in a neon-stripe void, bare CAD boxes, bridge windscreen reflecting no recognizable cabin interior).

**Hard Guardrails:** `0 LOC` in `crates/`, `0 LOC` in `scenes/orbital_burn/`, `0` template holes (`loft wgsl-check --forbid-holes`), `0` regressions on locked Serenity scenes or legacy hashes, prebuilt `/Users/nicholasbardy/git/loft/target/lab/loft`, ALL GPU work routed through `~/.local/bin/agent-build --gpu-share` / `--gpu-burst`.

---

## 1. Reusable `stdlib/` Primitive: `stdlib/render/caustic_splat.{wgsl,loft}`

Build ONE clean, zero-hole Loft v2.1 reusable spectral photon-splatting & caustic-lookup module (`stdlib/render/caustic_splat.{wgsl,loft}`, registered in `stdlib/INDEX.md`):
- **Forward Spectral Photon Splatting (`@compute`):** Launches stratified monochromatic photon rays (`380–780 nm`, using `glass.wgsl` in `IMPORTANCE` mode with exact Snell, Fresnel, TIR, and Beer–Lambert absorption) from collimated slits or point/area sources through arbitrary analytic/SDF glass solids onto a designated local bench receiver chart (`512×128` or `512×512` high-res local patch covering the caustic footprint).
- **Signed/Unsigned Fixed-Point Atomic Bilinear Tent Deposit:** Clean overflow-safe atomic accumulation into a spectral/linear-RGB irradiance buffer, resolved via exact flux normalization (source spectral power / launches / texel area — **no double-counting** in eye tracing: reserve transmitted key-to-diffuse caustics strictly for the caustic map, keep unobstructed direct light, glossy reflection, and multi-bounce diffuse GI in the path tracer!).
- **Dual-Mode Reuse:**
  - **AAA Mode:** High-photon spectral bake (`1–2M` photons across `128–256` wavelength bands) gathered seamlessly inside a subpixel-jittered (PMJ/halton) multi-bounce spectral path tracer (`64–192+ spp`, 12 bounces, Russian roulette after 4, finite studio softboxes + black negative-fill flags, signed linear accumulation before gamut map).
  - **Fast Mode:** Uses the exact same resolved linear caustic atlas lookup (projected in bench coordinates — zero camera-motion cost!), analytical entry+exit RGB glass refraction with Fresnel + Beer + 1 internal reflection, 8–16 step 3D volumetric flame march, 2×–4× rotated subpixel edge AA, and crisp shadow + hemisphere GI bounce!

---

## 2. Four Showstopper Dual-Mode Plates (AAA Spectral Bake vs Fast Real-Time — Locked Camera, Exposure & Film)

Every plate sits on **real physical surfaces** (20 mm warm porcelain & charcoal optical checkerboard inlaid into honed dark slate, subtle matte receiver strip with fine engraved millimetre ticks, realistic studio softboxes + negative-fill black flag cutting crisp rim reflections — NO neon void, NO floating objects!).

### Plate 1 — Photograph A: Clear 60° N-SF11 Flint Prism Casting a Real Rainbow Spectrum on the Bench
- **Geometry:** Clear 40 mm equilateral 60° N-SF11 flint prism (`nd=1.7847, Vd=25.76`) mounted by dark anodized end-clamps (clear of beam!) above the honed slate + 20 mm porcelain checkerboard bench + pale matte scale strip.
- **Lighting:** Tight collimated white beam (`5600 K`, 1 mm × 12 mm slit, half-divergence `≤ 0.05°`) entering at `y = 210 mm` (`60°` incidence), casting a crisp white entrance glint + real cast shadow + a **physical ~26 mm rainbow caustic fan landing on the bench** at the exact Snell positions (`450 nm → 82.4 mm`, `532 nm → 97.1 mm`, `650 nm → 108.3 mm`, framed `≥ 100 px` wide!).
- **Look Target:** The prism body reads as **crystal-clear glass** (even in monochrome!) with razor-sharp internal reflection & bevel glint — **the rainbow belongs on the matte bench**, plus subtle colored bounce GI from the bright caustic patch onto the prism base & mount!
- **Validation Controls:** Monochromatic centroid accuracy `≤ 1 mm`, deposited flux within `1%` of accepted flux, fixed-IOR control collapses the fan cleanly to white!

### Plate 2 — Photograph B: 80 mm N-BK7 Crystal Ball in Front of a Living 3D Volumetric Flame on the Checkerboard Bench
- **Geometry:** 80 mm N-BK7 crystal glass sphere (`R = 40 mm`, `n = 1.5168`, paraxial focus `58.70 mm` from center) resting firmly on a crisp 20 mm porcelain/charcoal checkerboard junction (real contact shadow & dark meniscus rim — zero floating!).
- **Living 3D Volumetric Flame (`240 mm` behind sphere, slightly off-axis):** Real 3D advected forked hot flame sheet + blackbody temperature emission & soot absorption (adapted from `inserts/pipe-embers.wgsl` combustion physics, frozen cleanly at a dramatic licking-flame instant!), marched along BOTH direct, reflected, AND refracted rays!
- **Lighting & Caustic:** Unmistakable **upside-down inverted forked flame** magnified cleanly inside the crystal ball, crisp subtle grazing flame reflection on the front sphere surface, restrained chromatic edge fringe, warm volumetric flame GI spill across the porcelain checks, AND a **blazing focused caustic spot** from a tilted collimated studio key landing on the checkerboard at `~43 mm` from the ball's contact point!
- **Dual Mode:** Render **AAA Spectral Path-Traced** AND **Fast Real-Time** at identical camera/exposure/film so both look breathtaking!

### Plate 3 — Grounded Optical Bench: Faceted Emerald Glass + Mounted Machined Metal Tubes & Chamfered Steel Bracket
- **Geometry & Materials:** Mount the machined steel/brass/copper tubes cleanly into dark ferrule seats on the 45° chamfered steel bracket (NO floating red QA rods in the hero shot!), alongside a grounded faceted Beer–Lambert emerald glass block on the honed slate/checkerboard bench.
- **Transport:** Real contact shadows, turned part-space metal grain, grazing studio softbox wrapping across the chamfers & countersunk holes (`edge_optics` + `edge_dfg` 0.059% furnace compensation!), emerald green refractive caustic kissing the brushed steel side of the bracket, and calibrated backlit `light_wrap`!

### Plate 4 — Real *Serenity* Optics Showcase: Volumetric Quartz Feed Tube & Bridge Windscreen/Column (AAA vs Fast)
- **4A — True Volumetric Quartz Feed Tube:** Air → fused quartz → 3D volumetric combustion/sparks → fused quartz → air with genuine wall thickness, dark recessed ferrule seals, sharp broken grazing highlight on the quartz cylinder, and the fiery core actually illuminating the turned copper housing & machined ribs (fixing every flaw in the old `serenity_optics_study-b.png`!).
- **4B — *Serenity* Bridge Windscreen & Column (Fast vs AAA Multi-Bounce Cinema):** Show recognizable **interior CRT & amber gauge reflections** cleanly on the raked windscreen glass alongside cool orbital Earth + emerald airglow transmission, warm desk bounce crossing the lower corrugated steel spine ribs, and crisp 32 mm laminated gasket dust (comparing Fast mode vs true multi-bounce path-traced Cinema mode on frame 84!).

---

## 3. Unified Showcase Gallery (`/Users/nicholasbardy/git/loft/out/optics_library_aaa/index.html`)

- Lead immediately with **Photograph A (Prism Rainbow on Bench)** and **Photograph B (Crystal Ball & Inverted Flame)**!
- Interactive **AAA vs Fast** curtain slider (plus **Caustic-Only / Reflection / Transmission / Indirect** pass toggles where applicable, 2.5× loupe, quantitative verification table showing prism mm centroids, flux conservation %, and `0` regression on locked Serenity controls).
- Verify all assets load offline (`0` missing), all new WGSL/Loft pass `loft wgsl-check --forbid-holes` & `wgsl_lint.py`, and commit cleanly on `feat/stdlib-optics-glass` (`0 LOC` in `crates/` or `scenes/orbital_burn/`).
