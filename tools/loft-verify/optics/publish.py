"""Pack the seven comparisons into one offline file. Score pixels before WebP encoding."""

import base64
import io
import json
from hashlib import sha256
from pathlib import Path

import numpy as np
from PIL import Image
from render import out, scenes

main = Path.home() / "git/loft/out"
archive = main / "serenity-studies/astra-v4/stills"


def image(key):
    return np.asarray(Image.open(out / (str(key) + ".png")).convert("RGBA"))


def match(left, right):
    a, b = image(left), image(right)
    print(left, sha256(a.tobytes()).hexdigest(), "different pixels", np.any(a != b, axis=-1).sum())
    assert np.array_equal(a, b)


def encode(rgb):
    stream = io.BytesIO()
    Image.fromarray(rgb[:, :, :3]).save(stream, format="WEBP", quality=95)
    return "data:image/webp;base64," + base64.b64encode(stream.getvalue()).decode()


for shot in ["bridge-wide", "cockpit-wide-planet"]:
    match(shot + "-a", archive / (shot + "-v4"))
for mode in ["fused", "unfused"]:
    match(mode, "main-" + mode)
match("light_wrap_oracle-a", "legacy")
for name in ["light_wrap_oracle-a", "light_wrap_oracle-b", "fused"]:
    other = "unfused" if name == "fused" else name + "-unfused"
    diff = abs(image(name).astype(int) - image(other))
    print(name, "max LSB", diff.max())
    assert diff.max() <= 1

# Project the crossing quad independently. Four subpixels of a 256-step
# rasterizer cover vertex rounding at the edges of the two triangles.
light = image("glass_pane_raster-b")
h, w = light.shape[:2]
y, x = np.where(np.any(light != image("dark-rod"), axis=2))
scale = 2 * 2.2 / (3.85 * h)
dx, dy = (x + 0.5 - w / 2) * scale + 0.08, (h / 2 - y - 0.5) * scale + 0.02
norm = np.hypot(0.92, 0.39)
du = abs(0.92 * dx + 0.39 * dy) / norm - 0.038
dv = abs(0.92 * dy - 0.39 * dx) / norm - 0.72
leaks = (np.maximum(du, dv) > scale / 64).sum()
print("changed rod pixels, leaks", len(x), leaks)
assert len(x) > 1000 and leaks == 0

plates = []


def add(key, title, short, label, caption):
    a, b = image(key + "-a"), image(key + "-b")
    expected = {
        "bridge-wide": (520, 1200),
        "cockpit-wide-planet": (520, 1200),
        "light_wrap_oracle": (540, 960),
    }.get(key, (900, 1600))
    assert a.shape[:2] == b.shape[:2] == expected, (key, a.shape, b.shape)
    assert np.any(a != b), key
    print(key, a.shape, "changed", np.any(a != b, axis=-1).sum())
    # Compute the diagnostic before either image goes through the lossy codec.
    delta = np.minimum(255, 8 * np.abs(a.astype(np.int16) - b)).astype(np.uint8)
    plates.append(
        {
            "title": title,
            "short": short,
            "label": label,
            "caption": caption,
            "a": encode(a),
            "b": encode(b),
            "delta": encode(delta),
        }
    )


add(
    "bridge-wide",
    "Forward watch",
    "Bridge",
    "Serenity v4 · frame 84",
    "Follow the green horizon to the centre post. The new pass filters steep normal changes, replaces the canopy tint with a glass slab and wraps light before film development.",
)
add(
    "cockpit-wide-planet",
    "Over the sill",
    "Column",
    "Serenity v4 · frame 84",
    "The same instant from the forward camera. Move the divider over the gasket and the stars just above it. Both controls match the archived v4 frames exactly.",
)
add(
    "serenity_optics_study",
    "Fire in quartz",
    "Quartz",
    "Serenity · independent study",
    "Look through the feed tube at the orange core. The second view bends each colour at the outer and inner walls, with a laminated windscreen across the left bay.",
)
add(
    "prism_lens",
    "The split beam",
    "Dispersion",
    "Spectral bench · 192 samples",
    "An N-BK7 lens, a 60° N-SF11 prism and an absorbing emerald block. A holds the index at the d line. B follows each wavelength through the same surfaces. Watch the white slit open into two spectra.",
)
add(
    "metal_edges",
    "At grazing incidence",
    "Metal",
    "Steel · brass · copper · chrome",
    "Scan down the narrowest shaft and across the bored chamfer. B adds footprint filtering, angular conductor reflectance in the environment and a depth-gated rim. The motion test isolates filtering.",
)
add(
    "glass_pane_raster",
    "Beyond the glass",
    "Laminate",
    "Hardware raster · 32 mm frost",
    "Follow the brass lines behind the crimson rod. B offsets each colour separately and rejects individual samples in front of the exit. Toggle A and B to see the frosted gasket.",
)
add(
    "light_wrap_oracle",
    "Where light stops",
    "Oracle",
    "Six fields · linear HDR",
    "Read across each row. Uniform field and depth step, sloping plane and one-pixel blocker, sky pinhole and thin rod. A has zero wrap gain. B uses 0.25. The score below is measured before the display transform.",
)
rows = []
for name in ("scalar", "furnace", "images", "motion"):
    rows.extend(json.loads((out / (name + ".json")).read_text()))
rows.extend(
    [
        [
            "Crimson leakage",
            f"{leaks} pixels",
            f"Rod toggled at fixed depth, {len(x):,} changed pixels on the projected rod",
        ],
        [
            "Legacy and bypass",
            "0 mismatches",
            "Two archived v4 shots, both smoke modes against main, zero-gain graph against the original",
        ],
        [
            "Fused vs unfused",
            "≤ 1 code value",
            "Maximum absolute channel difference on smoke and both oracle plates",
        ],
    ]
)
note = "Apple M4 · Metal · shared GPU. Scores use uncompressed readbacks. The gallery embeds WebP previews at quality 95. Δ shows eight times the absolute per-channel change in the uncompressed display frames, clipped to white. The wrap effect adds light and does not conserve flux. The motion test measures filtering error, including any change in highlight energy."
template = (scenes / "gallery.html").read_text()
data = json.dumps({"plates": plates, "rows": rows, "note": note})
target = main / "optics_library/index.html"
target.parent.mkdir(exist_ok=True)
target.write_text(template.replace("GALLERY_DATA", data))
print(target, target.stat().st_size)
