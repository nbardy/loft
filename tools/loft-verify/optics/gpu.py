"""agent-build --gpu-share uv run --with numpy --with pillow --with wgpu python tools/loft-verify/optics/gpu.py"""

import json
import math
import re
import sys
from pathlib import Path

import numpy as np
import wgpu
from PIL import Image
from render import out, scenes

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from optics_numerical_oracle import conductor_fresnel, ggx_e_quad, pdf_glass, vnorm


def record(name, rows):
    (out / (name + ".json")).write_text(json.dumps(rows, indent=2))


def furnace():
    bits = np.array(Image.open(out / "furnace.png"))[:, :, 0]
    assert np.isin(bits, [0, 255]).all()
    ms = np.packbits(bits, axis=1, bitorder="little").view("<f4").reshape(6, 6)
    worst = 0.0
    for r, row in zip([0.1, 0.25, 0.45, 0.65, 0.96875, 1.0], ms):
        ss = [ggx_e_quad(mu, r, 65536) for mu in [0.001, 0.02, 0.1, 0.25, 0.6, 1.0]]
        err = np.array(ss) + row - 1
        print("furnace", r, err)
        worst = max(worst, max(abs(err)))
    assert worst < 0.01
    record(
        "furnace",
        [["White furnace", f"{worst:.3%}", "Maximum |E + integrated compensation − 1| across 36 cells"]],
    )


def link(file, seen=None):
    if seen is None:
        seen = set()
    file = file.resolve()
    if file in seen:
        return ""
    seen.add(file)
    src = file.read_text()
    deps = ""
    for dep, alias in re.findall(r'//@import "([^"]+)" as (\w+)', src):
        deps += link(file.parent / dep, seen)
        src = src.replace(alias + "::", "")
    return deps + src + "\n"


def pipeline(file, entry, **kw):
    return dev.create_compute_pipeline(
        layout="auto",
        compute={"module": dev.create_shader_module(code=link(file)), "entry_point": entry, "constants": kw},
    )


def dispatch(pipe, group, resources, dims):
    encoder = dev.create_command_encoder()
    p = encoder.begin_compute_pass()
    p.set_pipeline(pipe)
    for g in range(group + 1):
        entries = [{"binding": i, "resource": r} for i, r in resources.items()] if g == group else []
        p.set_bind_group(g, dev.create_bind_group(layout=pipe.get_bind_group_layout(g), entries=entries))
    p.dispatch_workgroups(*dims)
    p.end()
    dev.queue.submit([encoder.finish()])


