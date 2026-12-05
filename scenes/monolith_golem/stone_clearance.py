"""Bound the lowest rendered stone using its outer polytope and inner surface witnesses."""
from itertools import combinations
import re

import numpy as np

# Normals and limits are block_axis/block_limit in authored block coordinates.
PLANES = np.array([[1,0,0],[0,1,0],[0,0,1],[1,.63,0],[1,-.94,0],[0,1,.78],
                   [0,1,-.88],[1,0,.85],[1,0,-.75],[.86,1,1],[1,-.82,.89]])
LIMITS = np.array([.94,.92,.94,1.15,1.33,1.18,1.27,1.25,1.19,1.55,1.54])


def unit(v):
    return v / np.linalg.norm(v, axis=-1, keepdims=True)


def rotate(q, p):
    twice = 2*np.cross(q[..., :3],p)
    return p+q[..., 3:4]*twice+np.cross(q[..., :3],twice)


def product(a,b):
    return np.column_stack((a[:,3:]*b[:,:3]+b[:,3:]*a[:,:3]+np.cross(a[:,:3],b[:,:3]),
                            (a[:,3]*b[:,3]-(a[:,:3]*b[:,:3]).sum(axis=1))))


def convex_vertices():
    coeff = np.concatenate([PLANES,-PLANES])
    bounds = np.tile(LIMITS,2)
    triples = np.array(list(combinations(range(len(bounds)),3)))
    planes = coeff[triples]
    ok = abs(np.linalg.det(planes)) > 1e-8
    verts = np.linalg.solve(planes[ok],bounds[triples[ok]][...,None])[...,0]
    return np.unique(verts[(verts@coeff.T <= bounds+1e-7).all(axis=1)].round(9),axis=0)


def slab_field(local,radii):
    # The four max groups and their rounded joins mirror block_combine.
    lengths = np.linalg.norm(PLANES / radii,axis=1)
    plane = (abs((local/radii) @ PLANES.T)-LIMITS)/lengths
    k = 0.13*radii.min()
    def smax(a,b):
        return np.maximum(a,b)+np.maximum(k-abs(a-b),0)**2/(4*k)
    rounded = smax(smax(plane[..., :3].max(axis=-1),plane[..., 3:7].max(axis=-1)),
                   smax(plane[..., 7:9].max(axis=-1),plane[..., 9:].max(axis=-1)))
    return np.maximum(rounded,np.linalg.norm(local,axis=-1)-1.20*radii.max())


def rounded_vertices(vertices, radii):
    # Each ray yields a witness inside the same rounded block used for camera and shadow.
    lo,hi = np.zeros(len(vertices)),np.ones(len(vertices))
    for _ in range(24):
        mid = 0.5*(lo+hi)
        inside = slab_field((vertices*radii)*mid[:,None],radii) <= 0
        lo,hi = np.where(inside,mid,lo),np.where(inside,hi,mid)
    return vertices*lo[:,None]


def upright_support(vertices, basis, radii):
    """Minimize y over outer tangent planes. Every retained vertex bounds the convex rock."""
    normals = (PLANES / radii) @ basis.T
    norms = np.linalg.norm(normals,axis=1)
    planes = normals/norms[:,None]
    heights = LIMITS/norms
    cuts = np.concatenate([planes,-planes])
    bounds = np.tile(heights,2)
    poly = (vertices*radii)@basis.T
    k = 0.13*radii.min()
    def blend(a,b):
        w = np.clip(0.5+0.5*(a[0]-b[0])/k,0.,1.)
        return w*a[0]+(1-w)*b[0]+k*w*(1-w),w*a[1]+(1-w)*b[1]
    for _ in range(24):
        v = poly[poly[:,1].argmin()]
        dots = planes@v
        limits = abs(dots)-heights
        group = []
        for a,b in ((0,3),(3,7),(7,9),(9,11)):
            i = a+limits[a:b].argmax()
            group.append((limits[i],np.sign(dots[i])*planes[i]))
        d,grad = blend(blend(*group[:2]),blend(*group[2:]))
        if np.linalg.norm(v)-1.20*radii.max()>d:
            d,grad = np.linalg.norm(v)-1.20*radii.max(),unit(v)
        if d<1e-7:
            break
        limit = grad@v-d+1e-9
        pairs = np.array(list(combinations(range(len(bounds)),2)))
        lhs = np.concatenate([cuts[pairs],np.broadcast_to(grad,(len(pairs),1,3))],axis=1)
        good = abs(np.linalg.det(lhs))>1e-8
        rhs = np.column_stack((bounds[pairs],np.full(len(pairs),limit)))
        new = np.linalg.solve(lhs[good],rhs[good,:,None])[:,:,0]
        poly = np.concatenate([poly[poly@grad<=limit+1e-10],new[(new@cuts.T<=bounds+1e-9).all(axis=1)]])
        cuts = np.vstack([cuts,grad])
        bounds = np.append(bounds,limit)
    return poly[:,1].min()-1e-7


