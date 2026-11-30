#!/usr/bin/env python3
"""
Immutable Tinker-Ready Multimodal Rollout Archiver (`tools/pack_tinker_rollouts.py`)

Archives completed (or milestone) Loft & Free-3D iterative sculpt/look-dev runs
into self-contained, immutable training datasets under:
  `/Users/nicholasbardy/git/loft/out/tinker_rollouts/<run_name>/`

Per-run archive layout:
  raw_session.jsonl       Verbatim copy of `~/.codex/sessions/**/rollout-*<sid>*.jsonl`
  loop_state.json         Copied loop state (if present)
  NOTES.md                Copied art-direction & craft notes (if present)
  prompts/                All `step_*_prompt.md`, `step_*.md`, `router_r*.json`
  renders/                Chronological WebP renders (legacy PNGs encoded at q95)
  sources/                Matched `*.loft`/`*.wgsl`/`*_strokes.json` or `workspace/*.{py,cpp,...}`
                          (+ `.glb` if <= 30 MB, else recorded with size + SHA-256 in manifest)
  tinker_sft.jsonl        Normalized step-by-step multimodal SFT records
  tinker_router_sft.jsonl Dedicated fast VLM router SFT records
  manifest.json           SHA-256 checksums, step/render/token totals, clean-room audit

Example:
  python3 tools/pack_tinker_rollouts.py \\
    --dest /Users/nicholasbardy/git/loft/out/tinker_rollouts \\
    --run heron_aaa=/path/to/heron_aaa:scenes/heron_aaa* \\
    --run golem_aaa=/path/to/golem_aaa:scenes/golem_aaa*
"""

from __future__ import annotations

import argparse
import glob
import hashlib
import json
import re
import shutil
from datetime import datetime, timezone
from pathlib import Path
from typing import Any

MAX_GLB_COPY_BYTES = 30 * 1024 * 1024  # 30 MB
MAX_TOOL_OUTPUT_CHARS = 4000

STEP_HEADER_RE = re.compile(r"^#\s*Step\s+(\d+)/\d+\s*[—-]\s*([^\n(]+)", re.IGNORECASE)
ROUTER_HEADER_RE = re.compile(r"^#\s*Quick\s+Adaptive\s+Router\s*[—-]\s*Decision\s+(\d+)/\d+", re.IGNORECASE)

CLEAN_ROOM_FORBIDDEN = (
    "git/loft",
    "git/_wt",
    "golem_aaa",
    "heron_aaa",
    "loft-tools",
    "stdlib/field",
)

WORKSPACE_TEXT_EXTS = {
    ".py", ".cpp", ".cc", ".c", ".h", ".hpp", ".rs", ".js", ".ts", ".sh",
    ".wgsl", ".glsl", ".metal", ".loft", ".json", ".toml", ".md", ".txt",
}
SKIP_DIR_NAMES = {"__pycache__", ".git", "node_modules", "target", "build", ".venv"}
SKIP_EXTS = {".pyc", ".pyo", ".ppm", ".mesh", ".o", ".a", ".so", ".dylib"}


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def parse_run_spec(spec: str) -> tuple[str, Path, str]:
    if "=" not in spec:
        raise SystemExit(f"error: --run must be `<name>=<out_dir>[:<scene_glob>]`, got `{spec}`")
    name, rest = spec.split("=", 1)
    name = name.strip()
    if not name:
        raise SystemExit(f"error: empty run name in `{spec}`")
    # Split optional trailing `:<scene_glob>` cleanly (POSIX paths don't use `:`)
    if ":" in rest:
        out_dir_s, scene_glob = rest.split(":", 1)
    else:
        out_dir_s, scene_glob = rest, ""
    return name, Path(out_dir_s).expanduser().resolve(), scene_glob.strip()


