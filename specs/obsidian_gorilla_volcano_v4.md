# Obsidian Gorilla v4: True-Obsidian Face Variances + Volcano-Emergence Gorilla-Wizard Arc

## Core Creative Direction (Updated User Brief — 2026-12-07)

1. **TRUE JET-BLACK VOLCANIC OBSIDIAN (NOT Grey Granite with Obsidian Streaks!):**
   - Grounded v3 Study 01 (`obsidian_dominant_sheet.webp`) still read as *grey matte granite with black streaks* because `stdlib/materials/granite_obsidian.wgsl` gave huge diffuse matte grey `rind` patches (`rough = 0.63`) and granite bands (`phase.z`) over narrow glass slivers.
   - **Fix:** Every Face study must read unmistakably as **TRUE VOLCANIC OBSIDIAN** — jet-black volcanic glass (`albedo ~ 0.002–0.010`), deep curved conchoidal fracture ripples, razor-sharp specular cleavage highlights (`roughness 0.04–0.18`), and dark obsidian-charred edges.
   - Across the 5 Face variances, vary the **obsidian-to-basalt/granite ratio from 98% pure volcanic glass down to 80% obsidian + 20% dark charred volcanic basalt crevices** — NEVER pale grey granite!
   - **Roar-only glowing eyes + orbital fissures:** 100% cold dark obsidian at rest (`rumble=0, peak=0`), igniting molten orange→crimson strictly inside carved orbital fissures & eye sockets on roar/summon (`0` body seam leak!).

2. **NEW HERO PERFORMANCE ARC — VOLCANO EMERGENCE → GROUND SLAM → ROAR & CHEST POUND → GORILLA-WIZARD VOLCANO EXPLOSION:**
   Instead of walking into frame, the 8.5–9.0 second hero sequence plays out at the edge of an active bubbling volcanic crater:
   - **Beat 1 (0.0 – 1.4 s): Bubbling Volcanic Crater** — Active molten lava pool inside a jagged basalt crater rim, viscous lava domes swelling and popping, embers rising, ominous pre-emergence tension.
   - **Beat 2 (1.4 – 2.5 s): Arm Shoots Out & Grabs Crater Rim** — A colossal jet-black obsidian gorilla arm SHOOTS vertically up out of the bubbling magma, fingers/knuckles SLAM down and GRIP the jagged basalt crater edge (magma dripping/cooling off the arm, zero IK snap, real hand-to-rim contact!).
   - **Beat 3 (2.5 – 4.2 s): Vault Launch & Ground Slam** — He hauls and LAUNCHES his entire 66-rock obsidian torso out of the volcano in an explosive airborne arc and SLAMS violently onto the foreground basalt ground (seismic landing compression, crouched weight absorption, camera tremor!).
   - **Beat 4 (4.2 – 6.2 s): Eye-Glow Roar & Chest Pound** — He rises up on hind legs/knuckles, EYES & CARVED ORBITAL CRACKS IGNITE blazing amber→crimson, mouth gapes wide in a colossal roar while pounding his massive obsidian chest with both fists!
   - **Beat 5 (6.2 – 8.5 s): Obsidian Gorilla-Wizard Summon & Volcano Explosion** — He throws BOTH ARMS HIGH INTO THE AIR like an **obsidian gorilla wizard** channeling the caldera, and on cue the **VOLCANO BEHIND HIM EXPLODES** in a towering incandescent lava fountain, ash plume, and radial shockwave backlighting his dark monolithic silhouette!

## Hard Engineering & Trace-Tracking Rules
- **0 LOC in `crates/`** — pure `.loft`, `.wgsl`, and Python capture/audit scripts only.
- **ZERO `cargo build`!** Warmed binaries are prebuilt at `./target/lab/loft` and `./target/lab/loft-tools`.
- **Serialize GPU work via `agent-build --gpu-burst --gpu-util 50 --max-wait 10`** (never hold exclusive `--gpu`, because an external job holds the GPU slot while hardware utilization is ~5%).
- **Explicit `"audit_hdr": 0`** on every beauty render call to `loft-tools serve /render` (params persist across calls!).
- **MP4 encoding:** ALWAYS `libx264 -pix_fmt yuv420p -crf 18 -movflags +faststart` (NEVER AV1).
- **Mandatory Trace Discipline:**
  - Write `NOTES.md` BEFORE each design attempt (Hypothesis, Alternatives Rejected, Honest Visual Critique after inspecting every rendered `.webp`/`.mp4`).
  - Commit frequently with `Motivation:` bodies so git history preserves every trajectory step.
  - Copy all deliverables + `NOTES.md` + `metrics.json` into your designated archive directory under `/Users/nicholasbardy/git/loft/out/rollouts/obsidian_gorilla_volcano_v4/`.