def scalar():
    buf = dev.create_buffer(size=65536 * 128, usage=wgpu.BufferUsage.STORAGE | wgpu.BufferUsage.COPY_SRC)
    dispatch(pipeline(Path(__file__).with_name("probe.wgsl"), "probe"), 2, {0: {"buffer": buf}}, (1024,))
    a = np.frombuffer(dev.queue.read_buffer(buf), np.float32).reshape(-1, 8, 4).astype(float)
    assert np.isfinite(a).all()
    ev, w, p, q = a[:, 0].T
    f, rev, z, e = a[:, 1].T
    mask = ev == 4
    adj = abs(f[mask] * 2.25 - rev[mask]) / np.maximum(1.0, rev[mask])
    pe = abs(p - q) / np.maximum(p, 1e-5)
    print(
        "exit null, flux, max adjoint, pdf relative p99/max",
        np.mean(e == 0),
        w.mean(),
        adj.max(),
        np.percentile(pe, 99),
        pe.max(),
    )
    assert (
        np.mean(e == 0) == 0.5
        and w.max() <= 1.000001
        and adj.max() < 0.001
        and np.percentile(pe, 99) < 0.0001
    )
    # Independent light-space integral, binned by signed cosine.
    o = vnorm((0.35, -0.2, 0.914877))

    def density(j, k):
        c = (j + 0.5) / 128 - 1
        t = (k + 0.5) * math.tau / 256
        s = math.sqrt(1 - c * c)
        return pdf_glass(o, (s * math.cos(t), s * math.sin(t), c), 1.0, 1.5, (0.3, 0.55))

    ref = (
        np.array([sum(density(j, k) for k in range(256)) * math.tau / (256 * 128) for j in range(256)])
        .reshape(8, -1)
        .sum(axis=1)
    )
    obs = np.histogram(z[ev != 0], bins=8, range=(-1, 1))[0] / len(z)
    print(
        "pdf bins, null, total mass, max bin error",
        obs,
        np.mean(ev == 0),
        ref.sum() + np.mean(ev == 0),
        max(abs(obs - ref)),
    )
    assert abs(ref.sum() + np.mean(ev == 0) - 1) < 0.005 and max(abs(obs - ref)) < 0.005
    u = (np.arange(len(z)) + 0.5) / len(z)
    l2 = ((380 + 400 * u) / 1000) ** 2
    nb = np.sqrt(
        1
        + sum(
            b * l2 / (l2 - c)
            for b, c in zip([1.03961212, 0.231792344, 1.01046945], [0.00600069867, 0.0200179144, 103.560653])
        )
    )
    sell, cau, art, cond = a[:, 2].T
    errors = [
        max(abs(sell - nb)),
        max(abs(cau - nb)),
        max(abs(art - 0.999 * u)),
        max(abs(cond - [conductor_fresnel(x, 0.18, 3.0) for x in u])),
    ]
    print("Sellmeier, Cauchy vs BK7, artist, conductor max errors", errors)
    assert np.all(np.array(errors) < [1e-6, 0.003, 1e-5, 1e-5])
    print("Beer split, slab R+T max", a[:, 3].max(axis=0))
    assert a[:, 3, :3].max() < 1e-6 and a[:, 3, 3].max() <= 1.000001
    assert np.allclose(a[:, 4], [100, 0.25, 2, 0])
    focus, offset, axis, near = a[:, 7].T
    k = (nb - 1) / 0.85
    bfl = (1 - 0.46 * k / nb) / (k * (2 - 0.46 * k / nb))
    print(
        "back focal length, max error, slab offset, axis swap, near-equal relative pdf p99/max",
        focus[[0, -1]],
        max(abs(focus - bfl)),
        offset[[0, -1]],
        axis.max(),
        np.percentile(near, 99),
        near.max(),
    )
    assert max(abs(focus - bfl)) < 0.0001 and axis.max() < 1e-5
    eta = 1.7847 + 0.7847 / (25.76 * 1.909624625) * (1 / l2 - 2.896629136)
    assert max(abs(offset - 0.135 * (0.75 - 0.6 / np.sqrt(eta**2 - 0.36)))) < 1e-6
    spec = a[:, 5, :3]
    print(
        "prism 380/780 degrees, mean RGB, 192 strata vs dense",
        np.degrees(a[[0, -1], 5, 3]),
        spec.mean(0),
        spec[((np.arange(192) + 0.5) * len(z) / 192).astype(int)].mean(0) - spec.mean(0),
    )
    assert np.all(a[:, 6, 0] == (np.arange(len(z)) % 2 == 0)) and np.allclose(
        a[:, 6, 1], 0.5 * (1.25 / 3.25) ** 2
    )
    assert abs(a[:, 6, 2].mean() - 2.2) < 0.005 and np.all(a[:, 6, 3] == 2)

    record(
        "scalar",
        [
            [
                "Rough dielectric",
                f"{w.mean():.6f}",
                "Mean R + T in importance transport, 65,536 anisotropic samples",
            ],
            ["Null termination", f"{np.mean(e == 0):.4%}", "Normal exit from 1.5 to air at unit alpha"],
            [
                "Probability mass",
                f"{ref.sum() + np.mean(ev == 0):.6f}",
                "Independent solid-angle integral plus measured null frequency",
            ],
            [
                "Weighted reciprocity",
                f"{adj.max():.2e}",
                "Largest normalized adjoint residual on transmitted rays",
            ],
            [
                "Index of refraction",
                f"{errors[0]:.2e} / {errors[1]:.2e}",
                "Sellmeier and Cauchy maximum error versus f64 N-BK7, 380–780 nm",
            ],
            [
                "Back focus",
                f"{focus[0] * 1000:.2f} → {focus[-1] * 1000:.2f} mm",
                "N-BK7, 1 mm off axis, violet to red",
            ],
            [
                "Prism deviation",
                f"{math.degrees(a[0, 5, 3]):.2f}° → {math.degrees(a[-1, 5, 3]):.2f}°",
                "60° N-SF11, incidence 60°, violet to red",
            ],
            ["Beer split", f"{a[:, 3, :3].max():.2e}", "Largest absolute error over 2.7 m"],
            ["Conductor", f"{errors[2]:.2e}", "Worst normal-incidence Gulbrandsen round trip"],
        ],
    )


def texture(w, h):
    return dev.create_texture(
        size=(w, h, 1),
        format="rgba16float",
        usage=wgpu.TextureUsage.STORAGE_BINDING
        | wgpu.TextureUsage.TEXTURE_BINDING
        | wgpu.TextureUsage.COPY_SRC,
    )


def load(tex):
    data = dev.queue.read_texture({"texture": tex}, {"bytes_per_row": tex.width * 8}, tex.size)
    a = np.frombuffer(data, np.float16).reshape(tex.height, tex.width, 4).astype(float)
    assert np.isfinite(a).all()
    return a


