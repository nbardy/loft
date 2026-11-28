# Case 4: Stylized, Non-Photoreal & Experimental Cinema (Woodblock, Anime, Graphic Novel)

> **Where Loft's forkable `stdlib/` + `aov` + `sweep` unlock looks that monolithic PBR engines actively fight.**

---

## 1. The Goal
Create distinctive, art-directed non-photorealistic (NPR) visual styles — Japanese woodblock prints (Loft's existing `woodblock_pigment` + `paper_grain`), *Spider-Verse* halftone ink shading, Miyazaki gouache landscapes, or Moebius clean-line architecture — where **the renderer itself is part of the art direction**.

## 2. Why Monolithic Engines Struggle Here (and Loft Excels)
In Unreal or Unity, PBR deferred shading is baked deeply into the engine; making true painterly ink outlines, custom cel-ramp shadow quantization, view-dependent cross-hatching, or per-object lighting overrides means fighting post-process hacks and hidden G-buffer internals.

In Loft:
- **The entire lighting integrator and post pass is 40–80 lines of readable `.loft` / WGSL in `stdlib/`.** An artist or LLM can fork `stdlib/integrators/direct.loft` and `stdlib/post/` in 2 minutes to invent a brand-new shading model (e.g., 3-band ink-wash cel lighting with warm/cool shadow hue shift, normal-discontinuity silhouette lines from `Vis64` + `DepthBuf`, and screen-space paper grain).
- **Exact analytical normals & `Vis64` part IDs** give crisp, temporally stable ink outlines without polygon-faceting artifacts.

## 3. How the Data Pipeline Supercharges Stylized Look-Dev
Stylized rendering lives or dies on **subtle visual thresholds** (outline thickness, shadow step softness, rim-light hue, paper grain amplitude, color-palette harmony). That is where **`aov` + `sweep` + `lookdev`** are transformative:

```json
{
  "scene": "scenes/sanctuary_woodblock.loft",
  "steps": [
    { "id": "aovs",   "tool": "aov",   "args": { "channels": ["id", "normal", "shadow", "beauty"] } },
    { "id": "style",  "tool": "sweep", "args": { "params": { "ink_width": [0.8, 1.4, 2.2], "shadow_ramp": [0.15, 0.35, 0.60] } } },
    { "id": "motion", "tool": "lookdev", "args": { "frames": 120, "fps": 24, "light_orbit": true } },
    { "id": "board",  "tool": "trail", "after": ["aovs", "style", "motion"] }
  ]
}
```

- **`aov`** verifies that ink lines trigger cleanly on `id` + `normal` boundaries without noisy chatter on micro-bumps.
- **`sweep`** lets the artist or LLM visually compare 9 ink-width × shadow-ramp combinations side by side in a single contact sheet, then lock in the winner with **`set-params`**.
- **`lookdev` at 24 FPS** immediately catches **temporal boiling / swimming** in screen-space hatching or paper grain as the camera and light move — the #1 flaw in stylized 3D animation.

## 4. Realistic Verdict
This is arguably **Loft's single highest-leverage artistic niche today**: because stylized art depends more on **custom light transport, bold graphic silhouettes, and clean shader craftsmanship** than on 10-million-polygon pore scans, an LLM + human art director using Loft's forkable `stdlib/` + `sweep` + `lookdev` can legitimately hit feature-film stylized quality right now.
