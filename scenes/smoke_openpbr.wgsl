// SPDX-License-Identifier: Apache-2.0
@group(2) @binding(0) var DfgLut: texture_2d<f32>;
@group(2) @binding(1) var<storage,{{ACCESS}}> Furnace: array<vec4f>;
{{DFG}}
{{BSDF}}

@vertex fn ball_vs(@builtin(vertex_index) i: u32) -> @builtin(position) vec4f {
    let p = vec2f(f32((i<<1u)&2u),f32(i&2u));
    return vec4f(p*2.0-1.0,0,1);
}

// Independent Heitz (2018) projected-disk construction for the quadrature
// proposal. The production sampler uses Dupuy's spherical cap construction.
fn probe_vndf(v: vec3f, a: vec2f, u: vec2f) -> vec3f {
    let vh = normalize(vec3f(a*v.xy,v.z));
    let t = openpbr_frame(vh,vec3f(-vh.y,vh.x,0));
    let phi = OP_TAU*u.x;
    let d = sqrt(u.y)*vec2f(cos(phi),sin(phi));
    let y = mix(sqrt(max(0.0,1.0-d.x*d.x)),d.y,0.5*(1.0+vh.z));
    let nh = t*vec3f(d.x,y,sqrt(max(0.0,1.0-d.x*d.x-y*y)));
    return normalize(vec3f(a*nh.xy,max(1e-9,nh.z)));
}
fn probe_material(id: u32, r: f32) -> OpenPbrParams {
    var p = openpbr_defaults();
    p.base_color = vec3f(1); p.diffuse_roughness = r;
    p.roughness_x = r; p.roughness_y = r;
    switch id {
        case 0u: { p.specular_weight=0; }                    // pure EON
        case 1u: { p.metallic=1; }                          // isotropic white conductor
        case 2u: { p.sheen_weight=1; p.sheen_roughness=r; } // Charlie
        case 3u: { p.coat_weight=1; p.coat_roughness=r; }
        case 4u: { p.coat_weight=1; p.coat_roughness=r; p.film_nm=360; p.film_ior=2.1; }
        case 5u: { p.metallic=1; p.roughness_y=max(0.05,r*0.35); }
        case 6u: { p.transmission=0.8; }
        case 7u: { p.sheen_weight=1; p.sheen_ltc=true; p.sheen_roughness=r; }
        default: { p.metallic=0.3; p.coat_weight=0.6; p.coat_roughness=r;
                   p.transmission=0.5; p.subsurface_weight=0.6; p.subsurface_color=vec3f(1);
                   p.sheen_weight=0.6; p.sheen_roughness=r; }
    }
    return p;
}
fn probe_diffusion(r: f32) -> vec3f {
    // Integrate the 2D profile with uniform annuli and independent RGB radii.
    let d = (0.0001+0.04*r*r)*vec3f(0.25,0.7,1.0);
    var p = openpbr_defaults();
    p.specular_weight=0; p.subsurface_weight=1; p.subsurface_color=vec3f(1); p.subsurface_radius_m=d;
    let n = vec3f(0,0,1);
    let s = {{PREPARE}}(p,n);
    let dr = 45.0*d.z/4096.0;
    var integral = vec3f(0);
    for (var i=0u;i<4096u;i++) {
        let radius = (f32(i)+0.5)*dr;
        integral += {{DIFFUSION}}(s,n,radius)*(OP_TAU*radius*dr*OP_PI);
    }
    return integral;
}
fn probe_angular(pixel: vec2u, r: f32) -> vec3f {
    var integral = vec3f(0);
    let mu = array<f32,4>(0.15,0.4,0.75,1.0)[(pixel.y/9u)%4u];
    let v = vec3f(sqrt(1.0-mu*mu)*vec2f(0.8,0.6),mu);
    let s = {{PREPARE}}(probe_material(pixel.y%9u,r),v);
    let a = vec2f(max(0.001,s.p.coat_roughness*s.p.coat_roughness));
    let count = 16384u;
    for (var i=0u;i<count;i++) {
        if pixel.y>=36u {
            let u = vec2f(f32(reverseBits(i))*2.328306437e-10,fract(f32(i)*0.618033989+0.37));
            let sample = {{SAMPLE_BSDF}}(s,vec3f(u,(f32(i)+0.5)/f32(count)));
            if !(sample.pdf>=0.0) || (sample.pdf>0.0 && abs({{DENSITY}}(s,sample.wi)-sample.pdf)>1e-5*sample.pdf) {
                return vec3f(-100);
            }
            integral += sample.weight;
        } else {
            let k = i%8u;
            let u = op_qmc(i/8u,count/8u);
            var l = op_cosine(u);
            if k<4u {
                l = reflect(-v,probe_vndf(v,select(s.alpha,a,k==3u),u));
                if l.z<=0.0 { continue; }
            } else if k==4u { l = -l; }
            var pdf = abs(l.z)/(8.0*OP_PI);
            if l.z>0.0 {
                pdf = (3.0*op_vndf_pdf(v,l,s.alpha)+op_vndf_pdf(v,l,a)+3.0*l.z/OP_PI)/8.0;
            }
            integral += {{EVALUATE}}(s,l)*(abs(l.z)/pdf);
        }
    }
    return integral/f32(count);
}
fn furnace_error(pixel: vec2u) -> vec3f {
    if any(frame.size.xy!=vec2u(20,73)) { return vec3f(1); }
    let r = f32(pixel.x+1u)/20.0;
    var integral: vec3f;
    if pixel.y==72u { integral = probe_diffusion(r); } else { integral = probe_angular(pixel,r); }
    if !all(integral>=vec3f(0)) || !all(integral<vec3f(16)) { return vec3f(1); }
    let delta = abs(integral-1.0);
    let err = max(delta.x,max(delta.y,delta.z));
    let q = u32(round(err*1048576.0));
    return vec3f(f32(q>>16u),f32((q>>8u)&255u),f32(q&255u))/255.0;
}

