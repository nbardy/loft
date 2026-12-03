{{HAIR_SRC}}
{{GLINT_SRC}}
{{CLOTH_SRC}}

const SPECIMEN_RADIUS = 0.49;
const SPECIMEN_CENTERS = array<vec3f,3>(vec3f(-1.13,0.51,0),vec3f(0,0.51,0),vec3f(1.13,0.51,0));

@vertex fn specimen_vertex(@builtin(vertex_index) id: u32) -> @builtin(position) vec4f {
    let p = vec2f(f32((id<<1u)&2u),f32(id&2u));
    return vec4f(2.0*p-1.0,0,1);
}

fn specimen_ray(p: vec2f, image_size: vec2f, camera: vec3f) -> vec3f {
    let film = (2.0*p-image_size)*vec2f(1,-1)/image_size.y;
    let forward = normalize(vec3f(0,0.56,0)-camera);
    let right = normalize(cross(forward,vec3f(0,1,0)));
    return normalize(forward+0.233*(right*film.x+cross(right,forward)*film.y));
}

fn specimen_local(t: mat3x3f, w: vec3f) -> vec3f { return transpose(t)*w; }

fn specimen_chart(ray: vec3f, camera: vec3f, hit: vec3f, n: vec3f) -> vec2f {
    let div = min(dot(ray,n),-0.008);
    let delta = camera + ray*(dot(hit-camera,n)/div) - hit;
    return delta.xy;
}

fn specimen_lit(id: u32, basis: mat3x3f, wo: vec3f, l: vec3f, uv: vec2f,
                dx: vec2f, dy: vec2f, back_light: bool) -> vec3f {
    let wi = specimen_local(basis,l);
    if id == 0u {
        let width = max(length(dx),length(dy));
        let strand = 105.0*uv.x + 0.55*sin(12.0*uv.y+16.0*uv.x) + 0.17*sin(137.0*uv.x+23.0*uv.y);
        let detail = 1.0-smoothstep(0.22,0.8,105.0*width);
        let streak = detail*sin(6.2831853*strand);
        var p = {{HAIR_PRESET}}();
        p.sigma_a = {{PIGMENT}}(0.26+0.08*streak,0.19);
        p.beta_m = 0.29;
        p.beta_n = 0.35;
        p.h = 0.13*streak;
        // A sparse curved fiber shell remains lit just beyond the surface terminator.
        let shell = smoothstep(-0.66,0.14,wi.z)*(0.23+0.63*saturate(wi.z));
        let rim = 0.38*smoothstep(0.40,0.95,1.0-saturate(wo.z))
                  *smoothstep(0.05,0.72,-wi.z);
        let coverage = select(shell,max(shell,rim),back_light);
        return {{HAIR}}(p,wo,wi)*coverage;
    }
    if id == 1u {
        var p = {{GLINT_PRESET}}();
        p.glint_log_density = 21.2;
        p.glint_roughness = 0.12;
        // A broad, low-energy binder under the conducting flakes.
        let flakes = {{GLINT}}(wo,wi,uv,dx,dy,p.roughness,p.glint_log_density,p.glint_roughness,p.f0);
        return (0.82*flakes+vec3f(0.010,0.022,0.032))*saturate(wi.z);
    }
    let p = {{CLOTH_PRESET}}();
    // Warp runs along U. Offset each pick by one end to get a 2/2 twill.
    let cell = uv*65.0;
    let width = max(65.0*(abs(dx)+abs(dy)),vec2f(1e-5));
    let pick = floor(cell.y-0.5);
    let phase = 1.5707963*(cell.x-pick);
    let pick_blend = smoothstep(0.5-0.5*width.y,0.5+0.5*width.y,fract(cell.y-0.5));
    let end_blend = min(0.32+0.25*width.x,0.49);
    let warp = mix(smoothstep(end_blend,1.0-end_blend,0.5+0.5*cos(phase)),
                   smoothstep(end_blend,1.0-end_blend,0.5+0.5*sin(phase)),pick_blend);
    let mask = mix(mix(0.22,0.78,warp),0.5,smoothstep(0.24,0.8,max(width.x,width.y)));
    return {{CLOTH}}(p,wo,wi,mask)*saturate(wi.z);
}

