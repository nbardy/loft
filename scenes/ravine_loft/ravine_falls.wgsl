// SPDX-License-Identifier: Apache-2.0
//@import "ravine_common.wgsl"

// Match the finite support of plunge_density, including the wide rebound fan.
const FALL_SCALE = clamp(RAV_PLUNGE.width/.72,.32,1.75);
const FALL_HALF_X = .5*RAV_PLUNGE.width+.88*FALL_SCALE;
const FALL_LO = vec3f(LIP.x-FALL_HALF_X,RAV_PLUNGE.level-.075*FALL_SCALE,LIP.z-.24*FALL_SCALE);
const FALL_HI = vec3f(LIP.x+FALL_HALF_X,LIP.y+.18*FALL_SCALE,LIP.z+RAV_PLUNGE.reach+1.02*FALL_SCALE);

// All three cameras see the complete box in front of their near planes.
fn fall_proxy(i:u32,c:SrCam,guard:vec2f) -> vec4f {
    var lo = vec2f(1.);
    var hi = vec2f(-1.);
    for (var j=0u;j<8u;j++) {
        let corner = select(FALL_LO,FALL_HI,(vec3u(j)&vec3u(1,2,4))!=vec3u(0));
        let p = rav_project(c,corner);
        let ndc = p.xy/(guard*p.w);
        lo = min(lo,ndc);
        hi = max(hi,ndc);
    }
    return vec4f(mix(lo,hi,quad_uv(i)),0,1);
}
@vertex fn plunge_box_vs(@builtin(vertex_index) i:u32) -> @builtin(position) vec4f {
    return fall_proxy(i,rav_camera(),vec2f(1.));
}
@vertex fn mirror_fall_vs(@builtin(vertex_index) i:u32) -> @builtin(position) vec4f {
    let m = rav_mirror();
    return fall_proxy(i,m.cam,m.guard);
}

fn fall_interval(eye:vec3f,d:vec3f) -> vec2f {
    let inv = select(vec3f(-1.),vec3f(1.),d>=vec3f(0.))/max(abs(d),vec3f(1e-6));
    let a = (FALL_LO-eye)*inv;
    let b = (FALL_HI-eye)*inv;
    let lo = min(a,b);
    let hi = max(a,b);
    return vec2f(max(0.,max(lo.x,max(lo.y,lo.z))),min(hi.x,min(hi.y,hi.z)));
}

// From fern_bank's spray model. Three increasing path lengths resolve the
// shadow of a neighbouring fold and the cool core of a thick rope.
fn fall_source(p:vec3f,d:vec3f,density:vec3f,total:f32,time:f32,fp:f32) -> vec3f {
    let steep = normalize(UP+.43*SUN);
    let a = plunge_density(RAV_PLUNGE,p+.021*steep,time,fp);
    let b = plunge_density(RAV_PLUNGE,p+.056*steep,time,fp);
    let c = plunge_density(RAV_PLUNGE,p+.133*steep,time,max(fp,.027));
    let optical = dot(.035*a+.052*b+.104*c,vec3f(.847,.486,.174));
    let rope = mix(vec3f(.137,.243,.336),vec3f(1.121,1.097,1.06),exp(-optical));
    let web = .841+.486*smoothstep(3.7,21.64,density.x);
    let white = dot(density,vec3f(web,.826,.649))/total;
    let phase = .31+.89*pow(saturate(dot(d,SUN)),6.);
    let source = .83*SKY+phase*SOLAR*rav_vis(p,UP);
    return source*white*rope;
}

struct FallHit { @location(0) color:vec4f, @builtin(frag_depth) depth:f32 }

fn fall_march(c:SrCam,d:vec3f,span:vec2f,pixel_angle:f32) -> FallHit {
    if span.y<=span.x { discard; }
    let dt = (span.y-span.x)/64.;
    let time = rav_time();
    let cosine = dot(d,c.fwd);
    var tr = 1.;
    var light = vec3f(0.);
    var moment = 0.;
    for (var j=0u;j<64u;j++) {
        let t = span.x+(f32(j)+.5)*dt;
        let p = c.eye+t*d;
        let fp = pixel_angle*cosine*t;
        let density = plunge_density(RAV_PLUNGE,p,time,fp);
        let total = dot(density,vec3f(1.));
        if total<.003 { continue; }
        let weight = tr*(1.-exp(-dt*total));
        light += weight*fall_source(p,d,density,total,time,fp);
        moment += weight*t;
        tr -= weight;
        if tr<.004 { break; }
    }
    let coverage = 1.-tr;
    if coverage<.004 { discard; }
    // The proxy front would place spray up to 2.9 m too close in MirrorZ.
    // Return the extinction-weighted range and let straight alpha blend once.
    let z = cosine*moment/coverage;
    let depth = (z-c.near_z)*c.far_z/(z*(c.far_z-c.near_z));
    return FallHit(vec4f(light/coverage,coverage),depth);
}

@fragment fn plunge_box_fs(@builtin(position) pos:vec4f) -> FallHit {
    let c = rav_camera();
    let size = vec2f(frame.size.xy);
    let d = rav_ray(c,pos.xy/size);
    var span = fall_interval(c.eye,d);
    let opaque_m = textureLoad(Opaque,vec2i(pos.xy),0).a;
    if opaque_m>0. { span.y = min(span.y,opaque_m); }
    if span.y<=span.x { discard; }
    // Stop at the first rising wave, even for the nearly horizontal cam2
    // rays that enter and leave the impact collar within a single pixel.
    if c.eye.y+span.y*d.y<.20 {
        var prior = 0.;
        let dt = (span.y-span.x)/32.;
        for (var j=0u;j<=32u;j++) {
            let t = span.x+f32(j)*dt;
            let p = c.eye+t*d;
            let h = p.y-ri_level(Wave,p.xz,ORIGIN,STEP,0.);
            if h<=0. {
                span.y = max(span.x,t+dt*h/max(1e-6,prior-h));
                break;
            }
            prior = h;
        }
    }
    return fall_march(c,d,span,2.*c.tan_half_fov/size.y);
}

@fragment fn mirror_fall_fs(@builtin(position) pos:vec4f) -> FallHit {
    let m = rav_mirror();
    let size = vec2f((frame.size.xy+1u)/2u);
    let d = pm_ray_guarded(m,pos.xy/size);
    var span = fall_interval(m.cam.eye,d);
    span.x = max(span.x,(RAV_PLUNGE.level-m.cam.eye.y)/max(1e-6,d.y));
    return fall_march(m.cam,d,span,2.*m.guard.y*m.cam.tan_half_fov/size.y);
}
