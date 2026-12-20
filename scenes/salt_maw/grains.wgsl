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
{{VOLUME}}
@group(3) @binding(0) var SunMap:texture_depth_2d;
@group(3) @binding(1) var Z:texture_depth_2d;
struct Grain { @builtin(position) clip:vec4f,@location(0) dose:vec4f,@location(1) xy:vec2f }
fn hidden()->Grain {return Grain(vec4f(2,2,2,1),vec4f(0),vec2f(0));}
fn sunlight(p:vec3f)->f32 {
    let s=key_clip(p);
    if max(abs(s.x),abs(s.y))>.99 {return 1.;}
    let xy=vec2i((s.xy*vec2f(.5,-.5)+.5)*vec2f(textureDimensions(SunMap)));
    return step(s.z-.0004,textureLoad(SunMap,xy,0));
}
@vertex fn scatter(@builtin(vertex_index) idx:u32)->Grain {
    let st=stage_settings();
    let mote=AirGrains[idx/6u];
    if mote.p.w<=0. || st.w<=0. || {{MODE}}()!=0. {return hidden();}
    let delta=mote.d.xyz;
    let p=mote.p.xyz-.5*delta;
    let weight={{CLOUDS}}().x;
    let c=camera();
    let relative=p-camera_origin(c);
    let depth=-dot(relative,c.back);
    if depth<c.near {return hidden();}
    var radius=.64*mote.p.w*mix(1.,.77,weight)*st.w;
    var area=plume().y*radius*radius;
    var pale=mote.d.w;
    let i=idx/6u;
    if {{CLOUDS}}().w==14. && i<147456u {return hidden();}
    if i<98304u && Flights[i].record.z>=4. {
        let m=Flights[i].record.y*(1360./393216.);
        // Detached dust contributes its entire weight to the volume.
        // A second resolved footprint would turn talc back into grit.
        let fine=select({{SHEET}}().w,1.,Flights[i].record.z==5.);
        let resolved=m*(1.-weight*fine);
        if resolved<=0. {return hidden();}
        radius=select(.046+.057*pale,.031+.036*pale,Flights[i].record.z==6.)*sqrt(st.w);
        // The elliptical footprint ends at radius three. Its projected
        // integral must stay fixed as the shutter stretches the grain.
        area=resolved*{{CLOUDS}}().y*st.z*st.w*(plume().y/1.34)/6.2133854;
        pale*=.73;
    }
    let debug={{CLOUDS}}().w;
    var route=vec4f(0);
    if i>=98304u && i<147456u {route=Passage[i-98304u];}
    if debug>=15. && route.x<=0. {return hidden();}
    if route.x>0. {
        let share=mix(1.,{{INTAKE}}().w,weight);
        let uptake=smoothstep(6.84,7.34,event_time());
        let extinction={{CLOUDS}}().y*mix(1.,{{CURRENT}}().w,uptake);
        if share<=0. && debug<15. {return hidden();}
        radius=(.031+.052*pale)*sqrt(st.w);
        area=(780./49152.)*share*extinction*st.z*st.w*(plume().y/1.34)/6.2133854;
        if debug>=15. {area=.0037;}
    }
    let pixel=.45*depth/(c.focal*f32(frame.size.y));
    let offset=array(vec2f(-1,-1),vec2f(1,-1),vec2f(-1,1),vec2f(-1,1),vec2f(1,-1),vec2f(1,1))[idx%6u];
    // Project the secant through the perspective divide as well. A
    // grain moving along the optical axis at the margin still streaks.
    let shift=delta+relative*dot(c.back,delta)/depth;
    let along=vec2f(dot(c.right,shift),dot(c.up,shift));
    let unit=select(vec2f(1,0),along*inverseSqrt(max(1e-12,dot(along,along))),dot(along,along)>1e-12);
    let transverse=vec2f(-unit.y,unit.x);
    let footprint=sqrt(vec2f(radius*radius+pixel*pixel)+vec2f(dot(along,along)/12.,0));
    let local=3.*(unit*offset.x*footprint.x+transverse*offset.y*footprint.y);
    let pos=project(p+local.x*c.right+local.y*c.up);
    let light=sunlight(p)*mix(1.,light_at(p).z,weight)*floor_transmittance(p);
    let current=select(0.,1.,!diving() && {{CURRENT}}().x>.5 && i>=98304u && i<147456u);
    let gleam=current*plume().z*(.21+.67*pow(saturate(.5-.5*dot(c.back,key())),6.))*pow(saturate(pale-.18),3.);
    let tau=area/(footprint.x*footprint.y);
    let dose=vec4f(pale*(1.-light),pale*light+gleam,length(relative)*.01,1.)*tau;
    if debug>=15. {
        var pigment=array(vec3f(1.,.312,.05),vec3f(.41,.83,1.),vec3f(.91,.668,.247))[u32(route.x)-1u];
        if debug==16. {
            let inside=mix(vec3f(.23,.73,1.),vec3f(.73,.34,.895),smoothstep(0.,14.,-route.y));
            pigment=select(inside,vec3f(1.,.58,.14),route.z<1.);
        }
        return Grain(pos,vec4f(pigment,1.)*tau,offset*3.);
    }
    if {{CLOUDS}}().w==12. {
        if i<49152u || i>=98304u || Flights[i].record.z!=6. {return hidden();}
        let riding=frame.eye.w<Flights[i].start.w;
        return Grain(pos,vec4f(select(vec3f(1.,.39,.068),vec3f(.24,.78,1.),riding),1.)*tau,offset*3.);
    }
    return Grain(pos,dose,offset*3.);
}
@fragment fn grain_color(g:Grain)->@location(0) vec4f {
    let r2=dot(g.xy,g.xy);
    let view={{CLOUDS}}().w;
    let cutaway=view==15. || view==16.;
    if r2>9. || (!cutaway && g.clip.z>=textureLoad(Z,vec2i(g.clip.xy),0)) {discard;}
    return g.dose*exp(-.5*r2);
}
