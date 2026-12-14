// The browser advances one opposite pair at a time. Compute avoids a load
// and store of the full HDR attachment for each small Metal scissor.
// The next dispatch reads only its own lane. A 128 x 32 scratch tile
// bounds memory independently of film size.
struct PairRecord { state:FilmProgress, stars:vec4f }
@group(2) @binding(0) var<storage,read_write> pairs:array<PairRecord>;
@group(2) @binding(1) var hdr:texture_storage_2d<rgba16float,write>;
@group(2) @binding(2) var<uniform> tile:vec4u;
@compute @workgroup_size(8,8)
fn pairFilm(@builtin(global_invocation_id) id:vec3u) {
    let pixel=tile.xy+id.xy;
    if any(pixel>=frame.size.xy) {return;}
    let key=id.x+128u*id.y;
    if tile.z>0u {
        exposure=pairs[key].state;
        if exposure.complete!=0u {return;}
        starSum=pairs[key].stars;
    }
    let color=expose(vec4f(vec2f(pixel)+.5,0.,1.),2*i32(tile.z+1u));
    pairs[key]=PairRecord(exposure,starSum);
    if exposure.complete!=0u {textureStore(hdr,pixel,color);}
}
