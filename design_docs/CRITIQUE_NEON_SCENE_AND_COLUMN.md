# Brutally Honest Critique: Scene Craft, Lighting & *Serenity* Bridge Column (`@optics-api` / Neon)

**Bottom line:** The user is right. The underlying optical math in `stdlib/materials/{edge_optics,glass}.wgsl` and `stdlib/post/light_wrap.wgsl` is sound (passed every Gate 2 physical oracle on Apple M4 Metal), **but the rendered proof scenes look underwhelming because of scene craft, lighting motivation, missing caustics/GI, and an invisible tuning delta on the *Serenity* bridge column — NOT because the refractive/Fresnel math is broken.**

---

## 1. Honest Diagnosis: Fast Render Limits vs. Scene/Material/Lighting Flaws

Inspecting the actual Gate 2 PNGs (`out/optics_library/{prism_lens,serenity_optics_study,metal_edges,bridge-wide,cockpit-wide-planet,glass_pane_raster}-b.png`) and `scenes/optics_library/bridge.cjs` separates the root causes cleanly:

### A. Why `serenity_optics_study-b.png` looks fake / underwhelming (~80% scene & material craft, ~20% 1-spp raster limits)
1. **Bare procedural CAD primitives floating in space:** The left bay is three flat SDF boxes (`ser_sd_box`), eight tacked-on bolt dots, and a lone cylinder bar hanging in front of a synthetic horizon; the right bay is a floating ribbed cylinder with two flat orange bracket bars and a sine-wave lightning filament. There is no real cockpit enclosure, no architectural depth, and no grounded surfaces.
2. **Missing real shadow/GI coupling:** The glowing plasma core inside the quartz tube does not cast real occlusion or multi-bounce warm GI onto the collar ribs or copper brackets — they look self-lit rather than physically illuminated.
3. **1-spp procedural noise & harsh dust ribbon:** At 1 spp, high-frequency noise on the chrome grab bar and mullion edge creates salt-and-pepper stipple, and the 32 mm perimeter frost reads as a jagged pixelated white stripe glued next to the mullion rather than subtle laminated dust catching grazing earthshine.

### B. Why the real *Serenity* bridge column (`bridge-wide-a/b.png`, `cockpit-wide-planet-b.png`) looks "hard to tell"
1. **Almost invisible HDR delta in `bridge.cjs`:** `light_wrap_depth` ran with `outer_px: 5.0` at `1280×540` against a **dim night-side Earth limb** (scene-linear radiance only `~0.3–0.8`, nowhere near a bright sun/keycard). Combined with `gain: 0.34`, the wrap only lifted a ~2–3 px edge sliver by ~2–3% — invisible without a `diff` heatmap.
2. **1-spp forward raster limits on the corrugated column:** The real *Serenity* bridge (`inserts/surface.wgsl`) is a 1-spp forward rasterizer with manual `metalLight` strips and zero real multi-bounce GI. Its corrugated center column ribs remain crushed near black with no real earthshine bounce, no console/LAUNCH warm bounce, and no true glossy grazing reflection of the planet limb.
3. **`edge_filter_footprint` only nudged already-rough steel:** Folding `dpdx/dpdy` into `a.rough` (~0.35–0.55) on a wide shot stabilizes temporal shimmer but produces almost zero visible beauty upgrade in a still frame.

### C. Why `prism_lens-b.png`, `metal_edges-b.png`, and `glass_pane_raster-b.png` don't look AAA
- **`prism_lens-b.png` (the "flat neon sticker" problem):** Three crystal objects hover in a sterile blue-gray Tron void over a pitch-black mirror plane. Flooding the prism with a broad bright background bar turns the entire body into an opaque-looking neon rainbow stripe, while **zero refractive caustics** land on a physical bench below — so the objects look pasted onto the frame instead of bending real light in a room.
- **`metal_edges-b.png` & `glass_pane_raster-b.png`:** Technically clean (zero crimson/magenta leaks, stable 4.5 mm tube highlights), **but** they look like floating 2D calibration diagrams — no grounded tabletop, no contact shadows, no negative-fill studio lighting, no inter-reflections between tubes/crystals.

---

## 2. The 4 AAA + Fast Showcase Plates (0 LOC in `crates/`, Built for Jaw-Drop Inspection)

Every plate uses a **real grounded physical optical bench** (honed dark slate + oiled walnut + matte porcelain/graphite calibration checkerboard with micro-roughness & contact shadows), **studio negative-fill lighting** (so clear glass silhouettes pop with crisp dark internal edges instead of milky grey), and **explicit Fast vs. AAA Baked pairs**:

