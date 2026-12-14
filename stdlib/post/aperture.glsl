// Thin lens gather on scene-linear color. Supply signed circle of confusion
// radius (pixels) as an affine function of the camera's depth buffer.
// Positive is beyond focus. A closed aperture costs no depth lookups.
uniform highp sampler2D lensDepth;
uniform vec2 coc;
float lensRadius(vec2 coord,float limit){
    float r=coc.x+coc.y*textureLod(lensDepth,coord,0.).x;
    // Roll off large disks so the sky and objects beyond the subject
    // stay on comparable sampling grids even at high magnification.
    return r*inversesqrt(1.+r*r/(limit*limit));
}
vec3 lensColor(highp sampler2D hdr,vec2 coord,vec3 center){
    if(coc.y==0.)return center;
    vec2 dims=vec2(textureSize(hdr,0));
    float limit=.022*dims.y;
    float span=abs(lensRadius(coord,limit));
    if(span<.52)return center;
    vec2 axis=vec2(1.,0.);
    // Each sample prefilters its share of the aperture. Only a disk
    // that reaches this pixel can contribute. Rejecting every sample
    // behind the center leaves a razor-sharp silhouette on a blurred arm.
    float lod=max(0.,log2(span*.273));
    vec3 sum=textureLod(hdr,coord,lod).rgb;
    float weight=1.;
    for(int i=1;i<33;i++){
        float d=span*sqrt(float(i)/32.);
        vec2 pos=coord+axis*d/dims;
        float other=abs(lensRadius(pos,limit));
        float w=smoothstep(d-.7,d+.7,other);
        // Resolve smaller disks by area. Cap the ratio to avoid a
        // single sample overwhelming its neighbors near the focus plane.
        w*=clamp(span*span/max(.25,other*other),1.,3.);
        sum+=textureLod(hdr,pos,lod).rgb*w;
        weight+=w;
        axis=mat2(-.73736888,.67549029,-.67549029,-.73736888)*axis;
    }
    return mix(center,sum/weight,smoothstep(.52,1.68,span));
}
