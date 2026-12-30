# SPDX-License-Identifier: Apache-2.0
"""Static + Naga SPIR-V regression checks for the RTX 5080 (Blackwell) groom bake fix."""

from __future__ import annotations

import re
import shutil
import struct
import subprocess
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
GROOM = ROOT / "stdlib" / "groom" / "dual_groom_v2.wgsl"


def _strip_comments(text: str) -> str:
    return re.sub(r"//.*", "", text)


def _flatten_wgsl(path: Path) -> str:
    out = []
    for line in path.read_text().splitlines():
        match = re.match(r'//@import\s+"([^"]+)"(?:\s+as\s+(\w+))?', line.strip())
        if match:
            imp = (path.parent / match.group(1)).resolve()
            alias = match.group(2)
            body = _flatten_wgsl(imp)
            if alias:
                for fn in re.findall(r"fn\s+(\w+)\s*\(", body):
                    body = re.sub(rf"\b{fn}\b", f"{alias}_{fn}", body)
            out.append(body)
        else:
            out.append(line)
    return "\n".join(out)


def _parse_families(text: str) -> list[tuple[str, int, int]]:
    rows = text.partition("const DG_FAMILIES")[2].partition(";")[0]
    parsed = []
    for m in re.finditer(
        r"DG_Family\((?:(DG_\w+)\s*,\s*(\d+)\s*,\s*(\d+)\s*,[^)]*|\s*)\)",
        rows,
    ):
        if m.group(1):
            parsed.append((m.group(1), int(m.group(2)), int(m.group(3))))
        else:
            parsed.append(("", 0, 0))
    assert len(parsed) == 40, f"expected 40 DG_FAMILIES slots, got {len(parsed)}"
    return parsed


def _smoothstep(e0: float, e1: float, x: float) -> float:
    t = max(0.0, min(1.0, (x - e0) / (e1 - e0)))
    return t * t * (3.0 - 2.0 * t)


def test_no_inverted_smoothstep_literals() -> None:
    text = _strip_comments(GROOM.read_text())
    bad = []
    for lineno, line in enumerate(text.splitlines(), 1):
        for m in re.finditer(r"smoothstep\(([^,()]+),\s*([^,()]+),", line):
            try:
                e0 = float(m.group(1).strip())
                e1 = float(m.group(2).strip())
            except ValueError:
                continue
            if e0 >= e1:
                bad.append((lineno, m.group(0), line.strip()))
    assert not bad, f"inverted smoothstep edges found: {bad}"


def test_chin_smoothstep_monotonic_equivalence() -> None:
    for e0, e1 in [(-0.82, -0.54), (-0.82, -0.58)]:
        assert 1.0 - _smoothstep(e0, e1, e1) == 0.0
        assert 1.0 - _smoothstep(e0, e1, e0) == 1.0
        mid = 0.5 * (e0 + e1)
        assert abs((1.0 - _smoothstep(e0, e1, mid)) - 0.5) < 1e-6
        vals = [1.0 - _smoothstep(e0, e1, e0 + (e1 - e0) * i / 8.0) for i in range(9)]
        assert all(vals[i] >= vals[i + 1] for i in range(8))


def test_no_empty_init_for_or_dynamic_const_array_indexing() -> None:
    text = _strip_comments(GROOM.read_text())
    assert "for (;" not in text and "for(;" not in text
    fam_dyn = re.findall(r"DG_FAMILIES\[(?!\d+u?\])[^\]]+\]", text)
    rec_dyn = re.findall(r"DG_RECIPES\[(?!\d+u?\])[^\]]+\]", text)
    assert not fam_dyn, f"dynamic DG_FAMILIES indexing found: {fam_dyn}"
    assert not rec_dyn, f"dynamic DG_RECIPES indexing found: {rec_dyn}"


def test_family_and_recipe_switches_cover_all_entries() -> None:
    text = _strip_comments(GROOM.read_text())
    families = _parse_families(text)
    fam_fn = text.partition("fn dg_family(")[2].partition("\n}")[0]
    cases = {int(n) for n in re.findall(r"case\s+(\d+)u:\s*\{\s*return\s+DG_FAMILIES\[\1u\];\s*\}", fam_fn)}
    for idx, (kind, count, segs) in enumerate(families):
        if count > 0:
            assert idx in cases, f"DG_FAMILIES[{idx}] ({kind}, {count}, {segs}) missing from dg_family switch"
            assert 1 <= segs <= 15
    rec_fn = text.partition("fn dg_recipe(")[2].partition("\n}")[0]
    for s in range(4):
        assert f"case {s}u: {{ return DG_RECIPES[{s}u]; }}" in rec_fn
    assert "default: { return DG_RECIPES[4u]; }" in rec_fn


