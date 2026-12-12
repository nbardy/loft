"""Independent construction check in metres. Run with uv run --script."""
from math import cos, sin, pi, dist

for span in [8.8, 11, 13.2]:
    radius = span / 2
    k = 1 + 0.69 / radius
    points = [(-radius * cos(pi*i/8), radius * sin(pi*i/8)) for i in range(9)]
    for side, foot in zip((-1,1), (points[0], points[-1])):
        assert dist(foot, (side * radius, 0)) < .0001
        for rail in (1, k):
            assert abs(foot[0] * rail - side * (radius + .36)) < .43
    for a,b in zip(points, points[1:]):
        boss = [(x+y)*k/(1+k) for x,y in zip(a,b)]
        for start,end in ((a,b), (b,a)):
            v = [k*y-x for x,y in zip(start,end)]
            d = [p-x for p,x in zip(boss,start)]
            u = sum(x*y for x,y in zip(v,d)) / sum(x*x for x in v)
            assert 0 < u < 1 and dist(d,[u*x for x in v]) < .0001
    print(f"{span:g} m: both capitals, all 16 diagonal contacts pass")
