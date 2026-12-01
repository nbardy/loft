{{TRANSPORT}}
@group(1) @binding(5) var LavaBounce:texture_2d<f32>;
fn surface_map(tex:texture_2d<f32>,uv:vec2f)->vec4f {
    let q=fract(uv)*1024.-.5;
    let p=vec2i(floor(q));
    let f=fract(q);
    let mask=vec2i(1023);
    return mix(mix(textureLoad(tex,p&mask,0),textureLoad(tex,(p+vec2i(1,0))&mask,0),f.x),
               mix(textureLoad(tex,(p+vec2i(0,1))&mask,0),textureLoad(tex,(p+1)&mask,0),f.x),f.y);
}
fn uv_at(p:vec3f)->vec2f {return {{ADVECT}}(p.xz*.25,frame.eye.w);}

const FOCUS=vec3f(2.11,.12,1.92);
const EYE=FOCUS+vec3f(1.44,2.05,-2.48);
struct TerrainPoint { @builtin(position) clip:vec4f, @location(0) world:vec3f }
@vertex fn terrain(@builtin(vertex_index) id:u32)->TerrainPoint {
    // Project a 240 x 192 grid onto the base plane, leaving a margin for
    // displacement. Lift the vertices and let the raster depth test hide folds.
    let q=id/6u;
    let grid=vec2u(q%240u,q/240u);
    let corner=array(vec2f(0,0),vec2f(1,0),vec2f(1,1),vec2f(0,0),vec2f(1,1),vec2f(0,1))[id%6u];
    let film=((vec2f(grid)+corner)/vec2f(240,192)-.5)*vec2f(1.24,1.95);
    let aspect=f32(frame.size.x)/f32(frame.size.y);
    let forward=normalize(FOCUS-EYE);
    let right=normalize(cross(forward,vec3f(0,1,0)));
    let up=cross(right,forward);
    let ray=forward+.57*(film.x*aspect*right+film.y*up);
    var p=EYE+ray*((.12-EYE.y)/ray.y);
    p.y=surface_map(LavaRelief,uv_at(p)).x;
    let dir=p-EYE;
    let z=dot(dir,forward);
    return TerrainPoint(vec4f(2.*dot(dir,right)/(.57*aspect),2.*dot(dir,up)/.57,z-.1,z),p);
}
fn photographic(le:vec3f)->vec3f {
    let exposed=max(le,vec3f(0))*.0017;
    // Highlight scattering in the camera; chromaticity is preserved below the knee.
    return exposed+vec3f(.007*pow(max(0.,exposed.r-2.),1.45));
}

@fragment fn night_flow(hit:TerrainPoint)->@location(0) vec4f {
    let p=hit.world;
    let material_uv=uv_at(p);
    // Hot air bends sightlines by a fraction of a pixel near open vents.
    let local_heat=surface_map(LavaBounce,material_uv);
    let hot=smoothstep(8.,200.,local_heat.r);
    let shimmer=sin(dot(p.xz,vec2f(17.,11.))+frame.eye.w*2.3);
    let uv=material_uv+.65*hot*shimmer*dpdy(material_uv);
    let s=surface_map(LavaRelief,uv); let b=surface_map(LavaNormal,uv);
    let irradiance=local_heat;
    let n=lava_advected_normal(b.xyz,p.xz*.25,frame.eye.w); let v=normalize(EYE-p);
    let moon=normalize(vec3f(-.55,.53,.75));
    let sky=clamp(irradiance.w,0.,1.);
    let reflected=vec3f(3.8,4.0,4.4)*{{BASALT}}(n,v,moon,b.w,s.w)*(.35+.65*sky)
                +vec3f(.020,.022,.026)*(.25+.75*sky)*(1.-.65*s.w);
    let color=reflected+photographic({{RADIATOR}}(s.y)+irradiance.rgb);
    return vec4f(clamp(color,vec3f(0),vec3f(100)),1);
}
