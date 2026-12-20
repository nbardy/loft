// Adaptive confidence-driven trace kernel.
// When Lens[16].x (minSpp) > 0 and Paths[i].state.w >= 1.0 (converged),
// skip ray tracing immediately and mark Paths[i].depth = 0xffffffffu.
{{VIEW}}
{{GEOMETRY}}
@group(1) @binding(6) var<storage,read> Stock:array<u32>;
@group(2) @binding(0) var<storage,read> Tree:array<vec4u>;
@group(2) @binding(1) var<storage,read> Exposure:array<vec4u>;
@group(2) @binding(2) var<storage,read_write> Paths:array<CineRecord>;
@group(3) @binding(0) var KeyDepth:texture_depth_2d;
@group(3) @binding(1) var BulbMean:texture_2d<f32>;
fn bvhRow(i:u32)->vec4u {return Tree[i];}
fn alloy_load(i:u32)->u32 {return Stock[i];}
{{BVH}}
{{SAMPLING}}
{{ADAPTIVE}}
{{LAYERS}}
{{PBR_LAYERS}}
{{STOCK_SHADER}}
{{TRANSPORT}}
const STARS_ROW = 18u;
{{SKY}}
{{HANGAR}}
{{GAS_SHADER}}
{{INSTRUMENTS}}
{{FINISH}}
{{LAMPS}}
{{STRIP}}
{{WORLD}}

@compute @workgroup_size(8,8)
fn trace(@builtin(global_invocation_id) id:vec3u) {
    let stepPx=max(1u,u32(Lens[11].w));
    let px=id.xy*stepPx;
    if any(px>=frame.size.xy) {return;}
    let strip=vec2u(Lens[11].xy);
    if strip.y>0u && (px.y<strip.x || px.y>=strip.y) {return;}
    let i=px.x+px.y*frame.size.x;
    if i>=arrayLength(&Paths) {return;}
    let index=Exposure[0].x-1u;
    let prevState=Paths[i].state;
    // Adaptive early exit: converged pixels skip tracing completely.
    if adaptive_should_skip(index,stepPx,Lens[16].x,prevState) {
        Paths[i].depth=ADAPTIVE_SKIP_SENTINEL;
        return;
    }
    camera();
    planetVariant=u32(Lens[19].x);
    planetChart=0.;
    let cell=vec2f(min(vec2u(stepPx),frame.size.xy-px));
    let film=vec2f(px)+select(.5*cell,pmj_pair(px,index,0u),stepPx==1u);
    let sensor=boreRay(film,0.);
    let aperture=cineDisk(pmj_pair(px,index,1u))*Lens[12].x;
    let offset=rightAxis*aperture.x+upAxis*aperture.y;
    let d=normalize(sensor*Lens[4].w-offset);
    let scale=dot(d,forwardAxis);
    let near=depthAB.y/(depthAB.x*scale);
    let ray=CineRay(eye+offset,d,near,0.,2.*extent.y*scale/dims.y*f32(stepPx));
    let limit=select({{DEPTH}}u,min({{DEPTH}}u,u32(Lens[12].z)),Lens[12].z>0.);
    let result=cineTrace(px,index,ray,limit);
    var rec=cinePack(result);
    rec.state=select(prevState,vec4f(0.),index==0u);
    Paths[i]=rec;
}
