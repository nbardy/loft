"""Verify the private vault. Keep native and older converted evidence separate."""

import hashlib
import os
import re
from collections import Counter
from pathlib import Path

import zstandard as zstd

from .conditioning import encode, file_sha, loads, require, save
from .preserve import AGY, ART, database


def supplement(uid, output):
    """Recover unabridged Gemini tool calls from visible step fields, never hidden text."""
    from agy_convert import msg, parse_proto

    require(re.fullmatch("[a-f0-9-]{36}", uid), "invalid conversation")
    path = AGY / "conversations" / (uid + ".db")
    if not path.is_file():
        return {"status": "absent"}
    dest = output / (uid + ".calls.jsonl.zst")
    count = refs = 0
    with database(path) as db, zstd.open(dest, "xb") as f:
        for index, blob in db.execute("select idx,step_payload from steps where step_type=15 order by idx"):
            if not blob:
                continue
            for main in parse_proto(blob).get(20, []):
                for data in msg(main).get(7, []):
                    tool = msg(data)
                    if 2 not in tool or 3 not in tool:
                        continue
                    row = {"step": index, "name": tool[2][0].decode(), "args": tool[3][0].decode()}
                    line = encode(row).encode()
                    refs += int(bool(ART.search(line)))
                    f.write(line + b"\n")
                    count += 1
    return {
        "status": "extracted",
        "calls": count,
        "code_calls": refs,
        "artifact": dest.name,
        "sha256": file_sha(dest),
    }


def inventory(vault, output):
    os.umask(0o077)
    output.mkdir(parents=True, exist_ok=False)
    stats = Counter()
    members = set()
    native = set()
    seen = set()
    rows = list(map(loads, (vault / "index.jsonl").read_text().splitlines()))
    # UUID matches are stronger than filenames or recompressed byte counts.
    for r in rows:
        if r["status"] == "snapshot":
            native.add(r["id"])
    with (output / "verified.jsonl").open("x") as f:
        for r in rows:
            name, origin = r["id"], r["origin"]
            require(r["trainable"] is False, "raw trace enabled for training")
            if r["status"] in ("absent", "incomplete"):
                stats[origin + "_" + r["status"]] += 1
                continue
            artifact = r["artifact"]
            require(re.fullmatch(r"[a-f0-9]{64}\.(archive|jsonl)\.zst", artifact), "bad artifact name")
            p = vault / artifact
            if r["status"] == "snapshot":
                require(file_sha(p) == artifact.split(".")[0], "snapshot hash mismatch")
                stats[origin + "_sessions"] += 1
                stats[origin + "_with_code_refs"] += int(bool(r.get("code_refs")))
                if origin == "agy":
                    extra = supplement(name, output)
                    r["supplement"] = extra
                    stats["agy_db_" + extra["status"]] += 1
                    stats["agy_db_with_code_refs"] += int(bool(extra.get("code_calls")))
            else:
                require(r["status"] == "archived_member", "unknown receipt")
                with zstd.open(p, "rb") as reader:
                    h = hashlib.file_digest(reader, "sha256").hexdigest()
                require(h == r["source_sha256"] == artifact.split(".")[0], "archive member mismatch")
                if Path(name).name.startswith("._") or "hf-pelican-astra" in name:
                    stats["sidecars_or_offtopic"] += 1
                    continue
                if h in seen or Path(name).stem in native:
                    stats["archive_overlap"] += 1
                    continue
                seen.add(h)
                members.add(name)
                stats[origin + "_members"] += 1
            f.write(encode(r) + "\n")
    stats["rollout_pairs"] = sum(
        n.endswith("/transcript.jsonl") and str(Path(n).with_name("trace_metadata.json")) in members
        for n in members
    )
    save(output / "summary.json", stats)
    print(dict(stats))
