layout(location=0) in vec3 position;
layout(location=1) in vec3 normal;
layout(location=2) in vec3 pigment;
layout(location=3) in vec2 finish;
layout(location=4) in vec4 topLight;
layout(location=5) in vec4 backLight;
out vec3 P,N,paint;
out vec4 transferA,transferB;
out vec2 coat;
uniform vec3 eye, rightAxis, upAxis, forwardAxis;
uniform vec2 extent;
uniform float mirror;
void main() {
    P=position+vec3(0.,lift,0.);N=normal;paint=pigment;coat=finish;
    transferA=topLight;transferB=backLight;
    vec3 p=P;
    if(mirror>0.) p.y=2.*floorY-p.y;
    vec3 q=p-eye;
    float d=dot(q,forwardAxis);
    gl_Position=vec4(dot(q,rightAxis)/extent.x,dot(q,upAxis)/extent.y,1.02*d-.505,d);
}
