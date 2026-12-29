# /// script
# requires-python = ">=3.11"
# dependencies = ["numpy"]
# ///
"""Detect a lost centre, a broken wrap or counting the Burley radial density per unit area."""
import argparse
import json
from pathlib import Path

import numpy as np
from negative import warm, buffer


def study(folder):
    folder.mkdir(exist_ok=True,parents=True)
    y, x = np.indices((160,192))
    distance = .2*np.hypot(y-80, np.minimum(x,192-x))
    radii = np.array([.5, 1., 1.5, 2., 3., 4., 6., 8., 12.])
    lengths = np.array([1.,.51,.27])
    results = {}
    with warm(folder, "tools/loft-verify/salt_maw/radial.loft", "192x160") as port:
        for switch, name in [(0, "gaussian"), (1, "four"), (0, "restored")]:
            def table(key):
                raw = buffer(port, key, live={"burley_profile": switch}, t=0)
                return np.frombuffer(raw, "<f4").reshape(-1,4).astype(float)

            arc = table("Radial")
            rgb = table("SheetBlur")[:, :3].reshape(160,192,3) * .04
            # For each sample, approximate the integral over a disc
            # with a 16x16 subgrid. Keep the r=0 cell in the integral.
            weights = np.zeros_like(distance)
            curve = []
            for i, d in enumerate(lengths):
                target = arc[:,i].cumsum()/arc[:,i].sum()
                actual = []
                for radius in radii*d:
                    edge = abs(distance-radius) <= .15
                    a, b = abs(y[edge]-80), np.minimum(x[edge],192-x[edge])
                    u = (np.arange(16)+.5)/16-.5
                    inside = ((a[:,None,None]+u[:,None])**2 + (b[:,None,None]+u)**2) <= (radius/.2)**2
                    weights[:] = distance <= radius
                    weights[edge] = inside.mean(axis=(1,2))
                    actual.append((weights*rgb[...,i]).sum())
                curve.append(np.array(actual)-np.interp(radii*d,arc[:,3]+1/512,target))
            results[name] = dict(max_cdf_error=np.max(np.abs(curve),axis=1).tolist(),
                                 total=rgb.sum(axis=(0,1)).tolist(),
                                 cloud_std=np.sqrt(((distance**2)[:,:,None]*rgb).sum(axis=(0,1))/2).tolist(),
                                 energy_at_centre=rgb[80,0].tolist(),
                                 seam_error=float(np.max(abs(rgb[:,1:96]-rgb[:,:96:-1]))),
                                 minimum=float(rgb.min()))
    print(json.dumps(results, indent=2))
    (folder/"radial.json").write_text(json.dumps(results,indent=2)+"\n")
    assert results["gaussian"] == results["restored"]
    for record in results.values():
        assert record["minimum"]>=-1.e-7 and record["seam_error"]<1.e-5
        assert np.max(np.abs(np.array(record["total"])-1))<2.e-5
    # With a 0.2 m step, the narrowest blue core occupies less than
    # one cell. The resolved red channel is the shape regression.
    assert results["gaussian"]["max_cdf_error"][0] > .29
    assert results["four"]["max_cdf_error"][0] < .025


if __name__ == "__main__":
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("folder",type=Path)
    study(p.parse_args().folder)
