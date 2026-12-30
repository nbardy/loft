"""Prepare masked code infills grounded in both agent writes and a frozen Loft Git tree."""

import argparse
import io
import json
import os
import re
import subprocess
from collections import Counter, defaultdict
from pathlib import Path

import zstandard

from .conditioning import encode, file_sha, read, require, save, sha
from .preserve import inventory, preserve

BASE = "90cc040df179ad1230c16f0e53bc56bc6a2af965"
PATH = re.compile(r"(?:scenes|stdlib)/[a-zA-Z0-9_./-]+\.(?:loft|wgsl)$")
PATCH = re.compile(r"^\*\*\* (?:Add|Update) File: (.+?\.(?:loft|wgsl))\s*$", re.MULTILINE)
HEREDOC = re.compile(
    r"""cat[ \t]*>[ \t]*['"]?([^\s'"<>]+\.(?:loft|wgsl))['"]?[ \t]*<<[ \t]*['"]?(\w+)['"]?[ \t]*\n(.*?)\n\2\b""",
    re.DOTALL,
)
UNSAFE = re.compile(
    r"(?i)loft_\d{4}|/users/|/home/|\.env\b|api[-_ ]?key|bearer\s|secret|password|private key|https?://|<\||tinker://|sk-[\w-]{16,}|[\w.+-]+@[\w.-]+\.\w+"
)
MIN_LINES = 5


def git(repo, *args):
    return subprocess.check_output(["git", "-C", repo, *args], text=True)


def sources(repo, commit, selected=None):
    names = git(repo, "ls-tree", "-r", commit, "--", "scenes", "stdlib").splitlines()
    with subprocess.Popen(
        ["git", "-C", repo, "cat-file", "--batch"], stdin=subprocess.PIPE, stdout=subprocess.PIPE
    ) as p:
        for entry in names:
            info, name = entry.split("\t", 1)
            if not PATH.fullmatch(name) or (selected is not None and name not in selected):
                continue
            blob = info.split()[-1]
            p.stdin.write((blob + "\n").encode())
            p.stdin.flush()
            key, kind, n = p.stdout.readline().split()
            require(key.decode() == blob and kind == b"blob", "unexpected git object")
            text = p.stdout.read(int(n)).decode()
            require(p.stdout.read(1) == b"\n", "short read")
            yield name, blob, text.splitlines()
        p.stdin.close()
        require(p.wait() == 0, "git object reader failed")


def blocks(s):
    """Never evaluate agent commands. Only literal replacement lines can supply evidence."""
    for m in PATCH.finditer(s):
        added = []
        for line in s[m.end() :].splitlines():
            if line.startswith("*** "):
                break
            if line.startswith("+"):
                added.append(line[1:])
            elif added:
                yield m[1], added
                added = []
        if added:
            yield m[1], added
    for m in HEREDOC.finditer(s):
        yield m[1], m[3].splitlines()


def observations(path, origin):
    with io.BufferedReader(zstandard.open(path, "rb")) as f:
        for i, line in enumerate(f):
            if origin == "codex":
                if b'"custom_tool_call"' not in line[:120] and b'"function_call"' not in line[:120]:
                    continue
                obj = json.loads(line)
                if obj.get("type") == "custom_tool_call" and obj.get("name") in ("exec", "apply_patch"):
                    s = obj["input"]
                elif obj.get("type") == "function_call" and obj.get("name") == "exec_command":
                    try:
                        s = json.loads(obj["arguments"])["cmd"]
                    except (ValueError, KeyError):
                        continue
                else:
                    continue
                for path_, lines in blocks(s):
                    yield i, path_, lines
            else:
                obj = json.loads(line)
                if obj["name"] not in ("write_file", "edit_file", "run_command"):
                    continue
                data = json.loads(obj["args"])
                if obj["name"] == "run_command":
                    for path_, lines in blocks(data["CommandLine"]):
                        yield obj["step"], path_, lines
                elif "Edits" in data:
                    for edit in data["Edits"]:
                        yield obj["step"], data["Path"], edit["Replacement"].splitlines()
                else:
                    field = "Content" if obj["name"] == "write_file" else "Replacement"
                    yield obj["step"], data["Path"], data[field].splitlines()


