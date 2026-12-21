#!/usr/bin/env python3
"""Fast static WGSL & Loft ABI preflight linter (<100 ms, stdlib-only Python 3)."""

from __future__ import annotations

import argparse
import json
import os
import re
import shutil
import subprocess
import sys
import time
from dataclasses import dataclass
from pathlib import Path

HOLE_RE = re.compile(r"\{\{([A-Za-z0-9_]+)\}\}")
LOFT_UNUSED_STR_RE = re.compile(r'"([A-Za-z0-9_]*Unused[A-Za-z0-9_]*)"')
LOFT_UNUSED_TABLE_RE = re.compile(r"\btable\s*\(\s*([A-Za-z0-9_]*Unused[A-Za-z0-9_]*)\b")
WGSL_UNUSED_VAR_RE = re.compile(r"\bvar(?:<[^>]+>)?\s+(Unused[A-Za-z0-9_]*)\s*:")
ENTRY_RE = re.compile(r"@(?:compute|vertex|fragment)\b")
WGSL_COMMENT_RE = re.compile(r"//[^\n]*|/\*[\s\S]*?\*/")
LOFT_COMMENT_RE = re.compile(r"#[^\n]*")
TOPLEVEL_DECL_RE = re.compile(r"(?:^|\n)\s*(?:struct|const|var|alias|fn|enable|requires|diagnostic|@)")
BINDING_ATTR_RE = re.compile(
    r"@group\(\s*(\d+)\s*\)\s*@binding\(\s*(\d+)\s*\)"
    r"|@binding\(\s*(\d+)\s*\)\s*@group\(\s*(\d+)\s*\)"
)
VAR_DECL_RE = re.compile(
    r"^\s*var(?:<([^>]+)>)?\s+(\{\{[A-Za-z0-9_]+\}\}|[A-Za-z_][A-Za-z0-9_]*)\s*:\s*([^;={\n]+)"
)
LOFT_STRUCT_RE = re.compile(r"\b(?:pub\s+)?struct\s+([A-Za-z_][A-Za-z0-9_]*)\s*\{([^}]*)\}")
WGSL_STRUCT_RE = re.compile(r"\bstruct\s+([A-Za-z_][A-Za-z0-9_]*)\s*\{([^}]*)\}")
LOFT_HINT_RE = re.compile(
    r"//[ \t]*loft-struct:[ \t]*([A-Za-z_][A-Za-z0-9_]*)[ \t]*\n[ \t]*struct\s+([A-Za-z_][A-Za-z0-9_]*)"
)
FIELD_ATTR_RE = re.compile(r"@(align|size)\(\s*(\d+)\s*\)")
ARRAY_RE = re.compile(r"^array<\s*(.+?)\s*,\s*(\d+)u?\s*>$")
UNRESOLVED_RE = re.compile(r"no definition in scope for identifier|unknown identifier")

LOFT_TYPES: dict[str, tuple[int, int]] = {
    "f": (4, 4), "f32": (4, 4), "u": (4, 4), "u32": (4, 4),
    "i": (4, 4), "i32": (4, 4), "bool": (4, 4),
    "v2": (8, 8), "vec2": (8, 8), "vec2f": (8, 8), "vec2u": (8, 8), "vec2i": (8, 8),
    "v3": (12, 16), "rgb": (12, 16), "p3": (12, 16),
    "vec3": (12, 16), "vec3f": (12, 16), "vec3u": (12, 16), "vec3i": (12, 16),
    "v4": (16, 16), "rgba": (16, 16),
    "vec4": (16, 16), "vec4f": (16, 16), "vec4u": (16, 16), "vec4i": (16, 16),
    "m3": (48, 16), "mat3": (48, 16), "mat3x3": (48, 16), "mat3x3f": (48, 16),
    "m4": (64, 16), "mat4": (64, 16), "mat4x4": (64, 16), "mat4x4f": (64, 16),
}

