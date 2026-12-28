//@import "../../stdlib/core/frame_uniform.wgsl"
//@import "../../stdlib/lighting/directional_irradiance.wgsl"
//@import "../../stdlib/domains/bedded_rock.wgsl"
//@import "../../stdlib/materials/karst.wgsl"
//@import "../../stdlib/botany/understory.wgsl"
//@import "site.wgsl"
//@import "view.wgsl"
//@import "field.wgsl"

const CULLED=vec4f(2,2,2,1);
@vertex fn sun_vertex(@builtin(vertex_index) i:u32)->@builtin(position) vec4f {
    let v=Mesh[i].pos;
    if v.w==0. {return CULLED;}
    return key_projection(v.xyz);
}
@fragment fn depth_only(){}

struct Hit {
    @builtin(position) position:vec4f,
    @location(0) p:vec3f,
    @location(1) n:vec3f,
    @location(2) uv:vec2f,
    @location(3) @interpolate(flat) tag:u32
}
fn image_vertex(i:u32,shift:vec2f,mirror:bool)->Hit {
    let v=Mesh[i];
    var p=v.pos.xyz;
    if v.pos.w==0. || (mirror && studio()!=0u) {return Hit(CULLED,vec3f(0),UP,vec2f(0),0u);}
    if mirror {p.y=2.*level()-p.y;}
    return Hit(camera_clip(p,shift),v.pos.xyz,un_oct(v.data.xy),v.data.zw,u32(v.pos.w));
}
@vertex fn eye_vertex(@builtin(vertex_index) i:u32)->Hit {return image_vertex(i,Sample[0].xy,false);}
@vertex fn mirror_vertex(@builtin(vertex_index) i:u32)->Hit {return image_vertex(i,vec2f(0.),true);}

struct Tissue {
    body:vec3f, normal:vec3f, transmission:vec3f, rough:f32, cavity:f32, film:f32, green:f32,
}
fn limestone(p:vec3f,n:vec3f,id:u32,pixel:f32)->Tissue {
    var axes=mat3x3f(vec3f(1,0,0),UP,vec3f(0,0,1));
    var xyz=p;
    var joint=vec4f(dot(p,normalize(vec3f(-.116,1.,.064))),1.,0.,.6);
    var key=seed_of_bank();
    if id!=SECTION {
        let s=stone(id);
        axes=yaw_matrix(s.yaw);
        key=s.key;
        xyz=transpose(axes)*(p-s.centre);
        joint=bedrock_joint(xyz,s.size,key);
    }
    if Controls[1].w>=0. {joint.z=Controls[1].w;}
    let surface=karst(xyz,transpose(axes)*n,key,joint,pixel,p.y-level(),Controls[0].z);
    return Tissue(surface.albedo,axes*surface.normal,vec3f(0),surface.rough,
        surface.cavity,surface.coat,surface.moss);
}
fn mineral_bed(p:vec3f,n:vec3f,pixel:f32)->Tissue {
    let ripple=km_band(p,n,vec3f(8.,2.,6.),42u,pixel);
    let coarse=km_band(p,n,vec3f(46.,29.,59.),27u,pixel);
    let sand=km_band(p,n,vec3f(425.,291.,561.),91u,pixel);
    let wet=1.-smoothstep(.005,.15,p.y-level()+.03*ripple.value);
    let shale=vec3f(.081,.064,.041);
    let sun=vec3f(.425,.287,.145);
    let pigment=mix(shale,sun,smoothstep(-.45,.57,ripple.value+.58*coarse.value));
    let body=pigment*(1.-.42*wet)*(1.+.42*sand.value);
    let slope=.0017*ripple.grad+.0013*coarse.grad+.000236*sand.grad;
    let film=wet*smoothstep(-.028,.015,p.y-level());
    return Tissue(body,normalize(n-slope),vec3f(0.),.81-.32*wet,1.,film,0.);
}
fn timber(p:vec3f,n:vec3f,pixel:f32)->Tissue {
    let warp=km_band(p,n,vec3f(6.,2.,6.),531u,pixel);
    let q=p+vec3f(.016,0.,.013)*warp.value;
    let split=km_band(q,n,vec3f(39.,5.4,38.),527u,pixel);
    let fibres=km_band(q,n,vec3f(138.,23.,147.),121u,pixel);
    let bark=mix(vec3f(.026,.017,.012),vec3f(.177,.112,.064),
        smoothstep(-.52,.73,.41*warp.value+.82*split.value+.48*fibres.value));
    let grad=.006*warp.grad+.0039*split.grad+.00081*fibres.grad;
    return Tissue(bark,normalize(n-grad),vec3f(0.),.84,.96,0.,0.);
}
fn leaf(uv:vec2f,n:vec3f,code:u32,fp:f32)->Tissue {
    let kind=code/BLADE-1u;
    let age=f32((code>>8u)&255u)/255.;
    let tone=f32(code&255u)/255.;
    if kind<4u {
        let a=understory_leaf(uv,f32(kind),age,tone,fp);
        return Tissue(a.albedo,n,a.transmission,a.rough,1.,0.,a.vein);
    }
    let h=abs(uv.x-.5)*2.;
    let mid=us_stripe(uv.x-.5,.031,fp/.22);
    let lateral=us_stripe((uv.y-.37*h+.082*h*h)*(8.+6.*tone),.093,24.*fp);
    let vein=mid+.72*lateral*(1.-mid);
    let clear=mix(vec3f(.018,.058,.013),vec3f(.081,.175,.022),age);
    let base=mix(clear,vec3f(.104,.183,.062),tone*.48);
    let leaf_rgb=mix(base,vec3f(.218,.266,.094),.56*vein)*(.81+.32*uv.y);
    let petal=mix(vec3f(.634,.085,.106),vec3f(.907,.442,.422),uv.y+.08*vein);
    let flux=select(vec3f(.067,.146,.028),vec3f(.283,.092,.077),kind==5u);
    return Tissue(select(leaf_rgb,petal,kind==5u),n,flux*(1.-.53*vein),.45,1.,0.,vein);
}
fn tissue(v:Hit,n:vec3f,pixel:f32,fp:f32)->Tissue {
    if sample_mode()==CLAY {return Tissue(vec3f(.245),n,vec3f(0.),.76,1.,0.,0.);}
    if v.tag>=BLADE {return leaf(v.uv,n,v.tag,fp);}
    if v.tag==TIMBER {return timber(v.p,n,pixel);}
    if v.tag==BED {return mineral_bed(v.p,n,pixel);}
    return limestone(v.p,n,v.tag,pixel);
}

