# 11 — Multi-Angle Portrait & Creature Reference Catalog

> **Lane:** Helium-H11 (READ-ONLY on code)  
> **Scope scanned:** `out/`, `agent_notes/`, `docs/` (plus `design_docs/screen_studies/` for legacy Uruk renders; `target/` skipped)  
> **Purpose:** Verified on-disk manifest of real photos, practical sculpts, CGI/MetaHuman benchmarks, and multi-angle sheets with exact resolutions, estimated yaw/pitch angles, SHA-256 prefixes, quality caveats, and ready-to-use `1:1` crop boxes `[x0, y0, x1, y1]` for blind visual evaluation plates.

---

## 0. Executive Summary & Missing-Asset Alerts

- **Real photographic / practical creature references on disk:** **10** standalone images under `out/reference_board/` (**8 usable** for head/skin/creature eval; **2 disqualified** as head refs) + **1** `6×2` multi-angle contact sheet (`agent_notes/2026-12-27_campaign_12h_continuum_frontier/references/elba_hemsworth_multiangle_sheet.webp`, 11 populated tiles: 6 Idris Elba, 5 Chris Hemsworth).
- **CGI / UE5 MetaHuman / Houdini comparison references on disk:** **9** full-res screenshots under `out/character-lab/comparison/refs/` (plus 7 low-res `384×216` `inspect*.jpg` thumbnails). These are **NOT** real photos—tag as `[CGI REF]` in blind plates.
- **Tauriel / Elf photo reference — MISSING FROM DISK:** `agent_notes/2026-12-27_campaign_12h_continuum_frontier/references/ELF_REFERENCE_NOTES.md` cites `out/campaign_12h_continuum_frontier/references/elf/tauriel_portrait.png`, which is no longer present locally. The entire `out/campaign_12h_continuum_frontier/` directory was archived to private Hugging Face (`Nbardy/archive-loft-out-campaign_12h_continuum_frontier`, rev `803030c124af44c4d5b40b17902d534ab339dba4`, bundle `campaign_12h_continuum_frontier-2026-12-29.tar.zst`, `2.87 GB`; see `out/campaign_12h_continuum_frontier/RESTORE.md`).
- **Inés / Nobody comparison screenshots — NOT PRESENT** under `out/`, `agent_notes/`, or `docs/`. Only markdown audits exist in `agent_notes/2026-12-28_nobody_deep_study/`; `05_astra_ultra_architecture_and_gap_audit.md:257` references external `/tmp/ediz_nobody_repo/docs/{ages,eye}.jpg` outside this repo.
- **Other archived head directories:** `out/face/ARCHIVED_TO_HF.md` (`Nbardy/archive-cold-repos-2026-11`), `out/vertical_9_head/RESTORE.md` (`Nbardy/archive-loft-out-vertical_9_head`), `out/bram-review/RESTORE.md`, and `out/kpop*/ARCHIVED_TO_HF.md`.

---

## 1. Real Human & Creature Photographic / Practical References (`out/reference_board/`)

All coordinates are `[x0, y0, x1, y1]` pixel boxes (`x1 - x0 == y1 - y0`, verified inside image bounds).

