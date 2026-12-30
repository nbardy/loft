"""Convert reviewed pairs to the frozen Loft rollout trainer format, entirely offline."""

import contextlib
import gzip
import json
import os
from collections import Counter
from pathlib import Path

import tinker
from tinker_cookbook import model_info
from tinker_cookbook.renderers import get_renderer
from tinker_cookbook.tokenizer_utils import get_tokenizer
from training.loft import scene_tools
from training.loft.learner import _ids
from training.loft.mix_data import MODEL, PIN, STDLIB, call, tool_tokens
from training.loft.tinker import _extend_session_prefix

from .conditioning import (
    END,
    LEVELS,
    MODES,
    START,
    USER_ID,
    encode,
    file_sha,
    loads,
    relabel,
    require,
    save,
    sha,
    tokenizer,
)
from .prepare import approved, candidates, evidence

WEIGHTS = {"final": 0.50, "draft": 0.10, "correction": 0.20, "rough": 0.05, "revision": 0.15}
ART = "Art direction for choices left open by the brief and edit request."
TEMPLATE = "af9deda3ebad786b3a3f5a4e6c9cac27fd247a2f329016799b3bd91d0167ac42"


def template(trial):
    with gzip.open(trial / "extended/examples.jsonl.gz") as f:
        row = next(r for r in map(loads, f) if r["role"] == "expert")
    chunks = row["model_input"]["chunks"]
    ids = chunks[0]["tokens"]
    require(len(chunks) == 1 and sha(json.dumps(ids).encode()) == TEMPLATE, "unexpected Generate template")
    return ids


def blank(ids, row):
    # Keep the production tool schema and effort. Only the brief and its own art direction vary.
    src = row["model_input"]["chunks"][0]["tokens"]
    head = tokenizer().decode(ids[2 : ids.index(END)])
    edit = tokenizer().decode(src[2 : src.index(END)])
    require(head.count(ART) == edit.count(ART) == 1 and ids.count(USER_ID) == 1, "unknown art direction")
    system = head.split(ART)[0] + ART + edit.split(ART)[1]
    enc = tokenizer().encode_ordinary
    return tinker.ModelInput.from_ints(
        START
        + list(enc(system))
        + ids[ids.index(END) : ids.index(USER_ID) + 2]
        + list(enc(row["prompt"]))
        + [END]
    )


def full_project(renderer, files):
    names = sorted(files, key=lambda name: (name == scene_tools.ENTRY, name))
    actions = [call("write", i, path=k, content=files[k]) for i, k in enumerate(names)]
    return tool_tokens(renderer, actions + [call("render", len(actions), path=scene_tools.ENTRY)])


def replay(renderer, scene, tokens, expected, image):
    message, stop = renderer.parse_response(tokens)
    actions = message.get("tool_calls", [])
    names = [a.function.name for a in actions]
    require(
        str(stop) == "stop_sequence" and names[-1:] == ["render"] and set(names[:-1]) <= {"write", "edit"},
        "unexpected project actions",
    )

    def preview(files, entry):
        require(files == expected and entry == scene_tools.ENTRY, "rendered a different project")
        return scene_tools.Reply(
            "Rendered scene.loft without errors; the first beauty frame is attached.", images=(Path(image),)
        )

    replies = []
    for action in actions:
        result = scene.call(action, preview)
        require(not result.error, result.text[:150])
        content = result.text
        if result.images:
            content = [{"type": "text", "text": content}, {"type": "image", "image": str(result.images[0])}]
        replies.append(
            {"role": "tool", "name": action.function.name, "tool_call_id": action.id, "content": content}
        )
    require(scene.files == expected and result.images, "missing render or incorrect final project")
    return message, replies


def views(renderer, ids, row, stdlib, draft, final):
    require(
        row["model"] == MODEL
        and row["loft"]["source_commit"] == PIN
        and row["loft"]["stdlib_tree"] == STDLIB,
        "unknown trainer or renderer revision",
    )
    empty = blank(ids, row)
    current = tinker.ModelInput.model_validate(row["model_input"])
    first = full_project(renderer, row["before_files"])
    last = full_project(renderer, row["after_files"])
    repair = row["target_tokens"]
    scene = scene_tools.Scene({}, renders=5, stdlib=stdlib)
    msg, replies = replay(renderer, scene, first, row["before_files"], row["draft_path"])
    replay(renderer, scene, repair, row["after_files"], row["revised_path"])
    replay(
        renderer,
        scene_tools.Scene({}, renders=5, stdlib=stdlib),
        last,
        row["after_files"],
        row["revised_path"],
    )
    history = [{"role": "user", "content": row["prompt"]}]
    follow = _extend_session_prefix(renderer, history, msg, replies, empty, first, 0.0)
    require(_ids(follow)[: empty.length + len(first)] == _ids(empty) + first, "re-tokenized draft")
    original = [c.data for c in current.chunks if c.type == "image"]
    new = [c.data for c in follow.chunks if c.type == "image"]
    require(len(original) == 2 and new == original[-1:], "wrong draft image in revision")
    return {
        "final": (empty, "generate", final, last),
        "draft": (empty, "generate", draft, first),
        "correction": (current, "correct", final, repair),
        "rough": (empty, "iterate", final, first),
        "revision": (follow, "iterate", final, repair),
    }


