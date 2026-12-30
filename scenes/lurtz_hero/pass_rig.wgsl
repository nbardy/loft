// SPDX-License-Identifier: Apache-2.0
//@import "common_abi.wgsl"
//@import "../../stdlib/character/uruk_oral_lips.wgsl"

@group(1) @binding(0) var<storage,read> HeadGeom: array<vec4u>;
@group(2) @binding(0) var<storage,read_write> SculptOut: array<vec4f>;

fn ur_dentition(p: vec3f, upper: bool, tooth: bool, driver: u32, gape: f32) -> vec3f {
    var q = p;
    if tooth {
        let local = (vec2f(vec2u(driver,driver>>8u)&vec2u(255u))-128.)/16.;
        let height = f32((driver>>16u)&255u)/255.;
        q = ural_crown(p,upper,local,height,(driver&0x1000000u)!=0u,driver>>25u);
    }
    return ural_arch(q,upper,tooth,gape);
}

@compute @workgroup_size(64)
fn ur_rig_cs(@builtin(global_invocation_id) id: vec3u) {
    let i = id.x;
    if i>=arrayLength(&HeadGeom) { return; }
    let row = HeadGeom[i];
    let p = vec3f(vec3u(row.x,row.x>>16u,row.y)&vec3u(65535u))/128.-vec3f(256,0,256);
    let flags = row.y>>16u;
    let tissue = flags&7u;
    let tooth = (flags&32u)!=0u;
    let exterior = (flags&64u)!=0u;
    let ring = f32((flags>>9u)&7u);
    // Negative at the rolled crest, positive only inside the swept tube.
    let code = flags>>12u;
    let nasal = select(0.,(f32(code)-2.)/13.,code!=0u);
    let snarl = ur_snarl();
    let gape = uruk_gape_mm(snarl,UR_SHAPE);
    var q: vec3f;
    switch tissue {
        case 0u: {
            let jaw = f32(row.w)/65535.;
            q = uruk_skin_position(p,jaw,exterior,snarl,UR_SHAPE);
            if ring>0. && ring<6. {
                q = ural_contact(q+ural_roll(p,jaw,ring,snarl),ring);
            }
        }
        case 1u,2u: { q = p-vec3f(0,0,UR_SHAPE.socket_mm); }
        case 3u,4u: { q = ur_dentition(p,tissue==3u,tooth,row.w,gape); }
        default: { q = p-vec3f(0,.74*gape*smoothstep(48.,107.,p.z),3.); }
    }
    SculptOut[3u*i] = vec4f(q,f32(tissue));
    SculptOut[3u*i+1u] = vec4f(p,bitcast<f32>(row.z));
    let height = f32((row.w>>16u)&255u)/255.;
    SculptOut[3u*i+2u] = vec4f(f32((flags>>3u)&1u),f32((flags>>4u)&1u),
        select(nasal,1.,tooth),select(ring,height,tooth));
}
