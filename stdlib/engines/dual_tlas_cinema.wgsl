// SPDX-License-Identifier: Apache-2.0
{{SCENE}}
{{RAYS}}
{{LIGHT}}
{{MATERIAL}}
{{SOBOL}}
{{CAMERA_STATE}}

@group(2) @binding(0) var<storage,read_write> DualExposure: array<vec4f>;
@group(2) @binding(1) var<storage,read_write> DualAlbedo: array<vec4f>;
@group(2) @binding(2) var<storage,read_write> DualNormal: array<vec4f>;
struct DualFilmState { camera: FilmCamera, size: vec4u }
@group(2) @binding(3) var<storage,read_write> DualCamera: array<DualFilmState>;

fn dual_offset(h: DualHit) -> vec3f {
    let a = abs(h.position);
    return h.position+h.geometric*(2e-6*(1.+max(a.x,max(a.y,a.z))));
}
fn dual_cosine(n: vec3f, xi: vec2f) -> vec3f {
    let axis = select(vec3f(0,1,0),vec3f(1,0,0),abs(n.y)>.99);
    let t = normalize(cross(axis,n));
    let phi = DUAL_TAU*xi.x;
    return sqrt(xi.y)*(cos(phi)*t+sin(phi)*cross(n,t))+sqrt(1.-xi.y)*n;
}
struct DualSample { radiance: vec3f, albedo: vec3f, normal: vec3f }
fn dual_sample(pixel: vec2u, index: u32, key: u32) -> DualSample {
    // The shared Sobol table has eight bits. Shift each subsequent 256-sample block.
    let scramble = key ^ ((index>>8u)*0x9e3779b9u);
    let offset = vec2f(sobol(index,0u,scramble),sobol(index,1u,scramble));
    var ray = dual_camera_ray(vec2f(pixel)+offset);
    var sample = DualSample(vec3f(0),vec3f(0),vec3f(0));
    var throughput = vec3f(1);
    for (var bounce=0u; bounce<5u; bounce++) {
        let view = -ray.direction;
        let hit = dual_face_camera(dual_trace(ray,false),view);
        if hit.id==DUAL_EMPTY {
            sample.radiance += throughput*dual_sky(ray.direction);
            break;
        }
        let s = dual_material(hit,view);
        let albedo = clamp(s.albedo,vec3f(0),vec3f(1));
        if bounce==0u { sample.albedo = albedo; sample.normal = hit.normal; }
        sample.radiance += throughput*s.emission;
        let origin = dual_offset(hit);
        if dot(hit.geometric,DUAL_SUN)>0. && dot(hit.normal,DUAL_SUN)>0. {
            if dual_trace(DualRay(origin,DUAL_SUN,0.,1e30),true).id==DUAL_EMPTY {
                sample.radiance += throughput*albedo*dual_sun_diffuse(hit.normal);
            }
        }
        let dim = 2u+2u*bounce;
        let d = dual_cosine(hit.normal,vec2f(sobol(index,dim,scramble),sobol(index,dim+1u,scramble)));
        if dot(d,hit.geometric)<=0. { break; }
        throughput *= albedo;
        if max(throughput.x,max(throughput.y,throughput.z))==0. { break; }
        ray = DualRay(origin,d,0.,1e30);
    }
    return sample;
}
@compute @workgroup_size(8,8) fn expose(@builtin(global_invocation_id) g: vec3u) {
    if any(g.xy>=frame.size.xy) { return; }
    let i = g.y*frame.size.x+g.x;
    if i>=arrayLength(&DualExposure) { return; }
    let same = same_camera(DualCamera[0].camera,film_camera()) && all(DualCamera[0].size.xy==frame.size.xy);
    var exposure = select(vec4f(0),DualExposure[i],same);
    var albedo = select(vec3f(0),DualAlbedo[i].xyz,same);
    var normal = select(vec3f(0),DualNormal[i].xyz,same);
    let start = u32(exposure.w);
    let count = min(65535u-start,u32(clamp({{BATCH}}(),0.,32.)));
    for (var n=0u; n<count; n++) {
        let s = dual_sample(g.xy,start+n,i);
        exposure += vec4f(s.radiance,1);
        albedo += s.albedo;
        normal += s.normal;
    }
    DualExposure[i] = exposure;
    DualAlbedo[i] = vec4f(albedo,0);
    DualNormal[i] = vec4f(normal,0);
}
@compute @workgroup_size(1) fn remember() {
    DualCamera[0] = DualFilmState(film_camera(),frame.size);
}
