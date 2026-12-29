"""Call report, checks = check_film.measure(port, live) for the coated moving bed.

Opening frames 18, 23 and 28 use one SkinTrace and Compression history,
plus each exposure's integer Brush and FilmState. Check all sleeve vertices
from ring 380 through the return at 416, including both copies of the seam.
"""
import numpy as np
from crossing import read


def _smooth(x):
    x = x.clip(0, 1)
    return x*x*(3-2*x)


def _history(skin, top, k):
    # Sample 14 completed intervals and the other endpoint of the shutter.
    ticks = np.arange(k-13, k+2)
    knots = skin[:, 95:]
    x, y, z = np.moveaxis(.5*(knots[ticks//2] + knots[(ticks+1)//2]), -1, 0)
    u, v = (x+27)/.72+31.5, z/.72+23.5
    inside = (u >= 0) & (u < 63) & (v >= 0) & (v < 47)
    i, j = u.astype(int).clip(0, 62), v.astype(int).clip(0, 46)
    height = sum(top[ticks[:, None, None], j+b, i+a] *
                 (1-abs(u-i-a)) * (1-abs(v-j-b)) for a, b in np.ndindex(2, 2))
    wet = inside * _smooth((height-y+.36)/.72)
    now = .5*(wet[-2] + wet[-1])
    # Evaluate the full survival envelope independently of the early exit.
    drop = .5*9.81*((k+.5-ticks[:-1])/24)**2
    kept = wet[:-1] * np.maximum(0., 1-drop/1.44)[:, None, None]**2
    return np.maximum(now, kept.max(axis=0)), now


def measure(port, live):
    strength = live.get("dust_coat", 1.776)
    trace = read(port, "SkinTrace", live=live, t=2.4375).reshape(313, 109, 80, 4)
    skin = trace[:31, ..., :3].astype(float)
    del trace
    top = read(port, "Compression").reshape(145, 48, 64, 4)[..., 2].astype(float)
    # Independently derive the interpolation matrices from the mesh knots.
    ring = np.arange(380, 417)[:, None]
    v = np.interp(ring, [380, 400, 416], [95, 100, 108])
    axial = np.maximum(0., 1-abs(v-np.arange(95, 109)))
    gap = abs(np.arange(241, dtype="f4")[:, None]/3-np.arange(80))
    angular = np.maximum(0., 1-np.minimum(gap, 80-gap))
    coat = .132 * _smooth((ring-380)/18) * _smooth((416-ring)/6)
    samples = carried = 0
    load_error = opacity_error = 0.
    for frame in (18, 23, 28):
        k = frame+30
        actual = read(port, "FilmState", live=live, t=(k+.5)/24).reshape(-1, 4)
        sleeve = actual[380*241:417*241].reshape(37, 241, 4).astype(float)
        alpha, wet, dry, attached = np.moveaxis(sleeve, -1, 0)
        brush = read(port, "Brush", "<u4").reshape(109, 80, 2)[95:]
        # Divide by each pose's area before interpolating the parcel dose.
        p = skin[k//2:k//2+2]
        row = np.arange(95, 109)
        along = p[:, (row+1).clip(max=108)] - p[:, row-1]
        across = np.roll(p, -1, axis=2) - np.roll(p, 1, axis=2)
        area = .25*np.linalg.norm(np.cross(along, across[:, 95:]), axis=-1)
        fraction = (k%2+.5)/2
        inv = np.average(1/area.clip(min=.14), axis=0, weights=[1-fraction, fraction])
        held, now = _history(skin, top, k)
        mass, trace = np.moveaxis(brush, -1, 0)*inv/65536
        mass, trace, held, now = axial @ np.stack((mass, trace, held, now)) @ angular.T
        residue = np.maximum(trace, coat*held)
        carried += int(np.count_nonzero(residue > np.maximum(trace, coat*now)+.01))
        samples += mass.size
        load_error = max(load_error, abs(attached-mass).max(), abs(wet-.19*mass).max(),
                         abs(dry-.81*mass-residue).max())
        opacity_error = max(opacity_error, abs(alpha+strength*np.expm1(-9.43*(wet+dry))).max())
    return (dict(film_samples=samples, film_history_samples=carried,
                 film_load_error=float(load_error), film_opacity_error=float(opacity_error)),
            {"sleeve retains local contact": bool(carried > 0 and load_error < 2e-5),
             "sleeve opacity follows load": bool(opacity_error < 3e-6)})