def find_codex_session_jsonl(run_dir: Path, state: dict[str, Any] | None) -> Path | None:
    sessions_root = Path.home() / ".codex" / "sessions"
    if not sessions_root.is_dir():
        return None
    sid = state.get("session_id") if state else None
    if sid:
        matches = sorted(glob.glob(str(sessions_root / "**" / f"*{sid}*.jsonl"), recursive=True))
        if matches:
            return Path(matches[-1])
    ws = run_dir / "workspace"
    if ws.is_dir():
        ws_res = ws.resolve()
        cand: list[Path] = []
        for jf in sorted(sessions_root.rglob("*.jsonl")):
            try:
                with open(jf, "r", errors="replace") as f:
                    first = f.readline()
                ev = json.loads(first) if first else {}
                cwd = str((ev.get("payload") or {}).get("cwd") or "")
                if cwd and Path(cwd).resolve() == ws_res:
                    cand.append(jf)
            except Exception:
                continue
        if cand:
            return cand[-1]
    return None


def summarize_tool_output(raw_output: Any) -> str:
    if isinstance(raw_output, str):
        text = raw_output
    elif isinstance(raw_output, list):
        parts: list[str] = []
        for item in raw_output:
            if isinstance(item, dict):
                itype = item.get("type", "")
                if itype in ("input_text", "output_text", "text") and item.get("text"):
                    parts.append(str(item["text"]))
                elif "image" in str(itype):
                    parts.append("[image]")
            elif isinstance(item, str):
                parts.append(item)
        text = "\n".join(parts)
    else:
        text = json.dumps(raw_output) if raw_output is not None else ""
    if len(text) > MAX_TOOL_OUTPUT_CHARS:
        return text[:MAX_TOOL_OUTPUT_CHARS] + f"\n... [truncated {len(text) - MAX_TOOL_OUTPUT_CHARS} chars]"
    return text


def parse_session_segments(jsonl_path: Path | None) -> dict[str, Any]:
    """Parse Codex JSONL into exact per-step segments with reasoning, tool calls, responses & tokens."""
    if jsonl_path is None or not jsonl_path.is_file():
        return {"steps": {}, "routers": {}, "total_output_tokens": 0, "total_reasoning_tokens": 0}

    cur_out = 0
    cur_reas = 0
    segments: list[dict[str, Any]] = []
    call_index: dict[str, dict[str, Any]] = {}

    with open(jsonl_path, "r", errors="replace") as f:
        for line in f:
            line = line.strip()
            if not line:
                continue
            try:
                ev = json.loads(line)
            except Exception:
                continue
            etype = ev.get("type")
            pl = ev.get("payload") or {}
            ptype = pl.get("type")

            if etype == "event_msg" and ptype == "token_count":
                tot = (pl.get("info") or {}).get("total_token_usage") or {}
                if tot:
                    cur_out = int(tot.get("output_tokens", cur_out))
                    cur_reas = int(tot.get("reasoning_output_tokens", cur_reas))
                continue

            if etype == "response_item" and ptype == "message" and pl.get("role") == "user":
                matched_text = None
                for item in (pl.get("content") or []):
                    if isinstance(item, dict) and item.get("text"):
                        txt = str(item["text"]).strip()
                        first = txt.splitlines()[0] if txt else ""
                        if STEP_HEADER_RE.match(first) or ROUTER_HEADER_RE.match(first):
                            matched_text = (first, txt)
                            break
                if matched_text:
                    first, full_txt = matched_text
                    if segments:
                        segments[-1]["end_out"] = cur_out
                        segments[-1]["end_reas"] = cur_reas
                    ms = STEP_HEADER_RE.match(first)
                    mr = ROUTER_HEADER_RE.match(first)
                    seg = {
                        "kind": "step" if ms else "router",
                        "num": int(ms.group(1) if ms else mr.group(1)),
                        "prompt": full_txt,
                        "start_out": cur_out,
                        "start_reas": cur_reas,
                        "end_out": cur_out,
                        "end_reas": cur_reas,
                        "reasoning_blocks": [],
                        "tool_calls": [],
                        "assistant_messages": [],
                        "final_response": "",
                    }
                    segments.append(seg)
                continue

            if not segments:
                continue
            cur = segments[-1]

            if etype == "response_item" and ptype == "reasoning":
                summary_texts: list[str] = []
                for s_item in (pl.get("summary") or []):
                    if isinstance(s_item, dict) and s_item.get("text"):
                        summary_texts.append(str(s_item["text"]))
                    elif isinstance(s_item, str):
                        summary_texts.append(s_item)
                cur["reasoning_blocks"].append({
                    "id": pl.get("id"),
                    "summary": summary_texts,
                    "has_encrypted_content": bool(pl.get("encrypted_content")),
                })
            elif etype == "response_item" and ptype in ("custom_tool_call", "function_call"):
                cid = str(pl.get("call_id") or pl.get("id") or "")
                tc = {
                    "call_id": cid,
                    "name": pl.get("name"),
                    "input": pl.get("input") if "input" in pl else pl.get("arguments"),
                    "output": None,
                }
                cur["tool_calls"].append(tc)
                if cid:
                    call_index[cid] = tc
            elif etype == "response_item" and ptype in ("custom_tool_call_output", "function_call_output"):
                cid = str(pl.get("call_id") or "")
                out_s = summarize_tool_output(pl.get("output"))
                if cid and cid in call_index:
                    call_index[cid]["output"] = out_s
            elif etype == "response_item" and ptype == "message" and pl.get("role") == "assistant":
                parts = [
                    str(c["text"])
                    for c in (pl.get("content") or [])
                    if isinstance(c, dict) and c.get("text")
                ]
                if parts:
                    msg_txt = "\n".join(parts)
                    cur["assistant_messages"].append(msg_txt)
                    cur["final_response"] = msg_txt
            elif etype == "event_msg" and ptype == "task_complete":
                last_msg = pl.get("last_agent_message")
                if isinstance(last_msg, str) and last_msg.strip():
                    cur["final_response"] = last_msg

    if segments:
        segments[-1]["end_out"] = cur_out
        segments[-1]["end_reas"] = cur_reas

    steps_map: dict[int, dict[str, Any]] = {}
    routers_map: dict[int, dict[str, Any]] = {}
    for seg in segments:
        seg["output_tokens"] = max(0, int(seg["end_out"]) - int(seg["start_out"]))
        seg["reasoning_tokens"] = max(0, int(seg["end_reas"]) - int(seg["start_reas"]))
        if seg["kind"] == "step":
            steps_map[int(seg["num"])] = seg
        else:
            routers_map[int(seg["num"])] = seg

    return {
        "steps": steps_map,
        "routers": routers_map,
        "total_output_tokens": cur_out,
        "total_reasoning_tokens": cur_reas,
    }


