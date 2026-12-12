"""Check the assembled parts as packed for drawing by loft build."""
import math
import os
from pathlib import Path
from struct import iter_unpack, unpack_from
import subprocess
import tempfile


def parts(path):
    # LOFTB001, section 2 holds length-prefixed initial tables. Each
    # drawable's packed rows are followed by its four-word kind descriptor.
    data = path.read_bytes()
    if data[:8] != b"LOFTB001" or unpack_from("<I", data, 112)[0] != 2:
        raise ValueError("expected LOFTB001 table section")
    offset = unpack_from("<Q", data, 120)[0] + 8
    for stride in (11, 21, 11):  # Board, Turned, Screw, incl. bounds + L
        size = unpack_from("<Q", data, offset)[0]
        offset += 8
        yield list(iter_unpack(f"<{stride}f", data[offset:offset + size]))
        offset += size + 8 + 16


def measure(path, diameter):
    (panel,), rings, screws = parts(path)
    rim, _, face, throat, base = rings[:5]
    eccentricity = max(math.dist(panel[:2], row[:2]) for row in rings)
    flange = face[3]
    opening = panel[3]
    gaps = []
    assert len(screws) == 14 and len(rings) == 23
    for i, (x, y, z, head, *_) in enumerate(screws[:6]):
        pitch = math.hypot(x-panel[0], y-panel[1])
        angle = math.tau * i / 6
        expected = (panel[0] + pitch*math.cos(angle), panel[1] + pitch*math.sin(angle))
        assert math.dist((x, y), expected) < 1e-7
        gaps.append((flange-pitch-head, pitch-head-base[3], rim[3]-pitch-head))
        assert abs(z-0.35*head-(face[2]+face[4])) < 1e-7
    flat, inner, outer = map(min, zip(*gaps))
    assert min(flat, inner) > 0
    assert eccentricity < 1e-7 and abs(opening-throat[7]) < 1e-7
    assert abs(rim[3] - 1.49 * diameter / 2000) < 1e-7
    assert all(math.dist(prev[7:9], nxt[3:5]) < 1e-7
               for prev, nxt in zip(rings[4:], rings[5:]))
    print(diameter, *(f"{d*1000:.3f}" for d in (opening, eccentricity, flat, inner, outer)))


if __name__ == "__main__":
    scene = Path(__file__).with_name("main.loft")
    with tempfile.TemporaryDirectory() as tmp:
        bundle = Path(tmp) / "study.loftb"
        print("diameter opening_radius offset flat_gap inner_gap edge_gap (mm)")
        for diameter in (72, 90, 108):
            subprocess.run([os.environ.get("LOFT", "target/lab/loft"), "build",
                            scene, "--set", f"diameter={diameter}", "-o", bundle],
                           stdout=subprocess.DEVNULL, check=True)
            measure(bundle, diameter)
