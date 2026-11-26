"""Fifth pass measurement driver (run inside ONE agent-build GPU slot).
  python3 perf5.py profile DIR OUTDIR scene...   moving-camera warm profiles with the new binary (DIR holds orbit copies)
  python3 perf5.py still SRC OUTDIR NAME scene [aov]   one lossless frame (clip --frames 1) into OUTDIR/NAME[.aov].png
  python3 perf5.py table OUTDIR scene...   print p50 / p95 / Vis for profiled scenes
"""
import json, statistics as st, subprocess, sys
from pathlib import Path

BIN = str(Path.home() / "git/_wt/boss-otter/_t/loft-new")


def profile(d, out, scenes):
    Path(out).mkdir(parents=True, exist_ok=True)
    for s in scenes:
        r = subprocess.run([BIN, "profile", f"{s}.loft", "--size", "960x720", "--frames", "120", "--json", str(Path(out).resolve() / f"{s}.json")], cwd=d, capture_output=True, text=True)
        print(s, "rc", r.returncode, (r.stdout + r.stderr).strip().splitlines()[-1:] , flush=True)


def still(src, out, name, scene, aov="beauty"):
    o = Path(out).resolve() / (name if aov == "beauty" else f"{name}.{aov}")
    o.mkdir(parents=True, exist_ok=True)
    r = subprocess.run([BIN, "clip", f"{scene}.loft", "--out", str(o), "--size", "960x720", "--frames", "1", "--fps", "1", "--start", "0", "--aov", aov,
                        "--max-build-ms", "60000", "--max-frame-ms", "2000"], cwd=src, capture_output=True, text=True)
    print(name, aov, "rc", r.returncode, (r.stdout + r.stderr).strip().splitlines()[-1:], flush=True)


def table(out, scenes):
    for s in scenes:
        d = json.load(open(Path(out) / f"{s}.json"))
        f = sorted(d["gpu_frame_ms"]); P = d["gpu_pass_ms"]
        names = d["passes"]
        vis = st.median(r[1] for r in P)
        print(f"{s:14s} p50 {st.median(f):6.1f} p95 {f[int(len(f) * 0.95) - 1]:6.1f} vis {vis:6.2f} ({100 * vis / st.median(f):4.1f}%) contended {d['contended']}")


if __name__ == "__main__":
    c = sys.argv[1]
    {"profile": lambda: profile(sys.argv[2], sys.argv[3], sys.argv[4:]), "still": lambda: still(*sys.argv[2:]), "table": lambda: table(sys.argv[2], sys.argv[3:])}[c]()