def test_dg_locate_strand_matches_packed_prefix_layout() -> None:
    families = _parse_families(_strip_comments(GROOM.read_text()))
    for s in range(5):
        expected = []
        first = 0
        for slot in range(8):
            kind, count, segs = families[8 * s + slot]
            for ordinal in range(count):
                expected.append((slot, ordinal, first + ordinal * (segs + 1), kind, segs))
            first += count * (segs + 1)
        # Replicate dg_locate_strand logic verbatim (no break, explicit found flag).
        for gid, exp in enumerate(expected):
            found = False
            out_slot = 8
            out_ord = gid
            out_first = 0
            out_fam = ("", 0, 0)
            for slot in range(8):
                fam = families[8 * s + slot]
                if not found:
                    if out_ord < fam[1]:
                        found = True
                        out_slot = slot
                        out_fam = fam
                    else:
                        out_ord -= fam[1]
                        out_first += fam[1] * (fam[2] + 1)
            got = (out_slot, out_ord, out_first + out_ord * (out_fam[2] + 1), out_fam[0], out_fam[2])
            assert found and got == exp, f"s={s} id={gid}: got {got}, expected {exp}"


def test_naga_spirv_bake_strands_has_no_large_const_spills_or_dynamic_bake_access() -> None:
    naga = shutil.which("naga")
    if naga is None:
        return
    flat = _flatten_wgsl(GROOM).replace("fiber::", "fiber_")
    with tempfile.TemporaryDirectory() as tmp:
        wgsl_path = Path(tmp) / "dg_flat.wgsl"
        spv_path = Path(tmp) / "dg_bake_strands.spv"
        wgsl_path.write_text(flat)
        subprocess.run(
            [
                naga,
                "--entry-point", "dg_bake_strands",
                "--compact",
                "--buffer-bounds-check-policy", "Restrict",
                "--spirv-version", "1.3",
                str(wgsl_path),
                str(spv_path),
            ],
            check=True,
            capture_output=True,
            text=True,
        )
        words = struct.unpack(f"<{spv_path.stat().st_size // 4}I", spv_path.read_bytes())
    i = 5
    ep_id = None
    cur_f = None
    ptr_sc: dict[int, int] = {}
    consts: set[int] = set()
    large_consts: dict[int, int] = {}
    large_stores: list[tuple[int | None, int]] = []
    ep_dyn_func_ac: list[tuple[int | None, tuple[int, ...]]] = []
    op_counts: dict[int, int] = {}
    while i < len(words):
        wc = words[i] >> 16
        op = words[i] & 0xFFFF
        ops = words[i + 1 : i + wc]
        op_counts[op] = op_counts.get(op, 0) + 1
        if op == 15:
            ep_id = ops[1]
        elif op == 32:
            ptr_sc[ops[0]] = ops[1]
        elif op in (41, 42, 43):
            consts.add(ops[1])
        elif op == 44:
            consts.add(ops[1])
            if len(ops) - 2 >= 10:
                large_consts[ops[1]] = len(ops) - 2
        elif op == 54:
            cur_f = ops[1]
        elif op == 62 and ops[1] in large_consts:
            large_stores.append((cur_f, large_consts[ops[1]]))
        elif op == 65 and cur_f == ep_id and ptr_sc.get(ops[0]) == 7:
            for idx_id in ops[3:]:
                if idx_id not in consts:
                    ep_dyn_func_ac.append((cur_f, ops))
        i += wc
    assert not large_stores, f"large OpConstantComposite stores remain: {large_stores}"
    assert not ep_dyn_func_ac, f"dynamic Function-array OpAccessChain in dg_bake_strands: {ep_dyn_func_ac}"
    assert op_counts.get(84, 0) == 0, "unexpected OpTranspose in dg_bake_strands"
    assert op_counts.get(145, 0) == 0, "unexpected OpMatrixTimesVector in dg_bake_strands"
    assert op_counts.get(135, 0) == 0, "unexpected OpSDiv in dg_bake_strands"


if __name__ == "__main__":
    for name, fn in list(globals().items()):
        if name.startswith("test_"):
            fn()
            print(f"PASS {name}")
