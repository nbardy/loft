//@import "../../stdlib/core/frame_uniform.wgsl"
//@import "site.wgsl"
//@import "valley.wgsl"
//@import "view.wgsl"
//@import "../../stdlib/domains/plunge.wgsl"
//@import "../../stdlib/lighting/ripple_focus.wgsl"
//@import "spray.wgsl"
//@import "pool.wgsl"
//@import "../../stdlib/lighting/water_column.wgsl"
//@import "../../stdlib/lighting/directional_irradiance.wgsl"
//@import "field.wgsl"
//@import "shaft.wgsl"
//@import "swim.wgsl"

@group(2) @binding(0) var<storage,read_write> Counter:array<vec4f>;
@group(3) @binding(1) var Plate:texture_2d<f32>;
@group(3) @binding(2) var Surface:texture_2d<f32>;
@group(3) @binding(3) var Reflection:texture_2d<f32>;
@group(3) @binding(4) var Image:texture_2d<f32>;
@group(3) @binding(5) var Previous:texture_2d<f32>;
@group(3) @binding(6) var Exposure:texture_2d<f32>;

@group(3) @binding(7) var NearZ:texture_depth_2d;
@group(3) @binding(8) var RearZ:texture_depth_2d;
fn distance_at(ij:vec2i)->f32 {
    let z=textureLoad(NearZ,ij,0);
    if z>=1. {return 0.;}
    return length(local_ray(vec2f(ij)+.5))*.006/(1.0001-z);
}
fn plate_at(ij:vec2i)->vec4f {
    // A cleared sky pixel can share a colour target with the previous
    // lens sample. Invalidate that colour before refracting at the shore.
    let path=distance_at(ij);
    if path==0. {return vec4f(0.);}
    return vec4f(textureLoad(Plate,ij,0).rgb,path);
}

@compute @workgroup_size(1) fn open_sample(){
    let i=u32(Counter[9].z);
    var shift=vec2f(0);
    var shutter=0.;
    if i>0u {
        let group_i=(i-1u)/4u;
        let a=fract(vec2f(.375,.125)+vec2f(.754877666,.569840296)*f32(group_i));
        shift=a-.5;
        if ((i-1u)&1u)!=0u {shift=vec2f(-shift.y,shift.x);}
        if ((i-1u)&2u)!=0u {shift=-shift;}
        // Keep pairs symmetric in time. A quartet takes one pair
        // inside, and one outside, the middle half of the shutter.
        let t=fract(.224+.381966011*f32(group_i));
        let u=select(t,2.-t,((i-1u)&1u)!=0u);
        shutter=select(u,-u,((i-1u)&2u)!=0u)*.0025;
    }
    Counter[9]=vec4f(shift,f32(i+1u),shutter);
}
@vertex fn screen(@builtin(vertex_index) i:u32)->@builtin(position) vec4f {
    return vec4f(f32(i&1u)*4.-1.,f32(i&2u)*2.-1.,0.,1.);
}
@fragment fn empty_image()->@location(0) vec4f {return vec4f(0.);}
fn be_color(c:vec3f)->vec4f {return vec4f(c,1.);}
fn uv_pixel(uv:vec2f)->vec2i {
    return clamp(vec2i(uv*vec2f(frame.size.xy)),vec2i(0),vec2i(frame.size.xy)-1);
}
fn background(p:vec3f,d:vec3f)->vec3f {
    if !outdoors() {
        return mix(vec3f(.056,.054,.047),vec3f(.137,.142,.15),smoothstep(-.88,.31,d.y));
    }
    let canopy=outside(p,d);
    let l=max(0.,dot(d,sunlight()));
    let sky=mix(vec3f(.54,.64,.636),vec3f(1.4,1.81,2.12),smoothstep(-.08,.34,d.y));
    if wilderness() {
        let warmth=.27*pow(l,4.)+2.741*pow(l,26.);
        let zenith=vec3f(.389,.868,1.524);
        let clear=mix(vec3f(.967,1.318,1.691),zenith,smoothstep(.18,.873,d.y));
        return clear*Controls[5].z+canopy*.44+key_rgb()*warmth;
    }
    return sky*(.74*Controls[5].z)+canopy*.81+key_rgb()*(.26*pow(l,12.)+2.*pow(l,211.));
}

