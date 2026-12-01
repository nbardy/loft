// SPDX-License-Identifier: Apache-2.0
// Include this fragment for closest-hit and shadow queries. Buffers are shared by
// build and traversal. Rays use an open t interval. A miss has id = INVALID.
const INVALID = 0xffffffffu;
const LEAF = 0x80000000u;
struct Ray { origin:vec3f, near:f32, direction:vec3f, far:f32 }
struct Hit { position:vec3f, t:f32, geometric:vec3f, instance_id:u32,
             shading:vec3f, blas_id:u32, uv:vec2f, material_seed:u32 }
struct Bounds { lo:vec3f, a:u32, hi:vec3f, b:u32 }
struct Instance { q:vec4f, translation:vec3f, blas:u32, scale:vec3f, seed:u32,
                  inverse_scale:vec3f, pad:u32, box:Bounds }
// XYZ positions + packed UVs in W. Three octahedral vertex normals in words.
struct Triangle { a:vec3f, uv0:u32, b:vec3f, uv1:u32, c:vec3f, uv2:u32, normals:vec4u }
@group(1) @binding(0) var<storage,read_write> TlasInstances:array<Instance>;
@group(1) @binding(1) var<storage,read_write> BlasPrototypes:array<vec4u>;
@group(1) @binding(2) var<storage,read_write> BlasTriangles:array<Triangle>;
@group(1) @binding(3) var<storage,read_write> BlasNodes:array<Bounds>;
@group(1) @binding(4) var<storage,read_write> TlasNodes:array<Bounds>;
@group(1) @binding(5) var<storage,read_write> TlasKeys:array<vec2u>;
@group(1) @binding(6) var<storage,read_write> TlasBins:array<u32>;
@group(1) @binding(7) var<storage,read_write> TlasReady:array<u32>;
@group(2) @binding(0) var<storage,read_write> TlasDomain:array<vec4f>;

