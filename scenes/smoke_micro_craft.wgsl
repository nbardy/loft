{{LATTICE_SRC}}
{{GRAD}}
{{SPECTRA}}
{{CRAFT}}
{{DFG}}
{{PBR}}
@group(1) @binding(0) var CraftRelief: texture_2d<f32>;
@group(1) @binding(1) var CraftHorizon: texture_2d<f32>;
@group(1) @binding(2) var DfgLut: texture_2d<f32>;

const CRAFT_EXTENT = .128; // 16 mm overscan on each side
const CRAFT_VIEW = vec3f(.22,-.27,1.);
@vertex fn screen(@builtin(vertex_index) i:u32) -> @builtin(position) vec4f {
    return vec4f(array(vec2f(-1,-1),vec2f(3,-1),vec2f(-1,3))[i],0,1);
}
fn specimen_at(p: vec2f, fp: f32) -> CraftSurface {
    let id = i32(round({{SAMPLE_ID}}()));
    switch id {
        case 0: {
            return {{GLASS}}(p,vec2f(.95,-.32),vec2f(.53,-.32),fp);
        }
        case 1: {
            let mm = p*1000.;
            let shoulder = mm.y+.26*mm.x+5.1*mc_noise(mm/26.+3.1,1.);
            let cleft = mm.x*.47+mm.y+8.*mc_noise(mm/26.-5.3,1.)+1.2*mc_grain(mm/4.2,1.);
            let h = .001*(12.5*(1.-smoothstep(-5.,24.,shoulder))
                   -4.6*exp(-abs(cleft+12.)/2.2)+1.8*mc_grain(mm/19.,1.)-4.8*smoothstep(-7.,4.,cleft+12.));
            let point = vec3f(p,h);
            let face = cross(dpdx(point),dpdy(point));
            let n = normalize(select(-face,face,face.z>0.)+vec3f(0.,0.,1e-14));
            let drainage = .90-.34*n.y+.13*mc_noise(mm/vec2f(15.,38.)-7.,1.);
            var m = {{GRANITE}}(point,n,saturate(drainage),fp);
            m.height_m = h+m.height_m;
            return m;
        }
        default: {
            let x = p.x*1000.;
            let camber = .001*(2.-.0018*(x+13.)*(x+13.));
            var m = {{CEDAR}}(p,vec3f(p,camber),.68,fp);
            m.normal = normalize(m.normal+vec3f(.0036*(x+13.)*m.normal.z,0,0));
            m.height_m += camber;
            return m;
        }
    }
}
fn chart(uv: vec2f, span: f32) -> vec2f { return (uv-.5)*vec2f(span,-span); }
fn bake_uv(p: vec2f) -> vec2f { return p*vec2f(1,-1)/CRAFT_EXTENT+.5; }
fn filtered(tex: texture_2d<f32>, uv: vec2f) -> vec4f {
    let size = vec2i(textureDimensions(tex));
    let xy = clamp(uv*vec2f(size)-.5,vec2f(0),vec2f(size-1));
    let lo = vec2i(floor(xy));
    let hi = min(lo+1,size-1);
    let f = fract(xy);
    return mix(mix(textureLoad(tex,lo,0),textureLoad(tex,vec2i(hi.x,lo.y),0),f.x),
               mix(textureLoad(tex,vec2i(lo.x,hi.y),0),textureLoad(tex,hi,0),f.x),f.y);
}
@fragment fn relief(@builtin(position) px: vec4f) -> @location(0) vec4f {
    let p = chart(px.xy/1536.,CRAFT_EXTENT);
    let m = specimen_at(p,.00017);
    return vec4f(m.height_m*1000.,0,0,1);
}
@fragment fn horizons(@builtin(position) px: vec4f) -> @location(0) vec4f {
    let pixel = vec2i(px.xy);
    let size = vec2i(textureDimensions(CraftRelief));
    let z = textureLoad(CraftRelief,pixel,0).r;
    var slopes = vec4f(0);
    for (var i=0;i<10;i++) {
        let r = i32(round(2.*pow(1.71,f32(i))));
        let step = vec2i(r,0);
        let a = textureLoad(CraftRelief,clamp(pixel+step,vec2i(0),size-1),0).r;
        let b = textureLoad(CraftRelief,clamp(pixel-step,vec2i(0),size-1),0).r;
        let c = textureLoad(CraftRelief,clamp(pixel-step.yx,vec2i(0),size-1),0).r;
        let d = textureLoad(CraftRelief,clamp(pixel+step.yx,vec2i(0),size-1),0).r;
        slopes = max(slopes,(vec4f(a,b,c,d)-z-.05)/(f32(r)*CRAFT_EXTENT*1000./f32(size.x)));
    }
    return slopes;
}
fn hit_point(base: vec2f) -> vec2f {
    var hi=.019;
    var lo=hi;
    for(var i=1;i<=33;i++) {
        lo=.019-.001*f32(i);
        let z=filtered(CraftRelief,bake_uv(base+CRAFT_VIEW.xy*lo)).x*.001;
        if lo<=z { break; }
        hi=lo;
    }
    for(var i=0;i<10;i++) {
        let z=.5*(hi+lo);
        if z>filtered(CraftRelief,bake_uv(base+CRAFT_VIEW.xy*z)).x*.001 { hi=z; } else { lo=z; }
    }
    return base+CRAFT_VIEW.xy*(.5*(hi+lo));
}
fn skylight(l: vec3f, id: i32) -> vec3f {
    let sky = smoothstep(-.12,.57,l.z);
    let canopy = smoothstep(-.36,.69,-l.x+.34*l.y);
    let daylight = select(vec3f(.115,.145,.22),vec3f(.19,.25,.43),id==0);
    let window = smoothstep(.29,.94,dot(l,normalize(vec3f(-.74,.46,.46))));
    let bounce = select(vec3f(.048,.052,.046),vec3f(.15,.036,.017),id==0);
    return mix(bounce,daylight,sky)+vec3f(2.65,2.53,2.35)*window*sky*(.19+.81*canopy);
}
fn sky_visibility(w: vec3f, horizon: vec4f) -> f32 {
    let tangent = max(1e-5,length(w.xy));
    let ax = w.xy/tangent;
    let h = dot(ax*ax,vec2f(select(horizon.y,horizon.x,ax.x>0.),
                            select(horizon.w,horizon.z,ax.y>0.)));
    return .10+.90*smoothstep(-.19,.28,w.z/tangent-h);
}
fn radiance(base: vec2f) -> vec3f {
    let p = hit_point(base);
    let m = specimen_at(p,max(mc_pitch(p),mc_pitch(base)));
    let horizons_here = filtered(CraftHorizon,bake_uv(p));
    let view = normalize(CRAFT_VIEW);
    let n = normalize(m.normal+max(0.,.12-dot(m.normal,view))*view);
    let basis = openpbr_frame(n,vec3f(1,0,0));
    let wo = transpose(basis)*view;
    var param = {{DEFAULTS}}();
    param.base_color=m.base_color;
    param.specular_weight=1.-.87*smoothstep(.08,.9,m.emission.x);
    param.roughness_x=m.roughness;
    param.roughness_y=m.roughness;
    param.diffuse_roughness=.45;
    param.subsurface_weight=.20*m.quartz;
    param.subsurface_color=m.base_color;
    param.coat_weight=m.wetness;
    param.coat_roughness=.095+.13*(1.-m.wetness);
    param.coat_ior=1.333;
    let bsdf = openpbr_prepare(param,wo,DfgLut);
    let id = i32(round({{SAMPLE_ID}}()));
    // Give each OpenPBR lobe its own stratified samples. A varying lobe's
    // mixture probability must not switch whole quadrature nodes on and off.
    var light = vec3f(0);
    for(var i=0u;i<24u;i++) {
        let u = op_qmc(i,24u);
        let d = op_cosine(u);
        let wd = basis*d;
        let eon = eval_eon_diffuse(wo,d,param.base_color,param.diffuse_roughness);
        let volume = op_subsurface_integral(bsdf,d)*OP_PI;
        let diffuse = OP_PI*bsdf.coat_pass*bsdf.diffuse_scale*(1.-param.subsurface_weight)*eon+volume;
        light += diffuse*skylight(wd,id)*sky_visibility(wd,horizons_here);
        let h = op_vndf(wo,bsdf.alpha,u);
        let spec = reflect(-wo,h);
        if spec.z>0. {
            let w = basis*spec;
            let f = op_schlick(bsdf.f0,dot(wo,h))*bsdf.compensation*op_ratio(wo,spec,bsdf.alpha);
            light += bsdf.coat_pass*f*skylight(w,id)*sky_visibility(w,horizons_here);
        }
        if m.wetness>.001 {
            let a = vec2f(param.coat_roughness*param.coat_roughness);
            let hc = op_vndf(wo,a,u);
            let coat = reflect(-wo,hc);
            if coat.z>0. {
                let w = basis*coat;
                let f = op_coat_fresnel(param,dot(wo,hc))*op_ratio(wo,coat,a);
                light += m.wetness*f*skylight(w,id)*sky_visibility(w,horizons_here);
            }
        }
    }
    return max(vec3f(0),light/24.+m.emission);
}
@fragment fn photograph(@builtin(position) px: vec4f) -> @location(0) vec4f {
    let size = vec2f(frame.size.xy);
    let pitch = .096/min(size.x,size.y);
    let base = (px.xy-.5*size)*vec2f(1,-1)*pitch;
    // Four rotated strata inside the pixel integrate the discontinuities
    // introduced by a reflection, a torn edge, or the first relief hit.
    let offset = vec2f(.375,.125)*pitch;
    let across = vec2f(-offset.y,offset.x);
    var sum = vec3f(0);
    let offsets = array(offset,across,-offset,-across);
    for(var i=0u;i<4u;i++) { sum += radiance(base+offsets[i]); }
    return vec4f(sum*.25,1);
}
