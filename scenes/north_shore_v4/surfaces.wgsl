{{CANOPY}}
{{WATER}}
{{SITE}}
{{GEOMETRY}}
{{TYPES}}
{{BOTANY}}
{{LAYERS}}
{{VOLUME}}
{{SURFACE}}
@group(1) @binding(0) var<storage,read> Patches:array<Patch>;
@group(1) @binding(1) var<storage,read> Nodes:array<Node>;
@group(1) @binding(2) var<storage,read> Prototypes:array<ProtoVertex>;
@group(1) @binding(3) var AtlasAlbedoAO:texture_2d<f32>;
@group(1) @binding(4) var AtlasNormalRT:texture_2d<f32>;
{{CUTOUT}}
fn covered(tag:f32,uv:vec2f)->bool {
    let m=mat_id(tag);let id=u32(tag)/16u;
    if m==SPRAY && id>=4096u || m==FERN && id>=1000u {return true;}
    return leaf_mask(m,uv,f32(id))>=0.;
}
{{RAYS}}
fn sky(d:vec3f)->vec3f {
    // Below the remote crown line trees subtend the entire hemisphere.
    let zenith=mix(vec3f(.62,.69,.75),vec3f(1.68,1.79,1.88),max(0.,d.y));
    let opening=smoothstep(.55,.97,dot(d,normalize(vec3f(-.53,.82,.38))));
    let horizon=smoothstep(-.12,.18,d.y);
    let canopy=fb(d.xz*15./max(.19,.51+d.y)+vec2f(0,3));
    let gaps=smoothstep(.37,.62,canopy+.18*d.y);
    return mix(vec3f(.047,.068,.040)*(.64+canopy),zenith*(.76+1.29*opening),horizon*mix(.09+.91*gaps,1.,smoothstep(.16,.76,d.y)));
}
fn fog(p:vec3f,c:vec3f,dist:f32)->vec3f {
    let tau=.019*max(0.,dist-5.5);return mix(vec3f(.235,.266,.255),c,exp(-tau));
}
struct Map { color:vec4f, pack:vec4f }
fn atlas(tile:u32,uv:vec2f)->Map {
    let side=i32(textureDimensions(AtlasAlbedoAO).x)/2;
    let offset=vec2i(i32(tile%2u),i32(tile/2u))*side;
    let coord=fract(uv)*f32(side)-.5;let base=vec2i(floor(coord));let w=fract(coord);
    var s=Map(vec4f(0),vec4f(0));
    for(var y=0;y<2;y++){for(var x=0;x<2;x++){
        let p=offset+((base+vec2i(x,y)+side)%side);
        let weight=select(1.-w.x,w.x,x==1)*select(1.-w.y,w.y,y==1);
        s.color+=textureLoad(AtlasAlbedoAO,p,0)*weight;s.pack+=textureLoad(AtlasNormalRT,p,0)*weight;
    }}
    return s;
}
fn mineral_map(tile:u32,p:vec3f,n:vec3f)->Map {
    let w=pow(abs(n),vec3f(4.));let weights=w/max(.00001,w.x+w.y+w.z);
    let x=atlas(tile,p.zy);let y=atlas(tile,p.xz+vec2f(.31,.28));let z=atlas(tile,p.xy+vec2f(.63,.17));
    return Map(weights.x*x.color+weights.y*y.color+weights.z*z.color,
               weights.x*x.pack+weights.y*y.pack+weights.z*z.pack);
}
fn stone_cover(p:vec3f,n:vec3f,lantern:bool)->f32 {
    let f=grain3(p*3.0)*.64+grain3(p*9.4)*.26+grain3(p*35.)*.1;
    if lantern {return .88*smoothstep(.66,.83,.37*max(0.,n.y)+f*.81);}
    return smoothstep(.26,.46,n.y*.67+1.34*(f-.48)+.13)*smoothstep(.055,.21,p.y);
}
fn shade_material(id:u32,p:vec3f,n0:vec3f,uv:vec2f,v:vec3f)->SurfaceClosure {
    let mesh=Patches[id];let tag=u32(mesh.n[0].w);let m=tag%16u;let organ=tag/16u;
    let n=select(-n0,n0,dot(v,n0)>=0.);let top=n.y>=0.;
    if id>=MACRO {
        let tint=rnd(organ/128u);var base=mix(vec3f(.10,.135,.020),vec3f(.226,.284,.050),tint);
        if uv.x==1. {base=mix(vec3f(.103,.067,.014),vec3f(.23,.167,.036),uv.y);}
        if uv.x>=2. {base=vec3f(.062,.044,.018);}
        return surface_closure(n,base*(.78+.52*uv.y),.76,.56,.05,.24,.11);
    }
    if m==WATER {return surface_closure(n,vec3f(.22,.17,.095),.055,1.,1.,0.,0.);}
    if m==FIRE {return surface_closure(n,vec3f(1.,.56,.14),.8,1.,0.,0.,0.);}
    if m==BRONZE {var s=surface_closure(n,vec3f(.12,.062,.022),.31,1.,.72,0.,0.);s.f0=vec3f(.50,.23,.071);return s;}
    let fleck=grain3(p*5.1);
    if m==FAN || m==SPRAY || m==FERN || m==BEARD {
        var col=mix(vec3f(.030,.070,.014),vec3f(.125,.228,.034),rnd(organ+71u));
        var rough=.29;var thickness=.27;
        if m==FAN {col=vec3f(.029,.088,.055)*(.68+.49*rnd(organ));rough=.55;}
        if m==FERN {
            let aged=frond_age(select(organ,(organ-1000u)/36u,organ>=1000u));
            // Sample the centre of a pinna from the baked sword-fern chart,
            // with the raised central vein and two glossy sloping laminae.
            let axis=normalize(vec2f(.81,-.82));let side=vec2f(-axis.y,axis.x);
            let s=.5;let t=.086+.943*s;let curve=.075*sin(PI*t/1.105)-.027*sin(6.283185*t/1.105);
            let chart=vec2f(.092,.895)+axis*(t+.066*uv.y+.021*(uv.x-.5))+side*(curve+.14*uv.y);
            let f=atlas(3u,chart);let rib=exp(-58.*abs(uv.x-.5));let dry=smoothstep(.81,.99,aged);
            col=mix(col*.78,f.color.rgb,.25*smoothstep(.025,.11,f.color.g));
            col=mix(col,vec3f(.143,.064,.024)*(.78+.35*rnd(organ)),dry);
            col*=mix(.92,1.08,uv.y);col=mix(col,vec3f(.078,.078,.021),.43*rib);
            if organ<60u {col=mix(vec3f(.073,.090,.016),vec3f(.118,.049,.014),aged);}
            rough=mix(.30,.63,dry)+.14*f.pack.z;thickness=mix(.31,f.pack.w,.21);
        }
        if m==SPRAY {
            let rib=exp(-82.*abs(uv.x-.5));let vein=.5+.5*cos(92.*(uv.y-.34*abs(uv.x-.5)));
            let youth=rnd(organ+112u);
            col*=vec3f(1.09,1.05,.86)*(.82+.19*uv.y+.22*rib+.065*pow(vein,7.));
            col=mix(col,vec3f(.17,.257,.048),.34*youth*youth);
        }
        if m==BEARD {col=vec3f(.065,.091,.025);rough=.85;}
        return surface_closure(n,col,select(.68,rough,dot(v,n0)>0.),thickness,.22,1.,0.);
    }
    if m==BARK || m==CEDAR || m==HEART {
        if organ>=4096u {return surface_closure(n,vec3f(.068,.035,.017),.66,1.,.11,0.,0.);}
        let chart=vec2f(uv.x*2.8+.023*sin(p.y*3.+f32(organ)),p.y*.60)+vec2f(rnd(organ),rnd(organ+41u));
        let branch=id>=25104u && id<33168u;
        let grain_uv=select(chart,vec2f(uv.x*.75,2.45*uv.y)+vec2f(.17,.31)*f32(organ),branch);
        let a=atlas(0u,grain_uv);
        let fibers=atlas(0u,grain_uv*vec2f(2.83,1.62)+vec2f(.37,.16));
        let grain=mix(a.color.rgb,fibers.color.rgb,.33)*(.71+.29*a.color.a)*vec3f(.85,.90,.93);
        let foot=exp(-max(0.,p.y-terrain(p.xz))*.96);
        let moss=foot*smoothstep(.37,.68,grain3(p*vec3f(5,1.1,5))+.14*n0.y);
        let col=mix(grain,vec3f(.045,.080,.016)*(.72+.5*fleck),moss*.92);
        let detail=(a.pack.xy*2.-1.)*.43;
        let tx=normalize(vec3f(-n0.z,.00001,n0.x));
        let normal=mapped_normal(normalize(vec3f(detail,1)),n0,tx,v);
        return surface_closure(normal,col,a.pack.z,1.,.095,0.,.08*moss);
    }
    let coord=p+vec3f(.071,.058,.057)*fleck;
    let stone=mineral_map(1u,coord*1.91+vec3f(rnd(organ+81u)),n0);
    var col=stone.color.rgb*(.67+.33*stone.color.a);
    var cover=stone_cover(p,n0,m==CARVED);var rough=stone.pack.z;var detail=stone.pack.xy*2.-1.;
    if m==STONE {col=col*.60+vec3f(.040,.044,.042);}
    if m==CARVED {col=col*.54+vec3f(.118,.125,.124);rough=clamp(rough+.31,.48,.83);}
    if m==STONE && organ>=112u {cover=0.;col*=mix(vec3f(.53,.57,.57),vec3f(1.16,.87,.60),rnd(organ+71u));}
    if m==SOIL {
        let above=smoothstep(.08,.32,p.y);
        col=mix(vec3f(.064,.042,.024),vec3f(.091,.058,.030),fleck)*(.54+.59*stone.color.g*3.);
        cover=above*smoothstep(.36,.69,grain3(p*1.83)+.20*(fleck-.35));
    }
    if cover>.001 {
        let moss=mineral_map(2u,coord*2.54+vec3f(.18,.07,.27)*fleck,n0);
        let velvet=moss.color.rgb*vec3f(.77,.79,.58)*(.74+.39*fleck);
        col=mix(col,velvet,cover);detail=mix(detail,(moss.pack.xy*2.-1.)*.59,cover);rough=mix(rough,moss.pack.z,cover);
    }
    let axis=vec3f(.98,.035,.24);
    let normal=mapped_normal(normalize(vec3f(detail*.45,1)),n0,axis,v);
    return surface_closure(normal,max(col,vec3f(.001)),rough,1.,mix(.24,.04,cover),0.,.12*cover);
}
fn wick(uv:vec2f)->vec3f {
    return mix(vec3f(30.,13.,2.6),vec3f(11.,2.5,.24),smoothstep(.36,1.,uv.y));
}
fn direct_approx(id:u32,p:vec3f,s:SurfaceClosure,v:vec3f)->vec3f {
    let n=s.n;let hemi=.48+.52*n.y;let openness=.64+.36*open_sky(p);
    let upper=vec3f(.64,.73,.79)*hemi+vec3f(.17,.20,.115);
    let back=vec3f(.18,.22,.13)+vec3f(.73,.85,.83)*(1.-hemi);
    let key=normalize(vec3f(-.69,.73,.19));let nl=dot(n,key);
    let light=surface_sky(s,v,upper*openness,back*openness,vec3f(.69,.78,.80)*hemi);
    return light+surface_eval(s,v,key)*vec3f(2.65,2.32,1.73)*(.51+.49*open_sky(p));
}
fn lantern_nee(p:vec3f,s:SurfaceClosure,v:vec3f,xi:vec2f)->vec3f {
    let center=vec3f(SHRINE.x-.032,shrine_floor()+.774,SHRINE.z+.062);
    let delta=center-p;let rr=dot(delta,delta);if rr>5. {return vec3f(0);}
    let d=normalize(delta);let side=normalize(cross(d,select(UP,vec3f(1,0,0),abs(d.y)>.95)));
    let r=.046*sqrt(xi.x);let phi=TURN*xi.y;
    let ray=delta+r*(side*cos(phi)+cross(d,side)*sin(phi));let distance_m=length(ray);let l=ray/distance_m;
    let bsdf=surface_eval(s,v,l);
    if max(bsdf.r,max(bsdf.g,bsdf.b))<.0001 {return vec3f(0);}
    let occluder=scene_hit(p+l*.001,l,max(.001,distance_m-.080),true);
    if occluder.id!=EMPTY {return vec3f(0);}
    return bsdf*vec3f(.185,.071,.014)/max(.009,rr);
}
