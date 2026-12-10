#!/usr/bin/env -S uv run --no-project python
"""Reusable Loft Spec -> Isolated Studies Worker Rollout Launcher.

Takes any structured spec manifest (e.g. specs/obsidian_golem_roar.json),
creates an isolated Cambium worktree per study, clones warmed Loft binaries
via APFS copy-on-write, fans out Codex workers (default: gpt-6.2-sol),
enforces pre-attempt NOTES.md exploration reasoning + frequent motivated
commits, and archives full JSONL chat transcripts, git history, NOTES.md,
and renders under out/rollouts/<spec_id>/<study_id>/ for review and future
rollout training.

Does NOT force rigid N-step critique loops — each study runs cleanly in
isolation so you can review outputs wave by wave before advancing.
"""

from __future__ import annotations

import argparse
from concurrent.futures import ThreadPoolExecutor, as_completed
from datetime import datetime, timezone
import hashlib
import json
from pathlib import Path
import shutil
import subprocess
import sys


def run(cmd: list[str], cwd: Path | None = None, check: bool = True) -> subprocess.CompletedProcess[str]:
    return subprocess.run(cmd, cwd=cwd, text=True, capture_output=True, check=check)


def repo_root_from(path: Path) -> Path:
    out = run(["git", "rev-parse", "--show-toplevel"], cwd=path).stdout.strip()
    return Path(out)


def main_repo_root(any_checkout: Path) -> Path:
    common = run(["git", "rev-parse", "--git-common-dir"], cwd=any_checkout).stdout.strip()
    common_path = (any_checkout / common).resolve() if not Path(common).is_absolute() else Path(common)
    return common_path.parent


def build_study_prompt(spec: dict, study: dict, worktree: Path, archive_dir: Path, is_claude: bool = False) -> str:
    docs = "\n".join(f"- `{p}`" for p in spec.get("onboarding_docs", []))
    base_files = "\n".join(f"- `{p}`" for p in study.get("base_files", []))
    deliverables = "\n".join(f"- `{archive_dir / d}`" for d in study.get("deliverables", []))
    notes_section = (
        f"""## 3. Design Log & Clean Commits
1. **Maintain `NOTES.md`** in the worktree root (and copy the final version to `{archive_dir / 'NOTES.md'}`):
   Record your sculptural/visual approach, key design choices, and visual self-critique after checking your outputs.
2. **Commit milestones cleanly** as you progress with clear commit messages explaining what improved.
3. **Add concise inline comments** in `.loft` / `.wgsl` / `.py` files explaining tuned parameters."""
        if is_claude
        else f"""## 3. Mandatory Exploration Notes & Frequent Motivated Commits (For Rollout Data!)
1. **Write `NOTES.md` BEFORE trying each direction:**
   Maintain `NOTES.md` in the worktree root (and copy final version to `{archive_dir / 'NOTES.md'}`).
   Before every major design attempt or pivot, append a timestamped entry explaining:
   - **Hypothesis / Direction:** What physical or algorithmic approach you are about to try and *why*,
   - **Alternatives considered:** What you rejected and why,
   - **Observed result after rendering:** Honest visual/numerical critique of what worked vs. broke.
2. **Commit frequently as you go** (every meaningful milestone, even intermediate iterations!) with rich `Motivation:` commit bodies so git history preserves every trajectory step for pairwise & rollout training.
3. **Add concise inline comments** in `.loft` / `.wgsl` / `.py` files explaining tuned design decisions."""
    )
    return f"""# Isolated Scene Study: `{study['id']}`

**Spec:** `{spec['spec_id']}` — {spec['title']}
**Full Spec Document:** `{spec['spec_doc']}`
**Study Title:** {study['title']}
**Target Engine / Mode:** `{study['engine']}`
**Worktree:** `{worktree}`
**Output Directory:** `{archive_dir}` (write all final renders, `NOTES.md`, and `metrics.json` here as well as committing code in the worktree!)

## 1. Read First (Repo Docs, Skills & Base Files)
Onboard cleanly from the repository's own docs and helpers:
{docs}
- `{spec['spec_doc']}`

Base files for this study:
{base_files}

## 2. Hard Rules
- **0 LOC in `crates/`** — never touch Rust core files.
- Prebuilt binaries are already warmed at `./target/lab/loft` and `./target/lab/loft-tools`. Never run `cargo build`.
- Serialize all GPU work via `agent-build` (e.g. `agent-build --gpu-burst --max-minutes 3` if GPU is available, OR verify cleanly on CPU with `./target/lab/loft check` + CPU SDF preview renders if GPU is busy!).
- Remember `loft-tools serve /render` `live` params **persist across requests** (always pass `"audit_hdr": 0` explicitly on beauty/AOV calls).

{notes_section}

## 4. Study Objective
{study.get('goal') or study.get('objective', '')}

## 5. Required Deliverables
Save verified deliverables into `{archive_dir}`:
{deliverables}

Also verify `./target/lab/loft check` on every created/modified `.loft` file, check `git diff --stat crates/` is empty, visually inspect EVERY generated `.webp` yourself, and leave the worktree cleanly committed!
"""


