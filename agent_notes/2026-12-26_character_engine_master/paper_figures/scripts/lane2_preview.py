"""CPU contact sheet from the serialized neutral geometry. No GPU or image inputs.

Opaque depth comes from mesh triangles and closed eight-sided cores. Resolve all
64 or 8 individual strands per bundle, with major-axis strip filtering and depth-
weighted colour. Replay the baked Chiang LUT with the studio emitter settings.
The raster, skin and compositing are diagnostic approximations.
"""
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFont

from geometry_check import HEAD, HERE, TABLES, geometry, unit, dot
from visibility_check import projected_input
from shadow_check import deep_map
from scattering_check import mp


def f32(a):
    return np.asarray(a, dtype='f4')


def read(name):
    return np.fromfile(TABLES / (name + '.bin'), '<f4').reshape(-1, 4)


KEY = unit(f32([-.56, .46, .69]))
FILL = unit(f32([.76, .18, .62]))
RIM = unit(f32([.44, .36, -.82]))
EYE = f32([0, 287, 990])


def solids(d):
    p = read('Body')[:, :3]*10
    norm = read('Normals')[:, :3]
    tris = np.fromfile(TABLES / 'Faces.bin', '<u4').reshape(-1, 3)
    with np.load(HEAD, allow_pickle=False) as head:
        eyes = head['template_joint_positions'][[2, 3]]*1000
        mask = dict(zip(head['vertex_group_names'].astype(str), head['vertex_groups']))
    albedo = np.tile(f32([.488, .232, .145]), (len(p), 1))
    albedo *= 1.-read('Normals')[:,3:4]
    for group, color in [('ears', [.48, .18, .127]), ('mouth_sock', [.056, .013, .010]),
                         ('gums', [.117, .032, .020]), ('tongue', [.142, .038, .027]),
                         ('teeth', [.215, .176, .153]), ('lower_lip', [.42, .120, .095]),
                         ('upper_lip', [.323, .084, .070])]:
        albedo += mask[group][:, None]*(f32(color)-albedo)
    skin = np.column_stack([norm, albedo, np.zeros_like(p), mask['eyes']])

    # Ring and cap centroids. Carry the parallel-transported broad axis to every ring.
    ids = np.where(d['code'] == -2)[0]
    count, = np.unique(d['size'][ids])
    k = d['start'][ids, None] + np.arange(count)
    angle = np.arange(8)*np.pi/4
    t, n = d['tangent'][k], d['broad'][k]
    a = n[:, :, None]*np.cos(angle)[:, None]
    b = np.cross(t, n)[:, :, None]*np.sin(angle)[:, None]
    rings = d['points'][k, None, :]+d['radius'][k, None, None]*(a+.62*b)
    center = d['points'][k[:, [0, -1]]]
    core_p = np.concatenate([rings.reshape(len(k), -1, 3), center], axis=1)
    normal = np.concatenate([unit(a+b/.62).reshape(len(k), -1, 3), -t[:, :1], t[:, -1:]], axis=1)
    tangent = np.concatenate([np.repeat(t, 8, axis=1), t[:, [0, -1]]], axis=1)
    hair = np.concatenate([normal, np.zeros_like(normal), tangent, tangent[:, :, :1]*0], axis=2)
    quads = []
    for i in range(8):
        for j in range(count-1):
            u, v = 8*j+i, 8*j+(i+1)%8
            quads += [(u, v, u+8), (u+8, v, v+8)]
        u, v = i+(count-1)*8, (i+1)%8+(count-1)*8
        quads += [(8*count, i, (i+1)%8), (8*count+1, u, v)]
    base = len(p)+np.arange(len(k))[:, None, None]*core_p.shape[1]
    faces = np.concatenate([tris, (base+quads).reshape(-1, 3)]).astype('i4')
    return (f32(np.vstack([p, core_p.reshape(-1, 3)])), faces,
            f32(np.vstack([skin, hair.reshape(-1, skin.shape[1])])), eyes)


