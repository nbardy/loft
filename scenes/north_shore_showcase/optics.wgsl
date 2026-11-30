fn pinna_chart(uv:vec2f)->vec2f {
    let x=2*uv.x-1;let t=uv.y;
    let envelope=pow(max(.0001,sin(PI*t)),.72)*(1.14-.29*t);
    let w=abs(x)/max(.035,envelope);
    let phase=t*16-.93*w-.11*w*w+select(.04,.48,x>0);
    return vec2f((fract(phase)-.5)*2.72,w);
}
// A rachis and its two attached ranks of pinnae. The width taper, swept tips
// and alternate insertion coordinates are shared by visibility and shading.
fn leaf_mask(m:u32,uv:vec2f,id:f32)->f32 {
    let x=uv.x*2-1; let ax=abs(x); let t=uv.y;
    if m==TURF {
        let track=abs(fract((x+t*0.12)*2.8)-0.5)*2;
        return min(1-t,0.78*(1-t)-track);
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
        let chart=pinna_chart(uv);
        return max((.028+.017*(1-t)-ax)*8,select(-1.0,min(1-chart.y,leaf_contour(chart).x),t>.08));
    }
    if m==FAN {
        let env=.88*pow(max(.001,sin(PI*t)),.56);let w=ax/max(env,.019);
        let v=t*9-1.75*w+.32*w*w;
        let scale=abs(fract(v)-.5)*2;
        let branchlet=.77*(1-.49*w)-scale+.12*cos(35*w+v);
        return max(.035*(1-.7*t)-ax,min(1-w,branchlet));
    }
    if m==BEARD {
        var best=-1.0;
        for(var i=0;i<7;i++){
            let k=f32(i); let end=0.36+0.61*fract(sin(k*13.1+id*0.12)*4517.1);
            let s=t/end; let track=(k/3.0-1)*0.63*(0.24+0.75*t)+0.075*sin(7*t+k+id);
            let fringes=0.45+0.55*abs(sin(t*91+k*5));
            best=max(best,min(1-s,(.072+.132*fringes)*(1-0.77*s)-abs(x-track)));
        }
        return best;
    }
    return 1.0;
}
fn thin(m:u32)->bool {return m==FERN || m==SPRAY || m==BEARD || m==FAN || m==TURF;}
fn flame(uv:vec2f)->vec3f {
    let core=(1-smoothstep(.17,.86,uv.y))*(.88+.12*cos(TURN*uv.x));
    return mix(vec3f(5.8,.71,.035),vec3f(28,9.5,1.4),core);
}
fn material_at(m:u32,p:vec3f,n:vec3f,uv:vec2f,id:u32,eco:EcoCell,top:bool,foot:f32,view:vec3f)->BotanicalMaps {
    var a=BotanicalMaps(vec3f(.10),vec3f(0,0,1),.76,1,1);
    if m==FERN || m==SPRAY || m==FAN {
        var chart=pinna_chart(uv);var age=frond_age(id);
        if m==SPRAY {
            let x=2*uv.x-1;chart=vec2f((fract(5*uv.y+select(0.0,.4,x>0))-.5)*2.3,clamp(abs(x),0,1));
            age=.45*rnd(id/8u+19u);
        }
        if m==FAN {let w=abs(uv.x*2-1);chart=vec2f((fract(9*uv.y-1.75*w+.32*w*w)-.5)*2,w);age=.26*rnd(id/8u+39u);}
        a=leaf_analytical_maps_filtered(chart,age,top,foot*select(110.0,230.0,m==FAN));
        // Sun-exposed blades invest in carotenoids; shaded leaves stay
        // darker, with more chlorophyll per area. Age still belongs to the frond.
        let exposure=smoothstep(.04,.81,eco.hydro.z);
        if m!=FAN {a.albedo*=mix(vec3f(.83,.83,.94),vec3f(1.24,1.22,.73),exposure);}
        if m==FAN {a.albedo*=vec3f(.57,.79,.88);a.thickness=mix(.30,.78,a.thickness);}
        let resolve=1-smoothstep(.0012,.010,foot);
        a.tangent_normal=normalize(mix(vec3f(0,0,1),a.tangent_normal,resolve));
        if m==FERN {
            // The pinna midrib runs outward on either side of the rachis.
            // Rotate its chart into the frond frame and cup each blade locally.
            let hand=select(-1.0,1.0,uv.x>.5);let g=a.tangent_normal;
            let axial=.34*chart.x*(1-chart.y)*smoothstep(.04,.16,chart.y);
            a.tangent_normal=normalize(vec3f(hand*(g.y-.31*g.x),-g.x+axial,g.z));
        }
        return a;
    }
    if m==CEDAR || m==HEART {
        a=cedar_bark_analytical_maps(vec2f(uv.x,p.y),p.y-stand_seed(min(id,95u)).y,eco.hydro.y);
        // The bark chart wraps u once per circumference, while its axial v
        // already measures metres. Convert the height derivatives to slopes.
        let circumference=TURN*max(.10,stand_seed(min(id,95u)).w);
        a.tangent_normal=normalize(vec3f(a.tangent_normal.x/circumference,a.tangent_normal.yz));
        if m==CEDAR {let base=exp(-max(0.0,p.y-stand_seed(min(id,95u)).y)/.65);a.albedo=mix(a.albedo,vec3f(.046,.080,.021),base*(1-a.cavity_ao));}
        if m==HEART {a.albedo=mix(a.albedo,vec3f(.223,.082,.029),.54);a.roughness=.42;}
        return a;
    }
    if m==BARK {let bark=.5+.5*cos(TURN*(uv.x*8+.12*p.y));
        a.albedo=mix(vec3f(.065,.042,.026),vec3f(.185,.127,.069),bark);return a;}
    if m==FIRE {a.albedo=flame(uv);return a;}
    if m==BRONZE {a.albedo=vec3f(.217,.109,.040);a.roughness=.29;return a;}
    if m==WATER {a.albedo=vec3f(.38,.31,.21);a.roughness=.04;return a;}
    let chart=p.xz+vec2f(.39,.72)*p.y;
    if m==BEARD || m==TURF || m==MOSS {
        a=moss_analytical_maps_filtered(vec3f(0),n,chart,eco.hydro.y,foot);
        if m==BEARD {a.albedo=mix(a.albedo,vec3f(.125,.18,.05),.38);a.thickness*=1-.87*uv.y;}
        a.albedo=porous_velvet(a.albedo,.16*eco.hydro.y,.013,.24,n,view,OPENING);
        return a;
    }
    let coarse=.65*grain3(p*3.1)+.35*grain3(p*7.2);
    var moss=0.0;
    if m==SOIL {
        a.albedo=mix(vec3f(.007,.004,.002),vec3f(.072,.047,.022),coarse);
        moss=smoothstep(.38,.76,eco.hydro.w+.58*(coarse-.5))*smoothstep(.06,.32,p.y);
        if p.y<creek_wave(p.xz).x {a.albedo=mix(vec3f(.064,.049,.033),vec3f(.24,.19,.124),coarse);}
    } else {
        let gravel=mix(grain3(p*75+f32(id)),.5,smoothstep(.005,.018,foot));
        let dry=mix(vec3f(.046,.047,.043),vec3f(.245,.232,.194),coarse)*(.68+.62*gravel);
        a.albedo=wet_porosity(dry,.67,eco.hydro.y)*mix(.45,.90,smoothstep(.05,.36,p.y));
        let strata=strata_stack(1-saturate(n.y),1-coarse,.2,eco.hydro.y,eco.cover.x,.95);
        a.albedo*=vec3f(1)-strata.y*vec3f(.24,.32,.41);
        a.roughness=toksvig_roughness(mix(.64,.24,eco.hydro.y),.055*smoothstep(.003,.022,foot));
        if m==CARVED && id>=4u && id<=7u {a.roughness=.19;}
        if m==STONE && id<112u {
            let edge=colonization(uv,p,id,eco);
            let collar=smoothstep(-.050,-.010,edge)*(1-smoothstep(.0,.035,edge));
            a.albedo*=1-.49*collar;moss=smoothstep(.0,.060,edge);
        }
    }
    if moss>.001 {
        var tuft_chart=p.xz;
        if abs(n.y)<.72 {tuft_chart=select(p.zy,p.xy,abs(n.z)>abs(n.x));}
        var topcoat=moss_analytical_maps_filtered(vec3f(0),n,tuft_chart,eco.hydro.y,foot);
        topcoat.albedo=porous_velvet(topcoat.albedo,.19*eco.hydro.y,.022,.30,n,view,OPENING);
        let tuft_shade=.64+.63*smoothstep(.24,.77,coarse);
        a.albedo=mix(a.albedo,topcoat.albedo*tuft_shade,moss);a.tangent_normal=normalize(mix(a.tangent_normal,topcoat.tangent_normal,moss));
        a.cavity_ao=mix(1.0,topcoat.cavity_ao,moss);a.roughness=mix(a.roughness,topcoat.roughness,moss);
        a.thickness=mix(a.thickness,topcoat.thickness,moss);
    }
    return a;
}
fn mapped_normal(a:BotanicalMaps,raw:vec3f,across:vec3f,view:vec3f)->vec3f {
    let tx=across-raw*dot(across,raw);
    let tangent=select(leaf_basis(raw)[0],safeunit(tx),dot(tx,tx)>.0000001);
    let v=a.tangent_normal;
    let n=safeunit(v.z*raw+v.x*tangent+v.y*cross(raw,tangent));
    return select(-n,n,dot(n,view)>=0);
}
fn tissue(s:BotanicalMaps)->vec3f {return s.albedo*mix(.30,1.0,s.cavity_ao);}
fn env_radiance(p:vec3f,w:vec3f)->vec3f {
    let sky=canopy_sky(w,ZENITH);
    // Distant unresolved needle fans; geometry supplies near and middle ranks.
    let dome=w.xz/max(0.095,0.48+w.y);
    let leaves=fb(dome*8.3+vec2f(1.17,-2.4))+0.19*(fb(dome*85)-0.5);
    let opening=smoothstep(.435,.526,leaves+0.12*w.y);
    return mix(vec3f(0.095,0.132,0.035)*(0.6+leaves),sky*1.7,opening)*mix(0.32,1.0,smoothstep(-0.18,0.04,w.y));
}
fn mist_color(p:vec3f,rd:vec3f,d:f32,c:vec3f)->vec3f {
    let tau=max(0.0,d-3.4)*.024; let gap=canopy_gap(0.65,2.0+1.7*noise(p.xz*0.18),0.65);
    let scatter=canopy_mist(rd,OPENING,0.15+0.85*gap,tau,ZENITH*0.78);
    return c*exp(-tau)+scatter+vec3f(0.21,0.21,0.205)*(1-exp(-tau))*gap;
}


fn incoming_sky(p:vec3f,d:vec3f)->vec3f {
    if d.y<0 {return vec3f(.018,.022,.013);}
    let gap=canopy_gap(d.y,sky_lai(p,d),.74);
    let projected=p.xz+d.xz*max(0.0,6.8-p.y)/max(.15,d.y);
    let window=creek_window(projected);
    // Where the creek opens directly to the sky, the distant tree line no
    // longer lies above the receiver. The resolved branches still occlude it.
    let sky=mix(env_radiance(p,d),canopy_sky(d,ZENITH)*1.45,.54*(1-smoothstep(.40,1.12,window)));
    // Directional radiance, before the receiver cosine. The low-frequency
    // canopy term integrates first and subsequent orders of leaf scatter.
    return canopy_light_field(d,d,sky,gap,vec3f(.12,.27,.083),PI);
}
