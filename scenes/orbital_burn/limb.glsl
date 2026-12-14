// Unit distance to the planet center. All radiances are scene linear.
uniform vec3 planetAxis;
uniform float planetCos;
uniform vec3 sunDir;

// Avalanche integer lattice addresses before converting to float. A dot
// product with small strides repeats planes in the finer octaves.
vec4 lsHash(uvec4 v){
    v^=v>>16u;
    v*=0x7feb352du;
    v^=v>>15u;
    v*=0x846ca68bu;
    v^=v>>16u;
    return vec4(v>>8u)*(1./16777216.);
}
float lsNoise(vec3 p){
    vec3 f=fract(p);
    f=f*f*(3.-2.*f);
    uvec3 i=uvec3(ivec3(floor(p)));
    const uint y=0x9e3779b9u,z=0x85ebca6bu;
    uvec4 v=i.x+i.y*y+i.z*z+uvec4(0u,1u,y,y+1u);
    vec4 s=mix(lsHash(v),lsHash(v+z),f.z);
    return mix(mix(s.x,s.y,f.x),mix(s.z,s.w,f.x),f.y);
}

// Each point stays within a padded cell, including across longitude zero.
// Its angular area is conserved as the image footprint widens.
vec3 lsStars(vec2 uv,float latitude,float cells,float density,float radius,float pixel){
    vec2 p=uv*cells;
    vec2 id=floor(p);
    id.x=mod(id.x,cells);
    uint seed=uint(id.x)+uint(id.y)*uint(cells)+uint(cells)*0x9e3779b9u;
    vec4 rnd=lsHash(seed+uvec4(0u,0x74ba26a3u,0xe290db69u,0x50b7162du));
    float chance=density*latitude;
    if(rnd.z>=chance)return vec3(0.);
    float peak=1.-rnd.z/chance;
    vec2 q=(fract(p)-(.19+.62*rnd.xy))*vec2(latitude,1.);
    float d2=dot(q,q);
    float r=radius*(.56+.44*peak);
    float fp=pixel*cells*.159155;
    float variance=r*r+fp*fp;
    float disc=exp2(-d2/variance)+.05*exp2(-d2/(variance*5.));
    float edge=1.-smoothstep(.135,.19,length(q)/latitude);
    vec3 tint=mix(vec3(1.,.58,.27),vec3(.54,.81,1.),rnd.w);
    return tint*(edge*disc*(r*r/variance)*(.08+.92*peak*peak*peak));
}

vec3 lsDeep(vec3 ray,float pixel){
    // A broad inclined dust layer. Independent rotated samples break up
    // the filaments without feeding their intensity back into position.
    vec3 p=vec3(dot(ray,vec3(-.7682,0.,.6402)),
                dot(ray,vec3(-.1809,.9593,-.2170)),
                dot(ray,vec3(.6141,.2825,.7369)));
    float altitude=dot(ray,planetAxis);
    float lane=altitude+.14*dot(ray,vec3(-.61,-.15,-.78))-.419;
    float column=exp2(-38.*lane*lane);
    vec3 q=vec3(p.x,2.*lane,p.z);
    float a=lsNoise(q*5.4+13.);
    float b=lsNoise(q.zxy*11.9+3.7);
    float c=lsNoise(p*38.3-5.1);
    float d=lsNoise(q.yzx*48.5+9.7);
    float e=lsNoise(p*181.7);
    float gas=.34*a+.26*b+.19*c+.13*d+.08*e;
    float mist=smoothstep(.32,.81,gas);
    float clumps=smoothstep(.53,.77,.55*gas+.28*d+.17*e);
    vec3 sky=vec3(.0038,.0077,.0091)+vec3(.0028,.0058,.0062)*a;
    sky+=vec3(.008,.013,.013)*mist*(.47+2.8*column);
    sky+=vec3(.008,.0047,.0018)*clumps*(.55+column);

    float latitude=length(p.xz);
    if(latitude>.025){
        vec2 uv=vec2(atan(p.x,p.z),asin(clamp(p.y,-1.,1.)))*.159154943+.5;
        // Modulate the faint population's number density, not the positions
        // of the nearer stars. Keep clear gaps between the associations.
        float cluster=clumps*(.39+.61*mist);
        sky+=vec3(.24,.137,.065)*lsStars(uv,latitude,2711.,.012+.69*cluster,.071,pixel);
        sky+=.28*lsStars(uv,latitude,1301.,.054+.28*cluster,.044,pixel);
        sky+=.60*lsStars(uv,latitude,463.,.079,.030,pixel);
    }
    return sky;
}

vec3 orbitSky(vec3 ray,float rough){
    float mu=dot(ray,planetAxis);
    float radius=sqrt(max(1.e-5,1.-planetCos*planetCos));
    float limb=(mu-planetCos)/radius;
    float pixel=rough==0. ? .39*length(fwidth(ray)) : 0.;
    // The metal and the camera see the same sunlit tangent. Convolve each
    // atmospheric layer with the reflected cone at constant line energy.
    float width=sqrt(.00135*.00135+pixel*pixel+.44*rough*rough*rough*rough);
    float t=mu-sqrt(max(0.,(mu-planetCos)*(mu+planetCos)));
    vec3 n=(t*ray-planetAxis)/radius;
    float day=.18+.82*smoothstep(-.36,.64,dot(n,sunDir));
    float forward=pow(max(0.,dot(ray,sunDir)),8.);
    vec3 space=vec3(.006,.012,.014);
    if(rough==0. && limb<width)space=lsDeep(ray,pixel);
    vec3 ground=vec3(.029,.046,.052);
    if(limb>0. && rough==0.){
        // Foreshortening comes from the sphere hit. Fade the smallest
        // cloud scales into their mean as the view approaches tangency.
        vec3 q=n*vec3(23.,54.,23.);
        float a=lsNoise(q), b=lsNoise(2.7*q.yzx+8.1);
        float c=lsNoise(6.1*q.zxy-3.4), d=lsNoise(n*417.);
        float detail=smoothstep(.0,.038,limb);
        float cloud=smoothstep(.34,.76,.33*a+.31*b+mix(.18,.22*c+.14*d,detail));
        ground=mix(vec3(.009,.022,.029),vec3(.094,.115,.119),cloud*cloud);
    }
    vec3 base=mix(space,ground*day,smoothstep(-width,width,limb));
    float haze=.037+width,halo=.006+width;
    float sunlight=day*(.84+1.13*forward);
    float h=abs(limb);
    base+=vec3(.048,.083,.096)*(.037/haze)*sunlight*exp2(-h*(limb>0. ? .95 : 2.2)/haze);
    base+=vec3(.20,.28,.29)*(.006/halo)*sunlight*exp2(-h/halo);
    return base+vec3(1.68,1.91,1.98)*sunlight*(.00135/width)*exp2(-limb*limb/(width*width));
}
