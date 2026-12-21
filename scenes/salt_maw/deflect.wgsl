{{ROUND_INFO}}
{{PHASE}}
struct Ejection { start:vec4f, velocity:vec4f, record:vec4f }
@group(1) @binding(0) var<storage,read_write> Flights:array<Ejection>;
@group(1) @binding(1) var<storage,read_write> LandingGrid:array<atomic<u32>>;
@group(1) @binding(2) var<storage,read_write> Detour:array<vec4f>;
@group(1) @binding(3) var<storage,read_write> Impulse:array<vec4f>;
@group(1) @binding(4) var<storage,read> FlightStamp:array<vec4f>;
@group(1) @binding(5) var<storage,read> SandHistory:array<vec2f>;
@group(1) @binding(6) var<storage,read> SandPatch:array<vec2f>;
@group(1) @binding(7) var<storage,read> Flank:array<vec2u>;
fn bed_mix()->f32 {return {{MIXING}}();}
fn patch_domain()->vec4f {return {{DOMAIN}}();}
{{NOISE}}
{{SAMPLE}}
{{PATCH}}
{{DEPOSIT}}
{{TERRAIN}}
{{DRAG}}
fn forecast(xz:vec2f,t:f32)->f32 {return bed(xz,t);}
{{LANDING}}
fn column_depth(i:u32)->vec2f {
    let q=bitcast<vec2f>(Flank[i]);
    return vec2f(31.939-q.x,q.y-31.939);
}
{{OBSTACLE}}
{{POLAR}}
fn radius(cell:vec2i,j:u32)->f32 {
    return bitcast<f32>(Flank[radius_slot(cell,j)][u32(cell.x&1)]);
}
fn clear_at(p:vec3f,tick:u32)->vec2f {
    if tick<144u || tick>295u {return vec2f(0);}
    let y=i32(floor(2.*(p.y+8.)));
    if y<0 || y>=72 {return vec2f(0);}
    let j=tick-144u;
    let side=clear_slice(p.xz,-48.,.5,128u,9216u*j+128u*u32(y));
    let extent=FlightStamp[23].w;
    let toward=p.xz-BITE;
    let r=length(toward);
    if extent<=0. || p.y>extent || p.y< -7.75 || r>14.5 || r<.08 {return side;}
    let uv=polar(p);
    let c=vec2i(floor(uv));
    let weight=fract(uv);
    let values=vec4f(radius(c,j),radius(c+vec2i(1,0),j),
                     radius(c+vec2i(0,1),j),radius(c+vec2i(1),j));
    if min(min(values.x,values.y),min(values.z,values.w))<=0. {return side;}
    let at_y=mix(values.xy,values.zw,weight.y);
    let gap=mix(at_y.x,at_y.y,weight.x)+.087-r;
    // In a folded section the radial view alone could fill the arch.
    // Require the depth map to corroborate a large displacement.
    let near=length(side);
    if gap>near+1.1 || near>gap+1. {return side;}
    return toward*(max(0.,gap)/r);
}
fn free_edge(p:vec3f,t:f32,tick:u32)->vec3f {
    var edge=p;
    // Moving horizontally through the excavated foreslope on a
    // fraction of a tick made a rising clump hit the ground at once.
    // Find the outlet of the squeezed sand before starting a flight.
    for(var j=0;j<12;j++){
        let shift=clear_at(edge,tick);
        if dot(shift,shift)<1.e-12 {break;}
        let xz=edge.xz+shift*1.013;
        edge=vec3f(xz.x,forecast(xz,t)+.041,xz.y);
    }
    return edge;
}
fn driven(f:Ejection,wind:vec3f,age:f32,offset:vec3f)->vec3f {
    return ballistic_grain(f.start.xyz,f.velocity.xyz,age)+wind*wind_time(age)+offset;
}
@compute @workgroup_size(128) fn push_out(@builtin(global_invocation_id) id:vec3u){
    if !update_bank() {return;}
    let i=id.x;
    let slot=i+98304u;
    var f=Flights[slot];
    Impulse[i]=vec4f(0);
    if f.record.z!=8. {
        if step_u.iter==0u {
            for(var m=0u;m<128u;m++){Detour[m*49152u+i]=vec4f(0);}
        }
        return;
    }
    let wind=vec3f({{WEATHER}}().x,0,{{WEATHER}}().y);
    let delay=FlightStamp[23].z;
    let t=f.start.w;
    let phase=release_phase(t);
    let begin=u32(phase.x);
    f.start=vec4f(free_edge(f.start.xyz,t,begin+1u),t);
    Flights[slot].start=f.start;
    var n=0.;
    var travel=0.;
    var largest=0.;
    var peak=0.;
    var age=0.;
    var q=vec3f(0);
    var slip=vec2f(0);
    var arrived=false;
    for(var j=0u;j<128u;j++){
        let k=i+49152u*j;
        if arrived {Detour[k]=vec4f(q,0);continue;}
        let tick=begin+j+1u;
        let next=(f32(j+1u)-phase.y)/24.;
        let dt=next-age;
        let decay=exp(-dt/delay);
        let dx=(delay*(1.-decay))*slip;
        let guess=q+vec3f(dx.x,0,dx.y);
        let free=driven(f,wind,next,guess);
        var p=free;
        var floor_level=0.;
        // A rising bank carries the grain until the apex. Recheck
        // the flank every time the supported grain moves up a row.
        for(var a=0;a<6;a++){
            let shift=clear_at(p,tick);
            p+=vec3f(shift.x,0,shift.y);
            floor_level=forecast(p.xz,t+next);
            if p.y>=floor_level+.041 || f.velocity.y<=9.81*next {break;}
            p.y=floor_level+.041;
        }
        let correction=p.xz-free.xz;
        let shift=length(correction);
        let offset=guess+(p-free);
        Detour[k]=vec4f(offset,shift);
        n+=select(0.,1.,shift>0.);
        largest=max(largest,shift);
        travel+=shift;
        // A near-zero first substep can project a full grid cell.
        // Keep the non-penetration constraint and bound the impulse
        // inherited by the free flight after contact.
        let kicked=decay*slip+correction*min(24.,.84/max(dt,.00001));
        slip=kicked*min(1.,18./max(.001,length(kicked)));
        peak=max(peak,length(slip));
        if p.y<=floor_level {
            var lo=0.;
            var hi=1.;
            for(var m=0u;m<16u;m++){
                let u=.5*(lo+hi);
                let a=mix(age,next,u);
                let pos=driven(f,wind,a,mix(q,offset,u));
                if pos.y>forecast(pos.xz,t+a) {lo=u;}else{hi=u;}
            }
            let u=.5*(lo+hi);
            let hit=mix(age,next,u);
            let end=driven(f,wind,hit,mix(q,offset,u));
            distribute(end.xz,t+hit,4u);
            Flights[slot].velocity.w=hit;
            Flights[slot].record.w=end.y-forecast(end.xz,t+hit);
            arrived=true;
        }
        q=offset;
        age=next;
    }
    Impulse[i]=vec4f(n,travel,largest,select(-1.,peak,arrived));
}