WGSL_TYPES: dict[str, tuple[int, int]] = {
    "f32": (4, 4), "u32": (4, 4), "i32": (4, 4), "f16": (2, 2),
    "atomic<u32>": (4, 4), "atomic<i32>": (4, 4), "atomic<f32>": (4, 4),
    "vec2f": (8, 8), "vec2u": (8, 8), "vec2i": (8, 8), "vec2h": (4, 4),
    "vec2<f32>": (8, 8), "vec2<u32>": (8, 8), "vec2<i32>": (8, 8), "vec2<f16>": (4, 4),
    "vec3f": (12, 16), "vec3u": (12, 16), "vec3i": (12, 16), "vec3h": (6, 8),
    "vec3<f32>": (12, 16), "vec3<u32>": (12, 16), "vec3<i32>": (12, 16), "vec3<f16>": (6, 8),
    "vec4f": (16, 16), "vec4u": (16, 16), "vec4i": (16, 16), "vec4h": (8, 8),
    "vec4<f32>": (16, 16), "vec4<u32>": (16, 16), "vec4<i32>": (16, 16), "vec4<f16>": (8, 8),
    "mat2x2f": (16, 8), "mat2x2<f32>": (16, 8),
    "mat3x3f": (48, 16), "mat3x3<f32>": (48, 16),
    "mat4x4f": (64, 16), "mat4x4<f32>": (64, 16),
}


@dataclass
class StructLayout:
    name: str
    path: Path
    stride: int
    align: int
    fields: list[tuple[str, int, int, int]]  # (name, offset, size, align)
    alias: str | None = None


def align_up(value: int, align: int) -> int:
    return (value + align - 1) & ~(align - 1)


def strip_wgsl_comments(src: str) -> str:
    """Strip // and /* */ WGSL comments in a single pass while preserving newlines."""
    if "//" not in src and "/*" not in src:
        return src
    return WGSL_COMMENT_RE.sub(
        lambda m: "\n" * m.group(0).count("\n") if m.group(0).startswith("/*") else "",
        src,
    )


def strip_loft_comments(src: str) -> str:
    return LOFT_COMMENT_RE.sub("", src) if "#" in src else src


def resolve_loft_type(raw: str, local: dict[str, StructLayout]) -> tuple[int, int] | None:
    ty = raw.strip().split("@", 1)[0].strip()
    if ty in LOFT_TYPES:
        return LOFT_TYPES[ty]
    if ty in local:
        s = local[ty]
        return (s.stride, s.align)
    return None


def resolve_wgsl_type(raw: str, local: dict[str, StructLayout]) -> tuple[int, int] | None:
    ty = " ".join(raw.strip().split())
    ty = ty.replace(" <", "<").replace("< ", "<").replace(" >", ">")
    if ty in WGSL_TYPES:
        return WGSL_TYPES[ty]
    if ty in local:
        s = local[ty]
        return (s.stride, s.align)
    m = ARRAY_RE.match(ty)
    if m:
        elem = resolve_wgsl_type(m.group(1), local)
        if elem is not None:
            e_size, e_align = elem
            return (int(m.group(2)) * align_up(e_size, e_align), e_align)
    return None


def compute_layout(
    name: str, path: Path, items: list[tuple[str, int, int]], alias: str | None = None
) -> StructLayout:
    offset, max_align = 0, 1
    fields: list[tuple[str, int, int, int]] = []
    for fname, fsize, falign in items:
        offset = align_up(offset, falign)
        fields.append((fname, offset, fsize, falign))
        offset += fsize
        max_align = max(max_align, falign)
    return StructLayout(name, path, align_up(offset, max_align), max_align, fields, alias)


def parse_loft_structs(path: Path, text: str) -> dict[str, StructLayout]:
    clean = strip_loft_comments(text)
    structs: dict[str, StructLayout] = {}
    for m in LOFT_STRUCT_RE.finditer(clean):
        name, body = m.group(1), m.group(2)
        items: list[tuple[str, int, int]] = []
        ok = True
        for chunk in re.split(r"[,;\n]+", body):
            part = chunk.strip()
            if not part or ":" not in part:
                continue
            fname, fty = part.split(":", 1)
            resolved = resolve_loft_type(fty, structs)
            if resolved is None:
                ok = False
                break
            items.append((fname.strip(), resolved[0], resolved[1]))
        if ok and items:
            structs[name] = compute_layout(name, path, items)
    return structs


