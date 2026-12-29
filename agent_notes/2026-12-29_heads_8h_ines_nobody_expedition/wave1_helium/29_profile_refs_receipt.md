# 29 — Multi-Angle Portrait & 90° Profile Reference Pack Receipt

> **Lane:** Helium-H29 (no code edits)  
> **Output Pack:** [`out/expedition_8h_heads/refs/`](file:///Users/nicholasbardy/git/loft/out/expedition_8h_heads/refs/) (**25 assets + README, 7,318,110 B / 6.98 MiB**, clean copies — originals untouched)  
> **Follows:** [`11_multiangle_ref_catalog.md`](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-29_heads_8h_ines_nobody_expedition/wave1_helium/11_multiangle_ref_catalog.md)

---

## 1. Local & Archive Gap Audit

| Flagged Gap (`Helium-H11`) | Local Check (`out/`, `agent_notes/`, `~/git/skyrim_max/`, `$HF_HOME`) | Resolution |
|---|---|---|
| **(a) `tauriel_portrait.png` archived on HF** | **Confirmed missing locally.** Not in `out/`, `agent_notes/`, `~/git/skyrim_max/`, or `${HF_HOME:-~/.cache/huggingface}/hub/`. Only present inside private HF dataset `Nbardy/archive-loft-out-campaign_12h_continuum_frontier` (rev `803030c124af44c4d5b40b17902d534ab339dba4`, bundle `campaign_12h_continuum_frontier-2026-12-29.tar.zst`, `2,869,870,298 B`, SHA-256 `4a84fccd20012317ca1c3841e8261efe4fd5312a639bdb77bb843eb6aaaac293`; see [`out/campaign_12h_continuum_frontier/RESTORE.md`](file:///Users/nicholasbardy/git/loft/out/campaign_12h_continuum_frontier/RESTORE.md)). Did **not** pull the 2.87 GB tarball (`df` shows 68 GiB free / 84% used). | Added real-photo actress anchor **`elf_actress_front_evangeline_lilly.jpg`** (Wikimedia Commons `CC BY-SA 2.0`, `1280×1280`) + existing internal Loft Tauriel renders (`epoch_3` 3/4, `epoch_4` profile) + [`ELF_REFERENCE_NOTES.md`](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-27_campaign_12h_continuum_frontier/references/ELF_REFERENCE_NOTES.md). |
| **(b) No true `90°` real human side-profile photo** | **Confirmed missing locally.** `out/reference_board/` tops out at `~45–60°` (`ref_human_beard_unsplash.jpg`). `~/git/skyrim_max/` contains only rendered WebPs (`2026-12-26-skin-round{1,6}-side-*.webp`, `target/face-profile.webp`), not real photos. | Fetched 3 license-clean Wikimedia Commons real profile photos into `06_side_profile_90deg/`, led by **`profile_90deg_female_blonder.jpg`** (true `90°` unoccluded color silhouette). |
| **(c) Elder female real photo** | None under `out/reference_board/`; only internal Loft render `h05_elder-78_s{0,1}.webp` under `out/campaign_5h_hacky_stunning/round_3/metal_live/`. | Fetched 2 license-clean Wikimedia Commons elder female portraits (`CC BY 2.0` frontal + `CC0` wrinkle/lentigo macro) into `05_elder_female/`. |

> **Provenance rule:** Real photographs (`01`–`06`), internal Loft renders (`internal_loft_*.webp`), and external CGI/engine screenshots (`07_external_cgi_benchmarks/`, including MetaHuman, Houdini, and `/tmp/ediz_nobody_repo/docs/{ages,eye}.jpg`) are strictly separated so blind evaluation plates never mix CGI with real ground truth.

---

## 2. Pack Manifest (`out/expedition_8h_heads/refs/`)

### `01_fair_male/` — Fair Male
| File | Res | Bytes | SHA-256 (12) | Type & Angle | Source / License |
|---|---:|---:|---|---|---|
| `fair_male_front_hemsworth.jpg` | `1280×1600` | 472,016 | `476aac3a725f` | `[REAL PHOTO]` `~5–10°` frontal, stubble, ear SSS | Local `out/reference_board/ref_human_fair_beard_smile.jpg` (R02) |
| `fair_male_34_unsplash.jpg` | `1280×853` | 186,385 | `c8e2e4e8ab14` | `[REAL PHOTO]` `~45–60°` right 3/4 (beanie) | Local `out/reference_board/ref_human_beard_unsplash.jpg` (R03) |
| `fair_male_macro_freckles_bw.jpg` | `1280×1811` | 474,861 | `1e658046b52e` | `[REAL PHOTO — B&W MACRO]` frontal pores/strays | Local `out/reference_board/ref_human_freckles_unsplash.jpg` (R04) |

### `02_dark_male_idris/` — Dark Male (Idris Elba)
| File | Res | Bytes | SHA-256 (12) | Type & Angle | Source / License |
|---|---:|---:|---|---|---|
| `dark_male_front_idris.jpg` | `1280×960` | 186,386 | `e972d80bb244` | `[REAL PHOTO]` `~0°` frontal, studio flash | Local `out/reference_board/ref_human_dark_skin.jpg` (R01) |
| `elba_hemsworth_multiangle_sheet.webp` | `1920×640` | 211,016 | `614dc6c46c9c` | `[REAL PHOTO SHEET]` 6×2 (6 Elba, 5 Hemsworth, `0–30°`) | Local `agent_notes/2026-12-27_campaign_12h_continuum_frontier/references/elba_hemsworth_multiangle_sheet.webp` |

### `03_elf_tauriel/` — Elf (Tauriel / Silvan)
| File | Res | Bytes | SHA-256 (12) | Type & Angle | Source / License |
|---|---:|---:|---|---|---|
| `elf_actress_front_evangeline_lilly.jpg` | `1280×1280` | 237,050 | `9ce2b223e768` | `[REAL PHOTO — ACTRESS]` `~0–5°` frontal, pores, flyaways, teeth, visible ear | Wikimedia Commons `File:Evangeline Lilly 2014 Comic Con 01 (cropped).jpg` (`CC BY-SA 2.0`, orig `2600×2600`) |
| `internal_loft_tauriel_34_epoch3.webp` | `1024×1024` | 206,738 | `fb83b194fdf4` | `[INTERNAL LOFT RENDER]` 3/4 view (not ground truth) | Local `agent_notes/2026-12-27_campaign_12h_continuum_frontier/epoch_3/plates/06_v02_tauriel_4_80ms_metal.webp` |
| `internal_loft_tauriel_profile_epoch4.webp` | `1024×1024` | 216,098 | `a3742acf7cfa` | `[INTERNAL LOFT RENDER]` `~90°` profile (not ground truth) | Local `agent_notes/2026-12-27_campaign_12h_continuum_frontier/epoch_4/plates/05_v03_tauriel_profile_7_39ms_metal.webp` |
| `ELF_REFERENCE_NOTES.md` | — | 1,308 | `75c9939885d1` | Anatomical notes extracted from archived `tauriel_portrait.png` | Local `agent_notes/2026-12-27_campaign_12h_continuum_frontier/references/ELF_REFERENCE_NOTES.md` |

### `04_scarred_orc/` — Scarred Orc / Creature (R09/R10 excluded; R07 omitted as low-res mood-only)
| File | Res | Bytes | SHA-256 (12) | Type & Angle | Source / License |
|---|---:|---:|---|---|---|
| `orc_front_lotr_practical.jpg` | `478×641` | 43,223 | `ccf1490db9cd` | `[PRACTICAL]` `~0–5°` frontal LOTR Mordor Orc | Local `out/reference_board/ref_lotr_orc.jpg` (R05) |
| `orc_34_uruk_hai_practical.jpg` | `447×685` | 30,002 | `6d3f0371aea0` | `[PRACTICAL]` `~25–30°` right 3/4 Uruk-hai, open jaw | Local `out/reference_board/ref_lotr_uruk_hai.jpg` (R06) |
| `troll_34_weta_statue.jpg` | `1280×1707` | 959,100 | `69d935b3fa95` | `[PRACTICAL STATUE]` `~30°` left 3/4 harsh sun | Local `out/reference_board/ref_weta_trolls.jpg` (R08) |

### `05_elder_female/` — Elder Female
| File | Res | Bytes | SHA-256 (12) | Type & Angle | Source / License |
|---|---:|---:|---|---|---|
| `elder_female_front_portrait.jpg` | `1280×1244` | 374,867 | `cbcef28e33b6` | `[REAL PHOTO]` `~0°` frontal, crow's feet, neck bands, ear SSS, gray wisps | Wikimedia Commons `File:A very beautiful old lady II (443738371).jpg` (`CC BY 2.0`, orig `1778×1728`) |
| `elder_female_macro_wrinkles.jpg` | `1280×851` | 279,937 | `305308514735` | `[REAL PHOTO — MACRO]` frontal deep creases, pores, lentigines | Wikimedia Commons `File:Close-up portrait of an old woman.jpg` (`CC0`, orig `3008×2000`) |
| `internal_loft_elder78_s0.webp` | `1024×1024` | 168,038 | `f653864f56f6` | `[INTERNAL LOFT RENDER]` prior elder-78 baseline (not ground truth) | Local `out/campaign_5h_hacky_stunning/round_3/metal_live/h05_elder-78_s0.webp` |

### `06_side_profile_90deg/` — Real Human Side-Profile Anchor Pack
| File | Res | Bytes | SHA-256 (12) | Type, Angle & Caveats | Source / License |
|---|---:|---:|---|---|---|
| `profile_90deg_female_blonder.jpg` | `1280×1280` | 305,881 | `909949fabf24` | `[REAL PHOTO — PRIMARY 90°]` True `90°` right profile, unoccluded forehead/cornea/nose/lips/chin/neck, soft neutral light. *Caveat: bob hair covers pinna.* | Wikimedia Commons `File:Blonder 4 (8457455176).jpg` (`CC BY-SA 2.0`, orig `2903×2903`) |
| `profile_85deg_elder_cardenal.jpg` | `1280×1927` | 430,415 | `997f9714dbd7` | `[REAL PHOTO]` `~85°` downward-pitch profile, sharp pores, nose SSS, vellus, white beard. *Caveat: beret + glasses.* | Wikimedia Commons `File:Ernesto Cardenal a la Chascona.jpg` (`CC BY-SA 4.0`, orig `2848×4288`) |
| `profile_75deg_male_haber.jpg` | `1280×1216` | 374,051 | `e0cee1ac6083` | `[REAL PHOTO]` `~75°` left profile, **ear (pinna) visible**, parted mouth. *Caveat: headband, high-ISO night grain.* | Wikimedia Commons `File:CINvLOU 2018-04-07 - Daniel Haber (41600260562) (cropped).jpg` (`CC BY 2.0`, orig `1829×1738`) |

### `07_external_cgi_benchmarks/` — Isolated `[CGI REF]` Row (`README.txt` included)
| File | Res | Bytes | SHA-256 (12) | Source |
|---|---:|---:|---|---|
| `cgi_metahuman_female_front.jpg` | `1920×1080` | 331,289 | `f36fb4d9e154` | `out/character-lab/comparison/refs/1.jpg` (M01) |
| `cgi_metahuman_34_low_male.jpg` | `1400×788` | 215,231 | `5c326ee0acbd` | `out/character-lab/comparison/refs/6.jpg` (M02) |
| `cgi_houdini_90deg_clay_braid.jpg` | `1920×1080` | 586,080 | `21f14087dd68` | `out/character-lab/comparison/refs/9.jpg` (M04) |
| `cgi_metahuman_eye_macro.jpg` | `1920×1080` | 427,261 | `3138eb0b1445` | `out/character-lab/comparison/refs/16.jpg` (M05) |
| `cgi_metahuman_dark_male_front.jpg` | `1920×1080` | 307,233 | `d3374d062c79` | `out/character-lab/comparison/refs/19.jpg` (M07) |
| `cgi_nobody_ages.jpg` | `1600×840` | 161,118 | `4257377dded5` | `/tmp/ediz_nobody_repo/docs/ages.jpg` (Nobody WebGL) |
| `cgi_nobody_eye.jpg` | `1080×720` | 132,526 | `96d63513ab64` | `/tmp/ediz_nobody_repo/docs/eye.jpg` (Nobody WebGL) |

---

## 3. Optional Future Restore (Only If Film Still `tauriel_portrait.png` Needed)

To pull the archived `2.87 GB` `campaign_12h_continuum_frontier` bundle solely for `references/elf/tauriel_portrait.png`, run the command in [`out/campaign_12h_continuum_frontier/RESTORE.md`](file:///Users/nicholasbardy/git/loft/out/campaign_12h_continuum_frontier/RESTORE.md) and extract only that member (skipping full extraction to save disk).
