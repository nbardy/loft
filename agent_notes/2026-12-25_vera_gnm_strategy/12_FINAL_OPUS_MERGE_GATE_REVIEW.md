# Merge gate verdict: do not merge yet

**No lane has rendered a GPU frame**, so none of this can go to main. The three proof images are CPU charts and coverage crops; none shows a lit face. Below, SHIP WITH FIXES means "may enter the integration scene once its fixes land".

I read the shaders, bakers and metrics, and counted Lane A's workload from its tables. I ran no bakes or GPU jobs (host at 8% free memory, GPU 100% busy) and edited nothing.

## 1. Verdicts

| Lane | Verdict | Evidence |
|---|---|---|
| **A: hair** | SHIP WITH FIXES | Coverage error is 0.0137 (gate 0.025). The "two-ray PASS" uses a CPU-only estimator; the shader's own quadrant product scores 0.0864 and fails. |
| **B: contact kernel** | HOLD, reject | 3.62 mm residual depth, 422 new flips, dental crossings up from 15,677 to 21,959. |
| **B: directional flesh** | Hand over the method only | 0 inversions and 15/15 on volume, but mouth opening passes only 5/15 and no case converged. |
| **C: wrinkles** | SHIP WITH FIXES | 94.9% better than Gaussian, but only against GGX panels, which Lane E doesn't use for key and fill. |
| **C: blood solver** | HOLD | Pressure comes from a scripted fixture (`pressure()`, line 20). No lane outputs real contact pressure. |
| **D: rig** | HOLD until baked | No tables exist, and every mesh result is still pending. |
| **E: face** | SHIP WITH FIXES | The energy fixes are good, but it adds two regressions the baseline doesn't have. The atlas is unbaked. |

## 2. Bugs
Paths are relative to `out/astra_frontier_sprint/`.

### P0: breaks the merged scene

1. **Tangent determinant typo:** `lane_e_p0_face_polish/gnm_face_p0.wgsl:438`
   - The last factor is `duv_dx.x`. On rotated UVs the sign can flip, turning pores into bumps.
   - **Fix:** `duv_dx.x * duv_dy.y - duv_dx.y * duv_dy.x`

2. **Iris rotates twice with gaze:** `gnm_face_p0.wgsl:810` and `:1082`
   - `a.q` is already the rest position, so the inverse eye rotation must not be applied to it. All of Lane D's poses use identity gaze, which hides this.
   - **Fix:** use `e_local = unit3(a.q - eye_c)` and keep the inverse rotation on `v` only. Lid shadows (`:870-872`, `:1084-1085`) should use `unit3(a.p - eye_c)`.

3. **Hair vanishes in front of the face:** `lane_a_hair_locks/hair_lock_engine.wgsl:100` and `:458`
   - Lane A uses reciprocal depth and Lane E uses linear. At 860 mm that is 0.663 against 0.313, so every span there is culled.
   - **Fix:** `if z >= scene::linear_depth_mm(opaque) {continue;}`. Also replace `camera()` with `scene::project_pt` (cm, yaw, pitch).

4. **Neutral human gets a mostly-orc lip drape:** `lane_d_p0_rig_fix/bake_coherent_rig.py:751` and `:790`
   - Neutral coefficients are zero, but the shader always adds the mean, and 48 of the 54 training samples are orcs. The stats hard-code 0.0 mm, and the verifier (`verify_dental_and_lashes.py:776`) never tests neutral.
   - **Fix:** set `y_mean` to zero (uncentred SVD) and add neutral and blink cases.

5. **Wrinkle hook is in the wrong place:** `gnm_face_p0.wgsl:719`
   - Adding slope to `grad_uv` passes it through `perturb_normal`, which cuts 0.339 to 0.217. It also skips Lane C's two-lobe integral.
   - **Fix:** splice at the specular block, `:1037-1047`.

6. **Required tables don't exist**
   - No lane bakes `FrameData`, `OpaqueDraw`, `CorneaDraw` or `TissueZone`. The baseline `tables/` folder is empty, and so are the sources it linked to.

7. **Too many storage buffers in the actor pass**
   - Lane E's 7, plus 4 for Lane C and 1 for Lane A, makes 12. Loft warns above 8 and has a hard error limit of 10.

### P1: wrong result

