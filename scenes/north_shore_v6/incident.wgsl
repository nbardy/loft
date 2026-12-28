// Prefix sums of (width+1)*(height+1)*organ_count from CHARTS. Shared
// corners have one writer. A chart boundary never aliases another organ.
const LIGHT_BASE=array<u32,19>(
    0u,12513u,23474u,33077u,37977u,53889u,67978u,134284u,145570u,158881u,
    195169u,228709u,279109u,287782u,290278u,292518u,292705u,301273u,301753u);
struct LightTriangle { sites:vec3u, weights:vec3f }
fn light_triangle(id:u32,local:vec2f)->LightTriangle {
    if id>=MACRO && id<MOSS_START {
        // Four stations at odd rings of the eight-segment curved stem.
        let t=clamp(4.*local.x-.5,0.,3.);
        let j=min(u32(t),2u);let f=t-f32(j);
        let a=LIGHT_BASE[18]+4u*(id-MACRO)+j;
        return LightTriangle(vec3u(a,a+1u,a),vec3f(1.-f,f,0));
    }
    var idx=id;var uv=local;
    if id>=MOSS_START {
        idx=u32(Patches[id].p[0].w);
        uv=unpack_uv(Patches[id].n[2].w);
    }
    var k=0u;
    while idx>=CHARTS[k+1u].x {k++;}
    let grid=CHARTS[k];let offset=idx-grid.x;
    let stride=grid.y+1u;
    let a=LIGHT_BASE[k]+offset%grid.y+(offset/grid.y+offset/(grid.y*grid.z))*stride;
    // Match the traced mesh diagonal. The live raster also passes fine-cell
    // coordinates here, independent of its decimated geometry and texture UV.
    let mid=select(1u,stride,uv.y>uv.x);
    return LightTriangle(a+vec3u(0u,mid,stride+1u),
        vec3f(1.-max(uv.x,uv.y),abs(uv.x-uv.y),min(uv.x,uv.y)));
}

// Nine signed RGB moments (144 B), direct visibility, readiness, immersion and 24
// unsigned HDR sectors. The whole record occupies 256 bytes.
struct LightField { diffuse:DiffuseSH, sources:vec2f, ready:f32, depth:f32, sectors:array<u32,24> }