def fibres(d):
    """Expand transverse offsets in the same frame as H(theta,u), in mm."""
    offsets = np.fromfile(TABLES / 'FiberOffsets.bin', '<f4').reshape(256, 64, 2)
    regular = np.flatnonzero(d['code'] == -1)
    bundle = np.flatnonzero((d['code'] >= 0)&(d['code'] < 256))
    feather = np.flatnonzero(d['code'] >= 256)
    thin = np.fromfile(TABLES/'FeatherOffsets.bin','<f4').reshape(16,8,2)
    owner = np.r_[regular, np.repeat(bundle,64), np.repeat(feather,8)]
    xy = np.vstack([np.zeros((len(regular),2)), offsets[d['code'][bundle]].reshape(-1,2),
                    thin[d['code'][feather]-256].reshape(-1,2)])
    count = d['size'][owner]
    first = np.cumsum(count)-count
    index = np.repeat(np.arange(len(count)), count)
    k = np.arange(len(index)) + (d['start'][owner]-first)[index]
    n, t = d['broad'][k], d['tangent'][k]
    r = d['radius'][k]
    off = xy[index, 0:1]*n+xy[index, 1:2]*np.cross(t, n)
    points = d['points'][k]+r[:, None]*off
    radius = r*np.where(index < len(regular), 1., .035)
    spans = np.flatnonzero(index[:-1] == index[1:]).astype('i4')
    return f32(points), f32(radius), spans, k


class View:
    def __init__(self, w, h, axis, half, perspective):
        self.w, self.h = w, h
        self.scale = h/(2*half)
        self.perspective = perspective
        self.center = f32([0,287,40]) if perspective else f32([0,275,40])
        right = unit(np.cross(f32([0, 1, 0]), axis))
        self.basis = f32([right, np.cross(right, axis), axis]).T

    def project(self, pos):
        v = (pos-self.center) @ self.basis
        scale = self.scale*950/(950-v[:, 2]) if self.perspective else self.scale
        v[:, 0] = v[:, 0]*scale+(self.w-1)*.5
        v[:, 1] = v[:, 1]*scale+(self.h-1)*.5
        return v, scale


def runs(count):
    row = np.repeat(np.arange(len(count), dtype='i4'), count)
    return row, np.arange(len(row), dtype='i4')-(np.cumsum(count, dtype='i4')-count)[row]


def bary(abc, i, x, y):
    a, u, v = abc
    dx, dy = x.astype('f4')-a[i, 0], y.astype('f4')-a[i, 1]
    det = u[i, 0]*v[i, 1]-v[i, 0]*u[i, 1]
    inv = np.divide(1., det, out=np.zeros_like(det), where=abs(det)>1e-9)
    b = (dx*v[i, 1]-dy*v[i, 0])*inv
    c = (dy*u[i, 0]-dx*u[i, 1])*inv
    return 1.-b-c, b, c


def raster(view, pos, faces):
    q = view.project(pos)[0][faces]
    a = q[:, 0]
    abc = a, q[:, 1]-a, q[:, 2]-a
    lo = np.maximum(np.ceil(q[:, :, :2].min(1)).astype('i4'), 0)
    hi = np.minimum(np.floor(q[:, :, :2].max(1)).astype('i4'), np.int32([view.w-1, view.h-1]))
    w, h = np.maximum(0, hi-lo+1).T
    size = w*h
    valid = np.abs(abc[1][:, 0]*abc[2][:, 1]-abc[1][:, 1]*abc[2][:, 0])>1e-9
    size[~valid] = 0
    depth = np.full(view.h*view.w, -10000., 'f4')
    winner = np.full(depth.shape, -1, 'i4')
    # Bound even the batch containing unusually large neck triangles.
    cuts = np.searchsorted(size.cumsum(), np.arange(0, size.sum(), 200000), side='right')
    for start, stop in zip(cuts, np.r_[cuts[1:], len(faces)]):
        i, r = runs(size[start:stop])
        i += start
        x, y = lo[i, 0]+r%w[i], lo[i, 1]+r//w[i]
        u, v, t = bary(abc, i, x, y)
        inside = (u >= 0) & (v >= 0) & (t >= 0)
        at = (x+view.w*y)[inside]
        z = (u*q[i, 0, 2]+v*q[i, 1, 2]+t*q[i, 2, 2])[inside]
        np.maximum.at(depth, at, z)
        keep = z == depth[at]
        winner[at[keep]] = i[inside][keep]
    return depth, winner, abc


