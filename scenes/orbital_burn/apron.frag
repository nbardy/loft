in vec2 uv;
out vec4 outputColor;
uniform sampler2D floorImage;
void main(){
    vec2 ndc=2.*uv-1.;
    vec3 ray=normalize(forwardAxis+rightAxis*ndc.x*extent.x+upAxis*ndc.y*extent.y);
    vec3 rgb=bay(eye,ray,.004)*.172;
    float floorDistance=(floorY-eye.y)/min(ray.y,-.000001);
    vec3 p=eye+ray*floorDistance;
    float reach=24.;
    if(ray.y<0. && abs(p.x)<9. && abs(p.z)<12.) {
        reach=floorDistance;
        float dist=length(p.xz);
        float shade=1.-.69*exp(-.94*p.x*p.x-.39*p.z*p.z-2.9*lift);
        vec2 foot=abs(vec2(abs(p.x)-.62,p.z+.48));
        float pad=min(length(max(foot-vec2(.084,.115),0.)),
            length(max(abs(p.xz-vec2(0.,.97))-vec2(.084,.115),0.)));
        shade*=1.-.92*exp(-pad*24.-lift*30.);
        float key=visibility(p,vec3(0,1,0),5.8+6.*lift);
        shade*=.38+.62*key;
        vec2 joint=abs(fract(p.xz/vec2(.82,1.27)+.5)-.5);
        vec2 px=max(fwidth(p.xz)/vec2(.82,1.27),vec2(.0001));
        vec2 line=(1.-smoothstep(vec2(0.),.0028+.61*px,joint))*min(vec2(1.),.005/px);
        float groove=max(line.x,line.y);
        float rail=abs(abs(p.x)-1.94);
        groove+=.53*box2(vec2(rail-.083,p.z),vec2(.012,10.),.006);
        // Recessed service track with staggered drain slots.
        float track=box2(vec2(rail,p.z),vec2(.052,9.),.004);
        float slots=box2(vec2(rail,repeatAt(p.z,.085)),vec2(.038,.011),.004);
        groove+=track*(.18+.77*slots);
        float fleck=noiseAt(floor(p.xz*vec2(51.,310.)));
        float stripe=box2(vec2(abs(p.x)-2.13,p.z),vec2(.036,5.9),.007);
        vec3 base=mix(vec3(.019,.024,.031),vec3(.089,.046,.012),stripe)*(.85+.24*fleck)+vec3(.06,.075,.081)*track;
        // The apron picks up the light spilling in from the open end.
        // Interrupt its path at the gantry posts. The long patches carry
        // the eye behind the near pod without lighting under the ship.
        float door=smoothstep(-2.8,3.,-p.z+.57*p.x);
        float shaft=exp(-.16*pow(abs(p.x-.51*p.z-.4),2.));
        float penumbra=smoothstep(.084,.32,abs(repeatAt(p.x-.48*p.z,1.94)));
        base+=vec3(.034,.084,.156)*door*shaft*(.21+.79*penumbra);
        vec3 bounced=bay(p,vec3(ray.x,-ray.y,ray.z),.029+.031*fleck);
        vec4 hull=textureLod(floorImage,uv+vec2(.0007,.0026)*(fleck-.5),2.15+fleck);
        float sheen=.052+.16*pow(1.+ray.y,4.);
        vec3 deck=(base+bounced*sheen*(1.-hull.a))*shade;
        rgb=mix(deck,vec3(.045,.064,.093),.48*smoothstep(4.,12.,dist));
        rgb+=.176*hull.rgb*hull.rgb;
        rgb*=1.-.48*sat(groove);
        float u=repeatAt(p.z+.14,.635);
        float strip=lightBar(vec2(rail-.097,u),vec2(.009,.203),max(.002,px.x));
        float rim=lightBar(vec2(rail-.128,u-.203),vec2(.019,.017),max(.003,px.x));
        rgb+=strip*vec3(.062,.146,.298)+rim*vec3(.72,.34,.082);
        vec2 dock=vec2(abs(p.x)-1.53,repeatAt(p.z+.2,1.27));
        float guide=lightBar(dock,vec2(.057,.011),max(.002,px.x));
        rgb+=guide*vec3(.38,.23,.12)*shade;
    } else {
        float w=ray.x+.63*ray.z-.13;
        float mist=exp(-w*w*6.)*(.12+.88*sat(.62-ray.y));
        rgb+=vec3(.011,.017,.021)*mist;
    }
    rgb+=scatter(eye,ray,reach);
    outputColor=vec4(printLight(rgb*(.81-.21*dot(ndc,ndc))),1.);
}