@fragment fn specimen_fragment(@builtin(position) pixel: vec4f) -> @location(0) vec4f {
    let size = vec2f(frame.size.xy);
    let yaw = {{CAMERA_TURN}}();
    let camera = vec3f(3.9*sin(yaw),1.37,3.9*cos(yaw))*vec3f({{ZOOM}}(),1,{{ZOOM}}());
    let ray = specimen_ray(pixel.xy,size,camera);
    var nearest = 1e6;
    var specimen = 3u;
    for (var i = 0u; i < 3u; i++) {
        let oc = camera-SPECIMEN_CENTERS[i];
        let b = dot(oc,ray);
        let disc = b*b-dot(oc,oc)+SPECIMEN_RADIUS*SPECIMEN_RADIUS;
        if disc >= 0.0 {
            let depth = -b-sqrt(disc);
            if depth > 0.0 && depth < nearest {
                specimen = i;
                nearest = depth;
            }
        }
    }
    let line = pixel.y/size.y;
    var color = mix(vec3f(0.033,0.046,0.071),vec3f(0.011,0.019,0.033),line);
    if ray.y < -0.001 {
        let floor_hit = camera-ray*(camera.y/ray.y);
        var occlusion = 1.0;
        for (var i = 0u; i < 3u; i++) {
            let delta = (floor_hit-SPECIMEN_CENTERS[i]).xz;
            occlusion *= 1.0-0.76*exp(-dot(delta,delta)*12.0);
        }
        let pool = exp(-0.5*dot(floor_hit.xz,floor_hit.xz));
        color = mix(color,vec3f(0.075,0.089,0.114)*occlusion,0.78*pool);
    }
    if specimen < 3u {
        let hit = camera+nearest*ray;
        let local = hit-SPECIMEN_CENTERS[specimen];
        let n = normalize(local);
        let source = select(vec3f(1,0.18,0),vec3f(0,1,0),specimen==0u);
        let tangent = normalize(source-n*dot(n,source)+1e-6*cross(n,vec3f(0,0,1)));
        let basis = mat3x3f(tangent,cross(n,tangent),n);
        let wo = specimen_local(basis,-ray);
        let dx = specimen_chart(specimen_ray(pixel.xy+vec2f(1,0),size,camera),camera,hit,n);
        let dy = specimen_chart(specimen_ray(pixel.xy+vec2f(0,1),size,camera),camera,hit,n);
        let a = {{LIGHT_TURN}}();
        let key = normalize(vec3f(-0.52+0.42*sin(a),0.42,0.85*cos(a)));
        let rim = normalize(vec3f(0.71*cos(a),0.17+0.27*sin(a),-0.64));
        let fill = normalize(vec3f(0.40,0.16,0.9));
        color = vec3f(2.05,2.23,2.55)*specimen_lit(specimen,basis,wo,key,local.xy,dx,dy,false)
              + vec3f(3.30,1.57,0.62)*specimen_lit(specimen,basis,wo,rim,local.xy,dx,dy,true)
              + vec3f(0.22,0.27,0.31)*specimen_lit(specimen,basis,wo,fill,local.xy,dx,dy,false);
        if specimen == 0u {
            // The far side of the golden rig sends near-opposed rays through the shell.
            let transmitted_rim = normalize(vec3f(-0.23+0.20*sin(a),-0.14,-0.96));
            color += vec3f(1.65,0.87,0.40)*specimen_lit(specimen,basis,wo,transmitted_rim,local.xy,dx,dy,true);
            color += vec3f(0.027,0.011,0.004)*(0.26+0.74*saturate(0.5+0.5*n.y));
        }
        let room = 0.011+0.025*saturate(0.5+0.5*n.y);
        let base = array<vec3f,3>(vec3f(0.27,0.108,0.033),vec3f(0.09,0.18,0.24),vec3f(0.15,0.11,0.21));
        color += base[specimen]*room;
    }
    return vec4f({{DISPLAY}}(color),1);
}
