from dataclasses import asdict

import pytest
import tinker

from .build import WEIGHTS, promoted
from .conditioning import (
    END,
    START,
    USER_ID,
    Profile,
    Review,
    encode,
    loads,
    relabel,
    sampling_prefix,
    tokenizer,
)
from .prepare import approved


def test_labels_only_affect_the_system():
    user = [USER_ID, 200004, *tokenizer().encode_ordinary("A crab"), END]
    original = tinker.ModelInput.from_ints(START + [END] + user)
    live = sampling_prefix(original)
    r = Review("id", Profile.uniform("bad"), "claws", "missing legs", "pilot")
    labeled, tokens = relabel(original, "generate", r, [7, 8])
    assert original.chunks[0].tokens == START + [END] + user
    for inp, level in ((live, "great"), (labeled, "bad")):
        ids = inp.chunks[0].tokens
        text = tokenizer().decode(ids[2 : ids.index(END)])
        assert "Session quality note: " + level in text
        assert ids[ids.index(END) + 1 :] == user and r.weakness not in text
    assert tokens == [7, 8]
    with pytest.raises(ValueError):
        sampling_prefix(original, quality="bad")
    with pytest.raises(ValueError):
        relabel(live, "generate", r, [7])


def test_ties_and_weak_revisions_do_not_become_experts():
    assert promoted(Profile.uniform("okay"), Profile.uniform("good"))
    for a, b in [("bad", "okay"), ("good", "good"), ("great", "good")]:
        assert not promoted(Profile.uniform(a), Profile.uniform(b))
    assert sum(WEIGHTS.values()) == pytest.approx(1)


def test_foreign_and_duplicate_grades_fail_closed(tmp_path):
    path = tmp_path / "reviews"
    line = encode(asdict(Review("a", Profile.uniform("good"), "shape", "light", "pilot"))) + "\n"
    path.write_text(line)
    with pytest.raises(ValueError):
        approved(path, ["b"])
    path.write_text(line * 2)
    with pytest.raises(ValueError):
        approved(path, ["a"])
    with pytest.raises(ValueError):
        loads('{"overall":"great","overall":"bad"}')


def test_compressed_session_preserves_only_visible_turns(tmp_path):
    import zstandard

    from .preserve import preserve

    path = tmp_path / "old.jsonl"
    lines = [
        encode({"type": "response_item", "payload": {"type": "message", "role": role, "content": role}})
        for role in ("user", "assistant", "developer", "system")
    ]
    path.with_suffix(".jsonl.zst").write_bytes(
        zstandard.ZstdCompressor().compress(("\n".join(lines) + "\n").encode())
    )
    r = preserve(tmp_path, "codex", "sample", "astra", path)
    assert r["turns"] == 2 and not r["trainable"] and r["status"] == "snapshot"
