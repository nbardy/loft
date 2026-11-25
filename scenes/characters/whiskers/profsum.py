"""Summarise loft profile JSON files: median and p95 of gpu_frame_ms, contention flag, per-pass medians."""
import json, sys, statistics as st
for f in sys.argv[1:]:
    d = json.load(open(f))
    v = sorted(d['gpu_frame_ms'])
    p95 = v[int(0.95 * (len(v) - 1))]
    passes = d['passes']
    try:
        cols = list(zip(*d['gpu_pass_ms']))
        pm = {(passes[i] if isinstance(passes[i], str) else str(passes[i].get('name', i))): round(st.median(c), 2) for i, c in enumerate(cols)}
    except Exception as e:
        pm = {'?': str(e)}
    print(f"{f.split('/')[-1]:22s} median {st.median(v):7.2f} ms  p95 {p95:7.2f} ms  frames {len(v)}  contended={d['contended']}  control p50 {d['control_p50_ms']:.2f}  passes {pm}")
