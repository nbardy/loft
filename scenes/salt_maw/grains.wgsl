{{PATH}}
{{NOISE}}
{{GRID}}
struct Mote { p:vec4f, d:vec4f }
fn arc_settings()->vec4f{return {{ARC}}(frame.eye.w);}
fn rest_valves()->vec4f{return {{VALVES}}();}
fn stage_settings()->vec4f{return {{STAGE}}();}
{{SCORE}}
@group(1) @binding(0) var<storage,read> BurrowSpine:array<BurrowStation>;
@group(1) @binding(1) var<storage,read> AirGrains:array<Mote>;
@group(1) @binding(2) var<storage,read> HazeField:array<vec2u>;
fn lens_settings()->vec4f{return {{LENS}}();}
fn stop_settings()->vec4f{return {{STOPS}}();}
{{CAMERA}}
{{VOLUME}}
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
    let mote=AirGrains[idx/6u];
    if mote.p.w<=0. || st.w<=0. || {{MODE}}()!=0. {return hidden();}
    let p=mote.p.xyz;
    let delta=mote.d.xyz;
    let weight={{CLOUDS}}().x;
    let scale=mote.p.w*mix(1.,.71,weight);
    let pale=mote.d.w;
    let c=camera();
    let offset=array(vec2f(-1,-1),vec2f(1,-1),vec2f(-1,1),vec2f(-1,1),vec2f(1,-1),vec2f(1,1))[idx%6u];
    let along=vec2f(dot(c.right,delta),dot(c.up,delta));
    let unit=normalize(along+vec2f(.00001));
    let local=unit*offset.x*(scale*st.w+.42*length(along))+vec2f(-unit.y,unit.x)*offset.y*scale*st.w;
    let pos=project(p+local.x*c.right+local.y*c.up);
    let light=sunlight(p)*mix(1.,light_at(p).z,weight);
    let current=select(0.,1.,{{CURRENT}}().x>.5 && idx/6u>=98304u);
    let gleam=current*(.19+.59*pow(saturate(.5-.5*dot(c.back,key())),6.))*pow(saturate(pale-.18),3.);
    let color=pale*mix(vec3f(.23,.083,.025),vec3f(1.14,.57,.21),light)+gleam*vec3f(1.,.61,.295);
    return Grain(pos,color,offset);
}
@fragment fn grain_color(g:Grain)->@location(0) vec4f {
    if dot(g.xy,g.xy)>1. {discard;}
    return vec4f(g.tone,1);
}
