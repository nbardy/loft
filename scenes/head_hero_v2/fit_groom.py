"""Fit rest-space detail roots to the two portrait cages. No curves are shipped.

One word per root: 18-bit triangle ordinal and two 7-bit barycentrics.
The 126 denominator represents the centroid exactly. The shader expands
the pair to its usual UNORM16 binding before evaluating the live frame.
"""

import gzip

import numpy as np


# Family tags and counts from dual_groom_v2.wgsl, in dispatch order.
BABY, BEARD, LIP, STUBBLE, BROW, SCALP, FADE, VELLUS = 1, 2, 3, 4, 5, 6, 7, 8
RECIPES = (
    ((BABY, 1300), (BEARD, 2000), (LIP, 900), (STUBBLE, 4700), (BROW, 1500), (SCALP, 1800)),
    ((FADE, 1800), (SCALP, 2000), (BABY, 600), (BEARD, 1450), (LIP, 650), (STUBBLE, 1150), (BROW, 1350)),
    ((BABY, 1400), (BROW, 1700), (SCALP, 3600)),
    ((FADE, 600), (BROW, 1300), (BEARD, 4100), (LIP, 700), (STUBBLE, 2200), (BABY, 480), (SCALP, 1700)),
    ((BABY, 1600), (BROW, 1350), (SCALP, 4400)),
)


def smooth(a, b, x):
    t = np.clip((x-a)/(b-a), 0, 1)
    return t*t*(3-2*t)


def scallop(u, a, b, c):
    return (a*(.62*np.sin(.19*u)+.38*np.cos(.11*u-.7))
            + b*(.58*np.sin(.64*u+1.9)+.42*np.sin(.93*u-1.3))
            + c*(.65*np.sin(2.45*u+3.1)+.35*np.cos(3.1*u+.4)))


