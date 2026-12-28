@group(3) @binding(12) var WaterZ:texture_depth_2d;
fn refracted_slope()->vec2f {
    let flat=-refract(-sunlight(),UP,1./WATER_IOR);
    return flat.xz/flat.y;
}
fn water_z(xz:vec2f)->f32 {
    let dim=vec2i(textureDimensions(WaterZ));
    let uv=bed_uv(xz);
    if any(abs(uv-.5)>=vec2f(.5)) {return 4.;}
    return 4.*textureLoad(WaterZ,vec2i(uv*vec2f(dim)),0);
}
// The shadow chart stores vertical depth along the refracted mean sun.
// The actual path has a different slope. At a blocker of vertical depth b,
// its projected displacement is (h-b)*(slope-mean). Two corrections
// and a receiver-plane comparison retain contact even on the steep banks.
fn wet_shadow(p:vec3f,n:vec3f,d:vec3f,count:u32)->f32 {
    let plane=refracted_slope();
    let ray=d.xz/max(d.y,.061);
    let h=max(0.,level()-p.y);
    let centre=p.xz+h*plane;
    var offset=centre;
    var span=0.;
    for(var i=0u;i<2u;i++) {
        span=max(0.,h-water_z(offset));
        offset=centre+span*(ray-plane);
    }
    let cosine=dot(n,vec3f(plane.x,1.,plane.y));
    let side=select(-1.,1.,cosine>=0.);
    let deriv=side*n.xz/max(.31,abs(cosine));
    let z=h-(.0037+.004*length(deriv));
    if count==1u {return step(z,water_z(offset));}
    let r=sqrt(.000038+.000166*span*span);
    var sum=0.;
    for(var i=0u;i<count;i++) {
        let delta=polar(f32(i)*2.39996323)*sqrt((f32(i)+.5)/f32(count))*r;
        let depth=z+dot(offset-centre+delta,deriv);
        sum+=step(depth,water_z(offset+delta));
    }
    return sum/f32(count);
}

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
    let bed=wet_shadow(p,UP,ray,1u);
    let light=incident_probe(top+.092*UP);
    let sky=diffuse_irradiance(light,UP);
    let diffuse=dot(sky,vec3f(.193,.672,.135));
    OutColumn[g.x]=vec4f(tint*density*bed,diffuse);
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
