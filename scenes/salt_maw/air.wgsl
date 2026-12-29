@group(1) @binding(5) var<storage,read> LayerLight:array<vec4f>;
@group(1) @binding(6) var<storage,read> Pressure:array<u32>;
@group(1) @binding(7) var<storage,read> ForcedGrid:array<vec2u>;
fn layer_settings()->vec4f{return {{LAYER}}();}
{{BOX}}
{{LOW}}
@group(1) @binding(1) var<storage,read> ViewFrame:array<vec4f>;
@group(1) @binding(2) var<storage,read> HazeField:array<vec2u>;
{{LAYOUT}}
@group(1) @binding(3) var<storage,read> ProbeHits:array<ProbeSample>;
@group(1) @binding(4) var<storage,read> RimTrace:array<vec4f>;
fn plume()->vec4f {return {{PLUME}}();}
fn outer_cloud()->vec4f {return {{OUTER}}(frame.eye.w);}
{{GRID}}
{{VOLUME}}
{{WAKE_SAMPLE}}
{{FINE_FOLD}}
{{NOISE}}
{{DEPOSIT}}
{{HILLS}}
{{VEIL}}
{{GRADE}}
{{PRESS}}
fn rest_valves()->vec4f{return {{VALVES}}();}
fn stop_settings()->vec4f{return {{STOPS}}();}
fn stage_settings()->vec4f{return {{STAGE}}();}
{{SCORE}}
{{PROJECTION}}
{{CAMERA}}
{{SUN}}
{{UPPER}}
@group(3) @binding(0) var Plate:texture_2d<f32>;
@group(3) @binding(1) var Z:texture_depth_2d;
@group(3) @binding(2) var GrainLayer:texture_2d<f32>;
@group(3) @binding(3) var Negative:texture_2d<f32>;
@group(1) @binding(8) var<storage,read> IntakeLight:array<vec2u>;
{{INTAKE_SAMPLE}}
{{PAPER}}