@compute @workgroup_size(32)
fn integrate_paths(@builtin(global_invocation_id) gid: vec3u) {
    let i = gid.x;
    if {{FURNACE}}u==0u || i>=720u { return; }
    let pixel = vec2u(i%20u,i/20u+36u);
    {{STORE}}
}

fn grain3(k: vec3f) -> f32 {
    var p = fract(k*vec3f(0.1031,0.1030,0.0973));
    p += dot(p,p.yxz+33.33);
    return fract((p.x+p.y)*p.z);
}
fn mottling(p: vec3f) -> f32 {
    let cell = floor(p);
    let f = fract(p); let w = f*f*(3.0-2.0*f);
    var sum = 0.0;
    for (var i=0u;i<8u;i++) {
        let corner = vec3f(f32(i&1u),f32((i>>1u)&1u),f32(i>>2u));
        let weight = mix(1.0-w,w,corner);
        sum += grain3(cell+corner)*weight.x*weight.y*weight.z;
    }
    return sum;
}
fn ball_material(id: u32, pos: vec3f) -> OpenPbrParams {
    var p = openpbr_defaults();
    switch id {
        case 0u: {
            let bed = mottling(pos*5.0)+0.45*mottling(pos*19.0)+0.15*mottling(pos*65.0);
            p.base_color = mix(vec3f(0.165,0.136,0.115),vec3f(0.45,0.395,0.32),smoothstep(0.38,1.20,bed));
            let grit = mottling(pos*93.0);
            p.base_color *= 0.82+0.34*grit;
            p.diffuse_roughness=0.97; p.roughness_x=0.86; p.specular_weight=0.25;
        }
        case 1u: { p.base_color=vec3f(0.91,0.73,0.61); p.metallic=1; p.roughness_x=0.34; }
        case 2u: {
            let nap = 0.66*mottling(pos*17.0)+0.34*mottling(pos*82.0);
            p.base_color=mix(vec3f(0.019,0.039,0.012),vec3f(0.135,0.21,0.042),smoothstep(0.28,0.71,nap));
            p.specular_weight=0.13; p.diffuse_roughness=0.8; p.roughness_x=0.8;
            p.sheen_color=vec3f(0.77,0.88,0.48); p.sheen_weight=1; p.sheen_roughness=0.29;
        }
        case 3u: {
            p.base_color=mix(vec3f(0.16,0.009,0.008),vec3f(0.4,0.041,0.016),0.3+0.4*mottling(pos*3.5));
            p.roughness_x=0.57; p.coat_weight=1; p.coat_ior=1.52; p.coat_roughness=0.09;
        }
        case 4u: {
            p.base_color=vec3f(0.019,0.023,0.027); p.metallic=0.70; p.roughness_x=0.32;
            p.coat_weight=1; p.coat_ior=1.32; p.coat_roughness=0.18; p.film_ior=2.12;
            p.film_nm=310.0+138.0*pos.y+52.0*sin(pos.x*3.0+pos.y);
        }
        case 5u: {
            p.base_color=vec3f(0.92,0.64,0.25); p.metallic=1;
            p.roughness_x=0.57+0.055*sin(220.0*pos.y); p.roughness_y=0.14; return p;
        }
        default: {
            let central=abs(pos.x+0.12*sin(2.6*pos.y));
            let ribs=abs(fract(pos.y*4.6-2.4*central+0.13*sin(pos.x*2.5))-0.5);
            let vein=max(1.0-smoothstep(0.012,0.026,central),0.55*(1.0-smoothstep(0.015,0.065,ribs)));
            p.base_color=mix(vec3f(0.055,0.17,0.018),vec3f(0.38,0.46,0.083),vein);
            p.transmission=0.67-0.28*vein; p.transmission_color=vec3f(0.48,0.81,0.088);
            p.roughness_x=0.50; p.diffuse_roughness=0.66;
        }
    }
    p.roughness_y=p.roughness_x;
    return p;
}
// A large overhead photographic softbox, a narrow strip and a rear window.
// All seven samples see the same linear HDR room.
fn studio_env(w: vec3f) -> vec3f {
    let up = smoothstep(-0.37,0.90,w.y);
    var e = mix(vec3f(0.10,0.075,0.059),vec3f(0.55,0.64,0.71),up);
    let bounce = saturate(-w.y);
    e += vec3f(0.11,0.09,0.065)*bounce*(1.0-smoothstep(-0.7,0.65,w.x));
    e *= 1.0-0.7*exp(-30.0*(w.y+0.12)*(w.y+0.12));
    let k = normalize(vec3f(-0.54,0.72,0.48));
    let t = normalize(cross(k,vec3f(0,1,0)));
    let uv = abs(vec2f(dot(w,t),dot(w,cross(k,t))));
    if dot(w,k)>0.0 {
        e += vec3f(5.4,4.7,3.9)*(1.0-smoothstep(0.38,0.48,uv.x))*(1.0-smoothstep(0.21,0.29,uv.y));
    }
    let rim = dot(w,normalize(vec3f(0.72,0.34,-0.58)));
    e += vec3f(3.0,3.8,4.2)*smoothstep(0.72,0.94,rim);
    let strip = dot(w,normalize(vec3f(0.80,0.21,0.56)));
    return e+vec3f(1.9,1.7,1.5)*smoothstep(0.74,0.90,strip)*(1.0-smoothstep(0.034,0.074,abs(w.y-0.20)));
}
fn lit_ball(id: u32, g: vec3f) -> vec3f {
    let p = ball_material(id,g);
    // A shallow turned groove reveals the shape of sharp specular reflections.
    let axis = normalize(vec3f(0.26,0.93,0.26));
    let latitude = dot(g,axis)-0.34;
    let ridge = exp(-latitude*latitude/0.00016);
    var n = normalize(g-0.48*latitude/0.013*ridge*(axis-dot(g,axis)*g));
    if id==0u || id==2u {
        let q = floor(g*130.0);
        n=normalize(n+0.028*(vec3f(grain3(q),grain3(q+4.0),grain3(q+11.0))-0.5));
    }
    n.z=max(0.004,n.z); n=normalize(n);
    let t = openpbr_frame(n,select(vec3f(1,0,0),cross(vec3f(0.13,1,0.37),g),id==5u));
    let s = {{PREPARE}}(p,transpose(t)*vec3f(0,0,1));
    var sum = vec3f(0);
    // Stratify each populated lobe. This resolves mirror-like area-light
    // reflections without turning every pixel into a stochastic sparkle.
    var start = 0.0;
    for (var k=0u;k<4u;k++) {
        let weight=s.probabilities[k];
        if weight>0.0 {
            // A fixed quadrature on each lobe keeps the reflected room
            // continuous as the lobe probabilities change across a sphere.
            let count=256u;
            for (var i=0u;i<count;i++) {
                let u=op_qmc(i,count);
                let smp={{SAMPLE_BSDF}}(s,vec3f(u,start+0.5*weight));
                sum += (weight/f32(count))*smp.weight*studio_env(t*smp.wi);
            }
        }
        start += weight;
    }
    return sum*(1.0-0.14*ridge);
}

