"""Offline invariants for adapter transfer. Integration fixture uses the private Loft archive."""

import os
from pathlib import Path

import pytest
import tinker
from tinker.types.image_chunk import ImageChunk

from .mini_data import windows


def test_windows_target_once():
    image = ImageChunk(data=b"unused", expected_tokens=3, format="png")
    source = tinker.ModelInput(
        chunks=[
            tinker.EncodedTextChunk(tokens=list(range(10))),
            image,
            tinker.EncodedTextChunk(tokens=list(range(13, 49))),
        ]
    )
    w = [int(0 < i < 10 or 13 <= i < 32 or i > 35) for i in range(source.length)]
    parts = list(windows(source, w, limit=12, overlap=5))
    assert [y[i] for _, y, idx in parts for i in idx] == [
        i for i, b in enumerate(w) if b
    ]
    assert any(image in p.chunks for p, _, _ in parts)
    assert all(p.length == len(y) < 12 for p, y, _ in parts)


@pytest.mark.skipif(not os.getenv("R"), reason="requires private training corpus")
def test_mini_pairs():
    from .mini import PILOT, reflections
    from .mini_artist import probes

    for phase, n in (("train", 10), ("eval", 1)):
        count = 0
        for batch in reflections(phase):
            count += 1
            assert len(batch) == 21
            assert (
                abs(sum(sum(x.loss_fn_inputs["weights"].data) for _, x in batch) - 1)
                < 1e-6
            )
        assert count == n
    assert len(list(probes(Path(os.environ["T"]), PILOT))) == 6


@pytest.mark.skipif(not os.getenv("R"), reason="requires private control config")
def test_online_only_external_grades(tmp_path):
    from .mini_data import MODEL
    from .mini_online import spec

    path = Path(os.environ["T"]) / "eval/panel.jsonc"
    parent = "tinker://clean/weights/loft-mini-mid"
    final = "tinker://clean/weights/loft-mini-final"
    cfg = spec(path, parent, final, tmp_path / "replay", tmp_path)
    assert cfg["mixed"]["controls"] == {"parent": parent}
    assert cfg["model"]["name"] == MODEL and cfg["init_weights"] == final
    assert all(m["model"] != MODEL for m in cfg["judge_ensemble"])
    assert cfg["advantage"] == "gdpo" and cfg["loss"] == "cispo"
    assert cfg["joint_judge"] and len(cfg["eval_groups"]) == 8
