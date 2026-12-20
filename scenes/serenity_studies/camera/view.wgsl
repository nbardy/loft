// Camera study fork of ../../orbital_burn/fitted-view.wgsl: camera gates from Lens row 11.
// The simulation owns drive and emission. A camera change writes just Lens.
struct Drive {
    draw:vec4u, stats:vec4f, drive:vec4f, port:vec4f, starboard:vec4f, spill:vec4f,
    supply:vec4f, clock:vec4f, pilot:vec4f, rings:vec4f,
}
struct Sprite { posGlow:vec4f, velocityEscape:vec4f, clock:vec4f, strike:vec4f }
@group(1) @binding(0) var<storage,read> Lens:array<vec4f>;
@group(1) @binding(1) var<storage,read> Vessel:array<Drive>;
@group(1) @binding(2) var<storage,read> Sprites:array<Sprite>;

var<private> eye:vec3f;
var<private> rightAxis:vec3f;
var<private> upAxis:vec3f;
var<private> forwardAxis:vec3f;
var<private> sunDir:vec3f;
var<private> planetAxis:vec3f;
var<private> planetCos:f32;
var<private> cityLights:bool;
var<private> extent:vec2f;
var<private> depthAB:vec2f;
var<private> bus:f32;
var<private> polished:f32;
var<private> power:f32;
var<private> instant:f32;
var<private> channel:i32;
var<private> sunFrame:mat3x3f;
var<private> shadowWindow:vec3f;
var<private> hangar:bool;
var<private> flying:bool;
var<private> dims:vec2f;
var<private> jitter:f32;
var<private> travel:f32;
var<private> heat:f32;
var<private> thrust:f32;

fn camera() {
    hangar=Lens[10].y>0.;
    channel=i32(Lens[0].y);
    eye=Lens[1].xyz; instant=Lens[1].w;
    rightAxis=Lens[2].xyz; bus=Lens[2].w;
    upAxis=Lens[3].xyz; polished=Lens[3].w;
    forwardAxis=Lens[4].xyz;
    extent=Lens[5].xy; depthAB=Lens[5].zw;
    sunDir=Lens[6].xyz; flying=Lens[6].w>0.;
    planetAxis=Lens[7].xyz; cityLights=Lens[7].w>0.;
    planetCos=select(.49,.56,cityLights);
    dims=Lens[8].xy; travel=Lens[8].z;
    shadowWindow=Lens[9].xyz;
    let sa=normalize(vec3f(sunDir.z,0.,-sunDir.x));
    sunFrame=transpose(mat3x3f(sa,cross(sunDir,sa),sunDir));
    let state=Vessel[0].drive;
    heat=state.y; thrust=state.z;
    power=Lens[8].w;
    if flying {
        let intensity=.17+.89*state.w+.94*heat+.64*thrust;
        power*=min(2.3,intensity)*(.09+.91*smoothstep(4.2,7.33,instant));
    }
}

fn project(p:vec3f,offset:f32)->vec4f {
    let q=p-eye;
    let d=dot(q,forwardAxis);
    let gate=vec2f(dot(q,rightAxis),dot(q,upAxis))/extent;
    return vec4f(gate+offset*vec2f(.5,.25)*d/dims, depthAB.x*d-depthAB.y,d);
}
// Camera study: the film tied four switches to where its camera was at fixed
// film seconds. Lens row 11 carries them so a new path can move them:
// (hull and sky appear, ember look fully exterior, bore fade starts, bore gone).
// The film's values are (4, 6.7, 5.55, 7.15).
fn gates()->vec4f {return Lens[11];}
fn noHull()->bool { return flying && (instant<gates().x || instant>=14.48); }
// Undo this exposure's project() offset for both the wall and its sparks.
fn boreRay(pos:vec2f,offset:f32)->vec3f {
    let pixel=(pos-.5*dims)*vec2f(1.,-1.)-offset*vec2f(.25,.125);
    let uv=pixel*(2.*extent/dims);
    return forwardAxis+uv.x*rightAxis+uv.y*upAxis;
}
fn boreAlpha(rd:vec3f)->f32 {
    let g=gates();
    if !flying || instant>=g.w {return 0.;}
    if instant<g.x {return 1.;}
    if rd.z<=0. {return 0.;}
    let lip=eye.xy+rd.xy*((-2.252-eye.z)/rd.z);
    let depth=dot(vec3f(0.,0.,-2.252)-eye,forwardAxis);
    let footprint=2.*extent.y*depth/dims.y;
    let edge=(.080-length(lip))/max(1.e-9,footprint);
    return saturate(.5+edge)*(1.-smoothstep(g.z,g.w,instant));
}
@vertex fn screen(@builtin(vertex_index) i:u32)->@builtin(position) vec4f {
    return vec4f(f32(i&1u)*4.-1.,f32(i&2u)*2.-1.,0.,1.);
}

// intakeTint was authored for a display canvas. Invert the fitted film's
// sRGB and rational shoulder at .98 exposure before mixing into the HDR pass.
fn boreRadiance(tint:vec3f)->vec3f {
    let c=saturate(tint);
    let y=select(c/12.92,pow((c+.055)/1.055,vec3f(2.4)),c>vec3f(.04045));
    let a=2.51-2.43*y;
    let b=.59*y-.03;
    return (b+sqrt(b*b+.56*a*y))/(1.96*a);
}
