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
{{LAYERS}}
{{STOCK_SHADER}}
{{TRANSPORT}}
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
    // While navigating, shoot through the centre of a wider footprint.
    // Keep active lanes adjacent and store at the upper left of each cell.
    let stepPx=max(1u,u32(Lens[11].w));
    let px=id.xy*stepPx;
    if any(px>=frame.size.xy) {return;}
    // A zero interval requests the entire frame on native hosts. Offline
    // captures can bound the duration of each Metal command buffer.
    let strip=vec2u(Lens[11].xy);
    if strip.y>0u && (px.y<strip.x || px.y>=strip.y) {return;}
    let i=px.x+px.y*frame.size.x;
    if i>=arrayLength(&Paths) {return;}
    camera();
    let index=Exposure[0].x-1u;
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
    Paths[i]=cinePack(result);
}
