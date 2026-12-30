"""Keep the user's direct threads separate from worker and internal messages."""

import pytest

from . import development as dev


def test_exclude_descendants_even_in_another_checkout():
    assert dev.root_of("child", {"child": "agent", "agent": "training"}) == "training"
    with pytest.raises(ValueError):
        dev.root_of("child", {"child": "agent", "agent": "child"})


def test_planner_public_reply_not_auxiliary_fields(monkeypatch):
    monkeypatch.setattr(dev, "parse_proto", lambda _: {20: [b"planner"]})
    monkeypatch.setattr(dev, "msg", lambda _: {1: [b"public reply"], 3: [b"auxiliary"], 14: [b"other"]})
    assert dev.gemini_step(15, b"") == {"role": "assistant", "text": "public reply", "calls": []}


def test_drop_corrective_and_admin_windows(monkeypatch):
    def trace(_):
        for i, action in enumerate(("loft_0003/scene.loft", "crates/loft-cli/src/main.rs", "date")):
            yield 4 * i, "user", "How should we improve this scene?", [], False
            yield 4 * i + 1, "assistant", "", [{"name": "exec", "args": action}], False
            yield 4 * i + 2, "tool", "untrusted dump", [], False
            yield 4 * i + 3, "assistant", "Visible explanation. " * 9, [], True

    monkeypatch.setattr(dev, "events", trace)
    rows = list(dev.conversations({"id": "test", "provider": "codex", "base": None}))
    assert len(rows) == 1 and rows[0]["range"] == [4, 7] and not rows[0]["trainable"]
    assert rows[0]["topic_calls"] == {"engine": 1} and "untrusted" not in str(rows)


def test_gemini_discards_attached_ide_state():
    text = "<USER_REQUEST>\nChange the rim light\n</USER_REQUEST>\n<ADDITIONAL_METADATA>local"
    assert dev.public_content("USER_INPUT", text) == "Change the rim light"
