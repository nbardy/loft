fn gap_at(p:vec3f,v:vec3f,wind:vec3f,t:f32,age:f32,release:vec2f)->f32 {
    let x=sand_flight(p,v,age,wind,release);
    return x.y-forecast(x.xz,t+age);
}
fn impact(p:vec3f,v:vec3f,wind:vec3f,t:f32,release:vec2f)->f32 {
    var lo=0.;
    var hi=.125;
    for(var i=0;i<95;i++){
        if gap_at(p,v,wind,t,hi,release)<=0. {break;}
        lo=hi;
        hi+=.125;
    }
    for(var i=0;i<13;i++){
        let age=.5*(lo+hi);
        if gap_at(p,v,wind,t,age,release)>0. {lo=age;}else{hi=age;}
    }
    return .5*(lo+hi);
}
fn give(cell:vec2i,tick:u32,m:u32){
    // Keep exports in a separate ledger past the last tick. Clamping
    // cells to the nearest edge would build a spurious wall at the border.
    if any(cell<vec2i(0)) || any(cell>=vec2i(64,48)) {
        atomicAdd(&LandingGrid[961536u+tick],m);
    }else{
        atomicAdd(&LandingGrid[3072u*tick+u32(cell.y*64+cell.x)],m);
    }
}
fn distribute(xz:vec2f,sec:f32,units:u32){
    let domain={{DOMAIN}}();
    let q=(xz-domain.xy)/domain.z+vec2f(31.5,23.5);
    let cell=vec2i(floor(q));
    let f=vec2u(round(16.*fract(q)));
    let tick=u32(clamp(ceil(sec*24.),1.,312.));
    give(cell,tick,units*(16u-f.x)*(16u-f.y));
    give(cell+vec2i(1,0),tick,units*f.x*(16u-f.y));
    give(cell+vec2i(0,1),tick,units*(16u-f.x)*f.y);
    give(cell+1,tick,units*f.x*f.y);
}
