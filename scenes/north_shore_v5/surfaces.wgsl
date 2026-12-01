{{CANOPY}}
{{WATER}}
{{SITE}}
{{GEOMETRY}}
{{TYPES}}
{{LAYERS}}
{{VOLUME}}
{{SURFACE}}
{{DFG}}
{{OPENPBR}}
{{FLAME}}
@group(1) @binding(0) var<storage,read> Patches:array<Patch>;
@group(1) @binding(1) var<storage,read> Nodes:array<Node>;
@group(1) @binding(2) var<storage,read> Leaves:array<Patch>;
@group(1) @binding(3) var AtlasAlbedoAO:texture_2d<f32>;
@group(1) @binding(4) var AtlasNormalRT:texture_2d<f32>;
@group(3) @binding(4) var CreekSurface:texture_2d<f32>;
fn water_optics(p:vec3f)->vec3f {
    let q=vec2i(clamp(bed_chart(p.xz),vec2f(0),vec2f(.999999))*vec2f(512,1024));
    return textureLoad(CreekSurface,q,0).xyz;
}
{{RAYS}}
fn sky(d:vec3f)->vec3f {
    let gaps=smoothstep(.36,.62,fb(d.xz*13./max(.21,.54+d.y)+vec2f(0,3))+.16*d.y);
    let horizon=smoothstep(-.11,.19,d.y);let clear=vec3f(.70,.81,.96);
    let sunbreak=smoothstep(.64,.97,dot(d,normalize(vec3f(-.35,.82,-.51))));
    // A cloud-bright break along the creek lights the glass along the reflected direction.
    let opening=smoothstep(.855,1.105,dot(d,normalize(vec3f(-.19,.63,-.75)))+.29*fb(d.xz*7.3));
    return opening*vec3f(3.16,3.48,3.83)+mix(vec3f(.026,.044,.031),clear*(.98+1.72*sunbreak+.56*max(d.y,0.)),horizon*mix(.08+.92*gaps,1.,smoothstep(.2,.76,d.y)));
}
fn sky_at(origin:vec3f,d:vec3f)->vec3f {
    var radiance=sky(d);
    if d.y>.085 {
        // The opening above the creek is also visible to reflected and indirect rays.
        let t=(8.7-origin.y)/d.y;
        if t>0. {
            let q=origin.xz+t*d.xz;
            let radius=length((q-vec2f(-2.8,-5.8))/vec2f(4.3,7.6));
            let gap=1.-smoothstep(.49,1.19,radius+.25*(fb(q*.53)-.5));
            radiance+=gap*vec3f(2.13,2.28,2.44);
        }
    }
    return radiance;
}
fn fog(p:vec3f,c:vec3f,dist:f32)->vec3f {
    return mix(vec3f(.255,.294,.31),c,exp(-.015*max(0.,dist-8.)));
}
struct Map { color:vec3f, slope:vec2f, rough:f32 }
fn atlas(tile:u32,uv:vec2f)->Map {
    let cell=vec2i(fract(uv)*512.)+vec2i(i32(tile%2u)*512,i32(tile/2u)*512);
    let pack=textureLoad(AtlasNormalRT,cell,0);
    return Map(textureLoad(AtlasAlbedoAO,cell,0).rgb,2.*pack.xy-1.,pack.z);
}
struct Mineral { color:vec3f, grad:vec3f, rough:f32 }
fn box_map(tile:u32,p:vec3f,n:vec3f)->Mineral {
    let w=pow(abs(n),vec3f(5.));let a=w/max(.000001,w.x+w.y+w.z);
    let x=atlas(tile,p.zy);let y=atlas(tile,p.xz+vec2f(.36,.78));let z=atlas(tile,p.xy+vec2f(.18,.49));
    let gradient=a.x*vec3f(0,x.slope.y,x.slope.x)+a.y*vec3f(y.slope.x,0,y.slope.y)+a.z*vec3f(z.slope,0);
    return Mineral(a.x*x.color+a.y*y.color+a.z*z.color,gradient,dot(a,vec3f(x.rough,y.rough,z.rough)));
}
{{COLONIES}}
fn shade_material(id:u32,m:u32,p:vec3f,n0:vec3f,uv:vec2f,v:vec3f)->SurfaceClosure {
    let organ=u32(Patches[id].n[0].w)/16u;
    let n=select(-n0,n0,dot(v,n0)>=0.);
    if m==WATER {return surface_closure(n,vec3f(.25,.19,.10),.055,1.,1.,0.,0.);}
    if m==BRONZE {var s=surface_closure(n,vec3f(.044,.028,.012),.37,1.,.61,0.,0.);s.f0=vec3f(.21,.098,.033);return s;}
    if m==TURF {
        // The cushions are short porous mats under the individual 3–5 mm shoots.
        let field=box_map(2u,p*1.61,n0);
        let local=grain3(p*113.);
        let damp=smoothstep(.22,.78,grain3(p*5.4+.62*grain3(p*13.)));
        let pigment=field.color*mix(vec3f(.42,.57,.39),vec3f(1.24,1.16,.69),damp)
            *select(vec3f(.87,1.04,.85),vec3f(1.22,1.09,.70),uv.x>.5)*(.50+.86*local);
        let gn=normalize(n0+1.13*(field.grad-n0*dot(n0,field.grad)));
        return surface_closure(select(-gn,gn,dot(gn,v)>=0.),pigment,.78,.41,.065,.16,.22);
    }
    if m==MOSS {
        let dry=uv.x>.5;let tip=smoothstep(.44,.95,uv.y);
        let col=select(mix(vec3f(.020,.059,.009),vec3f(.193,.301,.067),tip),
            mix(vec3f(.048,.073,.010),vec3f(.343,.327,.085),tip),dry);
        let moisture=grain3(p*6.3+.81*grain3(p*15.));
        let hue=mix(vec3f(.58,.72,.70),vec3f(1.28,1.10,.60),smoothstep(.30,.69,moisture));
        return surface_closure(n,col*hue*(.73+.42*rnd(organ)),.69,.29,.08,.43,.22);
    }
    if id>=MACRO {
        if m==BARK {return surface_closure(n,vec3f(.067,.046,.020),.66,.8,.09,0.,0.);}
        let tone=rnd(organ+31u);var col=mix(vec3f(.023,.067,.014),vec3f(.16,.277,.038),tone);
        var rough=.33;var thick=.30;
        if m==FERN {
            col=mix(vec3f(.020,.079,.014),vec3f(.102,.201,.027),tone);
            col=mix(col,vec3f(.181,.080,.024),max(smoothstep(.84,.98,frond_age(organ)),f32(organ>=750u && organ<756u)));
        }
        if m==FAN {col=(.73+.53*tone)*vec3f(.027,.084,.047);rough=.54;thick=.41;}
        let mid=exp(-45.*abs(uv.x-.5));let vein=pow(.5+.5*cos(96.*(uv.y-.29*abs(uv.x-.5))),10.);
        col=mix(col*(.86+.22*uv.y),vec3f(.141,.179,.042),.45*mid+.12*vein);
        let s=surface_closure(n,col,select(.63,rough,dot(v,n0)>0.),thick,.24,.74,0.);
        return s;
    }
    if m==BARK || m==CEDAR || m==HEART {
        var chart=vec2f(uv.x+ .021*sin(2.4*p.y+f32(organ))+.013*sin(TURN*uv.x*3.+1.7*p.y),p.y*.43);
        if id>=152032u && id<178912u {chart=vec2f(uv.x*.32,uv.y*.91);}
        let f=atlas(0u,chart+vec2f(rnd(organ),rnd(organ+42u)));
        let detail=atlas(0u,chart*vec2f(3.,1.7)+vec2f(.19,.61));
        let fibres=grain3(p*vec3f(47,2.6,47)+vec3f(.46*sin(p.y*3.)));
        let strip=grain3(p*vec3f(18,.92,18)+.8*fibres);
        let groove=1.-smoothstep(.025,.11,abs(strip-.5));
        let moss=(1.-smoothstep(.24,2.3,p.y-terrain(p.xz)))*smoothstep(.38,.67,grain3(p*vec3f(4,1.4,4))+.14*n0.y);
        var col=mix(mix(f.color,detail.color,.27),vec3f(.155,.103,.067)*(.33+fibres),.21)*(.80+.37*fibres)*(1.-.47*groove);
        if m==HEART {col*=vec3f(1.39,.90,.68);}
        col=mix(col,vec3f(.043,.082,.014)*(.68+.65*fibres),moss*.86);
        col=mix(col,vec3f(.242,.181,.134),.18*(1.-moss))*(1.+.16*strip);
        let normal=mapped_normal(normalize(vec3f(.48*f.slope+.20*detail.slope,1)),n0,vec3f(-n0.z,.00001,n0.x),v);
        return surface_closure(normal,col,.68+.12*strip,1.,.11,0.,.06*moss);
    }
    let soil=m==SOIL;let lamp=m==CARVED;let peb=m==STONE && organ>=112u;
    let broad=grain3(p*4.2);let coord=p+vec3f(.024,.033,.029)*broad;
    let stone=box_map(select(1u,3u,soil),coord*select(1.84,.87,soil),n0);
    let runoff=grain3(p*vec3f(27,2.7,27)+.73*broad);
    let rind=grain3(p*17.1);let grain=grain3(p*148.);
    let wet=smoothstep(.21,.78,runoff)*(.7+.3*(1.-max(0.,n0.y)));
    var col=mix(stone.color,select(vec3f(.225,.225,.211),vec3f(.080,.051,.029),soil),select(.48,.14,soil))*(.82+.46*broad)*(1.-.29*wet);
    if lamp {col=mix(col,vec3f(.247,.253,.240)*(.56+.72*broad),.35)*(1.-.18*wet);}
    if !soil && !lamp {col*=mix(vec3f(.56,.63,.66),vec3f(.92),broad);}
    if peb {col*=mix(vec3f(.58,.63,.67),vec3f(1.14,1.04,.87),rnd(organ+88u));}
    let crust=smoothstep(.61,.74,rind+.14*(grain-.5))*select(.61,.82,lamp);
    if !soil {col=mix(col,vec3f(.235,.250,.177)*(.74+.39*grain),crust);}
    var cover=0.;
    if soil {cover=smoothstep(.17,.45,p.y)*smoothstep(.34,.64,broad+.13*n0.y);}
    else if !peb {cover=stone_cover(p,n0,uv,organ,lamp);}
    var grad=stone.grad;var rough=mix(.62,.28,wet);
    if cover>.001 {
        let moss=box_map(2u,coord*1.18,n0);
        let fresh=.69*grain3(p*4.8+.53*broad)+.31*grain3(p*16.);
        let velvet=mix(moss.color,vec3f(.105,.166,.023),.22)*mix(vec3f(.42,.67,.63),vec3f(1.40,1.16,.77),smoothstep(.31,.69,fresh))*(.60+.72*grain);
        col=mix(col,velvet,cover);grad=mix(grad,1.34*moss.grad,cover);rough=mix(rough,.83,cover);
    }
    let bent=normalize(n0+.83*(grad-n0*dot(n0,grad)));
    var s=surface_closure(select(-bent,bent,dot(bent,v)>=0.),col,rough,1.,mix(.20+.21*wet,.045,cover),0.,.17*cover);
    s.f0=vec3f(mix(.042,.0204,wet));return s;
}
fn leaf_eval(s:SurfaceClosure,v:vec3f,l:vec3f)->vec3f {
    if dot(s.n,l)<=0. || dot(s.through,s.through)<.00002 {return surface_eval(s,v,l);}
    let nv=clamp(dot(s.n,v),0.,1.);let nl=clamp(dot(s.n,l),0.,1.);
    let basis=leaf_basis(s.n);let wo=transpose(basis)*v;let wi=transpose(basis)*l;
    let alpha=max(vec2f(.001),vec2f(s.rough*s.rough));
    // OpenPBR energy-preserving rough diffuse and dielectric GGX share the sheet's front budget.
    return nl*((1.-s.coat)*eval_eon_diffuse(wo,wi,s.body,.31)+s.coat*eval_multiscatter_ggx(wo,wi,alpha,s.f0,vec3f(1)));
}
fn direct_approx(id:u32,p:vec3f,s:SurfaceClosure,v:vec3f)->vec3f {
    let hemi=.48+.52*s.n.y;let upper=vec3f(.63,.73,.79)*hemi+vec3f(.14,.18,.11);
    let back=vec3f(.18,.21,.12)+vec3f(.69,.80,.83)*(1.-hemi);
    return surface_sky(s,v,upper,back,upper)*(.69+.31*open_sky(p))+
        leaf_eval(s,v,normalize(vec3f(-.69,.73,.19)))*vec3f(2.65,2.32,1.73)*(.44+.56*open_sky(p));
}
fn lantern_nee(p:vec3f,s:SurfaceClosure,v:vec3f,xi:vec2f)->vec3f {
    let delta=firelight()-p;let rr=dot(delta,delta);if rr>4. {return vec3f(0);}
    let d=normalize(delta);let side=normalize(cross(d,select(UP,vec3f(1,0,0),abs(d.y)>.95)));
    let r=.033*sqrt(xi.x);let ray=delta+r*(side*cos(TURN*xi.y)+cross(d,side)*sin(TURN*xi.y));
    let l=normalize(ray);let value=leaf_eval(s,v,l);if dot(value,value)<1.e-9 {return vec3f(0);}
    if scene_hit(p+l*.0009,l,max(.001,length(ray)-.014),true).id!=EMPTY {return vec3f(0);}
    return value*vec3f(.208,.080,.015)/max(.008,rr);
}
