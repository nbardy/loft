import sys, time
sys.path.insert(0, '.')
from evalsdf import evals
def section(args="pose: place([0.0, 0.16, 0.0]@World)", plane="xy", z=0.0, x0=-0.13, x1=0.11, y0=-0.02, y1=0.43, nx=48, ny=45, mod="heron.loft"):
    src = open(mod).read()
    pts = []
    for j in range(ny):
        for i in range(nx):
            x = x0 + (x1 - x0) * (i + 0.5) / nx
            y = y1 - (y1 - y0) * (j + 0.5) / ny
            pts.append((x, y, z) if plane == "xy" else (z, y, x))   # "zy": x is lateral axis -> z
    t = time.time()
    v = evals(src, "Heron", args, pts)
    rows = []
    for j in range(ny):
        rows.append("".join("#" if (v[j * nx + i] is not None and v[j * nx + i] < 0) else "." for i in range(nx)))
    print(f"[{time.time()-t:.0f}s]  x {x0}..{x1}  y {y0}..{y1} ({plane}, z={z})")
    print("\n".join(rows))
if __name__ == "__main__":
    section()