def audit_clean_room(run_dir: Path, state: dict[str, Any] | None) -> dict[str, Any]:
    hits: set[str] = set()
    if state and isinstance(state.get("clean_room_violations"), list):
        hits.update(str(x) for x in state["clean_room_violations"])
    log_files = sorted(list(run_dir.glob("step_*.log")) + list(run_dir.glob("router_*.log")))
    for lf in log_files:
        try:
            text = lf.read_text(errors="replace").lower()
        except OSError:
            continue
        for tok in CLEAN_ROOM_FORBIDDEN:
            if tok in text:
                hits.add(tok)
    return {
        "clean": len(hits) == 0,
        "logs_scanned": len(log_files),
        "violations": sorted(hits),
    }


def copy_sources(
    run_dir: Path,
    scene_glob: str,
    repo_root: Path,
    sources_dst: Path,
) -> list[dict[str, Any]]:
    """Copy scene files and/or Free-3D workspace sources; return metadata for >30MB external .glbs."""
    sources_dst.mkdir(parents=True, exist_ok=True)
    large_external: list[dict[str, Any]] = []

    def copy_one(src: Path, rel_dst: Path) -> None:
        if not src.is_file():
            return
        if src.suffix.lower() in SKIP_EXTS:
            return
        if src.suffix.lower() == ".glb":
            sz = src.stat().st_size
            if sz > MAX_GLB_COPY_BYTES:
                large_external.append({
                    "source_path": str(src),
                    "bytes": sz,
                    "sha256": sha256_file(src),
                    "reason": f"exceeds {MAX_GLB_COPY_BYTES} bytes copy limit",
                })
                return
        dst = sources_dst / rel_dst
        dst.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(src, dst)

    # 1. Explicit scene glob (e.g. `scenes/heron_aaa*` or `scenes/coral/*`)
    if scene_glob:
        pattern = scene_glob if Path(scene_glob).is_absolute() else str(repo_root / scene_glob)
        for match_s in sorted(glob.glob(pattern, recursive=True)):
            mp = Path(match_s)
            if mp.is_file():
                try:
                    rel = mp.resolve().relative_to(repo_root.resolve())
                except ValueError:
                    rel = Path(mp.name)
                copy_one(mp, rel)
            elif mp.is_dir():
                for child in sorted(mp.rglob("*")):
                    if child.is_file() and not any(part in SKIP_DIR_NAMES for part in child.parts):
                        try:
                            rel = child.resolve().relative_to(repo_root.resolve())
                        except ValueError:
                            rel = Path(mp.name) / child.relative_to(mp)
                        copy_one(child, rel)

    # 2. Free-3D workspace directory inside run_dir (if present)
    ws = run_dir / "workspace"
    if ws.is_dir():
        for child in sorted(ws.rglob("*")):
            if not child.is_file():
                continue
            rel_ws = child.relative_to(ws)
            if any(part in SKIP_DIR_NAMES or part.startswith(".") for part in rel_ws.parts):
                continue
            ext = child.suffix.lower()
            if ext in WORKSPACE_TEXT_EXTS or ext == ".glb":
                copy_one(child, Path("workspace") / rel_ws)

    return large_external