def floor_audit(keys, scene):
    layout = (scene/"main.loft").read_text().split("fn slab_layout(")[1].split("fn ray_eye(")[0]
    rows = [list(map(float,re.findall(r"-?\d+(?:\.\d+)?",row))) for row in re.findall(r"slab_row\(column,([^\n]+?)\)",layout)]
    stones = np.asarray(rows).reshape(65,3,4)
    src = (scene/"motion_rig.wgsl").read_text()
    # The bind skeleton is explicit so independent reconstruction can also catch a row assignment error.
    bind = np.array([[[-1.19,2.48,-.02],[-1.43,1.49,.09],[-1.49,.45,.72]],
                     [[1.19,2.34,-.02],[1.43,1.49,.35],[1.49,.45,.98]],
                     [[-.62,1.06,-.52],[-.84,.70,-.14],[-.77,.225,-.63]],
                     [[.62,1.06,-.52],[.84,.70,-.14],[.77,.225,-.63]]])
    hips = np.array([float(a) for a in re.search(r'const HIPS = vec3f\(([^)]+)',src)[1].split(",")])
    verts = convex_vertices()
    signed = np.concatenate([PLANES,-PLANES])
    faces = np.isclose(verts@signed.T,np.tile(LIMITS,2))
    # A rounded contact commonly falls along an edge, between its two corner witnesses.
    edges = [(a,b) for a,b in combinations(range(len(verts)),2) if (faces[a]&faces[b]).sum()>=2]
    samples = np.concatenate([verts, [verts[faces[:,j]].mean(axis=0) for j in range(22) if faces[:,j].any()],
                              [verts[a]+f*(verts[b]-verts[a]) for a,b in edges for f in (0.25,0.5,0.75)]])
    lower,upper = [],[]
    knuckle_drifts = []
    impacts = np.flatnonzero(keys[:,28,2])
    strike_ticks = [np.arange(n-8,n+9) for n in impacts]
    hands = [[] for n in impacts]
    ribs = []
    for idx,(ctr,axis,size) in enumerate(stones):
        center,y,radii = ctr[:3],unit(axis[:3]),size[:3]
        z = unit(np.cross([1.,0.,0.],y))
        basis = np.column_stack((np.cross(y,z),y,z))
        pivot,at,q = hips,keys[:,2,:3],keys[:,3]
        if idx == 1:
            at=at+(keys[:,0,:3]-at)*(0.44*keys[:,31,1:2])
        if idx == 0:
            at,q = keys[:,0,:3],keys[:,1]
        if idx >= 15:
            i = idx-25 if idx>=40 else idx
            limb = int(idx>=40) + 2*int(i>=33)
            j = 8+limb*5
            a,b,c = bind[limb]
            sa,sb,sc = (keys[:,j+n,:3] for n in range(3))
            parent = keys[:,1 if i>=33 else 3]
            if i<17:
                pivot,at,q = a,sa,parent
            elif 21<=i<33 or i>=36:
                pivot,at,q = c,sc,keys[:,j+4]
            else:
                first = i<19 or 33<=i<35
                pivot,at = (a,sa) if first else (b,sb)
                if i==34:
                    at = at+0.15*unit(sa-sb)
                old = rotate(parent,unit((b-a) if first else (c-b)))
                new = unit((sb-sa) if first else (sc-sb))
                swing = unit(np.column_stack((np.cross(old,new),1+(old*new).sum(axis=1))))
                q = product(swing,parent)
        if 23<=idx<=32 or 48<=idx<=57:
            first = 48 if idx>=48 else 23
            digit, distal = divmod(idx-first,2)
            joint = stones[idx-distal,0,:3]-np.array([0.,-0.025,0.12])
            angle = [0.43,0.14,-0.15,-0.46,0.53][digit]*(-1 if idx>=48 else 1)*keys[:,31,0]
            at = at+rotate(q,joint-pivot)
            pivot = joint
            zero = np.zeros(len(keys))
            q = product(q,np.column_stack([zero,np.sin(angle/2),zero,np.cos(angle/2)]))
            if distal:
                # Track the actual terminal stone's lowest bind-space surface witness.
                surface = (rounded_vertices(samples,radii)*radii)@basis.T
                local = center-pivot+surface[surface[:,1].argmin()]
                world = at+rotate(q,local)
                planted = np.flatnonzero(keys[:,j,3]>0.5)
                spans = np.split(planted,np.flatnonzero(np.diff(planted)!=1)+1)
                drift = max(np.linalg.norm(world[r]-world[r[0]],axis=1).max() for r in spans if len(r))
                knuckle_drifts.append({"stone":idx,"max_world_drift_m":float(drift)})
        local_up = rotate(q*np.array([-1.,-1.,-1.,1.]),np.array([0.,1.,0.]))
        center_y = at[:,1]+(local_up*(center-pivot)).sum(axis=1)
        proj = (local_up@basis)*radii
        outer = (proj@verts.T).min(axis=1)
        if (center_y+outer).min()<0.02:
            upright = upright_support(verts,basis,radii)
            # Certificate for a nearly upright sole, with the sphere radius bounding tilt.
            bound = local_up[:,1]*upright-1.20*radii.max()*np.linalg.norm(local_up[:,[0,2]],axis=1)
            outer = np.where(local_up[:,1]>=0,np.maximum(outer,bound),outer)
        lower.append(center_y+outer)
        witnesses = rounded_vertices(verts,radii)
        upper.append(center_y+(proj@witnesses.T).min(axis=1))
        if idx==3 or 9<=idx<15:
            ribs.append((center,basis,radii))
        if 21<=idx<33 or 46<=idx<58:
            local = center-pivot+(rounded_vertices(samples,radii)*radii)@basis.T
            for beat,ticks in enumerate(strike_ticks):
                if (idx>=46) != (beat==1):
                    continue
                world = at[ticks,None,:]+rotate(q[ticks,None,:],local)
                inverse = keys[ticks,3]*np.array([-1.,-1.,-1.,1.])
                hands[beat].append(hips+rotate(inverse[:,None,:],world-keys[ticks,2,None,:3]))
    strikes = []
    for impact,ticks,fingers in zip(impacts,strike_ticks,hands):
        cloud = np.concatenate(fingers,axis=1)
        contact = np.minimum.reduce([slab_field((cloud-center)@basis,radii).min(axis=1)
                                     for center,basis,radii in ribs])
        strikes.append({"impact_tick":int(impact),"at_impact_field_m":float(contact[ticks==impact][0]),
                        "minimum_field_m":float(contact.min()),"minimum_tick":int(ticks[contact.argmin()])})

    lo,hi = np.array(lower),np.array(upper)
    def minimum(grid):
        part,tick = np.unravel_index(np.argmin(grid),grid.shape)
        return {"y_m":float(grid[part,tick]),"stone":int(part),"tick":int(tick)}
    return {"reference":"world y=0; flat dais top is -0.002 m", "lower_bound":minimum(lo),
            "inner_witness":minimum(hi),"terminal_knuckle_witnesses":knuckle_drifts,
            "strike_witnesses":strikes, "strike_test":"minimum chest-local sternum/rib field at interior hand witnesses; negative proves overlap", "witnesses_below_dais":[int(i) for i in np.flatnonzero(hi.min(axis=1)<-0.002)],
            "lowest_per_stone":[{"stone":i,"lower_y_m":float(min(lo[i])),"witness_y_m":float(min(hi[i]))}
                                for i in range(65)]}
