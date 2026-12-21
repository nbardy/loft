#!/usr/bin/env python3
"""Clean Antigravity (agy) local SQLite conversation converter.

Fixes binary protobuf leakage from the ad-hoc /tmp/agy_convert.py script:
- Step 132 tool outputs store terminal payloads in nested protobuf f3[10] -> f10[3]
  (sub[1]=cmd, sub[2]=cwd, sub[3]=exit_code, sub[4]=stdout), NOT raw UTF-8.
- Decodes nested protobuf fields cleanly and strips ANSI, U+FFFD replacement
  chars, and non-whitespace ASCII control characters.
"""
from __future__ import annotations

import glob
import json
import os
import re
import shutil
import sqlite3
from collections import Counter
from pathlib import Path

HOME = Path.home()
SRC = HOME / ".gemini" / "antigravity-cli" / "conversations"
OUT = Path(__file__).resolve().parents[1] / "out/dataset/hf-traces/Antigravity__agy-local/converted"
WORK = Path("/tmp/agywork_clean")

ANSI_RE = re.compile(r"\x1b\[[0-9;?]*[a-zA-Z]|\x1b\][^\x07]*\x07|\x1b[()][0-9A-B]")
CTRL_RE = re.compile(r"[\x00-\x08\x0b\x0c\x0e-\x1f\x7f\ufffd]")
MARKERS = ["/git/loft", ".loft", "loft-v0", "capsules.loft", "serenity-studies", "tools/dev.sh"]


def varint(b: bytes, i: int) -> tuple[int, int]:
    shift = 0
    val = 0
    n = len(b)
    while i < n:
        x = b[i]
        i += 1
        val |= (x & 0x7F) << shift
        if not (x & 0x80):
            return val, i
        shift += 7
    return val, i


def parse_proto(b: bytes) -> dict[int, list]:
    d: dict[int, list] = {}
    i = 0
    n = len(b)
    while i < n:
        tag, i = varint(b, i)
        if tag == 0:
            break
        fn, wt = tag >> 3, tag & 7
        if fn == 0 or fn > 10000:
            break
        if wt == 0:
            val, i = varint(b, i)
        elif wt == 1:
            if i + 8 > n:
                break
            val, i = b[i : i + 8], i + 8
        elif wt == 2:
            ln, i = varint(b, i)
            if ln < 0 or i + ln > n:
                break
            val, i = b[i : i + ln], i + ln
        elif wt == 5:
            if i + 4 > n:
                break
            val, i = b[i : i + 4], i + 4
        else:
            break
        d.setdefault(fn, []).append(val)
    return d


def msg(chunk) -> dict[int, list]:
    return parse_proto(bytes(chunk)) if isinstance(chunk, (bytes, bytearray)) else {}


def sanitize_text(text: str) -> str:
    text = ANSI_RE.sub("", text).replace("\r\n", "\n").replace("\r", "\n")
    text = CTRL_RE.sub("", text)
    return text


def decode_strict_utf8(chunk) -> str | None:
    if not isinstance(chunk, (bytes, bytearray)):
        return None
    try:
        text = bytes(chunk).decode("utf-8", "strict")
    except UnicodeDecodeError:
        return None
    cleaned = sanitize_text(text)
    if not cleaned:
        return ""
    # Reject strings that were mostly control/binary bytes before sanitization
    bad = sum(1 for c in text if ord(c) < 32 and c not in "\n\t\r")
    if bad > max(2, len(text) * 0.05):
        return None
    return cleaned


def decode_loose_utf8(chunk) -> str:
    if not isinstance(chunk, (bytes, bytearray)):
        return ""
    return sanitize_text(bytes(chunk).decode("utf-8", "replace"))


def extract_clean_strings(chunk: bytes, depth: int = 0) -> list[str]:
    """Recursively collect clean UTF-8 leaf strings from a protobuf blob."""
    if depth > 4 or not isinstance(chunk, (bytes, bytearray)):
        return []
    sub = parse_proto(bytes(chunk))
    if not sub:
        s = decode_strict_utf8(chunk)
        return [s] if (s and len(s.strip()) >= 8) else []
    out: list[str] = []
    for vals in sub.values():
        for v in vals:
            if not isinstance(v, (bytes, bytearray)):
                continue
            s = decode_strict_utf8(v)
            if s is not None and len(s.strip()) >= 8:
                out.append(s)
            else:
                out.extend(extract_clean_strings(v, depth + 1))
    return out


def extract_f3_10_output(blob: bytes) -> str:
    """Decode Antigravity step-132 f3[10] nested tool payload cleanly."""
    f10 = parse_proto(blob)
    # Terminal command result: f10[3] -> {1: cmd, 2: cwd, 3: exit_code, 4: stdout}
    if 3 in f10 and isinstance(f10[3][0], (bytes, bytearray)):
        sub = parse_proto(f10[3][0])
        stdout = decode_loose_utf8(sub[4][0]) if 4 in sub else ""
        exit_code = sub[3][0] if (3 in sub and isinstance(sub[3][0], int)) else None
        if stdout.strip():
            prefix = f"[exit_code={exit_code}]\n" if exit_code not in (None, 0) else ""
            return prefix + stdout.strip()
    # Non-terminal structured payload (edits/reads/etc.): pull clean UTF-8 leaves only
    pieces = extract_clean_strings(blob)
    # Dedupe preserving order
    seen: set[str] = set()
    uniq = []
    for p in pieces:
        p = p.strip()
        if p and p not in seen:
            seen.add(p)
            uniq.append(p)
    return "\n".join(uniq)


