# Multi-Model Orchestration & Empirical Rollout Notes

Living log tracking **where each model shines vs. trips** across Loft's three meta-engine pillars (**3D Visual/Materials**, **3D Motion**, **3D Physics Audio**), grounded in real commits, renders, and human feedback. Update this file after every review wave.

---

## 1. Current Empirical Scorecard (Updated 2026-12-04)

| Model | Proven Wins in Loft | Observed Failure Modes | Assigned Role |
| --- | --- | --- | --- |
| **Gemini 4 Neon** | Cross-domain systems synthesis, brutal visual art-direction, 10s shader root-causing, `0 LOC crates/` enforcement, skills/docs/rollout infra (`tools/spec_rollout.py`, `tools/rollout_feedback.py`), **and Wave 1.5 expressive Disney acting & facial craft** (`opus-motion-v2` running on `gemini-4-neon-high`: cocked stone brow, hunched inhale clench, curved Bezier chest-beat overswing, `0` IK snaps, `0.0 mm` drift, QuickTime-safe H.264 default). | Walk choreography still leaned slightly waddly rather than arm-vaulting gorilla knuckle-run; avoid 30-min solo Metal shader grind loops. | Coordinator, Chief Architect, Visual Gate, **Expressive Acting / Choreography Challenger**, & Integrator. |
| **Codex `gpt-6.2-astra` (`high`)** | 97 KB verified SIGGRAPH lit review; `continuum.wgsl` linear-moment pyramid (`ec55fc23`); `bandlimit_lod.wgsl` (`dcdd07b1`); **Obsidian v1.2** (`7d5cc9f4`); **Wrapped Granite & Timber/Bark v1.2** (`2747f5ab`, 71.3M HDR px, 0 NaNs); **Wave 1.5 Volume-Carved Depth-Aware Obsidian (`a950cdd8`)** (`F = B + H` Lipschitz-bounded SDF carving + `recession = max(0, -B)` shared across silhouette, shadows, normals & shading, `0/17.2M` NaNs); hard `8 rad/s` rate-clamped Soft-IK proof (`ff27f264`); `loft_audio_core` 3D acoustics harvest (`2f6e7e81`, `0`-sample mux lag, passes Anti-Blowout QA). | Defaulted to **AV1** `.mp4` encoding (macOS QuickTime rejects AV1 as corrupted — enforce `libx264 -pix_fmt yuv420p -movflags +faststart`!); audio chest impact sounded like a hollow `142 Hz` bongo instead of dense solid obsidian stone, and roar read more as a low growl than an open-mouthed roar; heavier token/time footprint (`200k–400k` tok/run). | Core `stdlib/` math & physics pillars (Volume-Carved SDF/Materials, Soft-IK/DCM solvers, 3D Physics Audio) + hero breakthroughs. |
| **Codex `gpt-6.2-sol` (`high`)** | **9.8/10 Gold Exemplar `study_04_lava_eye_seam_growth`** on shot 1; **Wave 1.5 `study_granite_aaa_push` (`9.0/10`, 13 commits)** — owner loved `Weathered Quarry Granite` + Half Dome interlocking crystal speckle; `study_bark_aaa_push` concentric cut end-grain rings; Fresh-Context 5-Fabrics Unsplash study + `FRESH_AGENT_RETROSPECTIVE.md`; 5/5 Wave 1 studies (32 motivated commits, `0 LOC` in `crates/`). | Rewrites from scratch if unconstrained (Granite/Bark v1.1 slop); takes kinematic shortcuts when domain skill/helpers are missing (`study_02` raw IK elbow snap, `study_03` robotic keyframes); surface-only bark still reads soft vs. photo without `B + H` volume-carved ridges. | High-throughput `tools/spec_rollout.py` study fan-out, material polish sweeps, & rollout dataset generation once stdlib + `SKILL.md` exist. |
| **Claude Opus 5.5 / Fable 5.2 (`claude -p`)** | Surgical bug root-causing (`78e640b2` Heron `MarshFloor` blotches + Forest v6 CC0 PBR); strong aesthetic eye for silhouettes, mood, and dark-fantasy value budgets. | **Strict ToS boundary:** Anthropic's commercial terms prohibit using Claude outputs as model training data (`api_refusal_category: "reasoning_extraction"` triggered immediately on `spec_rollout.py` training-trace prompts). Antigravity built-in 3P Opus also has separate 429 quota windows. | **Pure engineering & creative teammate ONLY** (writing Loft code, shaders, skills, design reviews — **NEVER** rollout/training trace harvesting). |

---

## 2. Key Architectural Discovery From Wave 1 Feedback

Why did `study_04` one-shot a **9.8/10 gold exemplar** while `study_01` (4.5/10), `study_02` (5.5/10), `study_03` (6.0/10), and `study_05` (5.5/10) fell short?
- **`study_04` had BOTH strong tooling (`d_seam_m` + multi-bounce `transport.wgsl`) AND a sharp domain skill (`continuum-pbr-craft/SKILL.md`).**
- **`study_01` lacked geometry↔material depth coupling:** shading-only fissure cliffs alias and flatten out → need **`Overall Form → Carved 3D Surface Volume → Depth-Aware Continuum Texture`**.
- **`study_02` & `study_03` lacked a Motion Craft skill + stateful DCM/Disney-spring starter:** workers bypassed `stdlib/motion/{dcm,gait,legs,springs}` for raw 2-bone IK (violent elbow snaps) and stateless robotic keyframes.
- **`study_05` lacked a 3D Physics Audio Meta-Engine (`stdlib/audio/`)** — while `~/git/car_self_driving/projects/loft_audio_core/` + `audio-sound-direction/SKILL.md` already hold proven physical acoustics and anti-blowout QA gates.