def images(motion=False):
    w, h = (384, 216) if motion else (193, 193)
    src, guide, dst = [texture(w, h) for _ in range(3)]
    dims = ((w + 7) // 8, (h + 7) // 8)
    base = {0: src.create_view(), 1: guide.create_view()}
    post = {0: src.create_view(), 2: guide.create_view(), 4: dst.create_view()}
    stage = Path("stdlib/post/stages_light_wrap.wgsl")
    wrap = pipeline(
        stage,
        "apply_light_wrap_linear",
        WRAP_GAIN=0.42 if motion else 0.25,
        WRAP_THRESH=0.12 if motion else 0.0,
    )
    if not motion:
        gen = scenes / "light_wrap_oracle_gen.wgsl"
        dispatch(pipeline(gen, "gen_oracle_plate"), 3, base, dims)
        dispatch(wrap, 3, post, dims)
        a = load(dst) - load(src)
        assert a.min() >= 0 and a.max() <= 2.0
        d = a.max(axis=2)
        scores = [
            d[8:56, 8:88].max(),
            d[8:56, 104:144].max(),
            d[8:56, 144:].max(),
            d[72:120, 8:88].max(),
            d[72:120, 104:144].max(),
            d[load(guide)[:, :, 3] == 0].max(),
            d[158:163, 46:51].max(),
            d[136:, 144].max(),
        ]
        print("odd frame HDR zones", scores)
        assert all(scores[k] == 0 for k in (0, 2, 3, 4, 5)) and all(scores[k] > 0 for k in (1, 6, 7))
        dispatch(pipeline(stage, "apply_light_wrap_linear", WRAP_GAIN=0.0), 3, post, dims)
        assert np.array_equal(load(src), load(dst))
        record(
            "images",
            [
                [
                    "Forbidden wrap",
                    "0.000000",
                    "Maximum HDR change on uniform step, slope, blocker, sky and far wall",
                ],
                [
                    "Step / hole / rod",
                    " / ".join(f"{scores[j]:.4f}" for j in (1, 6, 7)),
                    "Maximum allowed HDR changes, 193 × 193 pixels",
                ],
            ],
        )
        return
    # One translation axis, eight box strata per pixel at native resolution.
    metal = scenes / "metal_edges.wgsl"

    def sample(x, aa):
        dispatch(
            pipeline(metal, "render_metal_edges", CAM_SHIFT_PX=x, AA_STRENGTH=aa, SHOW_OCCLUDER=1),
            3,
            base,
            dims,
        )
        dispatch(wrap, 3, post, dims)
        id_map = load(guide)[:, :, 0]
        tubes = (id_map >= 2) & (id_map <= 5)
        source = load(src)[:, :, :3]
        return np.stack([source, load(dst)[:, :, :3], source * tubes[:, :, None]]).astype(np.float32)

    # Keep the six-pixel kernel and up to three pixels of integer travel
    # inside the original lattice when reusing the eight phases.
    def run(aa, offset):
        phases = [sample(k / 8 + offset, aa) for k in range(8)]
        return np.array([np.roll(phases[j % 8], -(j // 8), axis=2)[:, :, 9:-9] for j in range(32)])

    a = run(0.0, 0.0)
    b = run(1.0, 0.0)
    ref = np.zeros_like(a)
    for j in range(8):
        ref += run(0.0, (j + 0.5) / 8 - 0.5) / 8
    y = lambda rgb: rgb @ np.array([0.2126, 0.7152, 0.0722])
    rms = []
    for key, im in [("raw", a), ("AA", b), ("8x", ref)]:
        err = y(im - ref)
        rms.append(np.sqrt(np.mean(np.diff(err, axis=0) ** 2, axis=(0, 2, 3))))
        print(
            key,
            "linear RMS, temporal difference RMS, integral ratio",
            np.sqrt(np.mean(err**2, axis=(0, 2, 3))),
            np.sqrt(np.mean(np.diff(err, axis=0) ** 2, axis=(0, 2, 3))),
            y(im).sum((0, 2, 3)) / y(ref).sum((0, 2, 3)),
        )
    integrals = [y(im[:, 2]).sum() / y(ref[:, 2]).sum() for im in (a, b)]
    assert rms[1][1] < rms[0][1]
    record(
        "motion",
        [
            [
                "Tube integral",
                f"{integrals[0]:.3f} → {integrals[1]:.3f}",
                "Sum of tube luminance relative to the 8× control, before wrap",
            ],
            [
                "Temporal RMS",
                f"{rms[0][1]:.4f} → {rms[1][1]:.4f}",
                "Wrapped linear Y difference error, 32 frames at ⅛ px, 8× spatial reference",
            ],
        ],
    )


if __name__ == "__main__":
    dev = wgpu.utils.get_default_device()
    print(dev.adapter.info)
    for name in sys.argv[1:] or ["scalar", "images", "furnace", "motion"]:
        {"scalar": scalar, "images": images, "furnace": furnace, "motion": lambda: images(True)}[name]()
