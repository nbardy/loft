{{NOISE}}
@group(1) @binding(0) var<storage,read> SandHistory:array<vec2f>;
@group(1) @binding(1) var<storage,read> SandPatch:array<vec2f>;
fn patch_domain()->vec4f {return {{DOMAIN}}();}
fn bed_mix()->f32 {return {{MIXING}}();}
{{SAMPLE}}
{{PATCH}}
{{DEPOSIT}}
{{TERRAIN}}
@vertex fn screen(@builtin(vertex_index) i:u32)->@builtin(position) vec4f {
    return vec4f(array(vec2f(-1,-1),vec2f(3,-1),vec2f(-1,3))[i],0,1);
}
@fragment fn measure(@builtin(position) pixel:vec4f)->@location(0) vec4f {
    let t=frame.eye.w;
    let region=patch_domain();
    let extent=vec2f(64.,48.)*region.z;
    let uv=pixel.xy/vec2f(frame.size.xy);
    let p=region.xy+extent*(uv-.5);
    let m=u32(round({{MODE}}()));
    let delta=displacement(p,t);
    let height=sand_base(p)+delta.x;
    let step_m=extent/vec2f(frame.size.xy);
    let n=normalize(vec3f(-dpdx(height)/step_m.x,1.,-dpdy(height)/step_m.y));
    let light=saturate(dot(n,normalize(vec3f(.8,.32,-.46))));
    let micro=grain3(vec3f(p*6.5,0.));
    var col=mix(vec3f(.134,.052,.023),vec3f(1.,.696,.35),light)*(.93+.14*micro);
    let radial=sand_profile(0u,length(p),t).x+sand_profile(1u,length(p-BITE),t).x;
    let values=vec3f(delta.x,delta.y,delta.x-radial);
    let scale=vec3f(1.8,.24,.62);
    if m>0u {
        let h=values[m-1u]/scale[m-1u];
        let pigment=select(vec3f(.087,.44,.58),vec3f(.99,.355,.059),h>0.);
        let dyed=mix(pigment,vec3f(1.,.87,.6),smoothstep(1.,3.,abs(h)));
        col=mix(vec3f(.039,.035,.032),dyed,1.-exp(-2.95*abs(h)))*(.86+.38*light);
        let grid=abs(fract((p-region.xy)/12.+.5)-.5);
        col+=.047*(1.-smoothstep(.001,.012,min(grid.x,grid.y)));
    }
    return vec4f(col,1);
}
