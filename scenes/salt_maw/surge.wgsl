{{ROUND_INFO}}
struct Ejection { start:vec4f, velocity:vec4f, record:vec4f }
@group(1) @binding(0) var<storage,read_write> Flights:array<Ejection>;
@group(1) @binding(1) var<storage,read_write> LandingGrid:array<atomic<u32>>;
// One record per cell. Preserve the provisional height beside the
// concurrently accumulated debit, including in the reflected stride.
struct Withdrawal { height:u32, units:atomic<u32> }
@group(1) @binding(2) var<storage,read_write> Scour:array<Withdrawal>;
@group(1) @binding(3) var<storage,read> FlightStamp:array<vec4f>;
@group(1) @binding(4) var<storage,read> Pierce:array<Ejection>;
@group(1) @binding(5) var<storage,read> SandHistory:array<vec2f>;
@group(1) @binding(6) var<storage,read> SandPatch:array<vec2f>;
fn bed_mix()->f32 {return {{MIXING}}();}
fn patch_domain()->vec4f {return {{DOMAIN}}();}
{{NOISE}}
{{SAMPLE}}
{{PATCH}}
{{DEPOSIT}}
{{TERRAIN}}
{{DRAG}}
{{TRANSFER}}
{{BALLISTIC}}
fn forecast(xz:vec2f,t:f32)->f32 {return bed(xz,t);}
{{LANDING}}
fn outgoing(point:Ejection,d:vec2f,r:f32,phase:f32,k:u32,limit:f32)->vec3f {
    let weather={{WEATHER}}();
    let kick=FlightStamp[11].w;
    let face=atan2(d.y,d.x);
    let normal=mix(-point.velocity.y,point.velocity.w,.28);
    let speed=clamp(normal,2.4,21.)/12.;
    let flute=cos(5.*face+1.44*sin(2.*face+.63)+.79*phase);
    let ridge=grain3(vec3f(d*5.84,phase*3.12))-.5;
    let thrust=clamp(.629+.334*flute+.37*ridge,.226,1.14);
    let early=1.-.735*smoothstep(.129,.96,phase);
    let rise=FlightStamp[23].x*speed*speed*kick*kick*thrust*early;
    let radial=weather.z*kick*(4.62+3.55*early+1.449*ridge)*sqrt(speed);
    let a=face/6.28318531;
    let shear=.13*sin(11.*face+.42)+.18*sin(6.*face-2.1*phase);
    let slip=(fract(19.*a+.4*phase+shear)-.5)*.294+
             (fract(43.*a-.31*phase-1.57*shear)-.5)*.066;
    let local=curtain_velocity(r,radial,rise,slip,.884,FlightStamp[19].z);
    let lateral=vec2f(-d.y,d.x);
    let scatter=rnd(k+3u)-.5;
    let spread=rnd(k+4u)-.5;
    let drive=max(1.31,local.x+.84*scatter+.29*dot(point.velocity.xz,d));
    let drift=local.z+.615*spread+.26*dot(point.velocity.xz,lateral);
    let flat=drive*d+drift*lateral;
    let y=clamp(local.y+.614*(rnd(k+5u)-.5),1.1,max(1.1,min(limit,18.76)));
    return vec3f(flat.x,y,flat.y);
}
@compute @workgroup_size(64) fn throw_sand(@builtin(global_invocation_id) id:vec3u){
    if !update_bank() || FlightStamp[23].x<=0. {return;}
    let i=id.x;
    Flights[98304u+i]=Ejection();
    let idx=(i*15u+7u)/32u;
    let point=Pierce[idx];
    if point.record.x<0. {return;}
    let t=point.start.w;
    let k=hash_u(i+71435u);
    let phase=f32(idx/240u)/95.;
    let offset=point.start.xz-BITE;
    let width=length(offset);
    let d=offset/max(.00001,width);
    let r=width+.17+.395*rnd(k);
    let axis=vec2f(-d.y,d.x);
    let xz=BITE+r*d+.206*axis*(rnd(k+1u)-.5);
    // A sector ejects from the edge, but excavates its swept area.
    // Uniform radius would cut a deep artificial pit on the axis.
    let source=BITE+sqrt(.032+.968*rnd(k+2u))*offset;
    let cell=return_cell(source,patch_domain());
    if cell<0 {return;}
    let tick=u32(ceil(24.*t));
    let row=3072u*tick+u32(cell);
    atomicAdd(&Scour[row].units,1024u);
    let p=vec3f(xz.x,forecast(xz,t)+.041,xz.y);
    let remaining=12.98-t;
    let limit=4.905*remaining-(p.y+20.)/remaining;
    let v=outgoing(point,d,r,phase,k,limit);
    if FlightStamp[23].z>0. {
        // The moving obstacle owns the return. Only the excavation is
        // posted here, so no free and corrected landings can coexist.
        Flights[98304u+i]=Ejection(vec4f(p,t),vec4f(v,0),vec4f(t,4,8,0));
        return;
    }
    let wind=vec3f({{WEATHER}}().x,0,{{WEATHER}}().y);
    let age=impact(p,v,wind,t,vec2f(0));
    let end=sand_flight(p,v,age,wind,vec2f(0));
    let error=end.y-forecast(end.xz,t+age);
    distribute(end.xz,t+age,4u);
    Flights[98304u+i]=Ejection(vec4f(p,t),vec4f(v,age),vec4f(t,4,7,error));
}