---

## 3. Active Multi-Model Comparison Matrix (Wave 1.5 — Launching 2026-12-04)

| Track | Category | Models Compared in Parallel | Goal & Training Trace Output |
| --- | --- | --- | --- |
| **Track 1** | **3D Motion Meta-Engine** (Spore DCM + Disney Bounce/Overswing + Soft IK) | **`gpt-6.2-astra` (`high`)** vs. **`Claude Opus 5.5` (`high`)** | Head-to-head gorilla knuckle-walk + turn/roar/chest-beat/"fight me" acting clips (`24 fps`), eliminating elbow snaps & robotic stiffness + drafting `.agents/skills/motion-craft/SKILL.md`. |
| **Track 2** | **3D Physics Audio Meta-Engine** (`loft_audio_core` → Loft 3D bodies/shapes) | **`gpt-6.2-astra` (`high`)** | Distill `~/git/car_self_driving/projects/loft_audio_core` into `design_docs/audio_meta_engine.md` + `.agents/skills/audio-sound-direction/SKILL.md` + upgraded physical gorilla roar & obsidian chamber `.wav` + **muxed `.mp4` preview** passing all Anti-Blowout QA gates. |
| **Track 3** | **Depth-Aware Volume-Carved Continuum Fissures** | **`gpt-6.2-astra` (`high`)** | Prototype `Overall Form → SDF/VolField Carved Fissures → Depth-Aware Continuum Obsidian` on the Monolith Golem + Beveled Block (`0 LOC` in `crates/`). |
| **Track 4** | **Timber/Bark & Granite AAA Push** | **`gpt-6.2-sol` (`high`)** via `tools/spec_rollout.py` | Push Wrapped Cedar Bark & Half Dome Granite Golems to Obsidian-tier AAA with `NOTES.md`, motivated commits, and `trace_metadata.json`. |

---

## 4. Reflection Log (Append After Human Review of Each Wave)

### 2026-12-04 · Wave 1 (`obsidian_golem_roar/20261204T045700Z`)
- **Gold trace banked:** `study_04_lava_eye_seam_growth` (`pair/gold-lava-eye-seams`, 9.8/10) — promoted directly to `hero/continuum-v1`.
- **Feedback logged via `tools/rollout_feedback.py`:** all 5 Wave 1 studies now carry `training_condition.json` with hindsight conditioning prefixes (`gold_exemplar`, `partial_needs_refinement`, `fail_regression`) for critique-conditioned rollout training.
### 2026-12-04 · Wave 1.5 (`wave15_pillars_astra` & `aaa_timber_granite_polish`) — 6/6 `exit=0`, `79` Commits, `0 LOC crates/`
- **Architectural breakthrough — Volume-Carved Depth-Aware Materials (`a950cdd8`, Astra 6.2):** Solved the shape↔normal↔texture coupling problem better than a screen-space depth buffer: march the carved Lipschitz-bounded SDF `F(x) = B(x) + H(x) = 0`, then evaluate exact 3D recession `recession_m = max(0, -B(x_hit))` and wall normal `∇(B+H)` at the actual ray hit. Silhouettes physically notch (`680 px`), self-shadows cast inside the canyon (`3,264 px`), and glossy obsidian lives strictly inside real carved depth (`0/17.2M` NaNs). Adopt `B → B+H → recession-coupled Continuum` as Loft's standard for cracked stone, obsidian, and peeling tree bark!
- **Owner-loved Granite (`study_granite_aaa_push`, Sol 6.2, `9.0/10`):** Owner explicitly praised `Weathered Quarry Granite` in the sheet; Half Dome interlocking feldspar/quartz/biotite crystal speckle holds cleanly across `6 mm → 10 m`.
- **Bark subject & craft correction (`study_bark_aaa_push`, Sol 6.2, `6.5/10`):** Great concentric end-grain trunk cap, but owner rightly caught *"why are we doing bark on him, it should be on trees."* Move bark off the Monolith Golem onto dedicated sculpted cedar trees using `B + H` volume-carved peeling bark ridges.
- **Motion head-to-head (`Astra 6.2` vs. `Gemini 4 Neon`):** Both eliminated violent elbow snaps (`0` snaps) and achieved sub-millimetre plant drift (`< 0.58 µm` Astra, `0.0 mm` Neon). Owner preferred **Neon's roar** (`acting_opus.mp4`, cocked brow + curved Bezier overswing), noted **both walks are still too waddly** (must run on knuckles and **lift/vault the trunk via the long arms like a real gorilla**), and hit an **AV1 codec bug** on Astra's `.mp4`s (macOS QuickTime rejects AV1 as corrupted → enforce `libx264 -pix_fmt yuv420p -movflags +faststart` in all motion/audio skills!).
- **3D Physics Audio (`pillar_audio_astra`, Astra 6.2, `6.2/10`):** Clean harvest of `loft_audio_core` into `design_docs/audio_meta_engine.md` + `audio-sound-direction/SKILL.md` + `0`-sample mux sync + full Anti-Blowout QA pass, BUT owner caught two timbre misses: (1) chest impact sounded like a **hollow bongo** (`142 Hz` cavity ring) instead of dense multi-ton obsidian stone-on-stone crack + seismic sub-thump, and (2) vocalization read as a **growl rather than an open-mouthed roaring blast**.
- **Anthropic `claude -p` policy guardrail:** Never pass training-rollout prompts to Claude (`reasoning_extraction` refusal under Anthropic ToS); reserve `claude -p` strictly for non-training engineering/creative work.