def weights(s, data):
    """Area weights. Keep a small guard inside the live dg_zones exclusions."""
    px, py, pz, upper, lower, ear = data.T
    q, y, z = px/80, (py-300)/110, (pz-32)/96
    x = np.abs(q)
    face = smooth(.28, .61, z)
    lip = np.hypot(x/.36, (y+.596)/.103)
    tusk = np.hypot((x-.24)/.115, (y+.63)/.135)
    scar = 0.
    if s == 3:
        u = np.clip(((px-20)*5.6-(py-336)*15.6)/(5.6**2+15.6**2), 0, 1)
        scar = (1-smooth(1.1, 3.9, np.hypot(px-20-5.6*u, py-336+15.6*u)))*smooth(75, 102, pz)
    cut = face*(1-smooth(.72, 1.35, tusk)) if s == 3 else 0.
    mouth = np.maximum(upper, lower)
    live = ((scar < .349) & (cut < .499) & (mouth < .0349)
            & ((face < .499) | (lip > 1.121))
            & ~((face > .499) & (x < .219) & (y > -.406) & (y < -.241)))
    skin = live & (ear < .499)

    # Same scaled longitude and recession as hm_hairline. Sample the
    # boundary on the actual cage, including the temporal hollow.
    az = np.arctan2(px/78, (pz-24)/96)
    a = abs(az)
    sy = (py-310)/99
    sy = sy/np.maximum(1e-8, np.hypot(sy, np.hypot(px/78, (pz-24)/96)))
    w, *amp = ((11, 3.6, 1.8, .85), (7.5, 2.1, 1, .5), (11.5, 3.6, 1.9, .85),
               (13, 4.8, 2.4, 1.1), (13.5, 3.2, 1.6, .8))[s]
    mid = (.51, .53, .45, .52, .55)[s]
    arch = (.091, .042, .105, .046, .072)[s]
    front = mid+arch*smooth(.015, .55, a)-.105*smooth(.57, 1.01, a)
    front += .015*np.sin(16*az+.7)+.012*np.cos(8*az-.5)
    if s == 0:
        front += smooth(.22, .65, a)*(.026*np.sin(11*az)+.014*np.sin(23*az+.8))
    side = -.045 if s == 1 else -.17
    nape = side+(-.49-side)*smooth(1.52, 2.47, a)
    hair = 99*(sy-front-(nape-front)*smooth(.91, 1.39, a))+scallop(80*az, *amp)-18*scar
    temple = smooth(.44, .89, x)*smooth(.06, .34, z)
    elder_temple = np.where((s == 4) & (temple > .25), 1.75*w, w)
    edge = smooth(-w, 1, hair)*(1-smooth(0, elder_temple, hair))
    socket = (x-.39)/.19
    bare = ((abs(socket) > 1.2) | (abs(y-.03-.009*socket) > .105)) & (hair < 0) & (y > -1.12)
    u = (x-.38)/.25
    brow = .211-.024*u-.040*u*u+.006*np.sin(33*q+.5)
    width = .043-.025*smooth(.18, 1, u)
    arch = (1-smooth(.007, width, abs(y-brow)))*(1-smooth(.19, .285, abs(x-.38)))
    brow_base = skin*arch*face*(1-scar)*(.72+.27*(np.sin(63*q+14*y)+.51*np.cos(114*q-32*y)))
    if s in (0, 1):
        # Reshape density strictly inside dg_zones.brow (>0) for fuller, lower,
        # straighter masculine brows matching s0/s1 target photos without
        # triggering dg_bake_strands rejections.
        dy = y-brow
        if s == 0:
            # Lower medial/mid-body onto the lower brow ridge and keep body evenly full.
            target_dy = (-0.010 - 0.008*smooth(.18, .36, x)
                         + 0.015*smooth(.42, .59, x))
            sigma_y = 0.020 - 0.005*smooth(.42, .60, x)
            span_w = (1.0 + 0.30*(1.-smooth(.14, .28, x))
                      + 0.38*smooth(.22, .38, x)*(1.-smooth(.38, .48, x))
                      + 0.22*smooth(.38, .58, x))
            grain = .78 + .22*(np.sin(63*q+14*y)+.51*np.cos(114*q-32*y))
        else:
            target_dy = (-0.009 - 0.007*smooth(.19, .37, x)
                         + 0.013*smooth(.43, .59, x))
            sigma_y = 0.021 - 0.005*smooth(.42, .60, x)
            span_w = (1.0 + 0.25*(1.-smooth(.15, .28, x))
                      + 0.32*smooth(.22, .38, x)*(1.-smooth(.38, .48, x))
                      + 0.20*smooth(.40, .58, x))
            grain = .80 + .20*(np.sin(63*q+14*y)+.51*np.cos(114*q-32*y))
        brow_w = skin*arch*face*(1-scar)*np.exp(-.5*((dy-target_dy)/sigma_y)**2)*span_w*grain
    else:
        brow_w = brow_base
    f_lo = -.8*w if s == 1 else -.5*w
    f_hi = (32, 52) if s == 1 else (8, 24)
    fade_temple = (1.+.85*temple) if s == 1 else 1.
    if s == 0:
        # Concentrate more scalp & baby roots into a textured anterior fringe
        # transition with broken azimuthal lock tufts instead of a uniform comb-back.
        fringe_env = smooth(.12, .58, z)*(1.-smooth(22., 48., hair))
        fringe_tufts = .42 + .58*smooth(-.45, .55, np.sin(24.*az+.4)+.62*np.cos(41.*az-1.15))
        baby_w = skin*edge*(.28+.72*smooth(-.5, .25, z)+1.15*temple
                            + 1.65*smooth(.22, .60, z)*fringe_tufts)
        scalp_w = smooth(-2., 14., hair)*(.38+.48*smooth(-.35, .45, z)+.32*temple
                                          + 1.85*fringe_env*fringe_tufts)
        fade_w = skin*smooth(f_lo, .5*w, hair)*(1-smooth(f_hi[0], f_hi[1], hair))*fade_temple
    elif s == 1:
        # Smooth out s1's temple/parietal fade and square up the anterior edge-up.
        front_edge = smooth(.25, .62, z)*(1.-smooth(6., 24., hair))
        temple_bridge = smooth(.38, .88, x)*smooth(-.10, .42, z)*(1.-smooth(28., 50., hair))
        baby_w = skin*edge*(.30+.70*smooth(-.5, .25, z)+1.15*temple+1.40*smooth(.25, .62, z))
        fade_w = (skin*smooth(f_lo, .5*w, hair)*(1-smooth(f_hi[0], f_hi[1], hair))
                  *(.85 + 1.35*temple_bridge + .95*front_edge + .55*temple))
        scalp_w = smooth(10., 28., hair)*(.55+.45*smooth(-.45, .35, z))
    elif s == 4:
        dz = pz-32.
        sweep = smooth(-66., -9., -dz)
        part_c = -12.*(1.-.62*sweep)+1.35*np.sin(.11*dz)+.62*np.cos(.31*dz)
        part_break = .52+.48*np.sin(.37*dz+1.1)
        part_gap = (1.-smooth(.6, 4.2, np.abs(px-part_c)))*smooth(-35., 25., dz)*part_break
        thin = .52+.48*smooth(-.6, .5, np.sin(.14*px+.09*dz)+.55*np.cos(.21*px-.17*dz))
        baby_w = skin*edge*(.32+.68*smooth(-.5, .25, z)+1.85*temple)
        fade_w = skin*smooth(f_lo, .5*w, hair)*(1-smooth(f_hi[0], f_hi[1], hair))*fade_temple
        scalp_w = smooth(-2., 12., hair)*(.50+.50*smooth(-.35, .45, z))*(1.-.55*part_gap)*thin*(1.-.30*temple)
    elif s == 2:
        baby_w = skin*edge*(.32+.68*smooth(-.5, .25, z)+1.15*temple)
        fade_w = skin*smooth(f_lo, .5*w, hair)*(1-smooth(f_hi[0], f_hi[1], hair))*fade_temple
        scalp_w = smooth(-2., 12., hair)*(.42+.58*smooth(-.35, .45, z)+.45*temple)
    else:
        baby_w = skin*edge*(.32+.68*smooth(-.5, .25, z)+1.15*temple)
        fade_w = skin*smooth(f_lo, .5*w, hair)*(1-smooth(f_hi[0], f_hi[1], hair))*fade_temple
        scalp_w = smooth(-2., 14., hair)*(.45+.55*smooth(-.35, .45, z)+.35*temple)
    result = {
        BABY: baby_w,
        FADE: fade_w,
        BROW: brow_w,
        SCALP: skin*scalp_w,
        VELLUS: live & (bare | (ear > .5)),
    }
    if s in (2, 4):
        return result

    rise = smooth(.24, .97, x)
    cheek = (-.56+.41*rise-(.055*np.sin(np.pi*rise) if s == 1 else 0.)
             + (.105*smooth(.10, .85, x)+.045*(1-smooth(.05, .35, x)) if s == 3 else 0.))
    depth = 110*(cheek-y)
    rear = -.18+.32*smooth(-.92, -.18, y)
    noise = scallop(80*q+55*y, 4.2, 2.1, 1.1)
    band = smooth(.24, .46, x)*smooth(.02, .28, z)*(1-smooth(12, 27, abs(depth)))
    arc = 80*np.arctan2(q, z)
    noise += band*(scallop(arc+.12*depth, 6.8, 3.3, 1.55)-noise)
    gaps = .58*np.sin(.29*arc+.22*depth)+.42*np.cos(.47*arc-.35*depth)
    ragged = band*(.35+.65*smooth(-.65, .68, gaps))
    jaw = np.minimum(np.minimum(depth, 110*(y+.992)), 79.2*(z-rear))+noise
    margin = np.minimum(lip-1.12, tusk-1) if s == 3 else lip-1.12
    lip_scale = 32. if s == 3 else 14.
    jaw += face*(np.minimum(jaw, lip_scale*margin)-jaw)-18*(smooth(.02, .18, mouth)+scar)
    width = (18 if s in (1, 3) else 14)+6*ragged
    fade = smooth(3.5*ragged if s == 1 else 0, width, jaw)
    tufts = 1.
    if s == 3:
        chin_core = (1-smooth(.16, .48, x))*smooth(-.92, -.62, y)*face
        raw_tufts = (.35+.65*smooth(-.3, .4, np.sin(q*21+y*8)+np.cos(y*17)))*(.34+.66*(1-smooth(-.86, -.28, y)))
        tufts = np.maximum(raw_tufts, .85*chin_core)
    if s == 0:
        chin_acc = 1.+1.05*(1-smooth(.16, .58, x))*smooth(-.54, -.82, y)
    elif s == 3:
        upper_chin = (1-smooth(.18, .48, x))*smooth(-.90, -.76, y)*(1-smooth(-.68, -.56, y))*face
        cheek_bridge = smooth(.18, .55, x)*smooth(-.75, -.42, y)*(1-smooth(-.40, -.25, y))*face
        chin_acc = 1.+2.2*upper_chin+.85*cheek_bridge
    else:
        chin_acc = 1.
    edge_cut = .36 if s == 3 else .56
    lip_y = y+.12*smooth(.22, .48, x)
    result[BEARD] = skin*fade*tufts*chin_acc*(1-edge_cut*ragged)
    stubble_env = smooth(-.28*width-4*ragged, 2., jaw)
    if s == 0:
        stubble_int = .72+.28*fade+(1.-fade)*(.28*(1.-.65*ragged))
        stubble_chin = 1.+.65*(1-smooth(.18, .55, x))*smooth(-.58, -.82, y)
        result[STUBBLE] = skin*stubble_env*stubble_int*stubble_chin*(1.-.42*ragged*(1.-fade))
    elif s == 3:
        upper_chin_s = (1-smooth(.18, .48, x))*smooth(-.88, -.74, y)*(1-smooth(-.67, -.56, y))*face
        result[STUBBLE] = skin*stubble_env*(.55+.45*fade+2.0*upper_chin_s)*(1.-.45*ragged*(1.-fade))
    else:
        result[STUBBLE] = skin*stubble_env*(.60+.40*fade)*(1.-.50*ragged*(1.-fade))
    result[LIP] = (skin*face*(1-smooth(.34, .54, x))*smooth(-.55, -.46, lip_y)
                   *(1-smooth(-.43, -.36, lip_y))*smooth(1.12, 1.36, lip)*(.55+.45*smooth(0, .08, x)))
    return result