// Near-field contact. Only sources that fit inside a local ball can
// occlude it. A trunk a metre closer than a leaf never darkens that leaf.
fn contact(pixel:vec2f,p:vec3f,t:f32,n:vec3f)->f32 {
    let size_f=vec2f(frame.size.xy);
    let inv_size=1./size_f;
    let ext=extent();
    let scale=2.*ext.x*t*inv_size.x;
    let radius=min(56.,.087/max(.000001,scale));
    let basis_m=basis();
    let orig=focused_origin();
    let shift=Controls[9].xy;
    let pup_f=pupil()/focus_m();
    let near_bias=max(.00061*t,.41*scale);
    var dark=0.;
    var dir=vec2f(1.,0.);
    for(var i=0u;i<16u;i++){
        let h=(f32(i)+.55)/16.;
        let xy=vec2f(floor(pixel+dir*(1.15+h*h*radius)))+.5;
        dir=ga_next(dir);
        if any(xy<vec2f(0)) || any(xy>=size_f) {continue;}
        let zd=textureLoad(NearZ,vec2i(xy),0);
        if zd>=1. {continue;}
        let q=(xy+shift)*inv_size;
        let ray_l=vec3f((q*vec2f(2,-2)+vec2f(-1,1))*ext-pup_f,1.);
        let inv_dz=.006/(1.0001-zd);
        let z=length(ray_l)*inv_dz;
        if z<.001 || abs(z-t)>.113 {continue;}
        let delta=orig+(basis_m*ray_l)*inv_dz-p;
        let len=length(delta);
        let cos_n=(dot(delta,n)-near_bias)/max(.0001,len);
        dark+=saturate(cos_n-.077)*(1.-smoothstep(.006,.094,len));
    }
    let near=dark*(1.94/16.);
    if !wilderness() {return 1.-min(.81,near);}
    // Crevices between plates are too large for the 87 mm test but
    // too thin for a probe. Sample their projected horizon separately.
    // A nearby lip can hide the same sky in both estimates. Count it once.
    let outer=min(91.,.276/max(.000001,scale));
    let mid_bias=max(.0034,.56*scale);
    var middle=0.;
    var mdir=polar(.736);
    for(var j=0u;j<16u;j++){
        let h=sqrt((f32(j)+.5)/16.);
        let xy=floor(pixel+mdir*max(1.5,h*outer))+.5;
        mdir=ga_next(mdir);
        if any(xy<vec2f(0)) || any(xy>=size_f) {continue;}
        let zd=textureLoad(NearZ,vec2i(xy),0);
        if zd>=1. {continue;}
        let q=(xy+shift)*inv_size;
        let ray_l=vec3f((q*vec2f(2,-2)+vec2f(-1,1))*ext-pup_f,1.);
        let inv_dz=.006/(1.0001-zd);
        let z=length(ray_l)*inv_dz;
        if z<.001 || abs(z-t)>.364 {continue;}
        let delta=orig+(basis_m*ray_l)*inv_dz-p;
        let len=length(delta);
        let cosine=(dot(delta,n)-mid_bias)/max(.0001,len);
        middle+=saturate(cosine-.071)*(1.-smoothstep(.154,.362,len));
    }
    return 1.-min(.88,max(near*1.33,middle*(2.276/16.)));
}

fn surface_pixel(d:vec3f,pixel:f32)->mat2x2f {
    let axes=basis();
    // The primary sample covers one stratum. Keep the same footprint
    // in the crossing solve and the normal evaluation at that hit.
    let scale=Controls[6].z*pixel*max(.001,dot(d,axes[2]));
    let dy=select(-1.,1.,d.y>=0.)*max(.037,abs(d.y));
    let cross_x=axes[0].xz-d.xz*(axes[0].y/dy);
    let cross_y=axes[1].xz-d.xz*(axes[1].y/dy);
    return mat2x2f(cross_x*scale,cross_y*scale);
}
fn resolved_wave(p:vec3f,d:vec3f,pixel:f32)->vec3f {
    return Controls[8].y*ripple_footprint(p.xz,surface_pixel(d,pixel),clock_s());
}

