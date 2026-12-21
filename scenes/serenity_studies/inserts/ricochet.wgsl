fn hash1(n:f32)->f32 {return fract(sin(n*127.1+311.7)*43758.5453);}

// The engine and macro lens use the same gas, in bore radii. Interpolate
// eight lattice nodes with two four-wide hashes. No screen-space noise.
fn boreNoise(p:vec3f)->f32 {
    let i=floor(p);
    let f=fract(p);
    let u=f*f*(3.-2.*f);
    let a=dot(i,vec3f(1.,157.,113.))+vec4f(0.,1.,157.,158.);
    let n=mix(fract(sin(a)*43758.5453),fract(sin(a+113.)*43758.5453),u.z);
    let b=mix(n.xz,n.yw,u.x);
    return mix(b.x,b.y,u.y);
}

// Local +z points aft. Equal-angle chords preserve both tangential
// velocity components and reverse the normal component on every impact.
struct Flight {
    axial:f32, start:f32, rate:f32, angle:f32, turn:f32,
    radial:f32, size:f32, wake:f32, seed:f32
}
fn flight(k:u32,count:u32,bore:f32,speed:f32)->Flight {
    let seed=f32(k);
    let stream=k%5u;
    let tier=select(select(0u,1u,stream>=2u),2u,stream==4u);
    let size=vec3f(.00031,.00105,.00186)[tier]*(.82+.34*hash1(seed+2.));
    let duration=vec3f(.113,.328,.486)[tier]*(.8+.29*hash1(seed+23.));
    let start=(f32(k/5u)+.43*hash1(seed+32.)+.62*f32(stream))/f32((count+4u-stream)/5u);
    let turn=select(-1.,1.,hash1(seed+7.)>.5)*mix(1.3,2.66,hash1(seed+5.));
    let r=bore-.78*size;
    let v=speed*array<f32,5>(1.39,1.57,1.07,.97,.76)[stream];
    let rate=v*(.67+.65*hash1(seed+18.))/(2.*r*abs(sin(.5*turn)));
    return Flight(v,start,rate,6.283185*hash1(seed+9.),turn,r,size,duration,seed);
}
fn phase(f:Flight,t:f32)->f32 {return t*f.rate+hash1(f.seed+21.)*17.;}
fn along(f:Flight,t:f32,span:f32)->f32 {
    return fract(f.start+(t*f.axial+.0026*sin(t*2.7+f.seed*1.9))/span);
}
fn direction(angle:f32)->vec2f {return vec2f(cos(angle),sin(angle));}
// In the fragment's moving tangent frame the ablation front is pale and
// razor-thin. Broken, tumbling slag can occult the hot gas behind it.
fn slag(f:Flight,t:f32,q:vec2f,foot:f32)->vec4f {
    let spin=t*(4.+hash1(f.seed+41.)*5.)+f.seed*2.7;
    let p=vec3f(q.x*.64,q.y*cos(spin),q.y*sin(spin))+f.seed*2.71;
    let grain=.68*boreNoise(p*1.71)+.32*boreNoise(p*4.17);
    let cut=abs(q.y+.17*q.x+.14*sin(spin));
    let edge=max(cut*(1.48+.39*sin(spin))+.30*q.x,abs(q.x+.41*q.y)*.68)
        +1.26*(grain-.5);
    let cover=saturate(.5+(1.-edge)*f.size/foot);
    let molten=smoothstep(.38,.74,grain+.18*q.x);
    let lip=smoothstep(.72,.97,edge);
    let fire=vec3f(2.,.46,.028)*molten+vec3f(1.55,1.13,.47)*lip;
    return cover*vec4f(fire+.023,2.3);
}

// Sample a cross-section perpendicular to the historical trajectory.
// Positive/negative offsets are physically different. Roll the expanding
// shear layer first, then let it tear into multiple hot strands and soot.
fn wake(f:Flight,t:f32,u:f32,d:f32,foot:f32)->vec4f {
    let a=u*12.+f.seed*5.;
    let bend=sin(a*1.81-t*3.)+.62*sin(a*3.47+t*2.5);
    let q=d-.41*u*bend;
    let uv=vec3f(a*.87-t*2.1,q*1.6,t*1.48+f.seed);
    let flake=.82*boreNoise(uv)+.48*boreNoise(uv.zxy*2.41)+.19*boreNoise(uv.yzx*4.91);
    let w=max(.66*foot/f.size,(.85-.52*u)*(.18+.66*flake));
    let v=q+.62*(flake-.72)+.19*bend;
    let tear=v-(.45+.49*bend)*(.62+u);
    let fire=exp(-2.1*v*v/(w*w))+.86*exp(-5.*tear*tear/(w*w));
    let hot=fire*smoothstep(.17,1.03,flake)*(1.-smoothstep(.065,.69,u));
    let gold=mix(vec3f(3.82,2.51,.96),vec3f(1.91,.25,.019),smoothstep(.055,.37,u));
    let width=.45+2.85*u;
    let billow=boreNoise(vec3f(a*.48+q*.25,d*.81,t*1.3));
    let dist=abs(v+.44*width*sin(a+t*1.58+q*.67))/width+.77*(billow-.53);
    let life=smoothstep(.03,.32,u)*(1.-smoothstep(.58,1.,u));
    let soot=life*(1.-smoothstep(.36,1.,dist))*smoothstep(.24,1.,flake);
    let rim=exp(-32.*(dist-.78)*(dist-.78))*life;
    let smoke=vec3f(.51,.109,.012)*rim*(.18+.82*billow)+vec3f(.018,.004,.001)*soot;
    return vec4f(gold*hot+smoke,soot*3.2+.12*hot);
}