| ID | Path | Res (`W×H`) | Bytes | SHA-256 (12) | Subject & Angle | Eval Suitability / Caveats | Recommended 1:1 Crops (`[x0, y0, x1, y1]`) |
|---|---|---:|---:|---|---|---|---|
| **R01** | `out/reference_board/ref_human_dark_skin.jpg` | `1280×960` | 186,386 | `e972d80bb244` | **Idris Elba** (Berlinale press portrait). Frontal `~0°` yaw, `~0°` pitch, neutral-slight smile, closed lips, salt-and-pepper beard, tight coiled hair. | **PRIMARY — Dark Skin / Groom / Eye.** Crisp studio flash, clean blue backdrop. | Head+neck `720²`: `[280, 20, 1000, 740]`<br>Tight face `460²`: `[410, 200, 870, 660]`<br>Eye/nose `320²`: `[480, 290, 800, 610]` |
| **R02** | `out/reference_board/ref_human_fair_beard_smile.jpg` | `1280×1600` | 472,016 | `476aac3a725f` | **Chris Hemsworth** (AMC press portrait). Near-frontal `~5–10°` yaw (looking slightly viewer-right), slight tilt, parted lips, stubble, backlit red ear SSS. | **PRIMARY — Fair Skin / Stubble / Ear SSS.** Hand + AMC mic occlude lower chin/neck below `y≈912`. | Head+ears (above mic) `760²`: `[270, 150, 1030, 910]`<br>Eye/ear-SSS macro `500²`: `[340, 260, 840, 760]`<br>Full portrait `1280²`: `[0, 0, 1280, 1280]` |
| **R03** | `out/reference_board/ref_human_beard_unsplash.jpg` | `1280×853` | 186,385 | `c8e2e4e8ab14` | **Unsplash bearded man** in beanie on stairwell. `~45–60°` right 3/4 profile, neutral gaze, soft ambient daylight. | **SECONDARY — 3/4 Profile Silhouette.** Film grain, low contrast, head is small (`~280px`); beanie hides hair. | Tight head `280²`: `[415, 0, 695, 280]`<br>Head+torso `560²`: `[280, 0, 840, 560]` |
| **R04** | `out/reference_board/ref_human_freckles_unsplash.jpg` | `1280×1811` | 474,861 | `1e658046b52e` | **Unsplash monochrome macro** (single eye, nose tip, lips, freckles, loose stray hair strands). Frontal `~0°` yaw. | **MACRO — Contrast / Stray Hair / Freckles Only.** **B&W** (no albedo/chroma/SSS comparison). | Eye+freckles `900²`: `[0, 0, 900, 900]`<br>Eye-to-mouth macro `1280²`: `[0, 140, 1280, 1420]` |
| **R05** | `out/reference_board/ref_lotr_orc.jpg` | `478×641` | 43,223 | `ccf1490db9cd` | **LOTR Mordor Orc** (practical prosthetic + armor). Frontal `~0–5°` yaw, slight head tilt, snarling teeth, mottled ash/blue paint, wispy hairline. | **PRIMARY — Orc Prosthetic / Teeth / Paint.** Modest resolution (`478×641`); fine for patch & silhouette plates. | Head `360²`: `[40, 45, 400, 405]`<br>Bust `478²`: `[0, 20, 478, 498]` |
| **R06** | `out/reference_board/ref_lotr_uruk_hai.jpg` | `447×685` | 30,002 | `6d3f0371aea0` | **LOTR Uruk-hai** (practical prosthetic). `~25–30°` right 3/4 yaw, roaring open mouth, white handprint warpaint, dark long dreadlocks. | **PRIMARY — Uruk-hai / Oral Cavity / Warpaint.** Modest resolution (`447×685`). | Head `360²`: `[75, 90, 435, 450]`<br>Bust `447²`: `[0, 75, 447, 522]` |
| **R07** | `out/reference_board/ref_lotr_cave_troll.jpg` | `385×258` | 20,491 | `4b105b21cfa0` | **LOTR Cave Troll** (film frame). `~15–20°` left 3/4 close-up, roaring open jaw, cool blue-slate cavernous lighting. | **LOW-RES — Cave Troll Expression / Color Mood.** Only `385×258`; do **not** use for micro-pore eval. | Full head `258²`: `[40, 0, 298, 258]` |
| **R08** | `out/reference_board/ref_weta_trolls.jpg` | `1280×1707` | 959,100 | `69d935b3fa95` | **Weta Workshop outdoor Troll statue**. `~30°` left 3/4 full-body under harsh direct sunlight. | **SECONDARY — Brow/Neck/Rock-Skin Sculpt.** Direct outdoor sun; use for gross shape & deep crevice folds only. | Head `320²`: `[360, 490, 680, 810]`<br>Upper torso `760²`: `[220, 440, 980, 1200]` |
| **R09** | `out/reference_board/ref_orc_grunt_3d.jpg` | `1024×1538` | 235,080 | `b7f7ec4b054d` | Stylized **World of Warcraft fan art** (full body green orc with axe). | **DISQUALIFIED for photoreal head eval.** Stylized illustration; tiny head. | — |
| **R10** | `out/reference_board/ref_orc_practical_1.jpg` | `1280×1792` | 501,444 | `29aba8d4e4bc` | **Human cosplayer** in WoW orc armor (unpainted human face, no prosthetics). | **DISQUALIFIED for orc head eval.** Misnamed file—no orc face/makeup. | — |

