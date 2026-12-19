// Inserts study fork of ../../orbital_burn/fitted-mesh.wgsl for extras.loft: cabinDeform().
// xyzw = position/material, normal/emission, pigment/hinge cosine,
// chart/hinge sine/moving. Keep the material frame in rest coordinates.
struct Fitting { p:vec4f, n:vec4f, rgb:vec4f, plate:vec4f }
@group(1) @binding(3) var<storage,read> Vertices:array<Fitting>;
@group(1) @binding(4) var<storage,read> Corners:array<u32>;

@group(1) @binding(8) var<storage,read> Gear:array<Fitting>;
// The optional gear sits between the hull and the two glazing draws.
// Keep the draw boundaries shared by the light, lens and colour passes.
const HULL_VERTICES=467374u;
const GEAR_START=1890876u;
const GLASS_START=GEAR_START+15264u;
fn skipGear(id:u32)->bool {return !hangar && id>=GEAR_START && id<GLASS_START;}
fn corner(k:u32)->Fitting {
    if k>=HULL_VERTICES {return Gear[k-HULL_VERTICES];}
    return Vertices[k];
}

fn bend(z:f32)->vec2f {
    if z<=1.354 || z>=2.194 {return vec2f(0.);}
    let k=3.14159265/.84;
    let a=(z-1.354)*k;
    return .1*Vessel[0].drive.w*vec2f(sin(a),k*cos(a));
}
fn swivel(d:vec3f,cs:vec2f)->vec3f {
    let a=.79*Vessel[0].drive.x;
    let r=d.x*cos(a)+d.z*sin(a);
    return vec3f(r*cs+d.y*vec2f(-cs.y,cs.x),d.x*sin(a)-d.z*cos(a));
}
// Inserts study: the canopy reshaped for the cockpit shot (Lens[33].x on).
// Points near the canopy's glass line (in z-y) are carried from the film's
// line A-B to A'-B' (Lens[32]: A' z y, B' z y), keeping their distance
// from it; the weight fades over a band outside the glass and a narrow one
// inside, so the console and the toys behind it stay put.
const CANOPY_A=vec2f(2.143,.355);
const CANOPY_B=vec2f(1.834,.58);
fn cabinWeight(p:vec3f)->vec4f {
    let L=length(CANOPY_B-CANOPY_A); let u=(CANOPY_B-CANOPY_A)/L; let n=vec2f(u.y,-u.x);
    let q=vec2f(p.z,p.y)-CANOPY_A;
    let t=dot(q,u); let s=dot(q,n);
    let band=select(1.-smoothstep(.008,.02,-s),1.-smoothstep(.03,.08,s),s>=0.);
    let w=band*smoothstep(-.06,-.01,t)*(1.-smoothstep(L+.01,L+.06,t))*(1.-smoothstep(.2,.34,abs(p.x)));
    return vec4f(w,t,s,L);
}
fn cabinDeform(p:vec3f)->vec3f {
    if Lens[33].x<=0. {return p;}
    let k=cabinWeight(p);
    if k.x<=0. {return p;}
    let a=Lens[32].xy; let b=Lens[32].zw;
    let L2=length(b-a); let u2=(b-a)/L2; let n2=vec2f(u2.y,-u2.x);
    let moved=a+u2*(k.y*L2/k.w)+n2*k.z;
    let zy=mix(vec2f(p.z,p.y),moved,k.x);
    return vec3f(p.x,zy.y,zy.x);
}
fn cabinTurn(d:vec3f,p:vec3f)->vec3f {
    if Lens[33].x<=0. {return d;}
    let w=cabinWeight(p).x;
    if w<=0. {return d;}
    let u=normalize(CANOPY_B-CANOPY_A); let u2=normalize(Lens[32].zw-Lens[32].xy);
    let ang=w*(atan2(u2.y,u2.x)-atan2(u.y,u.x));
    let c=cos(ang); let sn=sin(ang);
    return vec3f(d.x,sn*d.z+c*d.y,c*d.z-sn*d.y);
}
// The cockpit set (Lens[33].y): the hull is not drawn at all; every hull
// vertex goes to one far point, so its triangles have no area in any pass.
fn position(v:Fitting)->vec3f {
    if Lens[33].y>0. {return vec3f(0.,-1000.,0.);}
    if v.plate.w==0. {return cabinDeform(v.p.xyz);}
    let cs=vec2f(v.rgb.w,v.plate.z);
    let q=v.p.xyz+vec3f(bend(v.p.z).x-.472,0.,-1.354);
    return swivel(q,cs)+vec3f(.472*cs,-1.354);
}
fn direction(d:vec3f,cs:vec2f,z:f32)->vec3f {
    if dot(cs,cs)<.5 {return d;}
    // Inverse transpose of the radial shear preserves grazing highlights.
    return normalize(swivel(d-vec3f(0.,0.,d.x*bend(z).y),cs));
}

struct LightPair { a:u32, b:u32, response:u32 }
@group(1) @binding(5) var<storage,read> Transfer:array<LightPair>;
struct Lighting { front:vec4f, rear:vec4f, lamp:vec2f }
fn expandLight(x:u32)->vec4f {
    let t=unpack4x8unorm(x);
    return vec4f(t.x,t.yzw*t.yzw);
}
fn posedLight(k:u32)->Lighting {
    if k>=HULL_VERTICES {
        let gear=vec4f(.83,.046,.042,.038);
        return Lighting(gear,gear,vec2f(0.));
    }
    let load=Vessel[0].drive.x;
    let stops=vec4f(0.,.46,.92,1.);
    let first=u32(load>.46)+u32(load>.92);
    let phase=(load-stops[first])/(stops[first+1u]-stops[first]);
    let t=k+first*HULL_VERTICES;
    let a=Transfer[t];
    let b=Transfer[t+HULL_VERTICES];
    let r=unpack4x8unorm(a.response).xy;
    let s=unpack4x8unorm(b.response).xy;
    return Lighting(mix(expandLight(a.a),expandLight(b.a),phase),
                    mix(expandLight(a.b),expandLight(b.b),phase),mix(r*r,s*s,phase));
}
