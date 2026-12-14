uniform highp sampler2D image;
uniform int channel;
uniform float exposure;
in vec2 uv;
out vec4 result;
vec3 spread(float level){
    vec2 r=exp2(level)*.5/vec2(textureSize(image,0));
    return .25*(textureLod(image,uv+r,level).rgb+textureLod(image,uv-r,level).rgb
          +textureLod(image,uv+vec2(-r.x,r.y),level).rgb+textureLod(image,uv+vec2(r.x,-r.y),level).rgb);
}
vec3 display(vec3 c){
    return mix(12.92*c,1.055*pow(c,vec3(1./2.4))-.055,step(vec3(.0031308),c));
}
void main(){
    vec3 c=textureLod(image,uv,0.).rgb;
    if(channel!=0){
        result=vec4(channel==1?display(c):c,1.); return;
    }
    c=lensColor(image,uv,c);
    // Redistribute a small fraction of linear radiance before applying
    // the display curve. The core keeps its outline when it gets brighter.
    float scale=clamp(log2(float(textureSize(image,0).y)/900.),-1.,1.4);
    c=.881*c+.048*spread(2.+scale)+.041*spread(4.+scale)+.030*spread(6.+scale);
    c*=exposure;
    vec3 film=(c*(2.51*c+.03))/(c*(2.43*c+.59)+.14);
    float d=fract(52.982*fract(dot(gl_FragCoord.xy,vec2(.06711056,.00583715))))-.5;
    result=vec4(display(clamp(film,0.,1.))+d/255.,1.);
}
