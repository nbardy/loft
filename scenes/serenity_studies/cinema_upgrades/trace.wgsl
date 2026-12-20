{{HISTORY}}
{{VIEW}}
{{GEOMETRY}}
@group(1) @binding(6) var<storage,read> Stock:array<u32>;
@group(2) @binding(0) var<storage,read> Tree:array<vec4u>;
@group(2) @binding(1) var<storage,read> Exposure:array<vec4u>;
@group(2) @binding(2) var<storage,read_write> Paths:array<CineHistory>;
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

fn moment(c:vec3f)->vec4f {
    let y=dot(c,vec3f(.2126,.7152,.0722));
    return vec4f(c,y*y);
}
fn finiteLight(c:vec3f)->vec3f {
    return select(vec3f(0.),clamp(c,vec3f(0.),vec3f(65000.)),all(abs(c)<vec3f(1.e20)));
}

@compute @workgroup_size(8,8)
fn trace(@builtin(global_invocation_id) id:vec3u) {
    let stepPx=max(1u,u32(Lens[11].w));
    let px=id.xy*stepPx;
    if any(px>=frame.size.xy) {return;}
    let strip=vec2u(Lens[11].xy);
    if strip.y>0u && (px.y<strip.x || px.y>=strip.y) {return;}
    let i=px.x+px.y*frame.size.x;
    if i>=arrayLength(&Paths) {return;}
    var h=Paths[i];
    if h.epoch!=Exposure[0].x {
        h=CineHistory();
        h.epoch=Exposure[0].x;
    }
    let index=u32(h.state.x);
    if adaptive_should_skip(index,stepPx,Lens[16].x,h.state) {return;}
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
    let r=cineTrace(px,index,ray,limit);
    let key=finiteLight(r.direct);
    let diffuse=finiteLight(r.diffuse);
    let glossy=finiteLight(r.glossy);
    let base=saturate(r.pigment);
    let metal=saturate(r.metal);
    let n=h.state.x;
    let w=1./(n+1.);
    h.key=(n*h.key+vec4f(key,saturate(r.transmission)))*w;
    h.diffuse=(n*h.diffuse+moment(diffuse))*w;
    h.glossy=(n*h.glossy+moment(glossy))*w;
    h.geometry=(n*h.geometry+r.geometry)*w;
    h.albedo=(n*h.albedo+vec4f(base*(1.-metal),saturate(r.rough)))*w;
    h.f0=(n*h.f0+mix(vec3f(.04),base,metal))*w;
    h.state=adaptive_step(h.state,index+1u,stepPx,key+diffuse+glossy,Lens[16].x,Lens[16].y);
    Paths[i]=h;
}
