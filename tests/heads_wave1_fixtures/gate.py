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
LOFT = Path(os.environ.get("LOFT_BIN", "target/lab/loft"))
LIBS = {
    Path("stdlib/lighting/ltc_rect.wgsl"): "LTC",
    Path("stdlib/skin/km_lut.wgsl"): "SKM",
    Path("stdlib/post/portrait_camera.wgsl"): "PCAM",
    Path("stdlib/post/stylized_portrait.wgsl"): "STYL",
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


def scene_contract():
    # Loft packs scalar params alphabetically after the three engine rows.
    # Adding a finish control must not silently change subject or tier.
    params = re.findall(r"^param (\w+): f =", (SCENE / "main.loft").read_text(), re.M)
    abi = (SCENE / "common_abi.wgsl").read_text()
    slots = {name: int(slot) for name, slot in re.findall(
        r"fn hh2_(\w+)\(\).*?loft_params\[(\d+)\]", abi)}
    names = {"yaw_offset": "yaw", "tier_mode": "tier"}
    require(slots == {names.get(name, name): i for i, name in enumerate(sorted(params), 3)}, slots)
    require(len(params) == len(slots) == 13, "portrait parameter count")

    def compact(path):
        return re.sub(r"\s+", "", strip_comments(path.read_text()))

    head = compact(SCENE / "pass_head.wgsl")
    eye = compact(Path("stdlib/character/wet_eye_optics.wgsl"))
    lens = compact(Path("stdlib/character/portrait_lens.wgsl"))
    rig = compact(SCENE / "pass_rig.wgsl")
    # Calibrated Nobody HEYKEL portrait studio shared by skin, eyes, groom, and clay.
    require("plens_make_studio_rig(HH2_AIM,hh2_rig(),0.)" in head
            and "letk=array<vec4f,5>(" not in head and "letf=array<vec4f,5>(" not in head,
            "head must use the shared calibrated plens_make_studio_rig without low-angle overrides")
    for marker in ("plens_make_softbox(c,-44,43,1300,1250,2100,1.0,",
                   "plens_make_softbox(c,87,15,1700,3600,2400,0.13,",
                   "plens_make_softbox(c,129,27,1400,300,1400,0.14,"):
        require(marker in lens, f"missing calibrated HEYKEL studio lamp {marker}")
    require("hh2_eye_fill(" not in head and "vec2f(42,14)" not in head
            and "sm_ines_rational_clip(front+strip," not in head,
            "removed legacy fake eye fill card or primary GGX clipping returned")
    for code, markers in (
        (eye, ("letseam_w0=0.04", "weye_bell((panel.x-0.42)/seam_w)",
               "letiris_contact=0.65+0.35*contact", "letopen_gap=smoothstep(0.12,2.8,a+b)",
               "vec3f(.32,.28,.25)*open_gap", "max(f,vec3f(.30,.27,.24)*open_gap)",
               "vec3f(.24,.19,.15)*(.35*ik+.65*ib+sky)", "upper=mix(.42,1.,smoothstep(0.,3.2,",
               "lower=mix(.76,1.,smoothstep(0.,1.4,", "corner=mix(.68,1.,smoothstep(0.,2.5,",
               "vec3f(mix(.54,1.,upper),upper,.96*upper)*lower*corner",
               "letfilm=0.20*mix(1.0,0.73,smoothstep(38.0,82.0,age))*select(1.0,0.55,side>0.0)",
               "0.012,0.025+0.06*(hi-lo)",
               "letw_fil=sqrt(0.065*0.065+fp*fp/6.0)", "letline=(0.065/w_fil)*weye_bell(d/w_fil)",
               "0.58*dome+0.26*plica", "0.62*smoothstep(0.,.08,uv.y)*(1.0-skin)")),
        (head, ("fnhh2_eye_lamp(b:PLENS_Softbox,p:vec3f,axes:vec3f,vis:f32)->WEYE_Light",
                "letk=hh2_eye_lamp(rig.key,p,axes,vis)",
                "letf=hh2_eye_lamp(rig.fill,p,axes,hh2_eye_fill_vis(rig.fill,p,axes))",
                "huy_pupil_radius_mm(180000.*flux_q,hh2_age())",
                "fnhh2_nostril_atten(uv:vec2f,skin_ext:f32)->f32",
                ".035+.965*exp(-t*sqrt(t))",
                "letnose_atten=hh2_nostril_atten(v.uv,v.rest_skin.w)",
                "letfill_vis=v.p_ao.w*v.p_ao.w*nose_atten",
                "body*=nose_atten*lip_seal.rgb",
                "*cav_ao*nose_atten*lip_seal.w",
                "bitcast<vec4u>(SceneOpticalBuf[3])",
                "info.x+info.y*hh2_subject()+select(0u,4u,left)",
                "mix(SceneOpticalBuf[base+i],SceneOpticalBuf[base+8u+i],hh2_expr())",
                "SM_Wetness(0.,0.,0.,1.)",
                "varsharp=hh2_reflection(skin.narrow,skin.f0,view,key,fill,rim,spec_vis,max(0.,1.+glint_delta))",
                "sm_ines_rational_clip(sharp,wet_cov*SM_INES_LIP_CLIP_K)",
                "krg_eval_aniso_field(h,fp_major,",
                "sm_skin_alpha_spatial(", "letradius=max(.55,")),
    ):
        for marker in markers:
            require(marker in code, f"missing portrait invariant {marker}")
    require(0 < rig.find("shpm_globe_guard_mm(") < rig.find("p=hh2_contact(") < rig.find("PosedOut[dst]="),
            "lid contact must follow sculpt and precede the final store")
    require("orbital>22.&&lid==0.&&all(mask.xyz==vec3f(0))" not in rig
            and "shpm_orbital_relief(" in rig and "shpm_nasal_relief(" in rig
            and "letfree_lid=1.-smoothstep(0.,.35,lid)" in rig
            and "iflid>0.{disp_mm=clamp(disp_mm,-.18,.18);}" in rig
            and "iflid>0.{p=hh2_contact(p,lid);}" in rig
            and "q.z-front>=.14" in rig,
            "orbital/nasal relief must be unlocked while preserving >0.14 mm lid contact")
    # A fractional lid weight must pin the mesh without erasing the
    # shading normals of the tarsal shelf on that same ring.
    require("letskin=smoothstep(.2,.95,mask.w)" in rig
            and "varfold_weight=skin*(1.-saturate(mask.x+mask.y+mask.z))" in rig
            and "PosedOut[dst+2u]=vec4f(pos.xyz,fold_weight)" in rig
            and "ifv.tissue==0u&&v.rest_skin.w>0." in head, "fragment folds inherited a mesh pin")
    require("ifhh2_clay()" not in head.partition("fnhh2_groom()")[2].partition("@compute")[0],
            "clay-dependent groom cannot be cached by subject and tier")
    # Draw counts are specialized before runtime subject selection. Size
    # the draw from every coiled family, including the final brow row.
    shader = compact(GROOM)
    schedule = compact(GROOM.with_suffix(".loft"))
    scene = compact(SCENE / "main.loft")
    # A stale 16-row config or a short dispatch loses just one eye or
    # the lower lashes, while the rest of the groom still renders.
    for fn in ("weye_lash_point", "weye_lash_coverage"):
        body = eye.partition(f"fn{fn}(")[2].partition("fn")[0]
        require("weye_lash_fan(" in body and "weye_lash_path(" in body and "weye_closure(" in body,
                f"{fn} no longer follows the shared lash guides")
    require("capacity:16+314*7)" in scene and "dispatch(head::hh2_groom_cs,5)" in scene
            and "@compute@workgroup_size(64)fnhh2_groom_cs(" in head
            and "WEYE_LASHES*2u==314u&&WEYE_LASH_STEPS==6u" in head
            and "weye_lash_point(eye,hh2_eye_seed(left)" in head
            and "WEYE_Iris(r.iris,pupil,hh2_age(),hh2_eye_seed(left))" in head
            and "dg_port::dg_lash_vs,dg_port::dg_coil_fs,vertices:11304," in schedule
            and "DG_LASH" not in shader, "visible lashes and optical curtain diverged")
    rows = shader.partition("constDG_FAMILIES=")[2].partition(";")[0]
    families = re.findall(r"DG_Family\((?:DG_\w+,(\d+),(\d+),|\))", rows)
    require(len(families) == 5*8, "expected eight family slots per recipe")
    recipes = [[(int(n), int(k)) for n, k in families[i:i+8] if n] for i in range(0, 40, 8)]
    for s, recipe in enumerate(recipes):
        roots = sum(n for n, k in recipe)
        segments = sum(n*k for n, k in recipe)
        require(0 < roots <= 12288 and roots+segments <= 131072 and (s == 1 or segments <= 65536),
                f"s{s} exceeds the strand, control point or tile stream capacity")
    coils = recipes[1]
    count = sum(n for n, k in coils)
    require(count and all(k == 12 for n, k in coils) and f"constDG_COIL_CAP={count}u;" in shader
            and f"table(DG_CoilsBuf,row:DG_Quad,capacity:{count}*15)" in schedule,
            "coil capacity must match every bound family")
    require("dg_coil_layer(GroomCfg,HeadPosed,Z)" in compact(SCENE / "main.loft") and
            f"dg_coil_layer(cfg,posed,depth_tex,verts={count*72})" in schedule,
            f"coil draw must cover {count} slots of 12 quads")
    # A partial draw can hide only the last family (ears, jaw or bun)
    # while the crown and even the volume probes still look populated.
    mass = compact(GROOM.with_name("hair_mass_cheat.wgsl"))
    sizes = dict(re.findall(r"constHM_(COUNT|STEPS|RING)=(\d+)u;", mass))
    guides, steps, ring = (int(sizes[name]) for name in ("COUNT", "STEPS", "RING"))
    require(64 <= guides <= 160 and guides % 16 == 0 and
            f"table(DG_Locks,row:DG_Quad,capacity:{guides}*2*{steps+1}*3)" in schedule and
            f"dg_port::dg_lock_fs,vertices:{guides*2*steps*ring*6}," in schedule and
            f"dg_port::dg_lock_fringe_fs,vertices:{guides*2*steps*ring*6},cull:back,blend:additive" in schedule and
            f"dg_port::dg_wisp_vs,dg_port::dg_wisp_fs,vertices:{guides*5*steps*6}," in schedule,
            "swept guide table and draws must cover both branches and all flyaways")
    require(0 < schedule.index("passdg_clear_layers") < schedule.index("passdg_lock_fringe")
            < schedule.index("passdg_flyaways") and schedule.count("passdg_clear_layers") == 1,
            "a late clear erases the translucent locks")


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
    # Check each dependency as a root. A sibling import in the caller
    # can otherwise hide a missing dependency such as OpenPBR's DFG lookup.
    modules = sorted(transitive(SHADERS))
    result = json.loads(command(LOFT, "wgsl-check", "--json", "--forbid-holes", *modules))
    require(result["ok"] and result["failed"] == 0 and result["checked"] == len(modules)
            and len(result["files"]) == len(modules), result)
    for row in result["files"]:
        require(row["ok"] and row["abi_hash"] and not row["required_features"], row)
    print(f"WGSL modules={len(modules)} roots={len(SHADERS)} holes=0 errors=0")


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
        # Outside a workspace, Loft can resolve an older groom schedule
        # even while the scene's relative WGSL imports point to this tree.
        labels = {row["label"] for row in audit["passes"]}
        missing = {"dg_invalidate_bake", "dg_prepare_bake", "dg_bake_strands", "dg_deposit", "dg_bake_locks",
                   "dg_deposit_locks", "dg_light_volume", "dg_lock_surface", "dg_lock_fringe",
                   "dg_flyaways", "dg_lashes"} - labels
        require(not missing, f"missing groom passes {sorted(missing)}, check workspace stdlib resolution")
        require("dg_patch_blocks" not in labels and "dg_distribution" in linked,
                "fitted portrait unexpectedly rebuilt the live CDF")
        for symbol in ("ugi_trace_bvh_ray", "ugi_gather", "dg_tile_raster", "dg_coil_vs",
                       "dg_scatter_curl_skin", "dg_tinted_fiber", "dg_penumbra", "dg_weighted_layer",
                       "hm_temple", "hm_fibers", "hm_bands", "hm_transport",
                       "weye_caustic", "weye_crypt_shadow", "weye_lash_point", "weye_lash_coverage",
                       "styl_eval_facial_planes", "styl_eval_eye", "styl_apply_portrait",
                       "oral_aperture_light_visible", "shpm_eval_metric_borders", "sm_burley_cosines",
                       "shpm_eval_mesoscale", "shpm_eval_micro_folds", "shpm_globe_guard_mm",
                       "sm_skin_alpha_spatial", "sm_epidermis", "sm_fp_major", "sm_grazing_spec_rolloff"):
            require(symbol in linked, f"unreachable {symbol}")
    print(f"{path} passes={len(audit['passes'])} det=100% shmem={audit['max_workgroup_shmem_bytes']}B max_ssbo={maximum} diags=0")


def groom_topology(data, geom):
    # dg_patch reads the directory as u32. dg_indices converts the f32
    # corner IDs numerically. A valid checksum alone cannot detect an
    # all-zero skin CDF caused by swapping the two encodings.
    require(struct.unpack_from("<4I", data) == (0x48544F50, 2, 1, len(data)//16), "HeadTopo ABI")
    base = 4
    for tier, count in enumerate((107508, 425424), 1):
        require(struct.unpack_from("<4I", data, 16*tier) == (base, count, count, 1),
                f"HeadTopo tier {tier-1} corner range")
        _, rows, vertices, stride = struct.unpack_from("<4I", geom, 16*tier)
        require(rows == 3*vertices and stride == 3 and vertices <= 72000, "HeadGeom stride")
        corners = memoryview(data)[16*base:16*(base+count)]
        skin = 0
        for a, tissue, b, c in struct.iter_unpack("<f8xIf12xf12x", corners):
            require(all(i.is_integer() and 0 <= i < vertices for i in (a, b, c)), "invalid groom bind ID")
            skin += tissue == 0 and len({a, b, c}) == 3
        require(skin > 0, f"no groom surface on tier {tier-1}")
        print(f"HeadTopo tier={tier-1} corners={count} skin_triangles={skin}")
        base += count
    require(struct.unpack_from("<I", data, 48)[0] == base, "skull planes overlap corners")


def groom_roots(data, report):
    # Use the actual shader tags and counts. A recipe edit must not shift
    # all the following cohorts onto an unrelated set of triangles.
    shader = strip_comments(GROOM.read_text())
    tags = dict(re.findall(r"const (DG_\w+) = (\d+)u;", shader))
    rows = re.findall(r"DG_Family\((?:(DG_\w+),(\d+),|\))", shader.partition("const DG_FAMILIES")[2])
    require(len(rows) == 40, "groom family layout")
    require(struct.unpack_from("<4I", data) == (0x44475231, 1, len(data)//4, 0), "DGR1 header")
    cursor = 364
    for s, hero in enumerate(report["heroes"]):
        require(hero["archive_bytes"]+hero["groom_gzip_bytes"]+16 < 500*1024, f"s{s} portrait budget")
        for tier, mesh in enumerate(hero["tiers"]):
            stats = mesh["groom"]
            for slot in range(9):
                offset = 16*(1+(2*s+tier)*9+slot)
                base, count, mass, kind = struct.unpack_from("<4I", data, offset)
                require([base, count, mass, kind] == stats["families"][slot], "DGR1 manifest mismatch")
                if slot < 8:
                    label, n = rows[8*s+slot]
                    require(kind == int(tags.get(label, 0)) and count == int(n or 0), "DGR1 recipe mismatch")
                else:
                    require(kind == 8 and count == min(mass, 16384), "DGR1 vellus mismatch")
                if count == 0:
                    continue
                require(base == cursor and mass > 0, "empty or misaligned groom CDF")
                for word, in struct.iter_unpack("<I", data[4*base:4*(base+count)]):
                    require((word & 0x3ffff) < (35324, 141296)[tier] and
                            ((word >> 18) & 127)+(word >> 25) <= 126, "invalid triangle or barycentric")
                cursor += count
            require(stats.get("jaw_count", 0) == (24, 0, 0, 36, 0)[s] and stats.get("jaw_max_mm", 0) <= 12,
                    f"s{s} tier {tier} jaw targets")
    require(4*cursor == len(data), "DGR1 table extent")


def geometry(cycle=False):
    root = Path("out/expedition_8h_heads")
    if cycle:
        wave, shots = "c1", 216
    elif (root / "manifest_p1.json").is_file():
        wave, shots = "p1", 55
    else:
        # The default generator emits Wave 1 with the same packed tables.
        wave, shots = "w1", 65
    path = root / f"manifest_{wave}.json"
    print(f"Checking {path}")
    doc = json.loads(path.read_text())
    report = doc["geometry"]
    require(doc["tag"] == "heads_"+wave and len(doc["jobs"]) == len({j["id"] for j in doc["jobs"]}) == shots,
            f"{wave} shot census")
    angles = {"front": (0, 0), "three_quarter": (1, 23), "profile": (2, 8), "low_rim": (3, 0)}
    profiled = {job["id"]: dict(p.split("=", 1) for p in job["set"])
                for job in doc["jobs"] if job["also_profile"]}
    require(len(profiled) == 20, "expected 20 GPU timings")
    for s in range(5):
        for view, (angle, offset) in angles.items():
            key = f"s{s}_{view}"
            params = profiled[key]
            require([int(params[k]) for k in ("subject", "angle", "yaw_offset", "clay", "audit", "closeup")]
                    == [s, angle, offset, 0, 0, 0], f"{key} wrong portrait or camera")
    if wave != "p1":
        probes = {job["id"] for job in doc["jobs"] if "audit=3" in job["set"]}
        require(probes == {f"s{s}_groom" for s in range(5)}, "missing per-subject groom audits")
        from spurt_rtx_runner import render_plan
        plan = list(render_plan(doc, "loft", "shots"))
        require(sum(len(j["commands"]) for j in plan) == 2*shots+20, "RTX repeat/profile census")
        require("param unsharp: f = 0.26 " in (SCENE / "main.loft").read_text(),
                "portrait finish default differs from the paired shots")
        for job in plan:
            settings = dict(kv.split("=", 1) for kv in job["set"])
            raw = job["angle"].startswith("raw_") or int(settings["audit"]) != 0
            require(float(settings["unsharp"]) == (0 if raw else .26)
                    and float(settings["grain"]) == (0 if raw else .85), f"{job['id']} finish settings")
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
    for name in ("HeadGeom", "HeadTopo", "MacroAgeExprBuf", "SceneOpticalBuf", "GiOrder", "GroomRoots"):
        data = (root / "tables" / f"{name}.bin").read_bytes()
        require(hashlib.sha256(data).hexdigest() == report["tables"][name]["sha256"], name)
        if name == "GroomRoots":
            groom_roots(data, report)
        if name == "HeadGeom":
            geom = data[:64]
        if name == "HeadTopo":
            groom_topology(data, geom)
        # A stale third directory entry silently selects the legacy lid
        # or ellipsoid fit even if the table's own hash is correct.
        if name in ("HeadTopo", "SceneOpticalBuf"):
            start, size, count, stride = struct.unpack_from("<4I", data, 48)
            subjects = 1 if name == "HeadTopo" else 5
            expected = (5, 544) if name == "HeadTopo" else (4, 4)
            require((count, stride) == expected and size == count*stride and
                    16*(start+size*subjects) == len(data), f"{name}: missing fit data")
            if name == "SceneOpticalBuf":
                # Each subject has two poses, each with right and left
                # cubic fits. The shared endpoints pin both canthi.
                for i, fit in enumerate(struct.iter_unpack("<16f", data[16*start:])):
                    upper, lower = fit[8:12], fit[12:16]
                    require(fit[0]*(-1 if i%2 == 0 else 1) > 0 and abs(fit[3]-14.6) < 1e-5
                            and fit[5]-fit[4] > 15 and upper[::3] == lower[::3]
                            and upper[1] > lower[1] and upper[2] > lower[2], f"lid fit {i}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--with-scene", action="store_true", help="also audit generated tables and main.loft")
    parser.add_argument("--cycle1", action="store_true", help="audit the Cycle 1 manifest, tables and scene")
    parser.add_argument("--require-naga", action="store_true")
    parser.add_argument("--with-wave2", action="store_true")
    args = parser.parse_args()
    checks = [("0 inputs", preflight, ()), ("1 crates", crates, ()),
              ("2 resources", resources, ()), ("3 symbols", prefixes, ()),
              ("4 WGSL", wgsl, ()), ("4 lint", lint, (args.require_naga,))]
    checks.extend(("5 "+p, offline, (FIXTURES / f"check_{p}.loft",)) for p in PROBES)
    if args.with_scene or args.cycle1:
        checks.extend([("5 portrait ABI and optics", scene_contract, ()), ("5 H-G3", geometry, (args.cycle1,)),
                       ("5 scene", offline, (SCENE / "main.loft",))])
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
