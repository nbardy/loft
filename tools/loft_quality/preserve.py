"""Preserve Loft-specific public turns locally. Never import these directly as labels."""

from __future__ import annotations

import argparse
import hashlib
import io
import json
import os
import re
import sqlite3
import subprocess
import tarfile
from collections import Counter
from contextlib import closing
from pathlib import Path
from urllib.parse import unquote

import zstandard as zstd

HOME = Path.home()
AGY = HOME / ".gemini/antigravity-cli"
CODEX = HOME / ".codex"
ART = re.compile(rb"\.(?:loft|wgsl)\b", re.IGNORECASE)
IMAGE = re.compile(rb"data:image/|\.(?:webp|png|jpg)\b", re.IGNORECASE)
SOURCES = {"codex": CODEX / "state_5.sqlite", "agy": AGY / "conversation_summaries.db"}


def database(p):
    return closing(sqlite3.connect(p.as_uri() + "?mode=ro", uri=True, timeout=4))


def relevant(cwd, roots):
    return any(
        unquote(cwd.removeprefix("file://")).rstrip("/") == x
        or unquote(cwd.removeprefix("file://")).startswith(x + "/")
        for x in roots
    )


def inventory(root):
    roots = {str(root)}
    git = subprocess.check_output(["git", "-C", str(root), "worktree", "list", "--porcelain"], text=True)
    roots.update(line[9:] for line in git.splitlines() if line.startswith("worktree "))
    with database(SOURCES["codex"]) as db:
        stmt = "select id,model,cwd,rollout_path,git_origin_url from threads where model like '%astra%'"
        for uid, model, cwd, path, origin in db.execute(stmt):
            if uid == os.getenv("CODEX_THREAD_ID"):
                continue
            if not (
                relevant(cwd, roots)
                or re.search(r"[:/]loft(?:\.git)?/?$", origin or "")
                or re.search(r"/git/_wt/loft[-_]", cwd)
            ):
                continue
            source = Path(path).expanduser()
            if not source.resolve().is_relative_to(CODEX) or source.suffix != ".jsonl":
                continue
            yield "codex", uid, model, source
    with database(SOURCES["agy"]) as db:
        for uid, uris in db.execute("select conversation_id,workspace_uris from conversation_summaries"):
            if not re.fullmatch("[a-f0-9-]{36}", uid):
                continue
            if any(relevant(s, roots) or "/git/_wt/loft-" in s for s in json.loads(uris or "[]")):
                yield "agy", uid, None, AGY / "brain" / uid / ".system_generated/logs/transcript.jsonl"


def visible(v, backend):
    if backend == "codex":
        if v.get("type") != "response_item":
            return
        p = v["payload"]
        if p["type"] == "message":
            if p["role"] not in ("assistant", "user"):
                return
        elif p["type"] not in (
            "custom_tool_call",
            "custom_tool_call_output",
            "function_call",
            "function_call_output",
        ):
            return
        return p
    if v.get("type") in ("USER_INPUT", "PLANNER_RESPONSE", "GENERIC"):
        return {
            k: v[k]
            for k in ("step_index", "type", "model", "content", "tool_calls", "exit_code", "truncated_fields")
            if k in v
        }


def preserve(folder, backend, uid, model, path):
    if not path.is_file() and backend == "codex" and Path(str(path) + ".zst").is_file():
        path = Path(str(path) + ".zst")
    info = {"origin": backend, "id": uid, "source": str(path), "trainable": False}
    if not path.is_file():
        return dict(info, status="absent")
    # Freeze a byte boundary so a live agent cannot extend the capture indefinitely.
    compressed = path.suffix == ".zst"
    n = path.stat().st_size
    # Archived sessions are immutable. Hash decompressed JSONL bytes, as with live sessions.
    source = io.BufferedReader(zstd.open(path, "rb")) if compressed else path.open("rb")
    digest = hashlib.sha256()
    counts = Counter()
    names = Counter()
    if model:
        names[model] += 1
    tmp = folder / (hashlib.sha256(str(path).encode()).hexdigest() + ".part")
    with source as stream, tmp.open("xb") as file, zstd.ZstdCompressor(level=2).stream_writer(file) as writer:
        while compressed or stream.tell() < n:
            line = stream.readline() if compressed else stream.readline(n - stream.tell())
            if not line:
                break
            digest.update(line)
            try:
                v = json.loads(line)
            except (ValueError, UnicodeError):
                counts["unparsed"] += 1
                continue
            row = visible(v, backend)
            if not row:
                continue
            if backend == "agy" and row.get("model"):
                names[row["model"]] += 1
            data = json.dumps(row, ensure_ascii=False, separators=(",", ":")).encode() + b"\n"
            counts["turns"] += 1
            counts["code_refs"] += int(bool(ART.search(data)))
            counts["image_refs"] += int(bool(IMAGE.search(data)))
            writer.write(data)
        pos = stream.tell()
        if compressed:
            n = pos
    with tmp.open("rb") as f:
        h = hashlib.file_digest(f, "sha256").hexdigest()
    dest = folder / (h + ".jsonl.zst")
    tmp.replace(dest)
    return dict(
        info,
        status="snapshot" if pos == n and counts["turns"] else "incomplete",
        models=sorted(names),
        bytes_read=pos,
        source_sha256=digest.hexdigest(),
        artifact=dest.name,
        **counts,
    )