def parse_wgsl_structs(path: Path, raw_text: str, clean_text: str) -> dict[str, StructLayout]:
    hints: dict[str, str] = {}
    if "loft-struct:" in raw_text:
        for hm in LOFT_HINT_RE.finditer(raw_text):
            hints[hm.group(2)] = hm.group(1)
    structs: dict[str, StructLayout] = {}
    for m in WGSL_STRUCT_RE.finditer(clean_text):
        name, body = m.group(1), m.group(2)
        items: list[tuple[str, int, int]] = []
        ok = True
        for chunk in re.split(r"[,\n]+", body):
            part = chunk.strip()
            if not part or ":" not in part:
                continue
            attr_align, attr_size = 1, 0
            for am in FIELD_ATTR_RE.finditer(part):
                val = int(am.group(2))
                if am.group(1) == "align":
                    attr_align = max(attr_align, val)
                else:
                    attr_size = max(attr_size, val)
            stripped = FIELD_ATTR_RE.sub("", part).strip()
            if ":" not in stripped:
                continue
            fname, fty = stripped.split(":", 1)
            resolved = resolve_wgsl_type(fty, structs)
            if resolved is None:
                ok = False
                break
            fsize = max(resolved[0], attr_size)
            falign = max(resolved[1], attr_align)
            items.append((fname.strip(), fsize, falign))
        if ok and items:
            structs[name] = compute_layout(name, path, items, hints.get(name))
    return structs


def collect_files(roots: list[Path]) -> tuple[list[Path], list[Path], list[Path]]:
    wgsl: list[Path] = []
    loft: list[Path] = []
    explicit_loft: list[Path] = []
    seen_w: set[Path] = set()
    seen_l: set[Path] = set()
    seen_el: set[Path] = set()
    for root in roots:
        if root.is_file():
            if root.suffix == ".wgsl" and root not in seen_w:
                seen_w.add(root)
                wgsl.append(root)
            elif root.suffix == ".loft":
                if root not in seen_l:
                    seen_l.add(root)
                    loft.append(root)
                if root not in seen_el:
                    seen_el.add(root)
                    explicit_loft.append(root)
            for sib in sorted(root.parent.glob("*.loft")):
                if sib not in seen_l:
                    seen_l.add(sib)
                    loft.append(sib)
        elif root.is_dir():
            for dirpath, _, filenames in os.walk(root):
                dp = Path(dirpath)
                for fn in sorted(filenames):
                    p = dp / fn
                    if fn.endswith(".wgsl") and p not in seen_w:
                        seen_w.add(p)
                        wgsl.append(p)
                    elif fn.endswith(".loft"):
                        if p not in seen_l:
                            seen_l.add(p)
                            loft.append(p)
                        if p not in seen_el:
                            seen_el.add(p)
                            explicit_loft.append(p)
    wgsl.sort()
    loft.sort()
    explicit_loft.sort()
    return wgsl, loft, explicit_loft


