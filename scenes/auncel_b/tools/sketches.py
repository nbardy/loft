"""Stage-1 SVG sketches for the log, drawn from the same numbers as the scene (metres)."""
from math import *
import sys
H, R, r0 = 4.0, 0.75, 0.01
S = hypot(H, R); A = atan(R / H); HC = 2 * H / 3
CHALK, RUST, INK, ORANGE, SOFT, LINE = "#cfd3c4", "#8a4a2a", "#0b0b09", "#ff4a1c", "#a3a08e", "#34342a"

def cone_pts(tilt, ox=0.0, alpha=A, slant=S):
    """Side elevation of a cone of half-angle alpha, apex at (ox, 0), axis tilted by `tilt` toward +x."""
    ax = (sin(tilt), cos(tilt)); n = (cos(tilt), -sin(tilt))
    rimc = (ox + ax[0] * slant * cos(alpha), ax[1] * slant * cos(alpha))
    rr = slant * sin(alpha)
    return (ox, 0.0), (rimc[0] + n[0] * rr, rimc[1] + n[1] * rr), (rimc[0] - n[0] * rr, rimc[1] - n[1] * rr), rimc, ax

def elevation():
    sc = 50; W, Hh = 1180, 300; base = 262
    X = lambda x: 40 + x * sc; Y = lambda y: base - y * sc
    out = [f'<svg class="sketch" viewBox="0 0 {W} {Hh}" xmlns="http://www.w3.org/2000/svg" font-family="Helvetica" font-size="12">',
           f'<rect width="{W}" height="{Hh}" fill="#0d0d0a"/>', f'<line x1="0" y1="{base}" x2="{W}" y2="{base}" stroke="{SOFT}" stroke-width="1"/>']
    poses = [("rest", 0.0, 1.2, A), ("travel lean 22.0°", radians(22.0), 4.2, A), ("Radius 77°", radians(77), 7.2, A), ("Unfolding 87°", 0.0, 18.6, radians(87))]
    for label, tilt, ox, al in poses:
        tip, p1, p2, rimc, ax = cone_pts(tilt, ox, al)
        stain = 1 / 3
        s1 = (tip[0] + (p1[0] - tip[0]) * stain, tip[1] + (p1[1] - tip[1]) * stain)
        s2 = (tip[0] + (p2[0] - tip[0]) * stain, tip[1] + (p2[1] - tip[1]) * stain)
        out.append(f'<polygon points="{X(tip[0])},{Y(tip[1])} {X(p1[0])},{Y(p1[1])} {X(p2[0])},{Y(p2[1])}" fill="{CHALK}" stroke="none"/>')
        out.append(f'<polygon points="{X(tip[0])},{Y(tip[1])} {X(s1[0])},{Y(s1[1])} {X(s2[0])},{Y(s2[1])}" fill="{RUST}"/>')
        if al == A:
            # level black: a horizontal line through the axis point 2 cm below the rim centre
            lc = (rimc[0] - ax[0] * 0.02, rimc[1] - ax[1] * 0.02)
            out.append(f'<line x1="{X(lc[0]-0.62)}" y1="{Y(lc[1])}" x2="{X(lc[0]+0.62)}" y2="{Y(lc[1])}" stroke="{INK}" stroke-width="4"/>')
            com = (tip[0] + ax[0] * HC, ax[1] * HC)
            out.append(f'<circle cx="{X(com[0])}" cy="{Y(com[1])}" r="4" fill="none" stroke="{ORANGE}"/>')
            out.append(f'<line x1="{X(com[0])}" y1="{Y(com[1])}" x2="{X(com[0])}" y2="{base}" stroke="{ORANGE}" stroke-dasharray="3 3"/>')
            # threads hang plumb from the rim ends
            for k, pt in enumerate((p1, p2)):
                L = 0.5 + 0.7 * k
                yb = max(pt[1] - L, 0.03)
                out.append(f'<line x1="{X(pt[0])}" y1="{Y(pt[1])}" x2="{X(pt[0])}" y2="{Y(yb)}" stroke="{SOFT}"/><circle cx="{X(pt[0])}" cy="{Y(yb)}" r="3" fill="{SOFT}"/>')
        else:
            out.append(f'<polygon points="{X(tip[0])},{Y(tip[1])} {X(p1[0])},{Y(p1[1])} {X(p2[0])},{Y(p2[1])}" fill="{ORANGE}" opacity="0.85"/>')
            out.append(f'<line x1="{X(ox-1.19)}" y1="{Y(0.0625+0.004)}" x2="{X(ox+1.19)}" y2="{Y(0.0625+0.004)}" stroke="{INK}" stroke-width="4"/>')
        out.append(f'<text x="{X(ox)-30}" y="{base+18}" fill="{SOFT}">{label}</text>')
    out.append(f'<text x="{X(1.2)+22}" y="{Y(4.0)+4}" fill="{SOFT}">4.00 m, rim 1.50 m, tip 0.02 m; slant 4.07 m</text>')
    out.append(f'<text x="{X(4.2)+60}" y="{Y(2.6)}" fill="{ORANGE}">centre of mass 2.67 m up the axis: plumb line = arc centre</text>')
    out.append(f'<text x="{X(7.2)+10}" y="{Y(2.0)}" fill="{SOFT}">Radius: rim centre 3.90 m out, 0.90 m up; lowest rim point 0.17 m</text>')
    out.append(f'<text x="{X(18.6)-420}" y="{Y(1.0)}" fill="{SOFT}">disc 8.13 m across, rim 0.21 m up; the dish&#39;s 0.093 m³ pools 2.4 m wide at the point</text>')
    out.append('</svg>')
    return "\n".join(out)

