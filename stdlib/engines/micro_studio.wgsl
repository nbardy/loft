{{LATTICE_SRC}}
{{GRAD}}
{{SPECTRA}}
{{FILTER}}
{{ATOMS}}
{{DFG}}
{{PBR}}
{{SURFACE}}
{{LIBRARY}}

@group(1) @binding(0) var StudioRelief: texture_2d<f32>;
@group(1) @binding(1) var StudioHorizon: texture_2d<f32>;
@group(1) @binding(2) var StudioTransport: texture_2d<f32>;
@group(1) @binding(3) var DfgLut: texture_2d<f32>;

const ST_SPAN = 120.;  // millimetres, central 96 mm visible
const ST_TEXEL = ST_SPAN/1536.;
fn studio_half_depth() -> f32 {
    let window={{WINDOW}}();
    return window.y*(96./window.x);
}
const ST_EYE = vec3f(.18,-.25,1.);
const ST_KEY = vec3f(-.56,.34,.755);
const ST_RIM = vec3f(.50,-.84,.21);
const ST_KEY_RGB = vec3f(1.05,.97,.84);
const ST_RIM_RGB = vec3f(.73,.78,.81);
// A rear strip illuminates sheets. The front rim still lights solid relief.
const ST_SHEET_RIM = vec3f(.419,-.688,-.592);