fn empty_box()->Bounds {return Bounds(vec3f(1e30),0u,vec3f(-1e30),0u);}
fn joined(a:Bounds,b:Bounds)->Bounds {return Bounds(min(a.lo,b.lo),0u,max(a.hi,b.hi),0u);}
fn rotate_q(q:vec4f,v:vec3f)->vec3f {return v+2.*cross(q.xyz,cross(q.xyz,v)+q.w*v);}
// Nonzero signed scale, unit quaternion. M = T R S, inverse = S^-1 R^T T^-1.
fn instance_of(p:vec3f,q:vec4f,s:vec3f,proto:u32,seed:u32)->Instance {
    return Instance(q,p,proto,s,seed,1./s,0u,empty_box());
}
fn world_box(p:vec3f,q:vec4f,s:vec3f,b:Bounds)->Bounds {
    let c=p+rotate_q(q,.5*(b.hi+b.lo)*s);
    let e=.5*(b.hi-b.lo)*abs(s);
    let r=abs(rotate_q(q,vec3f(e.x,0,0)))+abs(rotate_q(q,vec3f(0,e.y,0)))+abs(rotate_q(q,vec3f(0,0,e.z)));
    let pad=2e-6*(vec3f(1)+abs(c)+r);
    return Bounds(c-r-pad,0u,c+r+pad,0u);
}
fn oct_fold(p:vec2f)->vec2f {return (1.-abs(p.yx))*select(vec2f(-1),vec2f(1),p>=vec2f(0));}
fn pack_normal(n:vec3f)->u32 {
    let p=n/(abs(n.x)+abs(n.y)+abs(n.z));
    return pack2x16snorm(select(p.xy,oct_fold(p.xy),p.z<0.));
}
fn normal_of(k:u32)->vec3f {
    let p=unpack2x16snorm(k); let z=1.-abs(p.x)-abs(p.y);
    return normalize(vec3f(select(p,oct_fold(p),z<0.),z));
}
@compute @workgroup_size(32) fn build_blas(@builtin(global_invocation_id) gid:vec3u) {
    if TlasReady[0]!=0u || gid.x>=arrayLength(&BlasPrototypes) {return;}
    let p=BlasPrototypes[gid.x];
    for(var j=2u*p.w-1u;j>0u;j--){
        var b=empty_box();
        if j>=p.w {
            let start=4u*(j-p.w);
            for(var i=start;i<min(start+4u,p.y);i++) {
                let t=BlasTriangles[p.x+i];
                b=joined(b,Bounds(min(t.a,min(t.b,t.c)),0u,max(t.a,max(t.b,t.c)),0u));
            }
            b.a=LEAF|min(start,p.y); b.b=min(start+4u,p.y);
        } else { b=joined(BlasNodes[p.z+2u*j],BlasNodes[p.z+2u*j+1u]); }
        BlasNodes[p.z+j]=b;
    }
}
fn spread_bits(x:u32)->u32 {
    var v=(x|(x<<16u))&0x030000ffu;
    v=(v|(v<<8u))&0x0300f00fu;
    v=(v|(v<<4u))&0x030c30c3u;
    return (v|(v<<2u))&0x09249249u;
}
@compute @workgroup_size(64) fn morton_keys(@builtin(global_invocation_id) gid:vec3u) {
    let i=gid.x;
    if TlasReady[0]!=0u || i>=arrayLength(&TlasInstances) {return;}
    let ins=TlasInstances[i]; let proto=BlasPrototypes[ins.blas];
    let b=world_box(ins.translation,ins.q,ins.scale,BlasNodes[proto.z+1u]);
    TlasInstances[i].box=b;
    TlasKeys[i]=vec2u(morton_of(b),i);
}
fn morton_of(b:Bounds)->u32 {
    let lo=TlasDomain[0].xyz;
    let p=vec3u(clamp((.5*(b.hi+b.lo)-lo)/(TlasDomain[1].xyz-lo)*1024.,vec3f(0),vec3f(1023)));
    return spread_bits(p.x)|(spread_bits(p.y)<<1u)|(spread_bits(p.z)<<2u);
}
// Stable 6-bit LSD radix sort. One workgroup owns the build-time key stream,
// so a storageBarrier suffices between digits. Contiguous lane ranges define
// a deterministic tie order, including when every centroid lands in one cell.
var<workgroup> totals:array<u32,64>;
var<workgroup> bases:array<u32,64>;
@compute @workgroup_size(256) fn sort_morton(@builtin(local_invocation_index) lane:u32) {
    let n=arrayLength(&TlasKeys)/2u; let per_lane=(n+255u)/256u;
    let first=lane*per_lane; let last=min(n,first+per_lane);
    // Broadcast the immutable dispatch guard so barriers remain uniform.
    if lane==0u {totals[0]=TlasReady[0];}
    if workgroupUniformLoad(&totals[0])!=0u {return;}
    for(var digit=0u;digit<5u;digit++){
        let src=(digit&1u)*n; let shift=digit*6u;
        var offsets:array<u32,64>;
        for(var i=first;i<last;i++){offsets[(TlasKeys[src+i].x>>shift)&63u]++;}
        for(var k=0u;k<64u;k++){TlasBins[lane*64u+k]=offsets[k];}
        storageBarrier();
        if lane<64u {
            var sum=0u;
            for(var j=lane;j<16384u;j+=64u){
                let count=TlasBins[j];TlasBins[j]=sum;sum+=count;
            }
            totals[lane]=sum;
        }
        workgroupBarrier();storageBarrier();
        if lane<64u {
            var sum=0u;
            for(var j=0u;j<lane;j++){sum+=totals[j];}
            bases[lane]=sum;
        }
        workgroupBarrier();
        for(var k=0u;k<64u;k++){offsets[k]=bases[k]+TlasBins[lane*64u+k];}
        for(var i=first;i<last;i++){
            let pair=TlasKeys[src+i];let k=(pair.x>>shift)&63u;
            TlasKeys[n-src+offsets[k]]=pair; offsets[k]++;
        }
        storageBarrier();
    }
}
fn sorted_key(rank:u32)->vec2u {return TlasKeys[arrayLength(&TlasKeys)/2u+rank];}
@compute @workgroup_size(64) fn build_leaves(@builtin(global_invocation_id) gid:vec3u) {
    let n=arrayLength(&TlasInstances); let leaves=(n+3u)/4u; let i=gid.x;
    if TlasReady[0]!=0u || i>=leaves {return;}
    var b=empty_box();
    for(var j=i*4u;j<min(n,4u*i+4u);j++){b=joined(b,TlasInstances[sorted_key(j).y].box);}
    b.a=LEAF|(4u*i); b.b=min(n,4u*i+4u); TlasNodes[leaves-1u+i]=b;
}
// Karras (HPG 2012), binary radix tree. Extend equal Morton keys by sorted
// rank. Each internal node writes only its own box, using finished leaf boxes.
fn prefix(i:i32,j:i32,count:i32)->i32 {
    if j<0 || j>=count {return -1;}
    let x=sorted_key(u32(i)*4u).x^sorted_key(u32(j)*4u).x;
    if x==0u {return 32+i32(countLeadingZeros(u32(i^j)));}
    return i32(countLeadingZeros(x));
}
@compute @workgroup_size(64) fn link_radix(@builtin(global_invocation_id) gid:vec3u) {
    let count=i32(arrayLength(&TlasNodes)/2u); let i=i32(gid.x);
    if TlasReady[0]!=0u || i>=count-1 {return;}
    let dir=select(-1,1,prefix(i,i+1,count)>prefix(i,i-1,count));
    let threshold=prefix(i,i-dir,count);
    var end=2;
    while prefix(i,i+end*dir,count)>threshold {end*=2;}
    var len=0;
    for(var step=end/2;step>0;step/=2){if prefix(i,i+(len+step)*dir,count)>threshold {len+=step;}}
    let j=i+len*dir; let first=min(i,j); let last=max(i,j);
    let depth=prefix(first,last,count);
    var split=first; var upper=last;
    while upper-split>1 {
        let mid=(upper+split)/2;
        if prefix(first,mid,count)>depth {split=mid;}else{upper=mid;}
    }
    var b=empty_box();
    for(var k=first;k<=last;k++){b=joined(b,TlasNodes[count-1+k]);}
    b.a=u32(select(split,count-1+split,split==first));
    b.b=u32(select(split+1,count+split,split+1==last));
    TlasNodes[i]=b;
}
@compute @workgroup_size(1) fn publish() { TlasReady[0]=1u; }