def strips(view, hair, depth):
    """Major-axis scan. Fractional end columns partition straight adjacent spans."""
    points, radii, spans = hair
    q, scale = view.project(points)
    r = radii*scale
    for offset in range(0, len(spans), 4096):
        j = spans[offset:offset+4096]
        a, b = q[j], q[j+1]
        swap = np.abs(b[:, 0]-a[:, 0]) < np.abs(b[:, 1]-a[:, 1])
        major = swap.astype('i4')
        idx = np.arange(len(j))
        x0, x1 = a[idx, major], b[idx, major]
        y0, y1 = a[idx, 1-major], b[idx, 1-major]
        first, last = np.minimum(x0, x1), np.maximum(x0, x1)
        base = np.floor(first+.5).astype('i4')
        size = np.floor(last+.5).astype('i4')-base+1
        i, m = runs(size)
        x = m+base[i]
        left = np.maximum(x.astype('f4')-.5, first[i])
        right = np.minimum(x.astype('f4')+.5, last[i])
        inv = np.divide(1., x1-x0, out=np.zeros_like(x0), where=(last-first)>1e-6)
        t = ((left+right)*.5-x0[i])*inv[i]
        y = y0[i]+(y1-y0)[i]*t
        z = a[i, 2]+(b[:, 2]-a[:, 2])[i]*t
        width = (r[j[i]]+t*(r[j+1]-r[j])[i])*np.hypot(1., (y1-y0)*inv)[i]
        extent = int(np.ceil(width.max()+.5))
        for delta in range(1-extent, 1+extent):
            row = np.floor(y).astype('i4')+delta
            center = row.astype('f4')-y
            alpha = (np.minimum(center+.5, width)-np.maximum(center-.5, -width))*(right-left)
            xx, yy = np.where(swap[i], row, x), np.where(swap[i], x, row)
            ids = np.flatnonzero((alpha > 0) & (xx >= 0) & (xx < view.w) & (yy >= 0) & (yy < view.h))
            pixel = xx[ids]+view.w*yy[ids]
            live = z[ids] > depth[pixel]
            ids = ids[live]
            yield pixel[live], z[ids], alpha[ids], i[ids]+offset


def key_shadow(pos,faces,d):
    view = View(512,512,KEY,260.,False)
    opaque = raster(view,pos,faces)[0]
    deep,stats = deep_map(projected_input(d),KEY)
    assert stats['cascade_mismatches']==0
    def visibility(p,n=None):
        q = view.project(p)[0]
        x,y,z = q.T
        x0,y0 = np.floor(x),np.floor(y)
        fx,fy = x-x0,y-y0
        sx,sy = 0.,0.
        if n is not None:
            plane = n@view.basis
            sx,sy = (plane[:,:2]*(520./512.)/np.maximum(.12,plane[:,2:3])).T
        total = np.zeros(len(p),'f4')
        for dx,dy in ((0,0),(1,0),(0,1),(1,1)):
            k = np.clip(x0.astype(int)+dx,0,511)+512*np.clip(y0.astype(int)+dy,0,511)
            w = (fx if dx else 1.-fx)*(fy if dy else 1.-fy)
            slope = sx*(dx-fx)+sy*(dy-fy)
            threshold = ((340.-z+slope-.055)*256.).astype(int)
            words = deep[k]
            tau = np.where((words[:,:3]>>14)<threshold[:,None],words[:,:3]&16383,0).sum(1)
            tau += np.where(words[:,3]<threshold,words[:,4],0)
            t = np.clip((z-opaque[k]-slope+1.35)/1.305,0,1)
            total += w*(t*t*(3-2*t))*np.exp(-tau/2047.)
        return total
    return visibility