def archives(folder, receipts, cache):
    for name in ["dataset", "rollouts"]:
        r = json.loads((receipts / f"2026-12-26-hf-bundle-loft-out-{name}-receipt.json").read_bytes())
        if r["repo_id"] != "Nbardy/archive-loft-out-" + name or not r["private"]:
            raise ValueError("wrong archive identity")
        path = cache / ("datasets--Nbardy--archive-loft-out-" + name) / "blobs" / r["sha256"]
        if not path.is_file():
            yield {"origin": name, "status": "bundle_missing", "sha256": r["sha256"], "trainable": False}
            continue
        with path.open("rb") as raw:
            if hashlib.file_digest(raw, "sha256").hexdigest() != r["sha256"]:
                raise ValueError("bundle checksum")
        with (
            path.open("rb") as raw,
            zstd.ZstdDecompressor().stream_reader(raw) as reader,
            tarfile.open(fileobj=reader, mode="r|") as archive,
        ):
            for member in archive:
                key = member.name
                if not member.isfile() or Path(key).name.startswith("._"):
                    continue
                if not (
                    key.startswith("dataset/hf-traces/Antigravity__agy-local/converted/")
                    and key.endswith(".jsonl")
                    or key.startswith("dataset/loft-traces-v1/sft-segments/")
                    and "astra" in key
                    and key.endswith(".jsonl")
                    or key in ("dataset/loft-harvest/traces.jsonl", "dataset/loft-harvest/traces.input.jsonl")
                    or name == "rollouts"
                    and key.endswith(("/trace_metadata.json", "/transcript.jsonl"))
                ):
                    continue
                # Keep byte-exact copies under content hashes, never extract archive paths.
                tmp = folder / "member.part"
                h = hashlib.sha256()
                with (
                    archive.extractfile(member) as src,
                    tmp.open("xb") as f,
                    zstd.ZstdCompressor(level=2).stream_writer(f) as writer,
                ):
                    while data := src.read(1024 * 1024):
                        h.update(data)
                        writer.write(data)
                dest = folder / (h.hexdigest() + ".archive.zst")
                tmp.replace(dest)
                yield {
                    "origin": name,
                    "id": key,
                    "status": "archived_member",
                    "source_sha256": h.hexdigest(),
                    "bytes_read": member.size,
                    "artifact": dest.name,
                    "trainable": False,
                    "revision": r["revision"],
                }


def main():
    p = argparse.ArgumentParser()
    p.add_argument("repo", type=Path)
    p.add_argument("out", type=Path)
    args = p.parse_args()
    os.umask(0o077)
    dest = args.out.resolve()
    dest.mkdir(parents=True, exist_ok=False)
    counts = Counter()
    with (dest / "index.jsonl").open("x") as index:

        def record(entry):
            index.write(json.dumps(entry) + "\n")
            index.flush()
            counts[entry["origin"] + "/" + entry["status"]] += 1

        for src in inventory(args.repo.resolve()):
            record(preserve(dest, *src))
        print(dict(counts), flush=True)
        for rec in archives(dest, HOME / "git/cleanup_tools/reports", HOME / ".cache/huggingface/hub"):
            record(rec)
    (dest / "counts.json").write_text(json.dumps(counts, indent=2))
    print(dict(counts))


if __name__ == "__main__":
    main()
