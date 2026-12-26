"""Finite-strain local/global PD and contact-barrier projected Newton, in mm.

Both solvers minimize the same active material + pin functional as the directional
predictor. PD uses lagged strain weights to reproduce the log-J stress. The
global matrix thus changes each step. This is a nonlinear PD variant. Newton
projects the exact *material* Hessian to the PSD cone, retaining Gauss-Newton
curvature for patch volumes and scalar gap barriers. Obstacles are rigid.
The caller owns contact queries and contact path bounds on its frozen samples.

The two-step hybrid calls the same Newton step with the sampled barrier before
directional projection. All entry points leave their inputs untouched.
"""
from dataclasses import dataclass
from time import perf_counter

import numpy as np
from scipy import sparse as sp

PATCH = SEAM = CONTACT = 1000.
DHAT = .08
ARMIJO = 1e-4


def _cofactor(rows):
    a, b, c = rows.transpose(1, 0, 2)
    return np.stack((np.cross(b, c), np.cross(c, a), np.cross(a, b)), axis=1)


def _strain(p, x):
    edges = x[p.b.t[:, 1:]] - x[p.b.t[:, :1]]
    cof = _cofactor(edges)
    j = np.einsum('ei,ei->e', edges[:, 0], cof[:, 0]) / p.ref6
    grad = np.concatenate((-cof.sum(1, keepdims=True), cof), axis=1)
    return j, grad / p.ref6[:, None, None]


def _assemble(p, loads):
    return np.stack([np.bincount(p.b.t.ravel(), y.ravel(), minlength=len(p.w))
                     for y in loads.transpose(2, 0, 1)], axis=1)


def _material(p, x, j, grad_j):
    if np.min(j) <= 0:
        raise ValueError("log-J energy requires positive determinants")
    kx = p.K @ x
    delta = x - p.pin
    pull = p.w[:, None] * delta
    phi = -np.log(j) + 2.5 * (j - 1.)**2 - 1.5
    value = p.v @ phi + .5 * (np.sum(kx * x) + np.sum(pull * delta))
    dphi = p.v * (5. * (j - 1.) - 1. / j)
    return float(value), kx + pull + _assemble(p, dphi[:, None, None] * grad_j)


def energy(p, x):
    """Return active elastic energy including the tether and its full gradient."""
    return _material(p, x, *_strain(p, x))


def _orientation_limit(p, x, dx, j, grad_j):
    """Bound the entire determinant cubic on [0, alpha] above 1% of its start.

    Endpoint checks alone can step through two roots. Also test the unique
    interior local minimum, using the stable quadratic formula for J'(t).
    """
    a = np.einsum('eni,eni->e', grad_j, dx[p.b.t])
    de = dx[p.b.t[:, 1:]] - dx[p.b.t[:, :1]]
    cof = _cofactor(de)
    c = np.einsum('ei,ei->e', cof[:, 0], de[:, 0]) / p.ref6
    # Expanding from the displacement end gives the mixed t² coefficient.
    e = x[p.b.t[:, 1:]] - x[p.b.t[:, :1]]
    b = np.einsum('eni,eni->e', cof, e) / p.ref6
    disc = b*b - 3*c*a
    s = np.sqrt(np.maximum(0., disc))
    numer = np.where(b >= 0., -a, s-b)
    denom = np.where(b >= 0., b+s, 3*c)
    m = np.divide(numer, denom, out=np.zeros_like(a), where=denom != 0.)
    m = np.where((disc > 0.) & (m > 0.) & (m < 1.), m, 0.)
    base = .99*j
    low = base + m*(a + m*(b + m*c)) <= 0.
    bad = low | (base + a + b + c <= 0.)
    if not bad.any():
        return 1.
    hi = float(m[low].min(initial=1.))
    lo = 0.
    base, a, b, c = (v[bad] for v in (base, a, b, c))
    # No failing cell can recover before the earliest failing local minimum.
    for _ in range(40):
        t = .5 * (lo + hi)
        if (base + t*(a + t*(b + t*c)) <= 0.).any():
            hi = t
        else:
            lo = t
    return lo


def _sqrt_gradients(p):
    eig, q = np.linalg.eigh(p.M)
    if eig.min() <= 0 or np.max(abs(np.prod(eig, axis=1) - 1.)) > 1e-8:
        raise ValueError("expected an SPD, isochoric active tensor per tet")
    return p.g @ ((q * np.sqrt(eig)[:, None, :]) @ q.transpose(0, 2, 1))


def _assemble_matrix(ids, values, n):
    rows = np.repeat(ids, ids.shape[1], axis=1).ravel()
    cols = np.tile(ids, (1, ids.shape[1])).ravel()
    return sp.coo_matrix((values.ravel(), (rows, cols)), shape=(n, n)).tocsc()


