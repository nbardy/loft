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
        let env=pow(max(0.0001,sin(PI*t)),0.72)*(1.15-0.30*t);
        let w=ax/max(0.035,env);
        let phase=t*16-0.93*w-0.11*w*w+select(0.04,0.48,x>0);
        let seg=abs(fract(phase)-0.5)*2;
        let blade=0.64*pow(max(0.0001,sin(PI*clamp(w*0.86+0.11,0.0,1.0))),0.64);
        let serrate=0.030*sin(w*78+phase*8);
        let margin=min(1-w,blade*(1-0.37*w)-seg+serrate);
        return max((0.025+0.020*(1-t)-ax)*8,select(-1.0,margin,t>0.10));
    }
    if m==BEARD {
        var best=-1.0;
        for(var i=0;i<7;i++){
            let k=f32(i); let end=0.36+0.61*fract(sin(k*13.1+id*0.12)*4517.1);
            let s=t/end; let track=(k/3.0-1)*0.63*(0.24+0.75*t)+0.075*sin(7*t+k+id);
            let fringes=0.45+0.55*abs(sin(t*91+k*5));
            best=max(best,min(1-s,(0.044+0.082*fringes)*(1-0.77*s)-abs(x-track)));
        }
        return best;
    }
    return 1.0;
}
fn thin(m:u32)->bool { return m==FERN || m==SPRAY || m==BEARD; }
fn surface_normal(m:u32,p:vec3f,n:vec3f,uv:vec2f,id:f32)->vec3f {
    var d=vec3f(0); let q=p.xz+vec2f(p.y*0.39,p.y*0.73);
    if m==BARK || m==CEDAR {
        let a=uv.x*TURN; let v=uv.x*91+0.65*sin(uv.y*26+id)+2*noise(vec2f(uv.x*18,uv.y*9));
        d=vec3f(-sin(a),0,cos(a))*(0.24*sin(v*TURN)+0.10*sin(v*16+uv.y*6));
    } else if m==WATER {
        let v=p.z*8+1.8*sin(p.x*6.2+p.z*0.9)+2.3*noise(p.xz*2);
        d=vec3f(0.065*sin(v+0.71*p.x),0,0.12*sin(v*2.4)+0.046*sin(4*v));
    } else if thin(m) {
        d=vec3f(uv.x-0.5,0.11*sin(uv.y*83.0),0.12*sin(uv.y*49+id))*0.38;
    } else {
        d=0.26*(vec3f(noise(q*34),noise(q*36+2),noise(q*32-2))-0.5);
    }
    return safeunit(n+d);
}
// Millimetre-scale moss rosettes. Jittered centres leave peat between
// the tapered phyllids; their common orientation follows the cushion surface.
fn moss_shoot(p:vec3f,n:vec3f)->vec2f {
    let a=abs(n);
    var plane=p.xz;
    if a.x>max(a.y,a.z) {plane=p.zy;} else if a.z>a.y {plane=p.xy;}
    let cell=mat2x2f(0.86,0.51,-0.51,0.86)*plane*94.0;
    let ij=vec2i(floor(cell)); let j=nh(ij); let k=nh(ij+vec2i(23,-87));
    let q=fract(cell)-vec2f(0.5)-0.28*(vec2f(j,k)-0.5);
    let r=length(q);
    let angle=atan2(q.y,q.x)+TURN*j+1.8*r;
    let radial=0.5+0.5*cos(6*angle);
    let blades=smoothstep(0.17,0.84,radial)*(1-smoothstep(0.22,0.49,r));
    let tip=blades*smoothstep(0.10,0.24,r)+0.72*exp(-67*r*r);
    return vec2f(blades,tip);
}
fn grain_band(p:vec3f,width:f32)->f32 {
    if width>=0.95 {return 0.5;}
    return mix(grain3(p),0.5,smoothstep(0.4,0.95,width));
}
fn base_filtered(m:u32,p:vec3f,n:vec3f,uv:vec2f,id:f32,eco:EcoCell,footprint:f32)->vec3f {
    if m==WATER {return vec3f(0.040,0.050,0.032);}
    let q=p.xz+vec2f(0.37,0.79)*p.y; let f=0.66*grain3(p*4.1+id*0.17)+0.34*grain3(p*10.9+id);
    let speck=grain_band(p*177+id,177*footprint);
    if m==MOSS || m==SOIL || m==TURF {
        let small=grain_band(p*46.0,46*footprint)+0.23*(grain_band(p*98,98*footprint)-0.5); let tuft=smoothstep(0.27,0.74,small+0.4*(speck-0.5));
        let tips=mix(vec3f(0.052,0.063,0.009),vec3f(0.25,0.292,0.025),smoothstep(0.26,0.69,f+0.22*(small-0.5)));
        // Once a pixel covers a rosette, use the mean blade and tip coverage.
        var fibre=vec2f(0.22,0.21);
        if footprint*94<1.3 {fibre=mix(moss_shoot(p,n),fibre,smoothstep(0.55,1.3,footprint*94));}
        let leaflets=mix(vec3f(0.73,0.70,0.64),vec3f(1.39,1.28,0.93),fibre.x)+fibre.y*vec3f(0.25,0.23,0.05);
        let litter=mix(vec3f(0.034,0.018,0.009),vec3f(0.15,0.092,0.032),f);
        let cover=select(saturate((eco.hydro.w-0.28)*1.45+1.35*(f-0.5)),0.98,m!=SOIL);
        return mix(litter,tips*leaflets*(0.53+0.47*tuft+0.29*speck),cover);
    }
    if m==STONE || m==CARVED {
        let fracture=smoothstep(0.015,0.065,abs(fb(q*3.6)-0.52));
        let dry=mix(vec3f(0.047,0.048,0.042),vec3f(0.22,0.215,0.186),f)*(0.55+0.45*fracture)*(0.65+0.64*speck);
        let w=strata_stack(1-saturate(n.y),1-fracture,0.2,eco.hydro.y,1-smoothstep(0.06,0.27,p.y),0.92);
        let patina=mix(dry,vec3f(0.11,0.14,0.025)*(0.55+f),smoothstep(0.31,0.75,w.z*f*1.8));
        return wet_porosity(patina,0.65,eco.hydro.y)*mix(0.36,0.86,smoothstep(0.08,0.38,p.y));
    }
    if m==BARK || m==CEDAR {
        let grain=fb(vec2f(uv.x*92+0.6*sin(uv.y*19),p.y*2.8)+id);
        let fissure=smoothstep(0.24,0.64,grain);
        let flake=grain3(vec3f(uv.x*241,p.y*17.3,id+0.25));
        let cross_break=smoothstep(0.035,0.19,abs(noise(vec2f(uv.x*15.1,p.y*18.5))-0.47));
        let wood=mix(vec3f(0.003,0.002,0.001),select(vec3f(0.10,0.075,0.049),vec3f(0.21,0.085,0.032),m==CEDAR),fissure);
        let lichen=smoothstep(0.56,0.74,f+0.17*(grain-0.5))*smoothstep(-0.25,0.65,n.y+0.25);
        return mix(wood,vec3f(0.19,0.22,0.042)*(0.55+speck),lichen)*(0.54+0.40*grain+0.24*flake)*(0.83+0.17*cross_break);
    }
    if thin(m) {
        let tip=0.30*uv.y+0.35*f+0.35*fract(id*0.618034);
        let vein=abs(fract(uv.y*17.0-abs(uv.x-0.5)*1.9)-0.5);
        let body=mix(vec3f(0.045,0.102,0.010),vec3f(0.32,0.40,0.027),tip)
            *(0.66+0.25*smoothstep(0.015,0.08,vein)+0.28*speck);
        return select(body,vec3f(0.33,0.36,0.044)*(0.48+0.84*f),m==BEARD);
    }
    if m==FIRE {
        let core=(1-smoothstep(0.10,0.82,uv.y))*(0.74+0.26*cos(TURN*uv.x));
        return mix(vec3f(1.27,0.18,0.016),vec3f(4.20,1.37,0.18),core);
    }
    return vec3f(0.040,0.050,0.032);
}
fn base_color(m:u32,p:vec3f,n:vec3f,uv:vec2f,id:f32,eco:EcoCell)->vec3f {
    return base_filtered(m,p,n,uv,id,eco,0.0);
}
fn slab_at(m:u32,rho:vec3f,n:vec3f,v:vec3f,uv:vec2f,front:bool)->SlabSurface {
    var mat=broadleaf_material();
    mat.albedo_top=rho; mat.albedo_bottom=rho*0.76; mat.trans_tint=vec3f(0.62,0.78,0.074);
    mat.translucency=0.76; mat.coat_weight_top=0.065; mat.roughness_top=0.58;
    let mm=0.077+0.075*(1-uv.y)+0.26*exp(-abs(uv.x-0.5)*86);
    let raw=select(-n,n,front); let proxy=safeunit(raw+vec3f(0,0.32,0));
    return thin_slab(mat,raw,vec3f(0),vec3f(0),proxy,front,vec3f(0,0,mm),0,v,vec3f(4.2,1.35,6.8));
}
fn env_radiance(p:vec3f,w:vec3f)->vec3f {
    let sky=canopy_sky(w,ZENITH);
    // Distant unresolved needle fans; geometry supplies near and middle ranks.
    let dome=w.xz/max(0.095,0.48+w.y);
    let leaves=fb(dome*8.3+vec2f(1.17,-2.4))+0.19*(fb(dome*85)-0.5);
    let opening=smoothstep(0.49,0.59,leaves+0.12*w.y);
    return mix(vec3f(0.095,0.132,0.035)*(0.6+leaves),sky*1.7,opening)*mix(0.32,1.0,smoothstep(-0.18,0.04,w.y));
}
fn mist_color(p:vec3f,rd:vec3f,d:f32,c:vec3f)->vec3f {
    let tau=max(0.0,d-3.4)*0.033; let gap=canopy_gap(0.65,2.0+1.7*noise(p.xz*0.18),0.65);
    let scatter=canopy_mist(rd,OPENING,0.15+0.85*gap,tau,ZENITH*0.78);
    return c*exp(-tau)+scatter+vec3f(0.21,0.21,0.205)*(1-exp(-tau))*gap;
}

fn whitewater(p:vec3f)->f32 {
    let bend=creek(p.z); let x=p.x-bend;
    let shelf=noise(vec2f(p.z*1.6,2.1));
    let eddy=fb(vec2f(x*9+p.z*0.8,p.z*1.4));
    let ribbons=1-smoothstep(0.025,0.20,abs(eddy-0.48+0.13*sin(x*6+p.z*2)));
    return ribbons*smoothstep(0.49,0.82,shelf+0.12*sin(x*7+p.z*5))*exp(-0.80*x*x);
}
