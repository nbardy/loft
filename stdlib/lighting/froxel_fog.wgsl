// SPDX-License-Identifier: Apache-2.0
struct loft_type_FogLight { direction:vec3f, radiance:vec3f }
// Frustum-aligned participating media after Wronski (2014).
// Slice k stores the integral through its FAR face. Slice -1 is vacuum.
@group(1) @binding(0) var FroxelCells:texture_2d<f32>;
@group(1) @binding(1) var {{DEST}}:texture_storage_2d<rgba16float,write>;
@group(1) @binding(2) var {{LUT}}:texture_2d<f32>;
@group(1) @binding(3) var AaaGuide:texture_2d<f32>;
@group(1) @binding(4) var OpaqueLit:texture_2d<f32>;
@group(1) @binding(5) var OctaRadiance:texture_2d<f32>;
const grid=vec2i(80,45);
const slices=32;
const log_extent=log2(1+f32({{FAR}}));
@vertex fn screen(@builtin(vertex_index) i:u32)->@builtin(position) vec4f {
    return vec4f(array(vec2f(-1,-1),vec2f(3,-1),vec2f(-1,3))[i],0,1);
}
fn depth_face(k:i32)->f32 {return exp2(f32(k)*log_extent/f32(slices))-1;}
fn forward()->vec3f {return loft_ray(vec2f(frame.size.xy)*.5);}
fn cell_ray(q:vec2i)->vec3f {return loft_ray((vec2f(q)+.5)*vec2f(frame.size.xy)/vec2f(grid));}
fn phase(mu:f32)->f32 {
    let g=clamp(f32({{G}}),-.95,.95);
    let d=max(.0001,1+g*g-2*g*mu);
    return (1-g*g)*.07957747/(d*sqrt(d));
}
@fragment fn inject(@builtin(position) pixel:vec4f)->@location(0) vec4f {
    let xy=vec2i(pixel.xy); let q=vec2i(xy.x,xy.y%grid.y); let k=xy.y/grid.y;
    let rd=cell_ray(q); let axial=.5*(depth_face(k)+depth_face(k+1));
    let world=frame.eye.xyz+rd*(axial/dot(rd,forward()));
    let sigma=max(0.0,{{MEDIUM}}(world));
    let sun={{SUNLIGHT}}(world); let lamp={{LAMPLIGHT}}(world);
    let incident=sun.radiance*phase(dot(rd,sun.direction))+lamp.radiance*phase(dot(rd,lamp.direction));
    // Two cosine-convolved poles approximate the low-frequency sky fill.
    let side=i32(textureDimensions(OctaRadiance).y);
    let x=5*side+side/2;
    let ambient=.5*(textureLoad(OctaRadiance,vec2i(x,side-1),0).rgb
                    +textureLoad(OctaRadiance,vec2i(x,0),0).rgb);
    return vec4f(sigma*.92*(incident+ambient),sigma);
}
@compute @workgroup_size(8,8) fn integrate(@builtin(global_invocation_id) gid:vec3u) {
    let q=vec2i(gid.xy);
    if any(q>=grid) {return;}
    let slope=1/dot(cell_ray(q),forward());
    var light=vec3f(0); var trans=1.0; var near=0.0;
    for(var k=0;k<slices;k++){
        let xy=q+vec2i(0,k*grid.y); let cell=textureLoad(FroxelCells,xy,0);
        let far=depth_face(k+1); let ds=(far-near)*slope;
        let dt=exp(-cell.w*ds);
        let integral=select(ds,(1-dt)/max(cell.w,1e-8),cell.w*ds>.0001);
        light+=trans*cell.rgb*integral; trans*=dt;
        textureStore({{DEST}},xy,vec4f(light,trans)); near=far;
    }
}
fn face(q:vec2i,k:i32)->vec4f {
    if k<0 {return vec4f(0,0,0,1);}
    return textureLoad({{LUT}},clamp(q,vec2i(0),grid-1)+vec2i(0,k*grid.y),0);
}
fn plane(uv:vec2f,k:i32)->vec4f {
    let coord=uv*vec2f(grid)-.5; let p=vec2i(floor(coord)); let w=fract(coord);
    return mix(mix(face(p,k),face(p+vec2i(1,0),k),w.x),
               mix(face(p+vec2i(0,1),k),face(p+vec2i(1),k),w.x),w.y);
}
@fragment fn composite(@builtin(position) pixel:vec4f)->@location(0) vec4f {
    let p=vec2i(pixel.xy); let ray_depth=textureLoad(AaaGuide,p,0).w;
    let z=clamp(select(f32({{FAR}}),ray_depth*dot(loft_ray(pixel.xy),forward()),ray_depth>0),0.0,f32({{FAR}}));
    let k=min(31,i32(log2(z+1)*32/log_extent));
    let f=(z-depth_face(k))/(depth_face(k+1)-depth_face(k));
    let uv=pixel.xy/vec2f(frame.size.xy);
    let fog=mix(plane(uv,k-1),plane(uv,k),f);
    return vec4f(textureLoad(OpaqueLit,p,0).rgb*fog.w+fog.rgb,1);
}
