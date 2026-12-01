// A rachis and its two attached ranks of pinnae. The width taper, swept tips
// and alternate insertion coordinates are shared by visibility and shading.
fn leaf_mask(m:u32,uv:vec2f,id:f32)->f32 {
    let x=uv.x*2-1; let ax=abs(x); let t=uv.y;
    if m==TURF {
        let tuft=fract(id*.618034);var mask=-1.;
        for(var k=0;k<5;k++){
            let phase=f32(k)*2.39996+tuft*6.28318;
            let length_m=.62+.35*sin(phase+1.1);
            let u=t/length_m;
            let stalk=.78*sin(phase)*u+.23*cos(phase+2*u)*u;
            mask=max(mask,min(1-u,.077*(1-.81*u)-abs(x-stalk)));
        }
        return mask;
    }
    if m==SPRAY {
        // Opposite petioles carry palmately lobed laminae; light shows through
        // the forks between the blades and the twig.
        let k=floor(t*5.0+select(0.0,0.40,x>0));
        let seed=fract(sin(id*1.7+k*31.0)*4375.1);
        let t0=fract(t*5.0+select(0.0,0.40,x>0))-0.48;
        let y=t0-0.25*ax;
        let petiole=min(0.42-ax,0.027-abs(y+0.22-0.38*ax));
        let q=vec2f((ax-0.53-0.12*seed)/0.36,(y+0.038)/0.43);
        let theta=atan2(q.y,q.x);
        let rim=0.73+0.23*cos(5*theta+0.3)+0.09*cos(9*theta)-0.12*cos(theta+PI)+0.045*cos(23*theta);
        return max(0.030*(1-0.67*t)-ax,max(petiole,rim-length(q)));
    }
    if m==FERN {
        if id>=1000 {return leaf_contour(vec2f(2*uv.x-1,uv.y)).x;}
        if id<60 {return 1.;}
        let chart=fern_pinna_chart(uv);
        return max((.028+.017*(1-t)-ax)*8,select(-1.0,min(1-chart.y,leaf_contour(chart).x),t>.08));
    }
    if m==FAN {
        return cedar_fan_contour(uv,id);
    }
    if m==BEARD {
        var best=-1.0;
        for(var i=0;i<7;i++){
            let k=f32(i); let end=0.36+0.61*fract(sin(k*13.1+id*0.12)*4517.1);
            let s=t/end; let track=(k/3.0-1)*0.63*(0.24+0.75*t)+0.075*sin(7*t+k+id);
            let fringes=.30+.49*abs(sin(t*61+k*5))+.21*sin(t*173+id*.76+k);
            best=max(best,min(1-s,(.032+.084*fringes)*(1-0.77*s)-abs(x-track)));
        }
        return best;
    }
    return 1.0;
}
fn patch_covered(tag:f32,uv:vec2f)->bool {return leaf_mask(mat_id(tag),uv,floor(tag/16))>=0.;}
fn flame(uv:vec2f)->vec3f {
    let core=(1-smoothstep(.17,.86,uv.y))*(.88+.12*cos(TURN*uv.x));
    return mix(vec3f(11.6,1.42,.070),vec3f(56,19,2.8),core);
}
fn foliage_maps(m:u32,p:vec3f,uv:vec2f,id:u32,eco:EcoCell,top:bool,foot:f32)->BotanicalMaps {
    var chart=fern_pinna_chart(uv);var age=frond_age(id);
    if m==FERN && id>=1000u {chart=vec2f(2*uv.x-1,uv.y);age=frond_age((id-1000u)/28u);}
    if m==FERN && id<60u {chart=vec2f(0,uv.y);}
    if m==SPRAY {
        let x=2*uv.x-1;chart=vec2f((fract(5*uv.y+select(0.0,.4,x>0))-.5)*2.3,clamp(abs(x),0,1));
        age=.45*rnd(id/8u+19u);
    }
    if m==FAN {let w=abs(uv.x*2-1);chart=vec2f((fract(9*uv.y-1.75*w+.32*w*w)-.5)*2,w);age=.26*rnd(id/8u+39u);}
    var a=leaf_vein_maps(chart,age,true,foot*select(110.0,230.0,m==FAN),select(.72,.41,m==FERN));
    // The same folded optical mid-surface presents a recessed vein above
    // and a raised rib below. Only the exposed cuticle differs by face.
    if !top {a.roughness=clamp(.72+(a.roughness-.24)*1.3,.72,.85);}
    // Sun-exposed blades invest in carotenoids; shaded leaves stay
    // darker, with more chlorophyll per area. Age still belongs to the frond.
    let exposure=smoothstep(.04,.81,eco.hydro.z);
    if m!=FAN {a.albedo*=mix(vec3f(.83,.83,.94),vec3f(1.24,1.22,.73),exposure);}
    if m==FAN {a.albedo*=vec3f(.57,.79,.88);a.thickness=mix(.30,.78,a.thickness);}
    let resolve=1-smoothstep(.0012,.010,foot);
    a.tangent_normal=normalize(mix(vec3f(0,0,1),a.tangent_normal,resolve));
    if m==FERN && id<1000u {
        // The pinna midrib runs outward on either side of the rachis.
        // Rotate its chart into the frond frame and cup each blade locally.
        let hand=select(-1.0,1.0,uv.x>.5);let g=a.tangent_normal;
        let axial=.34*chart.x*(1-chart.y)*smoothstep(.04,.16,chart.y);
        a.tangent_normal=normalize(vec3f(hand*(g.y-.31*g.x),-g.x+axial,g.z));
    }
    let wax=grain3(p*vec3f(96,148,106)+vec3f(f32(id)*.31));
    let wet=mix(wax,.5,smoothstep(.0018,.012,foot));
    if top {a.roughness=mix(a.roughness,.12,smoothstep(.35,.70,wet)*eco.hydro.y);}
    a.albedo*=mix(.69,1.10,wet)*(1-.25*smoothstep(.44,.98,a.thickness));
    a.tangent_normal=normalize(vec3f((.31+.79*smoothstep(.67,.96,a.thickness))*a.tangent_normal.xy,a.tangent_normal.z));
    return a;
}
struct ForestSurface { bsdf:SurfaceClosure, shell:ShellHit, amount:f32, wood:bool, horizontal:bool }
fn forest_surface(m:u32,p:vec3f,raw:vec3f,across:vec3f,uv:vec2f,id:u32,eco:EcoCell,front:bool,foot:f32,v:vec3f)->ForestSurface {
    let n=select(-raw,raw,front);let wet=saturate(eco.hydro.y);
    var hit=ShellHit(p,n,.5,0,0);var amount=0.;
    let wood=m==CEDAR || m==HEART || m==BARK;
    var cover=select(0.,1.,m==MOSS);
    if m==STONE && id<112u {cover=smoothstep(.0,.105,colonization(uv,p,id,eco));}
    var closure=surface_closure(n,vec3f(.16),.76,1.,.08,0.,0.);
    if m==SOIL {
        let humus=grain3(p*3.2);
        if p.y<creek_wave(p.xz).x {
            closure.body=mix(vec3f(.049,.030,.014),vec3f(.255,.183,.094),humus)*(.84+.30*grain3(p*51.));
        }else{
            closure=litter_surface(p,n,wet,foot);
            cover=smoothstep(.38,.78,eco.hydro.w+.65*(humus-.5))*smoothstep(.07,.40,p.y);
        }
    }
    if m==STONE || m==CARVED {closure=granite_surface(p,n,wet,foot);}
    if wood || cover>.002 || m==TURF || m==BEARD {
        let sheet_tuft=m==TURF || m==BEARD;
        amount=select(cover,select(.59,.34,m==BARK),wood)*smoothstep(.0,.22,dot(n,v))*(1-smoothstep(.008,.036,foot));
        if amount>.004 {
            if id==150u && wood {
                hit=volume_carve(transpose(LOG_FRAME)*p,transpose(LOG_FRAME)*n,transpose(LOG_FRAME)*v,wood,amount,foot);
                hit.position=LOG_FRAME*hit.position;hit.normal=LOG_FRAME*hit.normal;
            }else{hit=volume_carve(p,n,v,wood,amount,foot);}
        }
        let q=hit.position;
        if wood {
            let basal=exp(-max(0.,q.y-terrain(q.xz))/1.35)*wet;
            closure=cedar_surface(select(q,transpose(LOG_FRAME)*q,id==150u),hit.normal,hit.height,wet,basal,m==HEART,id==150u);
        }else{
            let felt=moss_surface(q,hit.normal,select(hit.height,uv.y,sheet_tuft),wet,sheet_tuft);
            closure=interpolate_surface(closure,felt,select(cover,1.,sheet_tuft));
        }
    }
    if m==FERN || m==FAN || m==SPRAY {
        let a=foliage_maps(m,p,uv,id,eco,front,foot);
        let rgb=a.albedo*a.cavity_ao;
        let normal=mapped_normal(a.tangent_normal,raw,across,v);
        closure=surface_closure(normal,rgb,a.roughness,a.thickness,.17,1.,0.);
        // Carotenoids and tannins remain as chlorophyll decays. Couple the
        // transmitted spectrum to the measured reflectance of the same blade.
        let russet=smoothstep(.75,1.9,rgb.r/max(.002,rgb.g));
        closure.through=mix(closure.through,closure.through*vec3f(1.48,.54,.37),russet);
        closure.through=min(closure.through,vec3f(1)-closure.body);
    }
    if m==BRONZE {closure=surface_closure(n,vec3f(.31,.143,.045),.25,1.,.72,0.,0.);closure.f0=vec3f(.69,.39,.15);}
    if m==FIRE {closure.body=vec3f(1);}
    if m==WATER {closure.body=vec3f(.38,.31,.21);}
    // A strongly folded resolved microfacet can face into its macro shell.
    // Project it into the outgoing hemisphere before sampling the VNDF.
    closure.n=normalize(closure.n+v*max(0.,.045-dot(closure.n,v)));
    return ForestSurface(closure,hit,amount,wood,id==150u && wood);
}
fn forest_shadow(s:ForestSurface,p:vec3f,n:vec3f,l:vec3f,foot:f32)->f32 {
    if s.horizontal {
        var h=s.shell;h.position=transpose(LOG_FRAME)*h.position;
        return shell_visibility(h,transpose(LOG_FRAME)*p,transpose(LOG_FRAME)*n,transpose(LOG_FRAME)*l,s.wood,s.amount,foot);
    }
    return shell_visibility(s.shell,p,n,l,s.wood,s.amount,foot);
}
