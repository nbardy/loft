layout(location=0) in vec3 position;
layout(location=1) in vec3 normal;
layout(location=2) in vec3 pigment;
layout(location=3) in vec2 finish;
layout(location=4) in vec4 topLight;
layout(location=5) in vec4 backLight;
layout(location=6) in vec2 engineTransfer;
layout(location=7) in vec2 panel;
out vec2 chart;
out vec3 P,N,paint;
out vec4 transferA,transferB;
out vec2 coat,reactor;
uniform vec3 eye,rightAxis,upAxis,forwardAxis;
uniform vec2 extent,depthAB;
void main(){
    chart=panel;P=position;N=normal;paint=pigment;coat=finish;
    transferA=topLight;transferB=backLight;reactor=engineTransfer;
    vec3 q=P-eye;
    float d=dot(q,forwardAxis);
    gl_Position=vec4(dot(q,rightAxis)/extent.x,dot(q,upAxis)/extent.y,(2.*depthAB.x-1.)*d-2.*depthAB.y,d);
}