def check_bindings(
    path: Path, clean: str, entry_count: int, strict_groups: bool
) -> tuple[list[dict], list[dict]]:
    errors: list[dict] = []
    warnings: list[dict] = []
    seen: dict[tuple[int, int], int] = {}
    for m in BINDING_ATTR_RE.finditer(clean):
        if m.group(1) is not None:
            grp, bnd = int(m.group(1)), int(m.group(2))
        else:
            bnd, grp = int(m.group(3)), int(m.group(4))
        line = clean.count("\n", 0, m.start()) + 1
        rest = clean[m.end():]
        vm = VAR_DECL_RE.match(rest)
        addr_space = (vm.group(1) or "").strip() if vm else ""
        var_name = vm.group(2).strip() if vm else ""
        ty = vm.group(3).strip() if vm else ""
        norm_space = ",".join(s.strip() for s in addr_space.split(",")) if addr_space else ""
        is_handle = norm_space == ""
        is_gpu_test = "tests" in path.parts or var_name == "test_out"

        if (grp, bnd) in seen:
            prev_line = seen[(grp, bnd)]
            rec = {
                "code": "W511_DUPLICATE_BINDING" if entry_count > 1 else "E511_DUPLICATE_BINDING",
                "file": str(path),
                "line": line,
                "message": f"duplicate @group({grp}) @binding({bnd}) (first declared at line {prev_line})",
            }
            (warnings if entry_count > 1 else errors).append(rec)
        else:
            seen[(grp, bnd)] = line

        if grp > 3:
            errors.append({
                "code": "E512_GROUP_OUT_OF_RANGE",
                "file": str(path),
                "line": line,
                "message": f"@group({grp}) exceeds WebGPU 4-group limit (0..3)",
            })
        elif grp == 0 and "read_write" in norm_space and not is_gpu_test:
            errors.append({
                "code": "E513_GROUP_DISCIPLINE",
                "file": str(path),
                "line": line,
                "message": f"@group(0) @binding({bnd}) forbids `storage, read_write`",
            })
        elif grp == 1 and norm_space != "storage,read":
            msg = (
                f"@group(1) @binding({bnd}) handle `{ty}` prefers @group(3)"
                if is_handle
                else f"@group(1) @binding({bnd}) prefers `storage, read` (found `{addr_space}`)"
            )
            (errors if strict_groups else warnings).append({
                "code": "E513_GROUP_DISCIPLINE" if strict_groups else "W513_GROUP_DISCIPLINE",
                "file": str(path), "line": line, "message": msg,
            })
        elif grp == 2 and norm_space != "storage,read_write":
            msg = (
                f"@group(2) @binding({bnd}) handle `{ty}` prefers @group(3)"
                if is_handle
                else f"@group(2) @binding({bnd}) prefers `storage, read_write` (found `{addr_space}`)"
            )
            (errors if strict_groups else warnings).append({
                "code": "E513_GROUP_DISCIPLINE" if strict_groups else "W513_GROUP_DISCIPLINE",
                "file": str(path), "line": line, "message": msg,
            })
        elif grp == 3 and not is_handle:
            (errors if strict_groups else warnings).append({
                "code": "E513_GROUP_DISCIPLINE" if strict_groups else "W513_GROUP_DISCIPLINE",
                "file": str(path),
                "line": line,
                "message": f"@group(3) @binding({bnd}) is handle-only (found `var<{addr_space}>`)",
            })
    return errors, warnings


def match_loft_struct(
    ws: StructLayout,
    by_stem: dict[Path, dict[str, StructLayout]],
    by_dir: dict[Path, dict[str, list[StructLayout]]],
    by_name: dict[str, list[StructLayout]],
) -> StructLayout | None:
    if ws.alias:
        stem_loft = ws.path.with_suffix(".loft")
        if stem_loft in by_stem and ws.alias in by_stem[stem_loft]:
            return by_stem[stem_loft][ws.alias]
        cands = by_dir.get(ws.path.parent, {}).get(ws.alias, [])
        if len(cands) == 1:
            return cands[0]
        all_cands = by_name.get(ws.alias, [])
        return all_cands[0] if len(all_cands) == 1 else None

    candidates = [ws.name, f"{ws.name}Row"]
    if ws.name.endswith("Row"):
        candidates.append(ws.name[:-3])
    stem_loft = ws.path.with_suffix(".loft")
    if stem_loft in by_stem:
        for cname in candidates:
            if cname in by_stem[stem_loft]:
                return by_stem[stem_loft][cname]
    return None


