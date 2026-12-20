// Adaptive confidence accumulator: maintains per-pixel sample count n_px and
// Welford running mean/M2 on total perceptual radiance (direct + diffuse + glossy).
// Stops pixels once n_px >= minSpp and SEM <= tol * (meanY + 0.015).
struct CineRecord {
    d:vec3f, material:u32, s:vec3f, shape:u32, key:vec3f, depth:u32, state:vec4f,
}
@group(1) @binding(0) var<storage,read> Exposure:array<vec4u>;
@group(1) @binding(1) var<storage,read_write> Paths:array<CineRecord>;
@group(1) @binding(2) var<storage,read_write> CinemaDiffuse:array<vec4f>;
@group(1) @binding(3) var<storage,read_write> CinemaGlossy:array<vec4f>;
@group(1) @binding(4) var<storage,read_write> CinemaAlbedo:array<vec4f>;
@group(1) @binding(5) var<storage,read_write> CinemaF0:array<vec4f>;
@group(1) @binding(6) var<storage,read_write> CinemaGeometry:array<vec4f>;
@group(1) @binding(7) var<storage,read_write> CinemaKey:array<vec4f>;

fn moment(c:vec3f)->vec4f {
    let y=dot(c,vec3f(.2126,.7152,.0722));
    return vec4f(c,y*y);
}
fn finiteLight(c:vec3f)->vec3f {
    return select(vec3f(0.),clamp(c,vec3f(0.),vec3f(65000.)),all(abs(c)<vec3f(1.e20)));
}
fn cineMix(a:CineRecord,b:CineRecord,t:f32)->CineRecord {
    var out=a;
    if t>.5 {out=b;}
    out.d=mix(a.d,b.d,t);
    out.s=mix(a.s,b.s,t);
    out.key=mix(a.key,b.key,t);
    return out;
}
fn cineRead(id:vec2u,i:u32)->CineRecord {
    let pitch=Exposure[0].y;
    if pitch<=1u {return Paths[i];}
    let grid=frame.size.xy;
    let end=(grid-1u)/pitch;
    let q=clamp((vec2f(id)+.5)/f32(pitch)-.5,vec2f(0.),vec2f(end));
    let a=vec2u(q)*pitch;
    let b=min(end,vec2u(q)+1u)*pitch;
    let f=fract(q);
    return cineMix(
        cineMix(Paths[a.y*grid.x+a.x],Paths[a.y*grid.x+b.x],f.x),
        cineMix(Paths[b.y*grid.x+a.x],Paths[b.y*grid.x+b.x],f.x),f.y);
}

@compute @workgroup_size(8,8)
fn accumulate(@builtin(global_invocation_id) id:vec3u) {
    if any(id.xy>=frame.size.xy) {return;}
    let i=id.x+id.y*frame.size.x;
    if i>=arrayLength(&Paths) {return;}
    let wave=Exposure[0].x;
    let pitch=Exposure[0].y;
    if wave>1u && pitch<=1u && Paths[i].depth==0xffffffffu {
        // Pixel already converged on a previous wave; keep buffers untouched.
        return;
    }
    let r=cineRead(id.xy,i);
    let shape=unpack4x8unorm(r.shape);
    let material=unpack4x8unorm(r.material);
    let base=material.rgb*material.rgb;
    let prev=select(r.state,vec4f(0.),wave==1u);
    let nPx=prev.x+1.;
    let nU=u32(nPx+.5);
    let history=nPx-1.;
    let w=1./nPx;
    let rho=vec4f(base*(1.-material.a),shape.w);
    let f0=mix(vec3f(.04),base,material.a);
    let keyRgb=finiteLight(r.key);
    let dRgb=finiteLight(r.d);
    let sRgb=finiteLight(r.s);
    let key=vec4f(keyRgb,f32(r.depth&255u)/255.);
    let g=vec4f(2.*shape.xyz-1.,bitcast<f32>(r.depth&0xffffff00u));
    if wave==1u {
        CinemaKey[i]=key;
        CinemaDiffuse[i]=moment(dRgb);
        CinemaGlossy[i]=moment(sRgb);
        CinemaGeometry[i]=g;
        CinemaAlbedo[i]=rho;
        CinemaF0[i]=vec4f(f0,bitcast<f32>(1u));
    }else{
        CinemaKey[i]=(history*CinemaKey[i]+key)*w;
        CinemaDiffuse[i]=(history*CinemaDiffuse[i]+moment(dRgb))*w;
        CinemaGlossy[i]=(history*CinemaGlossy[i]+moment(sRgb))*w;
        CinemaGeometry[i]=(history*CinemaGeometry[i]+g)*w;
        CinemaAlbedo[i]=(history*CinemaAlbedo[i]+rho)*w;
        CinemaF0[i]=vec4f((history*CinemaF0[i].rgb+f0)*w,bitcast<f32>(nU));
    }
    // Welford update on total perceptual radiance (including chromatic peak weight
    // so saturated sign/drive glints get full precision).
    let tot=keyRgb+dRgb+sRgb;
    let yTot=max(dot(tot,vec3f(.2126,.7152,.0722)),.35*max(tot.r,max(tot.g,tot.b)));
    let delta=yTot-prev.y;
    let meanY=prev.y+delta*w;
    let m2=prev.z+delta*(yTot-meanY);
    let adapt=bitcast<vec4f>(Exposure[64]);
    let minSpp=adapt.x;
    let tol=adapt.y;
    var converged=0.;
    if minSpp>0. && pitch<=1u && nPx>=minSpp {
        let varY=m2/max(1.,nPx-1.);
        let sem=sqrt(max(0.,varY/nPx));
        if sem<=tol*(meanY+.015) {
            converged=1.;
        }
    }
    Paths[i].state=vec4f(nPx,meanY,m2,converged);
}
