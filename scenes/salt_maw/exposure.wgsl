@group(1) @binding(0) var<storage,read_write> FilmState:array<vec4f>;
@group(1) @binding(1) var<storage,read> ContactLog:array<vec4u>;
@group(1) @binding(2) var<storage,read> Touch:array<vec4u>;
@group(1) @binding(3) var<storage,read> BedFilm:array<vec4f>;
{{RESIDENCE}}
fn edge_film(x:u32,y:u32,h:f32)->f32 {
    let a=96u*y;
    return mix(BedFilm[a+x].x,BedFilm[a+(x+1u)%96u].x,h);
}
fn lift_film(i:u32)->f32 {
    let row=f32(i/241u);
    if row<=85. || row>=400. {return 0.;}
    // Wrap at the duplicated meridian before interpolating. The two
    // vertices at the join must get the exact same optical density.
    let u=f32((i%241u)%240u)*.4;
    let v=(row-85.)*.2;
    let lo=edge_film(u32(u),u32(v),fract(u));
    let hi=edge_film(u32(u),u32(v)+1u,fract(u));
    let fade=smoothstep(85.,105.,row)*(1.-smoothstep(380.,400.,row));
    return fade*mix(lo,hi,fract(v));
}
fn impression(v:vec4u,i:u32)->f32 {
    return f32((v[i/4u]>>(8u*(i%4u)))&255u)/255.;
}
fn trace_at(i:u32,t:f32)->vec4f {
    let f=(t-7.)*4.;
    if f<0. {return vec4f(0);}
    let j=min(14u,u32(f));
    let v=ContactLog[i];
    let z=mix(impression(v,j),impression(v,j+1u),saturate(f-f32(j)));
    return vec4f(z*pow(.9,max(0.,f-15.))*{{FEEDING}}().y,0,0,0);
}
fn deposited(i:u32,t:f32,duration:f32)->vec4f {
    let mark=Touch[i];
    if t<=7. || all(mark==vec4u(0)) {return vec4f(0);}
    var film=vec2f(0);
    var source=0.;
    for(var j=0u;j<16u;j++){
        let dt=clamp(t-7.-.25*f32(j),0.,.25);
        if dt<=0. {break;}
        source=impression(mark,j);
        film=film_step(film,12.*source,dt,duration);
    }
    if t>11. {
        source=0.;
        film=film_step(film,0.,t-11.,duration);
    }
    return vec4f((film.x+film.y)*{{FEEDING}}().y,film,source);
}
@compute @workgroup_size(128) fn expose(@builtin(global_invocation_id) id:vec3u){
    let i=id.x;
    if i>=150721u {return;}
    let t=clamp(frame.eye.w,0.,53.);
    let drying={{DRYING}}();
    var load:vec4f;
    if drying>0. {load=deposited(i,t,drying);}
    else {load=trace_at(i,min(t,13.));}
    let coat={{POWDER}}().x;
    if coat>0. {
        let dry=coat*lift_film(i);
        load.x+=dry;
        load.z+=dry;
    }
    FilmState[i]=load;
}
