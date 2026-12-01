@group(1) @binding(0) var GrassPigment:texture_storage_2d<rgba16float,write>;
@group(1) @binding(1) var GrassSurface:texture_storage_2d<rgba16float,write>;
@group(1) @binding(2) var<storage,read_write> GrassReady:array<u32>;
var<workgroup> ready:u32;

fn bead_rand(k:u32)->f32 {
    var x=k*747796405u+2891336453u;
    x=((x>>((x>>28u)+4u))^x)*277803737u;
    return f32(((x>>22u)^x)>>8u)/16777216.;
}
@compute @workgroup_size(8,8)
fn bake(@builtin(workgroup_id) g:vec3u,@builtin(local_invocation_index) lane:u32,
        @builtin(global_invocation_id) id:vec3u) {
    let slot=g.y*16u+g.x;
    if lane==0u {ready=GrassReady[slot];}
    if workgroupUniformLoad(&ready)!=0u {return;}
    for(var y=id.y;y<1024u;y+=128u){for(var x=id.x;x<1024u;x+=128u){
        let strip=x/128u;
        let u=(f32(x%128u)+.5)/128.; let v=(f32(y)+.5)/1024.;
        // Height in blade widths: raised midrib and a cos^4 vascular comb.
        let k=6.2831853*(7.+f32(strip%3u));
        let a=k*(u-.5); let c=.5+.5*cos(a);
        let rib=exp(-800.*(u-.5)*(u-.5));
        let fiber=cos(2.83*a+.18*sin(8.*v));
        let fiberPhase=2.83*a+.18*sin(8.*v);
        let slope=-.00085*2.83*k*sin(fiberPhase)+.048*(-1600.*(u-.5))*rib-.011*2.*k*c*c*c*sin(a);
        var normal=normalize(vec3f(-slope,.00085*1.44*cos(8.*v)*sin(fiberPhase)/20.,1));
        let ridge=c*c*c*c;
        var col=mix(vec3f(.51,.38,.17),vec3f(.026,.127,.023),smoothstep(.025,.33,v));
        col=mix(col,vec3f(.20,.33,.046),smoothstep(.55,.99,v));
        if strip==6u {col=mix(col,vec3f(.43,.15,.042),smoothstep(.69,.92,v));}
        col*= (.70+.42*ridge+.20*rib+.035*fiber)*(.86+.29*bead_rand(strip+99u));
        var rough=.48+.18*(1.-ridge);
        let thick=(.038+.38*(1.-v)+.20*rib+.048*ridge)*(1.-.86*smoothstep(.79,1.,v));
        // Pinned spherical caps. Scale V by the physical length-to-width ratio.
        let row=u32(v*32.); let key={{SEED}}u+strip*128u+row*2u+u32(u>.5);
        let center=select(.09+.09*bead_rand(key+1001u),.82+.09*bead_rand(key+1001u),u>.5);
        let d=vec2f(u-center,(fract(v*32.)-.30-.40*bead_rand(key+2001u))*.625);
        let r=.034+.093*bead_rand(key+3001u);
        let wet=(1.-smoothstep(.84,1.,length(d)/r))*f32(bead_rand(key)<.37);
        let cap=normalize(vec3f(d/r,sqrt(max(.012,1.-dot(d,d)/(r*r)))));
        normal=normalize(mix(normal,cap,wet)); rough=mix(rough,.04,wet);
        textureStore(GrassPigment,vec2u(x,y),vec4f(col,wet));
        textureStore(GrassSurface,vec2u(x,y),vec4f(normal.xy,rough,thick));
    }}
    if lane==0u {GrassReady[slot]=1u;}
}
