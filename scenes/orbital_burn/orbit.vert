layout(location=0) in vec3 position;
layout(location=1) in vec3 normal;
layout(location=2) in vec3 pigment;
layout(location=3) in vec2 finish;
layout(location=4) in vec4 topLight;
layout(location=5) in vec4 backLight;
layout(location=6) in vec2 engineTransfer;
layout(location=7) in vec2 panel;
layout(location=8) in vec4 nextTop;
layout(location=9) in vec4 nextBack;
layout(location=10) in vec2 nextEngine;
out vec2 chart;
out vec3 P,N,paint;
out vec4 transferA,transferB;
out vec2 coat,reactor;
uniform vec3 eye,rightAxis,upAxis,forwardAxis;
uniform vec2 extent,depthAB,offsetNDC;
uniform float phase;
vec4 decoded(vec4 t) {return vec4(t.x,t.yzw*t.yzw);}
void main(){
    chart=panel;P=position;N=normal;paint=pigment;coat=finish;
    // Irradiance is stored as sqrt(E), visibility is already linear.
    transferA=mix(decoded(topLight),decoded(nextTop),phase);
    transferB=mix(decoded(backLight),decoded(nextBack),phase);
    reactor=mix(engineTransfer*engineTransfer,nextEngine*nextEngine,phase);
    vec3 q=P-eye;
    float d=dot(q,forwardAxis);
    gl_Position=vec4(vec2(dot(q,rightAxis),dot(q,upAxis))/extent+offsetNDC*d,(2.*depthAB.x-1.)*d-2.*depthAB.y,d);
}
