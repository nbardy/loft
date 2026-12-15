// Include with fn wear_load(i:u32)->u32 reading packWear() words.
// p and n are object-space position and geometric normal. fp is the pixel
// width in the same units as p. Reproject any tangent onto the new surface.
struct WearSurface {
    base: vec3f, normal: vec3f, rough: f32, metal: f32, occlusion: f32,
}

fn wear_bilinear(uv:vec2f, level:u32)->vec4f {
    let side=512u>>level;
    // Sum of all larger square levels. The last word is the 1x1 mean.
    let start=(1048576u-4u*side*side)/3u;
    if side==1u { return unpack4x8unorm(wear_load(start)); }
    let st=fract(uv)*f32(side)-.5;
    let f=fract(st);
    // A sample on the seam straddles texels -1 and 0. Wrap both taps.
    let mask=vec2u(side-1u);
    let lo=vec2u(vec2i(floor(st))) & mask;
    let hi=(lo+1u) & mask;
    let top=start+lo.y*side;
    let bottom=start+hi.y*side;
    let a=mix(unpack4x8unorm(wear_load(top+lo.x)),unpack4x8unorm(wear_load(top+hi.x)),f.x);
    let b=mix(unpack4x8unorm(wear_load(bottom+lo.x)),unpack4x8unorm(wear_load(bottom+hi.x)),f.x);
    return mix(a,b,f.y);
}

fn wear_sample(uv:vec2f, lod:f32)->vec4f {
    let level=u32(lod);
    var t=wear_bilinear(uv,level);
    if fract(lod)>0. {
        t=mix(t,wear_bilinear(uv,level+1u),fract(lod));
    }
    return vec4f((255.*t.rg-128.)/320.,t.b*(255./1536.),t.a);
}

// Bed and lip are disjoint area fractions. The slope is tangent to n,
// and variance is the slope energy lost to the pixel footprint.
struct WearDetail {
    slope: vec3f, variance: f32, bed: f32, lip: f32,
}

// A positive period spans one tile in the same units as p and fp.
fn wear_detail(p:vec3f,n:vec3f,period:f32,fp:f32)->WearDetail {
    var w=n*n;
    w=w*w*w;
    w/=max(1.e-8,w.x+w.y+w.z);
    let uv=p/period;
    let lod=min(9.,log2(max(1.,fp*(512./period))));
    let x=wear_sample(uv.zy+vec2f(.297,.094),lod);
    let y=wear_sample(uv.zx+vec2f(.749,.614),lod);
    let z=wear_sample(uv.xy+vec2f(.129,.856),lod);
    let energy=vec3f(x.b,y.b,z.b);
    let lost=max(vec3f(0.),energy-vec3f(dot(x.rg,x.rg),dot(y.rg,y.rg),dot(z.rg,z.rg)));
    var gradient=w.x*vec3f(0.,x.g,x.r)+w.y*vec3f(y.g,0.,y.r)+w.z*vec3f(z.r,z.g,0.);
    gradient-=n*dot(gradient,n);
    let area=dot(w,vec3f(x.a,y.a,z.a));
    let lip=min(1.,5.8*length(gradient))*(1.-area);
    // Independent projections contribute squared weights to residual variance.
    return WearDetail(gradient,dot(w*w,lost),area,lip);
}

fn wear_relief(a:WearSurface,d:WearDetail,gain:f32,r4:f32)->WearSurface {
    var b=a;
    b.normal=normalize(a.normal-gain*d.slope);
    b.rough=min(1.,sqrt(sqrt(r4+.5*gain*gain*d.variance)));
    return b;
}

// Target normals are ignored. Mix roughness in fourth powers so each
// covered area contributes its own slope energy before adding relief.
fn wear_finish(a:WearSurface,d:WearDetail,bed:WearSurface,lip:WearSurface,strength:f32)->WearSurface {
    if strength<=0. { return a; }
    let gain=saturate(strength);
    let u=gain*saturate(d.bed);
    let v=min(1.-u,gain*saturate(d.lip));
    let w=1.-u-v;
    var b=a;
    b.base=w*a.base+u*bed.base+v*lip.base;
    b.metal=w*a.metal+u*bed.metal+v*lip.metal;
    b.occlusion=w*a.occlusion+u*bed.occlusion+v*lip.occlusion;
    let r=vec3f(a.rough,bed.rough,lip.rough);
    return wear_relief(b,d,gain,dot(vec3f(w,u,v),r*r*r*r));
}

// Orbit's painted alloy has separate pigment and metal response curves.
fn wear_coat(a:WearSurface,p:vec3f,n:vec3f,chart:vec2f,strength:f32,fp:f32)->WearSurface {
    if strength<=0. { return a; }
    let d=wear_detail(p,n,.637,fp);
    let edge=smoothstep(.63,.985,max(abs(chart.x),abs(chart.y)));
    let gain=strength*(.78+.22*edge);
    let bed=gain*d.bed;
    // Keep the original alloy multiplication order at the lip.
    let shoulder=gain*min(1.,5.8*length(d.slope))*(1.-d.bed);
    let steel=vec3f(.184,.141,.102)*(.64+.36*a.metal);
    var b=a;
    b.base=mix(a.base,steel,bed*.89);
    b.base=mix(b.base,vec3f(.55,.578,.595),.22*shoulder);
    b.metal=mix(a.metal,.48,.84*bed);
    b.metal=mix(b.metal,.98,shoulder*.73);
    b.occlusion*=1.-.32*bed;
    let r=clamp(a.rough+.16*bed-.099*shoulder,.103,.84);
    return wear_relief(b,d,gain,r*r*r*r);
}
