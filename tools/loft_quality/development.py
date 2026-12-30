"""Collect direct Loft development conversations separately from delegated runs and corrective RL."""

import argparse
import io
import json
import os
import re
from collections import Counter
from pathlib import Path
from urllib.parse import unquote

import zstandard
from agy_convert import extract_f3_10_output, msg, parse_proto

from .conditioning import encode, file_sha, read, require, save
from .midtrain import git
from .preserve import AGY, CODEX, SOURCES, database, preserve, relevant

UID = re.compile(r"[a-f0-9-]{36}")
TOPICS = {
    "engine": r"\bcrates/loft|\.rs\b|cargo (?:test|build|check)|tools/dev\.sh|loft-passes",
    "library": r"\bstdlib/|stdlib::",
    "scene": r"\bscenes/|\.loft\b",
    "shader": r"\.wgsl\b",
    "visual": r"\.(?:png|webp|jpg)\b|view_image",
}
EXCLUDE = re.compile(
    r"(?i)loft_\d{4}|hill-climb-01|visual-critique-01|quality-replay-01|tinker://|corrective sft|gdpo|cispo|pass25-gdpo"
)
SENSITIVE = re.compile(
    r"(?i)api[ _-]?key|password|authorization:|bearer |private key|\.env\b|sk-[\w-]{16,}|[A-Za-z0-9+/]{120,}|<\|"
)
START = re.compile(
    r"^(# AGENTS.md|<environment_context>|<permissions|<INSTRUCTIONS>|<turn_aborted>|<subagent_notification>|<system-reminder>|<user_instructions>)"
)


def root_of(uid, parents):
    seen = set()
    while parents.get(uid):
        require(uid not in seen, "cyclic session lineage")
        seen.add(uid)
        uid = parents[uid]
    return uid


def expedition_roots(repo, home):
    # Removed worktrees are absent from git worktree list. Bind each run by its recorded repo.
    runs = {}
    for state in (home / ".expedition/runs").glob("*/state.json"):
        data = read(state)
        if data.get("repo") == str(repo):
            runs[str(state.parent)] = data["base"]
    return runs


def workspaces(repo):
    paths = {str(repo)}
    for line in git(repo, "worktree", "list", "--porcelain").splitlines():
        if line.startswith("worktree "):
            paths.add(line[9:])
    runs = expedition_roots(repo, Path.home())
    paths.update(runs)
    for ref in git(repo, "branch", "--list", "study/maw-*", "--format=%(refname:short)").splitlines():
        paths.add(str(repo.parent / "_wt" / ref.split("/")[-1]))
    return paths, runs


def field(obj, n):
    raw = obj.get(n, [b""])[0]
    return raw.decode("utf8", errors="replace") if isinstance(raw, bytes) else ""


def gemini_step(kind, blob):
    # Only public message fields cross-checked against exported content. Never export the entire planner or a system checkpoint.
    record = parse_proto(blob)
    match kind:
        case 14:
            user = msg(record[19][0])
            text = field(user, 2)
            if not text and 3 in user:
                text = field(msg(user[3][0]), 1)
            return {"role": "user", "text": text}
        case 15:
            assistant = msg(record[20][0])
            calls = []
            for item in assistant.get(7, []):
                call = msg(item)
                calls.append({"name": field(call, 2), "args": field(call, 3)})
            # Planner field 1 is the reply shown in transcript_full. Field 3 is not a reply.
            return {"role": "assistant", "text": field(assistant, 1), "calls": calls}
        case 132:
            tool = msg(record[140][0])
            response = msg(tool[2][0]) if 2 in tool else {}
            text = field(response, 1)
            if 3 in response:
                payload = msg(response[3][0])
                if 10 in payload and isinstance(payload[10][0], bytes):
                    text = extract_f3_10_output(payload[10][0]) or text
            return {"role": "tool", "text": text}
        case _:
            raise ValueError("unexpected step type")


def public_content(kind, text):
    # AGY appends IDE metadata after the user request. It is not part of the brief.
    if kind == "USER_INPUT" and text.startswith("<USER_REQUEST>"):
        return text.partition("</USER_REQUEST>")[0].removeprefix("<USER_REQUEST>").strip()
    return text


