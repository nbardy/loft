// Engine study fork of ../../camera/mesh.wgsl: the hinge circle (ENGINE_HINGE) and the draw boundaries
// (ENGINE_HULL_VERTICES, ENGINE_GEAR_START) come from the block in gen/view.wgsl, so a shape can move the hinges
// and the feed tubes can add vertices.
// Camera study fork of ../../orbital_burn/fitted-mesh.wgsl: the arms' opening can
// be set for a shot. Lens row 14 = (opening, release start, release end, 0); a
// negative opening is the film (the swarm's drive). From release start to end
// (film seconds) the set opening blends back to the drive. Light transfer
// follows the same opening, so the posed arms are lit where they are.
fn armOpening()->f32 {
    let held=Lens[14];
    if held.x<0. {return Vessel[0].drive.x;}
    return mix(held.x,Vessel[0].drive.x,smoothstep(held.y,held.z,instant));
}
// xyzw = position/material, normal/emission, pigment/hinge cosine,
// chart/hinge sine/moving. Keep the material frame in rest coordinates.
struct Fitting { p:vec4f, n:vec4f, rgb:vec4f, plate:vec4f }
@group(1) @binding(3) var<storage,read> Vertices:array<Fitting>;
@group(1) @binding(4) var<storage,read> Corners:array<u32>;

@group(1) @binding(8) var<storage,read> Gear:array<Fitting>;
// The optional gear sits between the hull and the two glazing draws.
// Keep the draw boundaries shared by the light, lens and colour passes.
const HULL_VERTICES=ENGINE_HULL_VERTICES;
const GEAR_START=ENGINE_GEAR_START;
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
    let a=.79*armOpening();
    let r=d.x*cos(a)+d.z*sin(a);
    return vec3f(r*cs+d.y*vec2f(-cs.y,cs.x),d.x*sin(a)-d.z*cos(a));
}
fn position(v:Fitting)->vec3f {
    if v.plate.w==0. {return v.p.xyz;}
    let cs=vec2f(v.rgb.w,v.plate.z);
    let q=v.p.xyz+vec3f(bend(v.p.z).x-ENGINE_HINGE,0.,-1.354);
    return swivel(q,cs)+vec3f(ENGINE_HINGE*cs,-1.354);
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
    let load=armOpening();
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
