{{PATH}}
@group(1) @binding(1) var<storage,read> BurrowSpine:array<BurrowStation>;
{{NOISE}}
@group(1) @binding(0) var<storage,read> SandHistory:array<vec2f>;
fn arc_settings()->vec4f{return {{ARC}}(frame.eye.w);}
fn rest_valves()->vec4f{return {{VALVES}}();}
fn lens_settings()->vec4f{return {{LENS}}();}
fn stop_settings()->vec4f{return {{STOPS}}();}
fn stage_settings()->vec4f{return {{STAGE}}();}
{{SCORE}}
{{CAMERA}}
@group(1) @binding(2) var<storage,read> SandPatch:array<vec2f>;
fn patch_domain()->vec4f {return {{DOMAIN}}();}
fn bed_mix()->f32 {return {{MIXING}}();}
fn climate()->vec4f {return {{WEATHER}}();}
{{SAMPLE}}
{{PATCH}}
{{DEPOSIT}}
{{TERRAIN}}
struct Ejection { start:vec4f, velocity:vec4f, record:vec4f }
@group(1) @binding(3) var<storage,read> Flights:array<Ejection>;
@group(3) @binding(0) var SunMap:texture_depth_2d;
struct Grain { @builtin(position) clip:vec4f,@location(0) tone:vec3f,@location(1) xy:vec2f }
fn hidden()->Grain {return Grain(vec4f(2,2,2,1),vec3f(0),vec2f(0));}
fn sunlight(p:vec3f)->f32 {
    let s=key_clip(p);
    if max(abs(s.x),abs(s.y))>.99 {return 1.;}
    let xy=vec2i((s.xy*vec2f(.5,-.5)+.5)*vec2f(textureDimensions(SunMap)));
    return step(s.z-.0004,textureLoad(SunMap,xy,0));
}
@vertex fn scatter(@builtin(vertex_index) idx:u32)->Grain {
    let st=stage_settings();
    let t=event_time();
    if st.x==0. || st.y==0. || st.w==0. || {{MODE}}()!=0. {return hidden();}
    let i=idx/6u;
    let k=hash_u(i);
    let r=vec4f(rnd(k),rnd(k+1u),rnd(k+2u),rnd(k+3u));
    let h=vec4f(rnd(k+4u),rnd(k+5u),rnd(k+6u),rnd(k+7u));
    var p=vec3f(0);
    var q=vec3f(0);
    var scale=.016+.041*h.x*h.x;
    var pale=.51+.57*h.w;
    if i<98304u {
        let f=Flights[i];
        let age=t-f.start.w;
        if age<0. || age>f.velocity.w {return hidden();}
        let wind=vec3f(climate().x,0,climate().y);
        p=ballistic_grain(f.start.xyz,f.velocity.xyz,age)+wind*wind_time(age);
        q=ballistic_grain(f.start.xyz,f.velocity.xyz,age-.014)+wind*wind_time(age-.014);
        if p.y<bed(p.xz,t) {return hidden();}
        scale*=select(.78,1.18,f.record.y>1.);
        pale*=.74+.42*r.y;
    }else{
        if t<7.03 || t>10.9 {return hidden();}
        let bundle=rnd(i/83u)*6.2831853;
        let a=bundle+.087*(r.x-.5);
        let d=vec2f(cos(a),sin(a));
        // A contracting stream begins on the bank. Its endpoint moves
        // with the jaw so that it actually crosses the near rim in depth.
        let start=7.03+2.68*(.44*r.y+.56*rnd(983u+i/83u));
        let u=(t-start)/(.67+.5*r.w);
        if u<0. || u>1. {return hidden();}
        let ar=arc_settings();
        let throat=burrow_frame(ar.x-3.);
        let end=throat.p+(throat.front*d.x+throat.across*d.y)*(1.4+2.*h.x);
        let xz=BITE+d*(8.3+5.6*h.z);
        let src=vec3f(xz.x,bed(xz,t),xz.y);
        let sink=vec3f(BITE.x+3.1*d.x,1.8+2.8*h.w,BITE.y+4.8*d.y);
        p=mix(mix(src,sink,u),mix(sink,end,u),u);
        p.y+=.5*sin(u*3.14159)*(r.z-.5);
        q=p-.027*mix(sink-src,end-sink,u);
        scale*=1.31-.67*u;
        pale*=.91+.23*d.x;
    }
    let c=camera();
    let offset=array(vec2f(-1,-1),vec2f(1,-1),vec2f(-1,1),vec2f(-1,1),vec2f(1,-1),vec2f(1,1))[idx%6u];
    let delta=p-q;
    let along=vec2f(dot(c.right,delta),dot(c.up,delta));
    let unit=normalize(along+vec2f(.00001));
    let local=unit*offset.x*(scale*st.w+.42*length(along))+vec2f(-unit.y,unit.x)*offset.y*scale*st.w;
    let pos=project(p+local.x*c.right+local.y*c.up);
    let light=sunlight(p);
    let color=pale*mix(vec3f(.23,.083,.025),vec3f(1.14,.57,.21),light);
    return Grain(pos,color,offset);
}
@fragment fn grain_color(g:Grain)->@location(0) vec4f {
    if dot(g.xy,g.xy)>1. {discard;}
    return vec4f(g.tone,1);
}