@vertex fn screen(@builtin(vertex_index) i:u32)->@builtin(position) vec4f {
    return vec4f(array(vec2f(-1,-1),vec2f(3,-1),vec2f(-1,3))[i],0,1);
}
// The last two words of the volume register it to the measured spray.
// Sampling world positions keeps a change of sun out of the motion.
fn fine_box()->vec4f {
    return bitcast<vec4f>(vec4u(HazeField[4259841],HazeField[4259842]));
}
fn entrained(p:vec3f,box:vec4f,motion:vec4f)->vec4f {
    if box.w<=0. {return vec4f(0);}
    var at=p;
    if motion.w>0. {
        // The absolute displacement along any axis is below 2.85 * strength.
        let edge=abs(p-box.xyz-vec3f(0.,64.*box.w,0.));
        if any(edge>box.w*vec3f(80,64,80)+vec3f(2.85*motion.w)) {return vec4f(0);}
        at=dust_pull(p,motion);
    }
    return read_wake_cell((at-box.xyz).xzy/box.w+vec3f(79.5,79.5,-.5));
}
fn powder(p:vec3f,t:f32)->vec2f {
    let rise=smoothstep(.95,2.6,t);
    let impact=smoothstep(6.72,7.8,t);
    let vent=rise*(1.-smoothstep(3.2,6.7,t));
    let sink=impact*(1.-smoothstep(8.4,11.4,t));
    let forces={{WEATHER}}();
    let blend={{MIXING}}();
    let wind=mix(vec2f(1.2,.25),forces.xy,blend);
    let drift=p.xz-wind*max(0.,t-1.2);
    let r=length(drift);
    let expansion=8.+5.*max(0.,t-1.35);
    let height=p.y/(1.7+13.*rise);
    let delta=(r-expansion)/max(3.,expansion*.4);
    let curtain=vent*exp(-delta*delta-height*height*1.68);
    let path=(length(p.xz-vec2f(-31.,1.))-8.)/6.;
    let blow=sink*exp(-path*path-p.y*p.y/37.);
    var spray=0.;
    if t>1. && t<6.6 && r<53. {
        // Backtrace to the mean ballistic flight in this sector. The
        // limits are the first and last possible times of launch.
        let xz=p.xz-blend*forces.xy*wind_time(max(0.,t-1.64));
        let a=atan2(xz.y,xz.x+.000001);
        let plume=sector(a);
        let speed=6.75*mix(1.,forces.z,blend);
        let age=clamp((length(xz)-6.25)/speed,max(0.,t-2.28),t-1.);
        let dr=(length(xz)-6.25-speed*age)/(1.83+2.17*age);
        let dy=(p.y-age*(7.5+10.*plume-4.905*age))/(1.5+1.88*age);
        spray=smoothstep(1.,1.34,t)*exp(-dr*dr-dy*dy-.56*age)*(.48+.52*plume);
    }
    var pull=0.;
    if !diving() && t>7.03 && t<10.56 && length(p.xz-vec2f(-31.,1.))<18. {
        let local=p.xz-vec2f(-31.5,1.1);
        let u=saturate((10.6-length(local))/8.8);
        let age=saturate((t-.85*u-7.03)/2.68);
        let dy=(p.y-u*(3.7+6.3*u))/(1.34+u);
        pull=4.*age*(1.-age)*exp(-dy*dy)*smoothstep(0.,.29,u);
    }
    let shoulder={{SHEET}}();
    let loose=1.-shoulder.x*(1.-shoulder.w);
    let whorl=vec3f(p.x-1.9*t,p.y-.85*t-5.7*max(t-7.,0.),p.z);
    let density=grain3(whorl*.24)+.44*grain3(whorl*.59)+.21*grain3(whorl*1.22);
    if diving() {
        let age=max(0.,t-6.72);
        let vapour=smoothstep(6.62,7.85,t)-smoothstep(8.37,12.96,t);
        let fringe=(length(p.xz-BITE-wind*wind_time(age))-(5.+3.44*age))/(3.74+2.1*age);
        let halo=vapour*exp(-fringe*fringe-p.y*p.y/(18.+5.*age));
        return vec2f(.16*curtain*loose+.143*halo,.57*spray*loose)*smoothstep(.36,1.26,density);
    }
    let lift=select(1.,.15+.72*{{CURRENT}}().w,{{CURRENT}}().x>.5);
    return vec2f(.16*curtain*loose+.065*blow*lift,.57*spray*loose+.43*pull*lift)*smoothstep(.36,1.26,density);
}
fn develop_linear(hdr:vec3f)->vec3f {
    let x=max(vec3f(0),hdr*exp2({{FILM}}().y));
    return pow(x/(1.+x),vec3f(.454545));
}
fn incident(hdr:vec3f)->vec3f {
    if {{LINEAR}}()>.5 {return hdr;}
    return develop_linear(hdr);
}
fn air_light(display:vec3f)->vec3f {
    if {{LINEAR}}()<=.5 {return display;}
    // At the shoulder continue the inverse curve with its tangent.
    // Clamping to white before adding light would make a sky sample
    // dominate the energy of the whole aperture at a silhouette.
    let limit=.91;
    let x=pow(clamp(display,vec3f(0.),vec3f(limit)),vec3f(2.2));
    let slope=2.2*pow(limit,1.2)/pow(1.-pow(limit,2.2),2.);
    return x/(1.-x)+slope*max(vec3f(0.),display-limit);
}
fn high_sky(eye:vec3f,ray:vec3f,clear:vec3f,angular_pixel:f32)->vec3f {
    let layer={{DECK}}();
    let disc={{ORB}}();
    let l=key();
    let chord=length(ray-l);
    var field=clear;
    if disc.x>0. {
        // Keep the apparent disc independent of the broader source
        // used to soften shadows in the dense air at ground level.
        let r=disc.y;
        let core=1.-smoothstep(r-.61*angular_pixel,r+.61*angular_pixel,chord);
        let glow=exp(-chord/(.021+2.9*r));
        let wing=exp(-chord*chord/.068);
        let strength=disc.x*smoothstep(-.06,.07,l.y);
        field+=strength*(vec3f(.41,.52,.63)*core+vec3f(.186,.183,.113)*glow+vec3f(.056,.068,.039)*wing);
    }
    if layer.x<=0. || eye.y>=layer.y || ray.y<=.038 {return field;}
    let wind={{DRIFT}}(frame.eye.w);
    let xz=stratus_hit(eye,ray,layer);
    let amount=stratus_column(xz,layer,wind);
    let fraction=1.-exp(-amount/ray.y);
    let slope=smoothstep(.038,.215,ray.y);
    let near_sun=exp(-7.5*chord*chord);
    // The lit edge is the first bit to protrude from the band's own
    // shadow. The underside faces the ground and catches the red return.
    let along=l.xz*(.082*layer.z/max(.17,l.y));
    let prev=stratus_column(xz+along,layer,wind);
    let exposed=exp(-(.41*amount+.59*prev)/max(.053,l.y));
    let lining=clamp((amount-prev)/layer.x,0.,1.);
    let shade=vec3f(.435,.191,.123)+vec3f(.238,.16,.091)*(1.-slope);
    let face=vec3f(.998,.675,.425)+.246*near_sun;
    let radiance=mix(shade,face,.82*exposed)+vec3f(.297,.185,.098)*lining*(.44+near_sun);
    return mix(field,radiance,slope*fraction);
}
fn accumulate(ix:vec2i,x:vec3f,alpha:f32,s:vec4f)->vec4f {
    // Ping-pong resolves the old and new Negative to distinct textures.
    // The first tap always begins a new exposure, including after seek.
    var sum=vec4f(x,alpha);
    if s.x>1. {sum+=textureLoad(Negative,ix,0);}
    if s.x==s.y {sum/=s.y;}
    return sum;
}
fn section_pair(tick:u32,angle:f32)->f32 {
    let j=min(239u,u32(angle));
    let k=(j+1u)%240u;
    let a=RimTrace[tick*60u+j/4u][j%4u];
    let b=RimTrace[tick*60u+k/4u][k%4u];
    return mix(a,b,fract(angle));
}
fn rim_trace(uv:vec2f)->vec4f {
    let time=312.*uv.x;
    let tick=min(311u,u32(time));
    let angle=240.*fract(uv.y+.5+rest_valves().z/6.2831853);
    let h=mix(section_pair(tick,angle),section_pair(tick+1u,angle),fract(time));
    let ink=vec3f(.014,.009,.007);
    let ochre=mix(vec3f(.092,.022,.016),vec3f(.81,.178,.041),smoothstep(3.1,12.,h));
    let sun=mix(ochre,vec3f(1.,.78,.34),smoothstep(11.,18.,h));
    let line=1.-smoothstep(.04,.35,abs(h-3.1));
    let grid=1.-smoothstep(.002,.017,abs(fract(time/24.+.5)-.5));
    let bed=mix(ink,sun,smoothstep(3.,3.2,h));
    return vec4f(mix(bed,vec3f(.95,.76,.39),.84*line+.058*grid),1.);
}
fn impression(uv:vec2f,t:f32)->vec4f {
    let domain={{DOMAIN}}();
    let xz=BITE+(uv-.5)*vec2f(42.,30.);
    let q=vec2f(31.5,23.5)+(xz-domain.xy)/domain.z;
    let ij=vec2u(clamp(round(q),vec2f(0),vec2f(63,47)));
    let k=ij.x+64u*ij.y+3072u*u32(round(24.*t));
    let pressure=f32(Pressure[k])/(8192.*domain.z*domain.z);
    let change=f32(bitcast<i32>(ForcedGrid[k].y))/65536.;
    let base=mix(vec3f(.064,.048,.041),vec3f(.98,.36,.089),1.-exp(-1.5*pressure));
    let tint=select(vec3f(1.,.85,.58),vec3f(.2,.67,.86),change<0.);
    let lines=abs(fract(q+.5)-.5);
    let tile_light=.029*(1.-smoothstep(.47,.5,max(lines.x,lines.y)));
    return vec4f(mix(base,tint,1.-exp(-3.5*abs(change)))+tile_light,1.);
}
@fragment fn print_plate(@builtin(position) p:vec4f)->@location(0) vec4f {
    let ix=vec2i(p.xy);
    // An untouched colour pixel still holds the previous view. The depth
    // attachment clears to one and owns the current-frame coverage test.
    let z=textureLoad(Z,ix,0);
    let src=textureLoad(Plate,ix,0);
    let resolution=vec2f(frame.size.xy);
    let uv=p.xy/resolution;
    if {{MODE}}()>=81. && {{MODE}}()<=86. {return pull_print(ix,p.xy,u32(round({{MODE}}())));}
    if {{MODE}}()==56. {return rim_trace(uv);}
    if {{MODE}}()>=20. && {{MODE}}()<23. {
        let sample=ProbeHits[probe_index(vec2u(ix))];
        if {{MODE}}()==21. {
            let difference=abs(sample.hit.x-sample.sight.w);
            let miss=sample.hit.w==0.;
            let absent=sample.sight.w<0.;
            if miss!=absent {return vec4f(1.,.087,.016,1.);}
            if miss {return vec4f(.018,.013,.011,1.);}
            let relative=difference/max(1.,sample.hit.x);
            let value=mix(vec3f(.062,.146,.155),vec3f(1.,.61,.062),smoothstep(.00005,.0005,relative));
            return vec4f(value,1.);
        }
        if {{MODE}}()==22. {return vec4f(vec3f(sample.light.w),1.);}
        return vec4f(sample.light.rgb,1.);
    }
    if {{MODE}}()!=0. {
        if {{MODE}}()==74. {return vec4f(select(vec3f(.043,.047,.055),src.xyz,z<1.),1);}
        let backdrop=vec3f(.30,.29,.27)*(.55+.6*uv.y);
        if {{MODE}}()==42. || {{MODE}}()>=47. && {{MODE}}()<=51. || {{MODE}}()>=61. {
            return vec4f(select(vec3f(0),src.xyz,z<1.),1);
        }
        return vec4f(select(backdrop,src.xyz,z<1.),1);
    }
    let taps={{INTEGRATION}}();
    if {{RIG}}().x>0. {
        let backdrop=vec3f(.16,.17,.18)*(.92+.2*uv.y);
        let e=accumulate(ix,select(backdrop,src.xyz,z<1.),1.,taps);
        if taps.x<taps.y {return e;}
        return vec4f(develop_linear(e.rgb),1.);
    }
    let c=camera();
    let offset=(uv-.5)*vec2f(resolution.x/resolution.y,-1.);
    let ray=camera_ray(c,offset);
    let eye=camera_origin(c);
    let distance_m=camera_range(c,z,ray);
    let t=event_time();
    let st=stage_settings();
    let clouds={{CLOUDS}}();
    if clouds.w==13. {return impression(uv,t);}
    // A calibrated slice through the approaching clouds. Preserve the
    // inverse for the third component so empty space prints black.
    if clouds.w>=9.5 && clouds.w<11.5 {
        let location=vec3f(-31.5+(uv.x-.5)*42.,.58,1.1+(uv.y-.5)*26.);
        if clouds.w<10.5 {
            let total=light_at(location);
            // Commit to a code before the final sRGB conversion. A
            // fractional code at the swapchain can dither by 0.844.
            let code=round(255.*vec3f(total.xy/(total.xy+.125),1.-total.z));
            return vec4f(code/255.,1.);
        }
        let a=sample_cloud(location,0u);
        let b=sample_cloud(location,1u);
        let density=vec2f(a.x,b.x);
        let weight=density/(density+.036);
        return vec4f(.019+.96*weight.x,.014+.61*weight.y,.01+.93*weight.y,1.);
    }
    let load={{WIND}}().y*st.y*st.z;
    var drift=0.;
    if load>0. {drift=load*crest_dust(eye,ray,distance_m,select(t,min(53.,frame.eye.w),frame.eye.w>13. && st.x>.5),{{COUNTRY}}(),{{WEATHER}}().xy);}
    let deposit=textureLoad(GrainLayer,ix,0);
    let denom=max(1e-7,deposit.w);
    let grain_alpha=1.-exp(-deposit.w);
    let grain_distance=100.*deposit.z/denom;
    let grain_colour=incident((deposit.x*vec3f(.223,.078,.026)+deposit.y*vec3f(1.38,.74,.289))/denom);
    switch u32(round(clouds.w)){
        case 4u:{return vec4f(vec3f(grain_alpha),1.);}
        case 5u:{return vec4f(grain_alpha*mix(vec3f(.99,.58,.23),vec3f(.22,.44,.74),smoothstep(.66,1.46,grain_distance/(c.focal*c.h))),1.);}
        case 12u,15u,16u,17u,20u,21u,22u,24u:{
            let backing=select(vec3f(.021,.016,.015),.127*src.rgb,z<1.);
            return vec4f(mix(backing,deposit.xyz/denom,1.-exp(-select(4.,16.,clouds.w==20.)*deposit.w)),1.);
        }
        case 14u:{
            let backing=select(vec3f(.021,.016,.015),.13*src.rgb,z<1.);
            return vec4f(mix(backing,vec3f(1.,.71,.32),1.-exp(-190.*deposit.w)),1.);
        }
        case 19u:{return vec4f(grain_alpha*vec3f(1.,.654,.163),1.);}
        case 6u,18u:{
            let packed=min(65534u,u32(round(65535.*deposit.w/(.33+deposit.w))));
            return vec4f(vec2f(f32(packed&255u),f32(packed>>8u))/255.,0.,1.);
        }
        case 7u:{
            let code=min(65534u,u32(round(65535.*drift/(.5+drift))));
            return vec4f(vec2f(f32(code&255u),f32(code>>8u))/255.,0.,1.);
        }
        default:{}
    }
    let film={{FILM}}();
    let grain=rnd(u32(p.x)+frame.size.x*u32(p.y))-.5;
    let falloff=length(uv-.5);
    let fleck=grain3(vec3f(ray*vec3f(8.,26.,8.)+vec3f(0,0,.033*t)));
    let veil=grain3(ray*vec3f(17.,61.,17.)+vec3f(-.087*t,0,1.7));
    let air=1.-smoothstep(.008,.34,ray.y+.035*(fleck-.5)+.011*(veil-.5));
    let high=mix(vec3f(.642,.362,.264),vec3f(.89,.811,.675),air);
    let sun=pow(max(0.,dot(ray,key())),6.);
    if clouds.w==23. {
        let deck={{DECK}}();
        let through=stratus_beam(eye,ray,deck,{{DRIFT}}(frame.eye.w));
        let base=vec3f(.123,.067,.057);
        return vec4f(mix(base,vec3f(.97,.795,.45),through)*select(.4,1.,z>=1.),1.);
    }
    let clear=high+.19*sun+.085*(fleck-.5)+.027*(veil-.5);
    let sky=air_light(high_sky(eye,ray,clear,1./(c.focal*resolution.y)));
    var c0=sky;
    if z<1. {
        // Alpha measures exposure to the outdoor atmosphere. A view down
        // the gullet should not integrate sky into an enclosed cavity.
        let fog=src.a*(1.-exp(-st.z*(max(0.,distance_m-c.h*(c.focal+.02))/{{COUNTRY}}().w)));
        // Veiling light ends at the surface. The sharp disk and the
        // cloud deck are behind it, even beyond the plane of focus.
        c0=mix(incident(src.xyz),air_light(clear),fog);
    }
    var over_grains=grain_colour;
    if st.y>0. && st.z>0. {
        let dust_key={{DUST_KEY}}();
        let settings=layer_settings();
        let have_low=settings.x>0.;
        let transport=select(0.,{{DUST_CONTROLS}}().w,{{AIR_MODE}}()>.5);
        let active_event=st.x>.5 && t>.94 && t<spray_end({{INTAKE}}().x)+.5;
        let flow={{FLOW}}();
        let box=fine_box();
        let wrap=active_event && flow.x>=.5 && flow.y>0. && (t<6.68 || diving());
        let fold=fold_motion();
        let fit=transport>0. && wrap && box.w>0.;
        var begin=max(0.,dot(c.aim-eye,ray)-60.);
        var end=min(distance_m,begin+120.);
        var bottom=select(-8.,-9.,have_low);
        var top=select(55.,87.,dust_key>0.);
        if have_low || fit {
            var lower=LOW_MIN;
            var upper=vec3f(90,select(56.,88.,dust_key>0.),94);
            if fit {
                // The receiving vent moves beyond the low grid. Enclose the
                // folded support used for solar rays, including grazing views.
                let pad=vec3f(2.85*fold.w);
                lower=min(lower,box.xyz-box.w*vec3f(80,0,80)-pad);
                upper=max(upper,box.xyz+box.w*vec3f(80,128,80)+pad);
                bottom=lower.y;
                top=upper.y;
            }
            let inv=1./select(ray,vec3f(1.e-9),abs(ray)<vec3f(1.e-9));
            let a=(lower-eye)*inv;
            let b=(upper-eye)*inv;
            let lo=min(a,b);
            let hi=max(a,b);
            begin=max(0.,max(lo.x,max(lo.y,lo.z)));
            end=min(distance_m,min(hi.x,min(hi.y,hi.z)));
        }
        let shedding={{CAPTURE}}().y>0. && !diving() && st.x>.5 && frame.eye.w>10.9;
        let has_grains=clouds.x>0. && (shedding || (active_event && t<spray_end({{INTAKE}}().x)));
        let local=!diving() && has_grains && t>=7.03 && t<=select(10.84,12.44,{{INTAKE}}().x>0.);
        var steps=select(select(40u,72u,has_grains),116u,local);
        if have_low && !local {
            steps=max(steps,min(134u,u32(ceil(max(0.,end-begin)/1.7))));
        }
        let fray={{FRAY}}();
        if wrap {steps=max(steps,min(328u,u32(ceil(max(0.,end-begin)/mix(.86,.57,fray)))));}
        if wrap && dust_key>0. {steps=max(steps,min(480u,u32(ceil(max(0.,end-begin)/.41))));}
        if wrap && fold.w>0. {steps=max(steps,min(820u,u32(ceil(max(0.,end-begin)/.255))));}
        let wide=max(0.,end-begin)/f32(steps);
        let centre=dot(vec3f(-31.5,6.11,1.1)-eye,ray);
        let near=clamp(centre-14.,begin,max(begin,end));
        let far=clamp(centre+14.,near,max(near,end));
        var scattered=vec3f(0);
        var tr=1.;
        var beams=vec2f(0);
        let forward=pow(saturate(.5+.5*dot(ray,key())),6.);
        let illumination=vec3f(.87,.584,.317)+clouds.z*vec3f(.31,.30,.257)*forward;
        let occluded=vec3f(.465,.238,.134)+.088*clouds.z*forward;
        let g=settings.z;
        let d=max(.001,1.+g*g-2.*g*dot(ray,key()));
        let phase=(1.-g*g)/(4.*d*sqrt(d));
        let sunlight=vec3f(2.97,2.23,1.51);
        let direct=sunlight*phase;
        let ambient=vec3f(.181,.107,.061);
        let albedo=vec3f(.86,.64,.367);
        // Angular weights are constant along a camera ray. The fourth
        // channel carries a broad beam or the measured diffuse return.
        let shaft=pow(saturate(.5+.5*dot(ray,key())),3.);
        var dust_sun=vec3f(3.62,1.82,.81)*(.514+.977*shaft);
        var dust_sky=vec3f(.21,.29,.455);
        var dust_return=vec3f(.83,.46,.235);
        if {{AIR_MODE}}()>.5 {
            dust_sun=vec3f(2.73,1.71,.91)*(.46+1.12*shaft);
            dust_sky=vec3f(.26,.32,.47);
            dust_return=vec3f(1.16,.64,.30);
            let pearl={{PEARL}}();
            if pearl>0. {
                // Split the key equally between isotropic and forward
                // scattering. ((1+cos theta)/2)^3 averages 1/4 over the
                // sphere, so the new angular factor has unit mean.
                dust_sun=mix(dust_sun,sunlight*(.5+2.*shaft),pearl);
                // Pale grains pass the solar colour on the first event.
                // Ochre absorption warms the return against the red sky.
                dust_sky=mix(dust_sky,vec3f(.354,.188,.226),pearl);
                dust_return=mix(dust_return,sunlight*vec3f(.58,.43,.34),pearl);
            }
            if transport>0. {
                // Broaden the pale lobe while preserving its angular integral.
                // The sky stays cooler than sunlight filtered through ochre.
                let isotropic=.62+.24*pearl;
                let angular=isotropic+4.*(1.-isotropic)*shaft;
                let sand=mix(albedo,vec3f(1.,.99,.85),pearl);
                dust_sun=mix(dust_sun,sunlight*sand*angular,transport);
                dust_sky=mix(dust_sky,vec3f(.236,.176,.228),transport);
                dust_return=mix(dust_return,sunlight*vec3f(.46,.318,.19),transport);
            }
        }
        // The sun-aligned volume is affine along this eye ray.
        let is_intake={{VOLUME_SHARE}}()>0. && frame.eye.w<6.625;
        let q0=sand_cell(eye);
        let qd=(sand_cell(eye+32.*ray)-q0)/32.;
        var integrated=vec3f(0);
        let position=select(.5+.73*grain,fract(.5+grain+.618033989*(taps.x-1.)),have_low);
        for(var j=0u;j<steps;j++){
            var step_m=wide;
            var start=begin+wide*f32(j);
            if local {
                if j<14u {
                    step_m=(near-begin)/14.;
                    start=begin+f32(j)*step_m;
                }else if j<102u {
                    step_m=(far-near)/88.;
                    start=near+f32(j-14u)*step_m;
                }else{
                    step_m=(end-far)/14.;
                    start=far+f32(j-102u)*step_m;
                }
            }
            if step_m<=0. {continue;}
            let loc=eye+ray*(start+position*step_m);
            if loc.y>top || loc.y<bottom {continue;}
            var haze=vec2f(0);
            if loc.y<24. {
                if !have_low {
                    let mist=.056*exp(-.061*loc.y*loc.y-.00113*dot(loc.xz,loc.xz));
                    haze.x=mist*(.61+.75*grain3(.24*loc));
                }
                if active_event && !wrap && !leaping() {haze+=powder(loc,t)*mix(vec2f(1.),vec2f(.54,.083),clouds.x);}
            }
            var low=vec3f(0);
            if have_low && loc.y<28. {low=low_field(loc);}
            var suspended=vec2f(0);
            var beam=1.;
            if has_grains {
                let airborne=light_at(loc);
                suspended=clouds.x*airborne.xy;
                beam=mix(1.,airborne.z,clouds.x);
            }
            var fine=vec4f(0.);
            if wrap {fine=entrained(loc,box,fold);}
            var incoming=vec4f(0.);
            if is_intake {
                // Grain charges already contain st.z, whereas the
                // atmospheric solver applies it after sampling.
                incoming=intake_sample(q0+qd*(start+position*step_m),dot(ray,key()))/st.z;
            }
            // The fine atmosphere is smooth over one step. A packed
            // layer can stop nearly all the light inside it. Integrate
            // the two together in travel order. Subdivide occupied
            // mineral intervals uniformly. Varying the count with the
            // jittered first density biased the leading edge of a sheet.
            let parts=select(1u,4u,incoming.w>0.);
            let ds=step_m/f32(parts);
            for(var sub=0u;sub<parts;sub++){
                if parts>1u {
                    let s=start+(f32(sub)+position)*ds;
                    incoming=intake_sample(q0+qd*s,dot(ray,key()))/st.z;
                }
                let extinction=haze.x+haze.y+suspended.x+low.x+fine.x+incoming.w;
                if extinction<.00001 {continue;}
                let amount=1.-exp(-extinction*ds*st.z);
                let bright=vec3f(.94,.71,.46)+.08*sun;
                let umber=mix(vec3f(.52,.284,.145),vec3f(.93,.66,.36),saturate(.32+.046*loc.y+.026*loc.x));
                let source=occluded*suspended.x+(illumination-occluded)*suspended.y
                    +fine.y*illumination+.44*fine.z*occluded+.54*fine.w*occluded;
                var inscatter=air_light((haze.x*bright+haze.y*umber+source)/extinction);
                if have_low {
                    let lit=low.y*beam+suspended.y+.59*(haze.x+haze.y);
                    inscatter=albedo*(ambient+direct*lit/extinction);
                    if wrap {
                        let fill=vec3f(.217,.109,.052)*fine.z+vec3f(.113,.046,.016)*fine.w;
                        let spark=vec3f(1.32)+fray*vec3f(1.31,.861,.55);
                        if dust_key>0. {
                            // Each term already includes density and visibility.
                            let scattered_fine=dust_key*(dust_sun*fine.y+dust_sky*fine.z+dust_return*fine.w);
                            inscatter+=(scattered_fine-albedo*ambient*fine.x)/extinction;
                        }else{
                            inscatter+=(fill+albedo*(direct*spark*fine.y*beam-ambient*fine.x))/extinction;
                        }
                    }
                    integrated+=tr*amount*vec3f(low.x,low.y*beam,low.x-low.y*beam)/extinction;
                }
                if incoming.w>0. {
                    // The low solve added ambient to the entire mixture.
                    // Replace its share on the intake by the full spectral
                    // source from the same column that shadowed the teeth.
                    if have_low {
                        inscatter+=(incoming.xyz-albedo*ambient*incoming.w)/extinction;
                    }else{
                        inscatter+=incoming.xyz/extinction;
                    }
                }
                // Save the integral only as far as the transparent grains.
                // Splitting the hit step avoids a visible jump on a long pan.
                let partial=clamp(grain_distance-(start+f32(sub)*ds),0.,ds);
                if partial>0. {
                    let fraction=select(1.-exp(-extinction*partial*st.z),amount,partial>=ds);
                    over_grains=scattered+tr*(fraction*inscatter+(1.-fraction)*grain_colour);
                }
                scattered+=tr*amount*inscatter;
                beams+=tr*amount*suspended/extinction;
                tr*=1.-amount;
                if tr<.002 {break;}
            }
            if tr<.002 {break;}
        }
        switch u32(round(clouds.w)){
            case 1u:{return vec4f(scattered,1.);}
            case 2u:{return vec4f(vec3f(beams.x),1.);}
            case 3u:{return vec4f(beams.y,beams.x*.73,beams.x-beams.y,1.);}
            case 8u:{return vec4f(integrated,1.);}
            case 9u:{return vec4f(1.-tr,integrated.x,beams.x,1.);}
            default:{}
        }
        c0=tr*c0+scattered;
    }
    c0=mix(c0,over_grains,grain_alpha);
    // The drift lies on the camera side of the two vents in the wide
    // compositions. The depth limit keeps it off an intervening surface.
    let low_sun=saturate(.35+1.3*key().y+.43*sun);
    let lift=mix(vec3f(.77,.426,.21),vec3f(1.065,.826,.506),low_sun);
    c0=mix(c0,air_light(lift),1.-exp(-drift));
    let scan=accumulate(ix,c0,select(0.,1.,z<1.),taps);
    if taps.x<taps.y {return scan;}
    c0=scan.rgb;
    if {{LINEAR}}()>.5 {c0=develop_linear(scan.rgb);}
    let vignette=1.-.19*falloff*falloff;
    let exposed=saturate(c0*vignette);
    let value=dot(exposed,vec3f(.25,.65,.10));
    let gradient=vec2f(dpdx(value),dpdy(value));
    var display=mix(exposed,develop(exposed),film.z);
    // The first seven papers kept red separately. The later cubes
    // already contain both dyes, including in their external files.
    let red=exposed.r-exposed.g;
    display+=vec3f(.16,-.052,-.022)*smoothstep(.19,.58,red)*select(film.z,0.,round(film.x)==5. || round(film.x)>6.);
    let edition=round({{INK}}());
    let coverage=scan.w;
    if edition==1. || edition==2. {display=drypoint(display,offset,gradient,coverage,edition);}
    return vec4f(display,coverage);
}