| Location | Problem | Fix |
|---|---|---|
| `gnm_face_p0.wgsl:1096`, `:1109` | Rim glint is multiplied by Fresnel twice | Pass `vec3f(1.0)` as `f0` |
| `gnm_shared_p0.wgsl:197` with `gnm_face_p0.wgsl:1046` | Rim light counted as both panel and GGX | Drop the panel's `rim_l` |
| `gnm_shared_p0.wgsl:120` | Emitter variance is 2× too wide (Lane C's is right) | Use `0.1666667` |
| `gnm_shared_p0.wgsl:181-183` | Fixed divisors put rig 1 fill 12.5% high and rig 2 rim 15% low | Delete `get_rig_lights`; use `get_rig_env` |
| `gnm_face_p0.wgsl:652` | The +0.36 lip offset cuts 52% blanching to about 30% | Multiply by filling after the offset |
| `gnm_face_p0.wgsl:637`, `:698`, `:703` | Strain redness and creases double up with Lane C | Turn them off where Lane C is active |
| `skin_wrinkle_hemo.wgsl:190-193` | Thresholds are per mm; Lane E is in cm | Multiply positions by 10 |
| `bake_wrinkle_and_hemo.py:75-77` | Baked on the old 0.52 jaw pose and template head | Read Lane D's live `Body` |
| `hair_lock_engine.wgsl:39`, `:387-389` | Lights fixed to rig 0; key is 3.20, but matching the skin needs about 5.4 | Use π × `emitter_irradiance` for key and fill; tune rim separately |
| `pack_compact_atlas.py:821-827` | By default it invents its own hair roots | Export Lane A's root UVs; pass `--groom-roots` |
| `gnm_rig_p0.wgsl:478` | "0.0000 mm overlap" holds only at vertices; Lane B's vertex-only guard still left 3.62 mm | Also test edge midpoints through `Ring` |

## 3. Integration plan
Start with **one human**. Lane A has no orc groom.

**Step 1: one baker.** Extend Lane D's to emit every table under one manifest:
- **Eyes:** copy the centres in `FrameData[4]` and `[5]` from `PoseParams[9]` and `[10]`.
- **Wrinkle phase:** store it in `OpaqueDraw.w`, which is always 0 today, matched by triangle ID. Put the fade in the fraction of `.x`.
- **Tissue data:** move `TissueZone[2].yz` into `Rest[2].zw`, which the face and rig shaders don't read.
- **Arc-length table:** append it to `FrameData`.
- **Phase atlas:** delete it. Line 183 only uses it when it already matches the interpolated phase to 0.001, so this saves 4 MiB.
- **Hair knots:** store them in root-triangle space, which removes `Head` and `pose_head`.

**Step 2: passes.** The actor drops to 7 buffers: `Body`, `Rest`, `OpaqueDraw`, `Normals`, `FrameData`, `FaceAtlas`, `Deep`.

| Passes at 1024² | Baseline p50 (contended) | Budget |
|---|---:|---:|
| Lane D rig | 0.70 ms | 0.75 |
| Face, rim and hair-key depth | 0.06 | 0.15 |
| Lane A hair, all passes | 33.1 | 3.2 |
| Lane E actor with Lane C wrinkles | 5.81 | 4.4 |
| Cornea | 0.18 | 0.2 |
| Skin scattering, hair composite, tonemap | 0.81 | 0.9 |
| **Total** | **about 40.7** | **9.6** |

- **Wrinkles:** use Lane C's `filtered_panel` for the base key, fill and rim, and keep only the studio shell from Lane E's environment. Otherwise the lights count twice.
- **Blood:** ship only the live area-strain term for now.
- **Hair cores:** draw to `HairSolid` and `HairZ`, then test spans against the nearer of face and core depth.
- **Hair composite:** at `HOOK_HAIR_LOCKS`, use `col = fine.rgb + col * (1 - fine.a)`. `fiber::over` expects a different format.

**10 ms is a target, not a result.** Lane A visits 21.0M span candidates per frame (up to 326 per tile) and 4.6M shadow texels in each of two passes. To save time:
- Light each knot once (33,856 evaluations instead of 59,456).
- Use one box filter for shadows.
- Return the rim shadow to 9 taps; Lane E raised it to 25.

**Step 3: gates, in order**
1. Lane D's bake and verifier pass, with 0.000 mm neutral drape.
2. At 20° gaze, the pupil stays within 0.5° of the cornea apex.
3. A bald head renders correctly in all three rigs, then hair, then wrinkles.
4. p95 is at most 10 ms on an exclusive GPU run. Exclusive runs are currently paused, so this can't be certified today.

**Lane B to `~/git/skyrim_max/`**
- **Send:** `directional_flesh_teacher.py`, the `geometry.py` helpers, `PROTOCOL.md` and the metrics. It already uses their `lip_flesh.npz`, so no mesh conversion is needed.
- **Don't send:** `piola_contact.wgsl`, or the solved poses as training data.
- **Use it as a repair step after their `e22.py`, not a replacement.** Theirs passes opening 12/12 on non-humans, but all 15 cases have inverted cells. Lane B fixes the inversions and loses the opening, so keep their opening constraint.
- **First experiment:** variant D turns on the muscle ring and contact together (`directional_flesh_teacher.py:368`, `:374`). Split them, because the ring may be what hurts the opening.
- **Timing:** their `17_HANDOFF.md` says no lip or orc work until one human reaches MetaHuman level. I'd file this there now and not start it.
