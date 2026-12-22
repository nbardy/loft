// The wet and dry colour tracks each vertex. The lifting layer owns
// just one address at a seam and a fixed area on the resting sheet.
@group(1) @binding(0) var<storage,read_write> Harvest:array<vec4f>;
@group(1) @binding(1) var<storage,read> FlightStamp:array<vec4f>;
@group(1) @binding(2) var<storage,read> Touch:array<vec4u>;
@group(1) @binding(3) var<storage,read> BurrowSpine:array<BurrowStation>;
@group(1) @binding(4) var<storage,read> SpringLag:array<SpringSample>;
@group(1) @binding(5) var<storage,read> Tension:array<f32>;
{{TONGUE}}
{{RESIDENCE}}
{{TRANSFER}}
{{FANGS}}
@compute @workgroup_size(128) fn collect(@builtin(global_invocation_id) id:vec3u){
    let i=id.x;
    let changed=FlightStamp[9].x;
    if i==0u {Harvest[30720]=vec4f(changed,0,0,0);}
    if changed<.5 {return;}
    Harvest[i]=vec4f(0);
    let layer=FlightStamp[22];
    if layer.y<=0. || stage_settings().x<.5 || diving() {return;}
    let row=320u+i/240u;
    let col=i%240u;
    let index=241u*row+col;
    let mark=Touch[index];
    if all(mark==vec4u(0)){return;}
    var last=0u;
    var film=vec2f(0);
    var wet=vec2f(0);
    for(var j=0u;j<16u;j++){
        let value=(mark[j/4u]>>(8u*(j%4u)))&255u;
        film=film_step(film,12.*f32(value)/255.,.25,layer.z);
        if value>0u {wet=film;last=j;}
    }
    let tick=168u+6u*last;
    let pose=fitted_pose(tick+1u,f32(tick)/24.);
    let point=cast_vertex(index,pose).pos.xz;
    let cell=return_cell(point,{{DOMAIN}}());
    if cell<0 {return;}
    let v=select(.16,select(.66*3.14159265/16.,.16875,row>=416u),row>=400u);
    let volume=.2048*v*layer.y*.001*(wet.x+wet.y);
    let units=round(16777216.*volume);
    if units<1. {return;}
    Harvest[i]=vec4f(f32(3072*tick+u32(cell)),units,wet.x/(wet.x+wet.y),wet.x+wet.y);
}