---

## 2. Multi-Angle Human Sheet (`elba_hemsworth_multiangle_sheet.webp`)

- **Path:** `agent_notes/2026-12-27_campaign_12h_continuum_frontier/references/elba_hemsworth_multiangle_sheet.webp`
- **Resolution:** `1920×640` (`211,016` bytes, SHA-256 `614dc6c46c9c`)
- **Layout:** `6` columns × `2` rows, each cell `320×320` (bottom `~20px` is caption strip → usable photo area `320×300`). Bottom-right cell `(col=5, row=1)` is blank.
- **Note:** Small tile resolution (`≤300px` photo height). Use these for **multi-angle identity, jawline, smile shape, and ear-placement checks**, paired with full-res `R01`/`R02` for skin/eye detail.

| Tile | Grid `(col,row)` | Cell Box (`320×300`) | Subject, Framing & Approx Angle | Eval Note / Tight 1:1 Head Crop |
|---|---|---|---|---|
| `elba_01_venice.jpg` | `(0,0)` | `[0, 0, 320, 300]` | Idris Elba, full body, `~0°` front | Face too small for head plate (red-carpet silhouette only). |
| `elba_02_sxsw1.jpg` | `(1,0)` | `[320, 0, 640, 300]` | Idris Elba, chest-up, `~10°` 3/4, open smile | Harsh magenta stage spill. Head `140²`: `[380, 40, 520, 180]`. |
| `elba_03_sxsw2.jpg` | `(2,0)` | `[640, 0, 960, 300]` | Idris Elba, chest-up, `~5°` front, closed smile | Magenta backlight rim. Head `150²`: `[710, 25, 860, 175]`. |
| `elba_04_sxsw3.jpg` | `(3,0)` | `[960, 0, 1280, 300]` | Idris Elba, chest-up, `~10–15°` smile | Soft front fill. Head `150²`: `[1025, 20, 1175, 170]`. |
| `elba_05_dynamite21.jpg` | `(4,0)` | `[1280, 0, 1600, 300]` | Idris Elba, torso-up, `~0°` front teeth grin | Clean neutral light. Head `130²`: `[1375, 10, 1505, 140]`. |
| **`elba_06_dynamite61.jpg`** | `(5,0)` | `[1600, 0, 1920, 300]` | Idris Elba, head-shoulders, **`~15–20°` right 3/4 grin** | **Best Elba multi-angle head tile.** Tight `160²`: `[1675, 5, 1835, 165]`. |
| `hemsworth_01.jpg` | `(0,1)` | `[0, 320, 320, 620]` | Chris Hemsworth, Comic-Con seated, `~10–15°` right 3/4 | Mic near mouth. Head `160²`: `[80, 325, 240, 485]`. |
| `hemsworth_02.jpg` | `(1,1)` | `[320, 320, 640, 620]` | Chris Hemsworth, Comic-Con seated, `~10°` right 3/4 | Slight gaze shift vs `01`. Head `160²`: `[400, 325, 560, 485]`. |
| `hemsworth_03.jpg` | `(2,1)` | `[640, 320, 960, 620]` | Chris Hemsworth, laughing, hand on chin | Occluded jaw (expression check only). |
| `hemsworth_04.jpg` | `(3,1)` | `[960, 320, 1280, 620]` | Chris Hemsworth, standing mid-shot, `~5°` front | Face small (posture/silhouette only). |
| **`hemsworth_05.jpg`** | `(4,1)` | `[1280, 320, 1600, 620]` | Chris Hemsworth, head-shoulders, **`~25–30°` left 3/4 smile** | **Best Hemsworth multi-angle head tile.** Tight `220²`: `[1300, 330, 1520, 550]`. |

---

## 3. CGI / MetaHuman / Houdini Benchmark Screenshots (`out/character-lab/comparison/refs/`)

> **IMPORTANT:** All 9 images below are **engine/DCC screenshots**, NOT photographs. Use only as **AAA CGI target benchmarks** (labelled `[CGI REF]` so blind judges do not confuse them with real photos). Seven `384×216` thumbnails (`inspect{6,8,9,16,18,19,23}.jpg`) duplicate these files and are omitted.