def arc(X, Y, c, r, a0, a1, n=48):
    pts = [(c[0] + r * cos(a0 + (a1 - a0) * i / n), c[1] + r * sin(a0 + (a1 - a0) * i / n)) for i in range(n + 1)]
    return " ".join(f"{X(x):.1f},{Y(z):.1f}" for x, z in pts)

def topview():
    sc = 52; W, Hh = 760, 560; cx, cy = 330, 296
    X = lambda x: cx + x * sc; Y = lambda z: cy - z * sc
    N, r, s = 12, 1.0, 1.6
    Rc = (s / 2) / sin(pi / N); h = sqrt(r * r - (s / 2) ** 2); half = atan2(s / 2, h) + pi / N
    out = [f'<svg class="sketch" viewBox="0 0 {W} {Hh}" xmlns="http://www.w3.org/2000/svg" font-family="Helvetica" font-size="12">',
           f'<rect width="{W}" height="{Hh}" fill="#0d0d0a"/>',
           f'<circle cx="{cx}" cy="{cy}" r="{4.9*sc}" fill="#1b1a14" stroke="{LINE}"/>']
    for g in range(-5, 6):
        out.append(f'<line x1="{X(g)}" y1="{Y(-5)}" x2="{X(g)}" y2="{Y(5)}" stroke="#202019"/><line x1="{X(-5)}" y1="{Y(g)}" x2="{X(5)}" y2="{Y(g)}" stroke="#202019"/>')
    for k in range(N):
        psi = 2 * pi * k / N
        C = (Rc * cos(psi), Rc * sin(psi))
        a0, a1 = psi - half, psi + half
        p0 = (C[0] + r * cos(a0), C[1] + r * sin(a0)); p1 = (C[0] + r * cos(a1), C[1] + r * sin(a1))
        col = CHALK if k < 3 else LINE
        out.append(f'<polyline points="{arc(X, Y, C, r, a0, a1)}" fill="none" stroke="{col}" stroke-width="{2.4 if k<3 else 1.4}"/>')
        out.append(f'<circle cx="{X(C[0])}" cy="{Y(C[1])}" r="2.5" fill="{ORANGE if k<3 else LINE}"/>')
    # one cycle in detail on arc 1: rim path in the glide (0.5 m about C), pivot (1.5 m about the cusp)
    k = 1; psi = 2 * pi * k / N; C = (Rc * cos(psi), Rc * sin(psi))
    a0, a1 = psi - half, psi + half
    q0 = (C[0] - 0.5 * cos(a0), C[1] - 0.5 * sin(a0)); q1 = (C[0] - 0.5 * cos(a1), C[1] - 0.5 * sin(a1))
    out.append(f'<polyline points="{arc(X, Y, C, 0.5, a0 + pi, a1 + pi)}" fill="none" stroke="{ORANGE}" stroke-dasharray="4 3"/>')
    K = (C[0] + r * cos(a1), C[1] + r * sin(a1))
    C2 = (Rc * cos(psi + 2 * pi / N), Rc * sin(psi + 2 * pi / N))
    d1 = atan2(C[1] - K[1], C[0] - K[0]); d2 = atan2(C2[1] - K[1], C2[0] - K[0])
    e1 = (K[0] + 1.5 * cos(d1), K[1] + 1.5 * sin(d1)); e2 = (K[0] + 1.5 * cos(d2), K[1] + 1.5 * sin(d2))
    out.append(f'<polyline points="{arc(X, Y, K, 1.5, d1, d1 - ((d1 - d2) % (2 * pi)))}" fill="none" stroke="{SOFT}" stroke-dasharray="2 4"/>')
    out.append(f'<line x1="{X(K[0])}" y1="{Y(K[1])}" x2="{X(e1[0])}" y2="{Y(e1[1])}" stroke="{SOFT}" stroke-width="0.8"/>')
    out.append(f'<line x1="{X(K[0])}" y1="{Y(K[1])}" x2="{X(e2[0])}" y2="{Y(e2[1])}" stroke="{SOFT}" stroke-width="0.8"/>')
    out.append(f'<circle cx="{X(K[0])}" cy="{Y(K[1])}" r="4" fill="none" stroke="{CHALK}"/>')
    out.append(f'<text x="{X(K[0])+8}" y="{Y(K[1])-6}" fill="{CHALK}">cusp: tip planted, pivot 106.3°</text>')
    out.append(f'<text x="{X(C[0])+10}" y="{Y(C[1])+4}" fill="{ORANGE}">C: plumb of the centre of mass</text>')
    out.append(f'<text x="14" y="22" fill="{SOFT}">Top view, 1 square = 1 m. Twelve arcs of r = 1.000 m on centres 3.091 m out; arcs sweep 136.3°, cusps 3.586 m out.</text>')
    out.append(f'<text x="14" y="40" fill="{SOFT}">Glide: tip scores the arc about C (solid), rim swings 0.50 m about C (orange dashes). Pivot: rim swings 1.50 m about the planted tip (grey).</text>')
    out.append(f'<text x="14" y="{Hh-12}" fill="{SOFT}">Net turn per cycle: +136.3° glide, -106.3° pivot = +30.0° = 360°/12, so the ring closes after 12 cycles (96 s).</text>')
    out.append('</svg>')
    return "\n".join(out)