### Plate 1 — Crystal Glass Sphere + Bi-Convex Lens in Front of a Living Flickering Flame
- **Composition:** Clear crown glass sphere (`nd=1.5168, V_d=64.17`) + SCHOTT N-BK7 bi-convex lens resting on a physical matte porcelain/slate checkerboard bench in front of a **living volumetric blackbody flame + glowing coal/ember bed** (reusing Loft's volumetric turbulent fire pattern).
- **Visual payoff:** Razor-sharp **inverted refracted flame** inside the crystal sphere, delicate chromatic dispersion ONLY at high-contrast flame/checkerboard rims, crisp dual reflections (warm flame + cool overhead studio softbox framed by dark negative-fill cards), and **focused warm firelight caustics pooled across the checkerboard tiles**.
- **Fast mode (<0.2 s):** 4× rotated-grid AA dual-interface analytic trace + volumetric flame march + analytical/projected caustic map onto the bench + `edge_optics` Fresnel/AA + `light_wrap_linear`.
- **AAA Baked mode (<90 s on M4):** Multi-bounce spectral path tracing (`sample_glass_bsdf` + `glass_hero_wavelength_nm` + `glass_spectral_weight_ee`) + forward light-traced / photon-splatted dispersive caustic lightmap onto the bench + multi-bounce GI + À-Trous denoise + OpenDRT/Vision3 print.

### Plate 2 — 60° N-SF11 Flint Prism + Collimated Beam Casting a Physical Rainbow Caustic
- **Composition:** Dark negative-fill optical bench with a **60° N-SF11 flint prism (`nd=1.7847, V_d=25.76`)** with micro-beveled edges, struck on one face by a **tight collimated warm studio slit beam** (with subtle volumetric dust shaft showing the incoming white ray).
- **Visual payoff:** The **prism body stays crystal-clear and colorless** (killing the neon-sticker look!) with sharp internal TIR & beveled edge glints, while a **physical rainbow caustic spectrum** exits the far face and fans cleanly across the matte checkerboard/slate bench from red ($n_C = 1.776$) to violet ($n_F = 1.806$), casting real bounced spectral GI onto a matte white calibration card beside it.
- **Fast mode:** 4× AA prism trace + analytic Snell-projected spectral caustic fan on the bench + volumetric beam shaft.
- **AAA Baked mode:** Forward spectral photon/light-trace caustic pass (64–256 wavelengths splatted onto bench texture) + full multi-bounce spectral PT + GI bounce from the rainbow caustic onto surrounding surfaces.

### Plate 3 — Faceted Emerald Crystal + Machined Metal Tubes & Chamfered Block on the Bench
- **Composition:** Grounds the **faceted Beer-Lambert emerald block** alongside the **4.5–36 mm machined steel/brass/copper tubes** and **45° chamfered precision bracket** (with subtle brushed micro-relief and recessed crevices) on the **same slate/checkerboard bench**, backlit by a warm-cool HDR studio rim card.
- **Visual payoff:** Real contact shadows, green emerald caustics & refracted bounce light kissing the adjacent brushed steel chamfer, crisp zero-shimmer highlights down to 4.5 mm tube radii (`edge_ray_cone_footprint` + `edge_gulbrandsen_nk_rgb` + `edge_ggx_kulla_conty_dfg`), and unmistakable backlit `light_wrap_linear` strictly on dark metal rims (zero bench washout).
- **Fast vs. AAA:** Fast 4× AA raymarch/raster (`edge_optics` + projected caustic + `light_wrap_linear`) directly compared against AAA multi-bounce PT (`edge_ggx_kulla_conty_dfg` + `sample_glass_bsdf` + true tube-to-crystal inter-reflections).

### Plate 4 — Real *Serenity* Bridge Column & Windscreen: Fast Raster vs. AAA Path-Traced Cinema
- **Retire** the fake CAD-box `serenity_optics_study` mock from hero comparison; shoot the **real *Serenity* bridge mesh** (`cockpit-wide-planet` + dedicated **1:1 tight hero crop of the corrugated center column, 32 mm laminated windscreen gasket, and chrome grab bar**).
- **3-way honest comparison:**
  1. **Fast Raster Baseline (v4 `inserts`):** 1-spp raster, crushed black column corrugations, flat glass.
  2. **Fast Raster + Upstream `stdlib` Optics (calibrated!):** `edge_optics` fragment AA + grazing conductor Fresnel on column/grab bars, `glass_incoherent_slab` + `glass_laminate_edge` 32 mm dust catching real grazing earthshine, and properly scaled orbital limb HDR + `light_wrap_depth` (`inner_px: 3.0, outer_px: 10.0`, calibrated threshold) so backlit earthshine visibly wraps the dark column silhouette without touching stars.
  3. **AAA Path-Traced Cinema (`cinema_pathtrace` + upstream `edge_optics` + `glass` + `light_wrap`):** True multi-bounce GI carrying orbital blue earthshine + warm amber LAUNCH/console bounce deep into the corrugated column ribs, physically accurate grazing chrome/windscreen reflections, soft contact shadows around Wash's dinosaurs & sill, and Vision3 halation + `light_wrap_linear`.

---

## 3. Clear Split for the User: What Fast Gives vs. What AAA Baking Gives

| Capability | Fast Mode (<16 ms / <0.2 s) | AAA Baked Cinema (<2 min on M4) |
| --- | --- | --- |
| Specular AA & zero-shimmer metal tubes | Full (`edge_spec_aa_frag` / `edge_ray_cone_footprint`) | Full + true multi-bounce glossy reflections |
| Backlit silhouette `light_wrap` & gasket dust | Full (`light_wrap_depth/linear`, `glass_laminate_edge`) | Full + physical multi-bounce GI fill |
| Crystal lens / sphere inverted flame refraction | Clean dual-interface trace + projected caustic map | Exact 8–12 bounce spectral PT + real TIR sparkles |
| Prism rainbow caustic & colored shadows on bench | Analytic projected spectral caustic approximation | Exact forward light-traced / photon-splatted spectral caustics + GI bounce |
| *Serenity* bridge corrugated column lighting | Crisp AA + calibrated earthshine edge wrap | Deep multi-bounce earthshine + warm console GI inside every rib |
