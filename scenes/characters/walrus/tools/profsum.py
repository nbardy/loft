import json, sys, statistics
for name in sys.argv[1:]:
    d = json.load(open(f"/Users/nicholasbardy/git/loft/out/meta/boss/walrus/profile/{name}.json"))
    fr = sorted(d["gpu_frame_ms"]); n = len(fr)
    passes = d["passes"]
    cols = list(zip(*d["gpu_pass_ms"]))
    med = [statistics.median(c) for c in cols]
    print(f"{name}: frames {n} median {statistics.median(fr):.1f} ms p95 {fr[int(0.95*n)-1]:.1f} ms contended={d['contended']} adapter={d['adapter']}")
    print("   passes:", ", ".join(f"{p if isinstance(p,str) else p} {m:.2f}" for p, m in zip(passes, med)))
