# Audit: `~/git/creative/training/loft/` Folder-Based Seed Compatibility & Prompt Corpora

Date: 2026-12-19  
Scope: Read-only audit of `~/git/creative` (`main` at `491918b89`) — prompt schemas, seed/tool/render loading (`training/loft/{types,data,scene_tools,render,config,tinker,tasks}.py`), and unmerged Loft branches.

---

## 1. Existing Prompt Corpora & Exact Schemas

### A. 100-Prompt Baseline (`~/git/creative/training/loft_reward_v2/environments.jsonl`)
- **Row count:** `100` (`loft_0001`..`loft_0100`). `27/100` have `motion_required: true`; `13/100` have non-null `art_direction`.
- **Exact JSONL schema** (validated once in `training/loft/data.py:_environment`, lines 58–72):
  ```json
  {
    "id": "loft_0001",
    "prompt": "an epic video game boss crab waving its big claw in the air, photo realistic 3D engine style",
    "open": ["palette", "setting", "lighting", "crab anatomy exaggeration"],
    "claims": [
      {"id": "c_subject", "text": "A crab is visible.", "must": true, "weight": 1.0}
    ],
    "art_direction": "epic video game boss; photo realistic 3D engine style",
    "motion_required": true
  }
  ```
- **Validation invariants (`data.py`):**
  - `id`: matches `[A-Za-z0-9][A-Za-z0-9_.-]*`, unique across all loaded environment files.
  - `prompt`: non-empty string.
  - `open`: list of non-empty strings (choices left open to the model).
  - `claims`: non-empty list of `{id, text, must: bool, weight: finite float in (0, 1e6]}`; claim IDs unique and disjoint from `RESERVED_CLAIM_IDS` (`gist`, `readability`, `motion`, `commitment`, `mood`, `intrigue`, `art_direction`, `h_in_frame`, `h_connected`, `h_no_clip`, `h_moves`, `h_stable`).
  - `motion_required`: strict `bool`.
  - `art_direction`: `null` or non-empty string.
- **Splits:** `environments.jsonl` does **not** contain a `split` column. Held-out Generate eval IDs (20 prompts) are pinned in `broad-v020/manifest.json` and `agent_notes/2026-11-27-broad-mini/eval.groups.json`:
  `loft_0001`, `loft_0003`, `loft_0005`, `loft_0008`, `loft_0016`, `loft_0020`, `loft_0021`, `loft_0031`, `loft_0033`, `loft_0038`, `loft_0039`, `loft_0040`, `loft_0041`, `loft_0045`, `loft_0051`, `loft_0054`, `loft_0056`, `loft_0071`, `loft_0077`, `loft_0082`.
  - `agent_notes/2026-11-27-broad-mini/train.tasks.jsonl` contains `186` task rows (generate/edit/improve/variance) drawn from the remaining train environments.

### B. Expanded 336-Prompt Integration File (`data/main-loft-integration`, commit `7563cba27` / tip `8a6372139`)
- **File path (on branch `data/main-loft-integration`, not yet on `main`):**
  - `training/loft_reward_v2/environments_v2.jsonl` (**386 rows total**)
  - Task schedule: `agent_notes/2026-11-30-main-integration/train.tasks.jsonl` (**444 tasks**: 336 `generate`, 36 `edit`, 36 `improve`, 36 `variance`)
  - Config: `configs/loft/broad-v020-expanded.jsonc`
- **Composition:** Exact byte prefix of the original 100 rows (`loft_0001`..`loft_0100`: 20 held-out eval + 30 excluded originals + 50 retained train originals) + 286 newly authored SDF-suitable briefs (`loft_v2_0001`..`loft_v2_0286`) → **336 eval-disjoint train prompts** across 31 categories.
- **Schema:** Identical to `environments.jsonl`. Every new row uses a single verbatim `c_brief` claim (`must: true, weight: 1.0`), `open: ["palette", "camera", "lighting"]`, `art_direction: null`.

---

## 2. How `training/loft/` Loads Seeds vs Multi-File Seed Folders

### Current Behavior
1. **`types.py:80-88` (`Seed`):** Stores only `code: str` (single file), `frames: Frames`, `scores: dict[str, float]`, `split: str`, `over_draw_budget: float | None`. No `siblings` / `files` mapping.
2. **`data.py:95-115, 180-198` (`load_seeds`, `_written_seeds`):**
   - Dispatches on `manifest.json["schema"]`; native exports use `"loft-seeds-v1"` with `seeds.jsonl`.
   - Requires `id`, `environment`, `split` (`"train" | "eval"`), non-empty `code`, `scores` (`{}` valid for unjudged seeds; non-empty required only for `ImproveMotion` baseline deltas), and **non-empty `frames`** (each `{path, seconds, sha256}` pinned relative to export dir).
   - Ignores any `folder`, `entry`, `files`, or `siblings` fields.
