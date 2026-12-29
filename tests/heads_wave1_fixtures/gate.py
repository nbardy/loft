"""Offline Wave 1 gate. Uses an existing Loft executable and never requests a device."""

import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import struct
import subprocess
import sys
import tempfile


FIXTURES = Path("tests/heads_wave1_fixtures")
SCENE = Path("scenes/head_hero_v2")
LOFT = Path("target/lab/loft")
LIBS = {
    Path("stdlib/lighting/ltc_rect.wgsl"): "LTC",
    Path("stdlib/skin/km_lut.wgsl"): "SKM",
    Path("stdlib/post/portrait_camera.wgsl"): "PCAM",
    Path("stdlib/skin/micro_breakup.wgsl"): "SM",
    Path("stdlib/materials/micro_cavity_transport.wgsl"): "MCT",
    Path("stdlib/materials/kac_rice_glints.wgsl"): "KRG",
    Path("stdlib/character/wet_eye_optics.wgsl"): "WEYE",
    Path("stdlib/character/oral_aperture.wgsl"): "ORAL",
    Path("stdlib/character/continuum_shape_macro.wgsl"): "SHPM",
    Path("stdlib/character/portrait_lens.wgsl"): "PLENS",
    Path("stdlib/character/living_huy.wgsl"): "HUY",
}
PROBES = ("ltc_km_skin", "micro_glints", "eye_oral_shape", "portrait_optics", "unified_head_root")
GROOM = Path("stdlib/groom/dual_groom_v2.wgsl")
GI = Path("stdlib/lighting/uv_gi_sekme.wgsl")
SHADERS = [GROOM, GI, *LIBS, *sorted(FIXTURES.glob("*.wgsl")), *sorted(SCENE.glob("*.wgsl"))]
DECL = re.compile(r"\b(fn|struct|alias|const|var)\b\s*(?:<[^>]*>\s*)?(\w+)")
IMPORT = re.compile(r'^\s*//@import\s+"([^"]+)"', re.M)
DERIVATIVE = re.compile(r"\b(?:fwidth|dpdx|dpdy)(?:Fine|Coarse)?\b")


def require(ok, detail):
    if not ok:
        raise ValueError(str(detail))


def command(*args):
    result = subprocess.run(args, capture_output=True, text=True, check=False)
    require(result.returncode == 0, result.stderr + result.stdout)
    return result.stdout


def preflight():
    for path in LIBS:
        print(path)
    expected = [LOFT, GROOM, GI, *LIBS, SCENE / "main.loft", FIXTURES / "triangle.wgsl"]
    expected += [FIXTURES / f"check_{p}.{ext}" for p in PROBES for ext in ("wgsl", "loft")]
    expected += [SCENE / f"{name}.wgsl" for name in
                 ("common_abi", "pass_bake", "pass_gi", "pass_rig", "pass_head", "pass_finish")]
    missing = [str(path) for path in expected if not path.is_file()]
    require(not missing, f"missing files {missing}")
    require(os.access(LOFT, os.X_OK), f"{LOFT} is not executable")


def crates():
    base = os.environ.get("LOFT_CRATES_BASE", "HEAD")
    print(f"Checking crates/ against {base}")
    changed = command("git", "diff", "--numstat", base, "--", "crates/")
    staged = command("git", "diff", "--cached", "--numstat", "--", "crates/")
    untracked = command("git", "ls-files", "--others", "--exclude-standard", "--", "crates/")
    require(not (changed or staged or untracked), changed + staged + untracked)


def strip_comments(text):
    # WGSL permits nested block comments. A line marker inside one does
    # not hide the matching terminator.
    output, depth, start = [], 0, 0
    for m in re.finditer(r"/\*|\*/|//|\n", text):
        if m.start() < start:
            continue
        if depth:
            depth += (m[0] == "/*") - (m[0] == "*/")
            if not depth:
                start = m.end()
        elif m[0] in ("/*", "//"):
            output.extend((text[start:m.start()], " "))
            if m[0] == "/*":
                depth = 1
            else:
                end = text.find("\n", m.end())
                start = len(text) if end == -1 else end
    require(depth == 0, "unterminated block comment")
    return "".join(output) + text[start:]


