"""F64 moving-contact test. Run with the command in REPORT.md. No GPU or network."""
from dataclasses import dataclass, asdict
from pathlib import Path
import hashlib
import json
import math
import platform
import sys

sys.dont_write_bytecode = True
import numpy as np
import scipy
from scipy.integrate import solve_ivp
from scipy.sparse import csr_matrix
from scipy.special import expit
from optics import lab, de00, selfcheck

HERE = Path(__file__).resolve().parent
TABLE = HERE.parents[1] / 'astra_frontier_sprint/lane_c_wrinkle_optics/tables'
N = 4096
FPS = 60
PI = math.pi
VISC = .004  # Pa s
HB = .020    # blood fraction in a 1 mm equivalent tissue layer
TOL = 1e-10


def chamber():
    """Shoot for a periodic orbit by superposition of two numerical initial values."""
    a, b = .25, .35
    xs = np.sort(np.r_[np.geomspace(.03, 30., 25), .2 * PI])
    analytic = -PI*a*b/(1+xs*xs)
    runs = []
    for x in xs:
        def rhs(t, y):
            dv = (1 - a*math.cos(t) - y[:2])/x
            w = .5 + b*math.sin(t)
            return np.r_[dv, -w*dv, -(1-w)*dv]
        y = solve_ivp(rhs, (0., 2*PI), [0., 1., 0., 0., 0., 0.],
                      method='DOP853', rtol=2e-13, atol=2e-15).y[:, -1]
        v0 = y[0]/(1+y[0]-y[1])
        runs.append(y[2::2]*(1-v0)+y[3::2]*v0)
    q, rev = np.array(runs).T
    # Independent pilot. At equal pressure each incoming stream uses its own
    # reservoir saturation. Outflow carries the chamber's instantaneous s.
    def pilot(t, y):
        v, h1, h2 = y
        dv = (1 - a*math.cos(2*PI*t) - v)/.1
        w = .5 + b*math.sin(2*PI*t)
        s1, s2 = ((.95-.40*w, .55+.40*w) if dv > 0 else (h1/v, h2/v))
        return dv, dv*s1-.12*h1, dv*s2-.12*h2
    v, h1, h2 = solve_ivp(pilot, (0., 65.), [1., .75, .75], method='DOP853',
                          rtol=1e-11, atol=1e-13, max_step=1/32).y[:, -1]
    return dict(omega_tau=xs, analytic=analytic, simulated=q, reversed=rev,
                max_abs_error=max(abs(q-analytic).max(), abs(rev+analytic).max()),
                direction_matches=int(((q < 0) & (rev > 0)).sum()),
                pilot=dict(net=q[np.argmin(abs(xs-.2*PI))], volume=v,
                           s=[h1/v, h2/v], split_pp=100*abs(h1-h2)/v))


@dataclass(frozen=True)
class Bed:
    name: str
    arterial: float
    rest: float
    venous: float
    transit_s: float
    compliance: float
    extraction: float
    lateral: float   # pressure conductivity divided by blood thickness, mm²/(s mmHg)
    sa: float = .98
    sv: float = .60

    @property
    def s0(self):
        return self.sa/(1+self.transit_s*self.extraction)


DERMIS = Bed('dermis', 34., 20., 12., 8., .010, .0525, .015)
MUCOSA = Bed('mucosa', 32., 18., 12., 1.5, .006, .18, .018, sv=.66)
SLOW = Bed('slow', 36., 21., 14., 10., .0035, .025, .008)
FAST = Bed('compliant', 32., 19., 12., 5., .012, .11, .030)


@dataclass(frozen=True)
class Drive:
    name: str
    bed: Bed
    mmHg: float
    hz: float
    cycles: int = 2
    restriction: float = .45
    travel: float = 5.
    tail: float = 2.
    serial: bool = False

    @property
    def release(self):
        return self.cycles/self.hz


