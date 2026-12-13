// A camera supplies filmSample(uv, seconds) and legacyOffset(pixel, index, count).
// uv is centered, +Y up, in frame heights. Keep the sensor footprint constant
// across refinement. The alpha channel reports the number of actual exposures.
struct FilmSample {
    rgb:vec3f, normal:vec3f, region:f32, depth:f32, footprint:f32, risk:f32
}
var<private> filmMode:i32;
// The initial probe can request full coverage independently of colour
// differences. Later samples need not repeat this geometric test.
var<private> filmProbe:bool;
var<private> filmRefine:bool;
fn filmTier()->i32 {return min(filmMode,2);}

// Opposite space-time pairs cancel every affine gradient, including motion.
// The 2/4/8/16 prefixes visit every marginal stratum exactly once. At 16
// every 4x4 image cell has a sample. Never animate the pixel permutation.
const FILM_PAIRS=array<vec3f,8>(
    vec3f(5,-9,-11),vec3f(11,7,-1),vec3f(1,13,-7),vec3f(13,-1,13),
    vec3f(7,-5,-5),vec3f(9,15,9),vec3f(15,-11,3),vec3f(3,3,-15)
);
fn filmOffset(pixel:vec2u,i:i32,count:i32)->vec3f {
    if i==count-1 && (count&1)==1 {return vec3f(0);}
    let h=cinema_hash(pixel.x+pixel.y*65537u);
    let a=FILM_PAIRS[i>>1u];
    let b=select(a,a.yxz,(h&1u)!=0u);
    let flip=((vec3u(h)>>vec3u(1,2,3))&vec3u(1))!=vec3u(0);
    return select(b,-b,flip)*select(.03125,-.03125,(i&1)==1);
}

// Keep the closest *passed* surface, excluding the final approach to a hit.
// The ratio is a hint for more rays, never a distance certificate or hit.
// Empty acceleration regions are excluded by the caller.
struct FilmCone { prior:f32, closest:f32 }
fn filmPass(cone:FilmCone,distance:f32,footprint:f32)->FilmCone {
    let ratio=distance/max(footprint,1.e-8);
    return FilmCone(ratio,select(cone.closest,min(cone.closest,cone.prior),ratio>cone.prior));
}
fn filmRisk(cone:FilmCone,normal:vec3f,direction:vec3f,hit:bool)->f32 {
    let near=select(min(cone.prior,cone.closest),cone.closest,hit);
    let grazing=hit && abs(dot(normal,direction))<.26;
    return select(0.,1.,near<.87 || grazing);
}
fn filmPeak(v:vec3f)->f32 {return max(v.x,max(v.y,v.z));}
fn filmError(a:FilmSample,b:FilmSample)->f32 {
    // Test channels before bloom. An equal-luminance colour boundary and
    // a bright reflection within one material must both trigger refinement.
    let change=filmPeak(abs(a.rgb-b.rgb))/(.12+filmPeak(max(a.rgb,b.rgb)));
    let bend=1.-dot(a.normal,b.normal);
    let jump=abs(a.depth-b.depth)>3.*max(a.footprint,b.footprint);
    let edge=a.region!=b.region || jump || (a.depth>0. && bend>.035);
    return max(max(a.risk,b.risk),select(change,1.,edge));
}
fn filmIntegrate(pixel:vec2u,uv:vec2f,invH:f32,clock:f32,shutter:f32,
                 cut:vec2f,cap:i32,mode:i32)->vec4f {
    filmMode=mode;
    filmRefine=false;
    let adaptive=mode==1 || mode==2;
    let tolerance=select(.095,select(.047,.027,cap>8),mode==2);
    var first:FilmSample;
    var total=vec3f(0.);
    var risk=0.;
    var taken=0;
    // One call site for the scene: no second copy of a large inlined march.
    for(var i=0;i<cap;i++){
        var delta=vec3f(0.);
        if mode==0 {delta=legacyOffset(pixel,i,cap);}
        else {delta=filmOffset(pixel,i,cap);}
        let time=clamp(clock+delta.z*shutter,cut.x,cut.y);
        filmProbe=adaptive && i==0;
        let s=filmSample(uv+delta.xy*invH,time);
        total+=s.rgb;
        taken=i+1;
        if adaptive {
            if i==0 {first=s;risk=select(0.,1.,filmRefine);}
            else {risk=max(risk,filmError(first,s));}
            // An intermediate disagreement earns a second pair. Continue
            // only if the larger sample set still spans a sharp transition.
            if taken==2 && risk<tolerance {break;}
            if taken==4 && risk<2.75*tolerance {break;}
            if taken==8 && risk<5.*tolerance {break;}
        }
    }
    return vec4f(total/f32(taken),f32(taken));
}
