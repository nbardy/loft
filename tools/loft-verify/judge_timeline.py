"""Make a matched longitudinal table and blind review of the saved policy outputs."""

import html
import json
import random
import sys
from pathlib import Path
from statistics import mean

root = Path.home() / "git/creative/out/loft-continuous"
out = Path(sys.argv[1])


def read(p):
    return json.loads(p.read_bytes())


a = read(root / "segment-11/summary.json")
b = read(root / "segment-14/progress.json")
assert a["before"] == b["before"]
snapshots = {0: a["before"], 2: a["after"], 4: b["step-4"]}
cfg = read(root / "tune14/chosen.jsonc")["eval_groups"]
seeds = {
    r["id"]: r
    for r in map(
        json.loads,
        Path("training/seeds/environments_v3_270.jsonl").read_text().splitlines(),
    )
}
records = []
print(
    "# Matched policy evaluation\n\nSame 40 environment/task slots, six scheduled attempts per slot. Quality divides total reward by valid count. Common quality weights each slot equally, restricted to slots with valid samples at all three steps. Different successful attempts can still change the mix.\n"
)
print(
    "| Step | Task | Valid / scored | Reward | Quality | Common quality | Common slots |"
)
print("|---|---|---:|---:|---:|---:|---:|")
for step, rows in snapshots.items():
    assert len(rows) == len(cfg) == 40
    for i, (r, c) in enumerate(zip(rows, cfg)):
        assert (r["environment"], r["task"].lower(), r["axes"]) == (
            c["task"]["environment"],
            c["task"]["kind"],
            c["axes"],
        )
        records.append(dict(step=step, slot=i, **r))
    for kind in ["All", "Generate", "Improve", "Edit"]:
        ids = [i for i, r in enumerate(rows) if kind == "All" or r["task"] == kind]
        weights = [6 - len(rows[i]["dropped"]) for i in ids]
        n = sum(weights)
        valid = sum(round(rows[i]["valid"] * w) for i, w in zip(ids, weights))
        reward = sum(rows[i]["reward"] * w for i, w in zip(ids, weights))
        common = [
            rows[i]["reward"] / rows[i]["valid"]
            for i in ids
            if all(s[i]["valid"] for s in snapshots.values())
        ]
        matched = f"{mean(common):.3f}" if common else "—"
        quality = f"{reward / valid:.3f}" if valid else "—"
        print(
            f"| {step} | {kind} | {valid}/{n} | {reward / n:.3f} | {quality} | {matched} | {len(common)} |"
        )
(out / "slots.jsonl").write_text("".join(json.dumps(r) + "\n" for r in records))
rng = random.Random(37)
cards = []
answer = []
for i, r in enumerate(snapshots[4]):
    folder = root / f"segment-13/runviz/media/eval-step-4/group-{i}"
    data = read(folder / "group.json")
    assert all(r[k] == data[k] for k in ["task", "environment", "reward", "valid"])
    indices = [n for n in range(6) if n not in {d["program"] for d in data["dropped"]}]
    candidates = []
    for n, score, obs in zip(indices, data["rewards"], data["outcomes"], strict=True):
        file = folder / str(n) / "final/render/beauty-0.webp"
        if "axes" in obs and file.exists():
            candidates.append(
                {"index": n, "score": score, "axes": obs["axes"], "url": file.as_uri()}
            )
    if len(candidates) < 2:
        continue
    rng.shuffle(candidates)
    candidates.sort(key=lambda x: -x["score"])
    pair = [candidates[0], rng.choice(candidates[1:])]
    rng.shuffle(pair)
    task = cfg[i]["task"]
    prompt = seeds[r["environment"]]["prompt"] + " " + task.get("instruction", "")
    key = f"s4-{i}"
    answer.append({"key": key, "task": task, "pair": pair})
    fields = [
        "Subject match",
        "Readability",
        "Craft and finish",
        "Mood",
        "Originality",
        "Overall",
    ]
    if r["task"] == "Edit":
        fields.insert(0, "Instruction match")
    selects = "".join(
        f'<label>{f}<select data-axis="{f}"><option value="">Unrated</option><option>Strong A</option><option>Slight A</option><option>Tie</option><option>Slight B</option><option>Strong B</option><option>Cannot tell</option></select></label>'
        for f in fields
    )
    cards.append(
        f'<section id="{key}"><h2>{r["task"]} · {i + 1}</h2><p>{html.escape(prompt)}</p><div>'
        + "".join(
            f'<figure><img loading="lazy" src="{x["url"]}"><figcaption>{t}</figcaption></figure>'
            for t, x in zip("AB", pair)
        )
        + "</div><aside>"
        + selects
        + '</aside><input data-axis="notes" placeholder="Specific defects or strengths"></section>'
    )
rng.shuffle(cards)
(out / "key.json").write_text(json.dumps(answer, indent=2))
(out / "review.html").write_text(
    """<!doctype html><meta charset=utf-8><title>Blind policy review</title>
<style>body{font:16px system-ui;max-width:1060px;margin:auto;padding:24px;background:#16191c;color:#eee}div,aside{display:flex;gap:12px}aside{flex-wrap:wrap}figure{margin:0;width:50%;text-align:center}img{width:100%;max-height:55vh;object-fit:contain}section{padding:24px 0;border-top:1px solid #555}select,input,button{display:block;padding:9px;margin:6px 0;border-radius:6px}input{width:90%}button{position:sticky;top:6px;background:#bef7ce}</style>
<h1>Blind policy review · Step 4</h1><p>Rate the visible results. Original seeds are unavailable here. Use Cannot tell when a comparison needs the source. Export before closing.</p><button>Save ratings</button>"""
    + "".join(cards)
    + """
<script>
const ratings=()=>Array.from(document.querySelectorAll('section'),s=>({key:s.id,ratings:Object.fromEntries(Array.from(s.querySelectorAll('[data-axis]'),e=>[e.dataset.axis,e.value]))}));
document.querySelector('button').onclick=()=>{const a=document.createElement('a');a.href=URL.createObjectURL(new Blob([JSON.stringify(ratings(),null,2)],{type:'application/json'}));a.download='step4-votes.json';a.click()};
</script>"""
)
print(
    f"\n{len(cards)} blind pairs from step 4. Each pits the highest reward available against a seeded random other valid attempt, with shuffled display order. No original seed images are shown. Selection by reward can be audited against these independent ratings once collected."
)