@dataclass
class Mesh:
    x: np.ndarray     # local coordinates in mm, x along motion
    y: np.ndarray
    area: np.ndarray
    mask: np.ndarray
    i: np.ndarray
    j: np.ndarray
    weight: np.ndarray
    length: np.ndarray
    sx: float
    sy: float
    strip: float
    grid: bool


def sheet():
    y, x = (np.indices((64, 64)).reshape(2, -1)-31.5)*.5
    ids = np.arange(N).reshape(64, 64)
    i = np.r_[ids[:, :-1].ravel(), ids[:-1].ravel()]
    j = np.r_[ids[:, 1:].ravel(), ids[1:].ravel()]
    return Mesh(x, y, np.full(N, .25), np.ones(N), i, j, np.where(j-i == 1, 1., .65),
                np.full(len(i), .5), 2.4, 3., .25, True)


def lane_c(name):
    nodes = np.fromfile(TABLE/'HemoNodes.bin', '<f4').reshape(N, 8).astype(float)
    edges = np.fromfile(TABLE/'HemoEdges.bin', '<f4').reshape(-1, 4).astype(float)
    i, j = edges[:, :2].astype(np.intp).T
    assert len(i) == 12193 and not (nodes[i, 5]*nodes[j, 5] < 0).any()
    # g / 16 recovers Lane C's anisotropy × interface / distance, including damage.
    weight = edges[:, 3 if name == 'intact' else 2]/16.
    x0, y0, z0, angle, sx, sy = {
        'talk': (0, 232, 110, 0, 10, 5), 'chew': (-41, 265, 70, -.35, 12, 10),
        'squint': (-35, 301, 65, .15, 12, 6), 'cheek': (-41, 265, 70, 0, 10, 10),
        'scar': (41, 262, 70, -.57, 8.5, 8.5), 'intact': (41, 262, 70, -.57, 8.5, 8.5)
    }[name]
    x, y, z, area = nodes[:, :4].T
    u, v = x-x0, y-y0
    co, si = math.cos(angle), math.sin(angle)
    q = np.clip((z-z0)/15, 0, 1)
    length = np.linalg.norm(nodes[i, :3]-nodes[j, :3], axis=1)
    return Mesh(u*co+v*si, -u*si+v*co, area, q*q*(3-2*q), i, j, weight,
                length, sx, sy, 3., False)


def radii(m, b):
    # Invert Poiseuille once for an equivalent parallel bundle. The radius
    # is not the lumen of one capillary. Convert µL/s/mmHg to m³/s/Pa.
    g = HB*b.lateral*m.weight
    length_m = m.length*1e-3
    r = (8*VISC*length_m*g*1e-9/(PI*133.322))**.25
    base = PI*r**4/(8*VISC*length_m)*133.322e9
    return base, r*1e6


def radius_ratio(transmural):
    return .15 + .85*expit(transmural/4.)


def center(m):
    return (abs(m.x) <= m.strip) & (abs(m.y) <= 1.6*m.sy) & (m.mask > .5)


def patch(m):
    return (np.hypot(m.x/m.sx, m.y/m.sy) <= 1.25) & (m.mask > .5)


def domain(m, d, mode):
    if mode == 'ref':
        return np.arange(N)
    if mode == 'local':
        return np.where((abs(m.x) <= 3*m.sx+d.travel) &
                        (abs(m.y) <= 3*m.sy) & (m.mask > 0))[0]
    if mode != 'reduced':
        raise ValueError(mode)
    if m.grid:
        # Keep complete arterial-to-venous paths at both truncation boundaries.
        return np.where((abs(m.x) < 14) & (abs(m.y) < (12 if d.serial else 12.5)))[0]
    # Static sparsification is chosen from geometry alone. The exterior
    # stays at rest, with a sealed boundary beyond a two-edge halo.
    support = ((abs(m.x) < 4*m.sx+d.travel) & (abs(m.y) < 4*m.sy) & (m.mask > 0))
    for _ in range(2):
        touch = support[m.i] | support[m.j]
        support[m.i[touch]] = support[m.j[touch]] = True
    return np.where(support)[0]


