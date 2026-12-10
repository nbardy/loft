# Brief → Video Spec: Robin Hood Stealing NVIDIA GPUs from Sam Altman and Giving Them to Hugging Face

**Spec ID:** `robinhood_gpu_heist`
**Engine:** Pure Loft v1 SDF + Meta Render Engine (`Vis64` / `sun_sky` / `openpbr` / `tonemap_aces`) — `0 LOC` in `crates/`
**Target Duration:** 8.0 s (`24 fps`, 192 frames) animated 3-beat heist comedy/action scene

---

## 1. Visual Art Direction & Storyboard (3 Beats, 8.0 s)

A crisp, Pixar/Illumination-meets-architectural-diorama animated 3D SDF short telling the heist in three unmistakable silhouettes that read cleanly even in clay and wide shots:

1. **Beat 1 (`0.0–2.6 s`) — The Vault Heist (Left Side: OpenAI Mega-Cluster Vault):**
   - **Setting:** Gleaming brushed-white & chrome minimalist AI datacenter vault (`x = -3.8 m`) with towering black-and-emerald **NVIDIA Blackwell GPU server racks** humming with green status light strips (`emit_lobe([0.15, 2.4, 0.35])`), cool glass floor reflections.
   - **Sam Altman (`x = -2.5 m`):** Stylized-AAA readable character — tall slender silhouette, clean geometric sculpted head with short swept hair, dark charcoal minimalist crewneck/hoodie, jeans, sneakers — standing next to the open GPU rack holding a glowing tablet, then snapping into a stunned double-take & lunging reach as the GPUs vanish!
   - **Robin Hood (`x = -3.1 → -0.8 m`):** Emerald forest-green hooded rogue with pointed feathered cap (`cloth_steel` fabric look), leather belt & quiver of arrows across his back, nimble crouched thief pose grabbing a heavy glowing stack of **2 green-lit NVIDIA GPU blades** (metallic finned aluminum heatsinks, dual circular fan shrouds, bright emerald NVIDIA side bar!) and vaulting cleanly off the server rack!

2. **Beat 2 (`2.6–5.2 s`) — The Mid-Air Arc Across the Divide (Center Bridge / Rooftop Gap):**
   - Robin Hood vaults dynamically across the architectural divide from the cold sterile chrome datacenter (`x < -1.0 m`) toward the warm sunlit open-source wooden village courtyard (`x > +1.0 m`), cape/hood trailing behind, holding the glowing emerald NVIDIA GPU blades aloft while Sam Altman chases to the edge of the datacenter platform waving his arms in disbelief!
   - Lighting transitions visually from **cool cyan-white datacenter vault light** on the left to **warm golden-hour sunlight** on the right!

3. **Beat 3 (`5.2–8.0 s`) — The Open-Source Delivery (Right Side: Hugging Face Courtyard):**
   - **Hugging Face Mascot (`x = +3.0 m`):** Unmistakable, super-appealing stylized 3D **Hugging Face character** (`🤗`): warm golden-yellow spherical/cushion head with rosy cheeks, joyful squinting curved-arc smile eyes, big beaming grin, and two expressive golden open-palm hugging hands raised eagerly! Wearing a cozy open-source hoodie or standing on a warm timber community podium surrounded by wooden crates & potted greenery.
   - Robin Hood lands in a superhero kneel (`x = +1.4 m`) and thrusts/tosses the gleaming emerald **NVIDIA GPU blades** directly into Hugging Face's open hands; Hugging Face hugs the glowing green GPUs with a happy celebratory bounce while emerald GPU light & warm golden sun illuminate both characters!

---

## 2. Technical Requirements (Pure Loft, `0 LOC` in `crates/`)

1. **Zero Rust edits:** `git diff --stat crates/` MUST be empty. Use warmed `./target/lab/loft` and `./target/lab/loft-tools`.
2. **Self-contained pure Loft scene:** Create `scenes/robinhood_gpu_heist/main.loft` (and helper modules in `scenes/robinhood_gpu_heist/` if desired) using Loft v1 syntax, `stdlib/sdf/solid`, `stdlib/materials/bsdf` (or `openpbr`), `stdlib/integrators/direct::{sun_sky}`, `Vis64` + `ShadowMap` + `tonemap_aces`.
3. **Animated time-driven motion (`time` + optional `param sim_time: f = -1.0 in -1.0..10.0`):**
   - All 3 characters + the stolen NVIDIA GPU stack animate smoothly across `0.0..8.0 s` with zero NaNs, zero ground clipping, and readable silhouettes at every beat (`t = 1.0 s`, `t = 3.8 s`, `t = 6.8 s`).
4. **Compiler & Visual Verification (CPU-First if GPU is busy!):**
   - `./target/lab/loft check scenes/robinhood_gpu_heist/main.loft` MUST pass with exit code `0` and sound Lipschitz bounds!
   - Render a **4-panel visual verification contact sheet** (`renders/robinhood_heist_4beat.webp`: Beat 1 Vault Heist `t=1.0s`, Beat 2 Mid-Air Vault `t=3.8s`, Beat 3 Hugging Face Catch `t=6.8s`, plus a Hero Close-Up of Robin Hood + NVIDIA GPU + Hugging Face!).
   - If `agent-build --gpu-burst --max-minutes 3` is available, capture real Loft GPU beauty frames; if the GPU is currently held/warning, render a crisp **vectorized NumPy CPU SDF preview** mirroring the exact `.loft` SDF geometry & materials so every visual frame can be inspected immediately with zero GPU stall!
5. **Deliverables in archive directory:**
   - `renders/robinhood_heist_4beat.webp`
   - `NOTES.md` (character sculpt choices, material palette, animation timing, visual self-critique)
   - `metrics.json` (`loft_check_pass`, `crates_loc_delta`, `beat_timestamps`, `camera_framing`)
