// Centimetre-scale redistribution is amortised across the participating
// medium. The same crest shapes the light in the column and on the bed.
// The finest waves can focus on a blade but wash out over a 4 cm cube.
const WET_DIMS=vec3u(160,40,400);
fn wet_corner()->vec3f {return vec3f(-3.2,level()-1.6,-11.8);}
fn wet_index(q:vec3u)->u32 {return q.x+160u*q.y+6400u*q.z;}
fn wet_position(i:u32)->vec3f {
    let q=vec3u(i%160u,(i/160u)%40u,i/6400u);
    return wet_corner()+.04*(vec3f(q)+.5);
}
@group(2) @binding(2) var<storage,read_write> OutColumn:array<vec4f>;
@compute @workgroup_size(128) fn light_water(@builtin(global_invocation_id) g:vec3u){
    if !diving() {return;}
    let sun=sunlight();
    let p=wet_position(g.x);
    let h=level()-p.y;
    let w=ripple_focus(p,sun,h,.0226,clock_s());
    let plane=-refract(-sun,UP,1./WATER_IOR);
    let ray=normalize(mix(plane,w.light,Controls[8].y));
    let top=p+ray*(h/ray.y);
    let tint=beam_transmission(on_shadow_map(top));
    let convergence=mix(1.,w.gain,Controls[8].y);
    let density=(1.-dielectric_fresnel(sun.y,1./WATER_IOR))*convergence;
    let bed=depth_test(on_shadow_map(p));
    let light=incident_probe(top+.092*UP);
    let sky=diffuse_irradiance(light,UP);
    let diffuse=dot(sky,vec3f(.193,.672,.135));
    OutColumn[g.x]=vec4f(tint*density*(.327+.673*bed),diffuse);
}
@group(1) @binding(3) var<storage,read> ColumnLight:array<vec4f>;
fn filtered_light(p:vec3f)->vec4f {
    let u=clamp((p-wet_corner())*25.-.5,vec3f(0.),vec3f(WET_DIMS-1u));
    let q=min(vec3u(u),WET_DIMS-2u);
    let d=u-vec3f(q);
    let i=wet_index(q);
    let a=mix(ColumnLight[i],ColumnLight[i+1u],d.x);
    let b=mix(ColumnLight[i+160u],ColumnLight[i+161u],d.x);
    let c=mix(ColumnLight[i+6400u],ColumnLight[i+6401u],d.x);
    let e=mix(ColumnLight[i+6560u],ColumnLight[i+6561u],d.x);
    return mix(mix(a,b,d.y),mix(c,e,d.y),d.z);
}
