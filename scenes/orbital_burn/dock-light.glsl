uniform float lift;
const float floorY=-.88;
const vec3 keyLight=vec3(-.379,.87,-.315);
vec3 lightClip(vec3 p){
    vec3 l=normalize(keyLight);
    vec3 x=normalize(cross(vec3(0.,1.,0.),l)),y=cross(l,x);
    return vec3(dot(p,x)/2.82,dot(p,y)/2.82,-dot(p,l)/4.);
}
