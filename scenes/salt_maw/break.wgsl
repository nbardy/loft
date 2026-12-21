// Correct the flight itself. At most one pass owns the final receipt.
struct Ejection { start:vec4f, velocity:vec4f, record:vec4f }
@group(1) @binding(0) var<storage,read_write> Flights:array<Ejection>;
@group(1) @binding(1) var<storage,read_write> LandingGrid:array<atomic<u32>>;
@group(1) @binding(2) var<storage,read_write> Backwash:array<vec4u>;
@group(1) @binding(3) var<storage,read_write> Blow:array<vec4f>;
@group(1) @binding(4) var<storage,read_write> Knock:array<vec4f>;
@group(1) @binding(5) var<storage,read> FlightStamp:array<vec4f>;
@group(1) @binding(6) var<storage,read> SandHistory:array<vec2f>;
@group(1) @binding(7) var<storage,read> Enclosure:array<vec4f>;
{{PHASE}}
{{KNOTS}}
{{NOISE}}
{{SAMPLE}}
{{DEPOSIT}}
fn separation()->vec2f{return {{SEPARATION}}();}
{{DISPERSE}}
{{DRAG}}
fn forecast(xz:vec2f,t:f32)->f32 {
    return sand_base(xz)+sand_profile(0u,length(xz),t).x+sand_profile(1u,length(xz-BITE),t).x;
}
{{LANDING}}
fn contact_plane(i:u32)->vec4f {return Enclosure[i];}
{{PLANES}}
fn free_start(p:vec3f,tick:u32,t:f32)->vec3f {
    var q=p;
    for(var b=0;b<8;b++){
        let delta=escape_vector(q,(tick-24u)*1024u,128u,8.,8u,.19,true);
        if dot(delta,delta)<1.e-10 {break;}
        let xz=q.xz+delta.xz*1.007;
        q=vec3f(xz.x,forecast(xz,t)+.026,xz.y);
    }
    return q;
}
fn position(f:Ejection,wind:vec3f,split:vec2f,age:f32,q:vec3f)->vec3f {
    return sand_flight(f.start.xyz,f.velocity.xyz,age,wind,split)+q;
}
fn restitution(i:u32)->f32 {
    let a=6.28318530718*(f32(i%384u)+.5)/384.;
    let band=.51+.458*sin(a*13.+2.1*sin(3.*a)-4.9*f32(i/384u)/128.);
    let hard=clamp(band+.192*(rnd(i+67271u)-.5),.18,1.);
    return FlightStamp[28].x*mix(1.,hard,saturate(FlightStamp[19].z));
}
@compute @workgroup_size(128) fn ricochet(@builtin(global_invocation_id) id:vec3u){
    if FlightStamp[9].x<.5 {return;}
    let i=id.x;
    let delay=FlightStamp[27].w;
    Blow[i]=vec4f(0);
    Knock[i]=vec4f(0);
    if delay<=0. || FlightStamp[9].y<.5 {return;}
    var f=Flights[i];
    let wind=vec3f({{WEATHER}}().x,0,{{WEATHER}}().y);
    let t=f.start.w;
    let split=split_age(i,f.record.z,f.velocity.y);
    let phase=release_phase(t);
    let begin=u32(phase.x);
    let launch=free_start(f.start.xyz,begin+1u,t);
    let shift=distance(f.start.xyz,launch);
    f.start=vec4f(launch,t);
    var age=0.;
    var q=vec3f(0);
    var slip=vec3f(0);
    var peak=0.;
    var last=launch;
    let e=restitution(i);
    var length_m=0.;
    var hits=0.;
    var landed=false;
    for(var j=0u;j<144u;j++){
        let k=49152u*j+i;
        let tick=begin+j+1u;
        if landed || tick>168u {Backwash[k]=vec4u(0);continue;}
        let next=(f32(j+1u)-phase.y)/24.;
        let dt=next-age;
        let decay=exp(-dt/delay);
        let guess=q+slip*(delay*(1.-decay));
        let raw=position(f,wind,split,next,guess);
        var pos=raw;
        var resolved=vec3f(0);
        var hinge=vec2u(0);
        let base=1024u*(tick-24u);
        for(var b=0;b<3;b++){
            let test=b==0 && e>0. && dt>1.e-6;
            // Half the finest displacement code. This guard applies
            // to a closing event only. Do not enlarge the solid.
            let pad=.19+select(0.,1./65536.,test);
            var delta=escape_vector(pos,base,128u,8.,8u,pad,false);
            // At the first contact a sub-micrometre push can still
            // reverse a large speed. The position tolerance only
            // belongs to subsequent iterations of the projection.
            if all(delta==vec3f(0)) {break;}
            if (b>0 || e<=0.) && dot(delta,delta)<1.e-10 {break;}
            if test {
                let contact=wall_entry(last,pos,base,128u,8.,8u,.19,dt,24.);
                if contact.speed>0. {
                    let impulse=contact.normal*((1.+e)*contact.speed);
                    let advance=impulse*((1.-contact.fraction)*dt);
                    hinge=pack_turn(impulse*dt,contact.fraction);
                    pos+=advance;
                    // The fallback projects over an entire frame. Remove
                    // its share where a time of impact was actually found.
                    resolved=impulse-24.*advance;
                    if hits==0. {
                        Knock[i]=vec4f(t+age+dt*contact.fraction,contact.speed,e,f32(contact.face));
                    }
                    continue;
                }
                delta=escape_vector(pos,base,128u,8.,8u,.19,false);
                if dot(delta,delta)<1.e-10 {break;}
            }
            pos+=delta*1.002;
        }
        let correction=pos-raw;
        let dist=length(correction);
        let sample=guess+correction;
        let packed=pack_shift(sample);
        Backwash[k]=vec4u(packed,hinge);
        // The display, the shutter and the landing must see the same
        // curve. Use the stored precision even for the bisection.
        let offset=unpack_shift(packed);
        let turn=unpack_turn(hinge);
        let p=position(f,wind,split,next,offset);
        // A birth just before the tick is still a single constraint.
        // Dividing its projection by the tiny remaining time is unstable.
        let kicked=decay*slip+correction*24.+resolved;
        slip=kicked*min(1.,27./max(.001,length(kicked)));
        peak=max(peak,length(slip));
        length_m+=dist;
        hits+=select(0.,1.,dist>0. || any(hinge!=vec2u(0)));
        // A grazing packet can land and be thrown back out during a
        // single time step. Always test the incoming segment first.
        var contact_low=false;
        if turn.w>0. && turn.w<1. {
            let a=mix(age,next,turn.w);
            let x=position(f,wind,split,a,shifted_path(q,offset,turn,turn.w));
            contact_low=x.y<=forecast(x.xz,t+a);
        }
        if contact_low || p.y<=forecast(p.xz,t+next) {
            var lo=0.;
            var hi=1.;
            if contact_low {hi=turn.w;}
            else if turn.w<1. {lo=turn.w;}
            for(var b=0;b<16;b++){
                let u=.5*(lo+hi);
                let a=mix(age,next,u);
                let x=position(f,wind,split,a,shifted_path(q,offset,turn,u));
                if x.y>forecast(x.xz,t+a) {lo=u;}else{hi=u;}
            }
            let u=.5*(lo+hi);
            let hit=mix(age,next,u);
            let end=position(f,wind,split,hit,shifted_path(q,offset,turn,u));
            distribute(end.xz,t+hit,u32(f.record.y));
            f.velocity.w=hit;
            f.record.w=end.y-forecast(end.xz,t+hit);
            landed=true;
        }
        last=p;
        q=offset;
        age=next;
    }
    if !landed {
        // The last pose of the survey is at seven seconds. The free
        // carrier continues, translated by the last measured offset.
        var lo=age;
        var hi=age+.125;
        for(var b=0;b<48;b++){
            let x=position(f,wind,split,hi,q);
            if x.y<=forecast(x.xz,t+hi) {break;}
            lo=hi;
            hi+=.125;
        }
        for(var b=0;b<16;b++){
            let a=.5*(lo+hi);
            let x=position(f,wind,split,a,q);
            if x.y>forecast(x.xz,t+a) {lo=a;}else{hi=a;}
        }
        let hit=.5*(lo+hi);
        let end=position(f,wind,split,hit,q);
        distribute(end.xz,t+hit,u32(f.record.y));
        f.velocity.w=hit;
        f.record.w=end.y-forecast(end.xz,t+hit);
    }
    Flights[i]=f;
    Blow[i]=vec4f(shift,hits,length_m,peak);
}