def snapshots(repo, archive, dest):
    vault = archive / "trace-vault"
    verified = archive / "verified"
    seen = set()
    rows = list(map(json.loads, (verified / "verified.jsonl").read_text().splitlines()))
    # Older vaults recorded compressed Codex sessions in a one-time supplemental index.
    supplemental = vault / "compressed-supplement.json"
    if supplemental.exists():
        rows.extend(read(supplemental))
    for r in rows:
        if r["status"] != "snapshot":
            continue
        require(not r["trainable"] and r["id"] not in seen, "unexpected native session")
        seen.add(r["id"])
        if r["origin"] == "agy":
            supp = r["supplement"]
            require(supp["status"] == "extracted", "missing Gemini calls")
            yield r, verified / supp["artifact"], supp["sha256"]
        else:
            yield r, vault / r["artifact"], r["artifact"].split(".")[0]
    # Preserve newly indexed native sessions, without mutating the original vault.
    from .inventory import supplement

    extra = dest / "additional"
    extra.mkdir()
    with (extra / "index.jsonl").open("x") as index:
        for backend, uid, model, path in inventory(repo):
            if uid in seen or not path.is_file():
                continue
            r = preserve(extra, backend, uid, model, path)
            if backend == "agy":
                r["supplement"] = supplement(uid, extra)
            index.write(encode(r) + "\n")
            if r["status"] != "snapshot":
                continue
            if backend == "agy":
                s = r["supplement"]
                if s["status"] == "extracted":
                    yield r, extra / s["artifact"], s["sha256"]
            else:
                yield r, extra / r["artifact"], r["artifact"].split(".")[0]


def windows(lines):
    # Preserve lexical boundaries. Whitespace within a line can be semantically significant.
    for i in range(len(lines) - MIN_LINES + 1):
        body = "\n".join(lines[i : i + MIN_LINES])
        if len(body) >= 110:
            yield i, sha(body.encode())[:32]


def match(lines, authored):
    # Require a contiguous span, not a bag of lines or a shared filename.
    positions = defaultdict(list)
    for i, h in windows(lines):
        positions[h].append(i)
    for j, key in windows(authored):
        for i in positions.get(key, ()):
            if i and j and lines[i - 1] == authored[j - 1]:
                continue
            n = 0
            while i + n < len(lines) and j + n < len(authored) and lines[i + n] == authored[j + n]:
                n += 1
            if n >= MIN_LINES:
                yield i, i + n


def collect(repo, archive, commit, out):
    files = set(
        git(
            repo,
            "diff",
            "--no-renames",
            "--name-only",
            "--diff-filter=AM",
            BASE,
            commit,
            "--",
            "scenes",
            "stdlib",
        ).splitlines()
    )
    targets = {}
    byname = defaultdict(list)
    for name, blob, lines in sources(repo, commit, files):
        targets[name] = [s.strip() for s in lines]
        byname[Path(name).name].append(name)
    stats = defaultdict(Counter)
    with (out / "matches.jsonl").open("x") as records:
        for r, path, digest in snapshots(repo, archive, out):
            origin = r["origin"]
            counts = stats[origin]
            counts["sessions"] += 1
            require(path.name == path.resolve().name and file_sha(path) == digest, "changed trace")
            wrote = matched = False
            for step, raw, body in observations(path, origin):
                names = byname.get(Path(raw).name, ())
                if not raw.endswith((".loft", ".wgsl")):
                    continue
                wrote = True
                if not names or len(body) < MIN_LINES:
                    continue
                exact = [n for n in names if raw == n or raw.endswith("/" + n)]
                if not exact and (len(names) != 1 or "/" in raw.removeprefix("./")):
                    continue
                for name in exact or names:
                    for a, b in match(targets[name], [s.strip() for s in body]):
                        matched = True
                        records.write(
                            encode(
                                {
                                    "session": r["id"],
                                    "models": r["models"],
                                    "origin": origin,
                                    "evidence_sha256": digest,
                                    "step": step,
                                    "path": name,
                                    "start": a,
                                    "end": b,
                                }
                            )
                            + "\n"
                        )
            counts["literal_write_sessions"] += int(wrote)
            counts["matched_sessions"] += int(matched)
    return stats


def scan(repo, archive, revision, out):
    out.mkdir(parents=True, exist_ok=False)
    ref = git(repo, "rev-parse", "--verify", revision + "^{commit}").strip()
    stats = collect(repo, archive, ref, out)
    report = {
        "snapshot": ref,
        "stdlib": git(repo, "rev-parse", ref + ":stdlib").strip(),
        "base": BASE,
        "native": stats,
        "matches_sha256": file_sha(out / "matches.jsonl"),
    }
    save(out / "scan.json", report)
    print(encode(report))


def normalized(lines):
    return [s.strip() for s in lines]


def fingerprints(lines):
    return {key for _, key in windows(normalized(lines))}


def family(name):
    return re.sub(r"_v[0-9]+$", "", "/".join(name.split("/")[:2]))


