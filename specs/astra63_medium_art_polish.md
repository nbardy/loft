# GPT-6.3-Astra (`medium`) Art-Direction & Craft Upgrade Wave — 4 Flagship Loft Projects

## 1. Mission & Freedom to Push Quality
You are running **`gpt-6.3-astra` (`reasoning_effort = medium`)** in an isolated Cambium worktree of Loft.
**Take as much time as you want and make your assigned project dramatically, unmistakably better** — judged directly by eye against the repository's own art direction and reference bibles.

- **Pure Loft / WGSL / stdlib craft (`0 LOC` in `crates/`):** Never touch Rust core files; never run `cargo build`. Warmed binaries are already at `./target/lab/loft` and `./target/lab/loft-tools`.
- **REAL Metal GPU Renders ONLY — ZERO Python rasterizer twins!**
  - Serialize every GPU render cleanly through `~/.local/bin/agent-build --gpu-burst --max-minutes 3 "reason"` (or `--gpu` if needed).
  - Always verify `./target/lab/loft check <scene.loft>` passes with `0` errors before rendering.
  - Render directly with `./target/lab/loft still <scene.loft> <out.png> [--t SECONDS]` (or the scene's native `loft-tools` harness if it uses `loft-tools serve`).
  - Visually inspect EVERY rendered image yourself before deciding what to fix next!

## 2. Mandatory Honest Before-vs-After Protocol
1. **Capture BEFORE baseline FIRST (before editing a single line of scene/stdlib code!):**
   - Render the current unmodified scene on real Metal GPU using `./target/lab/loft still` (one or more canonical shots / beats) and save as `renders/before.webp` (and keep exact camera/time settings!).
2. **Critique brutally against the Art Direction & Reference Images:**
   - Open and study every art-direction reference file listed for your study.
   - Write your concrete diagnosis in `NOTES.md` before each iteration: what looks plastic, muddy, flat, off-proportion, poorly lit, or unlike the reference? What architectural / sculptural / material / lighting change will make the biggest leap?
3. **Iterate deeply until genuinely proud of the visual result:**
   - Push silhouette elegance, anatomy/form clarity, material physics & micro-craft, lighting/atmosphere, framing, and fidelity to the art direction.
   - Commit each meaningful milestone cleanly with clear `Motivation:` commit messages.
   - Keep `derived L` clean and bounded (`<= 2.5` for traced SDFs; `surface(u, v)` stays `0.0000`).
4. **Render exact matched AFTER & Side-by-Side Comparison:**
   - Re-render the **exact same camera(s)/beat(s)** (plus an optional bonus hero close-up if helpful) on real Metal GPU as `renders/after.webp`.
   - Build a clean, clearly labeled **`renders/side_by_side.webp`** placing **BEFORE (left)** directly beside **AFTER (right)** (and reference inset if appropriate) using `uv run --with pillow python3`.
   - Visually inspect `renders/side_by_side.webp` yourself to verify the improvement is unmistakable!
   - Write `metrics.json` (loft check stats, derived L, render timings, commit count, files changed) and copy `NOTES.md`, `metrics.json`, and `renders/*.webp` to your archive directory.