struct Slabs { inv:vec3f, parallel:vec3<bool> }
fn slabs(d:vec3f)->Slabs {
    let parallel=d==vec3f(0);
    return Slabs(1./select(d,vec3f(1),parallel),parallel);
}
fn entry_t(ray:Ray,s:Slabs,b:Bounds,limit:f32)->f32 {
    if any(s.parallel & ((ray.origin<b.lo)|(ray.origin>b.hi))) {return 1e30;}
    let a=(b.lo-ray.origin)*s.inv; let c=(b.hi-ray.origin)*s.inv;
    let low=select(min(a,c),vec3f(-1e30),s.parallel);
    let high=select(max(a,c),vec3f(1e30),s.parallel);
    let t=max(ray.near,max(low.x,max(low.y,low.z)));
    return select(1e30,t,t<=min(limit,min(high.x,min(high.y,high.z))));
}
fn miss(ray:Ray)->Hit {return Hit(vec3f(0),ray.far,vec3f(0),INVALID,vec3f(0),INVALID,vec2f(0),0u);}
// Möller–Trumbore, two-sided; barycentrics remain valid through affine transforms.
fn triangle_t(r:Ray,tr:Triangle,limit:f32)->vec3f {
    let ab=tr.b-tr.a; let ac=tr.c-tr.a; let p=cross(r.direction,ac); let det=dot(ab,p);
    if det==0. {return vec3f(-1);}
    let s=r.origin-tr.a; let u=dot(s,p)/det; let q=cross(s,ab); let v=dot(r.direction,q)/det;
    let t=dot(ac,q)/det;
    if u<0. || v<0. || u+v>1. || t<=r.near || t>=limit {return vec3f(-1);}
    return vec3f(t,u,v);
}
fn blas_hit(world:Ray,id:u32,h:ptr<function,Hit>,any_hit:bool)->bool {
    let ins=TlasInstances[id]; let inv=vec4f(-ins.q.xyz,ins.q.w);
    // Leave direction unnormalized: the local intersection parameter is world t.
    let r=Ray(rotate_q(inv,world.origin-ins.translation)*ins.inverse_scale,world.near,
              rotate_q(inv,world.direction)*ins.inverse_scale,(*h).t);
    let s=slabs(r.direction); let proto=BlasPrototypes[ins.blas]; var j=1u;
    var accepted=false;
    while j!=0u {
        let b=BlasNodes[proto.z+j];
        if entry_t(r,s,b,(*h).t)<1e30 {
            if j<proto.w {j*=2u;continue;}
            for(var i=b.a&~LEAF;i<b.b;i++){
                let tr=BlasTriangles[proto.x+i]; let tuv=triangle_t(r,tr,(*h).t);
                if tuv.x<0. {continue;}
                (*h).instance_id=id; accepted=true;
                if any_hit {return true;}
                let w=1.-tuv.y-tuv.z;
                let g=cross(tr.b-tr.a,tr.c-tr.a);
                let sn=w*normal_of(tr.normals.x)+tuv.y*normal_of(tr.normals.y)+tuv.z*normal_of(tr.normals.z);
                let winding=sign(ins.scale.x*ins.scale.y*ins.scale.z);
                let ng=winding*normalize(rotate_q(ins.q,g*ins.inverse_scale));
                let ns=normalize(rotate_q(ins.q,select(g,sn,dot(sn,sn)>1e-12)*ins.inverse_scale));
                (*h)=Hit(world.origin+world.direction*tuv.x,tuv.x,ng,id,select(-ns,ns,dot(ng,ns)>=0.),
                         ins.blas,w*unpack2x16unorm(tr.uv0)+tuv.y*unpack2x16unorm(tr.uv1)+tuv.z*unpack2x16unorm(tr.uv2),ins.seed);
            }
        }
        // Skip completed right siblings, then visit the first pending right child.
        while (j&1u)==1u {j>>=1u;}
        if j!=0u {j++;}
    }
    return accepted;
}
fn walk_tlas(ray:Ray,any_hit:bool)->Hit {
    var h=miss(ray); let s=slabs(ray.direction);
    if entry_t(ray,s,TlasNodes[0],h.t)>=1e30 {return h;}
    // At most 30 Morton bits + 31 rank bits can split along a radix path.
    var pending:array<u32,62>; var top=0u; var index=0u;
    loop {
        let node=TlasNodes[index];
        if (node.a&LEAF)!=0u {
            for(var i=node.a&~LEAF;i<node.b;i++){
                let id=sorted_key(i).y;
                if entry_t(ray,s,TlasInstances[id].box,h.t)>=1e30 {continue;}
                if blas_hit(ray,id,&h,any_hit) && any_hit {return h;}
            }
        } else {
            let a=entry_t(ray,s,TlasNodes[node.a],h.t);
            let b=entry_t(ray,s,TlasNodes[node.b],h.t);
            if min(a,b)<1e30 {
                if max(a,b)<1e30 {pending[top]=select(node.a,node.b,a<=b);top++;}
                index=select(node.b,node.a,a<=b);continue;
            }
        }
        if top==0u {break;}
        top--; index=pending[top];
    }
    return h;
}
fn trace_tlas(ray:Ray)->Hit {return walk_tlas(ray,false);}
fn trace_tlas_any(ray:Ray)->bool {return walk_tlas(ray,true).instance_id!=INVALID;}