| ID | Path | Res (`W×H`) | Bytes | SHA-256 (12) | Subject & Angle | Clean 1:1 Crop (UI Excluded) |
|---|---|---:|---:|---|---|---|
| **M01** | `out/character-lab/comparison/refs/1.jpg` | `1920×1080` | 331,289 | `f36fb4d9e154` | MetaHuman Animator female, `~0–5°` front, green eyes, soft teal studio. *(PiP webcam actor on right edge.)* | `[440, 0, 1520, 1080]` (`1080²`, excludes PiP) |
| **M02** | `out/character-lab/comparison/refs/6.jpg` | `1400×788` | 215,231 | `5c326ee0acbd` | MetaHuman male, **`~25–30°` right 3/4 low angle**, mustache/goatee, neck wrinkles. | `[334, 0, 1122, 788]` (`788²`) |
| **M03** | `out/character-lab/comparison/refs/8.jpg` | `1920×1080` | 483,483 | `c3b2ac3407f8` | MetaHuman diagonal split: wireframe/displacement ear-eye → topology → shaded skin/stubble. | `[560, 0, 1640, 1080]` (`1080²`) |
| **M04** | `out/character-lab/comparison/refs/9.jpg` | `1920×1080` | 586,080 | `21f14087dd68` | Houdini FX 20.5 braid groom: `90°` left side profile + `~35°` 3/4 view (gray clay head). | Side `960²`: `[0, 120, 960, 1080]`<br>3/4 `720²`: `[1200, 180, 1920, 900]` |
| **M05** | `out/character-lab/comparison/refs/16.jpg` | `1920×1080` | 427,261 | `3138eb0b1445` | UE5 viewport eye/brow macro (pores, corneal glint, brow cards, neutral gray). | `[460, 160, 1180, 880]` (`720²`, UI stripped) |
| **M06** | `out/character-lab/comparison/refs/18.jpg` | `1920×1080` | 419,051 | `c785cfdc8c9d` | UE5 Live Link bald male, **`~15°` yaw**, open-mouth shout (oral cavity/teeth/tongue). | `[260, 110, 920, 770]` (`660²`, UI stripped) |
| **M07** | `out/character-lab/comparison/refs/19.jpg` | `1920×1080` | 307,233 | `d3374d062c79` | MetaHuman dark-skinned male, `~5°` front, tight curls/fade, warm key / city bokeh. | `[574, 0, 1654, 1080]` (`1080²`) |
| **M08** | `out/character-lab/comparison/refs/23.jpg` | `1920×1080` | 615,560 | `9c197a6b1d04` | MetaHuman East Asian male, `~0–5°` front, hand on chin, studio gray, freckle/pore detail. | `[0, 0, 1080, 1080]` (`1080²`) |
| **M09** | `out/character-lab/comparison/refs/beard.jpg` | `818×512` | 58,757 | `58c1618a23b7` | MetaHuman Creator (`metahuman_014`), `~0°` front, receding hairline + goatee. | `[270, 0, 750, 480]` (`480²`, UI stripped) |

---

## 4. Existing Loft Renders & Calibration Boards (Internal Baselines, Not External Ground Truth)

Keep these separate from Section 1–3 external references so blind evaluations never conflate prior Loft renders with real ground truth.

### 4.1 Saved Reference-vs-Loft Calibration Boards
- `agent_notes/2026-12-26_character_engine_master/paper_figures/plates/23_m09_vs_reference_calibration.webp` (`1760×1360`) — M09 vs Hemsworth / Elba / Weta Troll.
- `agent_notes/2026-12-26_character_engine_master/paper_figures/plates/33_wave_a2_dark_elba_diagnosis.webp` (`2460×1480`) — Dark Elba diagnosis board.
- `agent_notes/2026-12-26_character_engine_master/paper_figures/plates/37_wave_a4_seven_references_evidence.webp` (`1980×2550`) — Patch luma/span comparison vs all 7 `reference_board` refs.
- `agent_notes/2026-12-26_character_engine_master/paper_figures/plates/50_wave_c4_m12_vs_7_references_board.webp` (`2480×3190`) — M12 vs 7 refs scorecard.
- `agent_notes/2026-12-26_character_engine_master/paper_figures/plates/52_m12_5_hero_showcase_metal.webp` (`2118×1178`) — M12.5 5-hero + 1:1 eye/oral showcase.
- `out/tier_pyramid_v1/metal_live/SIDE_BY_SIDE_ELBA.webp` (`1316×1416`) & `SIDE_BY_SIDE_FAIR_58.webp` (`1316×1416`) & `SIDE_BY_SIDE_1TO1_MACROS.webp` (`2108×1160`) — Tier-0 vs Tier-1+2+3 live Metal baseline.

