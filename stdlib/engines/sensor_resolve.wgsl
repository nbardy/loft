// Finite entrance pupil and pixel response in linear light. The input stores
// post-atmosphere radiance and distance. Focus distance and pupil are metres.
@group(1) @binding(0) var SensorInput:texture_2d<f32>;
@vertex fn screen(@builtin(vertex_index) i:u32)->@builtin(position) vec4f {
    return vec4f(array<vec2f,3>(vec2f(-1,-1),vec2f(3,-1),vec2f(-1,3))[i],0,1);
}
@fragment fn expose(@builtin(position) pos:vec4f)->@location(0) vec4f {
    let p=vec2i(pos.xy);let hi=vec2i(frame.size.xy)-1;let c=textureLoad(SensorInput,p,0);
    if {{NORMAL}}u==1u {return vec4f(c.rgb,1);}
    let focus={{FOCUS}};let pupil={{PUPIL}};
    let scale=.5*f32(frame.size.y)/tan(.5*{{FOV}});
    let coc=min(3.0,pupil*scale*abs(1./focus-1./max(.1,c.w)));
    // Preserve in-focus detail on textured surfaces. At strong silhouettes
    // keep the broader pixel filter to integrate partially covered leaf edges.
    let variance=vec2f(.06,.30)+vec2f(.16,.17)*coc*coc;
    let a=exp(-.5/variance);let b=a*a*a*a;
    let weights=array<vec2f,5>(b,a,vec2f(1),a,b);
    var fine=vec3f(0);var broad=vec3f(0);var low=1e10;var high=0.;
    for(var y=0;y<5;y++){for(var x=0;x<5;x++){
        let q=vec2i(x-2,y-2);let tap=textureLoad(SensorInput,clamp(p+q,vec2i(0),hi),0).rgb;
        let w=weights[x]*weights[y];fine+=tap*w.x;broad+=tap*w.y;
        if abs(q.x)<=1 && abs(q.y)<=1 {
            let Y=dot(tap,vec3f(.2126,.7152,.0722));low=min(low,Y);high=max(high,Y);
        }
    }}
    let total=1+2*(a+b);let norm=total*total;
    let contrast=(high-low)/(.02+high+low);
    return vec4f({{GRADE}}(mix(fine/norm.x,broad/norm.y,smoothstep(.32,.70,contrast))),1);
}
