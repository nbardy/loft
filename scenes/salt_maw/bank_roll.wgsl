// Once per xz column. The ground in the drawing includes heave,
// subsidence and the windward crest. A nominal plane cuts the spray.
struct Node { pos:vec4f,uv:vec4f }
@group(1) @binding(0) var<storage,read> Shell:array<Node>;
@group(1) @binding(1) var<storage,read> AirFrame:array<vec4f>;
@group(1) @binding(3) var<storage,read> FlightStamp:array<vec4f>;
@group(1) @binding(4) var<storage,read> GroundFlow:array<vec4f>;
@group(1) @binding(2) var<storage,read_write> BankRoll:array<vec4f>;
@group(3) @binding(0) var SunMap:texture_depth_2d;
fn stop_settings()->vec4f {return {{STOPS}}();}
{{SUN}}
{{SUNLIGHT}}
{{BED}}
{{NOISE}}
@group(1) @binding(5) var<storage,read> Breach:array<vec4f>;
@group(1) @binding(6) var<storage,read> Roof:array<vec4f>;
@group(1) @binding(7) var<storage,read> Support:array<vec4f>;
{{COVER_SAMPLE}}
{{COVER_TOP}}

// Pull back the coarse flow to the finer optical columns. Interpolate
// momentum, not velocity, so an empty neighbour cannot steer a front.
fn carrier(xz:vec2f)->vec3f {
    let grid=FlightStamp[0];
    let p=(xz-grid.xy)/grid.z+vec2f(31.5,23.5);
    let lo=vec2i(floor(p));
    let clock=clamp(frame.eye.w*12.,0.,312.);
    let tick=min(311u,u32(clock));
    var value=vec3f(0.);
    for(var k=0u;k<4u;k++){
        let off=vec2i(i32(k&1u),i32(k>>1u));
        let pos=lo+off;
        if any(pos<vec2i(0)) || any(pos>=vec2i(64,48)) {continue;}
        let idx=u32(pos.x+64*pos.y)+3072u*tick;
        let f=select(1.-fract(p),fract(p),off==vec2i(1));
        value+=f.x*f.y*mix(GroundFlow[idx].xyz,GroundFlow[idx+3072u].xyz,clock-f32(tick));
    }
    return value/(grid.z*grid.z);
}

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
    if box.w<=0. || (AirFrame[11].y<=0. && AirFrame[13].z<=0.) {return;}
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
    if AirFrame[11].w>0. {
        let parcel=carrier(xz);
        let v=parcel.yz/max(.0004,parcel.x);
        // Index the optical depth by the actual moving mass per m².
        // A finite mixing depth bounds the obscuration at the opening.
        let load=1.-exp(-5.8*parcel.x);
        let depth=.98+1.86*sqrt(load)+.093*min(10.,length(v));
        var sheet=vec4f(load,depth,v);
        if AirFrame[13].z>0. && xz.x<0. {
            let t=frame.eye.w;
            let now=cover_sample(xz,t);
            let earlier=cover_sample(xz,t-1./12.);
            // Losing material underneath an intact cap does not stir
            // the air until the visible surface actually falls.
            let rate=12.*(now.x-earlier.x+roof_height(xz,t)-roof_height(xz,t-1./12.));
            let motion=length(now.yz);
            let falling=smoothstep(.09,3.6,-rate+.61*motion);
            // Saltation follows the sliding layer, then the fast ejecta
            // take over as the opening clears the face.
            let released=AirFrame[14].z;
            let tracked=AirFrame[17].z>0.;
            let splash=load*select(mix(.025,1.,released),released,tracked);
            // Subsidence does not turn a falling plug into airborne
            // dust. Look for a layer shearing across the surface.
            let shear=motion*motion/(motion*motion+.198*.198+min(rate,0.)*min(rate,0.));
            let sliding=.36*falling*(1.-splash)*select(1.,shear,tracked);
            let total=splash+sliding;
            let dust=vec4f(total,mix(.62+.52*falling,depth,released),
                (splash*v+sliding*now.yz)/max(.0001,total));
            sheet=mix(sheet,dust,AirFrame[13].z);
            BankRoll[i].z*=mix(1.,released,AirFrame[13].z);
        }
        BankRoll[25600u+i]=sheet;
    }
}