fn interface_range(e:vec3f,d:vec3f)->f32 {
    let side=select(1.,-1.,diving());
    if d.y*side>=-.004 || (e.y-level())*side<=0. {return 1000.;}
    var dist=(level()-e.y)/d.y;
    if dist>20. {return 1000.;}
    if wilderness() {
        let footprint=surface_pixel(d,2.*extent().x/f32(frame.size.x));
        return ripple_crossing(e-UP*level(),d,footprint,clock_s(),Controls[8].y);
    }
    for(var j=0u;j<3u;j++){
        let p=e+d*dist;
        let pixel=dist*extent().x*2./f32(frame.size.x);
        let w=ripple_surface(p.xz,pixel,clock_s(),false);
        let step_m=(p.y-level()-w.x)/(side*min(-.055,side*(d.y-dot(w.yz,d.xz))));
        dist-=clamp(step_m,-.112,.112);
    }
    return dist;
}
fn mirror_radiance(p:vec3f,d:vec3f,t:f32,fresnel:f32)->vec3f {
    if wilderness() {
        let pixel=2.*t*extent().x/f32(frame.size.x);
        let leg=return_through_wave(p,d,pixel,1.);
        return river_mirror(leg.p,leg.d,t+leg.span,fresnel);
    }
    // Project the actual reflected direction through the virtual camera.
    let point_on_ray=p+d*min(4.,.72+.61*t);
    let reflected=vec3f(point_on_ray.x,2.*level()-point_on_ray.y,point_on_ray.z);
    let uv=screen_uv(reflected);
    let dims=vec2f(frame.size.xy);
    let fallback=outside(p,d)*1.31;
    var image=vec3f(0);
    var missing=0.;
    for(var j=0u;j<7u;j++){
        let xy=uv+polar(2.39996323*f32(j))*sqrt(f32(j))*1.13/dims;
        let c=textureLoad(Reflection,uv_pixel(xy),0);
        image+=mix(fallback,c.rgb,c.a);
        missing+=1.-c.a;
    }
    let edge=max(abs(uv.x-.5),abs(uv.y-.5));
    let blend=smoothstep(.479,.5,edge);
    if sample_mode()==17u {return vec3f(f32(edge>.5),mix(missing/7.,1.,blend),1.);}
    return mix(image/7.,fallback,blend);
}

// Bend toward the normal and look up a submerged intersection in the
// eye buffer. Keep the undistorted bed behind dry foreground silhouettes.
fn submerged(p:vec3f,d:vec3f,t:f32,under:vec4f)->vec4f {
    var path=.83;
    if under.w>0. {
        let bed=focused_origin()+normalize(p-focused_origin())*under.w;
        path=clamp((p.y-bed.y)/max(.12,-d.y),0.,1.69);
    }
    var value=under.rgb;
    for(var i=0u;i<3u;i++){
        let uv=screen_uv(p+d*path);
        if any(abs(uv-.5)>vec2f(.499)) {break;}
        let pixel=uv_pixel(uv);
        let plate=plate_at(pixel);
        if plate.w==0. {break;}
        let target_p=focused_origin()+sight(vec2f(pixel)+.5)*plate.w;
        if target_p.y>level()+.005 || plate.w<t-.012 {break;}
        value=plate.rgb;
        path=mix(path,clamp((target_p.y-p.y)/min(-.048,d.y),0.,2.),.74);
    }
    return vec4f(value,path);
}
fn water_color(p:vec3f,d:vec3f,t:f32,base:vec4f)->vec3f {
    let pixel=t*extent().x*2./f32(frame.size.x);
    if diving() {return inside_surface(p,d,t);}
    let wild=wilderness();
    let mode=sample_mode();
    let coverage=select(max(.08,-d.y),sqrt(max(.04,-d.y)),wild);
    var wave:vec3f;
    if wild {wave=resolved_wave(p,d,pixel);}
    else {wave=ripple_surface(p.xz,pixel/coverage,clock_s(),false);}
    var whitewater=vec3f(0.);
    if wild {whitewater=plunge_foam(spillway(),p.xz,spray_time(),pixel/coverage);}
    let n=normalize(horizontal(-wave.yz-Controls[8].y*whitewater.yz,1.));
    if whitewater.x>=.999 && mode!=14u && mode!=17u {
        return (.781+.156*n.y)*spray_sources(p,d);
    }
    let view=saturate(-dot(d,n));
    let c=1.-view;
    let fresnel=select(.02037+.97963*c*c*c*c*c,dielectric_fresnel(view,1./WATER_IOR),wild);
    let r_dir=reflect(d,n);
    if mode==17u {return mirror_radiance(p,r_dir,t,1.);}
    let glint_cos=saturate(dot(r_dir,sunlight()));
    var sun=0.;
    if !wild || mode==14u || glint_cos>.975 {sun=sun_visibility(p,UP,pixel,8u);}
    let refracted=refract(d,n,1./WATER_IOR);
    var bottom:vec4f;
    if wild {bottom=river_bed(p,refracted,base);}
    else {bottom=submerged(p,refracted,t,base);}
    let dist=bottom.w;
    if mode==14u {return vec3f(min(1.,dist*.4),fresnel,sun);}
    let reflection=mirror_radiance(p,r_dir,t,fresnel);
    var under:vec3f;
    if wild {
        // Integrate from the actual interface down the bent ray.
        // Air receives radiance divided by n² after the water path.
        under=column_image(bottom.rgb,p,refracted,dist,0.)/(WATER_IOR*WATER_IOR);
    } else {
        let trans=exp(-dist*vec3f(1.98,.848,.635));
        let scatter=vec3f(.015,.139,.105)*(.37*Controls[5].z+.68*sun*Controls[4].z);
        under=mix(scatter,bottom.rgb,trans);
    }
    var sun_glint=0.;
    if glint_cos>.975 {sun_glint=pow(glint_cos,915.)*sun;}
    let interface_rgb=mix(under,reflection,fresnel)+key_rgb()*sun_glint*.63;
    if whitewater.x>0. {
        let foam=(.781+.156*n.y)*spray_sources(p,d);
        return mix(interface_rgb,foam,whitewater.x);
    }
    return interface_rgb;
}
fn mist(rgb:vec3f,e:vec3f,d:vec3f,t:f32)->vec3f {
    let dist=min(12.,t);
    let dt=dist/18.;
    var tr=1.;
    var add=vec3f(0.);
    let g=.46;
    let phase=(1.-g*g)*pow(1.+g*g-2.*g*dot(d,sunlight()),-1.5);
    for(var j=0u;j<18u;j++){
        let p=e+d*(dt*(f32(j)+.5));
        let sigma=Controls[5].w*(.0017+.0028*exp(-1.6*max(p.y,0.)));
        let source=outside(p,UP)*.47+.233*key_rgb()*phase*depth_test(on_shadow_map(p));
        let a=1.-exp(-sigma*dt);
        add+=tr*a*source;
        tr*=1.-a;
    }
    return rgb*tr+add;
}

