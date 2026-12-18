// Inserts study fork of ../../orbital_burn/fitted-lamps.wgsl: markerLight
// scales the name lamp's tube in the sign shot.
// Both the visible panes and the two light integrators use these eight
// quads. Their bounds do not overlap across the ship's four fixture pairs.
@group(1) @binding(10) var<storage,read> Lamps:array<vec4u>;
fn strip_load(i:u32)->u32 {return Lamps[24u+(i>>2u)][i&3u];}
struct WorkLight { offset:vec3f, u:vec3f, v:vec3f, energy:vec3f }
fn workRadiance(paint:vec3f)->vec3f {
    return (46.*bus)*pow(paint,vec3f(2.2));
}
fn podBurner(p:vec3f)->bool {return abs(p.x)>1. && p.z< -.43;}
fn bankedBurner(p:vec3f)->vec3f {
    let r=length(p.xy);
    return vec3f(.72,.112,.006)*(.43+.18*cos(r*223.)+1.24*exp(-r*39.));
}
fn markerLight(p:vec3f,paint:vec3f,code:u32)->vec3f {
    let badge=code==0u && abs(p.z-1.049)<.052 && abs(p.x)<.41;
    let cabin=p.z>1.661 && p.z<2.11 && abs(p.x)<.20 && p.y>.25 && p.y<.682-.729*(p.z-1.692);
    let lit=pow(paint,vec3f(2.2))*2.6*select(1.,bus,badge || cabin);
    // Inserts: the sign shot drives the name lamp's tube with its own
    // strike curve (Lens[17].xyz). Other shots return the original term.
    if badge && (u32(Lens[11].x)&1u)!=0u {return lit*Lens[17].xyz;}
    return lit;
}
// Sample in the fixed frame of the glass. Wrap azimuth but clamp the
// two end plates separately. Both maps carry radiance at unit power.
fn bulbSample(image:texture_2d<f32>,p:vec3f)->vec3f {
    let size=vec2i(textureDimensions(image));
    let phi=atan2(p.y,select(p.x,.000001,dot(p.xy,p.xy)<1.e-12));
    let uv=vec2f(.5+phi*.159154943,(-p.z-1.354)/.773);
    let q=uv*vec2f(size)-.5;
    let x=i32(floor(q.x));
    let y=i32(floor(q.y));
    let i=vec2i(x,x+1)&vec2i(size.x-1);
    let j=clamp(vec2i(y,y+1),vec2i(0),vec2i(size.y-1));
    let f=fract(q);
    let a=mix(textureLoad(image,vec2i(i.x,j.x),0),textureLoad(image,vec2i(i.y,j.x),0),f.x);
    let b=mix(textureLoad(image,vec2i(i.x,j.y),0),textureLoad(image,vec2i(i.y,j.y),0),f.x);
    return power*mix(a.rgb,b.rgb,f.y);
}
fn workLight(p:vec3f,normal:vec3f)->WorkLight {
    let bay=select(select(0u,select(1u,2u,p.z>1.5),p.z>.5),3u,abs(p.x)>.9);
    let fixture=2u*bay+u32(p.x>0.);
    let i=3u*fixture;
    let a=bitcast<vec4f>(Lamps[i]);
    let b=bitcast<vec4f>(Lamps[i+1u]);
    let c=bitcast<vec4f>(Lamps[i+2u]);
    let delta=a.xyz-p;
    let range=1.-smoothstep(.154*.154,.245*.245,dot(delta,delta));
    var dark:WorkLight;
    if range<=0. || bus<=0. {return dark;}
    let span=visibleStrip(fixture,delta,b.xyz,c.xyz,normal);
    if span.y<.001 {return dark;}
    let light=workRadiance(vec3f(a.w,b.w,c.w));
    return WorkLight(delta+span.x*b.xyz,span.y*b.xyz,c.xyz,range*light);
}
