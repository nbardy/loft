// Two polished spheres and a thin emissive wire. The camera pans one
// pixel per shutter. Count field calls, including shadow and reflection rays.
@group(0) @binding(0) var<storage,read_write> samples:array<vec4f>;
@group(0) @binding(1) var<storage,read_write> calls:array<u32>;
var<private> queries:u32;
var<private> lightQueries:u32;
var<private> azimuth:f32;
var<private> finiteWire:bool;
const PITCH=1./80.;
fn field(p:vec3f)->vec2f {
    queries++;
    let a=vec2f(length(p-vec3f(-.284,.02,0))-.33,1.);
    let b=nearPart(a,length(p-vec3f(.3,-.065,.06))-.247,2.);
    // Preserve the original infinite wire for the camera regression. All
    // lighting layers share the same finite endpoints outside frame.
    let y=select(p.y,clamp(p.y,-.68,.68),finiteWire);
    let wire=length(vec3f(p.x+.37*y-.048,p.z-.38,p.y-y))-.003;
    return nearPart(b,wire,3.);
}
fn pigment(p:vec3f,n:vec3f,v:vec3f,id:f32,fp:f32)->Coat {
    if id==3. {return Coat(vec3f(.06),n,.27,.4,vec3f(2.,.52,.08));}
    if id==2. {return Coat(vec3f(.92,.65,.42),n,.17,.96,vec3f(0));}
    return Coat(vec3f(.36,.48,.62),n,.32,.47,vec3f(0));
}
fn frameRig()->vec4f {return vec4f(0.,-.61+azimuth,0.,1.);}
fn lensSettings()->vec4f {return vec4f(0.,0.,1.,.7);}
fn fieldLight(n:vec3f,r:vec3f,rough:f32)->FieldLight {
    let sky=mix(vec3f(.06,.09,.22),vec3f(.62,.86,1.1),smoothstep(-.3,.8,r.y));
    let card=vec3f(1.2,1.1,.93)*exp(-sq((r.y+.22)/(.035+rough*rough)));
    return FieldLight(vec3f(2.,1.83,1.72),.14,vec3f(.8,.4,-.8),vec3f(.37,.73,1.),vec3f(.17),sky+card);
}
fn localRadiance(p:vec3f,v:vec3f,c:Coat,id:f32,l:vec3f,vis:f32,ao:f32)->vec3f {
    return vec3f(.18,.04,.006)*exp(-12.*abs(p.x+.37*p.y-.048))*ao;
}
fn filmSample(uv:vec2f,t:f32)->FilmSample {
    let origin=vec3f(uv.x+t*PITCH,uv.y,1.);
    let rd=vec3f(0,0,-1);
    var cone=FilmCone(1.e6,1.e6);
    var d=.53;
    for(var i=0;i<96;i++){
        let p=origin+d*rd;
        let s=field(p);
        if s.x<.0001 {
            let b=vec2f(.0002,-.0002);
            let n=normalize(b.xyy*field(p+b.xyy).x+b.yyx*field(p+b.yyx).x
                          +b.yxy*field(p+b.yxy).x+b.xxx*field(p+b.xxx).x);
            let before=queries;
            let rgb=lighting(p,n,-rd,s.y,PITCH);
            lightQueries+=queries-before;
            return FilmSample(rgb,n,s.y,d,PITCH,filmRisk(cone,n,rd,true));
        }
        cone=filmPass(cone,s.x,PITCH);
        d+=.88*s.x;
        if d>1.42 {break;}
    }
    return FilmSample(vec3f(.015,.026,.058),vec3f(0),0.,0.,0.,filmRisk(cone,vec3f(0),rd,false));
}
fn legacyOffset(pixel:vec2u,i:i32,count:i32)->vec3f {
    return vec3f(pmj_pair(pixel,u32(i),0u)-.5,(f32(i)+.5)/f32(count)-.5);
}
@compute @workgroup_size(8,8)
fn evaluate(@builtin(global_invocation_id) gid:vec3u) {
    let uv=(vec2f(gid.xy)+.5-vec2f(80,40))*vec2f(PITCH,-PITCH);
    let row=gid.z;
    let i=(row*80u+gid.y)*160u+gid.x;
    if row==0u {
        filmMode=3;
        var sum=vec3f(0);
        // Independent 4 x 4 x 4 product quadrature, never an adaptive prefix.
        for(var k=0u;k<64u;k++){
            let q=(vec3f((vec3u(k)>>vec3u(0,2,4))&vec3u(3))+.5)*.25-.5;
            sum+=filmSample(uv+q.xy*PITCH,q.z).rgb;
        }
        samples[i]=vec4f(sum/64.,64.);
    } else {
        let mode=array<i32,8>(3,1,3,2,3,2,2,3)[row];
        let cap=array<i32,8>(16,4,4,4,8,8,16,16)[row];
        samples[i]=filmIntegrate(gid.xy,uv,PITCH,0.,1.,vec2f(-.5,.5),cap,mode);
    }
    calls[i]=queries;
}

// Matched camera and moving light at eight exposures. The first layer
// allows 160 extra ordinary steps, the second uses the previous budgets,
// followed by the bounded film and the two lookdev walks. Exclude primary queries.
@compute @workgroup_size(8,8)
fn transport(@builtin(global_invocation_id) gid:vec3u) {
    filmMode=select(3,1,gid.z>=3u);
    finiteWire=true;
    // Furthest endpoint is (.2996,-.68,.38), length .835 plus radius .003.
    if gid.z==2u || gid.z==4u {fieldRadius=.86;filmExtraSteps=24;}
    if gid.z==0u {filmExtraSteps=160;}
    let uv=(vec2f(gid.xy)+.5-vec2f(80,40))*vec2f(PITCH,-PITCH);
    var sum=vec3f(0.);
    for(var j=0;j<8;j++){
        let delta=filmOffset(gid.xy,j,8);
        azimuth=delta.z*1.8;
        sum+=filmSample(uv+delta.xy*PITCH,delta.z).rgb;
    }
    let i=(gid.z*80u+gid.y)*160u+gid.x;
    samples[i]=vec4f(sum/8.,8.);
    calls[i]=lightQueries;
}
