//@import "../../stdlib/core/frame_uniform.wgsl" as clock
//@import "../../stdlib/noise/value3.wgsl" as noise
//@import "wake_sample.wgsl" as field
@group(1) @binding(0) var<storage,read> HazeField:array<vec2u>;
@group(1) @binding(1) var<storage,read> WindTunnel:array<vec4f>;
@vertex fn screen(@builtin(vertex_index) i:u32)->@builtin(position) vec4f{
    return vec4f(array(vec2f(-1,-1),vec2f(3,-1),vec2f(-1,3))[i],0,1);
}
fn band(x:f32,w:f32)->f32 {
    return exp(-x*x/(w*w));
}
// Worn bronze test body. The change in section at the shoulder is the
// root of the sheet, and the three channels give a roll reference.
fn surface(p:vec3f)->f32 {
    let h=p.z+1.94;
    let r=length(p.xy);
    if h<0. {return length(vec2f(r,h))-.098;}
    let s=saturate(h/1.985);
    let taper=.098+.873*s*(1.78-.78*s);
    let collar=.016*band(p.z+.128,.051)+.037*band(p.z+.036,.041);
    let hub=.27*smoothstep(.01,.175,p.z);
    let groove=.018*band(p.z+.235,.027)+.012*band(p.z+.307,.014);
    let flutes=.027*smoothstep(0.,.7,s)*pow(.5+.5*cos(3.*atan2(p.y,p.x+1.e-6)+.28*p.z),6.);
    let panel=.009*band(sin(6.*atan2(p.y,p.x+1.e-6)+.39),.044)*smoothstep(.06,.17,s);
    return .654*max(p.z-.213,r-taper-collar+hub+groove+flutes+panel);
}
fn inlet_light(p:vec3f,eye:vec3f)->vec3f {
    if p.z>.208 {
        let r=length(p.xy);
        let weld=band(r-.621,.013)+.54*band(r-.498,.012);
        return vec3f(.028,.02,.017)+weld*vec3f(.21,.082,.036);
    }
    let d=vec2f(.0033,0.);
    let g=vec3f(surface(p+d.xyy)-surface(p-d.xyy),surface(p+d.yxy)-surface(p-d.yxy),
                surface(p+d.yyx)-surface(p-d.yyx));
    let n=normalize(g);
    let v=normalize(eye-p);
    let key=vec3f(-1,0,0);
    let rim=pow(1.-saturate(dot(n,v)),3.);
    let interlock=band(p.z+.129,.046)+.56*band(p.z+.018,.031);
    let sun=max(0.,dot(n,key));
    let wear=noise::grain3(p*vec3f(34,34,147))-.5;
    let metal=vec3f(.252,.132,.061)*(1.+.51*wear+.52*interlock);
    let refl=reflect(-v,n);
    let edge=pow(max(0.,dot(refl,normalize(vec3f(-.46,.89,-.37)))),18.);
    let stripe=pow(max(0.,dot(refl,normalize(vec3f(.84,.12,-.53)))),22.);
    let shine=pow(max(0.,dot(refl,key)),30.)+edge*.53;
    let occlusion=mix(1.,.35,smoothstep(-.09,.46,p.z));
    let sky=max(0.,dot(normalize(vec3f(.42,.85,-.45)),n));
    let reflected=vec3f(.17,.169,.168)*(stripe+.11*sky*sky);
    return occlusion*(metal*(.071+.23*sky+3.*sun)+reflected
        +vec3f(1.9,1.01,.52)*(.26*rim+.95*shine+.32*interlock*(.21+sky))*(1.+.87*wear));
}
@fragment fn expose(@builtin(position) px:vec4f)->@location(0) vec4f {
    let lens=WindTunnel[1];
    let size=vec2f(clock::frame.size.xy);
    let uv=(px.xy-.5*size)*vec2f(1,-1)/size.y;
    let jitter=noise::rnd(u32(px.x)+u32(px.y)*u32(size.x))-.5;
    let angle=lens.y+(lens.w-1.)*clock::frame.eye.w;
    let axis=vec3f(cos(angle),-sin(angle),0.);
    let view=cos(lens.x)*axis+sin(lens.x)*vec3f(0,0,1);
    let up=vec3f(sin(angle),cos(angle),0.);
    let right=cross(view,up);
    let eye=vec3f(0,0,1.87)+15.*view;
    let ray=normalize(-view+(.487/lens.z)*(right*uv.x+up*uv.y));
    let inverse=1./select(ray,vec3f(1.e-7),abs(ray)<vec3f(1.e-7));
    let a=(vec3f(-5,-5,-2.15)-eye)*inverse;
    let b=(vec3f(5,5,7.48)-eye)*inverse;
    let lo=min(a,b);
    let hi=max(a,b);
    let start=max(max(lo.x,lo.y),lo.z);
    let end=min(min(hi.x,hi.y),hi.z);
    let bloom=exp(-1.59*dot(uv-vec2f(.24,.29),uv-vec2f(.24,.29)));
    var base=mix(vec3f(.0017,.002,.003),vec3f(.016,.019,.025),bloom);
    // Intersect the solid separately, so the first visible near-side
    // strand occludes the shoulder and the far side goes behind it.
    var depth=start;
    for(var j=0u;j<86u && depth<end;j++){
        let p=eye+ray*depth;
        let d=surface(p);
        if d<=.0015 {
            base=inlet_light(p,eye);
            break;
        }
        depth+=d;
    }
    let forward=pow(saturate(.5-.5*ray.x),3.);
    let warm=vec3f(3.62,1.493,.526)*(.514+.977*forward);
    let step_m=.048;
    var tr=1.;
    var radiance=vec3f(0.);
    let until=min(end,depth);
    for(var t=start+(.5+.85*jitter)*step_m;t<until;t+=step_m){
        let p=eye+t*ray;
        if p.z< -.36 {continue;}
        let cloud=field::read_wake(p);
        if cloud.x<=.0003 {continue;}
        let scattered=warm*cloud.y+vec3f(.064,.094,.151)*cloud.z+vec3f(.077,.034,.013)*cloud.w;
        let fraction=1.-exp(-1.36*step_m*cloud.x);
        radiance+=tr*fraction*scattered/cloud.x;
        tr*=1.-fraction;
        if tr<.002 {break;}
    }
    let x=(radiance+base*tr)*1.21*max(.47,1.-.29*dot(uv,uv));
    // Swapchain already performs the display transfer.
    let colour=saturate(x/(.78+x));
    return vec4f(saturate(colour*(1.+.052*jitter)),1.);
}
