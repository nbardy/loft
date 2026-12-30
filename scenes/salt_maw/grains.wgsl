@group(1) @binding(3) var<storage,read> LayerLight:array<vec4f>;
struct Ejection { start:vec4f, velocity:vec4f, record:vec4f }
@group(1) @binding(4) var<storage,read> Flights:array<Ejection>;
@group(1) @binding(5) var<storage,read> Passage:array<vec4f>;
fn layer_settings()->vec4f{return {{LAYER}}();}
{{BOX}}
{{LOW}}
{{NOISE}}
fn plume()->vec4f {return {{PLUME}}();}
fn outer_cloud()->vec4f {return {{OUTER}}(frame.eye.w);}
{{GRID}}
struct Mote { p:vec4f, d:vec4f }
@group(1) @binding(6) var<storage,read> CrumbMotes:array<Mote>;
@group(1) @binding(7) var<storage,read> Turns:array<vec4f>;
@group(1) @binding(8) var<storage,read> AirFrame:array<vec4f>;
@group(1) @binding(9) var<storage,read> FineDust:array<f32>;
{{FINE_FOLD}}
{{DEPTH}}
fn rest_valves()->vec4f{return {{VALVES}}();}
fn stage_settings()->vec4f{return {{STAGE}}();}
{{SCORE}}
@group(1) @binding(0) var<storage,read> ViewFrame:array<vec4f>;
@group(1) @binding(1) var<storage,read> AirGrains:array<Mote>;
@group(1) @binding(2) var<storage,read> HazeField:array<vec2u>;
fn stop_settings()->vec4f{return {{STOPS}}();}
{{PROJECTION}}
{{CAMERA}}
{{SUN}}
@group(1) @binding(10) var<storage,read> SandDepth:array<f32>;
{{THROUGH_SAND}}
{{STRAND_LIGHT}}
{{UPPER}}
{{VOLUME}}
@group(3) @binding(0) var SunMap:texture_depth_2d;
@group(3) @binding(1) var Z:texture_depth_2d;
{{TRAIL}}
{{FRAGMENTS}}
struct Grain { @builtin(position) clip:vec4f,@location(0) dose:vec4f,@location(1) xy:vec2f, @location(2) trail:vec4f }
fn hidden()->Grain {return Grain(vec4f(2,2,2,1),vec4f(0),vec2f(0),vec4f(-1));}
fn sunlight(p:vec3f)->f32 {
    let s=key_clip(p);
    if max(abs(s.x),abs(s.y))>.99 {return 1.;}
    let xy=vec2i((s.xy*vec2f(.5,-.5)+.5)*vec2f(textureDimensions(SunMap)));
    return step(s.z-.0004,textureLoad(SunMap,xy,0));
}
fn clod_quad(i:u32,mote:Mote,corner:vec2f,c:Camera)->Grain {
    let f=Flights[i];
    let p=mote.p.xyz-.5*mote.d.xyz;
    let relative=p-camera_origin(c);
    let depth=-dot(c.back,relative);
    // Bound both ends of the exposure. Project each side of the box
    // at whichever depth takes it farthest out, including off axis.
    let bound=1.72*mote.p.w+.5*length(mote.d.xyz);
    if depth+bound<c.near {return hidden();}
    let side=vec2f(dot(c.right,relative),dot(c.up,relative))+corner*bound;
    let z=select(vec2f(depth+bound),vec2f(max(c.near,depth-bound)),side*corner>vec2f(0));
    let plane=max(depth,1.01*c.near);
    let xy=plane*(side/z+.5*corner/(c.focal*f32(frame.size.y)));
    let pos=project(camera_origin(c)-plane*c.back+xy.x*c.right+xy.y*c.up);

    // L = e cross mv and I = .4mr². Freeze the release orientation
    // during the ride, then integrate the same spin in every camera.
    let seed=hash_u(i+71389u);
    let up=normalize(vec3f(rnd(seed)-.5,1.,rnd(seed+1u)-.5));
    // Eroded material departs at the current angular velocity.
    // Scaling by the remaining radius would accelerate a shrinking
    // core to infinity and change its orientation after a seek.
    let initial=pow(.238732415*(f.record.y*(1360./393216.)),1./3.);
    let spin=(2.5*(.06+.09*rnd(seed+2u))/initial)*cross(up,f.velocity.xyz);
    let speed=length(spin);
    let axis=select(vec3f(0,1,0),spin/max(speed,1.e-7),speed>1.e-7);
    let age=event_time()-f.start.w;
    let phase=6.2831853*rnd(seed+3u);
    // The same clod spans several shadow texels. Project a fixed disk
    // perpendicular to the sun so one texel cannot blink the whole mass.
    let light_dir=key();
    let across=normalize(cross(vec3f(0,1,0),light_dir));
    let above=cross(light_dir,across);
    var visibility=0.;
    for(var k=0u;k<12u;k++){
        let r=mote.p.w*sqrt((f32(k)+.5)/12.);
        let az=f32(k)*2.39996323;
        visibility+=sunlight(p+r*(cos(az)*across+sin(az)*above))/12.;
    }
    let light=visibility*mix(1.,light_at(p).z,{{CLOUDS}}().x)*floor_transmittance(p)*high_beam(p);
    // -1 denotes a Gaussian and nonnegative values are streak lengths.
    return Grain(pos,vec4f(axis,speed),vec2f(age,phase),vec4f(-2.,f32(i),light,0.));
}
@vertex fn scatter(@builtin(vertex_index) idx:u32)->Grain {
    let st=stage_settings();
    let optics={{GRIT}}();
    let particle=idx/6u;
    var i=particle;
    var sub=0u;
    var segment=0u;
    let runner=particle>=1425408u;
    let cap=particle>=147456u && particle<221184u && {{RELEASE}}()>0. && frame.eye.w<6.;
    let flake=(particle>=811008u && particle<933888u) || runner || cap;
    let rill=flake && !runner && frame.eye.w<6.625 && {{DUST_CONTROLS}}().z>0. && {{CURRENT}}().w>0.;
    if runner {
        i=344064u+particle-1425408u;
    }else if particle>=933888u {
        if {{REBOUND}}().x<=0. || {{SURGE}}().w<=0. || optics.x<=0. || event_time()>=7.+{{CURRENT}}().z {return hidden();}
        let lane=(particle-933888u)/49152u;
        i=(particle-933888u)%49152u;
        sub=lane%5u;
        segment=1u+lane/5u;
        if (sub>0u && optics.y<=0.) || Turns[i+49152u*(segment-1u)].w<=0. {return hidden();}
    } else if flake && !cap {
        if !rill && {{CAPTURE}}().y<=0. {return hidden();}
        // The camera addresses parent grains only. Skip the four
        // optical fragments between the two physical populations.
        i=221184u+(particle-811008u);
    } else if particle>=221184u {
        if optics.x<=0. || optics.y<=0. {return hidden();}
        i=(particle-221184u)%147456u;
        sub=1u+(particle-221184u)/147456u;
    }
    let debug={{CLOUDS}}().w;
    if debug==24. && !runner || runner && debug!=0. && debug!=24. {return hidden();}
    if (debug==21. || debug==22.) && (i<98304u || i>=147456u || !diving()) {return hidden();}
    if debug==20. && !flake {return hidden();}
    if (debug==18. || debug==19.) && (round(optics.w)!=6. || f32(i)!=clamp(round(optics.z),0.,344063.)) {return hidden();}
    var mote:Mote;
    if flake && !cap {mote=CrumbMotes[i-221184u];}
    else {mote=AirGrains[i];}
    if mote.p.w<=0. || (st.w<=0. && !runner) || {{MODE}}()!=0. {return hidden();}
    let offset=array(vec2f(-1,-1),vec2f(1,-1),vec2f(-1,1),vec2f(-1,1),vec2f(1,-1),vec2f(1,1))[idx%6u];
    if i<147456u && Flights[i].record.z==9. {
        if sub>0u || segment>0u || debug==12. || (debug>=14. && debug<=17.) {return hidden();}
        return clod_quad(i,mote,offset,camera());
    }
    var delta=mote.d.xyz;
    var p=mote.p.xyz-.5*delta;
    let weight={{CLOUDS}}().x;
    let c=camera();
    let eye=camera_origin(c);
    var relative=p-eye;
    var depth=-dot(relative,c.back);
    if depth<c.near {return hidden();}
    var radius=.64*mote.p.w*mix(1.,.77,weight)*st.w;
    var area=plume().y*radius*radius;
    var pale=mote.d.w;
    let pouring=rill && pale<0.;
    if pouring && {{VOLUME_SHARE}}()>0. {
        // Only abscissas represented in the volume leave this pass.
        // The original area is used for the reconstruction radius.
        var accepted=0.;
        for(var j=0u;j<4u;j++){
            let q=sand_cell(mote.p.xyz-(.125+.25*f32(j))*mote.d.xyz);
            if all(q>=vec3f(0.)) && all(q<vec3f(127.)) {accepted+=.25;}
        }
        mote.p.w*=1.-accepted*{{VOLUME_SHARE}}();
        if mote.p.w<=0. {return hidden();}
    }
    if pouring {
        // Darken the carried portion in sheltered bands.
        let caught=saturate(mote.p.w/(-.24*pale));
        pale=mix(.86,.72,caught);
    }
    if flake {
        if debug==12. || debug==14. {return hidden();}
        radius=.013+.005*pale;
        area=mote.p.w*14.6*{{CLOUDS}}().y*st.z*st.w*(plume().y/1.34)/6.2133854;
    }
    if runner {
        radius=.009;
        area=mote.p.w*574.*st.z*{{SLED}}().w/6.2133854;
    }
    if {{CLOUDS}}().w==14. && i<147456u {return hidden();}
    if i<147456u && Flights[i].record.z>=4. {
        let m=Flights[i].record.y*(1360./393216.);
        // Detached dust contributes its entire weight to the volume.
        // A second resolved footprint would turn talc back into grit.
        let fine=select({{SHEET}}().w,1.,Flights[i].record.z==5.);
        var resolved=m*(1.-weight*fine);
        let veil={{VEIL}}();
        if veil>0. && frame.eye.w>=Flights[i].start.w {
            let box=bitcast<vec4f>(vec4u(HazeField[4259841],HazeField[4259842]));
            resolved*=1.-veil*veil_share(mote.p.xyz,box);
        }
        if resolved<=0. {return hidden();}
        radius=select(.046+.057*pale,.031+.036*pale,Flights[i].record.z==6.)*sqrt(st.w);
        // The elliptical footprint ends at radius three. Its projected
        // integral must stay fixed as the shutter stretches the grain.
        area=resolved*{{CLOUDS}}().y*st.z*st.w*(plume().y/1.34)/6.2133854;
        pale*=.73;
        if leaping() {
            // Dark cores and weathered faces. The whole sampled clod
            // shares one draw throughout its trajectory.
            pale=mix(.24,.55,saturate(pale));
        }
    }
    let lanes=debug>=15. && debug<=17.;
    var route=vec4f(0);
    if i>=98304u && i<147456u {route=Passage[i-98304u];}
    if lanes && route.x<=0. {return hidden();}
    if route.x>0. {
        let share=mix(1.,{{INTAKE}}().w,weight);
        let uptake=smoothstep(6.84,7.34,event_time());
        let extinction={{CLOUDS}}().y*mix(1.,{{CURRENT}}().w,uptake);
        if share<=0. && !lanes {return hidden();}
        radius=(.031+.052*pale)*sqrt(st.w);
        area=(780./49152.)*share*extinction*st.z*st.w*(plume().y/1.34)/6.2133854;
        if lanes {area=.0037;}
    }
    var span=vec4f(-1.);
    // A rill spans a release interval even with a closed shutter.
    let finite_exposure=rill || (optics.x>0. && (i<147456u || flake));
    if finite_exposure {
        let px=depth/(c.focal*f32(frame.size.y));
        let loose=st.x>6.5 && i<147456u;
        let chips=select(optics.y*select(smoothstep(.36,2.6,radius/px),1.,loose),0.,flake);
        let scale=select(.2*chips,1.-.8*chips,sub==0u);
        if scale<=0. {return hidden();}
        area*=scale;
        var first=mote.p.xyz-delta;
        var last=mote.p.xyz;
        let time=event_time();
        var begin=time-{{CURRENT}}().z;
        var end=time;
        if i<49152u && Turns[i].w>0. {
            let a=Turns[i];
            let b=Turns[i+49152u];
            let opened=max(begin,Flights[i].start.w);
            var lo=0.;
            var hi=1.;
            switch segment {
                case 0u:{last=a.xyz;hi=a.w;}
                case 1u:{
                    first=a.xyz;
                    lo=a.w;
                    if b.w>0. {last=b.xyz;hi=b.w;}
                }
                default:{first=b.xyz;lo=b.w;}
            }
            begin=mix(opened,time,lo);
            end=mix(opened,time,hi);
            area*=hi-lo;
        }
        if sub>0u {
            let width=radius*(1.53+.726*rnd(i+732531u));
            if loose {
                // Two opposed pairs shed from each packet. The spread starts
                // and ends at zero, preserving both the centroid and deposit.
                let flight=Flights[i];
                let split=chip_offset(i,sub,flight.start.w,width+min(.63,.16*flight.velocity.w));
                let duration=max(.001,flight.velocity.w);
                first+=split*sin(3.14159265*saturate((begin-flight.start.w)/duration));
                last+=split*sin(3.14159265*saturate((end-flight.start.w)/duration));
            }else{
                first+=chip_offset(i,sub,begin,width);
                last+=chip_offset(i,sub,end,width);
            }
        }
        if loose {
            let half_step=.5*(last-first);
            let centre=.5*(last+first);
            let limited=half_step*min(1.,max(.037,.58*px)/max(.00001,length(half_step)));
            first=centre-limited;
            last=centre+limited;
        }
        let d0=-dot(first-eye,c.back);
        let d1=-dot(last-eye,c.back);
        if min(d0,d1)<c.near {return hidden();}
        // At the harmonic depth the two reprojected endpoints lie
        // on a common plane without changing either image coordinate.
        depth=2.*d0*d1/(d0+d1);
        let a=(first-eye)*(depth/d0);
        let b=(last-eye)*(depth/d1);
        relative=.5*(a+b);
        p=eye+relative;
        delta=b-a;
        span=vec4f(0,c.depth*(1.-c.near/d0),c.depth*(1.-c.near/d1),select(0.,1.,pouring));
        // Integral of inverse squared depth for a translating point.
        // Apply the area correction after projection to harmonic depth.
        if pouring {area*=(depth/d0)*(depth/d1);}
        radius=.001*optics.x*(.7+.5*pale);
        if leaping() && i<147456u {
            // A sparse packet represents a cluster, not one specular
            // point. Broaden it in proportion to the cube root of
            // represented volume, keeping integrated opacity fixed.
            let parcel=Flights[i].record.y*(1360./393216.);
            let sigma=pow(max(0.,parcel),.33333333)*select(.18,.094,sub>0u);
            radius=sqrt(radius*radius+sigma*sigma);
        }
    }
    let pixel=.45*depth/(c.focal*f32(frame.size.y));
    // A parcel covers many grains. Broaden its kernel before computing
    // peak opacity so its integrated projected area stays unchanged.
    if pouring {
        // The second moment of a uniform ball is R²/5 along each
        // axis. Project the parcel before converting area to optical
        // depth. Subdivision changes its footprint, never its colour.
        let r=pow(-.2387324146*mote.d.w,1./3.);
        radius=sqrt(radius*radius+2.55*pixel*pixel+.00019+.2*r*r);
        if {{RELEASE}}()>0. {
            // Peak of the normalized quartic is (15/16)^2. No packet
            // gets to look like a stone. Spread its optical area to
            // keep peak opacity below 1-exp(-.20) before exposure.
            radius=max(radius,sqrt(.87890625*area*6.2133854/(7.*.20)));
        }
    }else if cap {
        // A retained grain has no detached column to spread across.
        // Keep the finite shutter and optical integral, but filter at
        // the scale of a short hop rather than the 90 mm donor stratum.
        radius=sqrt(radius*radius+.61*pixel*pixel+.000054);
    }else if rill {
        // Resolve a narrow strand near the eye. Its full column
        // integral is fixed even where the plume shrinks below a pixel.
        // The narrowest donor stratum is 0.72/8 metres across. Its
        // box variance adds to the grain variance, just as the projected
        // secant adds longitudinal variance. Tau below preserves area.
        let pitch=.72/8.;
        radius=sqrt(radius*radius+2.55*pixel*pixel+.00019+pitch*pitch/12.+.28*mote.p.w);
    }else if {{AIR_MODE}}()>.5 && leaping() {
        radius=sqrt(radius*radius+4.*pixel*pixel+.0036);
    }
    // Project the secant through the perspective divide as well. A
    // grain moving along the optical axis at the margin still streaks.
    let shift=delta+relative*dot(c.back,delta)/depth;
    let along=vec2f(dot(c.right,shift),dot(c.up,shift));
    let unit=select(vec2f(1,0),along*inverseSqrt(max(1e-12,dot(along,along))),dot(along,along)>1e-12);
    let transverse=vec2f(-unit.y,unit.x);
    let footprint=sqrt(vec2f(radius*radius+pixel*pixel)+vec2f(dot(along,along)/12.,0));
    var local=3.*(unit*offset.x*footprint.x+transverse*offset.y*footprint.y);
    var xy=offset*3.;
    var tau=area/(footprint.x*footprint.y);
    if finite_exposure {
        let width=sqrt(7.*(pixel*pixel+radius*radius));
        span.x=.5*length(along)/width;
        xy=offset*vec2f(1.+span.x,1.);
        local=width*(unit*xy.x+transverse*xy.y);
        tau=area*6.2133854/(width*width);
    }
    let pos=project(p+local.x*c.right+local.y*c.up);
    // Perspective remapping is for the rasterizer only. The sunlight
    // must be probed at the physical position, even on a grazing path.
    if pouring {delta=mote.d.xyz;p=mote.p.xyz-.5*delta;}
    let overcast=high_beam(p);
    var sun=sunlight(p);
    if rill {
        // Average over the strand before a moving tooth cuts the light.
        sun=.5*sun+.25*(sunlight(p-.36*delta)+sunlight(p+.36*delta));
    }
    let light=sun*mix(1.,light_at(p).z,weight)*floor_transmittance(p)*overcast;
    let current=select(0.,1.,!diving() && {{CURRENT}}().x>.5 && i>=98304u && i<147456u);
    let gleam=current*plume().z*(.21+.67*pow(saturate(.5-.5*dot(c.back,key())),6.))*pow(saturate(pale-.18),3.)*overcast;
    var energy=vec2f(pale*(1.-light),pale*light+gleam);
    if pouring && AirFrame[13].w>0. {
        let sky=dust_visibility(p,vec3f(0,1,0),1.);
        let direct=dust_visibility(p,key(),light);
        let coeff=strand_light(p,dot(normalize(p-eye),key()),sky,direct);
        energy=mix(energy,coeff,AirFrame[13].w);
    }else if rill && AirFrame[13].w>0. {
        // The same path integral shades the adjacent jaw. Project a
        // broad sky return and a forward scattering lobe onto the two
        // ochre source colours carried by the additive grain buffer.
        let sky=dust_visibility(p,vec3f(0,1,0),1.);
        let direct=dust_visibility(p,key(),sun*overcast);
        let shaft=pow(saturate(.5+.5*dot(normalize(relative),key())),3.);
        let phase=.76+.96*shaft;
        let reflected=vec2f(.41+.59*sky,.106*sky);
        let tau_sun=curtain_depth(p);
        let sunlight_share=exp(-tau_sun);
        // The bright crest receives grazing sun. In the dense core
        // substitute a lower, broad diffuse return for the hot lobe.
        let sky_fill=.12*sky*(1.-exp(-.52*tau_sun));
        let sunlit=vec2f(0.,1.76*phase*direct*sunlight_share+sky_fill);
        energy=mix(energy,pale*(reflected+sunlit),AirFrame[13].w);
    }
    let dose=vec4f(energy,length(relative)*.01,1.)*tau;
    if debug==24. {
        let hue=mix(vec3f(.18,.68,1.),vec3f(1.,.517,.043),smoothstep(-.003,.003,delta.y));
        return Grain(pos,vec4f(hue,1.)*tau,xy,span);
    }
    if debug==22. {
        let q=Turns[i].xyz;
        let side=mix(vec3f(.98,.61,.12),vec3f(.09,.65,.98),smoothstep(.0,.045,length(q.xz)));
        return Grain(pos,vec4f(mix(side,vec3f(1.,.12,.34),smoothstep(.0,.045,q.y)),1.)*tau,xy,span);
    }
    if debug==21. {
        let t=Flights[i].start.w;
        let mid=mix(vec3f(.19,.61,1.),vec3f(1.,.75,.12),smoothstep(6.58,7.23,t));
        let pigment=mix(mid,vec3f(.98,.18,.029),smoothstep(7.32,7.97,t));
        return Grain(pos,vec4f(pigment,1.)*tau,xy,span);
    }
    if debug==20. {
        let hue=mix(vec3f(1.,.29,.015),vec3f(.24,.74,1.),smoothstep(-1.,1.,delta.y*48.));
        return Grain(pos,vec4f(hue,1.)*tau,xy,span);
    }
    if lanes {
        var pigment=array(vec3f(1.,.312,.05),vec3f(.41,.83,1.),vec3f(.91,.668,.247))[u32(route.x)-1u];
        if debug==16. {
            let inside=mix(vec3f(.23,.73,1.),vec3f(.73,.34,.895),smoothstep(0.,14.,-route.y));
            pigment=select(inside,vec3f(1.,.58,.14),route.z<1.);
        }
        return Grain(pos,vec4f(pigment,1.)*tau,xy,span);
    }
    if {{CLOUDS}}().w==12. {
        if i<49152u || i>=98304u || Flights[i].record.z!=6. {return hidden();}
        let riding=frame.eye.w<Flights[i].start.w;
        return Grain(pos,vec4f(select(vec3f(1.,.39,.068),vec3f(.24,.78,1.),riding),1.)*tau,xy,span);
    }
    return Grain(pos,dose,xy,span);
}
// A unit box with eight unequal corner cuts. Clip the ray against seven
// slabs, retaining the entry face. A zero normal means the ray missed.
fn clod_hit(origin:vec3f,ray:vec3f)->vec4f {
    let planes=array(vec3f(1,0,0),vec3f(0,1,0),vec3f(0,0,1),vec3f(1,1,1),
                     vec3f(-1,1,1),vec3f(1,-1,1),vec3f(1,1,-1));
    let lo=array(-1.,-1.,-1.,-1.98,-1.41,-1.94,-1.72);
    let hi=array(1.,1.,1.,1.60,1.88,1.51,2.17);
    var hit=vec4f(0,0,0,-1.e8);
    var exit_t=1.e8;
    for(var j=0u;j<7u;j++){
        let n=planes[j];
        let h=dot(origin,n);
        let d=dot(ray,n);
        if abs(d)<1.e-7 {
            if h<lo[j] || h>hi[j] {return vec4f(0);}
            continue;
        }
        let t=(vec2f(lo[j],hi[j])-h)/d;
        if min(t.x,t.y)>hit.w {hit=vec4f(-sign(d)*n,min(t.x,t.y));}
        exit_t=min(exit_t,max(t.x,t.y));
        if hit.w>exit_t {return vec4f(0);}
    }
    return hit;
}
fn clod_color(g:Grain,cutaway:bool)->vec4f {
    let i=u32(round(g.trail.y));
    let mote=AirGrains[i];
    let c=camera();
    let eye=camera_origin(c);
    let size=vec2f(frame.size.xy);
    let z=textureLoad(Z,vec2i(g.clip.xy),0);
    let a=1.05+.30*rnd(i+856763u);
    let b=.70+.24*rnd(i+238551u);
    // The clipped volume is 5.3908969. Match the equivalent sphere
    // exactly before stretching with determinant one.
    let extent=.91933937*mote.p.w*vec3f(a,b,1./(a*b));
    let axis=normalize(g.dose.xyz);
    let taps=array(vec2f(-.375,-.125),vec2f(.125,-.375),vec2f(-.125,.375),vec2f(.375,.125));
    var sum=vec4f(0);
    for(var j=0u;j<4u;j++){
        let u=(f32(j)+.5)*.25;
        let uv=(g.clip.xy+taps[j]-.5*size)*vec2f(1,-1)/size.y;
        let ray=camera_ray(c,uv);
        let center=mote.p.xyz-u*mote.d.xyz-eye;
        // Start at closest approach to keep the plane solve local.
        let range=dot(center,ray);
        let q=range*ray-center;
        if dot(q,q)>dot(extent,extent) {continue;}
        let theta=g.xy.y+g.dose.w*max(0.,g.xy.x-u*{{CURRENT}}().z);
        let cs=cos(theta);
        let sn=sin(theta);
        let k=(1.-cs)*axis;
        let origin=(cs*q-sn*cross(axis,q)+dot(axis,q)*k)/extent;
        let direction=(cs*ray-sn*cross(axis,ray)+dot(axis,ray)*k)/extent;
        let hit=clod_hit(origin,direction);
        if all(hit.xyz==vec3f(0)) {continue;}
        let distance_m=range+hit.w;
        let depth=-distance_m*dot(c.back,ray);
        if depth<c.near || (!cutaway && c.depth*(1.-c.near/depth)>=z) {continue;}
        let face=normalize(hit.xyz/extent);
        let n=cs*face+sn*cross(axis,face)+dot(axis,face)*k;
        let direct=g.trail.z*saturate(dot(n,key()));
        let local=origin+hit.w*direction;
        let pale=(.32+.26*mote.d.w)*(.76+.48*grain3(3.*local+g.xy.y));
        sum+=vec4f(pale*(.68+.32*n.y)*(1.-direct),pale*direct,.01*distance_m,1.);
    }
    if sum.w==0. {discard;}
    // The additive target holds optical depth. Average transmittance
    // across shutter samples first, or a glancing hit prints opaque.
    let st=stage_settings();
    let tau=min(8.,10.*st.z*st.w*{{CLOUDS}}().y*(plume().y/1.34));
    let coverage=.25*sum.w;
    return sum*(-log(1.-coverage*(1.-exp(-tau)))/sum.w);
}
@fragment fn grain_color(g:Grain)->@location(0) vec4f {
    let r2=dot(g.xy,g.xy);
    let view={{CLOUDS}}().w;
    let cutaway=view==15. || view==16. || view>=18.;
    if g.trail.x< -1.5 {return clod_color(g,cutaway);}
    if g.trail.x>=0. {
        if g.trail.w>.5 && !cutaway {
            let z=textureLoad(Z,vec2i(g.clip.xy),0);
            let lo=min(g.trail.y,g.trail.z);
            let hi=max(g.trail.y,g.trail.z);
            if z<=lo {discard;}
            if z<hi {
                // Clip the shutter itself. With projected area weighting
                // device Z is affine in projected travel, even head-on.
                let part=(z-lo)/(hi-lo);
                let shift=sign(g.trail.z-g.trail.y)*(1.-part)*g.trail.x;
                return g.dose*part*shutter_weight(g.xy+vec2f(shift,0.),part*g.trail.x);
            }
            return g.dose*shutter_weight(g.xy,g.trail.x);
        }
        let u=saturate(.5+.5*g.xy.x/max(.0001,g.trail.x));
        let depth=mix(g.trail.y,g.trail.z,u);
        if !cutaway && depth>=textureLoad(Z,vec2i(g.clip.xy),0) {discard;}
        return g.dose*shutter_weight(g.xy,g.trail.x);
    }
    if r2>9. || (!cutaway && g.clip.z>=textureLoad(Z,vec2i(g.clip.xy),0)) {discard;}
    return g.dose*exp(-.5*r2);
}