def transitive(roots):
    pending, sources = list(roots), {}
    while pending:
        path = pending.pop()
        if path in sources:
            continue
        raw = path.read_text()
        sources[path] = strip_comments(raw)
        pending.extend(Path(os.path.normpath(path.parent / rel)) for rel in IMPORT.findall(raw))
    return sources


def binding_count(path, code):
    sampled = len(re.findall(r"\bvar\s+\w+\s*:\s*texture_(?!storage_)", code))
    storage = len(re.findall(r"\bvar\s+\w+\s*:\s*texture_storage_", code))
    buffers = len(re.findall(r"\bvar\s*<\s*storage\b", code))
    require(sampled <= 8 and storage <= 4 and buffers <= 6,
            f"{path}: {sampled} sampled, {storage} storage textures, {buffers} buffers")
    return buffers


def resources():
    for directory in ("stdlib", "scenes", "out"):
        for path in Path(directory).rglob("*.wgsl"):
            require(not re.search(r"\boverride\b", strip_comments(path.read_text())),
                    f"{path}: forbidden pipeline specialization")
    banned = re.compile(r"\boverride\b|\bvar\s*<\s*workgroup\b|\bframe\.eye\.w\b")
    for path, text in transitive(SHADERS).items():
        if path == GROOM:
            text = re.sub(r"var<workgroup>\s+dg_\w+\s*:[^;]+;", "", text)
        hit = banned.search(text)
        require(not hit, f"{path} forbidden construct {hit}")
        if path in SHADERS:
            require(not DERIVATIVE.search(text), f"{path} contains derivatives")
        if path in LIBS:
            groups = re.findall(r"@group\s*\(\s*(\d+)\s*\)", text)
            if LIBS[path] == "SKM":
                require(sorted(groups) == ["1", "2"], f"{path} unexpected bindings")
                for group, access, name in ((1, "read", "SkmLut"), (2, "read_write", "SkmLutOut")):
                    code = re.sub(r"\s+", "", text)
                    require(f"@group({group})@binding(2)var<storage,{access}>{name}:array<vec4f,16384>" in code,
                            f"incorrect KM layout for {name}")
            else:
                require(not groups, f"{path} must be a pure module")
    for root in SHADERS:
        sources = transitive([root])
        # The GI and groom libraries export disjoint kernels. Their
        # compacted modules are counted below, including loft_params.
        if not {GROOM, GI}.intersection(sources):
            binding_count(root, "\n".join(sources.values()))
    for path, prefix in ((GROOM,"DG_"),(GI,"UGI_")):
        for kind, name in declarations(strip_comments(path.read_text())):
            require(name.upper().startswith(prefix), f"{path}: unregistered symbol {name}")


def declarations(text):
    depth = 0
    for match in re.finditer(r"[{}]|"+DECL.pattern, text):
        if match[0] == "{":
            depth += 1
        elif match[0] == "}":
            depth -= 1
        elif depth == 0:
            yield match.groups()


def prefixes():
    owners = {}
    for path, prefix in LIBS.items():
        text = strip_comments(path.read_text())
        require(not re.search(r"\bvar\s+sm\b", text), f"{path} contains a bare sm variable")
        for kind, symbol in declarations(text):
            expected = prefix.lower()+"_" if kind == "fn" else prefix+"_"
            permitted = symbol.startswith(expected)
            if kind == "var":
                permitted = prefix == "SKM" and symbol in ("SkmLut", "SkmLutOut")
            if kind in ("struct", "alias"):
                permitted |= symbol.startswith(prefix.title())
            require(permitted, f"{path} has unexpected {kind} {symbol}")
            require(symbol not in owners, f"duplicate declaration: {symbol} in {path}")
            owners[symbol] = path
    # Scan beyond the linked graph, including Loft owners of WGSL-like names.
    candidates = command("rg", "--files", "stdlib", "-g", "*.wgsl", "-g", "*.loft")
    names = re.compile(r"\b(?:"+"|".join(map(re.escape, owners))+r")\b")
    for path in map(Path, candidates.splitlines()):
        if path in LIBS:
            continue
        raw = path.read_text()
        if not names.search(raw):
            continue
        text = strip_comments(raw)
        if path.suffix == ".loft":
            text = re.sub(r"#.*", "", text)
        for _, symbol in declarations(text):
            require(symbol not in owners, f"{path} redeclares {symbol} from {owners.get(symbol)}")
    linked = transitive([FIXTURES / "check_unified_head_root.wgsl"])
    require(LIBS.keys() <= linked.keys(), "unified root omitted a module")
    for path in LIBS:
        used = any(re.search(r"\b"+symbol+r"\s*\(", code)
                   for symbol, owner in owners.items() if owner == path
                   for source, code in linked.items() if source.parent == FIXTURES)
        require(used, f"no fixture call for {path}")


