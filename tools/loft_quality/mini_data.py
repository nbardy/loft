"""Prepare Mini from the five frozen Loft schedules and the later developer pass."""

import json
import os
from collections import Counter
from pathlib import Path

import inkling_vl_sft_run as vl
import numpy as np
import tinker
from tinker_cookbook import model_info
from tinker_cookbook.tokenizer_utils import get_tokenizer

from .conditioning import file_sha, read, require, sha, tokenizer

MODEL = "thinkingmachines/Inkling-2-Mini:peft:65536:free"
LIMIT = 65536


def windows(source, mask, limit=LIMIT, overlap=8192):
    """Coordinates are unshifted. Keep image chunks whole and never learn overlap twice."""
    ids, images = [], {}
    for c in source.chunks:
        if c.type == "encoded_text":
            ids.extend(c.tokens)
        else:
            require(c.type == "image" and c.length < overlap, "unexpected media span")
            images[len(ids)] = c
            ids.extend([0] * c.length)
    require(len(ids) == len(mask) and not mask[0] and sum(mask) > 0, "invalid mask")
    require(all(w in (0, 1) for w in mask), "non-binary mask")
    for at, image in images.items():
        require(not any(mask[at : at + image.length]), "supervised image")
    cursor = 1
    while cursor < len(ids):
        left = max(0, cursor - overlap)
        for at, image in images.items():
            if at < left < at + image.length:
                left = at
        end = min(len(ids), left + limit)
        for at, image in images.items():
            if at < end < at + image.length:
                end = at
        require(end > cursor, "window stalled")
        active = np.flatnonzero(mask[cursor:end]) + cursor
        if len(active):
            # Last supervised token is a target, never a trailing image or unscored prompt.
            stop = int(active[-1])
            chunks, pos = [], left
            for at, image in images.items():
                if left <= at < stop:
                    if at > pos:
                        chunks.append(tinker.EncodedTextChunk(tokens=ids[pos:at]))
                    chunks.append(image)
                    pos = at + image.length
            if pos < stop:
                chunks.append(tinker.EncodedTextChunk(tokens=ids[pos:stop]))
            inp = tinker.ModelInput(chunks=chunks)
            targets = ids[left + 1 : stop + 1]
            require(len(targets) == inp.length < limit, "target length drift")
            yield inp, targets, (active - left - 1).tolist()
        cursor = end


def archive(base, row, renderer, train_on):
    path = base / row["file"]
    record = row["record"]
    with path.open("rb") as f:
        f.seek(record["byte_offset"])
        data = json.loads(f.readline())
    require(record["key"] == data["key"], "archive key changed")
    if "tokens" in data:
        require(sum(data["mask"]) == record["trained_tokens"], "supervision changed")
        return tinker.ModelInput.from_ints(data["tokens"]), data["mask"]
    msgs = vl.resolve_multimodal_messages(data["messages"], dataset_dir=path.parent)

    def render(messages):
        return renderer.build_supervised_example(
            messages, train_on_what=train_on, effort=0.0
        )

    inp, weights = render(msgs)
    mask = weights.tolist()
    leading = msgs[: record["masked_prefix_msg_count"]]
    if any(m["role"] == "assistant" for m in leading):
        n = render(leading)[0].length
        mask[:n] = [0] * n
    return inp, mask


def schedules(base):
    names = ["v2", "pass2_vl_stdlib", "pass25_aaa", "pass3_code", "pass3_visual"]
    for name in names:
        (path,) = (base / "original-schedules").glob("*_r64_" + name + ".jsonl")
        with path.open() as f:
            for row in map(json.loads, f):
                yield name, row["split"], row["record"]["key"], row
    for split in ("train", "dev"):
        for role, rows in read(base / "baked" / (split + ".json")).items():
            for row in rows:
                yield "recent_" + role, split, row["key"], row


def prepare(base, root):
    require(
        type(get_tokenizer(MODEL).tml_tokenizer) is type(tokenizer())
        and model_info.get_recommended_renderer_name(MODEL) == "tml_v0",
        "incompatible tokens",
    )
    renderer, train_on, _ = vl.build_tinker_vl_renderer(MODEL)
    items = list(schedules(base))
    require(
        Counter(s for _, s, _, _ in items)
        == {"train": 4951, "dev": 149, "missing_media": 178},
        "unexpected archive",
    )
    held = {
        r["record"]["group_id"] for _, s, _, r in items if s == "dev" and "record" in r
    }
    out = root / "windows"
    out.mkdir(exist_ok=True)
    counts, rows, excluded, seen = Counter(), [], [], {}
    for name, split, key, row in sorted(items, key=lambda x: x[1] != "dev"):
        reason = None
        if split == "missing_media":
            reason = split
        elif split == "train" and "record" in row and row["record"]["group_id"] in held:
            reason = "held_out_group"
        if reason:
            excluded.append([name, key, reason])
            continue
        if "record" in row:
            inp, mask = archive(base, row, renderer, train_on)
        else:
            p = base / "baked" / (key + ".json")
            require(file_sha(p) == row["sha"], "recent bake changed")
            value = read(p)
            inp, mask = tinker.ModelInput.from_ints(value["tokens"]), value["mask"]
        parts = list(windows(inp, mask))
        selected = [y[i] for _, y, inds in parts for i in inds]
        require(len(selected) == sum(mask), "lost supervised token")
        digest = sha(np.array(selected, dtype="<i4").tobytes())
        if digest in seen:
            excluded.append([name, key, "repeated_target_" + seen[digest]])
            continue
        seen[digest] = split
        for i, (prompt, y, inds) in enumerate(parts):
            filename = f"{digest}-{i}.json"
            # The first input token has no target. Recreate the other next-token IDs from chunks.
            raw = json.dumps(
                [json.loads(prompt.model_dump_json()), y[-1], inds],
                separators=(",", ":"),
            ).encode()
            p = out / filename
            p.write_bytes(raw)
            rows.append(
                {
                    "file": filename,
                    "sha": sha(raw),
                    "split": split,
                    "source": name,
                    "key": key,
                    "n": prompt.length,
                    "k": len(inds),
                    "images": sum(c.type == "image" for c in prompt.chunks),
                }
            )
        counts[name + "/" + split] += 1
        if len(seen) % 200 == 0:
            print(len(seen), name, len(rows), "windows", flush=True)
    summary = {
        s: dict(
            windows=sum(r["split"] == s for r in rows),
            **{
                k: sum(r[k] for r in rows if r["split"] == s)
                for k in ("n", "k", "images")
            },
        )
        for s in ("train", "dev")
    }
    meta = {
        "model": MODEL,
        "counts": counts,
        "summary": summary,
        "excluded": excluded,
        "rows": rows,
    }
    temp = root / "manifest.tmp"
    temp.write_text(json.dumps(meta))
    temp.replace(root / "manifest.json")
    print(summary, counts, Counter(r[-1] for r in excluded))


if __name__ == "__main__":
    prepare(Path(os.environ["B"]), Path(os.environ["R"]))