class Pressure:
    """Jacobi-preconditioned CG for the midpoint pressure increment."""
    def __init__(self, i, j, n):
        rows, cols = np.r_[i, j], np.r_[j, i]
        self.order = np.argsort(rows, kind='stable')
        ptr = np.r_[0, np.bincount(rows, minlength=n).cumsum()]
        self.off = csr_matrix((np.zeros(len(cols)), cols[self.order], ptr), shape=(n, n))
        self.nn = len(i)
        self.most = 0

    def solve(self, diag, a, rhs):
        if not self.nn:
            return rhs/diag
        self.off.data[:] = np.concatenate((a, a))[self.order]
        inv = 1/diag
        x = np.zeros_like(rhs)
        r = rhs.copy()
        z = r*inv
        p = z.copy()
        energy = r@z
        # Absolute tolerance scales with the smallest storage diagonal.
        # Relative-only tests spend almost all their work on quiet tails.
        if energy == 0:
            return x
        limit = 2e-14*diag.min()
        for it in range(1, 101):
            ap = diag*p-self.off@p
            alpha = energy/(p@ap)
            x += alpha*p
            r -= alpha*ap
            if np.max(abs(r)) <= limit:
                self.most = max(it, self.most)
                return x
            z = r*inv
            nxt = r@z
            p = z+(nxt/energy)*p
            energy = nxt
        raise ArithmeticError('PCG failed to converge')


