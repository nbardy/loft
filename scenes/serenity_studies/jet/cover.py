# How much of the frame a lingering trail covers. Input: jobs {name, t, image,
# bare} from study.cjs. A pixel is "visible" where the trail adds at least
# 3/255 to any channel over the frame without it, "strong" at 12/255.
import json, sys
import numpy as np
from PIL import Image

jobs = json.load(open(sys.argv[1]))
load = lambda p: np.asarray(Image.open(p).convert("RGB"), dtype=np.int16)
times = sorted({j["t"] for j in jobs})
by = {}
for j in jobs:
    d = (load(j["image"]) - load(j["bare"])).max(axis=2)
    by.setdefault(j["name"], {})[j["t"]] = {"visible": float((d >= 3).mean()), "strong": float((d >= 12).mean()),
                                            "mean": float(np.clip(d, 0, None).mean())}
out = {"times": times, "byName": {n: [r[t] for t in times] for n, r in by.items()},
       "method": "Share of the 1200x520 frame where the trail adds at least 3/255 (visible) and 12/255 (strong) to "
                 "any channel, against the same frame with no jet. The film's own fade to black runs 16.8-18 s."}
json.dump(out, open(sys.argv[2], "w"), indent=1)
for n, r in out["byName"].items():
    print(n.ljust(14), "  ".join(f"{t:.1f}:{100*x['visible']:.0f}/{100*x['strong']:.0f}%" for t, x in zip(times, r)))
