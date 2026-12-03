#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.11"
# dependencies = ["pillow"]
# ///
"""Run the packed moment gate with the warmed binaries and one persistent Metal session."""
import json
import math
import os
from pathlib import Path
import socket
import struct
import subprocess
import sys
from tempfile import TemporaryDirectory
from urllib.error import HTTPError
from urllib.request import Request, urlopen

from PIL import Image

ROOT = Path(__file__).resolve().parents[2]
SCENE = "scenes/continuum_moment_verify/main.loft"
LOFT = "./target/lab/loft"
TOOLS = "./target/lab/loft-tools"


def check(ok, message):
    if not ok:
        raise AssertionError(message)


def near(name, actual, expected, tolerance):
    check(abs(actual - expected) < tolerance, f"{name}: {actual} vs {expected}, tolerance {tolerance}")


def half(x):
    return struct.unpack("<e", struct.pack("<e", x))[0]


def decode(path):
    with Image.open(path) as image:
        check(image.size == (64, 72), "unexpected readback dimensions")
        pixels = image.convert("L")
        words = []
        for y in range(72):
            row = [pixels.getpixel((x, y)) for x in range(64)]
            check(set(row) <= {0, 255} and row[:32] == row[32:], f"invalid bit readback at row {y}")
            words.append(sum((bit == 255) << i for i, bit in enumerate(row[:32])))
    check(words[-1] == 0x31415926, "wrong readback orientation or frame")
    return words, struct.unpack("<72f", struct.pack("<72I", *words))


def dot(a, b):
    return sum(x*y for x, y in zip(a, b, strict=True))


def unit(v):
    return tuple(x / math.sqrt(dot(v, v)) for x in v)


def projected_tilt():
    # Independent world-space reference for n=(2,-1,3), then change coordinates.
    n = unit((2, -1, 3))
    tangent = unit((-n[1], n[0], 0))
    bitangent = (-n[2]*tangent[1], n[2]*tangent[0], n[0]*tangent[1]-n[1]*tangent[0])
    s = (half(0.3), half(-0.2))
    xx, xy, yy = half(0.09), half(-0.06), half(0.04)
    expected = [0.0]*5
    for axis in range(3):
        w = n[axis]**4 / sum(k**4 for k in n)
        cols = [(math.copysign(1, n[axis])*v[(axis+1)%3], v[(axis+2)%3]) for v in (tangent, bitangent)]
        def moment(a, b):
            return xx*a[0]*b[0] + xy*(a[0]*b[1]+a[1]*b[0]) + yy*a[1]*b[1]
        a, b = cols
        for i, value in enumerate([dot(s,a),dot(s,b),moment(a,a),moment(a,b),moment(b,b)]):
            expected[i] += w*value
    return expected


def verify(words, f, frame):
    tilted = frame == 3
    generation = 1 + int(tilted)
    check(words[:4] == [generation, generation, 0, 1], f"deposit count or state: {words[:4]}")
    check(words[52:56] == [174762, 255 if frame == 2 else 0, 9, 0x3f800000 if tilted else 0],
          f"bank length, clean mip sentinels, recipe rev or live parameter: {words[52:56]}")
    check(words[62] == 37, "published seed")
    for i in (4, 5, 7):
        near("quadrant mean/cross term", f[i], 0, 1e-4)
    for i in (6, 8):
        near("quadrant diagonal", f[i], 0.18, 2e-3)
    near("quadrant fourth power", f[9]**4, 0.2**4+0.18, 3e-3)
    near("quadrant packed width", f[9], (half(0.0016)+0.5*half(0.36))**0.25, 1e-6)

    mu = (half(0.3), half(-0.2)) if tilted else (0.0, 0.0)
    def pair(a, b):
        return int.from_bytes(struct.pack("<ee", a, b), "little")
    x, y = (0.3, -0.2) if tilted else (0, 0)
    raw = [int.from_bytes(bytes([108,138,128,100]), "little"), pair(x,y),
           pair(-0.5,0.0016), pair(x*x,x*y), pair(y*y,0.25), pair(half(0.36)/2,0),
           pair(-2**-24,1+0.5/1024), pair(3*2**-25,1+1.5/1024)]
    check(words[63:71] == raw, f"packed ABI: {words[63:71]} vs {raw}")
    for i, expected in enumerate(mu):
        near("constant slope", f[13+i], expected, 1e-7)
    for actual in f[15:18]:
        near("constant covariance", actual, 0, 1e-4 if tilted else 1e-12)
    check(f[15] >= 0 and f[17] >= 0 and f[15]*f[17] >= f[16]**2, "non-PSD tilt covariance")
    near("constant width", f[18], 0.20, 5e-4 if tilted else 1e-5)
    near("packed tilt normal", dot(unit((-mu[0], -mu[1], 1)), f[19:22]), 1, 1e-6)
    if not tilted:
        check(all(value > 0.99999 for value in f[22:29]), f"flat projections: {f[22:29]}")

    near("periodic border, all levels", f[29], 0, 1e-6)
    near("fractional mip mean", f[30], 0.5*half(0.6), 1e-6)
    near("fractional mip second moment", f[31], 0.25*half(0.36), 1e-6)
    for i, expected in enumerate([0,0,0,120/255,0,0.375]):
        near("terminal pigment, phase, height, secondary coverage", f[32+i], expected, 1e-6)
    golden = (1+math.sqrt(5))/2
    for i, expected in enumerate([0.001*golden,0.001/golden,0.0535/0.18,0.0535]):
        near("gradient/cone axes", f[38+i], expected, 1e-6)
    for i, expected in enumerate(projected_tilt() if tilted else [0]*5):
        near("triplanar slope/tensor", f[42+i], expected, 1e-6)
    # Seed 37, plate 3, global lattice vertex (0,0). Reproduce its quarter turn.
    def hash32(h):
        h = ((h ^ (h >> 16))*0x7feb352d) & 0xffffffff
        h = ((h ^ (h >> 15))*0x846ca68b) & 0xffffffff
        return h ^ (h >> 16)
    h = hash32(hash32(hash32(37 ^ hash32(3))))
    u, v = mu
    xx, xy, yy = (half(0.09), half(-0.06), half(0.04)) if tilted else (0, 0, 0)
    for _ in range(hash32(h) & 3):
        u, v, xx, xy, yy = v, -u, yy, -xy, xx
    for i, expected in enumerate([u,v,xx,xy,yy]):
        near("rotated slope/tensor", f[47+i], expected, 1e-6)
    for i, expected in enumerate([0,0.5,0.5,(0.2**4+0.18)**0.25,1,(0.25*0.96+0.04/(4*0.5**4))/math.pi]):
        near("band/fold/RNM/GGX", f[56+i], expected, 1e-6)
    return dict(frame=frame, generation=words[1], dirty=words[2], deposits=words[0],
                clean_mip_mask=words[53], quadrant_mu=f[4:6], quadrant_cov=f[6:9],
                quadrant_r=f[9], quadrant_r4=f[9]**4, constant_mu=f[13:15],
                constant_cov=f[15:18], constant_r=f[18], constant_normal=f[19:22],
                projection_dots=f[22:29], max_wrap_error=f[29])