def jaw_errors(s, p):
    """Replay dg_guide, hm_jaw_target and the GPU's 128 mm/rad selection metric."""
    def pcg(x):
        z = (x*747796405+2891336453) & 0xffffffff
        z = (((z >> ((z >> 28)+4)) ^ z)*277803737) & 0xffffffff
        return z ^ (z >> 22)

    first, lanes = (120, 24) if s == 0 else (108, 18)
    i = np.arange(144-first, dtype=np.int64)
    seed = pcg(i+first+725)
    y, z = [(pcg(seed+k) & 0xffffff)/16777216 for k in (1, 2)]
    lane = (2*(i % lanes)+1+.36*(y-.5))/lanes-1
    side = smooth(.12, 1., abs(lane))
    if s == 0:
        yaw, height = .43*lane, 206+5*side+5*z
    else:
        row = i//lanes
        yaw, height = 1.23*lane+.068*(row-.5), 199+row*11+side*15+8*y
    x, y, z = p.T
    error = (128*(np.arctan2(x, z-34)-yaw[:, None]))**2+(y-height[:, None])**2
    cost = error+.4*np.maximum(0, 78-np.hypot(x, z-34))
    return np.sqrt(error[i, cost.argmin(axis=1)])


def fit_groom(geom, topo, heroes):
    # A directory per subject/tier. Slots 0..7 follow the recipe, slot 8
    # selects vellus triangles. Offsets count u32 words, including the header.
    directory = np.zeros((5, 2, 9, 4), dtype='<u4')
    cursor = 4+directory.size
    chunks = []
    for s, recipe in enumerate(RECIPES):
        start = len(chunks)
        for tier in (0, 1):
            label = f"s{s} tier {tier}"
            corners = topo[tier][0].reshape(-1, 3, 4)
            ids = corners[:, :, 0].astype(int)
            mesh = geom[tier][s].reshape(-1, 3, 4).astype('<f4').astype(float)
            tri = mesh[:, (0, 2), :3].reshape(-1, 6)[ids]
            center = tri.mean(axis=1)
            a, b, c = tri[:, :, :3].transpose(1, 0, 2)
            area = np.linalg.norm(np.cross(b-a, c-a), axis=1)
            eligible = (corners[:, 0, 3] == 0) & (area > 1.e-7)
            fields = weights(s, center)
            audit = {}
            for slot, (kind, count) in [*enumerate(recipe), (8, (VELLUS, 16384))]:
                scale = 1 if kind == VELLUS else 128*area
                mass = np.rint(eligible*fields[kind]*scale).astype(np.int64).cumsum()
                total = int(mass[-1])
                if not 0 < total < 2**32:
                    raise ValueError(f"{label} family {kind} invalid CDF {total}")
                if kind == VELLUS:
                    count = min(count, total)
                j = np.arange(count)
                pick = np.floor((j+.5)*total/count).astype(np.int64)
                face = np.searchsorted(mass, pick, side="right")
                if kind == VELLUS:
                    packed = face
                else:
                    # Contract toward the certified centroid until the *decoded*
                    # bind is in the same domain, including scar and lip cuts.
                    uv = np.mod((j[:, None]+1)*[.75487767, .56984029]+.13*kind, 1)
                    uv = np.where(uv.sum(axis=1)[:, None] > 1, 1-uv, uv)
                    ab = np.rint(126*uv).astype(int)
                    for attempt in range(5):
                        pair = np.rint(ab*65535/126)/65535
                        bary = np.column_stack((1-pair.sum(axis=1), pair))
                        root = np.einsum("ij,ijk->ik", bary, tri[face])
                        bad = weights(s, root)[kind] <= 1.e-6
                        if not bad.any():
                            break
                        ab[bad] = 42 if attempt >= 3 else np.rint(.42*ab[bad]+.58*42)
                    else:
                        raise ValueError(f"{label} family {kind} rejected {bad.sum()} roots")
                    packed = face | (ab[:, 0] << 18) | (ab[:, 1] << 25)
                    if kind == BEARD and s in (0, 3):
                        error = jaw_errors(s, root[:, :3])
                        if not np.all(error <= 12):
                            raise ValueError(f"{label} jaw error {error.max():.3f} mm")
                        audit.update(jaw_count=len(error), jaw_max_mm=float(error.max()))
                directory[s, tier, slot] = cursor, count, total, kind
                chunks.append(packed.astype('<u4').tobytes())
                cursor += count
            audit["families"] = directory[s, tier].tolist()
            heroes[s]["tiers"][tier]["groom"] = audit
        # Charge both fitted tiers and their directory to each hero.
        data = directory[s].tobytes()+b''.join(chunks[start:])
        extra = len(gzip.compress(data, mtime=0))
        heroes[s]["groom_gzip_bytes"] = extra
        if heroes[s]["archive_bytes"] + extra + 16 >= 500*1024:
            raise ValueError(f"s{s} combined groom and hero archive over budget")
    header = np.array([0x44475231, 1, cursor, 0], dtype='<u4')
    return header.tobytes()+directory.tobytes()+b''.join(chunks)
