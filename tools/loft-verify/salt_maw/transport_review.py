"""Small deterministic scale and integration checks for SAND_TRANSPORT.md.

Uses the shot plans, no render. All geometry in the numerical fixtures is
synthetic. The angular test isolates the phase convolution from spatial error.
"""
from json import loads
from math import ceil, cos, exp, pi, sin, sqrt
from pathlib import Path

SCENE = Path(__file__).resolve().parents[3] / "scenes/salt_maw"


def load_shot(stem):
    plan = loads((SCENE / (stem + ".json")).read_text())
    return plan["live"], plan["shots"][0], plan["fps"], int(plan["size"].split("x")[1])


def scales():
    live, front, fps, pixels = load_shot("sirocco_front")
    _, wide, _, _ = load_shot("sirocco")
    v = live["jump.mps"]
    throw = v * front["shutter_deg"] / (360 * fps)
    for shot in (front, wide):
        pitch = shot["lens"]["height"] / pixels
        print(f'{shot["name"]} at initial aim depth: {1000*pitch:.3f} mm/px, '
              f'{0.4/pitch:.2f} px/clump, {0.0003/pitch:.5f} px/grain, '
              f'{throw/pitch:.2f} px/transverse shutter')
    radius = 7.68 + live["screw.height_m"]
    lead = live["screw.pitch_m"] * live["screw.starts"]
    print(f'body only: {60*v/lead:.2f} rpm, nominal crest tangential speed '
          f'{abs(2*pi*radius*v/lead):.2f} m/s')
    print(f'Froude v/sqrt(gD) = {v/sqrt(9.81*15.36):.2f}')
    for h in (0.5, 0.25):
        cells = round(40 * 32 * 16 / h**3)
        substeps = ceil(36 / (0.5 * h * fps))
        print(f'h={h:.2f} m: {cells:,} cells, {8*cells:,} points, {substeps} steps, '
              f'{2*8*8*cells*substeps:,} transfer visits/frame, '
              f'{8*cells*substeps:,} stress updates/frame at 8 sweeps, '
              f'{(8*96+192)*cells/2**20:.1f} MiB payload')
    for h in (0.5, 0.25):
        n = 208 * 112**2 + 2 * round(32 / h)**3
        print(f'air h={h:.2f} m: {n:,} cells, {n*64/2**20:.2f} MiB payload')


def drag():
    # Illustrative dry air and isolated spheres. Schiller–Naumann, Cd * Re.
    rho, solid, mu, g = 1.2, 2650, 1.8e-5, 9.81
    for d in (40e-6, 300e-6):
        def rate(slip):
            re = rho * d * slip / mu
            cd_re = 24 * (1 + 0.15 * re**0.687) if re < 1000 else 0.44 * re
            return 0.75 * mu * cd_re / (solid * d*d)
        lo, hi = 0.0, 30.0
        for _ in range(60):
            w = (lo+hi)/2
            if rate(w)*w < g*(1-rho/solid):
                lo = w
            else:
                hi = w
        print(f'{1e6*d:.0f} um diameter: Re(10 m/s)={10*rho*d/mu:.2f}, '
              f'local response={1000/rate(10):.2f} ms, terminal speed={w:.4f} m/s, '
              f'St(1 m,10 m/s)={10/rate(10):.3f}')


def hg(g, mu):
    # 4 pi times the normalized phase density, for averages over the sphere.
    return (1-g*g)/(1+g*g-2*g*mu)**1.5


def angles():
    # View and incoming sun parallel. Icosahedron, first aligned with a vertex,
    # then a face center. The latter has equal x,y,z by symmetry.
    phi = (1+sqrt(5))/2
    vertices = [(0, a, b*phi) for a in (-1, 1) for b in (-1, 1)]
    vertices = [p[i:]+p[:i] for p in vertices for i in range(3)]
    g = 0.6
    exact = hg(g*g, 1)
    # A bright cone with a sharp rim. Integral of HG^2 from mu=.8 to 1
    # with the 1/2 marginal density of the cosine (sphere mean).
    def integral(mu):
        return (1-g*g)**2 / (8*g*(1+g*g-2*g*mu)**2)
    assert abs(integral(1)-integral(-1)-exact) < 1e-12
    cap = integral(1)-integral(.8)
    for label, axis in (("vertex", vertices[0]), ("face", (1, 1, 1))):
        norm = sqrt(sum(q*q for q in axis)*(1+phi*phi))
        mu = [sum(x*y for x,y in zip(p,axis))/norm for p in vertices]
        weights = [hg(g,u) for u in mu]
        z = sum(weights)/12
        whole = sum(w*w for w in weights)
        normalized = whole/(12*z*z)
        corrected = exact*sum(w*w for w,u in zip(weights,mu) if u>.8)/whole
        print(f'{label}: twice row-normalized forward={normalized:.4f} '
              f'(exact {exact:.4f}), HG-corrected cap={corrected:.4f} (exact {cap:.4f})')

    # In the coaxial test, inverse sampling the product of both phases
    # reduces to a 1D quantile. Rotate the sampling frame with the sun.
    for count in (8, 16, 32, 64):
        hits = 0
        for j in range(count):
            p = integral(-1) + (j+.5)*exact/count
            mu = (1+g*g-(1-g*g)/sqrt(8*g*p))/(2*g)
            hits += mu > .8
        estimate = exact*hits/count
        assert abs(estimate-cap) <= exact/(2*count)
        print(f'phase pair quantiles {count}: cap {estimate:.5f}, error {estimate/cap-1:+.2%}')


def light():
    # Unit total depth over 96 cells from receiver to boundary, center ray.
    print(f'96 cells: T={exp(-1):.6f}, old fine direct factor='
          f'{exp(-1.47*(.5+30*1.67)/96):.6f}, '
          f'1.47 only={exp(-1.47):.6f}')
    print(f'half clear, half depth 4: mean T={(1+exp(-4))/2:.6f}, '
          f'T(mean depth)={exp(-2):.6f}')
    live, _, _, _ = load_shot("sirocco")
    # Axis aligned bounding box of the rotated grid at the archived sun.
    a, b = live["sun"], live["altitude"]
    size = (208, 112, 112)
    axes = [(sin(a), 0, cos(a)), (-sin(b)*cos(a), cos(b), sin(b)*sin(a)),
            (cos(a)*cos(b), sin(b), -cos(b)*sin(a))]
    dims = [ceil(sum(abs(x)*n for x,n in zip(axis,size))) for axis in axes]
    print(f'sun lattice at 1 m: {dims}, {dims[0]*dims[1]*dims[2]:,} cells')


if __name__ == "__main__":
    scales()
    drag()
    light()
    angles()
