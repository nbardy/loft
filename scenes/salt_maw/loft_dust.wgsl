struct Node { pos:vec4f, uv:vec4f }
@group(1) @binding(0) var<storage,read_write> FloorDust:array<f32>;
@group(1) @binding(1) var<storage,read> Shell:array<Node>;
{{BOX}}
{{BED}}
{{NOISE}}
@compute @workgroup_size(64) fn atmosphere(@builtin(global_invocation_id) id:vec3u){
    let settings={{LAYER}}();
    if id.x>=14336u || settings.x<=0. {return;}
    let column=vec3i(i32(id.x%128u),0,i32(id.x/128u));
    let centre=low_point(column);
    let ground=triangle_height(centre.xz);
    let h=settings.y;
    let edge=min(vec2f(column.xz)+.5,vec2f(LOW_CELLS.xz-column.xz)-.5);
    let taper=smoothstep(0.,6.,min(edge.x,edge.y));
    let t=select(6.,clamp(frame.eye.w,0.,13.),{{STAGE}}().x>.5);
    let wind={{WEATHER}}().xy;
    let along=select(vec2f(1.,0.),wind/max(.001,length(wind)),length(wind)>.001);
    let forward=dot(centre.xz-wind*t,along);
    let side=dot(centre.xz,vec2f(-along.y,along.x));
    let curl=grain3(vec3f(centre.xz*.051,3.4+.12*t))-.5;
    for(var y=0;y<24;y++){
        let lo=LOW_MIN.y+LOW_PITCH*f32(y)-ground;
        let first=max(0.,lo);
        let last=max(0.,lo+LOW_PITCH);
        let depth=h*(exp(-first/h)-exp(-last/h));
        var concentration=depth*(taper/(LOW_PITCH*settings.x));
        if concentration>0. && settings.w>0. {
            let z=first/4.4;
            let streak=grain3(vec3f(.059*forward,.273*side+2.12*curl,z+.54*curl));
            let fold=grain3(vec3f(.116*forward,.19*side-.81*curl,5.37+.54*z));
            let modulation=.92*(streak-.5)+.83*(fold-.5)+.48*curl;
            concentration*=max(.02,1.+settings.w*modulation);
        }
        FloorDust[low_index(column+vec3i(0,y,0))]=concentration;
    }
}
