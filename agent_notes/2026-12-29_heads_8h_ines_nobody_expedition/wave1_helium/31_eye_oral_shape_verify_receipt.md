# 31 — Wet-Eye, Oral Aperture & Continuum Shape CPU Math Verification Receipt

**Author:** Helium-H31 (Wet-Eye, Oral Aperture & Continuum Shape CPU Math Verifier)  
**Expedition:** 8-Hour Human Heads Expedition (`wave1_helium`)  
**Verifier Script:** [verify_eye_oral_shape.py](file:///Users/nicholasbardy/git/loft/out/expedition_8h_heads/verify_eye_oral_shape.py) (pure Python 3.14 stdlib, `0` external deps, `0` GPU runs)  
**Repo Impact:** **`0 LOC`** in `crates/`, `stdlib/`, `scenes/`. Only `out/expedition_8h_heads/verify_eye_oral_shape.py` and this receipt created.  
**Result:** **`91/91` checks PASSED (`0` failed) in `40.9 ms`.**

> [!IMPORTANT]
> **Three Real WGSL Port Bugs / Edge Cases Caught Before GPU Integration:**
> 1. **`08_ines_optics_oral_ear_spec.md` §2.2 (`ines_iris_hit_mm`):** Spec pseudocode passes `want_exit = true` and flips `-h2.normal` on the posterior cornea sphere `c_post = (0, 0, 7.68), R = 7.05`. For a `+Z` camera looking along `-Z`, the posterior cornea dome sits on the **front (`+Z`) cap** at `z = 14.73 mm` (`0.54 mm` stroma behind `15.27 mm` anterior apex); `want_exit = true` jumps to the rear cap (`z = 0.63 mm`, behind the iris) and returns `hit = false` (`0%` iris visibility!). **Downstream WGSL MUST use `want_exit = false` with `+h2.normal`**, plus a limbal clamp (`if p2.z <= z_iris(r) { return p2; }`) for rays at `x >= 5.0 mm` where the posterior dome dips past the curved iris edge (`4` outer-limbus rays at `x = 5.2 mm` clamped cleanly, `0` actual TIR).
> 2. **`08_ines_optics_oral_ear_spec.md` §3.2 (`oral_ray_band_vis`):** When lips are tightly closed (`band.x == band.y`), `vis_hi * vis_lo = 0.5 * 0.5 = 0.25` at the midline, leaking **`fill_vis = 0.1930`** (`19.3%`) straight through shut lips (`key_vis = 0.0002` only hid it due to key elevation). **1-line WGSL fix:** multiply by `open_gate = smoothstep(0.0, 0.35, band.x - band.y)` → seals closed lips to exact **`0.0000` / `0.0000`**.
> 3. **`16_archetype_lip_gender_expr_safety.md` §1.2 (Marta Fitz III upper hue):** Exact reproduction yields **`h = 35.54°`** (`#ba877d`, exact byte match to §1.2) vs `35.1°` cited in §1.2 table (`+0.44°`, still below the `<= 36.0°` anti-orange gate). Over a 100-pt continuous `brown ∈ [0.06, 0.55]` sweep (`blood = 0.40, age = 0.30`), `min ΔE = 6.99` and `max h° = 35.46°` (`0` NaN/Inf, `0` orange lips).

---

## 1. Pillar 1 — Chromatic RGB Snell Refraction, `1.74 mm` Lid Flagging & Shadow-Side Catchlight

- **Chromatic Double-Snell (`IOR = (1.372, 1.376, 1.384)` → aqueous `1.336`, `c_ant = (0,0,7.27), R = 8.0`, `c_post = (0,0,7.68), R = 7.05`, iris `z = 12.58 + 0.0195·r²`):**
  - On-axis apex exact: `z = 12.580 mm`, `0` dispersion.
  - Across `angle ∈ {0°, 15°, 30°, 45°} × x ∈ {0.5, 1.5, 2.5, 3.5, 4.5, 5.2 mm}`: **`NaN = 0`**, **`TIR = 0`**, `limbal_clamps = 4` (at `x = 5.2 mm`), max direction unit error `3.33e-16`.
  - On-axis radial monotonicity verified (`r_B < r_G < r_R`), corneal magnification `[1.032×, 1.092×]`, max lateral RGB dispersion `2.94 µm`:
    - `x = 1.5 mm`: `r(R/G/B) = (1.3790 / 1.3789 / 1.3787) mm`, `Δ(R−B) = 0.28 µm`, `mag = 1.088×`
    - `x = 3.5 mm`: `r(R/G/B) = (3.2958 / 3.2954 / 3.2946) mm`, `Δ(R−B) = 1.27 µm`, `mag = 1.062×`
    - `x = 4.5 mm`: `r(R/G/B) = (4.3382 / 4.3373 / 4.3356) mm`, `Δ(R−B) = 2.55 µm`, `mag = 1.038×`
- **`1.74 mm` Upper-Lid Flagging, Lash Mask, `lidContact` & Blink Sweep:**
  - Monotonic `flag_vis`: `[1.0, 1.0, 1.0, 1.0, 0.483, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0]` across `upper_lid_y ∈ [7.0 .. -2.5] mm` (`hit_y = 1.8 mm`, `r_y = 0.35`).
  - Lash attenuation exact bounds `[0.22, 1.00]`; `lidContact` `+0.14 mm` clearance, push clamped `<= 0.86 mm`, `r² >= 42.0 mm²` untouched; forward-blink quadratic-Z peaks at `1.0 × bulge_z` at `w = 0.5` and `0.0` at `w ∈ {0, 1}`.
- **Decoupled Shadow-Side Fill Catchlight (`key_vis = 0.0`, `fill_vis = 1.0`):**
  - Opposite-side strip return (`0.61 × 0.175`, studio `strip_rad = 0.54 × 2.2` → linear `1.1880`) clears **`>= 3.0×`** across **all 5 Wave-2 archetypes** both vs shadow-lit iris (`E_shadow/π = 0.25`, `+25%` caustic) and even vs raw unshaded iris albedo:

| Archetype | Iris Albedo Luma | Raw Catchlight Ratio | Shadow-Lit Catchlight Ratio |
|---|---:|---:|---:|
| `s0 Fair Elder 58M` | `0.194` | **`6.13×`** | **`19.61×`** |
| `s1 Dark Male 46M` | `0.063` | **`18.94×`** | **`60.60×`** |
| `s2 Silvan Elf 28F` | `0.220` | **`5.40×`** | **`17.29×`** |
| `s3 Scarred Orc 45M` | `0.246` | **`4.84×`** | **`15.48×`** |
| `s4 Elder Fem 74F` | `0.214` | **`5.56×`** | **`17.80×`** |

  *(Note: bare Inés `strip_weight = 0.35` also achieves **`4.56×`** on the brightest Orc shadow-lit iris, `1.43×` raw albedo.)*

---

## 2. Pillar 2 — Inés 33-Pt Lip-Aperture + 17-Pt Incisal Arch `oralLight`

- **Stress Safety:** `5,250` evaluations across `6` regimes (`closed_touch`, `closed_press`, `parted_2mm`, `smile_12mm`, `laugh_22mm`, `collapsed_x`) × grazing/backward ray directions (`ray_dir.z ∈ {0.0, -0.6}`): **`NaN/Inf = 0`**, **`OOB = 0`**, strict monotonic `x_mm` across `33` lip & `17` incisal points, corner rolloff `= 0.0000`.
- **Front-to-Back Falloff (Open smile: `lip = 14 mm`, `arch = 9 mm`; key `[-0.35, 0.43, 0.83]`, fill `[0.60, 0.18, 0.74]`):**

| Probe | `z` (mm) | `key_vis` | `fill_vis` | `arch_vis` |
|---|---:|---:|---:|---:|
| `outer_lip_rim` | `132.2` | `1.000` | `1.000` | `1.000` |
| `upper_incisors` | `127.0` | `0.995` | `0.969` | `1.000` |
| `lower_incisors` | `125.0` | `1.000` | `0.909` | `1.000` |
| `tongue_tip` | `120.5` | `0.996` | `0.872` | `1.000` |
| `tongue_mid` | `112.0` | `0.176` | `0.409` | `0.390` |
| `tongue_back` | `100.0` | `0.008` | `0.000` | `0.067` |

- Upper lip correctly casts stronger overhead key shadow on `upper_incisors` (`0.995`) than `lower_incisors` (`1.000`); fill bounce (`r = 0.66`) penetrates more softly into mid-tongue (`0.409` vs key `0.176`); posterior tongue drops cleanly dark (`key = 0.008`, `arch = 0.067`).
- **Closed-lip seal (`lip_open = 0 mm`):** Unpatched spec leaked **`fill_vis = 0.1930`** (`key_vis = 0.0002`); patched `open_gate = smoothstep(0.0, 0.35, band.x - band.y)` yields exact **`key_vis = 0.0000`, `fill_vis = 0.0000`**.

---

## 3. Pillar 3 — Dual-Compartment Lip Vermilion (Fitz I–VI) + Grin Eyelid Aperture Guard

### 3.1 Dual-Compartment Lip Vermilion (CIELAB D65)

| Archetype | Cheek (`L*, h°, hex`) | Legacy `ΔE` | Naive `0.56×` (`ΔL*, h°`) | New Upper (`L*, ΔE, h°, hex`) | New Lower (`L*, ΔE, h°, hex`) | `ΔL*(U−L)` |
|---|---|---:|---:|---:|---:|---:|
| Fitz I (`Tobias`) | `65.4, 42.8° #c19587` | `2.3` | `+1.0, 35.3°` | `64.2, 8.9, 24.0° #c98c8b` | `63.4, 12.1, 19.9° #cb888a` | `+0.8` |
| Fitz II (`Fair`) | `60.8, 47.4° #b38a7a` | `4.0` | `+3.9, 39.1°` | `62.1, 9.0, 27.5° #c28883` | `62.1, 12.1, 22.4° #c58585` | `+0.0` |
| Fitz III (`Marta`) | `56.5, 51.5° #a67f6d` | `4.1` | `+6.5, 42.9°` | `61.0, 7.9, 35.5° #ba877d` | `62.2, 10.6, 30.2° #c08882` | `-1.1` |
| Fitz IV (`Olive`) | `51.2, 51.1° #987160` | `6.4` | `+8.7, 42.8°` | `53.9, 8.9, 31.0° #a9736d` | `57.0, 12.8, 26.3° #b67976` | `-3.1` |
| Fitz V (`Brown`) | `46.7, 54.9° #8a6754` | `3.9` | `+11.3, 47.6°` | `45.2, 8.4, 33.3° #8f5f57` | `52.6, 12.1, 30.9° #a76f69` | **`-7.4`** |
| Fitz V+ (`Bram`) | `37.5, 46.5° #745042` | **`1.9`** | `+13.2, 40.6°` | `30.7, 9.1, 28.8° #663d3a` | `42.6, 9.5, 31.1° #8c5650` | **`-11.9`** |
| Fitz VI (`Deep`) | `30.0, 50.4° #5d4033` | **`1.8`** | `+13.7, 43.9°` | `21.0, 11.6, 25.0° #472b2a` | `32.0, 7.6, 34.4° #6b4039` | **`-11.0`** |

- Gates verified: **`min ΔE76 = 7.62`** (`>= 7.5`), **`max h° = 35.54°`** (`<= 36.0°`, zero orange; `+0.44°` vs §1.2 note `35.1°`), **worst dark `ΔL*(U−L) = -7.39`** (`<= -7.0`). Lower lip is strictly wetter & tighter GGX (`a2_l < a2_u`, `wd_l > wd_u`) on all 7 rows; `lip_wet_specular_rolloff` hits exact `1 / 2.35` asymptote with furrow range `[0.22, 1.83]`.

### 3.2 Grin Eyelid Aperture Guard (`Expr_x_grin`: `d_up = -2.54 mm`, `d_lo = +0.96 mm`)

- All `9` identities (`human`, `tobias`, `marta`, `bram` + `s0..s4`) hold **`>= 72.0%`** rest height with authentic AU6 lower-lid raise preserved (`+0.80` to `+1.10 mm`):
  - `tobias (narrowest)`: `rest = 7.47 mm` → raw **`3.97 mm (53.1%)`** → guarded **`5.38 mm (72.0%)`** (`d_up = -1.29`, `d_lo = +0.80`).
  - `human`: `9.06` → `5.56 (61.4%)` → **`6.52 (72.0%)`**; `marta`: `8.95` → `5.45 (60.9%)` → **`6.44 (72.0%)`**; `bram`: `9.83` → `6.33 (64.4%)` → **`7.08 (72.0%)`**.
  - Extreme grin stress (`d_up = -6.0, d_lo = +3.5`) stays finite and clamped at `72.0%`.
- **Blink bypass verified (`Tobias`):** `corr_up_mm = [1.245, 1.245, 1.245, 1.071, 0.623, 0.260, 0.0, 0.0, 0.0]` for `blink_w = [0.0, 0.05, 0.08, 0.12, 0.165, 0.20, 0.25, 0.50, 1.0]` — full seal untouched for `blink_w >= 0.25`.

## 4. Reproduction

```bash
python3 out/expedition_8h_heads/verify_eye_oral_shape.py
```
