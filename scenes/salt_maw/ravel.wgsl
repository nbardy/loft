struct Mote { p:vec4f, d:vec4f }
struct Node { pos:vec4f, uv:vec4f }
@group(1) @binding(0) var<storage,read_write> AirGrains:array<Mote>;
@group(1) @binding(1) var<storage,read> Caps:array<vec4f>;
@group(1) @binding(2) var<storage,read> CapCells:array<u32>;
@group(1) @binding(3) var<storage,read> BedCut:array<f32>;
@group(1) @binding(4) var<storage,read> Shell:array<Node>;
@group(1) @binding(5) var<storage,read> Breach:array<vec4f>;
@group(1) @binding(6) var<storage,read> Aperture:array<vec4f>;
@group(1) @binding(7) var<storage,read> CapFlow:array<vec4f>;
{{NOISE}}
{{SHADOW}}
{{RIM_SAMPLE}}
{{COVER_SAMPLE}}

// Bed is the exact same two half-planes used in sun, beauty and BVH.
// An optical particle can only replace an absent piece of opaque bed.
fn loose_side(p:vec2f)->bool {
    let q=(p-vec2f(-27.,0.))/.36;
    let f=vec2f(88.,96.)+vec2f(q.x-.5*sign(q.x)*max(0.,abs(q.x)-21.),q.y);
    let i=vec2u(floor(f));
    let j=i.x+257u*i.y;
    let a=Shell[150721u+j].pos.xz;
    let d=Shell[150721u+j+258u].pos.xz;
    let u=saturate((p-a)/(d-a));
    let excess=max(0.,u.x+u.y-1.);
    let h=vec4f(1.-u.x-u.y+excess,u.x-excess,u.y-excess,excess);
    let s=vec4f(BedCut[j],BedCut[j+1u],BedCut[j+257u],BedCut[j+258u]);
    return dot(h,s)<0.;
}

// Each cell owns a separable tent with integral dx². The mixture of
// tents gives the solver's linear reconstruction, including ghost cells.
// Weight the top by upper mass so an empty neighbour cannot drag it down.
fn airborne(q:vec2f)->vec3f {
    let grid=vec2i(floor(q));
    let d=fract(q);
    var value=vec3f(0.);
    for(var j=0u;j<4u;j++){
        let off=vec2i(i32(j&1u),i32(j>>1u));
        let c=grid+off;
        if any(c<vec2i(0)) || any(c>=vec2i(64,48)) {continue;}
        let a=Caps[u32(c.x+64*c.y)];
        let w=select(1.-d,d,off==vec2i(1));
        value+=w.x*w.y*a.x*vec3f(1.,a.yz);
    }
    return vec3f(value.x,value.yz/max(value.x,1.e-7));
}

// Scramble by physical cell, never by rank in the compacted list.
// Use a 3D digital net for the first 256 particles at an active cell.
fn stratum(i:u32,seed:u32)->vec3u {
    var v=vec3u(128u);
    var next=192u;
    var key=vec3u(seed,seed>>8u,seed>>16u)&vec3u(255u);
    for(var j=0u;j<8u;j++){
        if (i&(1u<<j))!=0u {key^=v;}
        let c=v.z^(v.z>>2u)^next;
        v=vec3u(v.x>>1u,v.y^(v.y>>1u),next);
        next=c;
    }
    return key;
}

@compute @workgroup_size(128) fn rake(@builtin(global_invocation_id) id:vec3u) {
    let count=CapCells[0];
    if count==0u {return;}
    let n=min(256u,73728u/count);
    if id.x>=count*n {return;}
    let cell=CapCells[1u+id.x/n];
    let rank=id.x%n;
    let seed=hash_u(cell+52673u);
    let key=stratum(rank,seed);
    let salt=hash_u(seed+rank);
    let d=2.*(vec2f(key.xy)+vec2f(rnd(salt),rnd(salt+1u)))/256.-1.;
    let delta=sign(d)*(1.-sqrt(1.-abs(d)));
    let q=vec2f(f32(cell%64u),f32(cell/64u))+delta;
    let site=vec2f(-27.,0.)+.72*(q-vec2f(31.5,23.5));
    if !loose_side(site) {return;}
    let slab=airborne(q);
    if slab.x<=1.e-6 {return;}
    // Triangular grading puts half the intervals in the first 1.5 m.
    // Fix levels from the top as the mouth peels the layer from below.
    let u=vec2f(f32(key.z),f32(key.z+1u))/256.;
    var band=6.*u*u;
    if key.z==255u {band.y=max(band.y,slab.x);}
    if n<256u {band=slab.x*vec2f(f32(rank),f32(rank+1u))/f32(n);}
    if band.x>=slab.x {return;}
    let width=min(band.y,slab.x)-band.x;
    let depth=band.x+width*rnd(salt+2u);
    let charge=.72*.72*Caps[cell].x*width/slab.x;
    let t=frame.eye.w;
    let speed=vec2f(cover_sample(site-vec2f(.36,0.),t).y,cover_sample(site-vec2f(0.,.36),t).z);
    let flow=CapFlow[cell];
    let age=flow.x;
    // Correlated velocities are attached to the release coordinates.
    // The tangent varies slowly down a falling strand. Interleaving
    // the two octaves leaves long narrow folds with torn lower edges.
    let q0=vec3f(site-.5*age*flow.zw,.24*depth);
    let fibre=vec2f(grain3(q0*1.47),grain3(q0*1.47+vec3f(2.1,5.3,6.5)))-.5;
    let knot=vec3f(fibre,.37)*1.4+q0*vec3f(3.1,3.1,5.6);
    let split=vec3f(grain3(knot),grain3(knot+vec3f(7,19,3)),grain3(knot+vec3f(8,6,11)))-.5;
    let kick=flow.y*vec3f(1.47*fibre.x+.49*split.x,.58*split.y,1.47*fibre.y+.49*split.z);
    let v=vec3f(speed.x,-slab.z,speed.y)+kick;
    let position=vec3f(site.x,slab.y-depth,site.y)+age*kick;
    let exposure={{CURRENT}}().z;
    let chord=exposure*(v+vec3f(0.,4.905*exposure,0.));
    // Use the free saltation slots only on a leap. scuff resets them
    // before every exposure. Their mass remains in the roof ledger.
    let here=rim_distance(position,t);
    let shading=1.-smoothstep(.28,1.38,-here.y/max(.5,here.w));
    // Transverse expansion exposes more independent material.
    let stretch=1.+age*flow.y/.72;
    let packing=open_area({{BUNDLE}}()/stretch);
    let visible=charge*packing*shading*min(1.,{{CURRENT}}().w);
    AirGrains[147456u+id.x]=Mote(vec4f(position,visible),vec4f(chord,-charge));
}