def run(tmp):
    env = dict(os.environ, WGPU_BACKEND="metal")
    for source in ["stdlib/materials/continuum.loft", SCENE]:
        subprocess.run([LOFT, "check", source], check=True, env=env)
    info = json.loads(subprocess.check_output([TOOLS, "inspect", SCENE, "--json"], env=env))
    layouts = {t["name"]: (t["capacity"], t["stride_bytes"]) for t in info["gpu_tables"]}
    check(layouts["ContinuumBank"] == (174762, 20) and layouts["ContinuumStatus"] == (1, 48), str(layouts))
    profile = tmp / "adapter.json"
    subprocess.run([LOFT, "profile", SCENE, "--size", "64x72", "--warmup", "0", "--frames", "1",
                    "--json", str(profile)], check=True, env=env, stdout=subprocess.DEVNULL)
    adapter = json.loads(profile.read_text())["adapter"]
    check("M4" in adapter and "Metal" in adapter, f"expected M4 Metal, got {adapter}")
    print(f"Adapter {adapter}. Bank {layouts['ContinuumBank']}, state {layouts['ContinuumStatus']}", flush=True)

    with socket.socket() as sock:
        sock.bind(("127.0.0.1", 0))
        port = sock.getsockname()[1]
    def post(route, data):
        request = Request(f"http://127.0.0.1:{port}/{route}", json.dumps(data).encode(),
                          {"Content-Type": "application/json"})
        try:
            with urlopen(request, timeout=60) as response:
                return json.load(response)
        except HTTPError as error:
            raise RuntimeError(error.read().decode()) from error

    with subprocess.Popen([TOOLS, "serve", SCENE, "--size", "64x72", "--port", str(port),
                           "--out-dir", str(tmp)], stdout=subprocess.PIPE, text=True, env=env) as server:
        try:
            check(json.loads(server.stdout.readline())["ready"], "serve did not start")
            for frame in (1, 2, 3):
                if frame == 2:
                    # Mark just the pigment word of one parent in each bank-1 mip.
                    # An unintended clean reduction destroys its marker. The live
                    # edit must remove all eight even if generation looks correct.
                    offset = 87381
                    for mip in range(1, 9):
                        offset += (256 >> (mip-1))**2
                        post("table", {"table": "ContinuumBank", "offset": offset*20,
                                       "words": [{"u32": 0xdeadbeef}]})
                path = tmp / f"frame{frame}.png"
                reply = post("render", {"out": str(path), "size": "64x72", "t": frame+1,
                                        "live": {"tilt": float(frame == 3)}})
                check(reply["status"] == "ok", str(reply))
                print(json.dumps(verify(*decode(path), frame)), flush=True)
            post("quit", {})
            server.wait(timeout=10)
        finally:
            if server.poll() is None:
                server.terminate()
    print("PASS")


if __name__ == "__main__":
    os.chdir(ROOT)
    if not os.environ.get("LOFT_GPU_HOLDER"):
        os.execvp("agent-build", ["agent-build", "--gpu", "--max-wait", "10", "--",
                                 sys.executable, str(Path(__file__).resolve())])
    with TemporaryDirectory(prefix="loft-continuum-") as directory:
        run(Path(directory))
