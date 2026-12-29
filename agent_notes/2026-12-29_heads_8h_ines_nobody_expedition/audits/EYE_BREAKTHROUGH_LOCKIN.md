# Permanent Lock-In: Eye Photorealism Breakthrough (`4/10 → 8.5/10`) & Skin Root-Cause Diagnosis

**Date:** 2026-12-29  
**Anchor Commits (in `heads-8h`):** `55c33dd1` (`p1_ref_match_1`) → `c1b9cf17` (`p1_ref_match_boost`)  
**Visual Evidence:**
- Before (`p1_rtx_w1_live`): `out/expedition_8h_heads/spurts/p1_rtx_w1_live/s0_eye.png` (zero catchlights, dead grey sclera, square freckles)
- Mid (`p1_ref_match_1`): `out/expedition_8h_heads/spurts/p1_ref_match_1/s0_eye.png` (3D lashes/brows/waterline live, but zero corneal catchlight + pitch-black upper iris)
- **Breakthrough (`p1_ref_match_boost`):** `out/expedition_8h_heads/spurts/p1_ref_match_boost/s0_eye.png` & `s0_hairline.png` (crisp rectangular LTC softbox catchlights in BOTH eyes, alive full iris crypts, warm socket-shaded sclera, natural caruncle & lower wet waterline!)

---

## 1. The 5 Non-Negotiable Eye Invariants (NEVER REVERT!)

Every future edit to `stdlib/character/wet_eye_optics.wgsl`, `scenes/head_hero_v2/pass_head.wgsl`, or `scenes/head_hero_v2/bake_bare_clay_5archetypes.py` **MUST preserve all 5 of these breakthroughs**:

1. **Brow-Clearing Key/Fill Softbox Elevations (`pass_head.wgsl`):**
   - **Why catchlights died before:** At key elevation `43°`, the supraorbital brow ridge intercepted the reflected corneal ray `7.4 mm` from the cornea (past the upper lid), completely extinguishing the key catchlight!
   - **Locked rule:** Keep key softbox elevation at **`18°–25°`** (`azimuth -34°..-38°`) and fill at **`14°–17°`** (`azimuth 48°..54°`) so the reflected studio softboxes clear the brow ridge cleanly into BOTH corneas.
2. **True Nested Rectangular Softbox Catchlight (`wet_eye_optics.wgsl` `weye_softbox`):**
   - Use exact rectangle distance `let d = max(uv.x, uv.y);` (NOT `p=2.4` superellipse) with Nobody's nested 55% bright core:
     ```wgsl
     let core_hot = 1.0 + 1.50 * (1.0 - smoothstep(0.45, 0.72, d));
     return weye_incident(lamp) * (smoothstep(0.0, 0.25, z) * (0.9 * core * core_hot + 0.1 * halo) / projected);
     ```
3. **Decoupled Opposite Bounce Card (`pass_head.wgsl` `hh2_eye_fill`):**
   - Mirror an opposite bounce card `(42°, 14°)`, `vis = 1.0`, `span = vec2f(0.15, 0.11)`, `irradiance = LTC_PI * max(fill.facing, vec3f(0.34))` independently of `KeyZ` depth shadows so the shadow-side eye NEVER goes dead.
4. **Eyelid-Transmitted Iris Light Floor + Warm Socket Scleral AO (`wet_eye_optics.wgsl` `weye_shade_eye_with_rim`):**
   - **Killed pitch-black upper iris:** Even when the upper lid flags the direct chief ray, scattered eyelid light survives:
     * Iris key entry floor `max(weye_entry_light(...), vec3f(0.32, 0.28, 0.25))`
     * Iris fill entry floor `max(f, vec3f(0.30, 0.27, 0.24))`
     * Warm internal bounce `vec3f(0.24, 0.19, 0.15) * (0.35 * ik + 0.65 * ib + sky)`
   - **Killed flat paper-cutout sclera:** Apply anatomical lid-margin + canthus AO with warm-red scatter tint (`upper = mix(0.42, 1.0, smoothstep(0.0, 3.2, lids.y - p.y))`, `lower = mix(0.76, 1.0, smoothstep(0.0, 1.4, p.y - lids.x))`, `corner = mix(0.68, 1.0, smoothstep(0.0, 2.5, side))`, `ao = vec3f(mix(0.54, 1.0, upper), upper, 0.96 * upper) * lower * corner`).
5. **Subject- & Expression-Fitted 3D Lid Curves (`SceneOpticalBuf[3]`) + Restrained Wet Meshes:**
   - Bake exact per-subject/per-expression lid curves (`lid_curves` in `bake_bare_clay_5archetypes.py`) into `SceneOpticalBuf` section 3 so lid contact matches GNM v4.0 (`R_globe = 14.600 mm`, `R_cornea = 7.242 mm`, `cap_z = 8.980 mm`, `limbus = 5.256 mm`).
   - Keep 3D wet meshes delicate & photographic (not thick plastic rings): tear film `0.20` (`0.55` upper), meniscus alpha `0.012`, caruncle lift `0.58 * dome + 0.26 * plica` with feathered border fade, waterline alpha `0.62 * smoothstep(0, 0.08, uv.y) * (1 - skin)`.

---

## 2. Why Skin Still Looked Bad in `p1_ref_match_1` / `s0_eye.png` (NOT a Cheap Placeholder Pass!)

`scenes/head_hero_v2/` was **NOT** using a cheap skin pass (`head_pass` ran the full 51-pass skin + 4-band UV Burley + 512² UV GI pipeline at `2.7–3.3 ms` on RTX 4080/5080). Three concrete engineering bugs caused the poor skin look:

1. **Square Blocky Freckles in `p1_ref_match_1` (`55c33dd1`, FIXED in `c1b9cf17`):**
   - `pass_bake.wgsl:31` used `smoothstep(.78,.94,grain3(p*292.0))` (Cartesian value noise on a `1024²` atlas reading nearest `512²` `RestMask`), stamping literal square/rectangular blocks onto the face.
   - `c1b9cf17` fixed this with sub-texel reconstructed `hh2_rest_mask` + 3D jittered circular Gaussian `hh2_voronoi_speckle` (`exp(-d2)`).
2. **`f16` Moment Overflow + Coarse `1024×1024` Whole-Head Baked Relief Atlas:**
   - Squared nose-pore gradients overflowed `rgba16float` (`> 65,504`, flattening specular micro-roughness until `c1b9cf17` added `HH2_MOMENT_SCALE = 64.0`).
   - Even after fixing square freckles, `Tier2Albedo`/`Tier2Relief` is only **`1024×1024` across the entire head+neck+ears (`~0.50–0.55 mm/texel`)**, which is **2–3× too coarse** to resolve true `0.15–0.30 mm` human skin pores and dermal diamond-reticulation micro-lines at macro (`0.085 mm/px`) or tight portrait scale!
   - **Next Skin Upgrade Target:** Evaluate **per-fragment procedural 3D/tangent dermal pores + cellular diamond-reticulation micro-lines (`0.18–0.45 mm`) + narrow-lobe `PEGIM=1.6` micro-specular breakup** directly in `pass_head.wgsl` (using `rest_mm` + `aniso_footprint.wgsl` analytic LOD) instead of relying solely on the `1024²` baked atlas, AND keep `sqrt(A)`-split Burley from blurring micro-pores!
3. **Lip Border & Underlying Scalp/Beard UV Paint Stain:**
   - Sharp lip border mask + heavy dark painted beard/scalp UV stain (`dg_anatomical_roots`) read like flat matte paint when viewed up close; feather both smoothly once 3D Dual-Groom strands/coils are restored.
