# /// script
# requires-python = ">=3.11"
# dependencies = ["numpy"]
# ///
"""3D pressure correction test. Input: Lan et al.'s public four-level checkpoint.

Independent CPU numerical fixture, not the upstream CUDA solver. See
scenes/salt_maw/SAND_TRANSPORT.md for provenance, limits and invocation.
"""
import argparse
import hashlib
from pathlib import Path
from zipfile import ZipFile

import numpy as np

DIGEST = "ae971e46c5f8954a00df0bff212499de17d18173cf8c408ea5726bfe25459a96"
PREFIX = "checkpt_mixedBCs_M11_ritz1600_rhs800_l4_trilinear_62/data/"


def weights(path):
    # Fixed, digest-pinned float storage order. Never deserialize Python objects.
    if hashlib.sha256(path.read_bytes()).hexdigest() != DIGEST:
        raise ValueError("Expected M11 l4 trilinear 62 checkpoint")
    with ZipFile(path) as z:
        return [np.frombuffer(z.read(PREFIX+str(i)), "<f4").astype(float) for i in range(34)]


def pool(x):
    n = len(x)//2
    return x.reshape(n, 2, n, 2, n, 2).mean(axis=(1, 3, 5))


def up(x, linear):
    # Half pixel trilinear prolongation uses constant extension at both ends.
    for axis in range(3):
        x = x.repeat(2, axis)
        if linear:
            j = np.arange(x.shape[axis])
            x = .75*x + .25*np.take(x, j+2*(j%2)-1, axis, mode="clip")
    return x


def windows(x):
    return np.lib.stride_tricks.sliding_window_view(np.pad(x, 1), (3, 3, 3))


def learned(flags, params):
    # Local 27-point stencil coefficients depend only on boundary flags.
    # Materialize them once per geometry for this small reference grid.
    levels = []
    img = np.stack((flags == 3, flags == 2, flags > 1)).astype(float)
    for level in range(5):
        shape = img.shape[1:]
        patches = np.stack([windows(x) for x in img], 3).reshape(-1, 81)

        def stencil(k):
            kernel = patches @ params[2*k].reshape(27, 81).T + params[2*k+1]
            kernel = kernel.reshape(*shape, 3, 3, 3)
            return lambda r: np.einsum('ijkabc,ijkabc->ijk', kernel, windows(r))

        if level == 4:
            bottom = stencil(8)
            break
        mean = patches.mean(axis=0)
        c, d = [float(mean @ params[2*k]+params[2*k+1][0]) for k in (9+level, 13+level)]
        levels.append((stencil(level), stencil(level+4), c, d))
        img = np.stack([pool(x) for x in img])

    def propose(r):
        skip = []
        for pre, _, _, _ in levels:
            skip.append(pre(r))
            r = pool(skip[-1])
        y = bottom(r)
        for _, post, c, d in reversed(levels):
            y = c*skip.pop() + d*post(up(y, True))
        return np.where(flags == 2, y, 0.)
    return propose


def domain(height, fractional, entry):
    # Unit spacing, pressure scaled by dt/rho. 1 wall, 2 unknown, 3 open.
    x, y, z = np.indices((32,)*3, dtype=float) - 15.5
    if entry:
        # Independent descent challenge. Opposite bank, off-center tapered
        # impinging body and a different normal-velocity distribution.
        bed = y + 6 - .4*x
        head = np.sqrt((x-5+.55*(y-height))**2 + (.75*(y-height))**2 + (z+2)**2) - 6
        speed_xyz = (19.55, -15.9, 0.)
    else:
        bed = y + 6 + .32*x
        head = np.sqrt((x+3)**2 + (y-height)**2 + z*z) - 7.68
        speed_xyz = (19.55, 15.9, 0.)
    wall = np.minimum(bed, head) <= 0
    flags = np.where(wall, 1, np.where(np.maximum.reduce([abs(x), abs(z), y]) == 15.5, 3, 2))
    fluid = flags == 2
    rhs, outlet = np.zeros_like(x), np.zeros_like(x)
    edges = []
    for axis, speed in enumerate(speed_xyz):
        center = np.minimum(bed, head)
        aperture = np.clip(.5*(center+np.roll(center, -1, axis)), .05, 1.) if fractional else 1.
        # A shared face weight makes the stiffness symmetric. The shell of
        # boundary cells prevents periodic coupling through np.roll.
        edges.append(aperture*fluid*np.roll(fluid, -1, axis))
        for side in (-1, 1):
            outlet += fluid*np.roll(flags == 3, -side, axis)
            rhs -= side*speed*fluid*np.roll((head <= 0) & (bed > 0), -side, axis)
    return flags, rhs, edges, outlet


def diagonal(edges, outlet):
    diag = outlet.copy()
    for axis, e in enumerate(edges):
        diag += e + np.roll(e, 1, axis)

    return diag


