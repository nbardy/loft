"""Join blind step-4 annotations to saved scores without treating ties as losses."""

import json
import sys
from pathlib import Path
from statistics import mean

axes = {
    "Subject match": "gist",
    "Readability": "readability",
    "Craft and finish": None,
    "Mood": "mood",
    "Originality": None,
    "Overall": "score",
    "Instruction match": "command",
}
order = {"Strong A": 2, "Slight A": 1, "Tie": 0, "Slight B": -1, "Strong B": -2}


def join(keys, ratings):
    lookup = {r["key"]: r for r in keys}
    seen = set()
    for row in ratings:
        k = row["key"]
        if k in seen:
            raise ValueError(f"duplicate {k}")
        seen.add(k)
        a, b = lookup[k]["pair"]
        for name, v in row["ratings"].items():
            if name == "notes" or v in ("", "Cannot tell"):
                continue
            axis = axes[name]

            def gap(field, a=a, b=b):
                if field == "score":
                    return a[field] - b[field]
                return a["axes"][field] - b["axes"][field]

            yield {
                "key": k,
                "task": lookup[k]["task"]["kind"],
                "axis": name,
                "human": order[v],
                "reward_gap": gap("score"),
                "axis_gap": gap(axis) if axis else None,
                "notes": row["ratings"].get("notes", ""),
            }


if __name__ == "__main__":
    rows = list(join(*(json.loads(Path(f).read_bytes()) for f in sys.argv[1:3])))
    Path(sys.argv[3]).write_text("".join(json.dumps(r) + "\n" for r in rows))
    for name in axes:
        vals = [r for r in rows if r["axis"] == name]
        if not vals:
            continue
        print(name, "ratings", len(vals), "ties", sum(r["human"] == 0 for r in vals))
        for label in ["reward_gap", "axis_gap"]:
            votes = [r for r in vals if r[label] is not None and r["human"]]
            if votes:
                print(
                    label,
                    "agreement on decisive votes",
                    round(
                        mean(
                            0.5
                            if abs(r[label]) < 1e-9
                            else float(r[label] * r["human"] > 0)
                            for r in votes
                        ),
                        3,
                    ),
                )