def setup_worktree(
    owning_repo: Path,
    source_checkout: Path,
    base_rev: str,
    wt_name: str,
    branch_name: str,
    wt_path: Path,
) -> None:
    if not wt_path.exists():
        run(
            [
                "git", "cambium", "add",
                "-b", branch_name,
                "-name", wt_name,
                "-ephemeral", str(wt_path),
                base_rev,
            ],
            cwd=owning_repo,
        )
    # APFS copy-on-write clone of warmed binaries (0 extra bytes on APFS)
    lab_dest = wt_path / "target" / "lab"
    lab_dest.mkdir(parents=True, exist_ok=True)
    for bin_name in ("loft", "loft-tools"):
        src_bin = source_checkout / "target" / "lab" / bin_name
        dst_bin = lab_dest / bin_name
        if src_bin.is_file() and not dst_bin.exists():
            subprocess.run(["cp", "-c", str(src_bin), str(dst_bin)], check=True)


def find_session_info(backend: str, transcript_jsonl: Path) -> tuple[str | None, str | None]:
    """Read session/thread ID from the JSONL stream and locate its native CLI session file if present."""
    if not transcript_jsonl.is_file():
        return None, None
    session_id = None
    with transcript_jsonl.open("r", errors="replace") as f:
        for _ in range(25):
            line = f.readline()
            if not line:
                break
            try:
                ev = json.loads(line)
            except json.JSONDecodeError:
                continue
            sid = ev.get("thread_id") or ev.get("session_id")
            if isinstance(sid, str) and sid:
                session_id = sid
                break
    if not session_id:
        return None, None
    sessions_dir = Path.home() / (".codex/sessions" if backend == "codex" else ".claude/projects")
    if sessions_dir.is_dir():
        matches = list(sessions_dir.rglob(f"*{session_id}*.jsonl"))
        if matches:
            return session_id, str(matches[0])
    return session_id, None


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def run_one_study(
    spec: dict,
    study: dict,
    owning_repo: Path,
    source_checkout: Path,
    base_rev: str,
    backend: str,
    model: str,
    reasoning_effort: str,
    run_id: str,
    enable_search: bool,
    tag_suffix: str = "",
    harness: str = "",
) -> dict:
    study_id = study["id"]
    suffix_slug = f"-{tag_suffix}" if tag_suffix else ""
    base_wt = f"rollout-{spec['spec_id'][:12]}-{study_id[:16]}".replace("_", "-")
    wt_name = f"{base_wt[: max(12, 48 - len(suffix_slug))]}{suffix_slug}".replace("_", "-")
    branch_name = f"rollout/{spec['spec_id']}/{study_id}{suffix_slug}"
    wt_path = Path.home() / "git" / "_wt" / wt_name

    archive_dir = Path(spec["rollout_root"]) / spec["spec_id"] / run_id / f"{study_id}{suffix_slug}"
    (archive_dir / "renders").mkdir(parents=True, exist_ok=True)

    setup_worktree(owning_repo, source_checkout, base_rev, wt_name, branch_name, wt_path)

    is_claude = (backend == "claude") or (backend == "agent-cli" and harness == "claude")
    prompt_text = build_study_prompt(spec, study, wt_path, archive_dir, is_claude=is_claude)
    prompt_file = archive_dir / "prompt.md"
    prompt_file.write_text(prompt_text)

    transcript_jsonl = archive_dir / "transcript.jsonl"
    stderr_log = archive_dir / "stderr.log"
    last_msg = archive_dir / "last_message.md"

    if backend == "agent-cli":
        use_harness = harness or "claude"
        cmd = [
            "agent-cli", "run",
            "--harness", use_harness,
            "--model", model,
            "--cwd", str(wt_path),
            "--bypass-permissions",
            "--prompt", prompt_text,
        ]
        if use_harness == "codex" and reasoning_effort:
            cmd += ["--reasoning", reasoning_effort]
        elif use_harness == "claude":
            cmd += ["--extra", "--effort", reasoning_effort, "--add-dir", str(archive_dir), "--add-dir", "/Users/nicholasbardy/git/loft/out"]
        run_cwd = wt_path
        stdin_mode = None
    elif backend == "claude":
        cmd = [
            "claude",
            "-p",
            "--model", model,
            "--effort", reasoning_effort,
            "--output-format", "stream-json",
            "--verbose",
            "--dangerously-skip-permissions",
            "--add-dir", str(archive_dir),
            "--add-dir", "/Users/nicholasbardy/git/loft/out",
        ]
        run_cwd = wt_path
        stdin_mode = "file"
    else:
        cmd = ["codex"]
        if enable_search:
            cmd.append("--search")
        cmd += [
            "exec",
            "--json",
            "-m", model,
            "-c", f'model_reasoning_effort="{reasoning_effort}"',
            "-C", str(wt_path),
            "-s", "danger-full-access",
            "--add-dir", str(archive_dir),
            "-o", str(last_msg),
            "-",
        ]
        run_cwd = None
        stdin_mode = "file"

    started_dt = datetime.now(timezone.utc)
    if stdin_mode == "file":
        with prompt_file.open("r") as stdin_f, transcript_jsonl.open("w") as out_f, stderr_log.open("w") as err_f:
            proc = subprocess.run(cmd, cwd=run_cwd, stdin=stdin_f, stdout=out_f, stderr=err_f, text=True)
    else:
        with transcript_jsonl.open("w") as out_f, stderr_log.open("w") as err_f:
            proc = subprocess.run(cmd, cwd=run_cwd, stdin=subprocess.DEVNULL, stdout=out_f, stderr=err_f, text=True)
    finished_dt = datetime.now(timezone.utc)
    duration_s = round((finished_dt - started_dt).total_seconds(), 2)

    # Extract final result text for claude stream-json into last_message.md
    if backend == "claude" and transcript_jsonl.is_file() and not last_msg.is_file():
        final_text = ""
        for line in transcript_jsonl.read_text(errors="replace").splitlines():
            try:
                ev = json.loads(line)
            except json.JSONDecodeError:
                continue
            if ev.get("type") == "result" and isinstance(ev.get("result"), str):
                final_text = ev["result"]
        if final_text:
            last_msg.write_text(final_text + "\n")

    git_cwd = wt_path if wt_path.is_dir() else owning_repo
    git_rev = "HEAD" if wt_path.is_dir() else branch_name

    # Archive NOTES.md and full commit log from the worktree (or archive/branch if self-cleaned)
    wt_notes = wt_path / "NOTES.md"
    arch_notes = archive_dir / "NOTES.md"
    notes_present = False
    notes_words = 0
    if wt_notes.is_file():
        shutil.copy2(wt_notes, arch_notes)
    if arch_notes.is_file():
        notes_present = True
        notes_words = len(arch_notes.read_text(errors="replace").split())

    commits_raw = run(
        ["git", "log", f"{base_rev}..{git_rev}", "--format=%H%x1f%s%x1f%b%x1e"],
        cwd=git_cwd,
        check=False,
    ).stdout
    commits = []
    for rec in commits_raw.split("\x1e"):
        rec = rec.strip()
        if not rec:
            continue
        parts = rec.split("\x1f")
        commits.append({
            "sha": parts[0],
            "subject": parts[1] if len(parts) > 1 else "",
            "body": parts[2].strip() if len(parts) > 2 else "",
        })
    (archive_dir / "git_commits.json").write_text(json.dumps(commits, indent=2) + "\n")

    files_changed = [
        line.strip()
        for line in run(["git", "diff", "--name-only", base_rev, git_rev], cwd=git_cwd, check=False).stdout.splitlines()
        if line.strip()
    ]
    diff_stat = run(["git", "diff", "--stat", base_rev, git_rev], cwd=git_cwd, check=False).stdout.strip()
    crates_diff = run(["git", "diff", "--stat", base_rev, git_rev, "--", "crates/"], cwd=git_cwd, check=False).stdout.strip()

    artifacts = []
    for art in sorted((archive_dir / "renders").rglob("*")):
        if art.is_file():
            artifacts.append({
                "path": str(art.relative_to(archive_dir)),
                "bytes": art.stat().st_size,
                "sha256": sha256_file(art),
                "suffix": art.suffix.lower(),
            })

    session_id, native_session_file = find_session_info(backend, transcript_jsonl)
    training_eligible = not is_claude
    trace_metadata = {
        "schema_version": "loft.rollout.trace.v1",
        "spec_id": spec["spec_id"],
        "run_id": run_id,
        "study_id": f"{study_id}{suffix_slug}",
        "study_title": study["title"],
        "wave": study["wave"],
        "engine": study["engine"],
        "backend": backend,
        "harness": harness or None,
        "model": model,
        "reasoning_effort": reasoning_effort,
        "training_eligible": training_eligible,
        "training_ineligible_reason": None if training_eligible else "anthropic_claude_tos",
        "exit_code": proc.returncode,
        "started_utc": started_dt.isoformat(),
        "finished_utc": finished_dt.isoformat(),
        "duration_s": duration_s,
        "agent_trace": {
            "backend": backend,
            "session_id": session_id,
            "native_session_file": native_session_file,
            "transcript_jsonl": "transcript.jsonl",
            "prompt": "prompt.md",
            "last_message": "last_message.md",
            "stderr_log": "stderr.log",
        },
        "git": {
            "worktree": str(wt_path),
            "branch": branch_name,
            "base_rev": base_rev,
            "head_sha": commits[0]["sha"] if commits else base_rev,
            "commit_count": len(commits),
            "files_changed": files_changed,
            "crates_loc_clean": crates_diff == "",
            "commits_file": "git_commits.json",
        },
        "notes_md": "NOTES.md" if notes_present else None,
        "renders": artifacts,
        "human_eval": {
            "score": None,
            "pairwise_rank": None,
            "verdict": None,
            "failure_tags": [],
            "notes": "",
        },
    }
    (archive_dir / "trace_metadata.json").write_text(json.dumps(trace_metadata, indent=2) + "\n")

    summary = {
        "study_id": f"{study_id}{suffix_slug}",
        "wave": study["wave"],
        "worktree": str(wt_path),
        "branch": branch_name,
        "backend": backend,
        "model": model,
        "reasoning_effort": reasoning_effort,
        "exit_code": proc.returncode,
        "duration_s": duration_s,
        "commit_count": len(commits),
        "head_sha": commits[0]["sha"] if commits else base_rev,
        "crates_loc_clean": crates_diff == "",
        "artifact_count": len(artifacts),
        "trace_metadata": str(archive_dir / "trace_metadata.json"),
    }
    (archive_dir / "rollout_summary.json").write_text(json.dumps(summary, indent=2) + "\n")
    return summary


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("spec_json", type=Path, help="Path to spec manifest JSON (e.g. specs/obsidian_golem_roar.json)")
    ap.add_argument("--wave", type=int, default=1, help="Wave number to launch (default: 1)")
    ap.add_argument("--studies", nargs="*", help="Optional subset of study IDs to run")
    ap.add_argument("--backend", choices=("codex", "claude", "agent-cli"), default="codex", help="Worker CLI backend (codex, claude, or shared agent-cli)")
    ap.add_argument("--harness", default="", help="Shared agent-cli harness (claude, codex, gemini, opencode, muse, cursor)")
    ap.add_argument("--model", help="Override model (e.g. gpt-6.2-sol, gpt-6.2-astra, opus, fable)")
    ap.add_argument("--effort", help="Override reasoning effort (default from spec JSON)")
    ap.add_argument("--tag", default="", help="Optional suffix tag for parallel multi-model comparisons (e.g. opus, fable)")
    ap.add_argument("--max-parallel", type=int, default=3, help="Max concurrent study workers (default: 3)")
    ap.add_argument("--run-id", help="Optional run identifier (default UTC timestamp)")
    ap.add_argument("--search", action="store_true", help="Enable live web search for Codex workers")
    ap.add_argument("--plan", action="store_true", help="Print resolved rollout plan and exit without spawning workers")
    args = ap.parse_args()

    spec = json.loads(args.spec_json.read_text())
    source_checkout = repo_root_from(args.spec_json.resolve().parent)
    owning_repo = main_repo_root(source_checkout)
    base_rev = run(["git", "rev-parse", spec.get("base_branch", "HEAD")], cwd=source_checkout).stdout.strip()
    backend = args.backend
    default_model = "opus" if backend == "claude" else spec.get("default_model", "gpt-6.2-sol")
    model = args.model or default_model
    effort = args.effort or spec.get("default_reasoning_effort", "high")
    run_id = args.run_id or datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%SZ")

    selected = [s for s in spec["studies"] if s["wave"] == args.wave]
    if args.studies:
        want = set(args.studies)
        selected = [s for s in spec["studies"] if s["id"] in want]
    if not selected:
        print("No studies matched selection.", file=sys.stderr)
        return 1

    plan = {
        "spec_id": spec["spec_id"],
        "run_id": run_id,
        "base_rev": base_rev,
        "backend": backend,
        "model": model,
        "reasoning_effort": effort,
        "tag": args.tag,
        "max_parallel": args.max_parallel,
        "archive_root": str(Path(spec["rollout_root"]) / spec["spec_id"] / run_id),
        "studies": [{"id": s["id"], "wave": s["wave"], "engine": s["engine"], "title": s["title"]} for s in selected],
    }
    print(json.dumps(plan, indent=2))
    if args.plan:
        return 0

    run_root = Path(spec["rollout_root"]) / spec["spec_id"] / run_id
    run_root.mkdir(parents=True, exist_ok=True)
    (run_root / "rollout_plan.json").write_text(json.dumps(plan, indent=2) + "\n")

    results = []
    with ThreadPoolExecutor(max_workers=args.max_parallel) as pool:
        futs = {
            pool.submit(
                run_one_study, spec, s, owning_repo, source_checkout, base_rev, backend, model, effort, run_id, args.search, args.tag, args.harness
            ): s["id"]
            for s in selected
        }
        for fut in as_completed(futs):
            sid = futs[fut]
            res = fut.result()
            results.append(res)
            print(f"[DONE] {sid}: exit={res['exit_code']} commits={res['commit_count']} crates_clean={res['crates_loc_clean']}")

    (run_root / "wave_results.json").write_text(json.dumps(results, indent=2) + "\n")
    return 0 if all(r["exit_code"] == 0 for r in results) else 2


if __name__ == "__main__":
    raise SystemExit(main())