fn fifth(x:f32)->f32 {let q=x*x;return q*q*x;}
fn ggx(n:vec3f,d:vec3f,v:vec3f,r:f32,f0:f32)->f32 {
    let nl=saturate(dot(n,d));
    let nv=max(.011,dot(n,v));
    let h=safe_unit(d+v);
    let nh=saturate(dot(n,h));
    let vh=saturate(dot(v,h));
    let a2=r*r*r*r;
    let term=(a2-1.)*nh*nh+1.;
    let d_pi=a2/(term*term);
    let lambda_v=nl*sqrt(nv*nv*(1.-a2)+a2);
    let lambda_l=nv*sqrt(nl*nl*(1.-a2)+a2);
    let f=f0+(1.-f0)*fifth(1.-vh);
    return f*nl*d_pi*.5/max(.00001,lambda_v+lambda_l);
}
fn angular(sh:DiffuseSH,n:vec3f,p:vec3f,weight:f32)->vec3f {
    let c=mix(sh.mean,diffuse_irradiance(sh,n),Controls[4].w);
    let avg=sky_cosine(p,vec3f(1.,0.,0.));
    let ext=mix(avg,sky_cosine(p,n),Controls[4].w);
    return mix(ext,c,weight);
}
fn hue(code:u32)->vec3f {
    if code>=BLADE {
        let pal=array<vec3f,6>(vec3f(.043,.34,.105),vec3f(.54,.49,.26),vec3f(.39,.64,.051),
            vec3f(.93,.37,.032),vec3f(.048,.317,.174),vec3f(.91,.071,.346));
        return pal[code/BLADE-1u];
    }
    if code==TIMBER {return vec3f(.29,.096,.027);}
    if code==BED {return vec3f(.49,.31,.132);}
    return vec3f(.32,.325,.348);
}
struct Illumination { key:vec3f, fill:vec3f, solar:f32 }
fn illuminate(p:vec3f,n:vec3f,m:Tissue,v:vec3f,pixel:f32,thin:bool,quality:u32)->Illumination {
    let sh=incident_probe(p+n*.052);
    let w=probe_mix(p);
    let d=sunlight();
    let sun=sun_visibility(p,n,pixel,quality);
    let nl=dot(m.normal,d);
    let nv=saturate(dot(m.normal,v));
    let front=max(0.,nl)*smoothstep(-.14,.08,dot(n,d));
    let back=max(0.,-nl);
    let key=m.body*front+m.transmission*back;
    let diffuse=angular(sh,m.normal,p,w)*m.body;
    var through=vec3f(0.);
    if thin {through=m.transmission*angular(sh,-m.normal,p,w);}
    let sheen=.021+.979*fifth(1.-nv);
    let reflected=angular(sh,reflect(-v,m.normal),p,w);
    let f0=select(.034,.027,thin);
    let spec=ggx(m.normal,d,v,max(.23,m.rough),f0);
    let coat=ggx(m.normal,d,v,.219,.021);
    let finish=mix(spec,coat,m.film);
    let ambient_spec=mix(f0*(1.-.62*m.rough),sheen,m.film)*reflected;
    let energy=1.-mix(f0,mix(.022,sheen,.72),m.film);
    let direct=key_rgb()*sun*(key*energy+finish*smoothstep(-.05,.115,dot(n,d)));
    let indirect=m.cavity*(diffuse+through)*energy+ambient_spec;
    return Illumination(direct,indirect,sun);
}
fn visible_side(v:Hit,view:vec3f)->vec3f {
    let n=safe_unit(v.n);
    return select(n,-n,dot(view,n)<0. && v.tag>=BLADE);
}
@fragment fn mirror_pixel(v:Hit)->@location(0) vec4f {
    let pixel=max(length(dpdx(v.p)),length(dpdy(v.p)));
    let du=fwidth(v.uv);
    if v.p.y<level()-.002 {discard;}
    let e=eye();
    let view=normalize(vec3f(e.x,2.*level()-e.y,e.z)-v.p);
    let n=visible_side(v,view);
    let m=tissue(v,n,max(pixel,.008),max(.061,max(du.y,.22*du.x)));
    let l=illuminate(v.p,n,m,view,pixel,v.tag>=BLADE,4u);
    return vec4f(l.key+l.fill,1.);
}