def spans(evidence, lines):
    """Keep one attribution per line. Split long writes at declaration boundaries."""
    used = set()
    for e in sorted(evidence, key=lambda x: (x["start"] - x["end"], x["session"], x["step"])):
        lo = e["start"]
        while lo < e["end"]:
            if lo in used:
                lo += 1
                continue
            hi = lo
            chars = 0
            while hi < e["end"] and hi not in used:
                if chars > 8000 and re.match(r"^(fn|struct|kind|space|const)\s", lines[hi]):
                    break
                if chars + len(lines[hi]) > 16000 and hi > lo:
                    break
                chars += len(lines[hi]) + 1
                hi += 1
            used.update(range(lo, hi))
            if hi - lo >= MIN_LINES:
                yield lo, hi, e
            lo = hi


def segment(name, blob, lines, lo, hi, e, report):
    # No original prompt, tool input, model commentary or output enters the prompt or label.
    # For a new module retain its opening in context so the model sees the interface.
    if lo == 0 and hi >= 16:
        lo = min(10, hi // 4)
    pre = "\n".join(lines[max(0, lo - 60) : lo])[-5000:]
    post = "\n".join(lines[hi : hi + 30])[:2500]
    answer = "\n".join(lines[lo:hi]).strip()
    if len(answer) < 220 or len(answer) > 16000 or len(pre) + len(post) < 40:
        return None
    if sum(bool(s.strip()) and not s.lstrip().startswith(("//", "#")) for s in lines[lo:hi]) < 4:
        return None
    if UNSAFE.search(f"{name}\n{pre}\n{answer}\n{post}") or answer in pre or answer in post:
        return None
    key = sha(answer.encode())
    model = "+".join(e["models"]) or "unknown"
    prompt = (
        f"Complete the missing code in {name}. Return only the omitted source.\n{pre}\n<missing-code>\n{post}"
    )
    return {
        "schema_version": "loft.sft.segment.v2",
        "source_model": model,
        "source_file": name,
        "source_study_id": family(name),
        "source_spec_id": key,
        "quality_label": "repository_matched",
        "provenance": {
            "commit": report["snapshot"],
            "stdlib_tree": report["stdlib"],
            "blob": blob,
            "lines_inclusive": [lo + 1, hi],
            "evidence": e,
        },
        "turns": [
            {"role": "system", "content": "Write Loft and WGSL source for the Loft repository.", "mask": 0},
            {"role": "user", "content": prompt, "mask": 0},
            {"role": "assistant", "content": answer, "mask": 1},
        ],
    }


def select(repo, folder):
    meta = read(folder / "scan.json")
    require(file_sha(folder / "matches.jsonl") == meta["matches_sha256"], "evidence mismatch")
    bypath = defaultdict(list)
    for line in (folder / "matches.jsonl").read_text().splitlines():
        e = json.loads(line)
        bypath[e["path"]].append(e)
    prior = set()
    for _, _, lines in sources(repo, BASE):
        prior.update(fingerprints(lines))
    seeds = repo / "out/seeds_v1_unified"
    seedkeys = set()
    for i in range(1, 271):
        base = seeds / f"loft_{i:04d}"
        require((base / "scene.loft").is_file(), "incomplete seed catalog")
        for p in base.iterdir():
            if p.suffix in (".loft", ".wgsl") and p.is_file():
                seedkeys.update(fingerprints(p.read_text().splitlines()))
    pool = defaultdict(list)
    reasons = Counter()
    seen = set()
    for name, blob, lines in sources(repo, meta["snapshot"], bypath):
        if {"verify", "tests", "probes", "fixtures"} & set(Path(name).parts):
            reasons["verification_files"] += 1
            continue
        for a, b, e in spans(bypath[name], lines):
            rec = segment(name, blob, lines, a, b, e, meta)
            if rec is None:
                reasons["unsafe_or_insufficient_context"] += 1
                continue
            target = rec["turns"][-1]["content"].splitlines()
            keys = fingerprints(target)
            context = fingerprints(rec["turns"][1]["content"].splitlines())
            if not keys or keys & seedkeys or context & seedkeys:
                reasons["seed_overlap_or_low_information"] += 1
                continue
            if keys & prior:
                reasons["prior_source_overlap"] += 1
                continue
            if keys & seen or rec["source_spec_id"] in seen:
                reasons["repeat"] += 1
                continue
            seen.update(keys)
            seen.add(rec["source_spec_id"])
            pool[family(name)].append((rec, keys, context))
    require(len(pool) >= 2, "too few distinct families to split")
    # Reserve whole families. Remove any train example exposing dev targets, even through its prompt.
    dev = {"scenes/north_shore", "stdlib/botany", "stdlib/textures"} & set(pool)
    require(dev and set(pool) - dev, "reserved families missing or no train families")
    # A single session may touch both a scene and a shared library. Discard its dev rows.
    training_sessions = {
        r["provenance"]["evidence"]["session"] for k in pool if k not in dev for r, _, _ in pool[k]
    }
    hold = {h for k in dev for _, keys, _ in pool[k] for h in keys}
    dev_context = {h for k in dev for _, _, ctx in pool[k] for h in ctx}
    bysplit = {}
    for split in ("train", "dev"):
        records = []
        for k, items in pool.items():
            if (k in dev) != (split == "dev"):
                continue
            for rec, keys, context in items:
                if split == "train" and ((keys | context) & hold or keys & dev_context):
                    reasons["dev_overlap"] += 1
                    continue
                if split == "dev" and rec["provenance"]["evidence"]["session"] in training_sessions:
                    reasons["shared_session"] += 1
                    continue
                records.append(rec)
        require(records, "empty partition")
        with (folder / (split + ".jsonl")).open("x") as stream:
            for i, r in enumerate(records):
                stream.write(encode(dict(r, global_index=i, split=split)) + "\n")
        bysplit[split] = {
            "rows": len(records),
            "families": Counter(r["source_study_id"] for r in records),
            "files": len({r["source_file"] for r in records}),
            "languages": Counter(Path(r["source_file"]).suffix for r in records),
            "sessions": len({r["provenance"]["evidence"]["session"] for r in records}),
            "models": Counter(r["source_model"] for r in records),
            "sha256": file_sha(folder / (split + ".jsonl")),
        }
    save(folder / "selection.json", {"partitions": bysplit, "excluded": reasons})
    print(encode(bysplit))


def prepare_tokens(folder):
    from inkling_sft_train import prepare

    from .conditioning import tokenizer

    selection = read(folder / "selection.json")
    stats = {}
    partitions = {}
    for split, meta in selection["partitions"].items():
        identities = set()
        partitions[split] = identities
        raw = folder / (split + ".jsonl")
        require(file_sha(raw) == meta["sha256"], "changed segments")
        dst = folder / (split + "-prepared")
        require(not dst.exists(), "use a fresh token output")
        result = prepare(raw, dst, effort=0.0, max_length=32768, workers=1)
        require(result["prepared"] == meta["rows"], "renderer skipped a segment")
        with (dst / "prepared.jsonl").open() as data, raw.open() as segment_file:
            for line, src in zip(data, segment_file, strict=True):
                r = json.loads(line)
                src = json.loads(src)
                require(
                    r["source_spec_id"] == src["source_spec_id"]
                    and r["messages"][-1]["content"] == src["turns"][-1]["content"],
                    "changed target",
                )
                identities.update(
                    (
                        src["source_file"],
                        src["source_study_id"],
                        src["source_spec_id"],
                        src["provenance"]["evidence"]["session"],
                    )
                )
                m = r["mask"]
                require(m[0] == 0 and m[-1] == 1 and sum(m) > 1 and m == sorted(m), "unexpected prefix loss")
                # Inkling TML v0 includes the assistant role and stop markers in the loss.
                ids = r["tokens"][m.index(1) :]
                require(
                    ids[:2] == [200001, 200004] and ids[-2:] == [200010, 200006],
                    "unexpected message boundary",
                )
                require(
                    tokenizer().decode(ids[2:-2]) == src["turns"][-1]["content"], "loss differs from source"
                )
        stats[split] = {
            k: result[k]
            for k in ("prepared", "trained_tokens", "total_tokens", "max_tokens_seen", "by_model")
        }
    require(partitions["train"].isdisjoint(partitions["dev"]), "cross-split source, session or target")
    save(folder / "tokens.json", stats)
    print(encode(stats))


def main():
    os.umask(0o077)
    parser = argparse.ArgumentParser(description=__doc__)
    sub = parser.add_subparsers(dest="command", required=True)
    a = sub.add_parser("scan")
    a.add_argument("repo", type=Path)
    a.add_argument("archive", type=Path)
    a.add_argument("revision")
    a.add_argument("out", type=Path)
    b = sub.add_parser("select")
    b.add_argument("repo", type=Path)
    b.add_argument("out", type=Path)
    sub.add_parser("prepare").add_argument("out", type=Path)
    args = parser.parse_args()
    match args.command:
        case "scan":
            scan(args.repo.resolve(), args.archive, args.revision, args.out)
        case "select":
            select(args.repo.resolve(), args.out)
        case "prepare":
            prepare_tokens(args.out)


if __name__ == "__main__":
    main()