def prelight(d,visibility):
    p,t = d['points'],d['tangent']
    start,size = d['start'],d['size']
    owner = np.repeat(np.arange(len(start)),size)
    tri = read('Body')[read('Roots')[::3,:3].astype(int),:3]
    n = unit(np.cross(tri[:,1]-tri[:,0],tri[:,2]-tri[:,0]))
    n *= np.sign(dot(n,t[start]))[:,None]
    seed = ((owner*2654435761 & 0xffffffff)>>16)/65535.
    u = (np.arange(len(t))-start[owner])/(size[owner]-1)
    pigment = np.where(size[owner]>6,.32+.62*seed,.18+.24*seed)*(.68+.32*u)
    dye = np.array([.085,.062,.048])+pigment[:,None]*[.775,.468,.292]
    horizon = .11*np.sqrt(np.maximum(0,dot(p-p[start[owner]],n[owner])))
    def access(direction,lo,hi):
        q = np.clip((n[owner]@direction+horizon-lo)/(hi-lo),0,1)
        return np.rint(255*q*q*(3-2*q))/255
    lut = read('HairChiangLUT').reshape(257,513,3,4)
    v = unit(EYE-p)
    so = np.clip(dot(t,v),-1,1)
    vo = v-t*so[:,None]
    co = np.minimum(1.,np.linalg.norm(vo,axis=1))
    def scattering(light):
        si = np.clip(t@light,-1,1)
        li = light-t*si[:,None]
        phi = np.arctan2(abs(dot(np.cross(vo,li),t)),dot(vo,li)+1e-16)
        x,y = phi*512/np.pi,co*256
        i,j = np.minimum(y.astype(int),255),np.minimum(x.astype(int),511)
        fx,fy = (x-j)[:,None,None],(y-i)[:,None,None]
        q = ((1.-fy)*((1.-fx)*lut[i,j]+fx*lut[i,j+1])+
                  fy*((1.-fx)*lut[i+1,j]+fx*lut[i+1,j+1]))
        m = mp(so[:,None],si[:,None])
        return m[:,0:1]*q[:,:,0]+dye*co[:,None]**2*np.einsum('ijk,ik->ij',q[:,:,1:],m[:,1:])
    table = read('DomeAlbedo')
    ii = np.minimum(255,(co*256).astype(int))
    frac = (co*256.-ii)[:,None]
    rho = (1.-frac)*table[ii]+frac*table[ii+1]
    sky = .115*np.array([.165,.195,.245])*(rho[:,3:4]+rho[:,:3]*dye)
    return f32(sky+np.pi*.58*np.array([2.95,2.66,2.34])*visibility(p)[:,None]*scattering(KEY)
               +np.pi*.32*np.array([.72,.88,1.12])*access(FILL,-.25,.22)[:,None]*scattering(FILL)
               +.30*.85*np.array([2.65,2.2,1.72])*access(RIM,-.18,.24)[:,None]*scattering(RIM))


def surface(view, mesh, depth, win, abc, visibility):
    p, faces, attrs, eyes = mesh
    y, x = np.ogrid[-1:1:complex(view.h), -1:1:complex(view.w)]
    backdrop = f32(.72-.27*y-.15*x*x)
    rgb = (backdrop[:, :, None]*f32([.42, .477, .519])).reshape(-1, 3)
    visible = np.flatnonzero(win >= 0)
    for start in range(0, len(visible), 100000):
        pix = visible[start:start+100000]
        i = win[pix]
        x, y = pix%view.w, pix//view.w
        w = np.stack(bary(abc, i, x, y), axis=1)
        pos = np.einsum('ij,ijk->ik', w, p[faces[i]])
        pack = np.einsum('ij,ijk->ik', w, attrs[faces[i]])
        n, albedo = unit(pack[:, :3]), pack[:, 3:6]
        v = unit(EYE-pos)
        # Horizon estimate from the depth image. The tangent plane removes
        # false occlusion on cheeks sloping away from the camera.
        ao = np.zeros(len(pix), 'f4')
        for dx, dy in ((4, 9), (-4, -9), (9, -4), (-9, 4), (26, 8), (-26, -8), (8, -26), (-8, 26)):
            near = np.clip(x+dx, 0, view.w-1)+view.w*np.clip(y+dy, 0, view.h-1)
            dz = (depth[near]-depth[pix])*view.scale
            horiz = n[:, 0]*dx-n[:, 1]*dy+n[:, 2]*dz
            ao += np.maximum(0, horiz)/np.sqrt(dx*dx+dy*dy+dz*dz)/(1+(dz/55)**2)
        shadow = visibility(pos+n*.28,n)
        half = np.einsum('ij,ij->i', n, unit(KEY+v))
        spec = np.maximum(half, 0)**42*.049
        eye = pack[:, 9] > .5
        glint = np.zeros(len(pix),'f4')
        if eye.any():
            delta = pos[eye]-eyes[(pos[eye, 0] < 0).astype(int)]
            radius = np.linalg.norm(delta[:, :2], axis=1)
            iris = np.clip((5.7-radius)*3., 0, 1)
            ring = np.clip((5.4-radius)*1.4, .25, 1)*np.clip((radius-1.8)*3, .03, 1)
            albedo[eye] = (f32([.55, .48, .405])*(1-iris[:, None])+
                           f32([.093, .085, .053])*(iris*ring)[:, None])
            spec[eye] = 1.75*np.maximum(0,dot(unit(delta),unit(v[eye]+KEY)))**540
            glint[eye] = .61*np.maximum(0,dot(unit(delta),unit(v[eye]+FILL)))**410
        key = np.maximum(0., (n @ KEY+.17)/1.17)*shadow
        fill = np.maximum(0., n @ FILL)
        rim = np.maximum(0., n @ RIM)
        irradiance = (f32([.158, .157, .18])+key[:, None]*f32([1.03, .94, .866])+
                      fill[:, None]*f32([.224, .267, .332])+rim[:, None]*f32([.805, .74, .69]))
        color = (albedo*irradiance+(spec*shadow+glint)[:, None])*np.exp(-ao*.26)[:, None]
        core = pack[:,9] < -.5
        color[core] = .54*pack[core,6:9]
        rgb[pix] = color
    return rgb


