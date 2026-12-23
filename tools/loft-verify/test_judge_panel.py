import json

import numpy as np
import pytest

import judge_panel as j


def test_human_votes_do_not_leak_across_shared_images():
    labels = j.components([{"tags": set(x)} for x in ["ab", "cd", "bc", "ef"]])
    assert len(set(labels[:3])) == 1 and labels[-1] != labels[0]
    w = j.fit(np.array([[0.2, -0.2]]), np.array([0.5, 0.5]), np.ones(1), 0.25)
    assert w[0] > w[1] >= 0 and sum(w) == pytest.approx(1)


def test_merge_preserves_axes_and_rejects_partial_panel(tmp_path):
    rows = []
    paths = {name: [tmp_path / name] for name in ["a", "b"]}
    for name in paths:
        (tmp_path / name).mkdir()
    for i in range(5):
        keys = [str(i * 2 + k) for k in range(2)]
        rows.append(
            {
                "context": {"kind": "Generate", "prompt": str(i)},
                "scores": {"low": [[k] for k in keys]},
                "preferred": [[0, 1]],
            }
        )
        for name in paths:
            for n, key in enumerate(keys):
                axes = {"one": float(n == (name == "b")), "two": 0.5}
                (tmp_path / name / (key + ".row")).write_text(
                    json.dumps(
                        {
                            "key": key,
                            "model": name,
                            "renderer": "x",
                            "parse_ok": key != "9" or name == "a",
                            "axes": axes,
                        }
                    )
                )
    report, groups = j.run(rows, paths, {"current": {"a": 3, "b": 1}})
    json.dumps(report, allow_nan=False)
    assert report["coverage"]["pairs"] == 4
    assert report["metrics"]["current"]["agreement"] == 1
    assert report["metrics"]["fitted"]["agreement"] == 1
    assert "fitted" not in j.run(rows[:1], paths, {"current": {"a": 1}})[0]["weights"]
    j.export(tmp_path, report, groups, "current")
    item = json.loads((tmp_path / "merged.jsonl").read_text().splitlines()[0])
    assert item["score"] == 0.625 and item["axes"] == {"one": 0.75, "two": 0.5}
