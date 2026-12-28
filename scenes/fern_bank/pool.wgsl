@group(3) @binding(9) var Underwater:texture_2d<f32>;

// One texel spans 8 1/3 mm in both axes. A positive fourth component
// distinguishes a return from empty space at the edge of the chart.
fn bed_at(xz:vec2f)->vec4f {
    let dims=vec2f(textureDimensions(Underwater));
    let st=clamp(bed_uv(xz)*dims-.5,vec2f(0.),dims-1.001);
    let ij=vec2i(st);
    let f=fract(st);
    let a=textureLoad(Underwater,ij,0);
    let b=textureLoad(Underwater,ij+vec2i(1,0),0);
    let c=textureLoad(Underwater,ij+vec2i(0,1),0);
    let d=textureLoad(Underwater,ij+vec2i(1,1),0);
    return mix(mix(a,b,f.x),mix(c,d,f.x),f.y);
}
// Intersect the refracted ray in world space. An on-screen bank can
// occlude a submerged point in the air view, yet leave this path clear.
fn river_bed(p:vec3f,d:vec3f,base:vec4f)->vec4f {
    let dy=max(.152,-d.y);
    let wave=p.y-level();
    let start=bed_at(p.xz);
    if start.w<=.001 {return vec4f(base.rgb,.002);}
    var old=start;
    var gap=max(0.,start.w-.012+wave);
    var path=0.;
    var bound=0.;
    var found=false;
    for(var j=0u;j<14u;j++) {
        let stride=clamp(.734*gap/dy,.013,.32);
        let t=path+stride;
        let q=bed_at(p.xz+d.xz*t);
        let error=q.w-.012+wave-dy*t;
        if error<=0. {
            found=true;
            bound=t;
            break;
        }
        path=t;
        gap=error;
        old=q;
    }
    if !found {return vec4f(old.rgb,path);}
    // A short bisection catches the first surface at a vertical step.
    for(var k=0u;k<5u;k++) {
        let t=.5*(path+bound);
        let q=bed_at(p.xz+d.xz*t);
        if q.w-.012+wave>dy*t {path=t;old=q;}
        else {bound=t;}
    }
    return vec4f(old.rgb,.5*(path+bound));
}