def compare_structs(ls: StructLayout, ws: StructLayout) -> dict | None:
    if ls.stride != ws.stride:
        delta = ws.stride - ls.stride
        return {
            "code": "E520_STRIDE_MISMATCH",
            "file": str(ws.path),
            "loft_file": str(ls.path),
            "struct": f"{ls.name} <-> {ws.name}",
            "loft_stride": ls.stride,
            "wgsl_stride": ws.stride,
            "byte_delta": delta,
            "message": f"struct stride mismatch: {ls.path.name}:{ls.name} ({ls.stride} B) vs {ws.path.name}:{ws.name} ({ws.stride} B, delta={delta:+d} B)",
        }
    if len(ls.fields) == len(ws.fields):
        for idx, ((lname, loff, lsize, _), (wname, woff, wsize, _)) in enumerate(zip(ls.fields, ws.fields)):
            if loff != woff or lsize != wsize:
                return {
                    "code": "E520_STRIDE_MISMATCH",
                    "file": str(ws.path),
                    "loft_file": str(ls.path),
                    "struct": f"{ls.name} <-> {ws.name}",
                    "field_index": idx,
                    "byte_delta": woff - loff,
                    "message": (
                        f"struct field #{idx} offset/size mismatch: "
                        f"{ls.name}.{lname} (@{loff}, {lsize} B) vs {ws.name}.{wname} (@{woff}, {wsize} B)"
                    ),
                }
    return None


def parse_naga_bulk_errors(stderr: str) -> dict[str, str]:
    blocks: dict[str, str] = {}
    cur_file: str | None = None
    cur_lines: list[str] = []
    for line in stderr.splitlines():
        if line.startswith("Error validating ") and line.endswith(":"):
            if cur_file is not None:
                blocks[cur_file] = "\n".join(cur_lines).strip()
            cur_file = line[len("Error validating "):-1]
            cur_lines = []
        elif line.startswith("Validation failed for the following inputs:"):
            if cur_file is not None:
                blocks[cur_file] = "\n".join(cur_lines).strip()
                cur_file = None
            break
        elif cur_file is not None:
            cur_lines.append(line)
    if cur_file is not None:
        blocks[cur_file] = "\n".join(cur_lines).strip()
    return blocks


def validate_naga(
    naga_bin: str | None,
    standalone_shaders: list[Path],
    require_naga: bool,
    strict_naga: bool,
) -> tuple[str, list[dict], int]:
    if naga_bin is None:
        if require_naga:
            return "unavailable", [{
                "code": "E530_NAGA_UNAVAILABLE",
                "file": "",
                "message": "naga CLI not found on PATH (--require-naga)",
            }], 0
        return "unavailable", [], 0
    if not standalone_shaders:
        return "ok", [], 0

    cmd = [naga_bin, "--capabilities", "all", "--bulk-validate", *[str(p) for p in standalone_shaders]]
    proc = subprocess.run(cmd, capture_output=True, text=True)
    if proc.returncode == 0:
        return "ok", [], len(standalone_shaders)

    raw_failures = parse_naga_bulk_errors(proc.stderr)
    if not raw_failures:
        raw_failures = {str(p): proc.stderr.strip() or f"naga exited {proc.returncode}" for p in standalone_shaders}

    errors: list[dict] = []
    for fpath, msg in sorted(raw_failures.items()):
        if not strict_naga and UNRESOLVED_RE.search(msg):
            # Shader references Loft compiler-injected globals (`frame`, `scene`, etc.).
            continue
        errors.append({
            "code": "E531_NAGA_INVALID",
            "file": fpath,
            "message": msg.splitlines()[0] if msg else "naga validation failed",
            "detail": msg,
        })
    return ("failed" if errors else "ok"), errors, len(standalone_shaders)