def portrait(d):
    view = View(1920, 2304, f32([0, 0, 1]), 168, True)
    mesh = solids(d)
    points,radii,spans,k = fibres(d)
    hair = points,radii,spans
    shadow = key_shadow(*mesh[:2],d)
    lit = prelight(d,shadow)
    rings = lit[:1152].reshape(96,12,3)
    per_vertex = np.concatenate((np.repeat(rings,8,axis=1),rings[:,[0,-1]]),axis=1)
    mesh[2][17821:,6:9] = per_vertex.reshape(-1,3)
    mesh[2][17821:,9] = -1
    depth, win, abc = raster(view, *mesh[:2])
    rgb = surface(view, mesh, depth, win, abc, shadow)
    color = .5*(lit[k[spans]]+lit[k[spans+1]])
    # Keep coverage separate from the colour proxy. Deeper fibres still close
    # holes, but a bright far highlight should not overpower a near dark hair.
    front = depth.copy()
    layers = []
    for px, z, alpha, idx in strips(view, hair, depth):
        np.maximum.at(front, px, z)
        layers.append((px, z, alpha, idx))
    acc = np.zeros((len(rgb), 5), 'f4')
    for px, z, a, idx in layers:
        tau = -np.log1p(-np.minimum(.999999, a))
        weight = tau*np.exp((z-front[px])*.65)
        np.add.at(acc[:, 0], px, tau)
        np.add.at(acc[:, 1], px, weight)
        for c in range(3):
            np.add.at(acc[:, 2+c], px, weight*color[idx, c])
    tr = np.exp(-acc[:, 0])
    rgb *= tr[:, None]
    rgb += acc[:, 2:]*((1-tr)/np.maximum(1e-8, acc[:, 1]))[:, None]
    rgb = np.clip(rgb/(1.+.43*rgb), 0, 1)**(1/2.2)
    return Image.fromarray((rgb.reshape(view.h, view.w, 3)*255+.5).astype('u1')), view


def sheet():
    stats, data = geometry()
    image, view = portrait(data)
    board = Image.new('RGB', (1600, 1280), '#151718')
    draw = ImageDraw.Draw(board)
    fonts = Path('/System/Library/Fonts/Supplemental')
    title = ImageFont.truetype(str(fonts/'Georgia.ttf'), 42)
    mono = ImageFont.truetype(str(fonts/'Andale Mono.ttf'), 18)
    draw.text((26, 24), 'Chestnut   /   Neutral groom study', '#f1e6d9', title)
    draw.text((1576, 29), 'CPU GEOMETRY PROOF', '#deb88c', mono, anchor='ra')
    draw.text((1576, 55), 'Chiang LUT   /   Approximate CPU raster', '#bdc2c6', mono, anchor='ra')
    board.paste(image.resize((960, 1152), Image.Resampling.LANCZOS), (24, 102))
    crops = [('01   Part and crown', [-11, 378, 75], 690),
             ('02   Brow and lid', [-30, 311, 112], 448),
             ('03   Cheek and jaw', [28, 218, 109], 590)]
    for j, (label, center, w) in enumerate(crops):
        x, y = view.project(f32([center]))[0][0, :2].round().astype(int)
        h = int(w*332/570)
        region = image.crop((x-w//2, y-h//2, x-w//2+w, y-h//2+h))
        board.paste(region.resize((570, 332), Image.Resampling.LANCZOS), (1006, 102+392*j))
        draw.text((1006, 448+392*j), label, '#ded3c8', mono)
    board.save(HERE/'groom_preview.webp', quality=95, method=6)
    print('CPU portrait from', stats['knot_count'], 'knots and', stats['mesh_triangles'], 'head triangles.')


if __name__ == '__main__':
    sheet()