@fragment fn interface_pixel(@builtin(position) pos:vec4f)->@location(0) vec4f {
    let e=focused_origin();
    let d=sight(pos.xy);
    let a=plate_at(vec2i(pos.xy));
    let occupied=a.w>.001;
    let channel=sample_mode();
    let color=channel==0u || channel==8u;
    if channel==14u || channel==17u || channel==19u || channel==20u {
        if channel>=19u && !diving() {return be_color(vec3f(0.));}
        if !outdoors() {return be_color(vec3f(0.));}
        let t=interface_range(e,d);
        if t<.001 || t>=select(100.,a.w,occupied) {return be_color(vec3f(0.));}
        return be_color(water_color(e+d*t,d,t,a));
    }
    if !color && channel!=2u && channel!=6u && channel!=7u && channel!=15u {
        return be_color(select(vec3f(0.),a.rgb,occupied));
    }
    var range_m=select(100.,a.w,occupied);
    let has_water=outdoors() && color;
    var dist=1000.;
    if has_water {dist=interface_range(e,d);}
    let hit_water=has_water && dist>.001 && dist<range_m;
    var rgb=vec3f(0.);
    if hit_water {
        range_m=dist;
        rgb=water_color(e+d*dist,d,dist,a);
    } else {
        if occupied {
            rgb=a.rgb;
            let surf=textureLoad(Surface,vec2i(pos.xy),0);
            if dot(surf.rgb,surf.rgb)>0. {
                let n=un_oct(vec2f(textureLoad(Plate,vec2i(pos.xy),0).w,surf.w));
                let ao=contact(pos.xy,e+d*a.w,a.w,n);
                rgb=max(vec3f(0.),rgb-(1.-ao)*surf.rgb);
            }
        } else if channel!=6u && channel!=7u && channel!=15u {
            rgb=background(e,d);
        }
    }
    if has_water {
        if diving() {
            if !occupied && range_m>99. {rgb=vec3f(0.);}
            let depth=select(level()-e.y,d.y*range_m,dist==range_m);
            rgb=column_image(rgb,e,d,range_m,depth)+suspended(e,d,range_m);
        } else if wilderness() {
            let pixel=min(range_m,length(LIP-e))*extent().x*2./f32(frame.size.x);
            rgb=stream_in_air(rgb,e,d,range_m,.031,pixel*max(.605,Controls[6].z));
            rgb=moist_air(rgb,e,d,range_m);
        } else {rgb=mist(rgb,e,d,range_m);}
    }
    return be_color(rgb);
}
@fragment fn sum_light(@builtin(position) p:vec4f)->@location(0) vec4f {
    let c=textureLoad(Image,vec2i(p.xy),0);
    let old=textureLoad(Previous,vec2i(p.xy),0);
    return mix(old,c,1./max(1.,Controls[9].z));
}
@fragment fn copy_image(@builtin(position) p:vec4f)->@location(0) vec4f {
    return textureLoad(Exposure,vec2i(p.xy),0);
}
