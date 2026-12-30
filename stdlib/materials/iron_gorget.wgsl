// SPDX-License-Identifier: Apache-2.0
//@import "../noise/bcc_field.wgsl"
// Closed shoulder mantle in horizontal sections. x/z are the half axes,
// y the side elevation, w the additional dip of the front breastplate.
// The two returns below the rolled edge separate hide from steel.
const GORGET_SECTIONS = array<vec4f,25>(
    vec4f( 58,163, 61,26), vec4f( 79,188, 82,40), vec4f( 86,199, 91,45),
    vec4f( 91,203, 95,46), vec4f( 95,203, 98,46), vec4f( 98,199,101,45),
    vec4f( 98,192,101,45), vec4f(103,178,111,48), vec4f(106,177,113,48),
    vec4f(109,181,116,49), vec4f(113,181,119,50), vec4f(118,178,121,51),
    vec4f(131,174,126,54), vec4f(157,171,134,65), vec4f(188,165,141,78),
    vec4f(210,155,145,85), vec4f(219,146,146,86), vec4f(220,141,145,86),
    vec4f(216,139,142,86), vec4f(212,136,140,86), vec4f(219,129,142,86),
    vec4f(235,107,148,84), vec4f(250, 82,153,83), vec4f(265, 48,157,80),
    vec4f(270,-48,158,52));
const GORGET_COUNT = 96u*24u*6u;

struct GorgetVertex {
    p: vec3f,
    n: vec3f,
    chart: vec3f,
}

fn gorget_point(a: f32, row: u32) -> vec3f {
    let profile = GORGET_SECTIONS[row];
    let c = cos(a);
    let s = sin(a);
    let keel = exp(-31.*abs(s))*max(0.,c);
    let dip = max(0.,c)*(.69+.31*(1.-abs(s)));
    let relief = smoothstep(8.,12.,f32(row))*(5.8*keel+1.4*sin(8.*a));
    return vec3f(profile.x*s,profile.y-profile.w*dip+2.6*sin(a*3.),
                 profile.z*c+relief-4.);
}

fn gorget_vertex(i: u32) -> GorgetVertex {
    let cell = i/6u;
    let offset = array<vec2u,6>(vec2u(0),vec2u(1,0),vec2u(1),vec2u(1),vec2u(0,1),vec2u(0))[i%6u];
    let row = cell/96u+offset.y;
    let a = 6.2831853*(f32(cell%96u+offset.x)/96.-.5);
    let p = gorget_point(a,row);
    let down = gorget_point(a,min(24u,row+1u))-gorget_point(a,max(row,1u)-1u);
    let side = gorget_point(a+.002,row)-gorget_point(a-.002,row);
    return GorgetVertex(p,normalize(cross(down,side)),vec3f(a,f32(row),p.y));
}

struct GorgetFinish {
    albedo: vec3f,
    normal: vec3f,
    alpha: f32,
    metal: f32,
}

fn gorget_finish(p: vec3f, normal: vec3f, chart: vec3f, fp: f32) -> GorgetFinish {
    let row = chart.y;
    let steel = smoothstep(8.,9.,row)*(1.-smoothstep(17.6,18.3,row))
              +smoothstep(19.7,20.3,row);
    let lip = max(1.-smoothstep(.14,.76,abs(row-10.)),1.-smoothstep(.08,.66,abs(row-16.5)));
    let patina = bcc_noise(p/11.5,375u);
    let pit = bcc_noise(p/1.4,361u);
    let score = bcc_noise(p*vec3f(.098,1.36,.44),351u);
    let rust = smoothstep(.15,.66,patina.x+.38*pit.x);
    let split = abs(chart.x)*106.;
    let seam = exp(-.37*split*split);
    // Soft embossed waxed leather seam indentation (no bright dashed collar marks).
    let d_collar = (row-6.45)*5.5;
    let collar_groove = exp(-d_collar*d_collar)*(1.-steel);
    let rivet = vec2f((fract(chart.x*4.)-.5)*31.,(row-12.)*10.);
    let r = length(rivet);
    let boss = 1.-smoothstep(2.3,3.05+fp,r);
    // Heavy oil-quenched blackened Isengard iron (no pewter/tin-foil gleam).
    let peen = bcc_noise(p/9.2,379u);
    let peen_grad = peen.yzw*(.55+.45*peen.x);
    let rub = steel*saturate(.65*lip+.28*max(0.,score.x)+.14*pit.x+.75*boss);
    let leather = vec3f(.026,.017,.012)*(.80+.36*patina.x+.22*pit.x);
    let plate = mix(vec3f(.010,.012,.015),vec3f(.038,.018,.010),rust);
    let base = mix(mix(leather,plate,steel),vec3f(.125,.124,.118),.56*rub);
    let trans = vec3f(cos(chart.x),0,-sin(chart.x));
    let dent = boss*(rivet.x*trans-vec3f(0,rivet.y,0))*.28;
    let groove_n = (d_collar*.22)*collar_groove*vec3f(0,1,0);
    let grit = .092*pit.yzw+.115*steel*peen_grad+.028*score.yzw*(1.-smoothstep(.25,.65,fp));
    let n = normalize(normal+dent+grit+groove_n);
    let alpha = mix(.60,.44,steel)+.14*rust-.14*rub;
    let metal = steel*saturate(.82-.54*rust+.18*rub);
    return GorgetFinish(base*(1.-.22*collar_groove)*(1.-.82*seam),n,alpha,metal);
}