def lint(
    roots: list[Path],
    forbid_holes: bool,
    require_naga: bool,
    strict_groups: bool,
    strict_naga: bool,
    warn_legacy: bool = False,
) -> dict:
    t0 = time.perf_counter()
    wgsl_files, loft_files, explicit_loft = collect_files(roots)
    errors: list[dict] = []
    warnings: list[dict] = []

    wgsl_stems = {wp.with_suffix(".loft") for wp in wgsl_files}
    by_stem: dict[Path, dict[str, StructLayout]] = {}
    by_dir: dict[Path, dict[str, list[StructLayout]]] = {}
    by_name: dict[str, list[StructLayout]] = {}
    loaded_all_loft = False

    def load_loft_file(lp: Path) -> None:
        if lp in by_stem:
            return
        text = lp.read_text(encoding="utf-8")
        parsed = parse_loft_structs(lp, text) if "struct " in text else {}
        by_stem[lp] = parsed
        dmap = by_dir.setdefault(lp.parent, {})
        for sname, s in parsed.items():
            dmap.setdefault(sname, []).append(s)
            by_name.setdefault(sname, []).append(s)

    for lp in loft_files:
        if lp in wgsl_stems:
            load_loft_file(lp)

    template_files = 0
    legacy_unused_stub_files = 0
    include_fragments = 0
    snippet_files = 0
    standalone_shaders: list[Path] = []
    paired_structs = 0

    for lp in explicit_loft:
        clean_l = strip_loft_comments(lp.read_text(encoding="utf-8"))
        if "Unused" not in clean_l:
            continue
        stubs = sorted(
            set(LOFT_UNUSED_STR_RE.findall(clean_l))
            | set(LOFT_UNUSED_TABLE_RE.findall(clean_l))
        )
        if not stubs:
            continue
        legacy_unused_stub_files += 1
        msg = (
            f"deprecated Unused* binding stub(s): {', '.join(stubs)} "
            "— migrate to `use wgsl` (per-entry naga::compact strips dead globals)"
        )
        if forbid_holes:
            errors.append({
                "code": "E515_LEGACY_UNUSED_STUB",
                "file": str(lp),
                "stubs": stubs,
                "message": msg,
            })
        elif warn_legacy:
            warnings.append({
                "code": "W515_LEGACY_UNUSED_STUB",
                "file": str(lp),
                "stubs": stubs,
                "message": msg,
            })

    for wp in wgsl_files:
        raw = wp.read_text(encoding="utf-8")
        clean = strip_wgsl_comments(raw)
        holes = sorted(set(HOLE_RE.findall(clean))) if "{{" in clean else []
        entry_count = len(ENTRY_RE.findall(clean))
        if holes:
            template_files += 1
            if forbid_holes:
                errors.append({
                    "code": "E510_TEMPLATE_HOLE",
                    "file": str(wp),
                    "holes": holes,
                    "message": f"template placeholder(s) forbidden under --forbid-holes: {', '.join(holes)}",
                })
            elif warn_legacy:
                warnings.append({
                    "code": "W514_LEGACY_TEMPLATE_HOLE",
                    "file": str(wp),
                    "holes": holes,
                    "message": (
                        f"deprecated {{{{HOLE}}}} template placeholder(s): {', '.join(holes)} "
                        "— migrate to `use wgsl`, `//@import`, or WGSL `override` constants"
                    ),
                })
        elif "//@import" in raw:
            include_fragments += 1
        elif entry_count > 0:
            if TOPLEVEL_DECL_RE.match(clean):
                standalone_shaders.append(wp)
            else:
                snippet_files += 1
        elif TOPLEVEL_DECL_RE.match(clean):
            include_fragments += 1
        else:
            snippet_files += 1

        if "Unused" in clean:
            wgsl_stubs = sorted(set(WGSL_UNUSED_VAR_RE.findall(clean)))
            if wgsl_stubs:
                legacy_unused_stub_files += 1
                msg = (
                    f"deprecated Unused* WGSL dummy stub(s): {', '.join(wgsl_stubs)} "
                    "— migrate to `use wgsl` (per-entry naga::compact strips dead globals)"
                )
                if forbid_holes:
                    errors.append({
                        "code": "E515_LEGACY_UNUSED_STUB",
                        "file": str(wp),
                        "stubs": wgsl_stubs,
                        "message": msg,
                    })
                elif warn_legacy:
                    warnings.append({
                        "code": "W515_LEGACY_UNUSED_STUB",
                        "file": str(wp),
                        "stubs": wgsl_stubs,
                        "message": msg,
                    })

        if "@group" in clean:
            b_errs, b_warns = check_bindings(wp, clean, entry_count, strict_groups)
            errors.extend(b_errs)
            warnings.extend(b_warns)

        if "struct " in clean:
            parsed_ws = parse_wgsl_structs(wp, raw, clean)
            if any(ws.alias for ws in parsed_ws.values()) and not loaded_all_loft:
                loaded_all_loft = True
                for lp in loft_files:
                    load_loft_file(lp)
            for ws in parsed_ws.values():
                ls = match_loft_struct(ws, by_stem, by_dir, by_name)
                if ls is not None:
                    paired_structs += 1
                    mismatch = compare_structs(ls, ws)
                    if mismatch is not None:
                        errors.append(mismatch)

    naga_status, naga_errs, naga_checked = validate_naga(
        shutil.which("naga"), standalone_shaders, require_naga, strict_naga
    )
    errors.extend(naga_errs)
    elapsed_ms = round((time.perf_counter() - t0) * 1000.0, 2)
    return {
        "ok": len(errors) == 0,
        "elapsed_ms": elapsed_ms,
        "wgsl_files": len(wgsl_files),
        "loft_files": len(loft_files),
        "standalone_shaders": len(standalone_shaders),
        "include_fragments": include_fragments,
        "snippet_files": snippet_files,
        "template_files": template_files,
        "legacy_hole_files": template_files,
        "legacy_unused_stub_files": legacy_unused_stub_files,
        "paired_structs": paired_structs,
        "naga_cli": naga_status,
        "naga_checked": naga_checked,
        "error_count": len(errors),
        "warning_count": len(warnings),
        "errors": errors,
        "warnings": warnings,
    }