def wgsl():
    result = json.loads(command(LOFT, "wgsl-check", "--json", "--forbid-holes", *SHADERS))
    require(result["ok"] and result["failed"] == 0 and result["checked"] == len(SHADERS)
            and len(result["files"]) == len(SHADERS), result)
    for row in result["files"]:
        require(row["ok"] and row["abi_hash"] and not row["required_features"], row)


def lint(require_naga):
    flags = ["--require-naga"] if require_naga else []
    result = json.loads(command(sys.executable, "tools/wgsl_lint.py", "--json",
                                "--forbid-holes", "--strict-groups", *flags, *LIBS, GROOM, GI, SCENE, FIXTURES))
    require(result["ok"] and result["error_count"] == 0 and result["legacy_hole_files"] == 0
            and result["legacy_unused_stub_files"] == 0, result)


def linked_shaders(path):
    # OpenPBR also exports a derivative-based AA helper. Check the actual
    # compacted modules so any reachable use of it fails the gate.
    with tempfile.TemporaryDirectory() as directory:
        bundle = Path(directory) / "head.loftb"
        command(LOFT, "build", path, "--det-only", "--precision", "f32", "-o", bundle)
        with bundle.open("rb") as f:
            require(f.read(8) == b"LOFTB001", "unknown bundle format")
            # Section 3 in loft-format/src/bundle.rs holds length-prefixed WGSL.
            f.seek(56 + 2*56)
            tag, offset, size = struct.unpack("<QQQ", f.read(24))
            require(tag == 3, "missing shader section")
            f.seek(offset)
            count, = struct.unpack("<Q", f.read(8))
            require(count > 0, "empty shader section")
            for _ in range(count):
                length, = struct.unpack("<Q", f.read(8))
                code = f.read(length).decode()
                require(not DERIVATIVE.search(code), f"{path} linked a derivative")
                require(not re.search(r"\boverride\b", code), f"{path} linked specialization")
                for var in re.findall(r"var\s*<\s*workgroup\s*>\s*(\w+)", code):
                    require(var.startswith("dg_"), f"{path}: unexpected shared memory {var}")
                yield code
            require(f.tell() == offset + size, "invalid shader section length")


def offline(path):
    result = json.loads(command(LOFT, "check", "--offline", "--precision", "f32", "--json", path))
    audit = result["l0_static"]
    require(result["ok"] and result["exit_code"] == 0 and audit["passes"], result)
    require(audit["diagnostics"] == [] and audit["max_storage_per_stage"] <= 6 and
            0 <= audit["max_workgroup_shmem_bytes"] <= 5132, audit)
    for row in audit["passes"]:
        cap = {"dg_tile_raster":5132, "dg_tile_replay":2568,
               "dg_tile_scan":1024, "dg_vellus_scan":1024}.get(row["label"],0)
        require(row["det"] is True and 0 <= row["shmem_bytes"] <= cap and row["storage_buffers"] <= 6, row)
    # L0 counts explicit bindings only. The emitted modules include group
    # zero exactly when referenced, even if a pass is renamed or fused.
    modules = list(linked_shaders(path))
    maximum = max(binding_count(path, code) for code in modules)
    if path in (SCENE / "main.loft", FIXTURES / "check_unified_head_root.loft"):
        linked = "\n".join(modules)
        for prefix in LIBS.values():
            require(re.search(r"\bfn\s+" + prefix.lower() + "_", linked), f"{path} omitted {prefix}")
    if path == SCENE / "main.loft":
        for symbol in ("ugi_trace_bvh_ray", "ugi_gather", "dg_tile_raster", "dg_coil_vs",
                       "dg_scatter_curl_skin", "weye_caustic", "weye_crypt_shadow",
                       "oral_aperture_light_visible", "shpm_eval_metric_borders", "sm_burley_cosines"):
            require(symbol in linked, f"unreachable {symbol}")
    print(f"{path} passes={len(audit['passes'])} det=100% shmem={audit['max_workgroup_shmem_bytes']}B max_ssbo={maximum} diags=0")


