struct Mote { p:vec4f, d:vec4f }
@group(1) @binding(0) var<storage,read_write> AirGrains:array<Mote>;
@group(1) @binding(1) var<storage,read> Caps:array<vec4f>;
@group(1) @binding(2) var<storage,read> CapCells:array<u32>;
@group(1) @binding(3) var<storage,read> Breach:array<vec4f>;
@group(1) @binding(4) var<storage,read> Aperture:array<vec4f>;
@group(1) @binding(5) var<storage,read> CapFlow:array<vec4f>;
struct Node { pos:vec4f, uv:vec4f }
@group(1) @binding(6) var<storage,read> Shell:array<Node>;
@group(1) @binding(7) var<storage,read> BedCut:array<f32>;

// Interpolate exactly the terrain triangle below each packed sample.
// A second smooth estimate of the support can bury the sample or
// suspend it in air at a sharp break. Both optical paths see this cut.
fn foot_vertex(i:u32)->vec2f {
    return vec2f(Shell[150721u+i].pos.y,BedCut[i]);
}
fn packed_base(q:vec2f)->vec2f {
    let grid=2.*q+vec2f(25.,49.);
    let i=u32(grid.x)+257u*u32(grid.y);
    let t=fract(grid);
    let b=foot_vertex(i+1u);
    let c=foot_vertex(i+257u);
    if t.x+t.y<=1. {return foot_vertex(i)*(1.-t.x-t.y)+b*t.x+c*t.y;}
    return foot_vertex(i+258u)*(t.x+t.y-1.)+b*(1.-t.y)+c*(1.-t.x);
}
{{NOISE}}
{{SHADOW}}
{{RIM_SAMPLE}}
{{COVER_SAMPLE}}

{{SLAB_BASIS}}
// Analytic inverse CDF of the three pieces of a quadratic B-spline.
// The central interval solves .75*x - x^3/3 = p - .5.
fn sample_slab(p:vec2f)->vec2f {
    let u=p-.5;
    let outer=1.5-pow(max(vec2f(0.),6.*(.5-abs(u))),vec2f(1./3.));
    let angle=asin(clamp(2.30940108*u,vec2f(-1.),vec2f(1.)));
    return select(1.73205081*sin(angle/3.),sign(u)*outer,abs(u)>vec2f(1./3.));
}

fn airborne(q:vec2f,start:u32)->vec3f {
    let grid=vec2i(floor(q+.5));
    var value=vec3f(0.);
    var norm=0.;
    for(var j=0;j<9;j++){
        let c=grid+vec2i(j%3-1,j/3-1);
        if any(c<vec2i(0)) || any(c>=vec2i(64,48)) {continue;}
        let a=Caps[start+u32(c.x+64*c.y)];
        let w=slab_basis(q-vec2f(c));
        value+=w*vec3f(a.x,a.y,a.x*a.z);
        norm+=w;
    }
    return vec3f(value.x,value.y/max(norm,1.e-7),value.z/max(value.x,1.e-7));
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
    let donor=CapCells[1u+id.x/n];
    let cell=donor%3072u;
    let rank=id.x%n;
    let seed=hash_u(donor+52673u);
    let key=stratum(rank,seed);
    let salt=hash_u(seed+rank);
    let delta=sample_slab((vec2f(key.xy)+vec2f(rnd(salt),rnd(salt+1u)))/256.);
    let q=vec2f(f32(cell%64u),f32(cell/64u))+delta;
    let site=vec2f(-27.,0.)+.72*(q-vec2f(31.5,23.5));
    // Sample the full column instead of rejecting empty strata.
    // The inverse spline CDF samples xz and u covers [0,1) in depth.
    // Their Jacobian cancels slab thickness even at a torn edge.
    let slab=airborne(q,donor-cell);
    // Keep a prefix of the same net if the pool fills. Switching
    // strata at cell 289 moved every existing particle in depth.
    let depth=slab.x*(f32(key.z)+rnd(salt+2u))/256.;
    let charge=.72*.72*Caps[donor].x/f32(n);
    if donor>=3072u {
        // A solid edge still intercepts the full shutter. It is
        // represented once, in the common eye and sun volume.
        let base=packed_base(q);
        let visible=charge*min(1.,{{CURRENT}}().w)*smoothstep(0.,.36,base.y);
        let p=vec3f(site.x,base.x+depth,site.y);
        AirGrains[147456u+id.x]=Mote(vec4f(p,visible),vec4f(0.,0.,0.,-charge));
        return;
    }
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
    // The smooth cap can undershoot a sharp triangle. Separate
    // the entire column at its source, preserving the original
    // vertical sample spacing instead of flattening its lower half.
    let initial=packed_base(q);
    let top=select(slab.y,max(slab.y,initial.x+slab.x),initial.y>0.);
    var position=vec3f(site.x,top-depth,site.y)+age*kick;
    let exposure=min(age,{{CURRENT}}().z);
    var chord=exposure*(v+vec3f(0.,4.905*exposure,0.));
    // A sideways kick can end on a different face. Use a sticking
    // endpoint there. Leave the open bore free for falling grains.
    let foot=packed_base((position.xz+vec2f(27.,0.))/.72+vec2f(31.5,23.5));
    if foot.y>0. && position.y<foot.x {
        position.y=foot.x;
        chord=vec3f(0.);
    }
    // Use the free saltation slots only on a leap. scuff resets them
    // before every exposure. Their mass remains in the roof ledger.
    let here=rim_distance(position,t);
    let shading=1.-smoothstep(.28,1.38,-here.y/max(.5,here.w));
    // Transverse expansion exposes more independent material.
    let stretch=1.+age*flow.y/.72;
    // A dense, freshly parted layer leaves no clear line of sight.
    // Each interval is either covered or clear. Only after dilation
    // does the path approach the dilute limit open_area(z).
    let fill=1./stretch;
    let z={{BUNDLE}}()*fill;
    let unit=open_area(z);
    let loss=fill*z*unit;
    var packing=unit*(1.+loss*(.5+loss/3.));
    if loss>.01 {
        packing=-log((1.-fill)+fill*exp(-z))/(fill*z);
    }
    // The full parcel belongs to the ledger. A newly released
    // parcel scatters only over the exposed fraction of the shutter.
    let duty=select(1.,exposure/max(1.e-7,{{CURRENT}}().z),{{CURRENT}}().z>0.);
    let visible=charge*packing*shading*min(1.,{{CURRENT}}().w)*duty;
    AirGrains[147456u+id.x]=Mote(vec4f(position,visible),vec4f(chord,-charge));
}
