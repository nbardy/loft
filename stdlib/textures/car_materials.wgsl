{{GABOR}}
{{HISTOGRAM}}
{{FLAKES}}
@group(1) @binding(0) var CarAlbedoAO: texture_storage_2d<rgba16float,write>;
@group(1) @binding(1) var CarNormalRM: texture_storage_2d<rgba16float,write>;
@group(1) @binding(2) var<storage,read_write> CarFlags: array<u32>;
@group(1) @binding(3) var FlakeGrade: texture_2d<f32>;
const tau = 6.283185307;
struct Finish { rgb: vec3f, ao: f32, slope: vec2f, rough: f32, mask: f32 }
fn paint(p: vec2f) -> Finish {
    let f = microflakes(p,167,176u,1./1024.,FlakeGrade);
    let peel = .025*vec2f(cos(tau*(23.*p.x+7.*p.y)),sin(tau*(13.*p.x-19.*p.y)));
    let tilt = {{FLAKE_SLOPE}}(f.grade,f.facet,.19);
    return Finish(mix(vec3f(.33,.012,.006),vec3f(.62,.070,.028),f.cover*(.13+.38*f.grade)),
        1.,peel+tilt*f.cover,.235-.06*f.cover,f.cover);
}
// One warp travels over two picks then under two, shifted one pick per end.
// Each bundle's convex cross-section and parallel filaments follow its own axis.
fn cloth(p: vec2f) -> vec3f {
    let q=p*24.;
    let d=fract(q)-.5;
    let crown=sqrt(max(vec2f(0),1.-3.98*d*d));
    let warp_lift=sin(tau*(floor(q.x)+.5-q.y+.5)/4.);
    let weft_lift=-sin(tau*(q.x-floor(q.y)-.5+.5)/4.);
    let heights=crown*(.76+.24*vec2f(warp_lift,weft_lift));
    let warp=smoothstep(-.06,.06,heights.x-heights.y);
    let filaments=mix(cos(tau*q.y*8.),cos(tau*q.x*8.),warp);
    return vec3f(.004*max(heights.x,heights.y)+.00009*filaments,warp,filaments);
}
fn tire_relief(p: vec2f) -> vec2f {
    let across=abs(fract(p.x)-.5)*2.;
    let lane=fract(4.*p.x);
    let travel=10.*p.y+.9*across+.28*floor(across*3.);
    let block=min(min(lane,1.-lane),abs(fract(travel)-.5));
    let grooves=1.-smoothstep(.034,.092,block);
    let siping=1.-smoothstep(.025,.08,abs(fract(3.*travel+.105*sin(tau*lane))-.5));
    let tread=1.-smoothstep(.72,.83,across);
    let ring=exp(-pow((across-.89)/.014,2.));
    let ribs=smoothstep(.91,.94,across)*(1.-smoothstep(.97,.99,across))*
        smoothstep(.2,.65,cos(tau*(62.*p.y+2.*across)));
    return vec2f(-.0065*tread*(grooves+.23*siping)+.0013*(ring+ribs),tread*max(grooves,.3*siping));
}
fn finish(id: u32,p: vec2f) -> Finish {
    let dx=vec2f(1./1024.,0);
    switch id {
        case 0u: { return paint(p); }
        case 1u: {
            let h=cloth(p);
            let grad=1024.*(vec2f(cloth(p+dx).x,cloth(p+dx.yx).x)-h.x);
            let bright=.018+.022*h.y+.006*h.z;
            return Finish(vec3f(.86,.96,1.)*bright,.83+30.*h.x,grad,.25+.07*(1.-h.y),h.y);
        }
        case 2u: {
            let h=tire_relief(p);
            let dust=tb_noise(p,vec2i(123,127),31u)*h.y;
            let grad=1024.*(vec2f(tire_relief(p+dx).x,tire_relief(p+dx.yx).x)-h.x);
            return Finish(vec3f(.025,.028,.031)+dust*vec3f(.043,.033,.021),1.-.53*h.y,grad,.60+.27*dust,h.y);
        }
        default: {
            let s=periodic_gabor(p,vec2i(7,97),1.56,1.7,1.9,87u);
            let d=periodic_gabor(p+dx.yx,vec2i(7,97),1.56,1.7,1.9,87u)-s;
            return Finish(vec3f(.61,.65,.69)*(.89+.065*clamp(s,-2.,2.)),1.,vec2f(0,.085*d),
                clamp(.32+.045*s,.17,.49),saturate(.5+.19*s));
        }
    }
}
var<workgroup> ready: u32;
@compute @workgroup_size(8,8)
fn bake(@builtin(workgroup_id) group: vec3u,@builtin(global_invocation_id) gid: vec3u,
        @builtin(local_invocation_index) lane: u32) {
    let slot=group.y*32u+group.x;
    if lane==0u {ready=CarFlags[slot];}
    if workgroupUniformLoad(&ready)!=0u {return;}
    for(var y=gid.y;y<2048u;y+=256u){for(var x=gid.x;x<2048u;x+=256u){
        let pixel=vec2u(x,y);
        let s=finish(x/1024u+2u*(y/1024u),(vec2f(pixel%1024u)+.5)/1024.);
        let normal=normalize(vec3f(-s.slope,1));
        textureStore(CarAlbedoAO,pixel,vec4f(s.rgb,saturate(s.ao)));
        textureStore(CarNormalRM,pixel,vec4f(.5+.5*normal.xy,s.rough,s.mask));
    }}
    if lane==0u {CarFlags[slot]=1u;}
}