def timing():
    W, Hh = 620, 150; X = lambda t: 30 + t * 70
    out = [f'<svg class="sketch" viewBox="0 0 {W} {Hh}" xmlns="http://www.w3.org/2000/svg" font-family="Helvetica" font-size="12">', f'<rect width="{W}" height="{Hh}" fill="#0d0d0a"/>']
    beats = [(0, 0.8, "count", LINE), (0.8, 4.0, "pivot on the point (106.3°)", "#4a4a3c"), (4.0, 8.0, "swing round: tip scores the arc (136.3°)", RUST)]
    for a, b, lab, col in beats:
        out.append(f'<rect x="{X(a)}" y="40" width="{X(b)-X(a)}" height="34" fill="{col}"/><text x="{X(a)+4}" y="62" fill="{CHALK}">{lab}</text>')
    for t in range(9):
        out.append(f'<line x1="{X(t)}" y1="74" x2="{X(t)}" y2="82" stroke="{SOFT}"/><text x="{X(t)-3}" y="96" fill="{SOFT}">{t}</text>')
    out.append(f'<text x="30" y="26" fill="{SOFT}">One 8 s cycle. Every move eases with smootherstep: no overshoot on the body. Threads lag and overshoot instead.</text>')
    out.append(f'<text x="30" y="124" fill="{SOFT}">Tilt stays 22.0° through pivot and glide, so the centre of mass never rises or falls while it travels.</text>')
    out.append('</svg>')
    return "\n".join(out)

if __name__ == "__main__":
    which = sys.argv[1]
    print({"elevation": elevation, "top": topview, "timing": timing}[which]())
