# Theory numbers for the Auncel (worker A). Run: uv run scenes/auncel_a/tools/theory.py
import math
H, Rr, rho = 4.0, 0.75, 0.01
Hax = H - rho                      # apex (tip-sphere centre) to rim plane
L = math.hypot(Hax, Rr); a0 = math.atan2(Rr, Hax)
print(f"slant L={L:.4f} m, half-angle={math.degrees(a0):.3f} deg, sin={math.sin(a0):.4f}, fold K=1/sin={1/math.sin(a0):.3f}")
N = round(2*math.pi*Rr/0.01); print(f"pleats N={N}, rim pitch={2*math.pi*Rr/N*100:.4f} cm")
A_cone = math.pi*Rr*L; A_disc = math.pi*L**2
print(f"cone envelope area={A_cone:.3f} m2, x K = {A_cone/math.sin(a0):.3f} m2, disc pi L^2={A_disc:.3f} m2")
amax = math.radians(87); print(f"unfolded at 87deg: rim radius={L*math.sin(amax):.3f} m, diameter={2*L*math.sin(amax):.3f}, rim height={L*math.cos(amax):.3f}")
# radius phase
for b in (75, 78):
    bb = math.radians(b)
    low = Hax*math.cos(bb) - Rr*math.sin(bb) + rho
    gen = L*math.cos(bb + a0) + rho
    print(f"radius tilt {b}: rim centre reach={Hax*math.sin(bb):.3f} m, rim outer reach={Hax*math.sin(bb)+Rr*math.cos(bb):.3f}, lowest rim pt y={low:.3f}, underside generator end y={gen:.3f}")
# travel: compass walk about the COM's ground point
hc, beta, dpsi = 2.9, math.radians(14), math.radians(120)
R = hc*math.sin(beta); print(f"travel: COM height {hc} m, lean {math.degrees(beta)} deg -> arc radius R={R:.3f} m, chord per swing={2*R*math.sin(dpsi/2):.3f} m, arc length={R*dpsi:.3f}")
T = (0.0, 0.0); phi = math.radians(-90 + 60)  # lean direction angle
s = 1
for k in range(3):
    C = (T[0] + R*math.cos(phi), T[1] + R*math.sin(phi))
    phe = phi + s*dpsi
    T2 = (C[0] - R*math.cos(phe), C[1] - R*math.sin(phe))
    print(f" arc {k}: centre=({C[0]:.3f},{C[1]:.3f}) from tip ({T[0]:.3f},{T[1]:.3f}) to ({T2[0]:.3f},{T2[1]:.3f}) sign {s}")
    T, phi, s = T2, phe + math.pi, -s
# cameras (vertical fov), y up, look from +z toward target
def proj(eye, at, fov, p, H=800):
    import numpy as np
    eye, at, p = map(lambda v: __import__('numpy').array(v, float), (eye, at, p))
    f = at - eye; f /= __import__('numpy').linalg.norm(f)
    r = __import__('numpy').cross(f, [0, 1, 0]); r /= __import__('numpy').linalg.norm(r)
    u = __import__('numpy').cross(r, f)
    d = p - eye
    z = d @ f
    k = (H/2) / math.tan(fov/2)
    return (640 + k*(d @ r)/z, H/2 - k*(d @ u)/z, z)
for name, eye, at, fov in [("game", (0, 6.2, 8.6), (0, 2.05, 0), math.radians(38)),
                           ("close", (0.0, 3.55, 1.25), (0, 3.25, 0), math.radians(36)),
                           ("top", (0.0, 12.0, 0.6), (0, 0, 0), math.radians(40))]:
    pts = {"tip": (0, 0, 0), "rim_front": (0, 4, 0.75), "rim_back": (0, 4, -0.75), "mid_front": (0, 2, 0.375)}
    out = {k: proj(eye, at, fov, v) for k, v in pts.items()}
    ys = [v[1] for v in out.values()]
    print(name, {k: (round(v[0]), round(v[1]), round(v[2], 2)) for k, v in out.items()}, f"height frac={(max(ys)-min(ys))/800:.3f}")
    # mm per pixel at the rim front and pleats per pixel
    z = out["rim_front"][2]; mmpx = 2*z*math.tan(fov/2)/800*1000
    zm = out["mid_front"][2]; mmpm = 2*zm*math.tan(fov/2)/800*1000
    print(f"   rim: {mmpx:.2f} mm/px -> {10/mmpx:.2f} px/pleat ; mid(2m): {mmpm:.2f} mm/px -> {5/mmpm:.2f} px/pleat")
# horizon in game cam: direction pitch
eye, at = (0, 6.2, 8.6), (0, 2.05, 0)
pitch = math.degrees(math.atan2(eye[1]-at[1], eye[2]))
print(f"game pitch down {pitch:.1f} deg vs half fov 19 -> horizon {'out of' if pitch > 19 else 'in'} frame")
