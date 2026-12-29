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
// Interpolate four *tests*, each on the tangent plane at the texel's
// own centre. Blending depths at a submerged leaf would bridge open water.
fn wet_coverage(xz:vec2f,z:f32,deriv:vec2f)->f32 {
    let dim=vec2i(textureDimensions(WaterZ));
    let uv=bed_uv(xz);
    if any(abs(uv-.5)>=vec2f(.5)) {return 1.;}
    let uv_ij=uv*vec2f(dim)-.5;
    let ij=clamp(vec2i(floor(uv_ij)),vec2i(0),dim-2);
    let f=clamp(uv_ij-vec2f(ij),vec2f(0.),vec2f(1.));
    let slope=deriv*vec2f(9.6,19.2)/vec2f(dim);
    let a=z-dot(f,slope);
    let t=vec4f(a)+vec4f(0.,slope,slope.x+slope.y);
    let visited=4.*vec4f(textureLoad(WaterZ,ij,0),textureLoad(WaterZ,ij+vec2i(1,0),0),
                         textureLoad(WaterZ,ij+vec2i(0,1),0),textureLoad(WaterZ,ij+1,0));
    let s=step(t,visited);
    return mix(mix(s.x,s.y,f.x),mix(s.z,s.w,f.x),f.y);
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
        let candidate=h-water_z(offset);
        // A displaced miss means the ray clears the blocker. Iterating
        // again from zero would send it straight back into the shadow.
        if candidate<=0. {break;}
        span=candidate;
        offset=centre+span*(ray-plane);
    }
    let cosine=dot(n,vec3f(plane.x,1.,plane.y));
    let side=select(-1.,1.,cosine>=0.);
    let deriv=side*n.xz/max(.31,abs(cosine));
    let z=h-(.0037+.004*length(deriv));
    if count==1u {return step(z,water_z(offset));}
    let r=sqrt(.000038+.000166*span*span);
    let inv_c=1./f32(count);
    let base_z=z+dot(offset-centre,deriv);
    var sum=0.;
    if count>4u {
        let edge_start=count-4u;
        for(var i=edge_start;i<count;i++) {
            let delta=polar(f32(i)*2.39996323)*(sqrt((f32(i)+.5)*inv_c)*r);
            sum+=wet_coverage(offset+delta,base_z+dot(delta,deriv),deriv);
        }
        if sum==4. && span<=0. {return 1.;}
        if sum==0. && span>0. && step(base_z,water_z(offset))==0. {return 0.;}
        var dir=vec2f(1.,0.);
        for(var i=0u;i<edge_start;i++) {
            let delta=dir*(sqrt((f32(i)+.5)*inv_c)*r);
            dir=ga_next(dir);
            sum+=wet_coverage(offset+delta,base_z+dot(delta,deriv),deriv);
        }
        return sum*inv_c;
    }
    var dir=vec2f(1.,0.);
    for(var i=0u;i<count;i++) {
        let delta=dir*(sqrt((f32(i)+.5)*inv_c)*r);
        dir=ga_next(dir);
        sum+=wet_coverage(offset+delta,base_z+dot(delta,deriv),deriv);
    }
    return sum*inv_c;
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
    // The first submerged interval can start at the waterline. Both
    // sides read the same field, so crossing the interface is a pan.
    if !wilderness() || Controls[6].y==0. {return;}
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
    // water_column already integrates loss over vertical depth.
    // Only the extra path of the oblique beam belongs in this volume.
    let slant=exp(-h*(1./ray.y-1.)*DOWNWELLING);
    OutColumn[g.x]=vec4f(tint*density*bed*slant,diffuse);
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