def _pd(p, h, state):
    """Local weighted SO(3) and tangent isochoric projections, global springs."""
    x = state.x
    A = (x[p.b.t[:, 1:]] - x[p.b.t[:, :1]]).transpose(0, 2, 1) @ h[:, 1:]
    u, s, vt = np.linalg.svd(A)
    R = u @ vt
    W = (vt.transpose(0, 2, 1) * (1. + 1./s)[:, None, :]) @ vt
    G = _cofactor(A)
    gg = np.einsum('eij,eij->e', G, G)
    target = A - ((state.j - 1.) / gg)[:, None, None] * G
    k = (5. * gg)[:, None, None]
    # The lagged metric makes (A-R)W = A - A^{-T}. The distance to
    # the projected tangent plane restores the remaining 5(J-1) cof(A).
    stress = (A - R) @ W + k * (A - target)
    local = p.v[:, None, None] * (h @ stress.transpose(0, 2, 1))
    force = _assemble(p, local) + p.w[:, None] * (x - p.pin)
    error = np.linalg.norm(force-state.elastic_grad) / max(1., np.linalg.norm(state.elastic_grad))
    if error > 1e-7:
        raise ArithmeticError(f"PD and direct material forces disagree by {error}")
    block = p.v[:, None, None] * ((h @ W + k*h) @ h.transpose(0, 2, 1))
    return _assemble_matrix(p.b.t, block, len(x)), force, float(error)


def _newton(p, h, state, dofs):
    """Project the actual material Hessian using its 3 + 2 + 2 + 2 SVD blocks."""
    x, j = state.x, state.j
    A = (x[p.b.t[:, 1:]] - x[p.b.t[:, :1]]).transpose(0, 2, 1) @ h[:, 1:]
    u, s, vt = np.linalg.svd(A)
    # Each row B_ij maps the twelve DOFs to (U^T dA V)_ij.
    B = np.einsum('eri,ebj->eijbr', u, h @ vt.transpose(0, 2, 1)).reshape(-1, 3, 3, 12)
    i, k, l = np.arange(3), np.array([1, 2, 0]), np.array([2, 0, 1])
    q = s[:, k] * s[:, l]
    r = (5.*(j-1.) - 1./j)[:, None] * s[:, l]
    H = np.eye(3) + (5. + 1./j**2)[:, None, None] * q[:, :, None] * q[:, None, :]
    H[:, i, k] += r
    H[:, k, i] += r
    val, vec = np.linalg.eigh(H)
    diagonal = vec.transpose(0, 2, 1) @ B[:, i, i]
    symmetric = (B[:, i, k] + B[:, k, i]) / np.sqrt(2.)
    skew = (B[:, i, k] - B[:, k, i]) / np.sqrt(2.)
    modes = np.concatenate((diagonal, symmetric, skew), axis=1)
    lam = np.maximum(0., np.concatenate((val, 1.-r, 1.+r), axis=1))
    local = modes.transpose(0, 2, 1) @ ((p.v[:, None]*lam)[:, :, None] * modes)
    return _assemble_matrix(dofs, local, x.size)


@dataclass
class _State:
    x: np.ndarray
    j: np.ndarray
    grad_j: np.ndarray
    elastic: float
    elastic_grad: np.ndarray
    volume: np.ndarray
    seam: np.ndarray
    gap: np.ndarray
    normals: np.ndarray
    H: sp.csr_matrix
    merit: float
    dg: np.ndarray
    ddg: np.ndarray


def _evaluate(p, x, strict):
    j, grad_j = _strain(p, x)
    if j.min() <= 0.:
        return None
    elastic, grad = _material(p, x, j, grad_j)
    volume = np.bincount(p.b.patch, p.v*j) - p.vol
    if p.b.S.shape[0]:
        z = p.surface(x)[p.b.pairs]
        seam = z[:, 0] - z[:, 1] - p.physical
    else:
        seam = np.empty((0, 3))
    g, n, H = p.rows(x, DHAT if strict else 0.)
    if strict:
        if np.any(g <= 0.):
            return None
        d = g - DHAT
        log = np.log(g / DHAT)
        contact = -CONTACT * (d*d @ log)
        dg = -CONTACT * (2.*d*log + d*d/g)
        ddg = -CONTACT * (2.*log + 4.*d/g - (d/g)**2)
    else:
        contact = .5 * CONTACT * (g @ g)
        dg, ddg = CONTACT*g, np.full_like(g, CONTACT)
    merit = elastic + .5*PATCH*(volume @ (volume/p.vol)) + .5*SEAM*np.sum(seam*seam) + contact
    return _State(x, j, grad_j, elastic, grad, volume, seam, g, n, H,
                  float(merit), dg, ddg)


def _constraints(p, state, dofs):
    # Patch Gauss-Newton rows are low rank but densify the nodal graph.
    # Keep them out of the sparse factor and solve their Schur system below.
    scale = np.sqrt(PATCH / p.vol)
    ids = p.b.patch.astype(np.intp)[:, None]*state.x.size + dofs
    coeff = (p.v*scale[p.b.patch])[:, None, None] * state.grad_j
    C = np.bincount(ids.ravel(), coeff.ravel(), minlength=len(scale)*state.x.size)
    C = C.reshape(len(scale), -1)
    grad = ((state.volume*scale) @ C).reshape(state.x.shape)
    grad += SEAM * (p.b.S.T @ state.seam)
    grad += state.H.T @ (state.dg[:, None] * state.normals)
    return C, grad


