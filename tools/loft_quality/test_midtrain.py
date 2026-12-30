from .midtrain import blocks, match, segment, spans, windows


def test_no_read_or_deleted_lines_as_targets():
    s = "*** Update File: scenes/a/x.loft\n@@\n-gone\n context\n+added\n*** End Patch\ncat scenes/a/x.loft"
    assert list(blocks(s)) == [("scenes/a/x.loft", ["added"])]
    assert list(blocks("cat > a.wgsl <<'EOF'\none\ntwo\nEOF")) == [("a.wgsl", ["one", "two"])]


def test_reordered_and_overlapping_edits():
    lines = [f"let sample_{i} = amber_lighting(position, {i});" for i in range(24)]
    assert list(match(lines, lines[::-1])) == []
    assert (3, 17) in list(match(lines, lines[3:17]))
    a = {"start": 0, "end": 15, "step": 1, "session": "x", "models": ["pilot"]}
    b = dict(a, start=9, end=24)
    assigned = [i for lo, hi, _ in spans([a, b], lines) for i in range(lo, hi)]
    assert sorted(assigned) == list(range(24))
    assert set(dict(windows(lines)).values()) & set(dict(windows(lines[1:])).values())
    lines[5] = "// /Users/private"
    assert segment("scenes/x/a.wgsl", "blob", lines, 4, 17, a, {}) is None


def test_revision_families_and_batched_gemini_writes(tmp_path):
    import json

    import zstandard

    from .midtrain import family, observations

    assert family("scenes/coast_v6/x.loft") == family("scenes/coast_v7/y.wgsl")
    args = {"Path": "scenes/a/b.wgsl", "Edits": [{"Replacement": "first"}, {"Replacement": "next"}]}
    entry = {"step": 5, "name": "edit_file", "args": json.dumps(args)}
    p = tmp_path / "calls.zst"
    p.write_bytes(zstandard.ZstdCompressor().compress(json.dumps(entry).encode()))
    assert [lines for _, _, lines in observations(p, "agy")] == [["first"], ["next"]]