def export(row, kind, view, mode, phase):
    initial, path, review, tokens = view
    prefix, target = relabel(initial, path, review, tokens, mode)
    group = row["source_group"]
    repair = kind in ("correction", "revision")
    keys = [
        "prompt:" + group,
        "target:" + sha(encode(target).encode()),
        "brief:" + sha(" ".join(row["prompt"].casefold().split()).encode()),
        "image:" + row["provenance"]["draft_sha256"],
        "image:" + row["provenance"]["revised_sha256"],
    ]
    return {
        "phase": phase,
        "role": "correction" if repair else "expert",
        "objective": "repair" if repair else "winner",
        "model": MODEL,
        "source": f"quality/{group}/{kind}",
        "source_group": group,
        "turn": int(kind == "revision"),
        "split_keys": keys,
        "loft": row["loft"],
        "kind": kind,
        "mass": WEIGHTS[kind],
        "review_id": review.image_id,
        "mode": mode,
        "model_input": loads(prefix.model_dump_json()),
        "target_tokens": target,
    }


def promoted(a, b):
    return b.overall in ("good", "great") and LEVELS.index(a.overall) < LEVELS.index(b.overall)


def build(trial, stdlib, reviews, dest):
    os.umask(0o077)
    rows = list(candidates(trial))
    pairs = {r["source_group"]: [evidence(r, s)[0] for s in ("draft", "revised")] for r in rows}
    labels = approved(reviews, [k for pair in pairs.values() for k in pair])
    accepted, skipped = [], []
    # Assign whole projects before looking at grades, identical for every arm.
    dev = set(sorted(pairs, key=lambda env: sha(("dev/1/" + env).encode()))[:5])
    for row in rows:
        group = row["source_group"]
        a, b = (labels[k] for k in pairs[group])
        (accepted if promoted(a.ratings, b.ratings) else skipped).append(group)
    require(set(accepted) & dev and set(accepted) - dev, "no usable dev or train set")
    dest.mkdir(parents=True, exist_ok=False)
    renderer = get_renderer(model_info.get_recommended_renderer_name(MODEL), get_tokenizer(MODEL))
    ids = template(trial)
    manifest = {
        "model": MODEL,
        "review_sha256": file_sha(reviews),
        "weights": WEIGHTS,
        "accepted": accepted,
        "excluded": skipped,
        "dev_candidates": sorted(dev),
        "exports": {},
    }
    keys = {"train": set(), "eval": set()}
    for phase, split_keys in keys.items():
        with contextlib.ExitStack() as stack:
            files = {mode: dest / f"{phase}-{mode}.jsonl.gz" for mode in MODES}
            streams = {m: stack.enter_context(gzip.open(p, "wt", compresslevel=2)) for m, p in files.items()}
            stats = {m: Counter() for m in streams}
            for row in rows:
                env = row["source_group"]
                if env not in accepted or (env in dev) != (phase == "eval"):
                    continue
                data = views(renderer, ids, row, stdlib, *(labels[k] for k in pairs[env]))
                for kind, view in data.items():
                    for m, out in streams.items():
                        record = export(row, kind, view, m, phase)
                        split_keys.update(record["split_keys"])
                        out.write(encode(record) + "\n")
                        stats[m].update(rows=1, targets=len(view[3]))
                        stats[m]["max_response"] = max(stats[m]["max_response"], len(view[3]))
                print(phase, env, flush=True)
        for mode, f in files.items():
            manifest["exports"][f.name] = dict(stats[mode], sha256=file_sha(f))
    require(keys["train"].isdisjoint(keys["eval"]), "project overlap across partitions")
    save(dest / "manifest.json", manifest)
    print(len(accepted), "accepted,", len(skipped), "excluded")
