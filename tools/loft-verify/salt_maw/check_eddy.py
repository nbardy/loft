# /// script
# requires-python = ">=3.11"
# dependencies = ["numpy"]
# ///
"""Verify a time sample of the actual Loft graph, including the new packed asset."""
from pathlib import Path
import argparse
import json
import numpy as np
from negative import SCENE, warm, buffer, expose

def rms(a):
    return float(np.sqrt(np.mean(np.square(a), dtype=np.float64)))

def check(port, live, t):
    def read(name, amount):
        a = np.frombuffer(buffer(port, name, t=t, live=live | dict(eddy=amount)), '<f4')
        assert np.isfinite(a).all(), name
        return a
    n = live['eddy']
    before = read("FineDust", 0)
    after = read("FineDust", n)
    faces = read("WakeFaces", n).reshape(128,160,160,4)
    grid = faces[..., :3]
    div = np.zeros(grid.shape[:3], np.float32)
    residual = []
    for axis in range(3):
        v = np.moveaxis(grid[...,axis], 2-axis, 0)
        assert np.max(np.abs(v[0])) < 1e-6
        div += np.roll(grid[...,axis], -1, axis=2-axis) - grid[...,axis]
        layers, h, w = v[::4].shape
        residual.append(rms(v[::4].reshape(layers,h//4,4,w//4,4).mean(axis=(2,4))))
    speed = rms(grid)
    total = before.sum(dtype=np.float64)
    assert total > 0 and speed > 0
    stats = dict(time=t, input=float(total), output=float(after.sum(dtype=np.float64)),
        relative_change=float(np.abs(after-before).sum(dtype=np.float64)/total),
        minimum=float(after.min()), relative_divergence=rms(div)/speed,
        relative_face_residual=max(residual)/speed)
    stats["drift"] = abs(stats["output"]/total-1)
    print(stats, flush=True)
    assert stats["drift"] < 1e-6 and stats["minimum"] >= 0
    assert max(stats["relative_divergence"],stats["relative_face_residual"]) < 1e-5
    assert stats["relative_change"] > .001
    return stats

if __name__=='__main__':
    cli=argparse.ArgumentParser(description=__doc__)
    cli.add_argument('folder',type=Path)
    folder=cli.parse_args().folder.resolve()
    folder.mkdir(exist_ok=True, parents=True)
    plan=json.loads(Path('scenes/salt_maw/afterwind.json').read_text())
    reports=[]
    with warm(folder,SCENE,plan["size"]) as port:
        for shot, i in [(plan["shots"][0],36),(plan["shots"][1],64)]:
            t=shot["start"]+(i+.5)/plan["fps"]
            reports.append(check(port,plan["live"] | shot["lens"],t))
            for state in [0, plan["live"]["eddy"]]:
                name=shot["name"]+("-still" if not state else "-advected")
                expose(port,folder,plan["live"] | dict(eddy=state),shot | dict(name=name),i,plan["size"],1,True)
    (folder/'conservation.json').write_text(json.dumps(reports,indent=2)+'\n')