def multigrid(edges, outlet):
    diag = diagonal(edges, outlet)

    def apply(x):
        y = diag*x
        for axis, e in enumerate(edges):
            y -= e*np.roll(x, -1, axis) + np.roll(e*x, 1, axis)
        return y

    if len(diag) == 4:
        mat = np.stack([apply(x.reshape(diag.shape)).ravel() for x in np.eye(diag.size)])
        inv = np.linalg.pinv(mat, hermitian=True)
        return apply, lambda r: (inv @ r.ravel()).reshape(diag.shape)

    # Galerkin aggregation. Only odd-index faces connect different blocks.
    coarse = []
    for axis, e in enumerate(edges):
        cut = e.copy()
        np.swapaxes(cut, 0, axis)[::2] = 0.
        coarse.append(8*pool(cut))
    _, cycle = multigrid(coarse, 8*pool(outlet))
    relax = (2/3)/np.where(diag > 0, diag, 1.)

    def correct(r):
        x = relax*r
        x += relax*(r-apply(x))
        x += up(cycle(8*pool(r-apply(x))), False)
        for _ in range(2):
            x += relax*(r-apply(x))
        return x
    return apply, correct


def dot(a, b):
    return np.sum(a*b)


def smoothed(apply, diag, model):
    # The network never sees the partial face weights. Damp the short
    # wavelengths with the true operator, and scale its proposed correction
    # by exact line search on this grid before smoothing again.
    relax = (2/3)/np.where(diag > 0, diag, 1.)

    def correct(r):
        d = relax*r
        d += relax*(r-apply(d))
        rem = r-apply(d)
        z = model(rem)
        curvature = dot(z, apply(z))
        if curvature > 0 and np.isfinite(curvature):
            d += z*(dot(z, rem)/curvature)
        for _ in range(2):
            d += relax*(r-apply(d))
        return d
    return correct


def solve(apply, rhs, guess, classical, proposal=None, tol=1e-5):
    # Orthogonalize against earlier search directions. Learned operators need
    # not be symmetric positive definite, so ordinary PCG is inappropriate.
    p = guess.copy()
    history = []
    learned_steps = mg_steps = 0
    for _ in range(101):
        r = rhs-apply(p)
        residual = np.linalg.norm(r.ravel())/np.linalg.norm(rhs.ravel())
        if residual <= tol:
            return p, learned_steps, mg_steps, residual
        if len(history) == 32:
            history.clear()
        if learned_steps >= 32:
            proposal = None
        for method in ([proposal, classical] if proposal is not None else [classical]):
            d = method(r)
            for u, au in history:
                d -= dot(d, au)*u
            ad = apply(d)
            curvature, slope = dot(d, ad), dot(d, r)
            if not (np.isfinite(curvature) and curvature > 0 and np.isfinite(slope)):
                continue
            # Reject directions with negligible predicted energy decrease.
            if slope*slope/curvature <= 1e-10*dot(r, r):
                continue
            p += d*(slope/curvature)
            history.append((d/np.sqrt(curvature), ad/np.sqrt(curvature)))
            if method is classical:
                mg_steps += 1
                proposal = None
            else:
                learned_steps += 1
            break
        else:
            raise ArithmeticError("No descent direction")
    raise ArithmeticError("Pressure solve failed to converge")


def main(checkpoint):
    params = weights(checkpoint)
    for entry, fractional in ((False, False), (False, True), (True, True)):
        start = 3. if entry else -4.
        _, b, e, o = domain(start, fractional, entry)
        op, mg = multigrid(e, o)
        last = solve(op, b, np.zeros_like(b), mg, tol=1e-9)[0]
        for dh in ((-2.,) if entry else (.5, 5.5)):
            flags, b, e, o = domain(start+dh, fractional, entry)
            op, mg = multigrid(e, o)
            # Verify the independently assembled edge energy before using
            # the fine operator as the reference for the projected velocity.
            x = np.sin(np.arange(b.size)).reshape(b.shape)*(flags == 2)
            energy = dot(o, x*x) + sum(dot(w, (x-np.roll(x, -1, i))**2)
                                       for i, w in enumerate(e))
            np.testing.assert_allclose(dot(x, op(x)), energy, rtol=1e-12)
            net = learned(flags, params)
            initial = last*(flags == 2)
            ref = solve(op, b, initial, mg, tol=1e-10)[0]
            print(f"fractional={fractional} rise={dh:g} cells, unknowns={np.sum(flags==2)}")
            hybrid = smoothed(op, diagonal(e, o), net)
            for label, model in (("MG", None), ("ML", net), ("hybrid", hybrid)):
                p, nn, cycles, residual = solve(op, b, initial, mg, model)
                error = np.sqrt(dot(p-ref, op(p-ref))/dot(ref, op(ref)))
                print(f"  {label} learned={nn} cycles={cycles} residual={residual:.3g} "
                      f"relative gradient error={error:.3g}")
                if error > 1e-4:
                    raise ArithmeticError("Projected correction inaccurate")


if __name__ == "__main__":
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("checkpoint", type=Path)
    main(cli.parse_args().checkpoint)
