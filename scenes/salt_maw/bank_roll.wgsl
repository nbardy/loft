// Once per xz column. The ground in the drawing includes heave,
// subsidence and the windward crest. A nominal plane cuts the spray.
struct Node { pos:vec4f,uv:vec4f }
@group(1) @binding(0) var<storage,read> Shell:array<Node>;
@group(1) @binding(1) var<storage,read> AirFrame:array<vec4f>;
@group(1) @binding(2) var<storage,read_write> BankRoll:array<vec4f>;
@group(3) @binding(0) var SunMap:texture_depth_2d;
fn stop_settings()->vec4f {return {{STOPS}}();}
{{SUN}}
{{SUNLIGHT}}
{{BED}}
{{NOISE}}

fn toe(xz:vec2f,ground:f32,vent:vec4f)->vec2f {
    let age=vent.z;
    if age<=0. || vent.w>3.5 {return vec2f(0.);}
    let wind=AirFrame[7].zw;
    let d=xz-vec2f(vent.x,0.)-.48*wind*age;
    let span=length(d);
    if span>53. || span<3. {return vec2f(0.);}
    let radial=d/span;
    // The first bore throws a fast front. Sections passing behind
    // it keep feeding slower avalanches off the disturbed rim.
    let distance_m=length(vec2f(max(0.,span-7.),.56*(ground-vent.y)));
    let rip=grain3(vec3f(radial*5.2,.088*span-.47*age))-.5;
    let slip=grain3(vec3f(.19*d,.32*age+1.63*rip))-.5;
    let lag=(distance_m+4.1*rip+2.3*slip)/11.;
    let time=age-lag;
    let pulse=exp(-3.4*time*time);
    let feed=smoothstep(-.45,.37,time)*exp(-.052*distance_m);
    let front=smoothstep(-.51,.22,time)*(1.-smoothstep(.2,3.3,vent.w-lag));
    let extent=smoothstep(3.,8.,span)*(1.-smoothstep(24.,49.,span));
    let load=extent*front*(.79*pulse+1.34*feed);
    return vec2f(load,2.36+1.83*pulse+2.74*rip+1.34*slip);
}

@compute @workgroup_size(64) fn contact_bank(@builtin(global_invocation_id) id:vec3u){
    let i=id.x;
    let box=AirFrame[2];
    if box.w<=0. || AirFrame[11].y<=0. {return;}
    let xz=box.xz+box.w*(vec2f(f32(i%160u),f32(i/160u))-79.5);
    let h=triangle_height(xz);
    let a=toe(xz,h,AirFrame[8]);
    let b=toe(xz,h,AirFrame[9]);
    let flow=select(a,b,b.x>a.x);
    let dx=triangle_height(xz+vec2f(.6,0))-triangle_height(xz-vec2f(.6,0));
    let dz=triangle_height(xz+vec2f(0,.6))-triangle_height(xz-vec2f(0,.6));
    let n=normalize(vec3f(-dx,1.2,-dz));
    let sun=max(0.,dot(n,key()))*sun_coverage(vec3f(xz.x,h+.17,xz.y));
    BankRoll[i]=vec4f(h,sun,flow);
}
