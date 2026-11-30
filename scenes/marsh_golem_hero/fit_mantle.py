"""Fit the approved sculpt's blade cross sections to Loft sheet guides.

uv run --with numpy --with embreex fit_mantle.py .build/polish/marsh.mesh .build/look/marsh.mesh
The packed endpoints store ambient accessibility and visibility to the fixed key and moon.
"""
import argparse
from pathlib import Path
import numpy as np
from transfer import Visibility,unit

def components(faces):
    order = np.argsort(faces.min(1), kind="stable")
    faces = faces[order]
    low, high = faces.min(1), faces.max(1)
    ends = np.flatnonzero(np.maximum.accumulate(high)[:-1] < np.minimum.accumulate(low[::-1])[::-1][1:]) + 1
    for part in np.split(np.arange(len(faces)), ends):
        first = faces[part[np.argmin(order[part])]]
        yield low[part].min(), high[part].max()+1, first[2]-first[0]

def point(p):
    q = np.rint((p+[4,1,4])*[1023/8,1023/7,1023/8]).astype(int)
    if np.any((q<0)|(q>1023)):
        raise ValueError(f"Guide outside quantization box: {p}")
    return int(q[0] | q[1]<<10 | q[2]<<20)

def edge(lateral):
    w = np.linalg.norm(lateral)
    direction = np.rint(127*lateral/max(w,1e-8)).astype(int) & 255
    return int(direction[0] | direction[1]<<8 | direction[2]<<16 | np.clip(round(w*640),1,255)<<24)

def extract(path, original):
    with path.open('rb') as src:
        nv,nf = np.fromfile(src,'<i4',2)
        verts = np.fromfile(src,'<f4',9*nv).reshape(-1,9)
        faces = np.fromfile(src,'<i4',4*nf).reshape(-1,4)
    # Export's +Z up -> Loft +Y up. This rotation preserves winding.
    pos = verts[:,[0,2,1]] * [1,1,-1]
    visibility=Visibility(verts,faces)
    groups = [[],[],[]]
    hairs=[[],[]]
    for source,base_layer in [(path,False),(original,True)]:
        if base_layer:
            with source.open('rb') as stream:
                nv,nf=np.fromfile(stream,'<i4',2)
                verts=np.fromfile(stream,'<f4',9*nv).reshape(-1,9)
                faces=np.fromfile(stream,'<i4',4*nf).reshape(-1,4)
            pos=verts[:,[0,2,1]]*[1,1,-1]
        for mat in ((4,5) if base_layer else (4,)):
            for lo,hi,k in components(faces[faces[:,3]==mat,:3]):
                if k<3 or (hi-lo)%k or (hi-lo)//k<3:
                    continue
                rings = pos[lo:hi].reshape(-1,k,3)
                center = rings.mean(1)
                span = np.linalg.norm(np.diff(center,axis=0),axis=1).sum()
                # The polished open blades run margin-to-margin. Older closed vanes use
                # opposite sides of the ring for the widest chord.
                left = rings[:,0]
                right = rings[:,-1] if k==5 and mat==4 else rings[:,np.linalg.norm(rings[len(rings)//2]-left[len(rings)//2],axis=1).argmax()]
                lateral = 0.5*(right-left)
                widths = np.linalg.norm(lateral,axis=1)
                if mat==4 and base_layer and span<0.085: continue
                if widths.max()<0.001:
                    continue
                t = np.linspace(0,1,len(center))
                stations = np.array([0,1/3,2/3,1])
                points = np.column_stack([np.interp(stations,t,c) for c in center.T])
                # Catmull interpolation on interpolating stations keeps the data bounded.
                a,b = [int(round(f*(len(t)-1))) for f in (0.32,0.69)]
                row = [point(p) for p in points]+[edge(lateral[a]),edge(lateral[b])]
                coord=center[[a,b]]
                norm=unit(np.cross(lateral[a],center[min(a+1,len(center)-1)]-center[a]))
                # Use the exposed side of the leaf for the source's fixed-light visibility.
                away=coord-np.array([0.7,3.1,0.35])
                if norm@away[0]<0: norm=-norm
                group=hairs[int(span<0.23)] if mat==5 else groups[0 if span>0.28 else 1 if span>0.085 else 2]
                # Preserve pigment from the source tract. RGB565 occupies the two spare
                # bits of each station plus the high byte of the tip transfer.
                color=np.clip(verts[lo:hi,6:9].mean(0),0,1)
                rr,gg,bb=np.rint(color*[31,63,31]).astype(int)
                pigment=int(rr|gg<<5|bb<<11)
                for k in range(4): row[k]|=((pigment>>(2*k))&3)<<30
                group.append((row,coord,norm,base_layer,pigment))
    rng=np.random.default_rng(31906)
    selected=[]
    for group,limit in zip(groups,(2300,3700,1450)):
        indices=np.sort(rng.choice(len(group),min(limit,len(group)),replace=False))
        selected.extend(group[i] for i in indices)
    leaf_count=len(selected)
    for group in hairs:
        selected.extend(group)
    rows,positions,normals,layers,pigments=zip(*selected)
    def z_up(a): return np.array(a)[:,[0,2,1]]*[1,-1,1]
    points=np.array(positions)
    transfer=visibility.sample(z_up(points[:,0,:]),z_up(normals))
    tips=visibility.sample(z_up(points[:,1,:]),z_up(normals))
    def pack(tr):
        return int(tr[0]|tr[1]<<8|tr[2]<<16)
    return [row+[pack(tr)|(int(layer)<<24),pack(tip)|((pigment>>8)<<24)] for row,tr,tip,layer,pigment in zip(rows,transfer,tips,layers,pigments)],leaf_count

def write(path,rows,leaf_count):
    with path.open('w') as out:
        out.write('// Generated by fit_mantle.py from the polished sculpture. Four stations and two signed width vectors per blade.\n')
        for name,sl,ty in [('tracts',slice(0,4),'vec4u'),('widths',slice(4,8),'vec4u')]:
            out.write(f'const {name} = array<{ty},{len(rows)}>(\n')
            for row in rows:
                out.write('  '+ty+'('+','.join(f'0x{x:08x}u' for x in row[sl])+'),\n')
            out.write(');\n')
        out.write(f'const GUIDE_COUNT = {len(rows)}u;\nconst LEAF_COUNT = {leaf_count}u;\n')

if __name__ == '__main__':
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('mesh',type=Path)
    parser.add_argument('original',type=Path,help='The original hero mesh before the macro leaf polish')
    args=parser.parse_args()
    rows,leaf_count=extract(args.mesh,args.original)
    write(Path(__file__).with_name('tracts.wgsl'),rows,leaf_count)
    print(f'{leaf_count} leaf guides, {len(rows)-leaf_count} moss fibre guides')