def pack_run(
    run_name: str,
    run_dir: Path,
    scene_glob: str,
    dest_root: Path,
    repo_root: Path,
) -> dict[str, Any]:
    if not run_dir.is_dir():
        raise SystemExit(f"error: run directory not found: {run_dir}")

    archive_dir = dest_root / run_name
    if archive_dir.exists():
        shutil.rmtree(archive_dir)
    archive_dir.mkdir(parents=True, exist_ok=True)

    prompts_dir = archive_dir / "prompts"
    renders_dir = archive_dir / "renders"
    sources_dir = archive_dir / "sources"
    prompts_dir.mkdir(parents=True, exist_ok=True)
    renders_dir.mkdir(parents=True, exist_ok=True)
    sources_dir.mkdir(parents=True, exist_ok=True)

    state_path = run_dir / "loop_state.json"
    state: dict[str, Any] | None = json.loads(state_path.read_text()) if state_path.is_file() else None
    if state_path.is_file():
        shutil.copy2(state_path, archive_dir / "loop_state.json")

    notes_path = run_dir / "NOTES.md"
    if notes_path.is_file():
        shutil.copy2(notes_path, archive_dir / "NOTES.md")

    # Copy raw Codex session JSONL verbatim
    raw_session_src = find_codex_session_jsonl(run_dir, state)
    raw_session_dst = archive_dir / "raw_session.jsonl"
    if raw_session_src and raw_session_src.is_file():
        shutil.copy2(raw_session_src, raw_session_dst)
    parsed_session = parse_session_segments(raw_session_src)

    # Copy prompts, step reports, and router JSONs
    for pat in ("step_*_prompt.md", "step_*.md", "router_r*.json", "router_r*_prompt.md"):
        for p in sorted(run_dir.glob(pat)):
            if p.is_file():
                shutil.copy2(p, prompts_dir / p.name)

    images = sorted(
        (p for p in run_dir.iterdir() if p.is_file() and p.suffix.lower() in {".png", ".webp"}),
        key=lambda p: (p.stat().st_mtime_ns, p.name),
    )
    # Reserve original WebP names so mixed-format runs retain both captures.
    reserved = {p.name.casefold() for p in images if p.suffix.lower() == ".webp"}
    render_mtimes: list[tuple[float, str]] = []
    for p in images:
        dest = renders_dir / p.name
        if p.suffix.lower() == ".webp":
            shutil.copy2(p, dest)
        else:
            from PIL import Image

            dest = dest.with_suffix(".webp")
            while dest.name.casefold() in reserved:
                dest = dest.with_name(dest.stem + ".png.webp")
            reserved.add(dest.name.casefold())
            with Image.open(p) as image:
                image.save(dest, format="WEBP", quality=95, method=6)
            shutil.copystat(p, dest)
        render_mtimes.append((p.stat().st_mtime, f"renders/{dest.name}"))

    def latest_render_before(ts: float) -> str | None:
        earlier = [rel for mt, rel in render_mtimes if mt <= ts + 1.0]
        return earlier[-1] if earlier else None

    # Copy sources (scene glob + workspace)
    large_external = copy_sources(run_dir, scene_glob, repo_root, sources_dir)

    # Load router decisions by round
    router_jsons: dict[int, dict[str, Any]] = {}
    for rf in sorted(run_dir.glob("router_r*.json")):
        m = re.search(r"router_r(\d+)\.json$", rf.name)
        if not m:
            continue
        rnum = int(m.group(1))
        try:
            router_jsons[rnum] = json.loads(rf.read_text())
        except Exception:
            continue

    completed_steps = state.get("completed_steps", []) if state else []
    step_prompt_mtimes: dict[int, float] = {}
    step_done_mtimes: dict[int, float] = {}
    for s in completed_steps:
        idx = int(s["index"])
        kind = str(s["kind"])
        pf = run_dir / f"step_{idx:02d}_{kind}_prompt.md"
        mf = run_dir / f"step_{idx:02d}_{kind}.md"
        if pf.is_file():
            step_prompt_mtimes[idx] = pf.stat().st_mtime
        if mf.is_file():
            step_done_mtimes[idx] = mf.stat().st_mtime

    # 1. Build tinker_sft.jsonl
    sft_records: list[dict[str, Any]] = []
    for s in completed_steps:
        idx = int(s["index"])
        kind = str(s["kind"])
        pf = run_dir / f"step_{idx:02d}_{kind}_prompt.md"
        mf = run_dir / f"step_{idx:02d}_{kind}.md"
        seg = parsed_session["steps"].get(idx, {})

        prompt_text = pf.read_text(errors="replace") if pf.is_file() else str(seg.get("prompt") or "")
        final_resp = mf.read_text(errors="replace") if mf.is_file() else str(seg.get("final_response") or "")

        # Attached images: Step 1 has none unless ref image; Step >= 2 attaches latest render before prompt
        attached_imgs: list[str] = []
        if idx > 1 and idx in step_prompt_mtimes:
            prev_img = latest_render_before(step_prompt_mtimes[idx])
            if prev_img:
                attached_imgs.append(prev_img)

        # Produced renders: match step prefix (and final_* for final step) + mtime window
        produced: list[str] = []
        prefix = f"renders/step{idx:02d}_"
        t_start = step_prompt_mtimes.get(idx)
        t_end = step_done_mtimes.get(idx)
        for mt, rel in render_mtimes:
            in_prefix = rel.startswith(prefix) or (kind == "final" and rel.startswith("renders/final_"))
            in_window = (t_start is not None and t_end is not None and (t_start - 1.0) <= mt <= (t_end + 2.0))
            if (in_prefix or in_window) and rel not in produced:
                produced.append(rel)

        router_dec = router_jsons.get(idx - 1) if idx > 1 else None

        sft_records.append({
            "run": run_name,
            "step_index": idx,
            "kind": kind,
            "prompt": prompt_text,
            "attached_images": attached_imgs,
            "router_decision": router_dec,
            "reasoning_blocks": seg.get("reasoning_blocks", []),
            "tool_calls": seg.get("tool_calls", []),
            "final_response": final_resp,
            "produced_renders": produced,
            "output_tokens": int(seg.get("output_tokens") or 0),
            "reasoning_tokens": int(seg.get("reasoning_tokens") or 0),
            "elapsed_s": float(s.get("elapsed_s") or 0.0),
        })

    sft_path = archive_dir / "tinker_sft.jsonl"
    with open(sft_path, "w") as f:
        for rec in sft_records:
            f.write(json.dumps(rec, ensure_ascii=False) + "\n")

    # 2. Build tinker_router_sft.jsonl
    router_records: list[dict[str, Any]] = []
    for rnum in sorted(router_jsons.keys()):
        dec = router_jsons[rnum]
        r_prompt_file = run_dir / f"router_r{rnum:02d}_prompt.md"
        r_mtime = r_prompt_file.stat().st_mtime if r_prompt_file.is_file() else (step_done_mtimes.get(rnum, 0.0) + 1.0)
        input_img = latest_render_before(r_mtime)
        hist = [
            {
                "step_index": int(x["index"]),
                "kind": x["kind"],
                "renders": x.get("renders"),
                "elapsed_s": x.get("elapsed_s"),
                "router_reason": x.get("router_reason") or "",
            }
            for x in completed_steps
            if int(x["index"]) <= rnum
        ]
        router_records.append({
            "run": run_name,
            "round": rnum,
            "input_image": input_img,
            "history_summary": hist,
            "chosen_step": dec.get("step"),
            "renders": dec.get("renders"),
            "score_estimate": dec.get("score_estimate"),
            "reason": dec.get("reason"),
        })

    router_path = archive_dir / "tinker_router_sft.jsonl"
    with open(router_path, "w") as f:
        for rec in router_records:
            f.write(json.dumps(rec, ensure_ascii=False) + "\n")

    # 3. Compute SHA-256 manifest across all archived files
    file_hashes: dict[str, dict[str, Any]] = {}
    for fp in sorted(archive_dir.rglob("*")):
        if fp.is_file() and fp.name != "manifest.json":
            rel = fp.relative_to(archive_dir).as_posix()
            file_hashes[rel] = {
                "bytes": fp.stat().st_size,
                "sha256": sha256_file(fp),
            }

    total_elapsed_s = round(sum(float(s.get("elapsed_s") or 0.0) for s in completed_steps), 1)
    clean_room = audit_clean_room(run_dir, state)

    manifest = {
        "run": run_name,
        "archived_at_utc": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
        "source_out_dir": str(run_dir),
        "scene_glob": scene_glob or None,
        "model": state.get("model") if state else None,
        "effort": state.get("effort") if state else None,
        "session_id": state.get("session_id") if state else None,
        "raw_session_present": raw_session_dst.is_file(),
        "raw_session_sha256": file_hashes.get("raw_session.jsonl", {}).get("sha256"),
        "step_count": len(sft_records),
        "router_count": len(router_records),
        "render_count": len(images),
        "total_output_tokens": parsed_session["total_output_tokens"],
        "total_reasoning_tokens": parsed_session["total_reasoning_tokens"],
        "total_elapsed_s": total_elapsed_s,
        "clean_room": clean_room,
        "external_large_assets": large_external,
        "files": file_hashes,
    }
    (archive_dir / "manifest.json").write_text(json.dumps(manifest, indent=2) + "\n")
    return manifest