3. **`scene_tools.py`:**
   - `Scene.__init__(files: Mapping[str, str], renders: int, stdlib: Path)` **already supports multi-file projects** (`self.files = {ENTRY: '', **files}`), `MAX_FILES = 8`, `MAX_CHARS = 200_000`, `RESERVED = {'candidate.loft'}`, read-only `stdlib/` snapshot (`TEXT = ('.loft', '.md', '.wgsl')`).
   - **Gap 1 (`.wgsl` rejected in project files):** `NAME = re.compile(r'[a-z_][a-z0-9_]*\.loft')` (line 38) blocks `.wgsl` helper shaders in `Scene.__init__` (line 131) and `Scene.call` (line 157).
4. **`render.py`:**
   - `_v15_workspace` (lines 937–951), `check()` (line 954), and `render()` (line 710) **already stage `siblings` beside `candidate.loft`** in the isolated workspace and copy them to `job/`.
   - **Gap 2 (`.wgsl` rejected in `render.render`):** Line 716 checks `re.fullmatch(r'[a-z_][a-z0-9_]*\.loft', name)` — rejects sibling `.wgsl` files needed by `dispatch("foo.wgsl", ...)` / `draw("foo.wgsl", ...)`.
   - **Resolution invariant (`_v15_frames`, lines 903–912):** Trainer clips strictly require **`512×512`** (`image.size != (512, 512)` raises `ContractError`). `same_as_seed` (line 1137) compares against seed frame at identical resolution (`same()` raises `RuntimeError` on size mismatch — this caused the Nov 30 broad-v020 frame repair!).
5. **`tinker.py`:**
   - **Gap 3 (seed siblings dropped at episode start):** Line 611 initializes `Scene` for `Edit | Improve | Variance | Motion | ImproveMotion` with only `{scene_tools.ENTRY: task.seed.code}`. Sibling `.loft`/`.wgsl` files are never mounted!
   - **Gap 4 (Variance baseline re-render drops siblings):** Line 259 calls `render.render(task.seed.code, out / 'original', ...)` without `siblings=task.seed.siblings` — multi-file seeds fail to compile their depth reference.
6. **`config.py:334-335` & `tasks.py:145`:**
   - **Gap 5:** Train/eval code-overlap guard compares only `seed.code` (misses sibling-only diffs or leaks). `tasks.py:IN_FILE` mentions only `scene.loft` rather than reminding the model to `ls` sibling files when present.

### Minimal Required Diff in `~/git/creative` (100% Backward Compatible)

Single-file `loft-seeds-v1` exports remain untouched (`siblings` defaults to empty). Adding optional `folder`/`files`/`siblings` loading requires ~35 lines across 6 files:

