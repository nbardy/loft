// Inserts study: fireflies streaming along the feed line inside its sight
// glasses, toward the engine (from Lens[25] to Lens[26]). Drawn additively
// after the hull and before the glass, cut against the exposure's depth; it
// also throws a little warm light on the surfaces next to each ember.
// Rows: 25 line start + pipe radius, 26 line end + clock (s), 27-28.xy spans,
// 28.z ember count, 28.w mean speed (hull units / s).
{{VIEW}}
@group(3) @binding(0) var {{Z}}:texture_depth_multisampled_2d;
fn hash1(n:f32)->f32 {return fract(sin(n*127.1+311.7)*43758.5453);}
fn inSpan(s:f32)->f32 {
    let e=.012;
    let a=smoothstep(Lens[27].x,Lens[27].x+e,s)*(1.-smoothstep(Lens[27].y-e,Lens[27].y,s));
    let b=smoothstep(Lens[27].z,Lens[27].z+e,s)*(1.-smoothstep(Lens[27].w-e,Lens[27].w,s));
    let c=smoothstep(Lens[28].x,Lens[28].x+e,s)*(1.-smoothstep(Lens[28].y-e,Lens[28].y,s));
    return max(a,max(b,c));
}
@fragment fn embers(@builtin(position) pos:vec4f)->@location(0) vec4f {
    let count=u32(Lens[28].z);
    if count==0u {discard;}
    camera();
    if channel!=0 {discard;}
    let rd=normalize(boreRay(pos.xy,{{SIGN}}));
    let z=textureLoad({{Z}},vec2i(pos.xy),0);
    let depth=depthAB.y/max(1.e-7,depthAB.x-z);
    let along=max(1.e-4,dot(rd,forwardAxis));
    let tScene=select(depth/along,1.e9,z>=1.);
    let surface=eye+rd*tScene;
    let a=Lens[25].xyz; let radius=Lens[25].w;
    let b=Lens[26].xyz; let clock=Lens[26].w; let speed=Lens[28].w;
    let span=length(b-a); let dir=(b-a)/span;
    let p1=normalize(cross(dir,vec3f(0.,1.,0.)));
    let p2=cross(dir,p1);
    let sSurf=dot(surface-a,dir)/span;
    let surfWindow=inSpan(sSurf);
    var colour=vec3f(0.);
    for(var k=0u;k<count;k++){
        let seed=f32(k);
        // Uneven spacing and speed, with a slow surge that bunches them.
        let v=speed*(.7+.6*hash1(seed+3.));
        let s=fract(hash1(seed)+clock*v/span+.025*sin(clock*1.9+seed*1.3));
        let vis=inSpan(s);
        if vis<=0. {continue;}
        let ang=6.2832*hash1(seed+5.)+clock*(1.5+2.*hash1(seed+9.));
        let r=radius*.55*sqrt(hash1(seed+7.));
        let p=a+dir*s*span+(p1*cos(ang)+p2*sin(ang))*r;
        // A few flash as they pass: a sharp pulse on a slow per-ember cycle.
        let flash=pow(max(0.,sin(clock*(3.+2.*hash1(seed+17.))+seed*2.3)),24.)*step(.55,hash1(seed+11.));
        let glow=(.45+.55*hash1(seed+13.)+3.*flash)*vis;
        let t=dot(p-eye,rd);
        if t>0. && t<tScene {
            let d=length(eye+rd*t-p);
            let core=exp(-(d*d)/(.0015*.0015));
            let halo=exp(-d/.0038);
            colour+=glow*(vec3f(1.,.82,.42)*5.5*core+vec3f(1.,.42,.08)*.55*halo+vec3f(1.,.32,.05)*.08*exp(-d/.007));
            // Warm bounce only on surfaces behind the ember inside the sight-glass
            // span (never bleeding through opaque foreground collars or brackets).
            if z<1. && surfWindow>0. {
                let q=surface-p;
                colour+=glow*surfWindow*vec3f(1.,.36,.06)*.0000026/(dot(q,q)+.00006);
            }
        }
    }
    return vec4f(colour,1.);
}