// Five columns per glyph, low bit at the top. Labels stay in the render at any size.
fn glyph_column(c: u32, col: u32) -> u32 {
    switch c {
        case 65u: { return array<u32,5>(126u,9u,9u,9u,126u)[col]; } // A
        case 66u: { return array<u32,5>(127u,73u,73u,73u,54u)[col]; } // B
        case 67u: { return array<u32,5>(62u,65u,65u,65u,34u)[col]; } // C
        case 68u: { return array<u32,5>(127u,65u,65u,65u,62u)[col]; } // D
        case 69u: { return array<u32,5>(127u,73u,73u,73u,65u)[col]; } // E
        case 70u: { return array<u32,5>(127u,9u,9u,9u,1u)[col]; } // F
        case 71u: { return array<u32,5>(62u,65u,73u,73u,58u)[col]; } // G
        case 72u: { return array<u32,5>(127u,8u,8u,8u,127u)[col]; } // H
        case 73u: { return array<u32,5>(0u,65u,127u,65u,0u)[col]; } // I
        case 76u: { return array<u32,5>(127u,64u,64u,64u,64u)[col]; } // L
        case 77u: { return array<u32,5>(127u,2u,12u,2u,127u)[col]; } // M
        case 78u: { return array<u32,5>(127u,2u,4u,8u,127u)[col]; } // N
        case 79u: { return array<u32,5>(62u,65u,65u,65u,62u)[col]; } // O
        case 82u: { return array<u32,5>(127u,9u,25u,41u,70u)[col]; } // R
        case 83u: { return array<u32,5>(70u,73u,73u,73u,49u)[col]; } // S
        case 84u: { return array<u32,5>(1u,1u,127u,1u,1u)[col]; } // T
        case 85u: { return array<u32,5>(63u,64u,64u,64u,63u)[col]; } // U
        case 86u: { return array<u32,5>(31u,32u,64u,32u,31u)[col]; } // V
        case 87u: { return array<u32,5>(63u,64u,56u,64u,63u)[col]; } // W
        case 88u: { return array<u32,5>(99u,20u,8u,20u,99u)[col]; } // X
        default: { return 0u; }
    }
}
fn caption(id: u32, xy: vec2f) -> f32 {
    var chars: array<u32,13>;
    var len: u32;
    switch id {
        case 0u: { len=9u; chars=array<u32,13>(69u,79u,78u,32u,83u,84u,79u,78u,69u,32u,32u,32u,32u); }
        case 1u: { len=9u; chars=array<u32,13>(71u,71u,88u,32u,77u,69u,84u,65u,76u,32u,32u,32u,32u); }
        case 2u: { len=11u; chars=array<u32,13>(86u,69u,76u,86u,69u,84u,32u,77u,79u,83u,83u,32u,32u); }
        case 3u: { len=8u; chars=array<u32,13>(87u,69u,84u,32u,67u,79u,65u,84u,32u,32u,32u,32u,32u); }
        case 4u: { len=9u; chars=array<u32,13>(84u,72u,73u,78u,32u,70u,73u,76u,77u,32u,32u,32u,32u); }
        case 5u: { len=13u; chars=array<u32,13>(66u,82u,85u,83u,72u,69u,68u,32u,66u,82u,65u,83u,83u); }
        case 6u: { len=9u; chars=array<u32,13>(84u,72u,73u,78u,32u,76u,69u,65u,70u,32u,32u,32u,32u); }
        default: { return 0; }
    }
    let px = vec2i(floor(xy/0.0115+vec2f(f32(len*7u-2u)*0.5,0)));
    if any(px<vec2i(0)) || px.y>=7 || px.x>=i32(len*7u) || px.x%7>=5 { return 0; }
    return f32((glyph_column(chars[u32(px.x)/7u],u32(px.x)%7u)>>u32(px.y))&1u);
}
fn gallery(pos: vec2f, pixel: f32) -> vec3f {
    let paper = mix(vec3f(0.097,0.105,0.111),vec3f(0.197,0.207,0.211),
                    saturate(0.58+0.10*pos.y-0.009*dot(pos,pos)));
    let upper = pos.y>0.0;
    let count = select(3,4,upper);
    let column = clamp(i32(floor(pos.x/2.17+f32(count)*0.5)),0,count-1);
    let center = vec2f((f32(column)-0.5*f32(count-1))*2.17,select(-0.98,1.28,upper));
    let id = u32(column+select(4,0,upper));
    let uv = pos-center;
    let label_xy = vec2f(uv.x,-uv.y-0.99);
    let label = 0.25*(caption(id,label_xy+pixel*vec2f(-0.25,-0.25))+caption(id,label_xy+pixel*vec2f(0.25,-0.25))
                    +caption(id,label_xy+pixel*vec2f(-0.25,0.25))+caption(id,label_xy+pixel*vec2f(0.25,0.25)));
    var color = mix(paper,vec3f(0.63,0.66,0.67),label);
    let ground = (uv-vec2f(0.09,-0.79))/vec2f(0.76,0.111);
    color *= 1.0-0.49*exp(-1.6*dot(ground,ground));
    let seat = uv-vec2f(0,-0.728);
    let edge = sqrt(saturate(1.0-(seat.x/0.58)*(seat.x/0.58)));
    if abs(seat.x)<0.58 && seat.y<0.115*edge && seat.y>(-0.115*edge-0.042) {
        let top = smoothstep(-0.115*edge-pixel,-0.115*edge+pixel,seat.y);
        let ring = length(seat/vec2f(0.58,0.115));
        let face = vec3f(0.18,0.195,0.20)+0.045*smoothstep(0.89,0.99,ring);
        let side = vec3f(0.098,0.105,0.11)*(0.72+0.28*edge);
        color = mix(side,face,top)*(0.66+0.34*saturate(0.5-seat.x*0.63));
        color *= 1.0-0.64*exp(-3.8*dot(seat/vec2f(0.54,0.19),seat/vec2f(0.54,0.19)));
    }
    let xy = uv/0.805;
    let r2 = dot(xy,xy);
    if r2<1.0 {
        let g = vec3f(xy,sqrt(1.0-r2));
        let radiance = lit_ball(id,g);
        // Soft shoulder in linear light; the sRGB attachment encodes once.
        let exposed = 1.23*radiance;
        color = mix(color,exposed/(1.0+exposed),saturate((1.0-r2)*0.4025/pixel));
    }
    return color;
}
@fragment fn ball_fs(@builtin(position) px: vec4f) -> @location(0) vec4f {
    if {{FURNACE}}u==1u {
        let cell = vec2u(px.xy);
        if any(frame.size.xy!=vec2u(20,73)) { return vec4f(1); }
        if cell.y>=36u && cell.y<72u {
            let reading = Furnace[(cell.y-36u)*20u+cell.x];
            // An unwritten (zero-initialized) cell must fail, even though its RGB is zero.
            return select(vec4f(1),reading,reading.a==1.0);
        }
        return vec4f(furnace_error(cell),1);
    }
    let size = vec2f(frame.size.xy);
    let scale = min(size.x/9.15,size.y/4.70);
    let pos = (px.xy-0.5*size)*vec2f(1,-1)/scale;
    return vec4f(gallery(pos,1.0/scale),1);
}
