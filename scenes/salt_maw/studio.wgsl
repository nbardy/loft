{{CORE}}
{{TISSUE}}
{{SILT}}
{{MINERAL}}
{{MUCOSA}}
{{SCUTE}}
{{HORN}}
{{FURROW}}
{{HIDE}}
{{CARDS}}
{{AREA}}
@group(1) @binding(0) var<storage,read> ContinuumBank:array<ContinuumRow>;
@group(1) @binding(1) var<storage,read> ContinuumStatus:array<ContinuumState>;
fn continuum_load(i:u32)->ContinuumRow {return ContinuumBank[i];}

// The two specimens use the same rest coordinates, millimetres per pixel,
// and cards as one another. The macro view holds the central mark still.
fn sdf(p:vec3f)->f32 {
    let sphere=length(p+vec3f(.237,0,0))-.207;
    let q=p-vec3f(.232,-.012,0);
    let d=abs(vec3f(.94*q.x+.341*q.z,q.y,.94*q.z-.341*q.x))-vec3f(.127,.136,.078);
    let blank=length(max(d,vec3f(0)))+min(0.,max(max(d.x,d.y),d.z))-.06;
    return min(sphere,blank);
}
fn trace(ro:vec3f,rd:vec3f)->f32 {
    var t=0.;
    for(var i=0;i<52;i++){
        let h=sdf(ro+rd*t);
        if h<.00002 {return t;}
        t+=h;
        if t>2. {break;}
    }
    return 3.;
}
// The area integrator asks for a blocker before the light. Both test
// solids are convex, so only the other one can interrupt an outward ray.
struct Blocker { tri:u32 }
fn intersectMesh(o:vec3f,d:vec3f,near:f32,far:f32,shadow:bool)->Blocker {
    let sign_x=select(1.,-1.,o.x>0.);
    if sign_x*d.x<=0. {return Blocker(0u);}
    let plane=max(near,-o.x/d.x);
    if plane>=far {return Blocker(0u);}
    let t=trace(o+d*plane,d);
    return Blocker(u32(t<far-plane));
}
fn gradient(p:vec3f)->vec3f {
    let e=vec2f(.0001,0);
    return normalize(vec3f(sdf(p+e.xyy)-sdf(p-e.xyy),sdf(p+e.yxy)-sdf(p-e.yxy),sdf(p+e.yyx)-sdf(p-e.yyx)));
}
fn swatch(p:vec3f,n:vec3f,v:vec3f,fp:f32)->Tissue {
    let settings={{SETUP}}();
    let id=u32(settings.x);
    let stock=array(vec3f(.214,.107,.05),vec3f(.35,.048,.022),vec3f(.51,.146,.055),vec3f(.47,.245,.109))[id];
    let wet=array(0.,.86,.54,.78)[id];
    let wear=array(.12,0.,.38,.73)[id];
    let tangent=select(vec3f(1,0,0),vec3f(0,0,1),abs(n.x)>.95);
    let surface={{DRESSING}}();
    let chart=vec2f(dot(p,tangent),p.y)+vec2f(3.11,surface.x);
    let seed=ContinuumStatus[0].seed;
    let t=normalize(tangent-n*dot(tangent,n));
    let b=cross(t,n);
    // Chart y goes up while cross(t,n) points down at the centre.
    // All the surface layers in the finite rig need the same pullback.
    let inv=mat2x2f(dot(t,tangent),t.y,dot(b,tangent),b.y);
    var unit=mat2x2f(1.,0.,0.,1.);
    if settings.z>=1.5 {unit=inv;}
    var skin=tissue_finish(chart,fp,n,tangent,unit,wet,wear,stock,settings.w,seed);
    let outer={{CUTICLE}}();
    if id==0u && outer.x>0. {
        let ring=vec2f(.147+.78*p.y+.053*dot(p,tangent),1./.78);
        skin=continuum_scute(skin,chart,ring,fp,n,tangent,unit,outer.x*settings.w,outer.y,seed).finish;
    }
    let glaze={{TOOTH_FINISH}}();
    if id==3u && glaze.x>0. {
        let axis=vec2f(dot(p,tangent),p.y+.57);
        let plate=continuum_enamel(skin,axis,vec2f(.99,.88),fp,n,tangent,unit,glaze.x*settings.w,glaze.y,glaze.z,seed);
        skin=plate.finish;
    }
    let treatment={{LINING}}()*settings.w;
    if (id==1u || id==2u) && any(treatment>vec4f(0.)) {
        let membrane=continuum_mucosa_filtered(skin,chart,fp,n,tangent,unit,f32(id==1u),f32(id==2u),treatment,seed,saturate(surface.y));
        skin=membrane.finish;
    }
    if surface.y>0. && id!=3u {
        let map=SkinMap(chart,inv,fp,fp,inv*fp);
        let finish=dress_mantle(skin,map,n,tangent,v,vec2f(0.),skin.moisture,surface.y,surface.z,seed);
        skin=finish.skin;
    }
    let wet_sand={{BINDER}}();
    if wet_sand>=0. {
        let layer=continuum_silt(skin,chart,fp,n,tangent,unit,{{DUST}}(),wet_sand,seed);
        if {{CONTROLS}}().x==8. {
            let rgb=round(255.*layer.grains/(layer.grains+.5))/255.;
            skin.base=select(rgb/12.92,pow((rgb+.055)/1.055,vec3f(2.4)),rgb>vec3f(.04045));
            return skin;
        }
        return layer.finish;
    }
    let mask=crust_mask(chart,fp,{{DUST}}(),seed);
    return tissue_crust(skin,chart,fp,n,tangent,unit,mask,seed);
}
fn direct(p:vec3f,n:vec3f,v:vec3f,mat:Tissue,rake:bool,solid:bool,finite:bool)->vec3f {
    let basis=transpose(continuum_surface_frame(mat.n));
    let specular={{CONTROLS}}().x==9.;
    var radiance=select(sheet_fill(mat.n,rake)*mat.base*.56,vec3f(0.),specular);
    for(var j=0u;j<select(3u,2u,rake);j++){
        let card_light=sheet_card(j,rake,false);
        let l=normalize(card_light.axis);
        if finite {
            let t=normalize(cross(vec3f(0,1,0),l));
            let box=Rectangle(p+l,card_light.extent.x*t,card_light.extent.y*cross(l,t),l,card_light.radiance);
            let result=rectangular_area(box,p,n,mat.n,v,mat.rough,mat.base,vec3f(.028),select(0u,6u,solid));
            radiance+=result.glossy+select(result.diffuse,vec3f(0.),specular);
            continue;
        }
        if dot(l,mat.n)<=0. {continue;}
        if solid && trace(p+.00035*l,l)<2. {continue;}
        let omega=4.*card_light.extent.x*card_light.extent.y;
        let rough=select(max(mat.rough,.42),mat.rough,{{DRESSING}}().y>0.);
        var brdf=continuum_fast_far_brdf(basis*v,basis*l,mat.base,rough,vec3f(.028));
        if specular {brdf=continuum_smooth_ggx_lobe(basis*v,basis*l,mat.rough,vec3f(.028));}
        radiance+=omega*card_light.radiance*brdf*max(0.,dot(mat.n,l));
    }
    return radiance;
}
@vertex fn screen(@builtin(vertex_index) i:u32)->@builtin(position) vec4f {
    return vec4f(array(vec2f(-1,-1),vec2f(3,-1),vec2f(-1,3))[i],0,1);
}
// Bake the undeformed Continuum stack in tangent space. A complete
// turn is 2048 texels. Below row 352 the axial pitch opens by four.
// Change pitch at a mesh row, or interpolating UVs across that row
// moves the material when a valve bends. The switch is below the collar.
fn mantle_atlas(uv:vec2f,texel:f32,channel:u32)->vec4f {
    let h=uv.y-.90625;
    let pitch=select(4.,1.,h>=0.);
    let chart=vec2f(uv.x*49.152,-15.12+49.152*h*pitch);
    let edge=smoothstep(6.8,9.45,chart.y);
    let inside=smoothstep(10.23,11.67,chart.y);
    let rim=edge*(1.-inside);
    let base=mix(mix(vec3f(.185,.083,.042),vec3f(.34,.095,.042),edge),
                 vec3f(.37,.046,.032),inside);
    let n=vec3f(0.,0.,1.);
    let t=vec3f(1.,0.,0.);
    // The material basis uses cross(t,n), pointing down this chart.
    // Cycles decodes the stored normal in positive texture V.
    let inv=mat2x2f(1.,0.,0.,-1.);
    let span=mat2x2f(texel,0.,0.,-pitch*texel);
    let seed=ContinuumStatus[0].seed;
    let d={{DRESSING}}();
    let fp=pitch*texel;
    var skin=tissue_finish(chart,fp,n,t,inv,.54*rim+.86*inside,.12*(1.-edge)+.38*rim,base,1.,seed);
    if edge>0. {
        skin=continuum_mucosa_filtered(skin,chart,fp,n,t,inv,inside,rim,
                  {{LINING}}(),seed,saturate(d.y)).finish;
    }
    if d.y>0. {
        let map=SkinMap(chart,inv,fp,texel,span);
        skin=dress_mantle(skin,map,n,t,n,vec2f(0.),skin.moisture,d.y,d.z,seed).skin;
    }
    if channel==10u {return vec4f(skin.base,1.);}
    let data=select(vec3f(skin.rough,skin.moisture,0.),.5+.5*skin.n,channel==11u);
    // Exact UNORM data through the sRGB print attachment.
    let code=round(255.*saturate(data))/255.;
    return vec4f(select(code/12.92,pow((code+.055)/1.055,vec3f(2.4)),code>vec3f(.04045)),1.);
}
@fragment fn specimen_shot(@builtin(position) pixel:vec4f)->@location(0) vec4f {
    let size=vec2f(frame.size.xy);
    let uv=(pixel.xy-.5*size)*vec2f(1,-1)/size.x;
    let setting={{SETUP}}();
    let options={{CONTROLS}}();
    if options.x>=10. {
        let atlas=vec2f(pixel.x,size.y-pixel.y)/size.x;
        return mantle_atlas(atlas,49.152/size.x,u32(options.x));
    }
    let solid=options.y<.5;
    let scale=setting.y*.001;
    let fp=scale/size.x;
    let finite=setting.z>=1.5;
    let rake=setting.z>select(.5,2.5,finite);
    if options.x==6. || options.x==7. {
        let fine=options.x>6.5;
        let chart=uv*scale/49.152;
        // Keep the lattice arguments constant at every call. A
        // dynamically selected period here also applied to the other
        // three calls in the finished material on the tested adapter.
        let unit=mat2x2f(1.,0.,0.,1.);
        let seed=ContinuumStatus[0].seed;
        var grain=vec4f(0);
        if fine {
            grain=silt_grain(chart,fp,unit,12288,mat2x2f(4.,3.,-3.,4.),.148,seed);
        } else {
            grain=silt_grain(chart,fp,unit,1536,mat2x2f(3.,4.,-4.,3.),.091,seed);
        }
        let code=vec3f(vec2f(128.)+54.*grain.xy,255.*grain.z/(grain.z+.5));
        // The studio writes the sRGB attachment directly. A zero
        // slope must read back as byte 128, never as luminance 0.502.
        let rgb=saturate(round(code)/255.);
        return vec4f(select(rgb/12.92,pow((rgb+.055)/1.055,vec3f(2.4)),rgb>vec3f(.04045)),1.);
    }
    var p=vec3f(uv,0);
    var v=vec3f(0,0,1);
    var n=v;
    var throughput=vec3f(1);
    var sum=vec3f(0);
    var width=fp;
    if solid {
        let t=trace(p+v,-v);
        if t>2. {return vec4f(background(uv),1);}
        p+=v*(1.-t);
        n=gradient(p);
    }
    for(var bounce=0;bounce<3;bounce++){
        let m=swatch(p*scale,n,v,width/max(.18,dot(n,v)));
        switch u32(options.x){
            case 1u,8u:{return vec4f(m.base,1);}
            case 2u:{return vec4f(.5+.5*m.n,1);}
            case 3u:{return vec4f(vec3f(m.rough),1);}
            case 4u:{return vec4f(vec3f(m.moisture),1);}
            case 9u:{
                // Dark lobes on the gum often give less than one sRGB code.
                // Store the sign, exponent and 15 leading mantissa bits.
                let spec=direct(p,n,v,m,rake,solid,finite);
                let y=bitcast<u32>(dot(spec,vec3f(.2126,.7152,.0722)));
                let rgb=vec3f((vec3u(y)>>vec3u(24,16,8))&vec3u(255))/255.;
                return vec4f(select(rgb/12.92,pow((rgb+.055)/1.055,vec3f(2.4)),rgb>vec3f(.04045)),1.);
            }
            default:{}
        }
        sum+=throughput*direct(p,n,v,m,rake,solid,finite);
        let ray=reflect(-v,m.n);
        let fresnel=.028+.972*pow(1.-saturate(dot(v,m.n)),5.);
        throughput*=fresnel;
        let t=select(3.,trace(p+.0004*n,ray),solid && dot(ray,n)>0.);
        if t>2. {
            // Finite direct already includes the glossy image of the boxes.
            sum+=throughput*select(studio_light(ray,m.rough,rake,false),sheet_fill(ray,rake),finite);
            break;
        }
        width=continuum_advance_cone(width,t*scale,fp,m.rough);
        p+=.0004*n+t*ray;
        n=gradient(p);
        v= -ray;
    }
    if options.x==5. {return vec4f(select(vec3f(0),vec3f(1,0,1),any(sum!=sum)||any(abs(sum)>vec3f(65504))),1);}
    return vec4f(display(.76*sum),1);
}