def gemini(folder, uid):
    path = AGY / "conversations" / (uid + ".db")
    if not path.is_file():
        return {"status": "absent"}
    tail = AGY / "brain" / uid / ".system_generated/logs/transcript_full.jsonl"
    visible = {}
    models = set()
    if tail.is_file():
        for line in tail.read_bytes().splitlines():
            x = json.loads(line)
            if x.get("model"):
                models.add(x["model"])
            if x["type"] in ("USER_INPUT", "GENERIC", "PLANNER_RESPONSE"):
                visible[x["step_index"]] = public_content(x["type"], x.get("content") or "")
    counts = Counter()
    dest = folder / (uid + ".jsonl.zst")
    with database(path) as db, zstandard.open(dest, "xb") as out:
        db.execute("BEGIN")
        steps = db.execute("select count(*) from steps").fetchone()[0]
        for i, kind, blob in db.execute(
            "select idx,step_type,step_payload from steps where step_type in (14,15,132) order by idx"
        ):
            if not blob:
                counts["empty_payload"] += 1
                continue
            row = gemini_step(kind, blob)
            if isinstance(visible.get(i), str) and visible[i] and kind in (14, 15):
                if row["text"] == visible[i]:
                    counts["public_text_matches"] += 1
                else:
                    counts["used_exported_text"] += 1
                row["text"] = visible[i]
            if not row["text"] and not row.get("calls"):
                counts["empty_" + row["role"]] += 1
                continue
            counts[row["role"]] += 1
            if i not in visible:
                counts["outside_tail"] += 1
            out.write((encode({"step": i, **row}) + "\n").encode())
    return {
        "status": "snapshot",
        "path": str(dest),
        "sha256": file_sha(dest),
        "steps": steps,
        "models_in_tail": sorted(models),
        "counts": counts,
    }


def index(repo, old, prev, folder, plan):
    paths, runs = workspaces(repo)
    previous = {
        r["id"]: r
        for path in (old / "verified/verified.jsonl", prev / "candidates/additional/index.jsonl")
        for r in map(json.loads, path.read_text().splitlines())
        if r["status"] == "snapshot"
    }
    with database(SOURCES["agy"]) as db:
        data = list(
            db.execute(
                "select conversation_id,parent_conversation_id,workspace_uris from conversation_summaries"
            )
        )
    parents = {uid: parent for uid, parent, _ in data}
    for uid, parent, uris in data:
        matches = [unquote(u.removeprefix("file://")) for u in json.loads(uris or "[]") if relevant(u, paths)]
        if not matches or not UID.fullmatch(uid):
            continue
        cwd = matches[0]
        run = next((p for p in runs if relevant(cwd, {p})), None)
        key = root_of(uid, parents)
        if key in plan["exclude"]:
            continue
        # A headless worker can have no parent. Direct sessions are enumerated separately.
        kind = (
            "expedition"
            if run
            else "worker"
            if parent
            else "interactive"
            if uid in plan["direct"]
            else "other"
        )
        yield {
            "id": uid,
            "provider": "agy",
            "kind": kind,
            "root": key,
            "workspace": cwd,
            "base": runs[run] if run else None,
            "prior": uid in previous,
            **gemini(folder, uid),
        }
    with database(SOURCES["codex"]) as db:
        parents = {
            child: parent
            for parent, child in db.execute("select parent_thread_id,child_thread_id from thread_spawn_edges")
        }
        data = list(
            db.execute(
                "select id,model,source,cwd,git_origin_url,rollout_path,git_sha from threads where model like '%astra%' and created_at>=strftime('%s','2026-12-21')"
            )
        )
    for uid, model, source, cwd, origin, rollout, base in data:
        root = root_of(uid, parents)
        if root in plan["exclude"] or uid in plan["exclude"] or root == os.getenv("CODEX_THREAD_ID"):
            continue
        if not (relevant(cwd, paths) or re.search(r"[:/]loft(?:\.git)?/?$", origin or "") or uid in previous):
            continue
        path = Path(rollout).expanduser()
        require(path.resolve().is_relative_to(CODEX) and UID.fullmatch(uid), "unexpected Codex source")
        kind = (
            "interactive"
            if uid in plan["direct"] and root == uid
            else "worker"
            if uid != root
            else "expedition"
            if relevant(cwd, set(runs))
            else "other"
        )
        meta = {
            "id": uid,
            "provider": "codex",
            "kind": kind,
            "root": root,
            "workspace": cwd,
            "base": base,
            "prior": uid in previous,
            "model": model,
        }
        saved = previous.get(uid)
        if saved and (not path.is_file() or path.stat().st_size == saved["bytes_read"]):
            vault = (
                old / "trace-vault"
                if (old / "trace-vault" / saved["artifact"]).exists()
                else prev / "candidates/additional"
            )
        else:
            vault = folder
            saved = preserve(folder, "codex", uid, model, path)
        if saved["status"] != "snapshot":
            yield {**meta, "status": saved["status"]}
            continue
        yield {
            **meta,
            "status": "snapshot",
            "path": str(vault / saved["artifact"]),
            "sha256": saved["artifact"].split(".")[0],
        }