def simulate(m, d, direction, rate, mode):
    b = d.bed
    ids = domain(m, d, mode)
    n = len(ids)
    back = np.full(N, -1)
    back[ids] = np.arange(n)
    keep = (back[m.i] >= 0) & (back[m.j] >= 0) & (mode != 'local')
    i, j = back[m.i[keep]], back[m.j[keep]]
    x, y = m.x[ids], m.y[ids]
    cut = ((x[i] < 0) & (x[j] >= 0)).astype(float)-((x[j] < 0) & (x[i] >= 0))
    base = radii(m, b)[0][keep]
    pressure = Pressure(i, j, n)
    ux = np.sign(x)*np.maximum(abs(x)-m.strip, 0.)
    gy = m.mask[ids]*np.exp(-.5*(y/m.sy)**2)
    gate = gy*np.exp(-.5*(ux/(m.sx*1.5))**2)
    flank = direction*np.tanh(ux/m.sx)
    # The two central columns (or 6 mm facial strip) receive byte-identical
    # input histories. Direction can reach them only through lateral edges.
    def drive(t):
        if t >= d.release:
            return zero, one
        phase = (t*d.hz) % 1
        env = math.sin(PI*phase)**2
        offset = direction*d.travel*(2*phase-1)
        ext = d.mmHg*env*gy*np.exp(-.5*((ux-offset)/m.sx)**2)
        alternating = .5*(1+flank*math.sin(2*PI*phase))
        supply = 1 - d.restriction*min(d.mmHg/20, 1)*env*gate*alternating
        return ext, supply

    def incident(a, c):
        return np.bincount(i, a, n)+np.bincount(j, c, n)

    dt = 1/rate
    assert rate % FPS == 0 and abs(d.release*FPS-round(d.release*FPS)) < 1e-9
    frames = round((d.release+d.tail)*FPS)
    zero, one = np.zeros(n), np.ones(n)
    rest = m.area[ids]*HB
    C = b.compliance*rest
    if d.serial:
        # An adversarial alternative to distributed shunts. Each reflected
        # quartet is A -> cap -> cap -> V at rest. Match whole-bed V/Q.
        assert m.grid and mode != 'local'
        phase = ids//64 % 8
        layer = np.minimum(phase, 7-phase)
        p = b.rest+4.-layer*(8./3.)
        s0 = b.sa/(1+b.extraction*b.transit_s/4.)**(layer+1)
        flow = 4*rest/b.transit_s
        inlet, outlet = flow*(layer==0), flow*(layer==3)
        vertical = layer[i] != layer[j]
        base[vertical] = flow[i[vertical]]/(8./3.)
    else:
        p, s0 = b.rest*one, b.s0*one
        inlet = outlet = rest/b.transit_s
    base /= radius_ratio(.5*(p[i]+p[j]))**4
    star0 = rest-C*p
    chi = b.compliance/(1-b.compliance*p)
    ga = inlet/((b.arterial-p)*radius_ratio(.5*(p+b.arterial))**4)
    gv = outlet/((p-b.venous)*radius_ratio(.5*(p+b.venous))**4)
    dp, star, V = zero, star0, rest
    H, B = V*s0, V*(1-s0)
    initial = np.array([V.sum(), H.sum(), B.sum()])
    ledger = np.zeros(3)
    max_balance = np.zeros(3)
    local_balance = species_error = cfl = 0.
    pmin, pmax = p.min(), p.max()
    smin, smax = s0.min(), s0.max()
    vmin = vmax = 1.
    hmin = min(H.min(), B.min())
    net = gross = 0.
    sample = np.where(patch(m) | center(m))[0]
    sel = back[sample]
    assert len(sel) and min(sel) >= 0 and center(m).any(), d.name
    series = np.empty((frames+1, 3, len(sel)))
    series[0] = np.array([one[sel], H[sel]/V[sel], one[sel]])
    release = None
    drive_peak = np.zeros(n)
    # Reservoir signs point into the bed. The fourth-power law is evaluated
    # at the predicted midpoint pressure and the actual midpoint contact load.
    for t in range(1, frames*(rate//FPS)+1):
        ext, _ = drive(t*dt)
        mid, supply = drive((t-.5)*dt)
        J = np.exp(-.001*ext)
        star1 = star0*np.exp(-chi*ext)*J**.5
        pred = p+.5*dp
        tr = pred-mid
        g = base*radius_ratio(.5*(tr[i]+tr[j]))**4
        a = ga*radius_ratio(.5*(pred+b.arterial)-mid)**4*supply
        v = gv*radius_ratio(.5*(pred+b.venous)-mid)**4
        op = .5*dt*g
        diag = C+incident(op, op)+.5*dt*(a+v)
        oldq = g*(p[i]-p[j])
        rhs = star-star1 + dt*(incident(-oldq, oldq)+a*(b.arterial-p)+v*(b.venous-p))
        dp = pressure.solve(diag, op, rhs)
        pm = p+.5*dp
        p = p+dp
        q = dt*g*(pm[i]-pm[j])
        qa, qv = dt*a*(b.arterial-pm), dt*v*(b.venous-pm)
        V1 = star1+C*p
        out = incident(np.maximum(q, 0), np.maximum(-q, 0))+np.maximum(-qa, 0)+np.maximum(-qv, 0)
        cfl = max(cfl, np.max(out/np.minimum(V, V1))+dt*b.extraction)
        # Apply the identical donor volumes to both species. Explicit midpoint
        # reaction is a transfer H -> B, not loss of total hemoglobin.
        def increment(h, de):
            s, u = h/(h+de), de/(h+de)
            ox = q*np.where(q >= 0, s[i], s[j])
            red = q*np.where(q >= 0, u[i], u[j])
            in_h = qa*np.where(qa >= 0, b.sa, s)+qv*np.where(qv >= 0, b.sv, s)
            in_b = qa*np.where(qa >= 0, 1-b.sa, u)+qv*np.where(qv >= 0, 1-b.sv, u)
            sink = dt*b.extraction*h
            return (incident(-ox, ox)+in_h-sink, incident(-red, red)+in_b+sink,
                    in_h.sum()-sink.sum(), in_b.sum()+sink.sum())

        h, de, _, _ = increment(H, B)
        hm, bm = H+.5*h, B+.5*de
        h, de, fh, fb = increment(hm, bm)
        H, B = H+h, B+de
        s = H/V1
        net += q@cut
        gross += abs(q)@abs(cut)
        ledger += [qa.sum()+qv.sum(), fh, fb]
        balance = np.array([V1.sum(), H.sum(), B.sum()])-initial-ledger
        max_balance = np.maximum(max_balance, abs(balance))
        local_balance = max(local_balance, np.max(abs((V1-V)-incident(-q, q)-qa-qv)/rest))
        species_error = max(species_error, np.max(abs(H+B-V1)/rest))
        hmin = min(hmin, H.min(), B.min(), hm.min(), bm.min())
        vmin, vmax = min(vmin, (V1/rest).min()), max(vmax, (V1/rest).max())
        pmin, pmax = min(pmin, p.min()), max(pmax, p.max())
        smin, smax = min(smin, s.min()), max(smax, s.max())
        V, star = V1, star1
        drive_peak = np.maximum(drive_peak, ext)
        if t == round(d.release*rate):
            release = (ids, V/rest, s)
        if t % (rate//FPS) == 0:
            series[t//(rate//FPS)] = np.array([V[sel]/rest[sel], s[sel], J[sel]])
    audit = dict(cells=n, edges=len(i), steps=t, rate=rate, max_pcg=pressure.most,
                 mass_rel=max_balance[0]/initial[0], max_abs_ul=max_balance,
                 species_rel=max_balance[1:]/initial[1:], min_species_ul=hmin,
                 max_node_residual=local_balance, max_species_defect=species_error,
                 saturation=[smin, smax], v_over_rest=[vmin, vmax], pressure=[pmin, pmax],
                 cfl=cfl, max_load=drive_peak.max())
    if not (np.isfinite(series).all() and hmin >= 0 and vmin > 0 and
            smin >= 0 and smax <= 1 and cfl < 1):
        raise ArithmeticError((mode, d, audit))
    return dict(audit=audit, sample=sample, series=series, release=release, net=net, gross=gross)


def peak_color(f, r, s, u, model='beer'):
    return de00(lab(f, s, model), lab(r, u, model)).reshape(-1, 6).max(axis=0)


def perception(m, a, b):
    ix = center(m)[a['sample']]
    v, s, J = a['series'][:, :, ix].transpose(1, 0, 2)
    w, u, K = b['series'][:, :, ix].transpose(1, 0, 2)
    assert np.array_equal(J, K)
    mean = .5*(v+w)/J
    fixed = HB*mean
    # Compare saturation at common total Hb. Also keep the raw color and an
    # equal-saturation counterfactual so pressure blanching cannot masquerade as oxygen.
    out = dict(matched_nodes=int(ix.sum()), peak_split_pp=100*abs(s-u).max(),
               peak_de00=peak_color(fixed, fixed, s, u),
               full_de00=peak_color(HB*v/J, HB*w/J, s, u),
               volume_only_de00=peak_color(HB*v/J, HB*w/J, .5*(s+u), .5*(s+u)),
               km_de00=peak_color(fixed, fixed, s, u, 'km'),
               low_de00=peak_color(.008*mean, .008*mean, s, u),
               high_de00=peak_color(.04*mean, .04*mean, s, u),
               max_fill_gap=abs(v-w).max())
    ids, v, s = a['release']
    _, w, u = b['release']
    assert len(ids) == N
    fixed = HB*.5*(v+w)
    out.update(release_split_pp=100*abs(s-u).max(),
               release_oxygen_de00=peak_color(fixed, fixed, s, u),
               release_full_de00=peak_color(HB*v, HB*w, s, u),
               release_4pct_oxygen_de00=peak_color(2*fixed, 2*fixed, s, u))
    if m.grid:
        out['mirror_max_pp'] = 100*abs(s.reshape(64,64)[:, ::-1]-u.reshape(64,64)).max()
    return out


def recovery(y, release):
    t0 = round(release*FPS)
    part = y[t0:]
    level = .1*part[0]
    last = np.flatnonzero(part > level)
    if level < 1e-12 or not len(last) or last[-1]+1 == len(part):
        return None
    k = int(last[-1])
    return (k+(part[k]-level)/(part[k]-part[k+1]))/FPS


def compare(m, d, ref, approx, is_local=False):
    ix = patch(m)[ref['sample']]
    area = m.area[ref['sample'][ix]]
    weights = area/area.sum()
    v, s, J = ref['series'][:, :, ix].transpose(1, 0, 2)
    w, u, _ = approx['series'][:, :, ix].transpose(1, 0, 2)
    rms = lambda z: np.sqrt(((z-1)**2)@weights)
    t, t2 = (recovery(rms(z), d.release) for z in (v, w))
    err = np.sqrt(np.mean((v-w)**2@weights))
    stat = dict(rms_rest=err, rms_signal=err/np.sqrt(np.mean(rms(v)**2)),
                recovery_ref_s=t, recovery_s=t2,
                recovery_error=None if t is None or t2 is None else abs(t2/t-1),
                peak_s_error_pp=100*abs(s-u).max())
    if is_local:
        stat['peak_full_color_error'] = peak_color(HB*v/J, HB*w/J, s, u)
    else:
        stat.update(net_error=None if abs(ref['net']) < 1e-14 else abs(approx['net']/ref['net']-1),
                    transported_error=None if ref['gross'] < 1e-14 else abs(approx['gross']/ref['gross']-1))
    return stat


def trace(m, run):
    ids = run['sample']
    sel = patch(m)[ids]
    w = m.area[ids[sel]]
    return 100*((run['series'][:, 0, sel]-1)@(w/w.sum()))


def pair(m, d, rate, audit, face=False, refine=False, save=False):
    def run(mode, direction, hz):
        state = simulate(m, d, direction, hz, mode)
        audit.append(dict(name=d.name, bed=d.bed.name, hz=d.hz, mmHg=d.mmHg, mode=mode,
                          direction=direction, **state['audit']))
        return state
    plus, minus = (run('ref', k, rate) for k in (1, -1))
    p, r = (run('reduced', k, FPS) for k in (1, -1))
    net = np.array([plus['net'], minus['net']])
    low = np.array([p['net'], r['net']])
    gross = np.array([plus['gross'], minus['gross']])
    row = dict(name=d.name, bed=d.bed.name, hz=d.hz, mmHg=d.mmHg, cycles=d.cycles,
               travel_mm=d.travel, serial=d.serial, restriction=d.restriction, release_s=d.release, tail_s=d.tail,
               net_ul=net, gross_ul=gross, reduced_net_ul=low,
               reverses=bool(net[0]*net[1] < 0 and min(abs(net)) > 1e-14),
               direction_matches=int(((net*low > 0) & (abs(net)>1e-14)).sum()),
               errors=[compare(m, d, plus, p), compare(m, d, minus, r)],
               **perception(m, plus, minus))
    if refine:
        fine = run('ref', 1, rate*2)
        row['time_refinement'] = compare(m, d, fine, plus)
        row['fine_net_ul'] = fine['net']
    if face:
        local = run('local', 1, rate)
        other = run('local', -1, rate)
        match = center(m)[local['sample']]
        lhs = local['series'][:, :, match]
        rhs = other['series'][:, :, match]
        assert np.array_equal(lhs, rhs)
        row.update(t=np.arange(len(local['series']))/FPS, graph=trace(m, plus),
                   local=trace(m, local), reduced=trace(m, p),
                   local_errors=[compare(m, d, plus, local, True), compare(m, d, minus, other, True)],
                   local_matched_split=float(np.max(abs(lhs-rhs))))
    if save:
        np.savez_compressed(HERE/'fields.npz', rest=d.bed.s0,
                            forward=plus['release'][2].reshape(64,64),
                            reverse=minus['release'][2].reshape(64,64),
                            fill_forward=plus['release'][1].reshape(64,64),
                            fill_reverse=minus['release'][1].reshape(64,64))
    print(f'{d.name:12s} {d.bed.name:10s} {d.hz:g}Hz {d.mmHg:2g}mmHg '
          f'net(nL)={net*1e3} peak={max(row["peak_de00"]):.5g}', flush=True)
    return row


def assess(z):
    th = z['theorem']
    a = z['audit']
    rows = z['grid']+z['sensitivity']+z['face']
    errors = [item for r in rows for item in r['errors']]
    held = [item for r in z['face'] for item in r['local_errors']]
    def worst(items, key):
        values = [e[key] for e in items if e[key] is not None]
        return dict(max=max(values, default=None), undefined=len(items)-len(values))
    def passed(data, threshold):
        return data['undefined']==0 and data['max'] < threshold
    worst_balance = max(max(r['mass_rel'], *r['species_rel'], r['max_node_residual'],
                            r['max_species_defect']) for r in a)
    summary = dict(
        runs=len(a), steps=sum(r['steps'] for r in a),
        max_mass_rel=max(r['mass_rel'] for r in a),
        max_abs_mass_ul=max(r['max_abs_ul'][0] for r in a),
        max_species_rel=max(max(r['species_rel']) for r in a),
        max_local_residual=max(r['max_node_residual'] for r in a),
        max_hb_sum_defect=max(r['max_species_defect'] for r in a),
        min_volume_fraction=min(r['v_over_rest'][0] for r in a),
        min_species_ul=min(r['min_species_ul'] for r in a), max_cfl=max(r['cfl'] for r in a),
        saturation=[min(r['saturation'][0] for r in a), max(r['saturation'][1] for r in a)],
        pressure=[min(r['pressure'][0] for r in a), max(r['pressure'][1] for r in a)],
        pairs=len(rows), reversed_pairs=sum(r['reverses'] for r in rows),
        direction_match=sum(r['direction_matches'] for r in rows), directions=2*len(rows),
        transported_error=worst(errors, 'transported_error'), net_error=worst(errors, 'net_error'),
        recovery_error=worst(errors, 'recovery_error'), field_rmse=worst(errors,'rms_rest'),
        local_volume=worst(held, 'rms_signal'), local_recovery=worst(held, 'recovery_error'),
        local_color=max(max(e['peak_full_color_error']) for e in held))
    for key in ('peak_de00', 'km_de00', 'low_de00', 'high_de00', 'full_de00', 'volume_only_de00',
                'release_oxygen_de00', 'release_full_de00', 'release_4pct_oxygen_de00'):
        summary[key] = np.max([r[key] for r in rows], axis=0)
    percept = max(max(summary[k]) for k in ('peak_de00','low_de00','high_de00','km_de00'))
    gates = dict(
        chamber=th['max_abs_error'] < 1e-7 and th['direction_matches']==len(th['omega_tau']),
        conservation=worst_balance < TOL and summary['max_abs_mass_ul'] < TOL,
        physical=summary['min_volume_fraction']>0 and summary['min_species_ul']>=0
                 and 0<=summary['saturation'][0]<=summary['saturation'][1]<=1,
        phase_reversal=summary['reversed_pairs']==len(rows) and summary['direction_match']==2*len(rows),
        transported_volume=passed(summary['transported_error'], .03) and passed(summary['net_error'], .03),
        recovery=passed(summary['recovery_error'], .05),
        local_distinguishable=any(e['rms_signal'] >= .03 or
                                  (e['recovery_error'] is not None and e['recovery_error'] >= .05)
                                  for e in held),
        directional_oxygen_color=percept >= 2.)
    z.update(summary=summary, gates=gates, verdict='PASS' if all(gates.values()) else 'KILL')


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def encode(value):
    if isinstance(value, np.ndarray):
        return value.tolist()
    if isinstance(value, np.generic):
        return value.item()
    raise TypeError(type(value))


def main():
    print('Checking the chamber and color reference pairs', flush=True)
    np.seterr(over='raise', invalid='raise', divide='raise')
    files = [Path(__file__), HERE/'optics.py', HERE/'DESIGN.md',
             TABLE/'HemoNodes.bin', TABLE/'HemoEdges.bin']
    z = dict(environment=dict(python=platform.python_version(), numpy=np.__version__,
                              scipy=scipy.__version__, machine=platform.machine()),
             inputs={f.name:sha(f) for f in files}, beds=[asdict(b) for b in (DERMIS,MUCOSA,SLOW,FAST)],
             theorem=chamber(), optics_checks=selfcheck(), grid=[], face=[], sensitivity=[], audit=[])
    print('chamber', z['theorem']['pilot'], 'CIEDE2000', z['optics_checks'], flush=True)
    m = sheet()
    z['geometry'] = {}
    for key, mesh in [('sheet',m), ('anatomy',lane_c('scar'))]:
        z['geometry'][key] = dict(nodes=N, edges=len(mesh.i), area_mm2=mesh.area.sum(),
                                  dermal_bundle_radius_um=np.percentile(radii(mesh, DERMIS)[1], [0,50,100]))
    for bed in (DERMIS, MUCOSA):
        for hz in (.5, 1., 2., 4.):
            for mm in (4,10,20,35):
                d = Drive('wave',bed,mm,hz)
                save = (bed == DERMIS and hz == .5 and mm == 20)
                z['grid'].append(pair(m,d,120,z['audit'], refine=save or (mm==35 and hz==4), save=save))
    for d in [Drive('soft', FAST, 35, .5), Drive('stiff', SLOW, 20, 1.),
              Drive('wave_only', DERMIS, 20, .5, restriction=0),
              Drive('supply_phase', DERMIS, 20, .5, travel=0),
              Drive('long_press', MUCOSA, 35, .25, cycles=1),
              Drive('long_chew', DERMIS, 12, 1.6, cycles=12),
              Drive('serial_skin', DERMIS, 20, .5, serial=True),
              Drive('serial_fast', MUCOSA, 35, .5, serial=True),
              Drive('serial_chew', DERMIS, 12, 1.6, 4, serial=True)]:
        z['sensitivity'].append(pair(m,d,120,z['audit'],refine=d.name=='long_press'))
    drives = [Drive('talk', MUCOSA, 6, 5., 5, travel=6.),
              Drive('chew', DERMIS, 12, 1.6, 4, travel=9.),
              Drive('squint', DERMIS, 5, 1., 2, travel=6.),
              Drive('cheek', DERMIS, 20, .5, 1, travel=12.),
              Drive('scar', DERMIS, 32, .5, 1, travel=11.),
              Drive('intact', DERMIS, 32, .5, 1, travel=11.)]
    for d in drives:
        z['face'].append(pair(lane_c(d.name), d, 240, z['audit'], face=True,
                              refine=d.name in ('cheek','scar')))
    scar, intact = z['face'][-2:]
    z['scar_gross_reduction'] = 1-scar['gross_ul']/intact['gross_ul']
    # A stationary symmetric pulse has zero signed flux on the sheet. It is
    # a null control, excluded from relative error tests with a zero target.
    null = simulate(m, Drive('symmetric',DERMIS,20,1.,travel=0.,restriction=0.), 1, 120, 'ref')
    z['null_net_ul'] = null['net']
    z['audit'].append(dict(name='symmetric', mode='ref', direction=1, **null['audit']))
    zero = simulate(m, Drive('rest',MUCOSA,0.,1.,1,tail=0.,serial=True), 1, 120, 'ref')
    z['serial_equilibrium_drift'] = abs(zero['series'] - zero['series'][0]).max()
    assert z['serial_equilibrium_drift'] < TOL
    z['audit'].append(dict(name='rest', mode='ref', direction=1, **zero['audit']))
    assess(z)
    (HERE/'metrics_lane_8.json').write_text(json.dumps(z, default=encode, indent=2, allow_nan=False)+'\n')
    print(z['verdict'], z['gates'], z['summary'], flush=True)


if __name__ == '__main__':
    main()