```diff
--- a/training/loft/types.py
+++ b/training/loft/types.py
@@ -85,4 +85,5 @@ class Seed:
     frames: Frames
     scores: dict[str, float]
     split: str                          # 'train' or 'eval'; data.load_seeds asserts no leak
     over_draw_budget: float | None = None  # worst measured frame in ms, when above the limit
+    siblings: tuple[tuple[str, str], ...] = ()  # sorted (filename, text) helper .loft/.wgsl modules

--- a/training/loft/data.py
+++ b/training/loft/data.py
@@ -110,5 +110,19 @@ def _written_seeds(directory: Path, rows: list[dict]) -> dict[str, Seed]:
         frames = Frames(tuple(_pinned(directory, frame) for frame in row['frames']),
                         tuple(float(frame['seconds']) for frame in row['frames']))
+        siblings: dict[str, str] = {}
+        if isinstance(row.get('siblings'), dict):
+            siblings = {k: _text(v, f'{identity}:{k}') for k, v in row['siblings'].items()}
+        elif row.get('folder') and row.get('files'):
+            entry = row.get('entry', 'scene.loft')
+            folder = (directory / row['folder']).resolve()
+            if not folder.is_relative_to(directory.resolve()):
+                raise ContractError(f'seed {identity}: folder escapes export directory')
+            for rel in row['files']:
+                if rel == entry:
+                    continue
+                target = (folder / rel).resolve()
+                if not target.is_relative_to(folder) or not target.is_file():
+                    raise ContractError(f'seed {identity}: invalid sibling {rel!r}')
+                siblings[rel] = target.read_text(encoding='utf-8')
         seeds[identity] = Seed(identity, row['environment'], _text(row['code'], identity), frames, scores, row['split'],
-                               over_draw_budget)
+                               over_draw_budget, tuple(sorted(siblings.items())))

--- a/training/loft/scene_tools.py
+++ b/training/loft/scene_tools.py
@@ -36,2 +36,3 @@ from pathlib import Path
 ENTRY = 'scene.loft'
-NAME = re.compile(r'[a-z_][a-z0-9_]*\.loft')   # a module name `use self::<stem>` can reach
+NAME = re.compile(r'[a-z_][a-z0-9_]*\.(?:loft|wgsl)')  # sibling .loft modules and .wgsl shaders
+ENTRY_NAME = re.compile(r'[a-z_][a-z0-9_]*\.loft')     # render() entry must be a .loft file
@@ -156,2 +157,4 @@ class Scene:
-        if name in ('write', 'edit', 'render') and not NAME.fullmatch(path or ENTRY):
+        pattern = ENTRY_NAME if name == 'render' else NAME
+        if name in ('write', 'edit', 'render') and not pattern.fullmatch(path or ENTRY):

--- a/training/loft/render.py
+++ b/training/loft/render.py
@@ -716,2 +716,2 @@ def render(code: str, out: Path, *, times: tuple[float, ...] = DEFAULT_TIMES, li
-    if any(not re.fullmatch(r'[a-z_][a-z0-9_]*\.loft', name) or name == 'candidate.loft' for name in siblings):
-        raise ContractError('sibling modules are flat lowercase `name.loft` files other than candidate.loft')
+    if any(not re.fullmatch(r'[a-z_][a-z0-9_]*\.(?:loft|wgsl)', name) or name == 'candidate.loft' for name in siblings):
+        raise ContractError('sibling modules are flat lowercase `name.loft`/`.wgsl` files other than candidate.loft')

--- a/training/loft/tinker.py
+++ b/training/loft/tinker.py
@@ -259,1 +259,2 @@ def _render_variance_native(...):
-    original = render.render(task.seed.code, out / 'original', times=(times[0],), library=library, lint=lint)
+    original = render.render(task.seed.code, out / 'original', times=(times[0],), library=library, lint=lint,
+                             siblings=dict(task.seed.siblings))
@@ -610,2 +611,3 @@ class Tinker:
             case Edit() | Improve() | Variance() | Motion() | ImproveMotion():
-                scene = scene_tools.Scene({scene_tools.ENTRY: task.seed.code}, renders=tools.max_renders,
+                seed_files = {scene_tools.ENTRY: task.seed.code, **dict(task.seed.siblings)}
+                scene = scene_tools.Scene(seed_files, renders=tools.max_renders,
                                           stdlib=self.config.library.root / 'stdlib')

--- a/training/loft/config.py
+++ b/training/loft/config.py
@@ -334,2 +334,3 @@ def load_config(path: Path, resume: bool = False) -> RunConfig:
-    train_code = {seed.code.replace('\r\n', '\n').strip() for seed in train_seeds}
-    if any(seed.code.replace('\r\n', '\n').strip() in train_code for seed in eval_seeds):
+    bundle_key = lambda s: (s.code.replace('\r\n', '\n').strip(), tuple((k, v.replace('\r\n', '\n').strip()) for k, v in s.siblings))
+    train_code = {bundle_key(seed) for seed in train_seeds}
+    if any(bundle_key(seed) in train_code for seed in eval_seeds):
```

---

## 3. Status of Unmerged Loft Branches in `~/git/creative`

Current `main` is `491918b89` (*Compact Loft RL run storage: WebP q95 beauty frames, gzip raw.json, scalar forward summaries, and clean native/target*). All 3 Nov 30 Loft branches forked from `main~1` (`1bca2c6ea`):

| Branch | Tip | vs `main` (`491918b89`) | What It Contains & Current Status |
|---|---|---|---|
| `data/main-loft-integration` | `8a6372139` | **1 behind / 14 ahead** | Merges `loft-v020-bs256` (`0bfce34e4`) + `data/loft-provenance` (`1d8f83e25`), adds `training/loft_reward_v2/environments_v2.jsonl` (386 rows → 336 eval-disjoint train prompts, 444 native tasks) & `configs/loft/broad-v020-expanded.jsonc`. **Stopped at concurrent main-code stop gate** when `491918b89` modified `judge.py`/`learner.py`/`render.py`/`rollout_export.py`/`tinker.py`. Needs rebase onto `491918b89` + `1b9e4a297`'s 512×512 frame repair. |
| `research/v1-seed-fanout-and-mg` | `8fe8239ac` | **1 behind / 11 ahead** | Adds legacy single-file `training/loft/fanout_seeds.py` (`codex exec` / `gpt-6.2-sol`), BS256 G=4 group-balance report, and 1-prompt Sol smoke fixture (`loft_0001`). **Superseded by `tools/fanout_loft_v1_seeds.py`**: old script forced single-file raw code and used `loft still --t 0` (1280×800 instead of mandatory 512×512). |
| `research/loft-v020-bs256` | `38433a17c` | **1 behind / 9 ahead** | Fixes `broad-v020` (124 seeds) reference frames (`1b9e4a297`) from 1280×800 stills to **512×512 WebP q95** (`loft clip --size 512x512`) so `same_as_seed` matches trainer renders, plus Free Mini v2 launch receipt (`38433a17c`). Unmerged; must be included when rebasing `broad-v020`. |

*Side note:* Two smaller orthogonal Loft branches also sit unmerged: `research/wire-sol-low-judge` (`e668c246e`, **0 behind / 1 ahead** of `main`, Dec 4 — wires frozen Sol low judge & configurable advantage SD floor) and `fix/loft-rl-convergence` (`39cbabcb4`, **25 behind / 1 ahead** — round-length normalization & completed-turn filtering).
