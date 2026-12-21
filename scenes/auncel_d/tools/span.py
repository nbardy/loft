"""span.py META START FPS: per frame, how many strings are slack (span < 0.97) and the least span;
and the largest frame-to-frame jump in one bead's span (the snap)."""
import json, sys, collections
meta, start, fps = sys.argv[1], float(sys.argv[2]), float(sys.argv[3])
v = json.load(open(meta))["verdicts"]
per = collections.defaultdict(dict)
for r in v:
    if r["check"].endswith("string_span"):
        per[r["frame"]][r["check"].split("]")[0]] = r["held"]
frames = sorted(per)
for f in frames:
    s = per[f]
    slack = sum(1 for x in s.values() if x < 0.97)
    print(f"t={start + f / fps:6.2f}  slack {slack:2d}/34  least span {min(s.values()):.3f}")
jump = max((abs(per[f][k] - per[f - 1][k]), start + f / fps, k) for f in frames[1:] for k in per[f])
print("largest one-frame change of span: %.3f at t=%.2f (%s)" % jump)
