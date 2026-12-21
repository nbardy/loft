{{CORE}}
{{LEATHER}}
{{FIBRES}}
@group(1) @binding(0) var<storage,read> ContinuumBank:array<ContinuumRow>;
@group(1) @binding(1) var<storage,read> FibreBank:array<ContinuumRow>;
fn continuum_load(i:u32)->ContinuumRow {
    let start=continuum_level_offset(2u,0u);
    if i<start {return ContinuumBank[i];}
    return FibreBank[i-start];
}

const pi=3.14159265359;
struct Swatch { point:vec3f, ng:vec3f, kind:u32, cover:FibreSurface, leather:LeatherSurface }
@vertex fn screen(@builtin(vertex_index) i:u32)->@builtin(position) vec4f {
    return vec4f(array(vec2f(-1,-1),vec2f(3,-1),vec2f(-1,3))[i],0,1);
}

// The backplane catches contact shadows. A ray leaving the top of the
// display can go straight to the studio. Bias the origin along geometry,
// never along a perturbed hair or follicle normal.
fn intercept(o:vec3f,d:vec3f)->vec2f {
    var t=0.;
    for(var j=0;j<112;j++){
        let p=o+d*t;
        if p.z>.063 || t>.63 {break;}
        let hit={{FIELD}}(p);
        if hit.x<.000012 {return vec2f(t,hit.y);}
        t+=hit.x;
    }
    return vec2f(t,-1.);
}
fn face_normal(p:vec3f)->vec3f {
    let e=vec2f(.000033,0.);
    return normalize(vec3f({{FIELD}}(p+e.xyy).x-{{FIELD}}(p-e.xyy).x,
                           {{FIELD}}(p+e.yxy).x-{{FIELD}}(p-e.yxy).x,
                           {{FIELD}}(p+e.yyx).x-{{FIELD}}(p-e.yyx).x));
}
fn plumage(p:vec3f,n:vec3f,fp:MaterialFootprint,second:bool)->FibreSurface {
    let c={{CHART}}(p,second);
    let t=saturate(c.y/c.w);
    let g={{BARB}}(c.x,t,c.z);
    let angle=select(.28,.72,second);
    let along=vec3f(sin(angle),cos(angle),0.);
    let across=vec3f(along.y,-along.x,0.);
    let axis=across+g.y*along;
    let uv=vec2f(.68*(c.y-g.x),1.42*abs(c.x));
    let w=.53*fp.width_m;
    let width=g.z;
    let quill=(1.-smoothstep(width-w,width+w,abs(c.x)))*min(1.,width/w);
    let pigment=select(vec3f(.034,.192,.183),vec3f(.476,.133,.038),second);
    let scale=(c.y-.62*g.x)/c.w;
    let a=max(.006,w/c.w);
    let stripe=1.-smoothstep(.061-a,.061+a,abs(scale-.593));
    let spot=1.-smoothstep(.024-a,.024+a,abs(scale-.438));
    let plum=mix(pigment,vec3f(.026,.014,.012),max(stripe,spot)*.88);
    let margin=smoothstep(.764-a,.764+a,scale);
    let dye=mix(plum,vec3f(.687,.493,.283),margin)*(.57+.48*t);
    return continuum_feather_surface(uv,axis,along,n,fp,dye,vec3f(.756,.545,.329),quill,{{LAY}}(),2u);
}
fn surface(p:vec3f,v:vec3f,kind:u32,width:f32)->Swatch {
    let n=face_normal(p);
    let fp=continuum_fp_from_cone(width,n,v);
    var leather:LeatherSurface;
    var s:FibreSurface;
    switch kind {
        case 0u: {
            s=FibreSurface(vec3f(.059,.057,.053),n,vec3f(0,1,0),.86,0.);
        }
        case 1u: {
            let arc=.066*atan2(p.x+.164,p.z+.048);
            let lean=.012*sin(8.2*p.y)+.002*sin(47.*p.y+32.*arc);
            let uv=vec2f(arc+lean,-p.y);
            let tip=.56+.46*fibre_guide(uv*vec2f(64.,22.),171u).x
                +.33*fibre_guide(uv*vec2f(102.,46.),28u).x;
            s=continuum_fur_surface(uv,vec3f(.136,-1.,.093),n,fp,vec3f(.069,.027,.011),
                                     vec3f(.581,.307,.118),tip,{{LAY}}(),2u);
        }
        case 2u,4u: {s=plumage(p,n,fp,kind==4u);}
        default: {
            let q={{BAND}}(p);
            let x=abs(q.x);
            let seam=abs(x-.036);
            let hole={{HOLES}}(q);
            let near=1.-smoothstep(.003,.016,hole);
            let wax=max(smoothstep(.037,.044,x),.681*near);
            let slot=1.-smoothstep(.00048,.0012+width,seam);
            let wear=vec4f(.13+.43*near+.165*cos(29.*q.y),wax,slot,near);
            let info={{HIDE}}();
            leather=continuum_leather_surface(p,n,fp,{{CONTROLS}}(),1u,wear,bitcast<f32>(info.gain_bits),bitcast<f32>(info.pitch0_bits));
            let stitch={{SEAM}}(vec2f(q.y,x-.036),.0075,width);
            leather.albedo=mix(leather.albedo*(1.-.76*stitch.y),vec3f(.6,.334,.177)*stitch.z,.95*stitch.x);
            s=FibreSurface(leather.albedo,leather.normal,leather.tangent,leather.roughness,0.);
        }
    }
    return Swatch(p,n,kind,s,leather);
}
fn bounce(s:Swatch,v:vec3f,l:vec3f)->vec3f {
    switch s.kind {
        case 0u: {return s.cover.albedo*saturate(dot(s.ng,l))/pi;}
        case 3u: {
            let local=transpose(continuum_surface_frame(s.leather.normal));
            return continuum_leather_brdf(s.leather,local*v,local*l)*saturate(dot(l,s.leather.normal));
        }
        default: {return continuum_fibre_bsdf(s.cover,v,l);}
    }
}
fn key(s:Swatch,v:vec3f,l:vec3f)->vec3f {
    let origin=s.point+select(-1.,1.,dot(s.ng,l)>0.)*.00012*s.ng;
    if intercept(origin,l).y>=0. {return vec3f(0.);}
    return vec3f(7.81,6.96,5.93)*bounce(s,v,l);
}
fn studio(s:Swatch,v:vec3f,jitter:vec2f,xi:vec2f,width:f32)->vec3f {
    let az={{LIGHT}}();
    let emitter=normalize(vec3f(-.72+1.42*az,.43,1.-.52*abs(az)));
    let l=normalize(emitter+continuum_surface_frame(emitter)*vec3f((jitter-.5)*vec2f(.38,.54),0.));
    let lit=key(s,v,l);
    // One secondary direction sampled with density cos(theta)/pi. A
    // grazing ray sees a wider footprint at the next surface.
    let a=2.*pi*xi.x;
    let hemi=vec3f(sqrt(xi.y)*vec2f(cos(a),sin(a)),sqrt(1.-xi.y));
    let d=continuum_surface_frame(s.ng)*hemi;
    let start=s.point+.00012*s.ng;
    let hit=intercept(start,d);
    var indirect=vec3f(.314,.371,.462)*(.7+.42*d.y);
    if hit.y>=0. {
        let cone=continuum_advance_cone(width,hit.x,0.,s.cover.roughness);
        let other=surface(start+hit.x*d,-d,u32(hit.y),cone);
        indirect=key(other,-d,l);
    }
    // The indirect sample transports pigment. The specular reflection
    // of the broad studio source is already sampled explicitly in key.
    return lit+indirect*s.cover.albedo*.93;
}