def main(argv: list[str]) -> int:
    parser = argparse.ArgumentParser(description="Static WGSL & Loft ABI preflight linter.")
    parser.add_argument("paths", nargs="*", help="WGSL/Loft files or directories (default: stdlib)")
    parser.add_argument("--forbid-holes", action="store_true", help="Fail if any {{...}} template hole or Unused* stub is present")
    parser.add_argument("--warn-legacy", action="store_true", help="Emit soft-deprecation warnings for legacy {{HOLE}} templates and Unused* stubs (still exits 0)")
    parser.add_argument("--require-naga", action="store_true", help="Fail if `naga` CLI is missing on PATH")
    parser.add_argument("--strict-groups", action="store_true", help="Enforce strict group 1/2/3 discipline as errors")
    parser.add_argument("--strict-naga", action="store_true", help="Fail on unresolved Loft-injected globals in standalone shaders")
    parser.add_argument("--json", action="store_true", help="Emit JSON report")
    args = parser.parse_args(argv)

    roots = [Path(p) for p in (args.paths or ["stdlib"])]
    report = lint(
        roots,
        args.forbid_holes,
        args.require_naga,
        args.strict_groups,
        args.strict_naga,
        warn_legacy=args.warn_legacy,
    )

    if args.json:
        print(json.dumps(report, indent=2))
    else:
        status = "PASS" if report["ok"] else "FAIL"
        print(
            f"wgsl_lint {status}: {report['wgsl_files']} wgsl "
            f"({report['standalone_shaders']} standalone, {report['include_fragments']} include, "
            f"{report['snippet_files']} snippet, {report['template_files']} template), "
            f"{report['paired_structs']} paired structs, "
            f"naga={report['naga_cli']} ({report['naga_checked']}), "
            f"{report['error_count']} error(s), {report['warning_count']} warning(s) "
            f"[{report['elapsed_ms']:.1f} ms]"
        )
        if args.warn_legacy:
            for warn in report["warnings"]:
                if warn["code"].startswith(("W514_", "W515_")):
                    loc = f"{warn['file']}:{warn['line']}" if warn.get("line") else warn.get("file", "")
                    print(f"  WARN [{warn['code']}] {loc}: {warn['message']}", file=sys.stderr)
        for err in report["errors"]:
            loc = f"{err['file']}:{err['line']}" if err.get("line") else err.get("file", "")
            print(f"  ERROR [{err['code']}] {loc}: {err['message']}", file=sys.stderr)
    return 0 if report["ok"] else 1


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
