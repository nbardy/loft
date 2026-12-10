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
fn uv_at(p:vec3f)->vec2f {
    var q=p.xz*.25;
    // Beyond the single channel, continue sampling only its cooled apron.
    let over=q.x-clamp(q.x,0.,1.);
    q.x=clamp(q.x,0.,1.)-sign(over)*.14*abs(sin(over/.14));
    return {{ADVECT}}(q,frame.eye.w);
}

struct TerrainPoint {
    @builtin(position) clip:vec4f, @location(0) world:vec3f,
    @location(1) @interpolate(flat) stone:u32
}
fn project_point(p:vec3f,stone:u32)->TerrainPoint {
    let eye={{EYE_AT}}();let forward=normalize({{FOCUS}}()-eye);
    let right=normalize(cross(forward,vec3f(0,1,0)));let up=cross(right,forward);
    let aspect=f32(frame.size.x)/f32(frame.size.y);
    let dir=p-eye;let z=dot(dir,forward);
    return TerrainPoint(vec4f(2.*dot(dir,right)/(.64*aspect),2.*dot(dir,up)/.64,z-.1,z),p,stone);
}
fn random(key:u32)->f32 {
    var h=key*747796405u+2891336453u;
    h=((h>>((h>>28u)+4u))^h)*277803737u;
    return f32((h>>22u)^h)/4294967296.;
}
// Five unequal fracture planes around a tilted cap. Each stone has real
// faces at the margin, sharing the terrain depth buffer with the skins.
fn clinker(index:u32)->TerrainPoint {
    let rock=index/60u;
    let key=rock*85u;
    let z=-1.+6.9*random(key+1u);
    let y=z*.25;
    let channel={{CHANNEL}}(y);
    let centre=4.*channel.x;
    let side=select(-1.,1.,random(key+2u)>.5);
    let band=channel.y;
    let margin=4.*band+.16*(random(key+3u)-.5)+.41*pow(random(key+4u),3.);
    let x=centre+side*select(margin,.82*margin,rock%17u==0u);
    let home=vec3f(x,0,z);
    let s=surface_map(LavaRelief,uv_at(home));
    let chunk=.009+.067*pow(random(key+6u),3.);
    let scale=vec3f(chunk*(.65+.8*random(key+7u)),chunk*(.45+.7*random(key+8u)),chunk);
    let rim_index=(index%60u)/12u;
    let j=index%12u;
    let slot=array(0u,1u,6u,0u,6u,5u,5u,6u,10u,0u,11u,1u)[j];
    let k=(rim_index+slot%5u)%5u;
    let angle=6.2831853*(f32(k)+.42*random(key+13u+k)+random(key+12u))/5.;
    let r=.64+.53*random(key+19u+k);
    let d=r*vec2f(cos(angle),sin(angle));
    var local=vec3f(d.x,-.22,d.y);
    if slot>=5u {local=vec3f(.68*d.x+.12,.47+.63*random(key+28u+k),.74*d.y+.11);}
    if slot==10u {local=vec3f(.15,1.26,-.09);}
    if slot==11u {local=vec3f(0,-.36,0);}
    return project_point(vec3f(x,s.x-.004-.29*chunk,z)+local*scale,rock+1u);
}
@vertex fn terrain(@builtin(vertex_index) id:u32)->TerrainPoint {
    if id>=276480u {return clinker(id-276480u);}
    let q=id/6u;
    let grid=vec2u(q%240u,q/240u);
    let corner=array(vec2f(0,0),vec2f(1,0),vec2f(1,1),vec2f(0,0),vec2f(1,1),vec2f(0,1))[id%6u];
    let film=((vec2f(grid)+corner)/vec2f(240,192)-.5)*vec2f(1.15,1.55);
    let eye={{EYE_AT}}();let forward=normalize({{FOCUS}}()-eye);
    let right=normalize(cross(forward,vec3f(0,1,0)));let up=cross(right,forward);
    let aspect=f32(frame.size.x)/f32(frame.size.y);
    let ray=forward+.64*(film.x*aspect*right+film.y*up);
    var p=eye+ray*((.105-eye.y)/ray.y);
    p.y=surface_map(LavaRelief,uv_at(p)).x;
    return project_point(p,0u);
}
fn mineral(p:vec3f)->f32 {
    let b=vec3u(vec3i(floor(p)));
    let f=fract(p);let w=f*f*(3.-2.*f);
    let i=dot(b,vec3u(1,193,1733));
    var pair=vec2f(0);
    for(var j=0u;j<2u;j++){
        let k=i+j*1733u;
        pair[j]=mix(mix(random(k),random(k+1u),w.x),mix(random(k+193u),random(k+194u),w.x),w.y);
    }
    return mix(pair.x,pair.y,w.z);
}
fn grain_slope(q:vec2f)->vec2f {
    return vec2f(.10*cos(91.*q.x+17.*sin(q.y*8.))+.053*cos(232.*q.x+87.*q.y),
                 .08*cos(115.*q.y+6.*sin(q.x*12.))+.061*cos(207.*q.y-53.*q.x));
}
// Blend signed gradients in three orthogonal projections and reproject into
// the face tangent plane. A steep face retains its own physical texture scale.
fn rock_normal(p:vec3f,n:vec3f)->vec3f {
    let w=pow(abs(n),vec3f(4.));
    let a=grain_slope(p.yz); let b=grain_slope(p.xz); let c=grain_slope(p.xy);
    let g=(w.x*vec3f(0,a)+w.y*vec3f(b.x,0,b.y)+w.z*vec3f(c,0))/(w.x+w.y+w.z);
    return normalize(n+g-n*dot(n,g));
}
@fragment fn night_flow(hit:TerrainPoint)->@location(0) vec4f {
    let p=hit.world;let eye={{EYE_AT}}();let v=normalize(eye-p);
    let uv=uv_at(p);
    let s=surface_map(LavaRelief,uv);let b=surface_map(LavaNormal,uv);
    let bounce=surface_map(LavaBounce,uv);
    let face=normalize(cross(dpdy(p),dpdx(p)));
    let geom=select(-face,face,dot(face,v)>0.);
    let baked=lava_advected_normal(b.xyz,p.xz*.25,frame.eye.w);
    var n=normalize(mix(rock_normal(p,geom),baked,smoothstep(.26,.78,geom.y)));
    var rough=b.w;var k=s.y;var pit=s.w;
    var clast_light=vec3f(0);
    if hit.stone!=0u {
        let chip=mineral(p*102.);
        let grains=mineral(p*268.);
        let dent=vec3f(chip-.5,grains-.5,mineral(p*87.+6.)-.5);
        n=normalize(rock_normal(p,geom)+1.22*(dent-geom*dot(geom,dent)));
        rough=.75+.15*random(hit.stone);pit=.43;
        let crust=clamp(15.*(p.y-s.x)+.75*chip+.35*grains,0.,1.);
        let ember=hit.stone%11u==0u && s.y>840.;
        k=select(550.,mix(1330.,750.,crust),ember);
        let inward=normalize(vec3f(2.-p.x,-.15,.15));
        clast_light=(.007+.040*chip*grains)*vec3f(.75,.84,1.)
            +vec3f(.30,.060,.008)*max(0.,dot(inward,n))*smoothstep(850.,1250.,s.y);
    }
    let overcast=normalize(vec3f(-.53,.48,.72));
    let sky=clamp(bounce.w,.12,1.);
    let reflected=vec3f(1.15,1.4,1.85)*{{BASALT}}(n,v,overcast,rough,pit)
        +vec3f(.005,.006,.009)*sky+{{GLASS}}(n,v,rough,.28+.72*sky);
    let color=clast_light+reflected+.00062*max(vec3f(0),{{RADIATOR}}(k)+bounce.rgb);
    return vec4f(color,distance(p,eye));
}
