#!/usr/bin/env python3
"""Index gold/silver Loft traces and corrective SFT packs from out/tinker_rollouts/.

Appends idempotent `external-trace` rows into `training/traces/manifest.jsonl`
for all gold/silver Loft rollout traces and curated Turn-1->Turn-2 corrective
rewrites, while skipping explicitly lower-quality drafts (`draft_lower_quality`)
and documented failed regressions (`stage5_iq_edges_and_folds_astra`, stages 1-3).
"""
from __future__ import annotations

import hashlib
import json
from pathlib import Path

REPO = Path(__file__).resolve().parents[1]
MANIFEST = REPO / "training/traces/manifest.jsonl"
ROOT = REPO / "out/tinker_rollouts"

# Curated ingestion table: (relative_path_under_out_tinker_rollouts, model, study_id, quality_label, curated)
GOLD_ENTRIES: list[tuple[str, str, str, str, bool]] = [
    # Flagship GPT-6.3 Astra gold AAA Loft traces
    ("war_rhino_v10_loop/traces/war_rhino_v10_10step_loop_gpt_6_3_astra_medium.jsonl",
     "gpt-6.3-astra", "tinker_war_rhino_v10_loop",
     "gold flagship AAA Loft rollout — War-Rhino Master v10 12-step adaptive sculpt/shader/reflect loop, 4D stride, creature_continuum stdlib", False),
    ("war_rhino_v9_best/traces/war_rhino_v9_best_gpt_6_3_astra_medium.jsonl",
     "gpt-6.3-astra", "tinker_war_rhino_v9_best",
     "gold flagship AAA Loft rollout — War-Rhino Master v9 unified continuous body SDF, conformal war gear, photorealistic hide/horn/feet", False),
    ("astra63_3arm_rhino_study/traces/arm1_photoreal_resume_gpt_6_3_astra.jsonl",
     "gpt-6.3-astra", "tinker_astra63_3arm_arm1_photoreal",
     "gold flagship AAA Loft rollout — National-Geographic photorealistic rhino resume in Loft", False),
    ("astra63_3arm_rhino_study/traces/arm2_v8_hybrid_fork_gpt_6_3_astra.jsonl",
     "gpt-6.3-astra", "tinker_astra63_3arm_arm2_v8_hybrid",
     "gold flagship AAA Loft rollout — hybrid silhouette + War-Rhino v8 gear merge in Loft", False),
    ("astra63_3arm_rhino_study/traces/arm3_blender_cycles_anything_gpt_6_3_astra.jsonl",
     "gpt-6.3-astra", "tinker_astra63_3arm_arm3_blender_control",
     "gold clean-room 3D reference — GPT-6.3-Astra Blender Cycles photorealistic rhino", False),
    ("astra63_eval_v8/traces/siege_behemoth_v8_gpt_6_3_astra_medium.jsonl",
     "gpt-6.3-astra", "tinker_astra63_siege_behemoth_v8",
     "gold AAA Loft rollout — clean-slate pure-analytic Basalt Siege-Behemoth v8 (max L=2.50)", False),
    ("astra63_eval_v8/traces/war_rhino_v8_gpt_6_3_astra_medium.jsonl",
     "gpt-6.3-astra", "tinker_astra63_war_rhino_v8",
     "gold AAA Loft rollout — open-ended upgrade of War-Rhino v7.3 to v8", False),
    ("astra63_eval_v8/traces/zeroshot_rhino_gpt_6_3_astra_medium.jsonl",
     "gpt-6.3-astra", "tinker_astra63_zeroshot_rhino",
     "gold AAA Loft rollout — zero-shot War-Rhino in Loft", False),

    # Gold GPT-6.2 Astra Loft stdlib & War-Rhino v7 progression
    ("war_rhino_v7_master/traces/war_rhino_master_v7_astra_medium.jsonl",
     "gpt-6.2-astra", "tinker_war_rhino_v7_master",
     "gold unified Loft rollout — War-Rhino Master v7 combining 5 analytical stdlib modules", False),
    ("war_rhino_v7_master/traces/war_rhino_v7_1_horn_foot_light_astra_medium.jsonl",
     "gpt-6.2-astra", "tinker_war_rhino_v7_1_horn_foot_light",
     "gold Loft rollout — War-Rhino v7.1 horn, foot anatomy, and lighting polish", False),
    ("war_rhino_v7_master/traces/war_rhino_v7_2_multilayer_skin_foot_astra_medium.jsonl",
     "gpt-6.2-astra", "tinker_war_rhino_v7_2_multilayer_skin",
     "gold Loft rollout — War-Rhino v7.2 multilayer skin and foot detail", False),
    ("war_rhino_v7_master/traces/war_rhino_v7_3_profile_bandlimit_aa_astra_medium.jsonl",
     "gpt-6.2-astra", "tinker_war_rhino_v7_3_bandlimit_aa",
     "gold Loft rollout — War-Rhino v7.3 Black Rhino profile, ray-cone bandlimiting, Toksvig roughness, silhouette AA", False),
    ("war_rhino_v7_stdlib_branches/traces/01_blubber_folds_astra_medium.jsonl",
     "gpt-6.2-astra", "tinker_stdlib_01_blubber_folds",
     "gold Loft stdlib research — analytical soft_tissue / dermal fold module (0 LOC in crates/)", False),
    ("war_rhino_v7_stdlib_branches/traces/02_gear_fit_physics_astra_medium.jsonl",
     "gpt-6.2-astra", "tinker_stdlib_02_gear_fit_physics",
     "gold Loft stdlib research — analytical conformal gear_fit module (0 gear intersections)", False),
    ("war_rhino_v7_stdlib_branches/traces/03_anisotropic_skin_morph_astra_medium.jsonl",
     "gpt-6.2-astra", "tinker_stdlib_03_anisotropic_skin",
     "gold Loft stdlib research — analytical anisotropic_dermis skin morph module", False),
    ("war_rhino_v7_stdlib_branches/traces/04_fold_colorization_voronoi_astra_medium.jsonl",
     "gpt-6.2-astra", "tinker_stdlib_04_fold_colorization",
     "gold Loft stdlib research — dermal_color Voronoi fold colorization module", False),
    ("war_rhino_v7_stdlib_branches/traces/05_continuum_skin_4d_astra_medium.jsonl",
     "gpt-6.2-astra", "tinker_stdlib_05_continuum_skin_4d",
     "gold Loft stdlib research — 4D continuum_skin stride-coupled module", False),
    ("war_animals_crappy_to_pretty_good/traces/stage6_pure_traced_dynamic_boundaries_rhino_astra.jsonl",
     "gpt-6.2-astra", "tinker_war_animals_stage6_traced_rhino",
     "gold Loft breakthrough — pure Traced SDF + dynamic boundary joins War-Rhino", False),
    ("stormwall_armies_astra_v4/traces/war_animals_astra_v4_medium.jsonl",
     "gpt-6.2-astra", "tinker_stormwall_astra_v4",
     "gold Loft rollout — War Animals v4 clean-slate anatomy and monumental low camera", False),
    ("heron_aaa/raw_session.jsonl",
     "gpt-6.2-astra", "tinker_heron_aaa",
     "silver verified iterative Loft look-dev and sculpt trajectory (Heron AAA)", False),

    # Gold/silver GPT-6.2 Sol & Opus 5.5 Stormwall Loft rollouts (stage-labeled & persona-quarantined)
    ("stormwall_armies_shape_aware_v3/traces/stdlib_shape_detail_sol.jsonl",
     "gpt-6.2-sol", "tinker_stormwall_v3_stdlib_shape_detail",
     "gold Loft stdlib rollout — 7 stdlib::sdf::shape_detail helpers", False),
    ("stormwall_armies_shape_aware_v3/traces/war_animals_shape_aware_v3_sol.jsonl",
     "gpt-6.2-sol", "tinker_stormwall_v3_war_animals",
     "gold Pass-3 raymarched shape-aware Loft upgrade (5 adaptive visual-reflection steps)", False),
    ("stormwall_armies_reflect_v2/traces/vanguard_general_sol_reflect_v2.jsonl",
     "gpt-6.2-sol", "tinker_stormwall_v2_vanguard_general_sol",
     "Pass-2 adaptive visual reflection Loft rollout (upgrading frozen Pass-1 blind draft)", False),
    ("stormwall_armies_reflect_v2/traces/vanguard_heroes_sol_reflect_v2.jsonl",
     "gpt-6.2-sol", "tinker_stormwall_v2_vanguard_heroes_sol",
     "Pass-2 adaptive visual reflection Loft rollout (upgrading frozen Pass-1 blind draft)", False),
    ("stormwall_armies_reflect_v2/traces/war_animals_sol_reflect_v2.jsonl",
     "gpt-6.2-sol", "tinker_stormwall_v2_war_animals_sol",
     "Pass-2 adaptive visual reflection Loft rollout (upgrading frozen Pass-1 blind draft)", False),
    ("stormwall_armies_reflect_v2/traces/citadel_general_opus55_reflect_v2.jsonl",
     "claude-opus-5-5", "tinker_stormwall_v2_citadel_general_opus",
     "Pass-2 adaptive visual reflection Loft rollout (Opus 5.5, quarantined under Opus persona)", False),
    ("stormwall_armies_reflect_v2/traces/citadel_heroes_opus55_reflect_v2.jsonl",
     "claude-opus-5-5", "tinker_stormwall_v2_citadel_heroes_opus",
     "Pass-2 adaptive visual reflection Loft rollout (Opus 5.5, quarantined under Opus persona)", False),
    ("stormwall_armies_sculpt_v1/traces/codex_sol_vanguard_heroes.jsonl",
     "gpt-6.2-sol", "tinker_stormwall_v1_vanguard_heroes_sol",
     "Pass-1 blind first draft in Loft — A decent model makes a first pass given concept art", False),
    ("stormwall_armies_sculpt_v1/traces/codex_sol_war_animals.jsonl",
     "gpt-6.2-sol", "tinker_stormwall_v1_war_animals_sol",
     "Pass-1 blind first draft in Loft — A decent model makes a first pass given concept art", False),
    ("stormwall_armies_sculpt_v1/traces/codex_sol_war_machines_and_blocks.jsonl",
     "gpt-6.2-sol", "tinker_stormwall_v1_war_machines_sol",
     "Pass-1 blind first draft in Loft — A decent model makes a first pass given concept art", False),
    ("stormwall_armies_sculpt_v1/traces/opus55_citadel_general_and_units.jsonl",
     "claude-opus-5-5", "tinker_stormwall_v1_citadel_general_opus",
     "Pass-1 blind first draft in Loft — A decent model makes a first pass given concept art", False),
    ("stormwall_armies_sculpt_v1/traces/opus55_citadel_heroes.jsonl",
     "claude-opus-5-5", "tinker_stormwall_v1_citadel_heroes_opus",
     "Pass-1 blind first draft in Loft — A decent model makes a first pass given concept art", False),
    ("stormwall_armies_sculpt_v1/traces/opus55_vanguard_general_and_units.jsonl",
     "claude-opus-5-5", "tinker_stormwall_v1_vanguard_general_opus",
     "Pass-1 blind first draft in Loft — A decent model makes a first pass given concept art", False),

    # Curated gold multi-turn corrective Loft rewrites (Turn 1 bad/bespoke masked=0, Turn 2 gold=1)
    ("bespoke_to_loft_wireframe_rewrite/sft_multiturn_example.jsonl",
     "gemini-4-neon-high", "tinker_corrective_bespoke_to_loft_wireframe",
     "gold curated corrective Loft rewrite (Turn 1 bespoke Python masked; Turn 2 is 70 LOC Loft stdlib gold)", True),
    ("audio_rust_to_loft_cpu_rewrite/sft_multiturn_example.jsonl",
     "gemini-4-neon", "tinker_corrective_audio_rust_to_loft_cpu",
     "gold curated corrective Loft rewrite (Turn 1 Rust shortcut masked; Turn 2 is native .loft --cpu 3D FDTD gold)", True),
    ("obsidian_golem_face_critique_rewrite/sft_multiturn_examples.jsonl",
     "gemini-4-neon", "tinker_corrective_obsidian_golem_critique",
     "gold curated visual corrective Loft rewrites (Turn 1 flawed drafts masked; Turn 2 user-locked gold)", True),
]


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as fh:
        for chunk in iter(lambda: fh.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def main() -> int:
    existing = [json.loads(l) for l in MANIFEST.open() if l.strip()]
    existing_paths = {r.get("transcript") for r in existing}
    existing_ids = {r.get("study_id") for r in existing}

    added = 0
    skipped = 0
    new_rows = []
    for rel, model, study_id, qlabel, curated in GOLD_ENTRIES:
        fp = ROOT / rel
        if not fp.is_file():
            print(f"MISSING: {fp}")
            continue
        t_rel = f"out/tinker_rollouts/{rel}"
        if t_rel in existing_paths or study_id in existing_ids:
            skipped += 1
            continue
        row = {
            "schema_version": "loft.trace.index.v1",
            "kind": "external-trace",
            "source_store": "out/tinker_rollouts",
            "backend": "claude" if "opus" in model else ("curated" if curated else "codex"),
            "model": model,
            "spec_id": "loft_tinker_rollouts",
            "run_id": study_id,
            "study_id": study_id,
            "started_utc": None,
            "exit_code": 0,
            "transcript": t_rel,
            "transcript_bytes": fp.stat().st_size,
            "transcript_sha256": sha256_file(fp),
            "trace_metadata": None,
            "prompt": None,
            "native_session_file": None,
            "native_session_id": None,
            "verdict": "gold" if "gold" in qlabel else "silver",
            "train_include": True,
            "quality_label": qlabel,
            "curated": curated,
            "notes": f"Ingested from out/tinker_rollouts/CORPUS_INDEX.json ({study_id})",
        }
        new_rows.append(row)
        added += 1

    # Put curated/gold tinker_rollouts rows BEFORE generic Codex/HF rows so when
    # trace_to_sft dedupes identical sessions, the gold-labeled Loft copy wins!
    combined = new_rows + existing
    with MANIFEST.open("w") as fh:
        for r in combined:
            fh.write(json.dumps(r, ensure_ascii=False) + "\n")
    print(json.dumps({"added": added, "skipped_existing": skipped, "total_manifest_rows": len(combined)}))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
