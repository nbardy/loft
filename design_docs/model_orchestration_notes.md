# Multi-Model Orchestration & Empirical Rollout Notes

Living log tracking **where each model shines vs. trips** across Loft's three meta-engine pillars (**3D Visual/Materials**, **3D Motion**, **3D Physics Audio**), grounded in real commits, renders, and human feedback. Update this file after every review wave.

---

## 1. Current Empirical Scorecard (Updated 2026-12-04)

| Model | Proven Wins in Loft | Observed Failure Modes | Assigned Role |
| --- | --- | --- | --- |
| **Gemini 4 Neon** | Cross-domain systems synthesis, brutal visual art-direction, 10s shader root-causing, `0 LOC crates/` enforcement, skills/docs/rollout infra (`tools/spec_rollout.py`, `tools/rollout_feedback.py`). | Heavy multi-pass 30-min solo Metal render-tweak loops. | Coordinator, Chief Architect, Visual Gate & Integrator. |
| **Codex `gpt-6.2-astra` (`high`)** | 97 KB verified SIGGRAPH lit review; `continuum.wgsl` linear-moment pyramid (`ec55fc23`); `bandlimit_lod.wgsl` (`dcdd07b1`); **Obsidian v1.2** (`7d5cc9f4`); **Wrapped Granite & Timber/Bark v1.2** (`2747f5ab`, 71.3M HDR px, 0 NaNs). | Heavier token/time footprint (`200k–400k` tok/run) — overkill for bulk parallel fan-out. | Core `stdlib/` math & physics pillars (Visual, Motion, Audio) + hero breakthroughs. |
| **Codex `gpt-6.2-sol` (`high`)** | **9.8/10 Gold Exemplar `study_04_lava_eye_seam_growth`** on shot 1; Fresh-Context 5-Fabrics Unsplash study + razor-sharp `FRESH_AGENT_RETROSPECTIVE.md`; 5/5 Wave 1 studies (32 motivated commits, `0 LOC` in `crates/`). | Rewrites from scratch if unconstrained (Granite/Bark v1.1 slop); takes kinematic shortcuts when domain skill/helpers are missing (`study_02` raw IK elbow snap, `study_03` robotic keyframes). | High-throughput `tools/spec_rollout.py` study fan-out & rollout dataset generation once stdlib + `SKILL.md` exist. |
| **Claude Opus 5.5 (`high`)** | Surgical bug root-causing (`78e640b2` Heron `MarshFloor` blotches + Forest v6 CC0 PBR); strong aesthetic eye for silhouettes, mood, and dark-fantasy value budgets. | Tighter quota reset windows — reserve for high-leverage taste/craft & head-to-head expert comparisons. | Parallel expert challenger (e.g. expressive Disney+physics motion) & independent Art Director critic. |
| **Fabel 5.2** | *Not yet benchmarked on Loft.* | *Untested on WGSL/Naga.* | Candidate future challenger for acting/choreography direction & diverse pairwise voting. |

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
- **Next reflection checkpoint:** Compare **Astra 6.2 vs. Opus 5.5** on Gorilla Motion & Acting, audition Track 2's muxed Obsidian Roar `.mp4`, inspect Track 3's Volume-Carved Fissures, and review Track 4's Bark/Granite AAA push.
