// A short two-second transport buffer for each of the nine runners.
// Its tail shares the optical pass with crumbling crust. These grains
// return locally. They never debit either of the two bed simulations.
struct Node { pos:vec4f, uv:vec4f }
struct Mote { p:vec4f, d:vec4f }
@group(1) @binding(0) var<storage,read_write> CrumbMotes:array<Mote>;
@group(1) @binding(1) var<storage,read> Shell:array<Node>;
@group(1) @binding(2) var<storage,read> Rigs:array<vec4f>;
@group(1) @binding(3) var<storage,read> SandHistory:array<vec2f>;
{{BED}}
{{NOISE}}
{{DEPOSIT}}
{{SAMPLE}}
{{DRAG}}
@compute @workgroup_size(64) fn whisk(@builtin(global_invocation_id) id:vec3u) {
    let i=id.x;
    let k=122880u+i;
    CrumbMotes[k]=Mote(vec4f(0.),vec4f(0.));
    let ctrl={{SLED}}();
    let slot=i/2048u;
    let s=8u*(slot/3u);
    if ctrl.x<=0. || ctrl.w<=0. || Rigs[s].w==0. {return;}
    let t=frame.eye.w;
    let keytime=floor(t*1024.);
    let emitted=keytime-f32((bitcast<u32>(i32(keytime))-i)&2047u);
    let age=t-emitted/1024.;
    let seed=bitcast<u32>(i32(emitted))+slot*0x7f4a7c15u;
    let axis=vec2f(Rigs[s+1u].w,Rigs[s+2u].w);
    let side=vec2f(-axis.y,axis.x)*select(-1.,1.,rnd(seed)>.5);
    // Back up by ground speed to find the contact at emission. The
    // centre of an old streak must not continue moving with the shoe.
    let centre=Rigs[s+4u+slot%3u].xz;
    let xz=centre+axis*(.036+.292*rnd(seed+633u)-ctrl.x*age)+side*.114;
    let bottom=triangle_height(xz);
    let start=vec3f(xz.x,bottom+.047,xz.y);
    let spur=rnd(seed+21372u);
    let velocity=ctrl.x*(side*(.114+.316*rnd(seed+28749u))+axis*(.028+.191*rnd(seed+61u)));
    let slope=triangle_height(xz+.061*velocity)-bottom;
    let up=ctrl.x*(.14+.499*spur*spur)+slope/.061;
    let raw=vec3f(velocity.x,up,velocity.y);
    let v=raw*min(1.,ctrl.x/max(.001,length(raw)));
    let climate={{WEATHER}}();
    let wind=vec3f(climate.x,0,climate.y);
    let release=vec2f(0,.212+.514*rnd(seed+23u));
    let p=sand_flight(start,v,age,wind,release);
    if p.y<triangle_height(p.xz) {return;}
    for(var u=1u;u<5u;u++){
        let m=sand_flight(start,v,age*.2*f32(u),wind,release);
        if m.y<triangle_height(m.xz) {return;}
    }
    let a=sand_flight(start,v,max(0.,age-{{CURRENT}}().z),wind,release);
    let volume=.00220115241*ctrl.x*.1/1024.;
    CrumbMotes[k]=Mote(vec4f(p,volume),vec4f(p-a,.62+.47*rnd(seed+18u)));
}
