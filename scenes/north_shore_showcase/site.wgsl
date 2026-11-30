// Coordinates in metres. Stream flows toward +Z through the clearing.
const PI=3.14159265; const TURN=6.2831853;
const OPENING=vec3f(-0.434,0.611,-0.662);
const ZENITH=vec3f(10.8,11.0,10.1);
const SHRINE=vec3f(0.94,0,-0.75);
fn hash_u(x:u32)->u32 {
    var h=x^(x>>16u); h*=0x7feb352du; h^=h>>15u; h*=0x846ca68bu; return h^(h>>16u);
}
fn rnd(x:u32)->f32 { return f32(hash_u(x)>>8u)/16777216; }
fn nh(p:vec2i)->f32 { return rnd(bitcast<u32>(p.x)*73856093u^bitcast<u32>(p.y)*19349663u); }
fn noise(p:vec2f)->f32 {
    let i=vec2i(floor(p)); let t=fract(p); let f=t*t*(3-2*t);
    return mix(mix(nh(i),nh(i+vec2i(1,0)),f.x),mix(nh(i+vec2i(0,1)),nh(i+1),f.x),f.y);
}
fn fb(p:vec2f)->f32 { return 0.54*noise(p)+0.28*noise(p*2.11+3.1)+0.13*noise(p*4.36-0.5)+0.05*noise(p*9.04); }
fn creek(z:f32)->f32 { return -1.01+0.83*sin(z*0.34-0.6)+0.55*sin(z*0.68); }
fn terrain(xz:vec2f)->f32 {
    let bank=smoothstep(0.70,2.12,abs(xz.x-creek(xz.y))+0.56*(noise(xz*1.3)-0.5));
    return -0.34+bank*(0.48+0.63*fb(xz*0.45))+max(0.0,-xz.y-4)*0.045;
}
fn stand_seed(i:u32)->vec4f {
    let cell=vec2f(f32(i%12u)-5.5,f32(i/12u));
    var x=(cell.x+0.68*(rnd(23u*i)-0.5))*2.5;
    var z=-3.3-(cell.y+0.67*(rnd(47u*i)-0.5))*2.9;
    var r=0.11+0.54*pow(rnd(i+715u),2.6);
    if i>=4u && z < -8.5 && abs(x-creek(z))<1.0 {x+=sign(x-creek(z))*1.5;}
    if i==0u { x=-2.56; z=-0.09; r=0.39; }
    if i==1u { x=3.15; z=-1.65; r=0.43; }
    if i==2u { x=-4.1; z=1.3; r=0.55; }
    if i==3u { x=4.55; z=1.05; r=0.45; }
    if i==4u { x=-2.73;z=1.63;r=.110; }
    return vec4f(x,terrain(vec2f(x,z))-0.10,z,r);
}
fn creek_window(p:vec2f)->f32 {
    return length(vec2f((p.x-creek(p.y)-1.8)/3.5,(p.y-1.6)/6.3));
}
fn sky_lai(p:vec3f,w:vec3f)->f32 {
    let proj=p.xz+w.xz*(max(0.0,6.8-p.y)/max(0.15,w.y));
    let aperture=fb(proj*0.21+vec2f(2.7,1.8));
    // The creek breaks the canopy. Project each receiver ray onto the
    // overstory so the opening illuminates surfaces according to position.
    let window=creek_window(proj);
    let forest=mix(.18,6.1,smoothstep(.35,.66,aperture));
    return mix(forest,.11,.67*(1-smoothstep(.38,1.14,window)));
}
fn open_sky(p:vec3f)->f32 { return canopy_gap(OPENING.y,sky_lai(p,OPENING),0.78); }
struct EcoCell { hydro:vec4f, cover:vec4f }
fn eco_index(xz:vec2f)->u32 {
    let c=vec2u(clamp((xz-vec2f(-16,-25))*2,vec2f(0),vec2f(63))); return c.x+64u*c.y;
}
// Isotropic lattice noise keeps a single projection from stretching into
// streaks on the front slope of a rock.
fn lattice(p:vec3i)->f32 {return rnd(bitcast<u32>(p.x)*0x8da6b343u ^ bitcast<u32>(p.y)*0xd8163841u ^ bitcast<u32>(p.z)*0xcb1ab31fu);}
fn grain3(p:vec3f)->f32 {
    let i=vec3i(floor(p)); let s=fract(p); let f=s*s*(3-2*s);
    let a=mix(lattice(i),lattice(i+vec3i(1,0,0)),f.x);
    let b=mix(lattice(i+vec3i(0,1,0)),lattice(i+vec3i(1,1,0)),f.x);
    let c=mix(lattice(i+vec3i(0,0,1)),lattice(i+vec3i(1,0,1)),f.x);
    let d=mix(lattice(i+vec3i(0,1,1)),lattice(i+1),f.x);
    return mix(mix(a,b,f.y),mix(c,d,f.y),f.z);
}
fn rock_shape(id:u32)->vec4f {
    let bank=select(-1.0,1.0,(id&1u)==0u);
    var z=mix(4.7,-19.0,rnd(id*13u+24u)); var x=creek(z)+bank*(0.5+3.35*rnd(id+41u));
    var r=0.12+0.76*pow(rnd(id+931u),1.75);
    if id==0u { x=SHRINE.x; z=SHRINE.z; r=1.06; }
    if id==1u { x=-1.62; z=1.22; r=0.78; }
    if id==2u { x=2.12; z=1.01; r=0.66; }
    if id==3u { x=-0.65; z=2.85; r=0.56; }
    return vec4f(x,terrain(vec2f(x,z))-r*0.10,z,r);
}
fn shrine_floor()->f32 {
    let r=rock_shape(0u); return r.y+r.w*(0.66+0.21*rnd(14u))+0.073;
}

fn cedar_species(id:u32)->bool {return id<4u || (id>4u && rnd(id+1073u)>.32);}
fn frond_age(id:u32)->f32 {return clamp(f32(id%12u)/11.0+.05*(rnd(id+41u)-.5),0,1);}
fn colonization(uv:vec2f,p:vec3f,id:u32,eco:EcoCell)->f32 {
    let a=TURN*uv.x;let k=f32(id);
    let margin=.60+.065*sin(3*a+k)+.043*sin(5*a-.71*k)+.024*sin(11*a+.7*k)
        +.044*(fb(p.xz*11+vec2f(p.y*6,k))-.5)-.08*(eco.hydro.w-.5);
    return (uv.y-margin)*smoothstep(-.16,.18,p.y) - .18*(1-smoothstep(-.16,.18,p.y));
}
fn creek_wave(xz:vec2f)->vec3f {
    let w1=obstacle_wake(xz-vec2f(-1.62,1.22),.78);
    let w2=obstacle_wake(xz-vec2f(-.65,2.85),.56);
    let w3=obstacle_wake(xz-vec2f(creek(-3.1),-3.1),.47);
    let drop=tanh((xz.y+.55)*3);
    return vec3f(.095+max(0.0,-xz.y-4)*.044-.027*drop,0,select(0.0,-.044,xz.y< -4)-.081*(1-drop*drop))+w1+w2+w3;
}
fn creek_foam(p:vec3f)->f32 {
    let d=creek_wave(p.xz);let shear=smoothstep(.044,.12,length(d.yz))*exp(-.73*pow(abs(p.x-creek(p.z)),2));
    return riffle_foam(p.xz,shear);
}
