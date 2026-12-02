// SPDX-License-Identifier: Apache-2.0
struct DualRay { origin: vec3f, direction: vec3f, near: f32, far: f32 }
struct DualSlabs { inv: vec3f, parallel: vec3<bool> }

fn dual_slabs(d: vec3f) -> DualSlabs {
    let parallel = d == vec3f(0);
    return DualSlabs(1./select(d,vec3f(1),parallel),parallel);
}
fn dual_entry(b: DualNode, r: DualRay, s: DualSlabs, limit: f32) -> f32 {
    if any(b.lo>b.hi) || any(s.parallel & ((r.origin<b.lo)|(r.origin>b.hi))) { return 1e30; }
    let a = (b.lo-r.origin)*s.inv;
    let c = (b.hi-r.origin)*s.inv;
    let lo = select(min(a,c),vec3f(-1e30),s.parallel);
    let hi = select(max(a,c),vec3f(1e30),s.parallel);
    let t = max(r.near,max(lo.x,max(lo.y,lo.z)));
    return select(1e30,t,t<=min(limit,min(hi.x,min(hi.y,hi.z))));
}
fn dual_miss(r: DualRay) -> DualHit {
    return DualHit(r.far,DUAL_EMPTY,0u,vec2f(0),vec3f(0),vec3f(0),vec3f(0));
}
fn dual_normal(n: vec3f, geometric: vec3f) -> vec3f {
    let fixed = select(n,geometric,dot(n,n)<1e-12);
    return normalize(select(-fixed,fixed,dot(fixed,geometric)>=0.));
}
fn dual_quad_hit(p: DualPatch, r: DualRay, id: u32, any_hit: bool, h: ptr<function,DualHit>) -> bool {
    let q = r.origin-p.p[0].xyz;
    var found = false;
    for (var j=1u; j<=2u; j++) {
        let e = p.p[j].xyz-p.p[0].xyz;
        let f = p.p[j+1u].xyz-p.p[0].xyz;
        let cross_df = cross(r.direction,f);
        let det = dot(e,cross_df);
        if det==0. { continue; }
        let u = dot(q,cross_df)/det;
        let k = cross(q,e);
        let v = dot(r.direction,k)/det;
        let t = dot(f,k)/det;
        if u<0. || v<0. || u+v>1. || t<=r.near || t>=(*h).t { continue; }
        if any_hit { (*h).id = id; return true; }
        let w = 1.-u-v;
        let uv = w*unpack2x16unorm(p.p[0].uv)
            + u*unpack2x16unorm(p.p[j].uv)
            + v*unpack2x16unorm(p.p[j+1u].uv);
        let g = normalize(cross(e,f));
        let n = dual_normal(w*p.n[0].xyz+u*p.n[j].xyz+v*p.n[j+1u].xyz,g);
        (*h) = DualHit(t,id,dual_material_id(p),uv,r.origin+r.direction*t,n,g);
        found = true;
    }
    return found;
}
fn dual_instance_hit(p: DualPatch, id: u32, r: DualRay, any_hit: bool, h: ptr<function,DualHit>) -> bool {
    let axes = dual_axes(p);
    let normal_to_world = dual_inverse_transpose(axes);
    let to_local = transpose(normal_to_world);
    // An unnormalized local direction preserves world ray distances under scaling.
    let local = DualRay(to_local*(r.origin-p.p[0].xyz),to_local*r.direction,r.near,r.far);
    let slabs = dual_slabs(local.direction);
    let base = dual_blas_base(dual_proto(p));
    var i = 1u;
    var found = false;
    while i != 0u {
        let b = DualNodes[base+i];
        if dual_entry(b,local,slabs,(*h).t)<1e30 {
            if b.link!=0u { i*=2u; continue; }
            if b.id!=DUAL_EMPTY && dual_quad_hit(DualPatches[b.id],local,id,any_hit,h) {
                if any_hit { return true; }
                found = true;
            }
        }
        // The heap encodes the pending right siblings, so each BLAS needs no stack.
        while (i&1u)!=0u { i>>=1u; }
        if i!=0u { i++; }
    }
    if found {
        let winding = sign(dot(cross(axes[0],axes[1]),axes[2]));
        (*h).position = r.origin+r.direction*(*h).t;
        (*h).geometric = winding*normalize(normal_to_world*(*h).geometric);
        (*h).normal = winding*normalize(normal_to_world*(*h).normal);
    }
    return found;
}
fn dual_trace(r: DualRay, any_hit: bool) -> DualHit {
    var h = dual_miss(r);
    let slabs = dual_slabs(r.direction);
    if dual_entry(DualNodes[1],r,slabs,h.t)>=1e30 { return h; }
    // A u32 heap index has at most 31 ancestors.
    var pending: array<u32,32>;
    var distances: array<f32,32>;
    var top=0u;
    var i=1u;
    loop {
        let b = DualNodes[i];
        if b.link!=0u {
            let left = dual_entry(DualNodes[b.link],r,slabs,h.t);
            let right = dual_entry(DualNodes[b.link+1u],r,slabs,h.t);
            if min(left,right)<1e30 {
                if max(left,right)<1e30 {
                    pending[top] = b.link+u32(left<=right);
                    distances[top] = max(left,right);
                    top++;
                }
                i = b.link+u32(right<left);
                continue;
            }
        } else if b.id!=DUAL_EMPTY {
            let p = DualPatches[b.id];
            var found: bool;
            if p.n[0].w<0. { found = dual_instance_hit(p,b.id,r,any_hit,&h); }
            else { found = dual_quad_hit(p,r,b.id,any_hit,&h); }
            if found && any_hit { return h; }
        }
        loop {
            if top==0u { return h; }
            top--;
            if distances[top]<h.t { i = pending[top]; break; }
        }
    }
    return h;
}
fn dual_face_camera(h: DualHit, view: vec3f) -> DualHit {
    var facing = h;
    if dot(h.geometric,view)<0. { facing.geometric = -h.geometric; facing.normal = -h.normal; }
    return facing;
}
fn dual_camera_ray(pixel: vec2f) -> DualRay {
    let ndc = (pixel/vec2f(frame.size.xy)*2.-1.)*vec2f(1,-1);
    let near = frame.inv_view_proj*vec4f(ndc,0,1);
    let far = frame.inv_view_proj*vec4f(ndc,1,1);
    let a = near.xyz/near.w-frame.eye.xyz;
    let b = far.xyz/far.w-frame.eye.xyz;
    return DualRay(frame.eye.xyz,normalize(b),length(a),length(b));
}