def geometry():
    root = Path("out/expedition_8h_heads")
    doc = json.loads((root / "manifest_p1.json").read_text())
    report = doc["geometry"]
    require(len(doc["jobs"]) == len({j["id"] for j in doc["jobs"]}) == 55, "shot census")
    require(list(report["cc_control_edges"].values()) == [36, 36, 16, 32, 6, 16]
            and list(report["cc_welded_edges"].values()) == [80, 80, 14, 58, 24, 42],
            "compact or welded crease families changed")
    require(doc["subject_abi_version"] == report["subject_abi_version"] == 2, "subject ABI")
    for key in ("hockey_mask", "face_and_pinna", "frontal_no_ears"):
        matrix = report[key]["rms_mm"]
        for a in range(5):
            for b in range(a):
                require(3.5 <= matrix[a][b] == matrix[b][a] < float("inf"), f"{key} s{a}/s{b}")
    require(len(report["heroes"]) == 5, "missing archive")
    for s, hero in enumerate(report["heroes"]):
        raw = (root / "archives" / f"s{s}.bin").read_bytes()
        require(hero["subject"] == s and hero["has_tusks"] is (s == 3) and
                (hero["drape_max_mm"] > 0 if s == 3 else hero["drape_max_mm"] == 0) and
                len(raw) == hero["archive_bytes"] < 512000 and
                hashlib.sha256(raw).hexdigest() == hero["sha256"], f"invalid archive s{s}")
        require(len(hero["tiers"]) == 2, f"missing geometry tier s{s}")
        for tier, mesh in enumerate(hero["tiers"]):
            require(mesh["active_triangles"] == (35324, 141296)[tier] + 512*hero["has_tusks"]
                    and mesh["min_projected_area_ratio"] > 0 and mesh["swept_eye_clearance_mm"] > .14,
                    f"invalid motion s{s} tier {tier}")
    for name in ("HeadGeom", "HeadTopo", "MacroAgeExprBuf", "SceneOpticalBuf", "GiOrder"):
        data = (root / "tables" / f"{name}.bin").read_bytes()
        require(hashlib.sha256(data).hexdigest() == report["tables"][name]["sha256"], name)
        # A stale third directory entry silently selects the legacy lid
        # or ellipsoid fit even if the table's own hash is correct.
        if name in ("HeadTopo", "SceneOpticalBuf"):
            start, size, count, stride = struct.unpack_from("<4I", data, 48)
            subjects = 1 if name == "HeadTopo" else 5
            expected = (5, 544) if name == "HeadTopo" else (4, 4)
            require((count, stride) == expected and size == count*stride and
                    16*(start+size*subjects) == len(data), f"{name}: missing fit data")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--with-scene", action="store_true", help="also audit generated tables and main.loft")
    parser.add_argument("--require-naga", action="store_true")
    parser.add_argument("--with-wave2", action="store_true")
    args = parser.parse_args()
    checks = [("0 inputs", preflight, ()), ("1 crates", crates, ()),
              ("2 resources", resources, ()), ("3 symbols", prefixes, ()),
              ("4 WGSL", wgsl, ()), ("4 lint", lint, (args.require_naga,))]
    checks.extend(("5 "+p, offline, (FIXTURES / f"check_{p}.loft",)) for p in PROBES)
    if args.with_scene:
        checks.extend([("5 H-G3", geometry, ()), ("5 scene", offline, (SCENE / "main.loft",))])
    if args.with_wave2:
        checks.append(("6 wave2", command, ("bash", "tests/wave2_fixtures/run_wave2_gate.sh")))
    failed = 0
    for label, check, params in checks:
        try:
            check(*params)
        except (OSError, ValueError, KeyError, TypeError, IndexError, struct.error) as exc:
            print(f"FAIL [{label}] {exc}", file=sys.stderr)
            failed += 1
        else:
            print(f"PASS [{label}]")
    return int(failed != 0)


if __name__ == "__main__":
    sys.exit(main())
