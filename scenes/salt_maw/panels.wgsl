@group(1) @binding(3) var<storage,read> LayerLight:array<vec4f>;
fn layer_settings()->vec4f{return {{LAYER}}();}
{{BOX}}
{{LOW}}
fn plume()->vec4f {return {{PLUME}}();}
fn outer_cloud()->vec4f {return {{OUTER}}(frame.eye.w);}
{{GRID}}
struct Node { pos:vec4f, uv:vec4f }
struct Panel { position:vec4f, axis:vec4f, albedo:vec4f, source:vec4f }
@group(1) @binding(0) var<storage,read_write> Panels:array<Panel>;
@group(1) @binding(1) var<storage,read> Shell:array<Node>;
@group(1) @binding(2) var<storage,read> HazeField:array<vec2u>;
@group(3) @binding(0) var SunMap:texture_depth_2d;
fn rest_valves()->vec4f{return {{VALVES}}();}
fn stage_settings()->vec4f{return {{STAGE}}();}
fn stop_settings()->vec4f{return {{STOPS}}();}
{{SCORE}}
{{SUN}}
{{NOISE}}
{{UPPER}}
{{VOLUME}}
@group(1) @binding(4) var<storage,read> AirFrame:array<vec4f>;
@group(1) @binding(5) var<storage,read> FineDust:array<f32>;
{{FINE_FOLD}}
{{DEPTH}}
fn point(x:u32,y:u32)->vec3f {return Shell[241u*y+x].pos.xyz;}
struct Footprint { p:vec3f, n:vec3f, area:f32 }
fn panel_at(x:u32,y:u32)->Footprint {
    let u=point((x+2u)%240u,y)-point((x+238u)%240u,y);
    let v=point(x,y+2u)-point(x,y-2u);
    let a=cross(v,u);
    let size=length(a);
    return Footprint(point(x,y),a/max(size,1.e-7),size);
}
fn reached(f:Footprint)->f32 {
    let facing=max(0.,dot(f.n,key()));
    if facing<=0. {return 0.;}
    let q=key_clip(f.p+.097*f.n);
    var vis=1.;
    if max(abs(q.x),abs(q.y))<.98 {
        let st=(vec2f(.5,-.5)*q.xy+.5)*vec2f(textureDimensions(SunMap));
        vis=0.;
        for(var j=-1;j<=1;j++){
            for(var k=-1;k<=1;k++){
                let d=1.81*vec2f(f32(j),f32(k));
                vis+=step(q.z-.00034,textureLoad(SunMap,vec2i(st+d),0))/9.;
            }
        }
    }
    return vis*facing*dust_visibility(f.p,key(),mix(1.,light_at(f.p).z,{{CLOUDS}}().x))*floor_transmittance(f.p)*high_beam(f.p);
}
@compute @workgroup_size(64) fn expose(@builtin(global_invocation_id) id:vec3u){
    let i=id.x;
    let x=4u*(i%60u);
    let y=408u+4u*(i/60u);
    let inside=panel_at(x,y);
    // The two charts advance by 0.16875 m and 0.16 m in opposite
    // directions before the same cleft warp. Match those coordinates,
    // not the indices. The lip itself is a sixteen-row half circle.
    let mate=select(400.-1.0546875*(f32(y)-416.),816.-f32(y),y<=416u);
    let j=u32(floor(mate));
    let a=panel_at(x,j);
    let b=panel_at(x,j+1u);
    let h=fract(mate);
    let exterior=mix(a.p,b.p,h);
    let n=mix(a.n,b.n,h);
    let path=length(exterior-inside.p)/(.49+.51*max(0.,dot(n,key())));
    let incident=reached(inside);
    let outside=mix(reached(a),reached(b),h);
    let thickness=clamp(path,.26,12.);
    let trans=outside*exp(-{{LIGHTING}}().y*thickness*vec3f(1.,2.39,3.78));
    let depth=Shell[241u*y+x].uv.z;
    let albedo=mix(vec3f(.487,.129,.048),vec3f(.229,.042,.023),smoothstep(0.,9.,depth));
    let emitted=albedo*incident+vec3f(.83,.52,.36)*trans;
    Panels[i]=Panel(vec4f(inside.p,inside.area),vec4f(inside.n,thickness),vec4f(albedo,incident),vec4f(emitted,trans.x));
}
