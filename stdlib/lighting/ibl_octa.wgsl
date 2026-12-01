// SPDX-License-Identifier: Apache-2.0
// Split-sum environment lighting after Google Filament, https://google.github.io/filament/
@group(1) @binding(0) var OctaRadiance: texture_2d<f32>;
@group(1) @binding(1) var AaaGuide: texture_2d<f32>;
@group(1) @binding(2) var BentVisibility: texture_2d<f32>;
@group(1) @binding(3) var AaaSurface: texture_2d<f32>;
@group(1) @binding(4) var AaaDirect: texture_2d<f32>;
@group(1) @binding(5) var SvgfIndirect: texture_2d<f32>;

@vertex fn screen(@builtin(vertex_index) id:u32)->@builtin(position) vec4f {
    return vec4f(array(vec2f(-1,-1),vec2f(3,-1),vec2f(-1,3))[id],0,1);
}

// One texel fetch per lobe. Clamping *inside* each tile keeps poles from
// pulling adjacent roughness charts across the fold.
fn radiance(direction:vec3f, band:i32)->vec3f {
    let d = direction/max(dot(abs(direction),vec3f(1)),1e-8);
    var p = d.xy;
    if d.z<0 {p=(1-abs(d.yx))*select(vec2f(-1),vec2f(1),d.xy>=vec2f(0));}
    let side = i32(textureDimensions(OctaRadiance).y);
    let texel = clamp(vec2i((p*.5+.5)*f32(side)),vec2i(0),vec2i(side-1));
    return textureLoad(OctaRadiance,texel+vec2i(band*side,0),0).rgb;
}
fn hash32(x:u32)->u32 {
    var h=x*747796405u+2891336453u;
    h=((h>>((h>>28u)+4u))^h)*277803737u;
    return (h>>22u)^h;
}
@fragment fn incident(@builtin(position) px:vec4f)->@location(0) vec4f {
    let h=vec2i(px.xy);
    // Pick the same full-resolution receiver used by the half-rate bent normal.
    let p=min(4*h+1,vec2i(textureDimensions(AaaGuide))-1);
    let guide=textureLoad(AaaGuide,p,0);
    if guide.w<=0 {return vec4f(0);}
    let ao=textureLoad(BentVisibility,p/2,0);
    let n=normalize(ao.xyz);
    let tangent=normalize(cross(select(vec3f(0,1,0),vec3f(1,0,0),abs(n.y)>.95),n));
    let seed=hash32(u32(h.x)+65537u*u32(h.y)+719u*u32(max(0.0,frame.eye.w)*120.0));
    let u=(vec2f(vec2u(seed&65535u,seed>>16u))+.5)/65536.0;
    let a=u.y*6.2831853;
    let sampled=n*sqrt(1-u.x)+(tangent*cos(a)+cross(n,tangent)*sin(a))*sqrt(u.x);
    return vec4f(mix(radiance(n,5),radiance(sampled,0),f32({{NOISE}}))*ao.w,1);
}
@fragment fn opaque(@builtin(position) px:vec4f)->@location(0) vec4f {
    let p=vec2i(px.xy);
    let g=textureLoad(AaaGuide,p,0);
    let rd=loft_ray(px.xy);
    if g.w<=0 {return vec4f({{SKYFN}}(rd),1);}
    let surface=textureLoad(AaaSurface,p,0);
    let direct=textureLoad(AaaDirect,p,0);
    let n=normalize(g.xyz);
    let rough=abs(surface.w);
    let metal=surface.w<0;
    let f0=select(vec3f(.045),surface.rgb,metal);
    let nv=clamp(dot(-rd,n),0.0,1.0);
    // Mobile split-sum DFG fit (Lazarov). Prefilter and BRDF use the same roughness.
    let r=rough*vec4f(-1,-.0275,-.572,.022)+vec4f(1,.0425,1.04,-.04);
    let a004=min(r.x*r.x,exp2(-9.28*nv))*r.x+r.y;
    let ab=vec2f(-1.04,1.04)*a004+r.zw;
    let spec=radiance(reflect(rd,n),i32(round(rough*4)))*max(vec3f(0),f0*ab.x+ab.y);
    // Joint bilateral expansion keeps quarter-rate diffuse lighting on its receiver.
    let q=(px.xy-1.5)*.25;
    let base=vec2i(floor(q));
    var total=vec3f(0); var weights=0.0;
    for(var k=0;k<4;k++){
        let h=clamp(base+vec2i(k&1,k>>1),vec2i(0),vec2i(textureDimensions(SvgfIndirect))-1);
        let s=textureLoad(AaaGuide,min(4*h+1,vec2i(textureDimensions(AaaGuide))-1),0);
        let t=1-abs(q-vec2f(h));
        let w=max(.0001,t.x*t.y)*pow(max(0.0,dot(s.xyz,n)),8.0)/(1+80*abs(s.w-g.w));
        total+=w*textureLoad(SvgfIndirect,h,0).rgb; weights+=w;
    }
    var E=radiance(n,5);
    if weights>1e-5 {E=total/weights;}
    let diffuse=select(surface.rgb*(1-f0)*E,vec3f(0),metal);
    return vec4f(direct.rgb+diffuse+spec,1);
}