def main() -> int:
    ap = argparse.ArgumentParser(description="Archive completed Loft & Free-3D rollouts into immutable Tinker-ready JSONL datasets")
    ap.add_argument(
        "--run",
        action="append",
        required=True,
        help="Run spec `<name>=<out_dir>[:<scene_glob>]` (repeatable)",
    )
    ap.add_argument(
        "--dest",
        default="/Users/nicholasbardy/git/loft/out/tinker_rollouts",
        help="Destination archive root directory",
    )
    ap.add_argument(
        "--repo-root",
        default="/Users/nicholasbardy/git/_wt/v3-vir-integrate",
        help="Base repo root for resolving relative <scene_glob> patterns",
    )
    args = ap.parse_args()

    dest_root = Path(args.dest).expanduser().resolve()
    repo_root = Path(args.repo_root).expanduser().resolve()
    dest_root.mkdir(parents=True, exist_ok=True)

    summaries: list[dict[str, Any]] = []
    for raw_spec in args.run:
        name, run_dir, scene_glob = parse_run_spec(raw_spec)
        man = pack_run(name, run_dir, scene_glob, dest_root, repo_root)
        summaries.append(man)
        print(
            f"[pack-tinker] archived {name} -> {dest_root / name} | "
            f"steps={man['step_count']} router={man['router_count']} renders={man['render_count']} "
            f"out_tok={man['total_output_tokens']:,} reas_tok={man['total_reasoning_tokens']:,} "
            f"raw_session={man['raw_session_present']} files={len(man['files'])}",
            flush=True,
        )

    return 0


if __name__ == "__main__":
    raise SystemExit(main())
