// SPDX-License-Identifier: Apache-2.0
// Spatiotemporal Variance-Guided Filtering, Schied et al., HPG 2017.
// https://research.nvidia.com/labs/rtr/publication/schied2017spatiotemporal/
struct History { color_length:vec4f, guide:vec4f, moments:vec4f }
struct View { vp:mat4x4f, eye:vec4f, viewport:vec4f }
@group(1) @binding(0) var AaaGuide:texture_2d<f32>;
@group(1) @binding(1) var AaaMotion:texture_2d<f32>;
@group(1) @binding(2) var SvgfSignal:texture_2d<f32>;
@group(1) @binding(3) var<storage,read_write> SvgfHistory:array<History>;
@group(1) @binding(4) var {{INPUT}}:texture_2d<f32>;
@group(1) @binding(5) var TemporalStats:texture_2d<f32>;
@group(1) @binding(6) var<storage,read_write> PreviousView:array<View>;
const Y=vec3f(.2126,.7152,.0722);
@vertex fn screen(@builtin(vertex_index) i:u32)->@builtin(position) vec4f {
    return vec4f(array(vec2f(-1,-1),vec2f(3,-1),vec2f(-1,3))[i],0,1);
}
fn receiver(h:vec2i)->vec2i {return min(h*4+1,vec2i(textureDimensions(AaaGuide))-1);}
struct Accumulated { @location(0) light:vec4f, @location(1) stats:vec4f }
@fragment fn temporal(@builtin(position) pixel:vec4f)->Accumulated {
    let h=vec2i(pixel.xy); let p=receiver(h); let size=vec2i(textureDimensions(SvgfSignal));
    let guide=textureLoad(AaaGuide,p,0); let motion=textureLoad(AaaMotion,p,0);
    let sample_rgb=textureLoad(SvgfSignal,h,0).rgb;
    let y=dot(Y,sample_rgb); let moments=vec2f(y,y*y);
    var prior=vec4f(0); var prior_m=vec2f(0); var sum=0.0;
    let projected=(vec2f(p)-1+motion.xy*vec2f(frame.size.xy))*.25;
    if guide.w>0 && motion.w>.5 && motion.z>0 {
        for(var k=0;k<4;k++){
            let q=vec2i(floor(projected))+vec2i(k&1,k>>1);
            if any(q<vec2i(0)) || any(q>=size) {continue;}
            let index=u32(q.x+q.y*size.x);
            if index>=arrayLength(&SvgfHistory) {continue;}
            let prev=SvgfHistory[index];
            if prev.color_length.w<1 || dot(guide.xyz,prev.guide.xyz)<.90 ||
                abs(prev.guide.w-motion.z)>.025+.012*motion.z {continue;}
            let w=1-abs(vec2f(q)-projected); let weight=max(0.0,w.x*w.y);
            prior+=prev.color_length*weight; prior_m+=prev.moments.xy*weight; sum+=weight;
        }
    }
    let norm=max(sum,1e-8); let count=min(f32({{LIMIT}}),1+prior.w/norm);
    let m=mix(prior_m/norm,moments,1/count);
    let color=mix(prior.rgb/norm,sample_rgb,1/count);
    var variance=max(0.0,m.y-m.x*m.x)*count/max(1.0,count-1);
    if count<4 && guide.w>0 {
        var spatial=vec2f(0); var weights=0.0;
        for(var j=-1;j<=1;j++){for(var i=-1;i<=1;i++){
            let q=clamp(h+vec2i(i,j),vec2i(0),size-1);
            let g=textureLoad(AaaGuide,receiver(q),0);
            let w=pow(max(0.0,dot(g.xyz,guide.xyz)),8.0)*exp2(-24*abs(g.w-guide.w));
            let l=dot(textureLoad(SvgfSignal,q,0).rgb,Y);
            spatial+=w*vec2f(l,l*l); weights+=w;
        }}
        spatial/=max(weights,1e-8);
        variance=max(variance,(spatial.y-spatial.x*spatial.x)*4/count);
    }
    return Accumulated(vec4f(color,variance),vec4f(m,count,0));
}
@fragment fn wavelet(@builtin(position) px:vec4f)->@location(0) vec4f {
    let p=vec2i(px.xy); let center=textureLoad({{INPUT}},p,0);
    let g=textureLoad(AaaGuide,receiver(p),0);
    if g.w<=0 {return center;}
    let stride=i32({{STRIDE}}); let y=dot(center.rgb,Y);
    let hi=vec2i(textureDimensions({{INPUT}}))-1;
    // Dilated separable [1 2 1] B-spline kernel. Variance follows squared weights.
    var sum=vec3f(0); var var_sum=0.0; var norm=0.0;
    for(var j=-1;j<=1;j++){for(var i=-1;i<=1;i++){
        let q=clamp(p+vec2i(i,j)*stride,vec2i(0),hi);
        let b=textureLoad({{INPUT}},q,0); let h=textureLoad(AaaGuide,receiver(q),0);
        let dz=abs(h.w-g.w)/((.015+.007*g.w)*f32(stride));
        let dl=abs(dot(b.rgb,Y)-y)/(.008+3*sqrt(max(0.0,center.w+b.w)));
        let w=f32((2-abs(i))*(2-abs(j)))*exp2(-dz-dl)*pow(max(0.0,dot(h.xyz,g.xyz)),16.0);
        sum+=w*b.rgb; norm+=w; var_sum+=w*w*b.w;
    }}
    return vec4f(sum/max(norm,1e-6),var_sum/max(norm*norm,1e-8));
}
@compute @workgroup_size(8,8) fn save(@builtin(global_invocation_id) gid:vec3u) {
    let size=textureDimensions({{INPUT}});
    if any(gid.xy>=size) {return;}
    if all(gid.xy==vec2u(0)) {
        PreviousView[0]=View(frame.view_proj,frame.eye,vec4f(vec2f(frame.size.xy),0,1));
    }
    let i=gid.y*size.x+gid.x;
    if i>=arrayLength(&SvgfHistory) {return;}
    let h=vec2i(gid.xy); let signal=textureLoad({{INPUT}},h,0);
    let stats=textureLoad(TemporalStats,h,0);
    SvgfHistory[i]=History(vec4f(signal.rgb,stats.z),textureLoad(AaaGuide,receiver(h),0),stats);
}
