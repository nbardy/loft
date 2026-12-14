@group(1) @binding(0) var<storage,read> Weather:array<u32>;
@group(1) @binding(1) var<storage,read> HullBounce:array<u32>;
{{CONTINUUM}}
@group(1) @binding(4) var<storage,read> Stock:array<ContinuumRow>;
fn continuum_load(i:u32)->ContinuumRow {return Stock[i];}
{{GEOMETRY}}
{{SAMPLING}}
{{ADAPTIVE}}
{{NOISE}}
{{SKY}}
{{FORM}}
{{CAMERA}}
{{FINISH}}
// Keep the film and portable preview registered to the same rest-space
// tooling. Reconstruct one slope covariance after filtering the raw moments.
fn rolledLayer(c:Coat,p:vec3f,ng:vec3f,fp:f32,detail:f32,alloy:bool,paint:bool,polish:f32,arm:bool,az:f32)->Coat {
    // The CLI can render this scene without the offline player's host data.
    if Stock[0].w0==0u {return planished(c,p,fp,detail);}
    // Select the chart before perturbing the normal. A scratch may
    // change the reflection, but must never switch to another projection.
    var u=vec3f(.15,-.08,1.);
    var v=vec3f(.87,1.,.061);
    var shift=vec2f(0.);
    var pitch=560.;
    if arm {
        let yaw=atan2(sin(az),cos(az));
        u=vec3f(0.,0.,-1.);
        v=vec3f(rot(vec2f(.3,1.),yaw),0.);
        shift=yaw*vec2f(109.,173.);
        pitch=720.;
    } else if abs(ng.z)>1.36*max(abs(ng.x),abs(ng.y)) {
        u=vec3f(1.,0.,0.);
        v=vec3f(0.,1.,0.);
        shift=vec2f(89.,47.);
    } else if p.z>1.6 && abs(ng.y)>.64*abs(ng.x) {
        u=vec3f(0.,-.32,1.);
        v=vec3f(1.,.12,0.);
    } else if abs(ng.x-.87*ng.y)<.48*max(abs(ng.x),abs(ng.y)) {
        v=vec3f(-.86,1.,0.);
    }
    let uv=(vec2f(dot(p,u),dot(p,v))*pitch+shift)/256.;
    let texel=continuum_sample_trilinear(u32(alloy),uv,log2(max(1.,fp*pitch)),.5);
    let m=continuum_reconstruct_moments(texel);
    let delta=m.mu.x*u+m.mu.y*v;
    let n=normalize(c.n-detail*(delta-c.n*dot(delta,c.n)));
    let primer=texel.pigment_phase.a*detail;
    let residual=texel.pigment_phase.rgb*detail;
    let iron=select(vec3f(.306,.288,.261),vec3f(.53,.437,.32),paint);
    let base=mix(c.color*(1.+2.1*residual),iron,.65*primer);
    let r=mix(c.rough,m.r_eff,.61*detail*(1.-.82*polish));
    return Coat(max(vec3f(.002),base),n,r,mix(c.metal,.87,primer*.67),c.glow);
}
{{TRANSPORT}}
{{PLANET}}
{{WAKE}}
{{EMBER}}
{{SPARKS}}
@vertex fn screen(@builtin(vertex_index) i:u32)->@builtin(position) vec4f {
    return vec4f(array<vec2f,3>(vec2f(-1,-1),vec2f(3,-1),vec2f(-1,3))[i],0,1);
}
// Only reject empty primary rays. Keep the original sphere entry and
// march sequence on survivors. The moving skids have their own swept box.
fn crossesHullBox(origin:vec3f,inv:vec3f,halfSize:vec3f)->bool {
    let a=(-halfSize-origin)*inv;
    let b=(halfSize-origin)*inv;
    let lo=min(a,b);
    let hi=max(a,b);
    return max(max(lo.x,lo.y),max(lo.z,0.))<=min(hi.x,min(hi.y,hi.z));
}
fn hullCandidate(eye:vec3f,rd:vec3f)->bool {
    let inv=1./select(min(rd,vec3f(-1.e-9)),max(rd,vec3f(1.e-9)),rd>=vec3f(0));
    return crossesHullBox(eye-vec3f(0,.05,.68),inv,vec3f(.91,.82,1.79))
        || crossesHullBox(eye,inv,vec3f(1.59,.43,.73))
        || crossesHullBox(eye+vec3f(0,0,1.475),inv,vec3f(1.25,1.25,1.10));
}
var<private> starSum:vec4f;
fn filmSample(uv:vec2f,t:f32)->FilmSample {
    setup(t);
    setupDrive(t);
    let incoming=viewRay(uv);
    // The camera passes through the nozzle while the aperture covers
    // the frame. Keep the open bore and the outer field on the same ray.
    var through=0.;
    if !bareFlight() && t<7.15 && incoming.z>0. {
        let lip=cam.eye.xy+incoming.xy*((-2.252-cam.eye.z)/incoming.z);
        if t<4. || dot(lip,lip)<sq(.080) {through=1.-smoothstep(5.55,7.15,t);}
    }
    if through==1. {
        let light=intakeLight(incoming)+firelight(uv,incoming,1.e6,-1.);
        return FilmSample(light,vec3f(0.),0.,0.,0.,0.);
    }
    let shock=waveGeometry(incoming);
    let rd=normalize(incoming+vec3f(shock.xy,0.));
    let eye=cam.eye-cam.position;
    let closest=-dot(eye,rd);
    // Evaluate the impact parameter directly. The usual b*b-dot(eye,eye)
    // form loses the vanishing ship to cancellation late in the launch.
    let center=eye+rd*closest;
    fieldRadius=2.7;
    filmExtraSteps=24;
    let chord=fieldRadius*fieldRadius-dot(center,center);
    var cone=FilmCone(1.e6,1.e6);
    var normal=vec3f(0.);
    var region=0.;
    var depth=1.e6;
    var color=vec3f(0.);
    if chord>0. && closest>0. && t<14.575 && (filmMode==0 || hullCandidate(eye,rd)) {
        let far=closest+sqrt(chord);
        var h=max(.01,closest-sqrt(chord));
        for(var j=0;j<218;j++){
            let p=eye+h*rd;
            let s=field(p);
            let fp=pixelAngle()*h;
            let eps=clamp(.145*fp,.00015,.00124);
            if s.x<eps && s.y!=0. {
                let b=vec2f(eps*1.32,-eps*1.32);
                let g=b.xyy*field(p+b.xyy).x+b.yyx*field(p+b.yyx).x
                     +b.yxy*field(p+b.yxy).x+b.xxx*field(p+b.xxx).x;
                let n=g*inverseSqrt(max(dot(g,g),1.e-22));
                color=lighting(p,n,-rd,s.y,fp);
                normal=n;
                region=s.y;
                depth=h;
                break;
            }
            if s.y!=0. {cone=filmPass(cone,s.x,fp);}
            h+=.73*max(s.x,.25*eps);
            if h>far {break;}
        }
    }
    openStars=vec4f(0.);
    if depth>9.e5 {color=background(rd);}
    else if t>14.3 {color=mix(color,background(rd),smoothstep(14.3,14.48,t));}
    let iris=1./(1.+.428*dot(uv,uv));
    let hit=region!=0.;
    if !hit {starSum+=vec4f(openStars.rgb*iris,openStars.a);}
    let travel=select(0.,depth,hit);
    // A parallel quartz wall restores the incident direction at exit.
    // Translate only rays that enter the chamber, never escaped embers.
    if region==7. && eye.z+rd.z*depth > -2.11 {
        let shift=paneShift(rd,normal,1.46,.009);
        // Sliding along the ray would change the sprite depth at grazing
        // incidence. Keep only the bounded perpendicular displacement.
        quartzShift=shift-rd*dot(shift,rd);
    }
    let plume=wake(uv,rd,depth,shock)+firelight(uv,rd,depth,region);
    // The refractive wave can sweep several pixels between the probes.
    // A radiance test alone misses a dark patch seen through the wave.
    let wave=select(0.,1.,shock.z>.012 || shock.w>.02);
    // At film quality give moving polished metal at least two pairs.
    let metal=select(0.,.06,hit && chromeAmount>.5 && options.w>0.);
    let risk=max(max(metal,wave),filmRisk(cone,normal,rd,hit));
    var result=(color+plume)*iris;
    if through>0. {
        let light=intakeLight(incoming)+firelight(uv,incoming,1.e6,-1.);
        result=mix(result,light,through);
    }
    return FilmSample(result,normal,region,travel,travel*pixelAngle(),risk);
}
fn legacyOffset(pixel:vec2u,i:i32,count:i32)->vec3f {
    if count==1 {return vec3f(0);}
    var jitter=pmj_pair(pixel,u32(i),0u)-.5;
    if count==4 {
        jitter=array<vec2f,4>(vec2f(.125,-.375),vec2f(-.125,.375),vec2f(.375,.125),vec2f(-.375,-.125))[i];
    }
    return vec3f(jitter,(f32(i)+.5)/f32(count)-.5);
}
var<private> exposure:FilmProgress;
fn expose(px:vec4f,stop:i32)->vec4f {
    let size=vec2f(frame.size.xy);
    let uv=(px.xy-.5*size)*vec2f(1,-1)/size.y;
    options={{SETTINGS}}();
    chromeAmount={{POLISH}}();
    let samples=clamp(i32(options.x),1,16);
    let elapsed=clamp(frame.eye.w,0.,18.);
    // A standalone schedule has no polar atlas. Begin outside the port
    // and join the same trajectory with unchanged velocity at 10.4 s.
    let clock=select(elapsed,elapsed+6.*sq(max(0.,1.-elapsed/10.4))*(1.+.5*elapsed/10.4),bareFlight());
    opaqueKey=true;
    let left=0.;
    let right=18.;
    exposure=filmAdvance(vec2u(px.xy),uv,1./size.y,clock,options.w/24.,
                        vec2f(left,right),samples,i32({{QUALITY}}()),exposure,stop);
    if exposure.complete==0u {return vec4f(0);}
    let c=filmMean(exposure);
    var rgb=c.rgb;
    // A pair can miss a whole star. Complete just the sparse emitter
    // integral on clear sky, keeping the original probe contributions.
    // No extra field, visibility, weather, veil or wake evaluations.
    if c.a<f32(samples) && starSum.a==c.a {
        var points=starSum.rgb;
        for(var j=i32(c.a);j<samples;j++){
            let delta=filmOffset(vec2u(px.xy),j,samples);
            let sub=uv+delta.xy/size.y;
            setup(clamp(clock+delta.z*options.w/24.,left,right));
            let ray=viewRay(sub);
            let rd=normalize(ray+vec3f(waveGeometry(ray).xy,0.));
            points+=nightPoints(inertial(rd))/(1.+.428*dot(sub,sub));
        }
        rgb+=points/f32(samples)-starSum.rgb/c.a;
    }
    let fade=smoothstep(-.13,.59,clock)*(1.-smoothstep(16.77,18.,clock));
    return vec4f(max(vec3f(0),rgb)*(.753*exp2(options.y)*fade),c.a);
}
@fragment fn film(@builtin(position) px:vec4f)->@location(0) vec4f {
    return expose(px,16);
}