@fragment fn photograph(@builtin(position) px:vec4f)->@location(0) vec4f {
    let cfg={{CAMERA}}();
    let res=vec2f(frame.size.xy);
    let pitch=cfg.y/res.x;
    let count=u32(cfg.w);
    let seed=continuum_hash(u32(px.x)+u32(px.y)*u32(res.x));
    let shift=vec2f(vec2u(seed&65535u,seed>>16u))/65536.;
    var sum=vec3f(0.);
    for(var i=0u;i<count;i++){
        let xi=fract(shift+f32(i)*vec2f(.754877666,.569840291));
        let uv=fract((shift.yx+.217)+f32(i)*vec2f(.414213562,.324717957));
        let xy=(px.xy+uv-.5-.5*res)*vec2f(pitch,-pitch);
        let origin=vec3f(xy.x+cfg.x,xy.y,.061);
        let v=vec3f(0,0,1);
        let ray=intercept(origin,-v);
        if ray.y<0. {continue;}
        let s=surface(origin-ray.x*v,v,u32(ray.y),pitch);
        switch u32(cfg.z) {
            case 1u: {sum+=s.cover.albedo;}
            case 2u: {sum+=.5+.5*s.cover.normal;}
            case 3u: {sum+=vec3f(s.cover.roughness);}
            default: {sum+=studio(s,v,uv,xi,pitch);}
        }
    }
    let hdr=sum/cfg.w;
    if any((bitcast<vec3u>(hdr)&vec3u(0x7f800000u))==vec3u(0x7f800000u)) {return vec4f(1,0,1,1);}
    if cfg.z==0. {
        let c=.69*hdr;
        return vec4f(saturate(c*(2.51*c+.03)/(c*(2.43*c+.59)+.14)),1.);
    }
    if cfg.z>=2. {
        return vec4f(select(hdr/12.92,pow(max((hdr+.055)/1.055,vec3f(0)),vec3f(2.4)),hdr>vec3f(.04045)),1.);
    }
    return vec4f(hdr,1.);
}