### 4.2 High-Res (`1024×1024`) Prior Loft Multi-Angle & Character Plates
- **Campaign 12h plates** (`agent_notes/2026-12-27_campaign_12h_continuum_frontier/`):
  - Elba: `epoch_1/plates/{02_a02_elba_metal,03_a02_b02_elba_metal,08_f02_elba_8_7ms_metal}.webp`, `epoch_2/plates/06_m13_elba_metal.webp`, `epoch_3/plates/{13_b05_elba_volume_10_45ms_metal,14_b06_elba_curves_14_12ms_metal}.webp`, `epoch_4/plates/01_e06_elba_7_94ms_metal.webp` (`~20°` 3/4 grin).
  - Hemsworth: `epoch_4/plates/02_e06_hemsworth_7_82ms_metal.webp` (`~20°` 3/4).
  - Tauriel / Silvan Elf (only Loft renders remain locally): `epoch_2/plates/09_m13_silvan_elf_metal.webp`, `epoch_3/plates/{06_v02_tauriel_4_80ms_metal,07_v02_tauriel_profile_metal}.webp`, `epoch_4/plates/05_v03_tauriel_profile_7_39ms_metal.webp` (`~90°` profile!).
  - Orc / Uruk-hai: `epoch_1/plates/04_a02_uruk_metal.webp`, `epoch_2/plates/{07_m13_mordor_metal,08_m13_uruk_metal}.webp`.
- **Campaign 5h stylized/multi-view renders** (`out/campaign_5h_hacky_stunning/round_{3,4}/metal_live/`): `h05_elba_s{0,1}.webp`, `h05_uruk_orc_s{0,1}.webp`, `h05_woman_s{0,1}.webp`, `h05_silvanelf_s{0,1}.webp`, `h05_elder-78_s{0,1}.webp` (all `1024×1024`).
- **Legacy Uruk & Showcase**: `design_docs/screen_studies/uruk.webp` (`1200×1440`), `uruk-clay.webp` (`780×840`), `uruk-progress.webp` (`1215×446`), `docs/showcase/gnm_face_beta.webp` (`1600×793`), `docs/showcase/gnm_bioskin_multiscale.webp` (`1380×1076`).

---

## 5. Blind Visual Evaluation Plate Recommendations

1. **Primary Photoreal Identity Pair (Frontal `0–10°`):** `R01` (`ref_human_dark_skin.jpg` `[280,20,1000,740]`) + `R02` (`ref_human_fair_beard_smile.jpg` `[270,150,1030,910]`).
2. **Multi-Angle Yaw Stress Set (`15–60°`):** `elba_06_dynamite61.jpg` (`[1675,5,1835,165]`), `hemsworth_05.jpg` (`[1300,330,1520,550]`), and `R03` (`ref_human_beard_unsplash.jpg` `[415,0,695,280]`). *(Gap: no true `90°` real human profile photo is currently on disk!)*
3. **Creature Set:** `R05` (`ref_lotr_orc.jpg` `[40,45,400,405]`), `R06` (`ref_lotr_uruk_hai.jpg` `[75,90,435,450]`), `R08` (`ref_weta_trolls.jpg` `[360,490,680,810]`). Exclude `R09`/`R10`; keep `R07` mood-only.
4. **AAA CGI Parity Anchor (separate `[CGI REF]` row):** `M01` (female frontal), `M02` (3/4 low angle), `M05` (eye macro), `M07` (dark skin frontal), `M08` (fair/East Asian studio).
5. **Known Blind-Eval Gaps to Fill (if fetching/restoring later):** (a) restore `tauriel_portrait.png` from HF bundle `campaign_12h_continuum_frontier-2026-12-29.tar.zst`, (b) add real `90°` human side-profile photo, (c) optionally copy `nobody`/`ines` public reference plates locally if side-by-side comparison is requested (do **not** mix into real-photo row).