@vertex fn screen(@builtin(vertex_index) i:u32) -> @builtin(position) vec4f {
    return vec4f(array(vec2f(-1,-1),vec2f(3,-1),vec2f(-1,3))[i],0,1);
}
fn studio_at(mm: vec2f, pitch_mm: f32) -> MicroSurface {
    // The ray, horizon and transport passes work in the original studio units.
    // A similarity transform preserves every slope. Convert physical lengths
    // back together so parallax and diffusion stay registered to the pigment.
    let zoom = {{WINDOW}}().x/96.;
    var s = {{EVALUATE}}(vec3f(mm*(.001*zoom),0),vec3f(0,0,1),{{CONTROL}}(),(.001*zoom)*pitch_mm);
    s.height_m /= zoom;
    if s.thickness_mm<=0. { s.sss_radius_mm /= zoom; }
    return s;
}
fn studio_uv(mm: vec2f) -> vec2f { return .5+mm*vec2f(1,-1)/ST_SPAN; }
fn studio_read(tex: texture_2d<f32>, mm: vec2f) -> vec4f {
    let size=vec2i(textureDimensions(tex));
    let xy=clamp(studio_uv(mm)*vec2f(size)-.5,vec2f(0),vec2f(size-1));
    let lo=vec2i(floor(xy)); let hi=min(lo+1,size-1); let f=fract(xy);
    return mix(mix(textureLoad(tex,lo,0),textureLoad(tex,vec2i(hi.x,lo.y),0),f.x),
               mix(textureLoad(tex,vec2i(lo.x,hi.y),0),textureLoad(tex,hi,0),f.x),f.y);
}
@fragment fn relief(@builtin(position) px: vec4f) -> @location(0) vec4f {
    let mm=(px.xy/1536.-.5)*vec2f(ST_SPAN,-ST_SPAN);
    let s=studio_at(mm,ST_TEXEL);
    let h=1000.*s.height_m;
    // Geometric thickness to the common rear slab plane, kept distinct from
    // the material's mean free path. ZW are height slopes in the slab frame.
    return vec4f(h,max(.01,h+studio_half_depth()),dpdx(h)/ST_TEXEL,-dpdy(h)/ST_TEXEL);
}
fn studio_visibility(w: vec3f,horizon: vec4f) -> f32 {
    let horizontal=max(.0001,length(w.xy));
    let a=w.xy/horizontal;
    let h=dot(a*a,vec2f(select(horizon.y,horizon.x,a.x>0.),select(horizon.w,horizon.z,a.y>0.)));
    return smoothstep(-.16,.23,w.z/horizontal-h);
}
struct StudioShelter {
    @location(0) slopes: vec4f,
    @location(1) transport: vec4f
}
@fragment fn horizons(@builtin(position) px: vec4f) -> StudioShelter {
    let cell=vec2i(px.xy);
    let hi=vec2i(textureDimensions(StudioRelief))-1;
    let slab=textureLoad(StudioRelief,cell,0);
    var slopes=vec4f(0);
    let dir=normalize(ST_RIM.xy);
    let fall=ST_RIM.z/length(ST_RIM.xy);
    // A ray just inside the surface travels towards the far rim. A break
    // exposes it when the relief drops below the ray, or it exits the back.
    var path=min(64.,slab.y/ST_RIM.z);
    var previous=vec2f(0.,-.14);
    for(var i=0;i<11;i++) {
        let r=.17*pow(20.8/.17,f32(i)*.1);
        let step=vec2i(i32(round(r/ST_TEXEL)),0);
        let a=textureLoad(StudioRelief,clamp(cell+step,vec2i(0),hi),0).x;
        let b=textureLoad(StudioRelief,clamp(cell-step,vec2i(0),hi),0).x;
        let c=textureLoad(StudioRelief,clamp(cell-step.yx,vec2i(0),hi),0).x;
        let d=textureLoad(StudioRelief,clamp(cell+step.yx,vec2i(0),hi),0).x;
        slopes=max(slopes,(vec4f(a,b,c,d)-slab.x-.036)/(f32(step.x)*ST_TEXEL));
        let other=textureLoad(StudioRelief,clamp(cell+vec2i(round(dir*vec2f(1,-1)*r/ST_TEXEL)),vec2i(0),hi),0).x;
        let gap=slab.x-.14-r*fall-other;
        if gap>0. && previous.y<=0. {
            path=min(path,mix(previous.x,r,-previous.y/(gap-previous.y))/length(ST_RIM.xy));
        }
        previous=vec2f(r,gap);
    }
    let ao=dot(1./(1.+slopes*slopes),vec4f(.25));
    let n=normalize(vec3f(-slab.zw,1));
    return StudioShelter(slopes,vec4f(ao,path,
        max(0.,dot(n,ST_KEY))*studio_visibility(ST_KEY,slopes),
        max(0.,dot(n,ST_RIM))*studio_visibility(ST_RIM,slopes)));
}
fn studio_hit(base: vec2f) -> vec2f {
    let top=studio_half_depth();
    var hi=top; var lo=hi;
    for(var i=1;i<=40;i++) {
        lo=top-f32(i)*(2.*top)/40.;
        if lo<=studio_read(StudioRelief,base+ST_EYE.xy*lo).x { break; }
        hi=lo;
    }
    for(var i=0;i<8;i++) {
        let mid=.5*(lo+hi);
        if mid>studio_read(StudioRelief,base+ST_EYE.xy*mid).x { hi=mid; } else { lo=mid; }
    }
    return base+ST_EYE.xy*(.5*(lo+hi));
}
fn studio_box(w: vec3f,center: vec3f,half_size: vec2f,feather: f32) -> f32 {
    let t=normalize(vec3f(-center.y,center.x,0));
    let uv=abs(vec2f(dot(w,t),dot(w,cross(center,t))))/max(.001,dot(center,w));
    let edge=1.-smoothstep(half_size*(1.-feather),half_size*(1.+feather),uv);
    return edge.x*edge.y*step(.001,dot(center,w));
}
fn studio_sky_fill(w: vec3f) -> vec3f {
    return mix(vec3f(.043,.037,.029),vec3f(.30,.33,.38),smoothstep(-.19,.83,w.z));
}
fn studio_sky(w: vec3f) -> vec3f {
    let key=studio_box(w,normalize(ST_KEY),vec2f(.62,.23),.32);
    let strip=studio_box(w,normalize(ST_RIM),vec2f(.53,.18),.25);
    // A narrow white reflector near camera gives polished faces an in-focus
    // reference against a blurred scattering volume below the surface.
    let card=studio_box(w,normalize(vec3f(-.35,.43,.83)),vec2f(.37,.036),.42);
    return studio_sky_fill(w)+4.8*ST_KEY_RGB*key+4.6*ST_RIM_RGB*strip+vec3f(1.55)*card;
}
fn studio_incident(tr: vec4f) -> vec3f {
    return vec3f(.29,.32,.37)*tr.x+.78*ST_KEY_RGB*tr.z+.48*ST_RIM_RGB*tr.w;
}
fn studio_radiance(base: vec2f, pitch: f32, strata: f32) -> vec3f {
    let mm=studio_hit(base);
    let s=studio_at(mm,max(mc_pitch(mm),pitch)/strata);
    let horizon=studio_read(StudioHorizon,mm);
    let tr=studio_read(StudioTransport,mm);
    let view=normalize(ST_EYE);
    let n=normalize(s.normal+max(0.,.10-dot(s.normal,view))*view);
    let basis=openpbr_frame(n,s.tangent);
    let wo=transpose(basis)*view;
    var p={{OPTICS}}(s,{{CONTROL}}());
    var coat_basis=basis;
    var coat_view=wo;
    if op_has_separate_coat(p) {
        let coat=openpbr_frame(s.normal,s.tangent)*p.coat_normal;
        p.coat_normal=normalize(transpose(basis)*coat);
        coat_basis=basis*op_coat_frame(p);
        coat_view=transpose(coat_basis)*view;
    }
    let b=openpbr_prepare(p,wo,DfgLut);
    let ambient=OP_PI*eval_eon_diffuse(wo,vec3f(0,0,1),s.base_color,p.diffuse_roughness);
    let key_local=transpose(basis)*ST_KEY;
    let rim_local=transpose(basis)*ST_RIM;
    let key=OP_PI*eval_eon_diffuse(wo,key_local,s.base_color,p.diffuse_roughness);
    let rim=OP_PI*eval_eon_diffuse(wo,rim_local,s.base_color,p.diffuse_roughness);
    var sky=vec3f(.29,.32,.37);
    if any(s.bent_normal!=s.normal) {
        sky*=studio_sky_fill(s.bent_normal)/studio_sky_fill(s.normal);
    }
    let diffuse=sky*tr.x*ambient+
        .78*ST_KEY_RGB*max(0.,key_local.z)*studio_visibility(ST_KEY,horizon)*key+
        .48*ST_RIM_RGB*max(0.,rim_local.z)*studio_visibility(ST_RIM,horizon)*rim;
    let substrate=b.coat_pass*b.diffuse_scale*s.micro_ao*b.base_darkening;
    var radiance=substrate*(1.-s.sss_weight)*diffuse;
    if s.thickness_mm>0. {
        radiance+=substrate*(s.sss_weight*s.sss_color*studio_incident(tr)
            +.65*ST_RIM_RGB*micro_thin_transmission(s,n,view,normalize(ST_SHEET_RIM)));
    } else if s.sss_weight>.0001 {
        let sigma=-log(clamp(s.sss_color,vec3f(.006),vec3f(.98)))/max(.01,s.sss_radius_mm);
        var irradiance=vec3f(0);
        var penetration=vec3f(0);
        for(var j=0u;j<12u;j++) {
            let u=op_qmc(j,12u);
            let radius=burley_sample_radius(p.subsurface_radius_m.y,u)*1000.;
            let phi=OP_TAU*fract((f32(j)+.31)*.41421356);
            let incident_patch=studio_read(StudioTransport,mm+radius*vec2f(cos(phi),sin(phi)));
            irradiance+=studio_incident(incident_patch);
            penetration+=exp(-sigma*max(.08,incident_patch.y));
        }
        // Beer-Lambert transmittance at the three RGB bands, calibrated to
        // the material's surviving colour at one diffusion length.
        let transmitted=mix(exp(-sigma*max(.08,tr.y)),penetration/12.,.52)*ST_RIM_RGB;
        radiance+=substrate*s.sss_weight*(s.sss_color*irradiance/12.+1.03*transmitted*sqrt(s.sss_color));
    }
    var reflection=vec3f(0);
    for(var i=0u;i<20u;i++) {
        let u=op_qmc(i,20u);
        let h=op_vndf(wo,b.alpha,u);
        let l=reflect(-wo,h);
        if l.z>0. {
            let w=basis*l;
            var f=b.coat_pass*op_schlick(b.f0,dot(wo,h))*b.compensation;
            if any(p.specular_color!=vec3f(1)) { f=b.coat_pass*op_base_fresnel(b,dot(wo,h)); }
            reflection+=f*op_ratio(wo,l,b.alpha)*studio_sky(w)*studio_visibility(w,horizon)*b.base_darkening;
        }
        if p.coat_weight>.001 && coat_view.z>0. {
            let a=vec2f(max(.001,p.coat_roughness*p.coat_roughness));
            let hc=op_vndf(coat_view,a,u); let lc=reflect(-coat_view,hc);
            if lc.z>0. {
                let w=coat_basis*lc;
                reflection+=p.coat_weight*op_coat_fresnel(p,dot(coat_view,hc))*op_ratio(coat_view,lc,a)
                            *studio_sky(w)*studio_visibility(w,horizon);
            }
        }
    }
    var layered=radiance+reflection/20.;
    if p.sheen_weight>0. {
        // The sky term uses the integrated directional albedo of the fibre layer.
        // Direct sources use its directional BRDF and the same relief horizons as GGX.
        let fuzz=(1.-b.sheen_pass)*vec3f(.29,.32,.37)*tr.x+
            OP_PI*(.78*ST_KEY_RGB*max(0.,key_local.z)*studio_visibility(ST_KEY,horizon)*eval_sheen(b,key_local)+
                   .48*ST_RIM_RGB*max(0.,rim_local.z)*studio_visibility(ST_RIM,horizon)*eval_sheen(b,rim_local));
        layered=b.sheen_pass*layered+fuzz;
    }
    let radiance_with_emission=layered+s.emission;
    if p.opacity>=1. { return radiance_with_emission; }
    // Composite coverage in linear light before tone mapping and supersampling.
    return mix(vec3f(.18),radiance_with_emission,saturate(p.opacity));
}
@fragment fn photograph(@builtin(position) px: vec4f) -> @location(0) vec4f {
    let size=vec2f(frame.size.xy); let pitch=96./min(size.x,size.y);
    let base=(px.xy-.5*size)*vec2f(1,-1)*pitch;
    let a=vec2f(.375,.125)*pitch; let b=vec2f(-a.y,a.x);
    let offsets=array(a,b,-a,-b);
    var sum=vec3f(0);
    // When several baked texels land in a pixel, sample their different
    // facets and horizons. The material folds only the slope power below
    // each stratum; averaging four copies of a full-pixel filter blurs twice.
    if pitch<=2.*ST_TEXEL {
        for(var i=0u;i<4u;i++) { sum+=studio_radiance(base+offsets[i],pitch,2.); }
        sum*=.25;
    } else {
        for(var j=0u;j<4u;j++) { for(var i=0u;i<4u;i++) {
            let uv=(vec2f(f32(i),f32(j))+.5)*.25-.5;
            sum+=studio_radiance(base+pitch*uv,pitch,4.);
        }}
        sum*=.0625;
    }
    let x=max(vec3f(0),.76*sum);
    return vec4f(saturate(x*(2.51*x+.03)/(x*(2.43*x+.59)+.14)),1);
}