struct Photo { @location(0) light:vec4f, @location(1) face:vec4f }
fn lum(rgb:vec3f)->f32 {return dot(rgb,vec3f(.2126,.7152,.0722));}
@fragment fn shade(v:Hit)->Photo {
    let pixel=max(length(dpdx(v.p)),length(dpdy(v.p)));
    let du=fwidth(v.uv);
    let fp=max(du.y,.22*du.x);
    let view=normalize(eye()-v.p);
    let n=visible_side(v,view);
    let m=tissue(v,n,pixel,fp);
    let l=illuminate(v.p,n,m,view,pixel,v.tag>=BLADE,16u);
    let total=l.key+l.fill;
    var shade_rgb=total;
    var ambient=lum(l.fill)/max(.00001,lum(total));
    switch sample_mode() {
        case 1u: {shade_rgb=vec3f(1.);}
        case 3u: {shade_rgb=m.body;}
        case 4u: {shade_rgb=.5+.5*m.normal;}
        case 5u: {shade_rgb=vec3f(m.rough);}
        case 6u: {shade_rgb=l.key;ambient=0.;}
        case 7u: {shade_rgb=l.fill;ambient=1.;}
        case 9u: {shade_rgb=hue(v.tag);}
        case 10u: {shade_rgb=vec3f(m.film,m.green,1.-m.cavity);}
        case 11u: {shade_rgb=.5+.5*n;}
        case 12u: {shade_rgb=vec3f(l.solar);}
        case 13u: {shade_rgb=select(vec3f(1.,0.,.35),vec3f(.01,.061,.014),all(abs(total)<vec3f(65000)));}
        default: {}
    }
    return Photo(vec4f(shade_rgb,length(v.p-eye())),vec4f(n,saturate(ambient)));
}