def model_of(con: sqlite3.Connection) -> str:
    c: Counter[str] = Counter()
    try:
        blobs = [r[0] for r in con.execute("SELECT data FROM gen_metadata")]
    except Exception:
        blobs = []
    for data in blobs:
        for m in re.findall(rb"gemini-4-[a-z0-9.\-]+", data or b""):
            t = m.decode("ascii", "ignore").lower()
            if "neon" in t:
                var = next((v for v in ("-xhigh", "-high", "-medium", "-low") if v in t), "")
                c[f"gemini-4-neon{var}"] += 1
            elif "hydrogen" in t:
                var = next((v for v in ("-xhigh", "-high", "-medium", "-low") if v in t), "")
                c[f"gemini-4-hydrogen-tiered{var}"] += 1
    return c.most_common(1)[0][0] if c else "gemini-4-neon"


def workspace_of(con: sqlite3.Connection) -> list[str]:
    ws = []
    try:
        for (data,) in con.execute("SELECT data FROM trajectory_metadata_blob"):
            for u in re.findall(rb"file://[A-Za-z0-9/._\-]+", data or b""):
                t = u.decode("ascii", "ignore")
                if "/git/" in t or "worktrees" in t:
                    ws.append(t)
    except Exception:
        pass
    return sorted(set(ws))


def main() -> int:
    OUT.mkdir(parents=True, exist_ok=True)
    WORK.mkdir(parents=True, exist_ok=True)
    dbs = sorted(glob.glob(str(SRC / "*.db")))
    kept = 0
    bad_turns = 0
    total_turns = 0
    for srcdb in dbs:
        stem = Path(srcdb).stem
        local = WORK / f"{stem}.db"
        try:
            shutil.copy2(srcdb, local)
            for suf in ("-wal", "-shm"):
                if os.path.exists(srcdb + suf):
                    shutil.copy2(srcdb + suf, str(local) + suf)
            con = sqlite3.connect(local)
            ws = workspace_of(con)
            rows = con.execute("SELECT idx, step_type, step_payload FROM steps ORDER BY idx").fetchall()
            con.close()
        except Exception:
            continue
        finally:
            for suf in ("", "-wal", "-shm"):
                try:
                    os.remove(str(local) + suf)
                except OSError:
                    pass
        turns: list[dict] = []
        for sidx, stype, payload in rows:
            if payload is None:
                continue
            p = parse_proto(payload)
            try:
                if stype == 14 and 19 in p:
                    f19 = msg(p[19][0])
                    text = decode_loose_utf8(f19[2][0]) if 2 in f19 else ""
                    if not text and 3 in f19:
                        f3 = msg(f19[3][0])
                        text = decode_loose_utf8(f3[1][0]) if 1 in f3 else ""
                    if text.strip():
                        turns.append({"role": "user", "text": text.strip()})
                elif stype == 15 and 20 in p:
                    f20 = msg(p[20][0])
                    text = decode_loose_utf8(f20[3][0]) if 3 in f20 else ""
                    if text.strip():
                        turns.append({"role": "assistant", "text": text.strip()})
                    for c in f20.get(7, []):
                        cm = msg(c)
                        if 2 in cm:
                            name = decode_loose_utf8(cm[2][0]).strip()
                            args = decode_loose_utf8(cm[3][0]).strip() if 3 in cm else ""
                            if name:
                                turns.append({"role": "assistant_tool_call", "text": f"{name} {args}".strip()})
                elif stype == 132 and 140 in p:
                    f140 = msg(p[140][0])
                    text = ""
                    if 2 in f140:
                        res = msg(f140[2][0])
                        f1 = decode_loose_utf8(res[1][0]) if 1 in res else ""
                        raw = ""
                        if 3 in res:
                            f3 = msg(res[3][0])
                            if 10 in f3 and isinstance(f3[10][0], (bytes, bytearray)):
                                raw = extract_f3_10_output(bytes(f3[10][0]))
                        if f1 and raw and "truncated" in f1.lower():
                            text = raw
                        elif raw:
                            text = raw
                        else:
                            text = f1
                    if not text.strip():
                        bp = HOME / ".gemini/antigravity-cli/brain" / stem / ".system_generated/steps" / str(sidx) / "output.txt"
                        if bp.is_file():
                            text = sanitize_text(bp.read_bytes().decode("utf-8", "replace"))
                    if text.strip():
                        turns.append({"role": "tool", "text": text.strip()})
                elif stype == 101 and 114 in p:
                    f114 = msg(p[114][0])
                    text = decode_strict_utf8(f114[4][0]) if 4 in f114 else None
                    if not (text and text.strip()):
                        pieces = extract_clean_strings(bytes(p[114][0]))
                        text = max(pieces, key=len) if pieces else ""
                    if text and text.strip():
                        turns.append({"role": "user", "text": text.strip()})
            except Exception:
                continue
        blob = "\n".join(t["text"] for t in turns)
        hits = sum(blob.count(mk) for mk in MARKERS)
        ws_loft = any("/git/loft" in w for w in ws)
        if turns and (ws_loft or hits >= 3):
            kept += 1
            total_turns += len(turns)
            for t in turns:
                if CTRL_RE.search(t["text"]):
                    bad_turns += 1
            with (OUT / f"{stem}.jsonl").open("w") as fh:
                for t in turns:
                    fh.write(json.dumps(t, ensure_ascii=False) + "\n")
    print(json.dumps({"dbs": len(dbs), "kept": kept, "total_turns": total_turns, "bad_turns": bad_turns}))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
