// SPDX-License-Identifier: MIT
// Intel XeGTAO, Copyright (C) 2016-2021 Intel Corporation.
// https://github.com/GameTechDev/XeGTAO
// Permission is hereby granted, free of charge, to any person obtaining a copy
// of this software and associated documentation files (the "Software"), to deal
// in the Software without restriction, including without limitation the rights
// to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
// copies of the Software, and to permit persons to whom the Software is
// furnished to do so, subject to the following conditions:
// The above copyright notice and this permission notice shall be included in all
// copies or substantial portions of the Software.
// THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
// IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
// FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
// AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
// LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
// OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
// SOFTWARE.
@group(1) @binding(0) var AaaGuide:texture_2d<f32>;
@group(1) @binding(1) var DepthHalf:texture_2d<f32>;
@group(1) @binding(2) var DepthQuarter:texture_2d<f32>;
@group(1) @binding(3) var DepthEighth:texture_2d<f32>;
@group(1) @binding(4) var RawHorizon:texture_2d<f32>;
const search_radius=f32({{RADIUS}});
@vertex fn screen(@builtin(vertex_index) i:u32)->@builtin(position) vec4f {
    return vec4f(array(vec2f(-1,-1),vec2f(3,-1),vec2f(-1,3))[i],0,1);
}
// Filter around the farthest valid surface. Thin foreground objects must not
// become solid near-depth walls at coarse levels.
fn reduce_depth(image:texture_2d<f32>, q:vec2i, channel:u32)->f32 {
    var depth=vec4f(0);
    let hi=vec2i(textureDimensions(image))-1;
    for(var k=0;k<4;k++){
        depth[k]=textureLoad(image,min(q*2+vec2i(k&1,k>>1),hi),0)[channel];
    }
    let far=max(max(depth.x,depth.y),max(depth.z,depth.w));
    let w=clamp(1-(far-depth)/(.5*search_radius),vec4f(0),vec4f(1))*sign(depth);
    return dot(w,depth)/max(dot(w,vec4f(1)),1e-5);
}
@fragment fn reduce_full(@builtin(position) p:vec4f)->@location(0) vec4f {return vec4f(reduce_depth(AaaGuide,vec2i(p.xy),3u),0,0,1);}
@fragment fn reduce_half(@builtin(position) p:vec4f)->@location(0) vec4f {return vec4f(reduce_depth(DepthHalf,vec2i(p.xy),0u),0,0,1);}
@fragment fn reduce_quarter(@builtin(position) p:vec4f)->@location(0) vec4f {return vec4f(reduce_depth(DepthQuarter,vec2i(p.xy),0u),0,0,1);}

fn hilbert64(pixel:vec2u)->u32 {
    var p=pixel&vec2u(63);
    var index=0u;
    for(var s=32u;s>0u;s>>=1u){
        let b=vec2u((p&vec2u(s))!=vec2u(0));
        index+=s*s*((3u*b.x)^b.y);
        if b.y==0u {
            if b.x!=0u {p=vec2u(63)-p;}
            p=p.yx;
        }
    }
    return index;
}
fn sample_depth(px:vec2i, step_px:f32)->f32 {
    if step_px>16 {return textureLoad(DepthEighth,px/8,0).x;}
    if step_px>7 {return textureLoad(DepthQuarter,px/4,0).x;}
    return textureLoad(DepthHalf,px/2,0).x;
}
fn representative(q:vec2i)->vec2i {return min(q*2+1,vec2i(textureDimensions(AaaGuide))-1);}
@fragment fn horizons(@builtin(position) pixel:vec4f)->@location(0) vec4f {
    let q=vec2i(pixel.xy); let p=representative(q); let xy=vec2f(p)+.5;
    let guide=textureLoad(AaaGuide,p,0);
    if guide.w<=0 {return vec4f(0,1,0,1);}
    let v=-loft_ray(xy); let n=normalize(guide.xyz); let origin=-v*guide.w;
    let dx=(loft_ray(xy+vec2f(1,0))+v)*guide.w;
    let dy=(loft_ray(xy+vec2f(0,1))+v)*guide.w;
    let random=fract((f32(hilbert64(vec2u(q)))+.5)*vec2f(.754877666,.569840296));
    var visibility=0.0; var moment=vec3f(0);
    for(var slice=0;slice<2;slice++){
        let a=(f32(slice)+random.x)*1.57079633;
        let axis=vec2f(cos(a),sin(a)); let delta=dx*axis.x+dy*axis.y;
        let reach=clamp(search_radius/max(length(delta),1e-5),2.0,96.0);
        let tangent=normalize(delta-v*dot(v,delta));
        for(var side=0;side<2;side++){
            let s=select(-1.0,1.0,side==1); let t=tangent*s;
            let nv=max(1e-4,dot(n,v)); let nt=dot(n,t);
            let tilt=atan2(nt,nv); let open=-sin(tilt); var hcos=open;
            for(var j=0;j<4;j++){
                let f=(f32(j)+.45+.5*random.y)*.25; let offset=1.5+reach*f*f;
                let tap=vec2i(floor(xy+axis*(s*offset)));
                if any(tap<vec2i(0)) || any(tap>=vec2i(frame.size.xy)) {continue;}
                let z=sample_depth(tap,offset);
                if z<=0 {continue;}
                let d=loft_ray(vec2f(tap)+.5)*z-origin;
                let len=max(length(d),1e-5);
                let influence=1-smoothstep(.3*search_radius,search_radius,len);
                hcos=max(hcos,mix(open,dot(v,d)/len,influence));
            }
            let c=clamp(hcos,-1.0,1.0); let h=acos(c); let b=sqrt(max(0.0,1-c*c));
            // Closed-form zeroth and first cosine-weighted moments over the
            // unoccluded arc. Each side has solid-angle Jacobian sin(theta).
            visibility+=nv*b*b+nt*(h-b*c);
            let mv=nv*(1-c*c*c)+nt*b*b*b;
            let mt=nv*b*b*b+nt*(2-3*c+c*c*c);
            moment+=v*mv+t*mt;
        }
    }
    return vec4f(normalize(moment+n*1e-4),clamp(visibility*.25,0.0,1.0));
}
@fragment fn denoise(@builtin(position) pixel:vec4f)->@location(0) vec4f {
    let p=vec2i(pixel.xy); let g=textureLoad(AaaGuide,representative(p),0);
    if g.w<=0 {return vec4f(0,1,0,1);}
    var sum=vec4f(0); var norm=0.0;
    for(var y=-1;y<=1;y++){for(var x=-1;x<=1;x++){
        let q=clamp(p+vec2i(x,y),vec2i(0),vec2i(textureDimensions(RawHorizon))-1);
        let tap=textureLoad(AaaGuide,representative(q),0);
        let w=f32((2-abs(x))*(2-abs(y)))*exp2(-abs(tap.w-g.w)/(.012+.008*g.w))
            *pow(max(0.0,dot(g.xyz,tap.xyz)),8.0);
        sum+=textureLoad(RawHorizon,q,0)*w; norm+=w;
    }}
    return vec4f(normalize(sum.xyz+1e-5*g.xyz),sum.w/max(norm,1e-5));
}