def _solve(H, grad, C, free, scalar):
    rhs = np.vstack((-grad.ravel(), C)).T.reshape(len(free), 3, -1)[free]
    idx = free if scalar else np.repeat(free, 3)
    A = H.tocsc()[idx][:, idx].tocsc()
    lu = sp.linalg.splu(A, permc_spec="MMD_AT_PLUS_A", diag_pivot_thresh=0.,
                        options={"SymmetricMode": True})
    z = lu.solve(rhs.reshape(A.shape[0], -1)).reshape(-1, len(C)+1)
    D = C[:, np.repeat(free, 3)] @ z
    coeff = np.linalg.solve(np.eye(len(C)) + D[:, 1:], D[:, 0])
    dx = np.zeros_like(grad)
    dx[free] = (z[:, 0] - z[:, 1:] @ coeff).reshape(-1, 3)
    return dx


def _run(p, x, local_global, strict, limit):
    start = perf_counter()
    state = _evaluate(p, x.copy(), strict)
    if state is None:
        raise ValueError("barrier needs strict feasible input" if strict else "nonpositive input J")
    h = _sqrt_gradients(p)
    dofs = (3*p.b.t.astype(np.intp)[:, :, None] + np.arange(3)).reshape(-1, 12)
    fixed = sp.diags(p.w) + SEAM * (p.b.S.T @ p.b.S)
    if not local_global:
        fixed = sp.kron(fixed, sp.eye(3), format="csc")
    trace = []
    reason = "iteration_budget"
    info = dict(initial_merit=state.merit, initial_elastic=state.elastic, budget=limit,
                contact="log_barrier" if strict else "squared_hinge",
                contact_weight=CONTACT, dhat_mm=DHAT if strict else 0.,
                patch_weight=PATCH, seam_weight=SEAM, trace=trace)
    for _ in range(limit):
        C, constraint_grad = _constraints(p, state, dofs)
        grad = state.elastic_grad + constraint_grad
        force = float(np.linalg.norm(grad[p.free]))
        if force < 1e-4:
            reason = "merit_gradient"
            break
        if local_global:
            material, load, err = _pd(p, h, state)
            info["pd_force_relative_error"] = max(info.get("pd_force_relative_error", 0.), err)
            model = material + fixed + CONTACT * (state.H.T @ state.H)
            load = load + constraint_grad
        else:
            model = _newton(p, h, state, dofs) + fixed
            if len(state.gap):
                # B maps node increments to scalar signed-distance increments.
                B = sp.hstack([state.H.multiply(c[:, None]) for c in state.normals.T],
                              format="csr")[:, np.arange(x.size).reshape(3, -1).T.ravel()]
                model += B.T @ B.multiply(state.ddg[:, None])
            load = grad
        dx = _solve(model, load, C, p.free, local_global)
        slope = float(np.sum(grad*dx))
        if not np.isfinite(slope) or slope >= 0.:
            reason = "non_descent_direction"
            break
        jcap = _orientation_limit(p, state.x, dx, state.j, state.grad_j)
        ccap = float(p.contact_cap(state.x, dx)) if strict else 1.
        if not 0. <= ccap <= 1.:
            raise ArithmeticError("invalid contact step bound")
        alpha = min(jcap, ccap)
        for backtracks in range(20):
            if alpha <= 1.e-14:
                break
            trial = _evaluate(p, state.x + alpha*dx, strict)
            if trial is not None and trial.merit <= state.merit + ARMIJO*alpha*slope:
                trace.append(dict(merit=trial.merit, elastic=trial.elastic, alpha=alpha,
                                  orientation_cap=jcap, contact_cap=ccap, backtracks=backtracks,
                                  active_gaps=len(trial.gap), min_J=float(trial.j.min()),
                                  prior_merit_gradient=force, wall_s=perf_counter()-start))
                state = trial
                break
            alpha *= .5
        else:
            reason = "line_search_exhausted"
            break
        if alpha <= 1.e-14:
            reason = "fraction_too_small"
            break
    _, residual = _constraints(p, state, dofs)
    residual += state.elastic_grad
    info.update(stop=reason, iterations=len(trace), final_merit=state.merit,
                merit_gradient=float(np.linalg.norm(residual[p.free])),
                wall_s=perf_counter()-start)
    assert np.array_equal(state.x[~p.free], x[~p.free])
    return state.x, info


def pd(p, x):
    return _run(p, x, local_global=True, strict=False, limit=20)


def barrier(p, x):
    return _run(p, x, local_global=False, strict=True, limit=10)


def hybrid(p, x):
    return _run(p, x, local_global=False, strict=True, limit=2)
