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
struct Grain { @builtin(position) clip:vec4f,@location(0) tone:vec3f,@location(1) xy:vec2f }
fn hidden()->Grain {return Grain(vec4f(2,2,2,1),vec3f(0),vec2f(0));}
@vertex fn scatter(@builtin(vertex_index) idx:u32)->Grain {
    let st=stage_settings();
    let t=event_time();
    if st.x==0. || st.y==0. || st.w==0. || {{MODE}}()!=0. {return hidden();}
    let i=idx/6u;
    let k=hash_u(i);
    let r=vec4f(rnd(k),rnd(k+1u),rnd(k+2u),rnd(k+3u));
    let h=vec4f(rnd(k+4u),rnd(k+5u),rnd(k+6u),rnd(k+7u));
    let bundle=rnd(i/83u)*6.2831853;
    let a=bundle+.087*(r.x-.5);
    let d=vec2f(cos(a),sin(a));
    var p=vec3f(0);
    var q=vec3f(0);
    var scale=.014+.039*h.x*h.x;
    let plume=sector(a);
    // Reuse the full sample budget. The last possible outbound grain has
    // already landed before the first one can enter the mouth.
    if t<6.99 {
        let start=1.+1.28*(.37*r.y+.63*rnd(735u+i/83u));
        let age=t-start;
        if age<0. || age>4.4 {return hidden();}
        let rad=4.5+3.5*r.z;
        let orig=vec3f(rad*d.x,bed(rad*d,start),rad*d.y);
        let forces=climate();
        let speed=(3.3+6.9*(.23*r.w+.77*rnd(416u+i/83u)))*mix(1.,forces.z,bed_mix());
        let drift=vec3f(forces.x,0,forces.y)*bed_mix();
        let launch=vec3f(d.x*speed,5.1+4.8*h.y+10.*plume,d.y*speed);
        p=ballistic_grain(orig,launch,age)+drift*wind_time(age);
        q=ballistic_grain(orig,launch,age-.012)+drift*wind_time(age-.012);
        if p.y<bed(p.xz,t) {return hidden();}
        scale*=mix(.55,1.38,plume);
    }else{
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
        scale*=1.22-.61*u;
    }
    let c=camera();
    let offset=array(vec2f(-1,-1),vec2f(1,-1),vec2f(-1,1),vec2f(-1,1),vec2f(1,-1),vec2f(1,1))[idx%6u];
    let delta=p-q;
    let along=vec2f(dot(c.right,delta),dot(c.up,delta));
    let unit=normalize(along+vec2f(.00001));
    let local=unit*offset.x*(scale*st.w+.42*length(along))+vec2f(-unit.y,unit.x)*offset.y*scale*st.w;
    let pos=project(p+local.x*c.right+local.y*c.up);
    let color=vec3f(1.12,.51,.16)*(.26+.96*h.w)*(.72+.25*d.x);
    return Grain(pos,color,offset);
}
@fragment fn grain_color(g:Grain)->@location(0) vec4f {
    if dot(g.xy,g.xy)>1. {discard;}
    return vec4f(g.tone,1);
}
