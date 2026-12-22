{{CORE}}
{{LEATHER}}
{{DFG}}
{{PBR}}
@group(1) @binding(2) var DfgLut:texture_2d<f32>;
{{OIL}}
{{FIBRES}}
@group(1) @binding(0) var<storage,read> ContinuumBank:array<ContinuumRow>;
@group(1) @binding(1) var<storage,read> FibreBank:array<ContinuumRow>;
fn continuum_load(i:u32)->ContinuumRow {
    let start=continuum_level_offset(2u,0u);
    if i<start {return ContinuumBank[i];}
    return FibreBank[i-start];
}

const pi=3.14159265359;
struct Swatch { point:vec3f, ng:vec3f, kind:u32, cover:FibreSurface, leather:LeatherFinish, thread:vec3f }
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
    var leather:LeatherFinish;
    var thread=vec3f(0.);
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
            // Outside strain on the 17 mm camber. Contact around a cut is
            // an authored wear proxy, independent of camera and light.
            let curvature=4.913*cos(17.*q.y)/pow(1.+pow(abs(.289*sin(17.*q.y)),2.),1.5);
            let pull=smoothstep(.01,.07,max(0.,.006*curvature));
            let hints=vec4f(.12+.43*near+.53*pull,wax,slot,near);
            let ctl={{CONTROLS}}();
            leather=leather_finish(p,n,fp,1u,hints,{{HISTORY}}(hints,ctl),ctl,{{HIDE}}());
            thread={{SEAM}}(vec2f(q.y,x-.036),.0075,fp.width_m);
            let pigment=mix(leather.body,leather.fibres,leather.weights.z);
            let r=dot(leather.weights,vec3f(leather.rough,.68));
            s=FibreSurface(pigment,leather.normal,continuum_surface_frame(n)[0],r,0.);
        }
    }
    return Swatch(p,n,kind,s,leather,thread);
}
// Return cosine-weighted terms. Put the linen over the cut as separate
// coverage so neither the thread nor a shadow can tint the leather glint.
fn strap_light(s:Swatch,v:vec3f,l:vec3f) -> LeatherLight {
    var dark:LeatherLight;
    if min(dot(s.ng,l),dot(s.ng,v))<=0. {return dark;}
    let local=transpose(continuum_surface_frame(s.leather.normal));
    let lamp=local*l;
    let f=leather_eval(s.leather,local*v,lamp);
    let thread=.95*s.thread.x;
    let weight=(1.-thread)*(1.-.76*s.thread.y)*saturate(lamp.z);
    let linen=thread*vec3f(.6,.334,.177)*s.thread.z*dot(s.ng,l)/pi;
    return LeatherLight(weight*f.body+linen,weight*f.gloss,weight*f.nap);
}
fn bounce(s:Swatch,v:vec3f,l:vec3f)->vec3f {
    switch s.kind {
        case 0u: {return s.cover.albedo*saturate(dot(s.ng,l))/pi;}
        case 3u: {return leather_sum(strap_light(s,v,l));}
        default: {return continuum_fibre_bsdf(s.cover,v,l);}
    }
}
fn key(s:Swatch,v:vec3f,l:vec3f)->vec3f {
    let origin=s.point+select(-1.,1.,dot(s.ng,l)>0.)*.00012*s.ng;
    if intercept(origin,l).y>=0. {return vec3f(0.);}
    return vec3f(7.81,6.96,5.93)*bounce(s,v,l);
}
// One proposal covers the body and nap. The other two target the GGX
// peaks. Sample a direction once and divide the entire response by the
// mixture PDF. Rejected below-horizon samples carry zero energy.
fn strap_direction(s:Swatch,v:vec3f,xi:vec2f) -> vec4f {
    let frameTS=continuum_surface_frame(s.leather.normal);
    let wo=transpose(frameTS)*v;
    if wo.z<=0. {return vec4f(0.);}
    let prob=.55*s.leather.weights.xy;
    let axes=s.leather.rough*s.leather.rough;
    let split=prob.x+prob.y;
    var wi=vec3f(0.);
    if xi.x<split {
        let dry=xi.x>=prob.x;
        let x=select(xi.x,xi.x-prob.x,dry)/max(1e-8,select(prob.x,prob.y,dry));
        let h=op_vndf(wo,vec2f(select(axes.x,axes.y,dry)),vec2f(x,xi.y));
        wi=reflect(-wo,h);
    } else {
        let a=2.*pi*(xi.x-split)/(1.-split);
        wi=vec3f(sqrt(xi.y)*vec2f(cos(a),sin(a)),sqrt(1.-xi.y));
    }
    if wi.z<=0. {return vec4f(0.);}
    let pdf=(1.-split)*wi.z/pi+prob.x*op_vndf_pdf(wo,wi,vec2f(axes.x))
        +prob.y*op_vndf_pdf(wo,wi,vec2f(axes.y));
    return vec4f(frameTS*wi,pdf);
}
fn studio(s:Swatch,v:vec3f,jitter:vec2f,xi:vec2f,width:f32,channel:u32)->vec3f {
    let az={{LIGHT}}();
    let emitter=normalize(vec3f(-.72+1.42*az,.43,1.-.52*abs(az)));
    let l=normalize(emitter+continuum_surface_frame(emitter)*vec3f((jitter-.5)*vec2f(.38,.54),0.));
    let start=s.point+.00012*s.ng;
    if s.kind==3u {
        let lamp=strap_light(s,v,l);
        let lit=select(vec3f(7.81,6.96,5.93),vec3f(0.),intercept(start,l).y>=0.);
        let ray=strap_direction(s,v,xi);
        var sky=vec3f(0.);
        var local=vec3f(0.);
        var scattered:LeatherLight;
        if ray.w>0. && dot(s.ng,ray.xyz)>0. {
            let d=ray.xyz;
            let hit=intercept(start,d);
            // A miss stops at the top of the display. The card can
            // still intercept that ray beyond the field bounds.
            let card={{BENCH}}().x;
            let t=(.028-start.x)/max(d.x,.00001);
            let at=start+d*t;
            if card>.5 && d.x>0. && t>0. && (hit.y<0. || t<hit.x) && abs(at.y)<.145 && at.z>-.02 && at.z<.16 {
                local=select(vec3f(0.),vec3f(.79,.26,.055),card>1.5);
            } else if hit.y>=0. {
                let cone=continuum_advance_cone(width,hit.x,0.,s.cover.roughness);
                local=key(surface(start+hit.x*d,-d,u32(hit.y),cone),-d,l);
            } else {
                sky=vec3f(.314,.371,.462)*(.7+.42*d.y);
            }
            scattered=strap_light(s,v,d);
            sky/=ray.w;
            local/=ray.w;
        }
        let incoming=sky+local;
        switch channel {
            case 6u: {return lit*lamp.body+incoming*scattered.body;}
            case 7u: {return lit*lamp.gloss+incoming*scattered.gloss;}
            case 8u: {return lit*lamp.nap+incoming*scattered.nap;}
            case 9u: {return sky*leather_sum(scattered);}
            case 10u: {return local*leather_sum(scattered);}
            case 12u: {return lit*leather_sum(lamp);}
            default: {return lit*leather_sum(lamp)+incoming*leather_sum(scattered);}
        }
    }
    if channel>=4u {return vec3f(0.);}
    let lit=key(s,v,l);
    // One secondary direction sampled with density cos(theta)/pi. A
    // grazing ray sees a wider footprint at the next surface.
    let a=2.*pi*xi.x;
    let hemi=vec3f(sqrt(xi.y)*vec2f(cos(a),sin(a)),sqrt(1.-xi.y));
    let d=continuum_surface_frame(s.ng)*hemi;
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
    let angle={{BENCH}}().y;
    let v=vec3f(sin(angle),0.,cos(angle));
    let seed=continuum_hash(u32(px.x)+u32(px.y)*u32(res.x));
    let shift=vec2f(vec2u(seed&65535u,seed>>16u))/65536.;
    var sum=vec3f(0.);
    for(var i=0u;i<count;i++){
        let xi=fract(shift+f32(i)*vec2f(.754877666,.569840291));
        let uv=fract((shift.yx+.217)+f32(i)*vec2f(.414213562,.324717957));
        let xy=(px.xy+uv-.5-.5*res)*vec2f(pitch,-pitch);
        let origin=vec3f(cfg.x+(xy.x+.061*v.x)/v.z,xy.y,.061);
        let ray=intercept(origin,-v);
        if ray.y<0. {continue;}
        let s=surface(origin-ray.x*v,v,u32(ray.y),pitch);
        switch u32(cfg.z) {
            case 1u: {sum+=s.cover.albedo;}
            case 2u: {sum+=.5+.5*s.cover.normal;}
            case 3u: {sum+=vec3f(s.cover.roughness);}
            case 4u: {sum+=s.leather.weights;}
            case 5u: {sum+=s.leather.tau;}
            default: {sum+=studio(s,v,uv,xi,pitch,u32(cfg.z));}
        }
    }
    let hdr=sum/cfg.w;
    if any((bitcast<vec3u>(hdr)&vec3u(0x7f800000u))==vec3u(0x7f800000u)) {return vec4f(1,0,1,1);}
    if cfg.z==0. {
        let c=.69*hdr;
        return vec4f(saturate(c*(2.51*c+.03)/(c*(2.43*c+.59)+.14)),1.);
    }
    if cfg.z>=2. && cfg.z<=3. {
        return vec4f(select(hdr/12.92,pow(max((hdr+.055)/1.055,vec3f(0)),vec3f(2.4)),hdr>vec3f(.04045)),1.);
    }
    return vec4f(hdr,1.);
}