def events(meta):
    with io.BufferedReader(zstandard.open(meta["path"], "rb")) as src:
        for i, line in enumerate(src):
            x = json.loads(line)
            if meta["provider"] == "agy":
                yield x["step"], x["role"], x["text"], x.get("calls", []), False
            elif x["type"] == "message":
                text = "\n".join(
                    p.get("text", "")
                    for p in x["content"]
                    if p.get("type") in ("input_text", "output_text", "text")
                )
                yield i, x["role"], text, [], x.get("phase") == "final_answer"
            elif x["type"] in ("function_call", "custom_tool_call"):
                yield (
                    i,
                    "assistant",
                    "",
                    [{"name": x["name"], "args": x.get("arguments", x.get("input", ""))}],
                    False,
                )
            else:
                # Never copy terminal dumps or base64 into a conversational target.
                yield i, "tool", "", [], False


def clean(s):
    s = re.sub(r"<image [^>]*>|</image>", "[attached image]", s)
    s = re.sub(r"/var/folders/[^\s)]+", "[temporary file]", s)
    return re.sub(r"/Users/[^/\s]+/", "~/", s).strip()


def conversations(meta):
    user = []
    calls = Counter()
    topics = Counter()
    start = None
    tools = 0
    unsafe = False
    for idx, role, text, actions, final in events(meta):
        if role == "user":
            if not text.strip() or START.match(text.lstrip()):
                continue
            if start is None:
                start = idx
            user.append(clean(text))
            continue
        if start is None:
            continue
        if role == "tool":
            tools += 1
            continue
        for act in actions:
            s = act["args"]
            calls[act["name"]] += 1
            unsafe |= bool(EXCLUDE.search(s))
            for k, pattern in TOPICS.items():
                if re.search(pattern, s):
                    topics[k] += 1
        if not (final or (meta["provider"] == "agy" and text.strip() and not actions)):
            continue
        prompt = "\n\n".join(user)
        answer = clean(text)
        combined = prompt + "\n" + answer
        if (
            topics
            and calls
            and not unsafe
            and not EXCLUDE.search(combined)
            and not SENSITIVE.search(combined)
            and 8 <= len(prompt) <= 12000
            and 120 <= len(answer) <= 20000
        ):
            yield {
                "id": meta["id"],
                "provider": meta["provider"],
                "range": [start, idx],
                "base": meta["base"],
                "topic_calls": dict(topics),
                "tool_results": tools,
                "calls": dict(calls),
                "trainable": False,
                "request": prompt,
                "reply": answer,
            }
        start = None
        user = []
        tools = 0
        unsafe = False
        calls.clear()
        topics.clear()


def capture(repo, old, prev, folder, plan):
    require(
        set(plan) == {"exclude", "direct"} and not (set(plan["exclude"]) & set(plan["direct"])),
        "invalid scope",
    )
    direct = set()
    folder.mkdir(parents=True, exist_ok=False)
    extra = folder / "captures"
    extra.mkdir()
    counts = Counter()
    topics = Counter()
    with (folder / "index.jsonl").open("x") as log, (folder / "direct-review.jsonl").open("x") as out:
        for r in index(repo, old, prev, extra, plan):
            r["trainable"] = False
            if r["status"] == "snapshot":
                require(file_sha(r["path"]) == r["sha256"], "capture digest changed")
                if r["kind"] == "interactive":
                    direct.add(r["id"])
                    r["project"] = plan["direct"][r["id"]]
                    r["windows"] = 0
                    for item in conversations(r):
                        r["windows"] += 1
                        topics.update(item["topic_calls"].keys())
                        out.write(encode(dict(item, project=r["project"])) + "\n")
                if not r["prior"]:
                    counts[r["provider"] + "/new"] += 1
            counts["/".join((r["provider"], r["status"], r["kind"]))] += 1
            log.write(encode(r) + "\n")
            log.flush()
    require(direct == set(plan["direct"]), "missing direct session")
    report = {"coverage": dict(counts), "direct_windows_by_topic": dict(topics)}
    save(folder / "report.json", report)
    print(encode(report))


if __name__ == "__main__":
    os.umask(0o077)
    parser = argparse.ArgumentParser(description=__doc__)
    for arg in ("repo", "old", "prev", "folder", "scope"):
        parser.add_argument(arg, type=Path)
    a = parser.parse_args()
    capture(a.repo.resolve(), a.old, a.prev, a.folder.resolve(), read(a.scope))
