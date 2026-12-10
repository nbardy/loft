{{GABOR}}
@group(1) @binding(0) var SkinMap: texture_storage_2d<rgba16float,write>;
@group(1) @binding(1) var EyeMap: texture_storage_2d<rgba16float,write>;
@group(1) @binding(2) var LinenMap: texture_storage_2d<rgba16float,write>;
@group(1) @binding(3) var<storage,read_write> SkinMapReady: array<u32>;
const TAU = 6.2831853;

fn dermis(uv: vec2f) -> vec4f {
    let warp = vec2f(tb_noise(uv,vec2i(6),7u),tb_noise(uv,vec2i(7),17u))-.5;
    let p = uv+.035*warp;
    // Nearest jittered follicle in a toroidal, locally stretched domain.
    let cells = vec2i(69,84);
    let q = p*vec2f(cells);
    var dist = 2.;
    for(var j=-1;j<=1;j++){for(var i=-1;i<=1;i++){
        let k = vec2i(i,j);
        let h = tb_cell(vec2i(floor(q))+k,cells,23u);
        let v = fract(q)-vec2f(k)-.13-.74*vec2f(tb_uniform(h),tb_uniform(h+1u));
        dist=min(dist,dot(v,v));
    }}
    let furrow = periodic_gabor(p,vec2i(13,74),1.38+.65*warp.x,1.38,1.1,47u);
    let height = .54-.34*exp(-dist*36.)+.058*exp(-pow(abs(sqrt(dist)-.23)*12.,2.))-.12*smoothstep(.28,1.7,furrow);
    let tone = tb_noise(p,vec2i(9),103u);
    let blood = tb_noise(uv,vec2i(4),97u);
    return vec4f(height,.3+.43*tone+.09*exp(-dist*12.),.23+.55*blood,.32+.19*tone+.07*(1.-height));
}

fn eye_tissue(uv: vec2f) -> vec4f {
    let p = (uv-.5)*2.;
    let r = length(p);
    let a = atan2(p.y,p.x)/TAU+.5;
    let polar = vec2f(a,r);
    let ridge = .53+.034*sin(TAU*a*19.)+.026*sin(TAU*a*31.);
    let shifted = polar+vec2f(.012*sin(r*12.+TAU*a*5.)+.007*sin(TAU*a*13.+r*17.),0.);
    let stroma = periodic_gabor(shifted,vec2i(122,6),.09,1.5,.74,73u);
    let bundles = tb_noise(shifted,vec2i(94,6),149u);
    let crypt = smoothstep(.59,.87,bundles)*exp(-pow(abs(r-ridge)*8.,2.));
    let collarette = exp(-pow(abs(r-ridge)*55.,2.));
    let density = clamp(.53+.13*stroma+.31*(bundles-.5)+.19*collarette-.53*crypt,.03,1.);
    let limbus = 1.-.8*smoothstep(.72,.815,r);
    let pupil = smoothstep(.245,.26,r);
    let sclera = smoothstep(.813,.841,r);
    let vein = exp(-pow(abs(15.*sin(TAU*(13.*a+.12*sin(28.*r+TAU*7.*a)))),2.));
    let slope = .64*p*(1.-smoothstep(.77,.96,r));
    return vec4f(mix(pupil*limbus,1.3+.19*vein,sclera),density,slope);
}

fn linen(uv: vec2f) -> vec4f {
    let p = uv*48.+.13*vec2f(sin(TAU*(uv.y*3.+uv.x)),sin(TAU*(uv.x*4.-uv.y)));
    let c = vec2i(floor(p));
    // 2/2 twill: the two over-crossings move one end per pick.
    let over = ((c.x-c.y+96)&3)<2;
    let arch = sin(3.14159265*fract(p));
    let h = arch*arch + select(vec2f(0,.32),vec2f(.32,0),over);
    let warp = smoothstep(-.13,.13,h.x-h.y);
    let twist = mix(cos(TAU*(4.*p.y+1.*p.x)),cos(TAU*(4.*p.x-p.y)),warp);
    let slub = tb_noise(uv,vec2i(48,9),231u);
    return vec4f(.64*max(h.x,h.y)+.038*twist,warp,.5+.30*twist+.2*(slub-.5),
                 clamp(.25+.53*max(h.x,h.y)+.16*twist,0.,1.));
}

var<workgroup> done: u32;
@compute @workgroup_size(8,8)
fn bake(@builtin(workgroup_id) group: vec3u,@builtin(global_invocation_id) id: vec3u,@builtin(local_invocation_index) lane: u32){
    let slot=group.y*16u+group.x;
    if lane==0u {done=SkinMapReady[slot];}
    if workgroupUniformLoad(&done)!=0u {return;}
    for(var y=id.y;y<1024u;y+=128u){for(var x=id.x;x<1024u;x+=128u){
        let xy=vec2u(x,y);
        let uv=(vec2f(xy)+.5)/1024.;
        textureStore(SkinMap,xy,dermis(uv));
        textureStore(EyeMap,xy,eye_tissue(uv));
        textureStore(LinenMap,xy,linen(uv));
    }}
    if lane==0u {SkinMapReady[slot]=1u;}
}
